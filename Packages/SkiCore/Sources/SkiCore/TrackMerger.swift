import Foundation

/// Fusionne deux traces de la même journée (iPhone + Apple Watch).
public enum TrackMerger {
    /// La trace principale est gardée telle quelle ; les points de la trace
    /// secondaire ne servent qu'à boucher ses trous (pas de point principal à
    /// moins de `gapThreshold / 2` secondes).
    ///
    /// Les altitudes des deux appareils peuvent différer de quelques dizaines de
    /// mètres : la trace secondaire est recalée sur la principale (écart médian
    /// sur les moments où les deux existent) pour éviter de fausses descentes
    /// aux raccords.
    public static func merge(
        primary: [TrackPoint],
        secondary: [TrackPoint],
        gapThreshold: TimeInterval = 10
    ) -> [TrackPoint] {
        let base = primary.sorted { $0.timestamp < $1.timestamp }
        let extra = secondary.sorted { $0.timestamp < $1.timestamp }
        guard !base.isEmpty else { return extra }
        guard !extra.isEmpty else { return base }

        let times = base.map { $0.timestamp.timeIntervalSinceReferenceDate }

        var offsets: [Double] = []
        var candidates: [TrackPoint] = []
        for point in extra {
            let t = point.timestamp.timeIntervalSinceReferenceDate
            let nearest = nearestIndex(in: times, to: t)
            let gap = abs(times[nearest] - t)
            if gap <= 2 {
                offsets.append(base[nearest].altitude - point.altitude)
            }
            if gap > gapThreshold / 2 {
                candidates.append(point)
            }
        }
        guard !candidates.isEmpty else { return base }

        let offset = median(offsets) ?? 0
        let shifted = candidates.map { point -> TrackPoint in
            var p = point
            p.altitude += offset
            return p
        }
        return (base + shifted).sorted { $0.timestamp < $1.timestamp }
    }

    /// Durée (s) pendant laquelle deux intervalles se chevauchent.
    public static func overlap(_ a: ClosedRange<Date>, _ b: ClosedRange<Date>) -> TimeInterval {
        let start = max(a.lowerBound, b.lowerBound)
        let end = min(a.upperBound, b.upperBound)
        return max(0, end.timeIntervalSince(start))
    }

    /// Vrai si les deux séances correspondent à la même journée de ski :
    /// elles se chevauchent sur au moins 30 % de la plus courte.
    public static func isSameOuting(_ a: ClosedRange<Date>, _ b: ClosedRange<Date>) -> Bool {
        let shared = overlap(a, b)
        let shortest = min(a.upperBound.timeIntervalSince(a.lowerBound), b.upperBound.timeIntervalSince(b.lowerBound))
        guard shortest > 0 else { return shared > 0 }
        return shared / shortest >= 0.3
    }

    static func nearestIndex(in sorted: [Double], to value: Double) -> Int {
        var low = 0
        var high = sorted.count - 1
        while low < high {
            let mid = (low + high) / 2
            if sorted[mid] < value { low = mid + 1 } else { high = mid }
        }
        if low > 0, abs(sorted[low - 1] - value) <= abs(sorted[low] - value) {
            return low - 1
        }
        return low
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }
}
