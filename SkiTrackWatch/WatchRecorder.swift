import CoreLocation
import HealthKit
import Observation
import SkiCore
import WatchKit

/// Résumé affiché à la fin d'une séance.
struct WatchSummary {
    let runCount: Int
    /// m/s
    let maxSpeed: Double
    let verticalDrop: Double
    let skiDistance: Double
    let duration: TimeInterval
    let calories: Double
}

/// Enregistre une séance de ski sur l'Apple Watch.
///
/// Une `HKWorkoutSession` garde l'app active (écran éteint, poignet baissé) et collecte
/// cardio et calories ; le GPS et le baromètre alimentent la détection des descentes.
/// À la fin, la séance « Ski alpin » est enregistrée dans Santé avec son parcours : l'app
/// iPhone l'importe et la fusionne avec sa propre trace s'il y en a une.
@MainActor
@Observable
final class WatchRecorder: NSObject {
    enum State: Equatable {
        case idle
        case starting
        case recording
        case paused
        case saving
        case finished
    }

    private(set) var state: State = .idle
    private(set) var analysis: TrackAnalysis = .empty
    /// m/s
    private(set) var currentSpeed: Double = 0
    private(set) var currentAltitude: Double?
    private(set) var heartRate: Double?
    private(set) var activeEnergy: Double = 0
    private(set) var summary: WatchSummary?
    private(set) var errorMessage: String?
    private(set) var locationDenied = false

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var routeBuilder: HKWorkoutRouteBuilder?
    @ObservationIgnored private let location = LocationRecorder()
    @ObservationIgnored private var points: [TrackPoint] = []
    @ObservationIgnored private var startDate: Date?
    @ObservationIgnored private var lastAnalysis = Date.distantPast
    @ObservationIgnored private var analysisTask: Task<Void, Never>?

    override init() {
        super.init()
        location.onLocation = { [weak self] location, altitude in
            self?.handle(location, barometricAltitude: altitude)
        }
        location.onAuthorizationChange = { [weak self] status in
            self?.locationDenied = [.denied, .restricted].contains(status)
        }
        locationDenied = [.denied, .restricted].contains(location.authorizationStatus)
    }

    // MARK: - Valeurs dérivées

    var isActive: Bool { state == .recording || state == .paused }

    /// Temps actif (hors pauses), tenu par la séance d'entraînement.
    func elapsed() -> TimeInterval { builder?.elapsedTime ?? 0 }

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

