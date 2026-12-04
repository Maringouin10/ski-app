import CoreLocation
import Foundation
import HealthKit
import SkiCore

/// Séance de ski lue dans Santé (enregistrée par l'app Exercice de l'Apple Watch).
struct HealthSkiWorkout {
    let id: UUID
    let startDate: Date
    let endDate: Date
    let points: [TrackPoint]
    /// bpm
    let averageHeartRate: Double?
    let maxHeartRate: Double?
    /// kcal
    let activeEnergy: Double?
    /// mètres
    let distance: Double?
}

enum HealthKitError: LocalizedError {
    case unavailable

    var errorDescription: String? {
        "Apple Santé n'est pas disponible sur cet appareil."
    }
}

@MainActor
final class HealthKitService {
    static let shared = HealthKitService()

    private let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var shareTypes: Set<HKSampleType> {
        [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute(),
            HKQuantityType(.distanceDownhillSnowSports),
        ]
    }

    private var readTypes: Set<HKObjectType> {
        [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute(),
            HKQuantityType(.heartRate),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.distanceDownhillSnowSports),
        ]
    }

    func requestAuthorization() async throws {
        guard isAvailable else { throw HealthKitError.unavailable }
        try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
    }

    // MARK: - Lecture

    /// Séances de ski / snowboard enregistrées par d'autres apps (la Watch),
    /// de la plus récente à la plus ancienne.
    func skiWorkouts(since date: Date) async throws -> [HKWorkout] {
        let activities: [HKWorkoutActivityType] = [.downhillSkiing, .snowboarding]
        let byType = NSCompoundPredicate(
            orPredicateWithSubpredicates: activities.map { HKQuery.predicateForWorkouts(with: $0) }
        )
        let byDate = HKQuery.predicateForSamples(withStart: date, end: nil)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(NSCompoundPredicate(andPredicateWithSubpredicates: [byType, byDate]))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: 300
        )
        let ownBundle = Bundle.main.bundleIdentifier
        return try await descriptor.result(for: store)
            .filter { $0.sourceRevision.source.bundleIdentifier != ownBundle }
    }

    /// Parcours GPS + cardio + calories d'une séance.
    func details(for workout: HKWorkout) async throws -> HealthSkiWorkout {
        let locations = try await routeLocations(for: workout)
        let points = locations
            .filter { $0.horizontalAccuracy >= 0 }
            .map { TrackPoint(location: $0, source: .watch) }

        let bpm = HKUnit.count().unitDivided(by: .minute())
        let heartRate = workout.statistics(for: HKQuantityType(.heartRate))
        let energy = workout.statistics(for: HKQuantityType(.activeEnergyBurned))
        let distance = workout.statistics(for: HKQuantityType(.distanceDownhillSnowSports))

        return HealthSkiWorkout(
            id: workout.uuid,
            startDate: workout.startDate,
            endDate: workout.endDate,
            points: points,
            averageHeartRate: heartRate?.averageQuantity()?.doubleValue(for: bpm),
            maxHeartRate: heartRate?.maximumQuantity()?.doubleValue(for: bpm),
            activeEnergy: energy?.sumQuantity()?.doubleValue(for: .kilocalorie()),
            distance: distance?.sumQuantity()?.doubleValue(for: .meter())
        )
    }

    private func routeLocations(for workout: HKWorkout) async throws -> [CLLocation] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.sample(type: HKSeriesType.workoutRoute(), predicate: HKQuery.predicateForObjects(from: workout))],
            sortDescriptors: []
        )
        let routes = try await descriptor.result(for: store).compactMap { $0 as? HKWorkoutRoute }
        var locations: [CLLocation] = []
        for route in routes {
            locations += try await self.locations(in: route)
        }
        return locations.sorted { $0.timestamp < $1.timestamp }
    }

    private func locations(in route: HKWorkoutRoute) async throws -> [CLLocation] {
        try await withCheckedThrowingContinuation { continuation in
            var collected: [CLLocation] = []
            var finished = false
            let query = HKWorkoutRouteQuery(route: route) { _, batch, done, error in
                guard !finished else { return }
                if let error {
                    finished = true
                    continuation.resume(throwing: error)
                    return
                }
                collected.append(contentsOf: batch ?? [])
                if done {
                    finished = true
                    continuation.resume(returning: collected)
                }
            }
            store.execute(query)
        }
    }

    // MARK: - Écriture

    /// Enregistre une séance de l'iPhone dans Santé, avec son parcours.
    /// - Returns: l'identifiant de la séance créée.
    func saveWorkout(points: [TrackPoint], analysis: TrackAnalysis) async throws -> UUID? {
        guard let start = analysis.startDate, let end = analysis.endDate, end > start else { return nil }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .downhillSkiing
        configuration.locationType = .outdoor

        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        try await builder.beginCollection(at: start)
        if analysis.skiDistance > 0 {
            let sample = HKQuantitySample(
                type: HKQuantityType(.distanceDownhillSnowSports),
                quantity: HKQuantity(unit: .meter(), doubleValue: analysis.skiDistance),
                start: start,
                end: end
            )
            try await builder.addSamples([sample])
        }
        try await builder.addMetadata([
            HKMetadataKeyIndoorWorkout: false,
            HKMetadataKeyMaximumSpeed: HKQuantity(
                unit: .meter().unitDivided(by: .second()),
                doubleValue: analysis.maxSpeed
            ),
        ])
        try await builder.endCollection(at: end)
        guard let workout = try await builder.finishWorkout() else { return nil }

        let locations = points.filter { $0.source == .phone }.map(\.location)
        if !locations.isEmpty {
            let routeBuilder = HKWorkoutRouteBuilder(healthStore: store, device: .local())
            try await routeBuilder.insertRouteData(locations)
            _ = try await routeBuilder.finishRoute(with: workout, metadata: nil)
        }
        return workout.uuid
    }

    /// Supprime une séance que l'app avait écrite (quand elle est fusionnée
    /// avec celle de la Watch, pour éviter un doublon dans Santé).
    func deleteWorkout(id: UUID) async {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForObject(with: id))],
            sortDescriptors: []
        )
        guard let workouts = try? await descriptor.result(for: store), !workouts.isEmpty else { return }
        try? await store.delete(workouts)
    }
}
