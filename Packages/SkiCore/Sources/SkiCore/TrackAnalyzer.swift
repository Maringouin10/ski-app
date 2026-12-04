import Foundation

public struct RunSummary: Identifiable, Hashable, Sendable {
    public var id: Int { number }
    /// Numéro de la descente dans la journée (à partir de 1).
    public let number: Int
    public let startIndex: Int
    public let endIndex: Int
    public let startDate: Date
    public let endDate: Date
    /// Distance en mètres.
    public let distance: Double
    /// Dénivelé négatif en mètres.
    public let verticalDrop: Double
    /// Vitesses en m/s.
    public let maxSpeed: Double
    public let averageSpeed: Double
    public let topAltitude: Double
    public let bottomAltitude: Double

    public var duration: TimeInterval { endDate.timeIntervalSince(startDate) }
}

public struct LiftSummary: Hashable, Sendable {
    public let startIndex: Int
    public let endIndex: Int
    public let startDate: Date
    public let endDate: Date
    public let verticalGain: Double

    public var duration: TimeInterval { endDate.timeIntervalSince(startDate) }
}

public struct TrackAnalysis: Sendable {
    public let points: [TrackPoint]
    /// Altitude lissée, alignée sur `points`.
    public let smoothedAltitudes: [Double]
    /// Vitesse filtrée (m/s), alignée sur `points`.
    public let speeds: [Double]
    public let segments: [Segment]
    public let runs: [RunSummary]
    public let lifts: [LiftSummary]
    /// Sens de déplacement au dernier point (utile en direct).
    public let currentDirection: VerticalDirection
    /// Distance totale parcourue (descentes + remontées), en mètres.
    public let totalDistance: Double

    public static let empty = TrackAnalysis(
        points: [], smoothedAltitudes: [], speeds: [], segments: [], runs: [], lifts: [],
        currentDirection: .unknown, totalDistance: 0
    )

    public var runCount: Int { runs.count }
    public var maxSpeed: Double { runs.map(\.maxSpeed).max() ?? 0 }
    public var skiDistance: Double { runs.reduce(0) { $0 + $1.distance } }
    public var verticalDrop: Double { runs.reduce(0) { $0 + $1.verticalDrop } }
    public var skiDuration: TimeInterval { runs.reduce(0) { $0 + $1.duration } }
    public var liftDuration: TimeInterval { lifts.reduce(0) { $0 + $1.duration } }
    public var maxAltitude: Double { smoothedAltitudes.max() ?? 0 }
    public var minAltitude: Double { smoothedAltitudes.min() ?? 0 }
    public var averageRunSpeed: Double {
        let duration = skiDuration
        return duration > 0 ? skiDistance / duration : 0
    }
    public var startDate: Date? { points.first?.timestamp }
    public var endDate: Date? { points.last?.timestamp }
}

public enum TrackAnalyzer {
    /// Au-delà de cette vitesse (m/s ≈ 216 km/h), la mesure est un artefact GPS.
    static let maximumPlausibleSpeed = 60.0
    /// Points moins précis que ça (m) ignorés pour la distance et la vitesse.
    static let maximumAccuracy = 30.0

    public static func analyze(
        _ points: [TrackPoint],
        configuration: RunDetector.Configuration = .init()
    ) -> TrackAnalysis {
        guard !points.isEmpty else { return .empty }

        let speeds = filteredSpeeds(points)
        var detector = RunDetector(configuration: configuration)
        for (point, speed) in zip(points, speeds) {
            detector.append(timestamp: point.timestamp, altitude: point.altitude, speed: speed)
        }

        let cumulative = cumulativeDistances(points)
        let altitudes = detector.smoothedAltitudes
        let segments = detector.segments

        var runs: [RunSummary] = []
        var lifts: [LiftSummary] = []
        for segment in segments {
            let s = segment.startIndex
            let e = segment.endIndex
            switch segment.kind {
            case .run:
                let distance = cumulative[e] - cumulative[s]
                let duration = points[e].timestamp.timeIntervalSince(points[s].timestamp)
                let slice = altitudes[s...e]
                runs.append(RunSummary(
                    number: runs.count + 1,
                    startIndex: s,
                    endIndex: e,
                    startDate: points[s].timestamp,
                    endDate: points[e].timestamp,
                    distance: distance,
                    verticalDrop: max(0, altitudes[s] - altitudes[e]),
                    maxSpeed: speeds[s...e].max() ?? 0,
                    averageSpeed: duration > 0 ? distance / duration : 0,
                    topAltitude: slice.max() ?? altitudes[s],
                    bottomAltitude: slice.min() ?? altitudes[e]
                ))
            case .lift:
                lifts.append(LiftSummary(
                    startIndex: s,
                    endIndex: e,
                    startDate: points[s].timestamp,
                    endDate: points[e].timestamp,
                    verticalGain: max(0, altitudes[e] - altitudes[s])
                ))
            }
        }

        return TrackAnalysis(
            points: points,
            smoothedAltitudes: altitudes,
            speeds: speeds,
            segments: segments,
            runs: runs,
            lifts: lifts,
            currentDirection: detector.direction,
            totalDistance: cumulative.last ?? 0
        )
    }

    /// Vitesse par point, débarrassée des pics GPS.
    ///
    /// Utilise la vitesse Doppler fournie par le GPS quand elle est fiable, sinon
    /// la calcule à partir du point précédent ; puis applique un filtre médian
    /// sur 3 points pour éliminer les valeurs aberrantes isolées.
    public static func filteredSpeeds(_ points: [TrackPoint]) -> [Double] {
        var raw = [Double](repeating: 0, count: points.count)
        for i in points.indices {
            let p = points[i]
            var value: Double
            if p.speed >= 0, p.horizontalAccuracy >= 0, p.horizontalAccuracy <= maximumAccuracy {
                value = p.speed
            } else if i > 0 {
                let dt = p.timestamp.timeIntervalSince(points[i - 1].timestamp)
                value = (dt > 0 && dt <= 10) ? Geo.distance(points[i - 1], p) / dt : 0
            } else {
                value = 0
            }
            if value > maximumPlausibleSpeed || !value.isFinite {
                value = i > 0 ? raw[i - 1] : 0
            }
            raw[i] = value
        }
        guard raw.count >= 3 else { return raw }
        var filtered = raw
        for i in 1..<(raw.count - 1) {
            let a = raw[i - 1], b = raw[i], c = raw[i + 1]
            filtered[i] = max(min(a, b), min(max(a, b), c))
        }
        return filtered
    }

    /// Distance cumulée (m) à chaque point, en ignorant les sauts GPS.
    static func cumulativeDistances(_ points: [TrackPoint]) -> [Double] {
        var result = [Double](repeating: 0, count: points.count)
        var total = 0.0
        for i in points.indices.dropFirst() {
            let a = points[i - 1], b = points[i]
            let dt = b.timestamp.timeIntervalSince(a.timestamp)
            let d = Geo.distance(a, b)
            let accurate = b.horizontalAccuracy >= 0 && b.horizontalAccuracy <= maximumAccuracy * 2
            if accurate, dt > 0, d / dt <= maximumPlausibleSpeed {
                total += d
            }
            result[i] = total
        }
        return result
    }
}
