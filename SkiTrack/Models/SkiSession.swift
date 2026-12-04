import Foundation
import SwiftData
import SkiCore

enum SessionSource: String, Codable {
    case phone
    case watch
    case merged

    var label: String {
        switch self {
        case .phone: "iPhone"
        case .watch: "Apple Watch"
        case .merged: "iPhone + Watch"
        }
    }

    var symbol: String {
        switch self {
        case .phone: "iphone"
        case .watch: "applewatch"
        case .merged: "applewatch.radiowaves.left.and.right"
        }
    }
}

/// Une journée (ou demi-journée) de ski.
///
/// Les totaux sont stockés pour afficher l'historique rapidement ; le détail
/// (descentes, carte, graphiques) est recalculé à partir de la trace GPS.
@Model
final class SkiSession {
    var id: UUID = UUID()
    var startDate: Date = Date()
    var endDate: Date = Date()
    var resortName: String?
    var sourceRaw: String = SessionSource.phone.rawValue

    /// Séance Apple Watch importée depuis Santé (pour ne pas l'importer deux fois).
    var watchWorkoutID: UUID?
    /// Séance que l'app a elle-même écrite dans Santé.
    var exportedWorkoutID: UUID?

    var runCount: Int = 0
    /// m/s
    var maxSpeed: Double = 0
    /// m/s
    var averageRunSpeed: Double = 0
    /// mètres
    var skiDistance: Double = 0
    var totalDistance: Double = 0
    var verticalDrop: Double = 0
    var maxAltitude: Double = 0
    /// secondes
    var skiDuration: Double = 0
    var liftCount: Int = 0

    /// Données Apple Watch (bpm, kcal).
    var averageHeartRate: Double?
    var maxHeartRate: Double?
    var activeEnergy: Double?

    @Attribute(.externalStorage) var trackData: Data = Data()

    init(source: SessionSource, points: [TrackPoint]) {
        self.sourceRaw = source.rawValue
        update(points: points)
    }

    var source: SessionSource {
        get { SessionSource(rawValue: sourceRaw) ?? .phone }
        set { sourceRaw = newValue.rawValue }
    }

    var points: [TrackPoint] { TrackCoding.decode(trackData) }

    /// Séances **sans leur trace GPS** (plusieurs Mo chacune) : suffisant pour les listes,
    /// et la trace n'est lue que quand on ouvre une séance.
    static func summaries(limit: Int? = nil) -> FetchDescriptor<SkiSession> {
        var descriptor = FetchDescriptor<SkiSession>(sortBy: [SortDescriptor(\.startDate, order: .reverse)])
        descriptor.propertiesToFetch = [
            \SkiSession.id, \SkiSession.startDate, \SkiSession.endDate, \SkiSession.resortName,
            \SkiSession.sourceRaw, \SkiSession.watchWorkoutID, \SkiSession.exportedWorkoutID,
            \SkiSession.runCount, \SkiSession.maxSpeed, \SkiSession.averageRunSpeed,
            \SkiSession.skiDistance, \SkiSession.totalDistance, \SkiSession.verticalDrop,
            \SkiSession.maxAltitude, \SkiSession.skiDuration, \SkiSession.liftCount,
            \SkiSession.averageHeartRate, \SkiSession.maxHeartRate, \SkiSession.activeEnergy,
        ]
        descriptor.fetchLimit = limit
        return descriptor
    }

    var duration: TimeInterval { max(0, endDate.timeIntervalSince(startDate)) }

    var dateRange: ClosedRange<Date> { startDate...max(startDate, endDate) }

    var title: String { resortName ?? "Séance de ski" }

    /// Remplace la trace et recalcule tous les totaux.
    func update(points: [TrackPoint]) {
        let sorted = points.sorted { $0.timestamp < $1.timestamp }
        trackData = TrackCoding.encode(sorted)
        apply(TrackAnalyzer.analyze(sorted))
    }

    private func apply(_ analysis: TrackAnalysis) {
        if let start = analysis.startDate, let end = analysis.endDate {
            startDate = start
            endDate = end
        }
        runCount = analysis.runCount
        liftCount = analysis.lifts.count
        maxSpeed = analysis.maxSpeed
        averageRunSpeed = analysis.averageRunSpeed
        skiDistance = analysis.skiDistance
        totalDistance = analysis.totalDistance
        verticalDrop = analysis.verticalDrop
        maxAltitude = analysis.points.isEmpty ? 0 : analysis.maxAltitude
        skiDuration = analysis.skiDuration
    }
}