    func start() async {
        guard state == .idle || state == .finished else { return }
        state = .starting
        errorMessage = nil
        summary = nil
        points = []
        analysis = .empty
        currentSpeed = 0
        currentAltitude = nil
        heartRate = nil
        activeEnergy = 0

        guard HKHealthStore.isHealthDataAvailable() else {
            fail("Santé n'est pas disponible sur cette montre.")
            return
        }
        do {
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
        } catch {
            fail("Accès à Santé refusé. Autorise-le dans l'app Réglages > Santé.")
            return
        }
        if location.authorizationStatus == .notDetermined {
            location.requestAuthorization()
        }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .downhillSkiing
        configuration.locationType = .outdoor

        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
            session.delegate = self
            builder.delegate = self

            self.session = session
            self.builder = builder
            routeBuilder = HKWorkoutRouteBuilder(healthStore: store, device: nil)

            let start = Date()
            startDate = start
            session.startActivity(with: start)
            try await builder.beginCollection(at: start)

            location.start()
            state = .recording
        } catch {
            session = nil
            builder = nil
            routeBuilder = nil
            fail("Impossible de démarrer la séance.")
        }
    }

    func pause() {
        guard state == .recording else { return }
        session?.pause()
        state = .paused
    }

    func resume() {
        guard state == .paused else { return }
        session?.resume()
        state = .recording
    }

    /// Termine la séance et l'enregistre dans Santé.
    func finish() async {
        guard isActive, let session, let builder else { return }
        state = .saving
        location.stop()
        analysisTask?.cancel()
        analysisTask = nil

        let end = Date()
        let recorded = points
        let final = await Task.detached(priority: .userInitiated) { TrackAnalyzer.analyze(recorded) }.value
        let duration = builder.elapsedTime
        let calories = activeEnergy

        session.end()
        do {
            if let start = startDate, final.skiDistance > 0 {
                let distance = HKQuantitySample(
                    type: HKQuantityType(.distanceDownhillSnowSports),
                    quantity: HKQuantity(unit: .meter(), doubleValue: final.skiDistance),
                    start: start,
                    end: end
                )
                try await builder.addSamples([distance])
            }
            try await builder.endCollection(at: end)
            try await builder.addMetadata([
                HKMetadataKeyMaximumSpeed: HKQuantity(unit: .meter().unitDivided(by: .second()), doubleValue: final.maxSpeed),
            ])
            let workout = try await builder.finishWorkout()
            if let workout, let routeBuilder, !recorded.isEmpty {
                _ = try await routeBuilder.finishRoute(with: workout, metadata: nil)
            }
        } catch {
            errorMessage = "La séance n'a pas pu être enregistrée dans Santé."
        }

        summary = WatchSummary(
            runCount: final.runCount,
            maxSpeed: final.maxSpeed,
            verticalDrop: final.verticalDrop,
            skiDistance: final.skiDistance,
            duration: duration,
            calories: calories
        )
        self.session = nil
        self.builder = nil
        routeBuilder = nil
        points = []
        state = .finished
    }

    /// Retour à l'écran de départ après le résumé.
    func reset() {
        guard state == .finished else { return }
        summary = nil
        errorMessage = nil
        analysis = .empty
        state = .idle
    }

    // MARK: - Interne

    private var shareTypes: Set<HKSampleType> {
        [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute(),
            HKQuantityType(.heartRate),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.distanceDownhillSnowSports),
        ]
    }

    private var readTypes: Set<HKObjectType> {
        [
            HKQuantityType(.heartRate),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.distanceDownhillSnowSports),
        ]
    }

    private func fail(_ message: String) {
        errorMessage = message
        state = .idle
    }

    private func handle(_ location: CLLocation, barometricAltitude: Double?) {
        guard state == .recording || state == .paused else { return }
        currentSpeed = max(0, location.speed)
        currentAltitude = barometricAltitude ?? location.altitude

        guard state == .recording else { return }
        // Points trop imprécis (forêt, sous un télécabine) ignorés.
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 50 else { return }
        if let last = points.last, location.timestamp <= last.timestamp { return }

        points.append(TrackPoint(location: location, altitude: barometricAltitude, source: .watch))
        if let routeBuilder {
            Task { try? await routeBuilder.insertRouteData([location]) }
        }

        // Sur la montre, on ménage la batterie : analyse toutes les 5 s, hors du thread principal.
        let now = Date.now
        if now.timeIntervalSince(lastAnalysis) >= 5 {
            lastAnalysis = now
            refreshAnalysis()
        }
    }

    private func refreshAnalysis() {
        guard analysisTask == nil else { return }
        let snapshot = points
        analysisTask = Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                TrackAnalyzer.analyze(snapshot)
            }.value
            guard let self, !Task.isCancelled else { return }
            let before = self.analysis.runCount
            self.analysis = result
            self.analysisTask = nil
            // Un petit tap au poignet à chaque nouvelle descente.
            if result.runCount > before, self.state == .recording {
                WKInterfaceDevice.current().play(.success)
            }
        }
    }
}

// MARK: - Santé (appelé sur des files d'attente internes : on revient sur le thread principal)

extension WatchRecorder: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {}

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            self.errorMessage = "La séance d'entraînement a rencontré une erreur."
        }
    }
}

extension WatchRecorder: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        var heartRate: Double?
        var energy: Double?
        if collectedTypes.contains(HKQuantityType(.heartRate)) {
            heartRate = workoutBuilder.statistics(for: HKQuantityType(.heartRate))?.mostRecentQuantity()?.doubleValue(for: bpm)
        }
        if collectedTypes.contains(HKQuantityType(.activeEnergyBurned)) {
            energy = workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
        }
        Task { @MainActor in
            if let heartRate { self.heartRate = heartRate }
            if let energy { self.activeEnergy = energy }
        }
    }
}
