import Foundation

/// Sens de déplacement vertical courant.
public enum VerticalDirection: String, Sendable, Codable {
    case unknown
    case descending
    case ascending
}

/// Portion de la trace : une descente ou une remontée.
public struct Segment: Hashable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case run
        case lift
    }

    public var kind: Kind
    /// Index du premier point (inclus).
    public var startIndex: Int
    /// Index du dernier point (inclus).
    public var endIndex: Int

    public init(kind: Kind, startIndex: Int, endIndex: Int) {
        self.kind = kind
        self.startIndex = startIndex
        self.endIndex = endIndex
    }
}

/// Découpe une trace en descentes et remontées, point par point.
///
/// L'altitude est lissée, puis on cherche les sommets et les creux avec une
/// hystérésis : il faut remonter de `hysteresis` mètres depuis le point le plus
/// bas pour que la descente soit considérée comme terminée. Une petite bosse
/// au milieu d'une piste ne coupe donc pas la descente en deux.
///
/// Fonctionne en continu (enregistrement en direct) comme sur une trace complète.
public struct RunDetector: Sendable {
    public struct Configuration: Sendable, Hashable {
        /// Changement d'altitude (m) nécessaire pour valider un changement de sens.
        public var hysteresis: Double = 20
        /// Dénivelé minimum (m) pour qu'une portion compte comme une descente.
        public var minimumRunDrop: Double = 30
        /// Dénivelé minimum (m) pour qu'une portion compte comme une remontée.
        public var minimumLiftClimb: Double = 30
        /// Coefficient du lissage exponentiel de l'altitude (0–1).
        public var smoothingFactor: Double = 0.3
        /// En dessous de cette vitesse (m/s) on considère l'utilisateur à l'arrêt.
        public var stationarySpeed: Double = 1.0
        /// Deux descentes séparées par moins de ce temps, sans remontée entre les
        /// deux, sont fusionnées (bosse ou replat sur la piste).
        public var maximumRunMergeGap: TimeInterval = 150

        public init() {}
    }

    public let configuration: Configuration

    public private(set) var timestamps: [Date] = []
    public private(set) var smoothedAltitudes: [Double] = []
    public private(set) var speeds: [Double] = []
    public private(set) var closedSegments: [Segment] = []
    public private(set) var direction: VerticalDirection = .unknown

    private var segmentStart = 0
    private var extremeIndex = 0
    private var minIndex = 0
    private var maxIndex = 0

    public init(configuration: Configuration = .init()) {
        self.configuration = configuration
    }

    public var count: Int { smoothedAltitudes.count }

    public mutating func append(timestamp: Date, altitude: Double, speed: Double) {
        let i = smoothedAltitudes.count
        let smoothed: Double
        if let previous = smoothedAltitudes.last {
            smoothed = previous + configuration.smoothingFactor * (altitude - previous)
        } else {
            smoothed = altitude
        }
        timestamps.append(timestamp)
        smoothedAltitudes.append(smoothed)
        speeds.append(speed)

        let h = configuration.hysteresis
        let alt = smoothedAltitudes

        switch direction {
        case .unknown:
            if smoothed < alt[minIndex] { minIndex = i }
            if smoothed > alt[maxIndex] { maxIndex = i }
            if alt[maxIndex] - smoothed >= h {
                direction = .descending
                segmentStart = maxIndex
                extremeIndex = i
            } else if smoothed - alt[minIndex] >= h {
                direction = .ascending
                segmentStart = minIndex
                extremeIndex = i
            }

        case .descending:
            if smoothed <= alt[extremeIndex] {
                extremeIndex = i
            } else if smoothed - alt[extremeIndex] >= h {
                close(Segment(kind: .run, startIndex: segmentStart, endIndex: extremeIndex), into: &closedSegments)
                direction = .ascending
                segmentStart = extremeIndex
                extremeIndex = i
            }

        case .ascending:
            if smoothed >= alt[extremeIndex] {
                extremeIndex = i
            } else if alt[extremeIndex] - smoothed >= h {
                close(Segment(kind: .lift, startIndex: segmentStart, endIndex: extremeIndex), into: &closedSegments)
                direction = .descending
                segmentStart = extremeIndex
                extremeIndex = i
            }
        }
    }

    /// Segments terminés + le segment en cours s'il est déjà significatif,
    /// débarrassés des temps d'arrêt en début et fin.
    public var segments: [Segment] {
        var result = closedSegments
        if let open = openSegment {
            close(open, into: &result)
        }
        return result.compactMap(trimmed)
    }

    /// Segment en cours (pas encore terminé par un changement de sens).
    private var openSegment: Segment? {
        guard count > 0 else { return nil }
        switch direction {
        case .unknown:
            return nil
        case .descending:
            return Segment(kind: .run, startIndex: segmentStart, endIndex: extremeIndex)
        case .ascending:
            return Segment(kind: .lift, startIndex: segmentStart, endIndex: extremeIndex)
        }
    }

    private func close(_ segment: Segment, into list: inout [Segment]) {
        let alt = smoothedAltitudes
        switch segment.kind {
        case .run:
            // Pas de remontée depuis la dernière descente : c'est la même piste.
            if let last = list.last, last.kind == .run,
               timestamps[segment.startIndex].timeIntervalSince(timestamps[last.endIndex]) <= configuration.maximumRunMergeGap {
                list[list.count - 1].endIndex = segment.endIndex
                return
            }
            if alt[segment.startIndex] - alt[segment.endIndex] >= configuration.minimumRunDrop {
                list.append(segment)
            }
        case .lift:
            if alt[segment.endIndex] - alt[segment.startIndex] >= configuration.minimumLiftClimb {
                list.append(segment)
            }
        }
    }

    /// Retire les points à l'arrêt au début et à la fin d'un segment
    /// (attente en haut du télésiège, file d'attente en bas de piste…).
    private func trimmed(_ segment: Segment) -> Segment? {
        var start = segment.startIndex
        var end = segment.endIndex
        let still = configuration.stationarySpeed
        func isStill(_ i: Int) -> Bool { speeds[i] >= 0 && speeds[i] < still }
        while start < end, isStill(start) { start += 1 }
        while end > start, isStill(end) { end -= 1 }
        guard end > start else { return nil }
        return Segment(kind: segment.kind, startIndex: start, endIndex: end)
    }
}
