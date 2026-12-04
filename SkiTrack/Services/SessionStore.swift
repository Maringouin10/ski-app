import Foundation
import SwiftData
import SkiCore

/// Enregistre les séances et fusionne iPhone + Apple Watch.
///
/// Règle de fusion : si une séance iPhone et une séance Watch se chevauchent
/// (même sortie), on n'en garde qu'une. La trace iPhone (GPS + baromètre) sert
/// de base, les points de la Watch bouchent ses trous, et la Watch apporte le
/// cardio et les calories.
@MainActor
enum SessionStore {
    /// Minimum de points pour qu'un enregistrement vaille la peine d'être gardé.
    static let minimumPoints = 30

    // MARK: - Séance enregistrée sur l'iPhone

    @discardableResult
    static func saveRecording(points: [TrackPoint], in context: ModelContext) async -> SkiSession? {
        guard points.count >= minimumPoints, let first = points.first, let last = points.last else { return nil }
        let range = first.timestamp...last.timestamp

        // La séance Watch a déjà été importée : on la complète.
        let sessions = (try? context.fetch(FetchDescriptor<SkiSession>())) ?? []
        if let watchSession = sessions.first(where: {
            $0.source == .watch && TrackMerger.isSameOuting($0.dateRange, range)
        }) {
            watchSession.update(points: TrackMerger.merge(primary: points, secondary: watchSession.points))
            watchSession.source = .merged
            try? context.save()
            return watchSession
        }

        let session = SkiSession(source: .phone, points: points)
        context.insert(session)
        try? context.save()

        session.resortName = await ResortNamer.name(for: points)

        // Copie dans Santé (ignorée si l'utilisateur a refusé l'accès).
        let analysis = TrackAnalyzer.analyze(points)
        if let id = try? await HealthKitService.shared.saveWorkout(points: points, analysis: analysis) {
            session.exportedWorkoutID = id
        }
        try? context.save()
        return session
    }

    // MARK: - Import depuis Santé

    struct ImportResult {
        var imported = 0
        var merged = 0

        var message: String {
            switch (imported, merged) {
            case (0, 0): "Aucune nouvelle séance Apple Watch."
            case (_, 0): "\(imported) séance\(imported > 1 ? "s" : "") importée\(imported > 1 ? "s" : "")."
            case (0, _): "\(merged) séance\(merged > 1 ? "s" : "") complétée\(merged > 1 ? "s" : "") avec la Watch."
            default: "\(imported) importée\(imported > 1 ? "s" : ""), \(merged) complétée\(merged > 1 ? "s" : "") avec la Watch."
            }
        }
    }

    static func importFromHealth(in context: ModelContext, monthsBack: Int = 12) async throws -> ImportResult {
        let health = HealthKitService.shared
        try await health.requestAuthorization()

        let since = Calendar.current.date(byAdding: .month, value: -monthsBack, to: .now) ?? .distantPast
        let workouts = try await health.skiWorkouts(since: since)

        var sessions = try context.fetch(FetchDescriptor<SkiSession>())
        let known = Set(sessions.compactMap(\.watchWorkoutID) + sessions.compactMap(\.exportedWorkoutID))
        var result = ImportResult()

        for workout in workouts where !known.contains(workout.uuid) {
            let watch = try await health.details(for: workout)
            let range = watch.startDate...max(watch.startDate, watch.endDate)

            if let phoneSession = sessions.first(where: {
                $0.source == .phone && TrackMerger.isSameOuting($0.dateRange, range)
            }) {
                phoneSession.update(points: TrackMerger.merge(primary: phoneSession.points, secondary: watch.points))
                phoneSession.source = .merged
                attach(watch, to: phoneSession)
                // La séance que l'app avait écrite dans Santé ferait doublon.
                if let exported = phoneSession.exportedWorkoutID {
                    await health.deleteWorkout(id: exported)
                    phoneSession.exportedWorkoutID = nil
                }
                result.merged += 1
            } else {
                let session = SkiSession(source: .watch, points: watch.points)
                if watch.points.isEmpty {
                    // Pas de parcours GPS (localisation refusée sur la Watch) : totaux seulement.
                    session.startDate = watch.startDate
                    session.endDate = watch.endDate
                    session.skiDistance = watch.distance ?? 0
                    session.totalDistance = watch.distance ?? 0
                }
                attach(watch, to: session)
                session.resortName = await ResortNamer.name(for: watch.points)
                context.insert(session)
                sessions.append(session)
                result.imported += 1
            }
        }

        try context.save()
        return result
    }

    private static func attach(_ watch: HealthSkiWorkout, to session: SkiSession) {
        session.watchWorkoutID = watch.id
        session.averageHeartRate = watch.averageHeartRate
        session.maxHeartRate = watch.maxHeartRate
        session.activeEnergy = watch.activeEnergy
    }

    static func delete(_ session: SkiSession, in context: ModelContext) {
        context.delete(session)
        try? context.save()
    }
}
