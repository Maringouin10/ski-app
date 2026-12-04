import CoreLocation
import Foundation
import Observation
import SwiftData
import SkiCore

/// Enregistrement en direct d'une séance sur l'iPhone.
@MainActor
@Observable
final class SessionRecorder {
    enum State: Equatable {
        case idle
        case recording
        case paused
    }

    private(set) var state: State = .idle
    private(set) var points: [TrackPoint] = []
    /// Analyse de la trace en cours (recalculée toutes les 2 s).
    private(set) var analysis: TrackAnalysis = .empty
    /// m/s
    private(set) var currentSpeed: Double = 0
    private(set) var currentAltitude: Double?
    private(set) var startDate: Date?
    /// Vrai quand la localisation a été refusée dans les réglages.
    private(set) var locationDenied = false
    /// Vrai pendant l'enregistrement final (géocodage, Santé…).
    private(set) var isSaving = false

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let location = LocationRecorder()
    @ObservationIgnored private let liveActivity = LiveActivityController()
    @ObservationIgnored private let drafts = DraftStore()
    @ObservationIgnored private var elapsedBeforePause: TimeInterval = 0
    @ObservationIgnored private var resumedAt: Date?
    @ObservationIgnored private var lastAnalysis = Date.distantPast
    /// Analyse en cours en arrière-plan (une seule à la fois).
    @ObservationIgnored private var analysisTask: Task<Void, Never>?
    @ObservationIgnored private var lastDraftSave = Date.distantPast
    @ObservationIgnored private var startWhenAuthorized = false

    init(context: ModelContext) {
        self.context = context
        location.onLocation = { [weak self] location, altitude in
            self?.handle(location, barometricAltitude: altitude)
        }
        location.onAuthorizationChange = { [weak self] status in
            self?.authorizationChanged(status)
        }
        locationDenied = [.denied, .restricted].contains(location.authorizationStatus)
        recoverInterruptedSession()
    }

    // MARK: - Valeurs dérivées

    var isActive: Bool { state != .idle }

    /// Temps actif (hors pauses).
    func elapsed(at date: Date = .now) -> TimeInterval {
        elapsedBeforePause + (resumedAt.map { date.timeIntervalSince($0) } ?? 0)
    }

    var phase: SkiPhase {
        if state == .paused { return .paused }
        if currentSpeed < 1 { return .stopped }
        switch analysis.currentDirection {
        case .descending: return .descending
        case .ascending: return .lift
        case .unknown: return .moving
        }
    }

    // MARK: - Commandes

    func start() {
        guard state == .idle else { return }
        switch location.authorizationStatus {
        case .notDetermined:
            startWhenAuthorized = true
            location.requestAuthorization()
        case .denied, .restricted:
            locationDenied = true
        default:
            begin()
        }
    }

    func pause() {
        guard state == .recording else { return }
        elapsedBeforePause = elapsed()
        resumedAt = nil
        state = .paused
        liveActivity.update(contentState(), force: true)
    }

    func resume() {
        guard state == .paused else { return }
        resumedAt = .now
        state = .recording
        liveActivity.update(contentState(), force: true)
    }

    /// Arrête et enregistre la séance.
    func finish() async -> SkiSession? {
        guard state != .idle else { return nil }
        let recorded = points
        let finalState = contentState(paused: true)
        stopTracking()
        liveActivity.end(finalState)

        isSaving = true
        defer { isSaving = false }
        let session = await SessionStore.saveRecording(points: recorded, in: context)
        drafts.clear()
        return session
    }

    /// Arrête sans enregistrer.
    func discard() {
        guard state != .idle else { return }
        liveActivity.end(contentState(paused: true))
        stopTracking()
        drafts.clear()
    }

    // MARK: - Interne

    private func begin() {
        points = []
        analysis = .empty
        currentSpeed = 0
        startDate = .now
        elapsedBeforePause = 0
        resumedAt = .now
        state = .recording
        location.start()
        liveActivity.start(startDate: .now, state: contentState())
        // Demandé dès le début pour pouvoir écrire la séance dans Santé à la fin.
        Task { try? await HealthKitService.shared.requestAuthorization() }
    }

    private func stopTracking() {
        analysisTask?.cancel()
        analysisTask = nil
        location.stop()
        state = .idle
        resumedAt = nil
        elapsedBeforePause = 0
        points = []
        analysis = .empty
        currentSpeed = 0
        currentAltitude = nil
        startDate = nil
    }

    private func authorizationChanged(_ status: CLAuthorizationStatus) {
        locationDenied = [.denied, .restricted].contains(status)
        guard startWhenAuthorized else { return }
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            startWhenAuthorized = false
            begin()
        case .denied, .restricted:
            startWhenAuthorized = false
        default:
            break
        }
    }

    private func handle(_ location: CLLocation, barometricAltitude: Double?) {
        guard state != .idle else { return }
        currentSpeed = max(0, location.speed)
        currentAltitude = barometricAltitude ?? location.altitude

        guard state == .recording else { return }
        // Points trop imprécis (sous un télécabine, en forêt…) ignorés.
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 50 else { return }
        if let last = points.last, location.timestamp <= last.timestamp { return }

        points.append(TrackPoint(location: location, altitude: barometricAltitude, source: .phone))

        let now = Date.now
        if now.timeIntervalSince(lastAnalysis) >= 3 {
            lastAnalysis = now
            refreshAnalysis()
        }
        if now.timeIntervalSince(lastDraftSave) >= 30 {
            lastDraftSave = now
            // Écriture de toute la trace : en arrière-plan, pour ne pas figer l'écran.
            let snapshot = points
            let store = drafts
            Task.detached(priority: .background) { store.save(snapshot) }
        }
        liveActivity.update(contentState())
    }

    /// Recalcule descentes, vitesses et totaux **hors du thread principal**.
    /// Sur une journée entière (20 000 points) l'analyse prend plusieurs dizaines de ms :
    /// faite sur le thread principal, elle faisait saccader l'écran toutes les secondes.
    private func refreshAnalysis() {
        guard analysisTask == nil else { return }
        let snapshot = points
        analysisTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                TrackAnalyzer.analyze(snapshot)
            }.value
            guard let self, !Task.isCancelled, self.state != .idle else { return }
            self.analysis = result
            self.analysisTask = nil
        }
    }

    private func contentState(paused: Bool? = nil) -> SkiActivityAttributes.ContentState {
        let elapsed = elapsed()
        let isPaused = paused ?? (state == .paused)
        return SkiActivityAttributes.ContentState(
            runCount: analysis.runCount,
            speedKmh: isPaused ? 0 : Format.kmh(currentSpeed),
            maxSpeedKmh: Format.kmh(analysis.maxSpeed),
            verticalDrop: analysis.verticalDrop,
            skiDistance: analysis.skiDistance,
            phase: isPaused ? .paused : phase,
            isPaused: isPaused,
            timerStart: Date.now.addingTimeInterval(-elapsed),
            elapsed: elapsed
        )
    }

    /// L'app a été fermée pendant une séance : on enregistre ce qui a été sauvé.
    private func recoverInterruptedSession() {
        let store = drafts
        Task {
            // Lecture du brouillon (potentiellement plusieurs Mo) hors du thread principal.
            let recovered = await Task.detached(priority: .utility) { store.load() }.value
            await LiveActivityController.endOrphanedActivities()
            guard !recovered.isEmpty else { return }
            await SessionStore.saveRecording(points: recovered, in: context)
            drafts.clear()
        }
    }
}
