import Foundation

/// Portion d'une descente passée sur une même piste.
public struct RunPisteSegment: Identifiable, Hashable, Sendable {
    public var id: String { "\(groupID)@\(startIndex)" }
    public let groupID: String
    public let name: String
    public let level: Level
    /// Index (dans la trace) du début et de la fin de la portion.
    public let startIndex: Int
    public let endIndex: Int
    /// Mètres skiés sur cette piste.
    public let distance: Double
    /// Dénivelé négatif sur cette piste, en mètres.
    public let verticalDrop: Double
    /// m/s
    public let maxSpeed: Double
}

/// Les pistes sur lesquelles une descente est passée, dans l'ordre.
public struct PisteMatch: Hashable, Sendable {
    public let segments: [RunPisteSegment]
    /// Part de la descente (0–1) qui suit une piste connue.
    public let coverage: Double

    /// Piste sur laquelle on a skié le plus longtemps.
    public var main: RunPisteSegment { segments.max { $0.distance < $1.distance } ?? segments[0] }
    public var level: Level { main.level }

    /// « Brome », ou « Brome puis Saskatoon » quand on a changé de piste en route.
    public var title: String {
        let names = segments.map(\.name)
        guard names.count > 3 else { return names.joined(separator: " puis ") }
        return names.prefix(3).joined(separator: " puis ") + " +\(names.count - 3)"
    }
}

/// Retrouve sur quelle piste de la station chaque descente a eu lieu.
///
/// Pour chaque point GPS on cherche la piste la plus proche (à moins de
/// `maxOffset` mètres). Quand deux pistes sont presque aussi proches (elles se
/// croisent ou se longent) on garde celle qu'on suivait déjà. Les portions
/// trop courtes sont ensuite absorbées par leurs voisines : un croisement de
/// quelques mètres ne compte pas comme un changement de piste.
public struct PisteMatcher: Sendable {
    /// Écart maximum (m) entre le GPS et la piste.
    public var maxOffset = 40.0
    /// Avantage (m) donné à la piste qu'on suivait déjà.
    public var stickiness = 12.0
    /// Une portion plus courte que ça (m) est absorbée par sa voisine…
    public var minimumSegment = 80.0
    /// …ou plus courte que cette part de la descente.
    public var minimumShare = 0.12
    /// En dessous de cette part de descente reconnue, on ne donne pas de nom.
    public var minimumCoverage = 0.5

    private struct Segment {
        var ax, ay, bx, by: Double
        var group: Int
    }

    private let groups: [PisteGroup]
    private let segments: [Segment]
    private let lat0: Double
    private let lon0: Double
    private let lonScale: Double

    public init(resort: ResortMap) {
        // Une piste fermée n'est pas skiée.
        let groups = resort.pisteGroups.filter { !$0.isClosed }
        let lat0 = resort.center.latitude
        let lon0 = resort.center.longitude
        let lonScale = cos(lat0 * .pi / 180) * 111_320

        var list: [Segment] = []
        for (index, group) in groups.enumerated() {
            for piste in group.pistes {
                let xy = piste.path.map { (($0.longitude - lon0) * lonScale, ($0.latitude - lat0) * 110_574) }
                for (a, b) in zip(xy, xy.dropFirst()) {
                    list.append(Segment(ax: a.0, ay: a.1, bx: b.0, by: b.1, group: index))
                }
            }
        }
        self.groups = groups
        self.lat0 = lat0
        self.lon0 = lon0
        self.lonScale = lonScale
        self.segments = list
    }

    /// Résultat pour chaque descente de la trace, par numéro de descente.
    public func matches(for analysis: TrackAnalysis) -> [Int: PisteMatch] {
        var result: [Int: PisteMatch] = [:]
        for run in analysis.runs {
            if let match = match(run: run, in: analysis) { result[run.number] = match }
        }
        return result
    }

    public func match(run: RunSummary, in analysis: TrackAnalysis) -> PisteMatch? {
        guard !groups.isEmpty, run.endIndex > run.startIndex else { return nil }
        let points = analysis.points
        let first = run.startIndex
        let last = run.endIndex

        // 1. Piste la plus proche de chaque point.
        var labels = [Int](repeating: -1, count: last - first + 1)
        var best = [Double](repeating: .infinity, count: groups.count)
        var previous = -1
        for i in first...last {
            for g in best.indices { best[g] = .infinity }
            let x = (points[i].longitude - lon0) * lonScale
            let y = (points[i].latitude - lat0) * 110_574
            for s in segments {
                let d = Self.squaredDistance(px: x, py: y, s)
                if d < best[s.group] { best[s.group] = d }
            }
            guard let nearest = best.indices.min(by: { best[$0] < best[$1] }),
                  best[nearest].squareRoot() <= maxOffset
            else { continue }
            var chosen = nearest
            if previous >= 0, best[previous].squareRoot() <= best[nearest].squareRoot() + stickiness {
                chosen = previous
            }
            labels[i - first] = chosen
            previous = chosen
        }

        // 2. Regroupe les points consécutifs de même piste.
        struct Block {
            var label: Int
            var start: Int
            var end: Int
            var distance: Double
        }
        var blocks: [Block] = []
        for i in first...last {
            let label = labels[i - first]
            let step = i > first ? Geo.distance(points[i - 1], points[i]) : 0
            if var current = blocks.last, current.label == label {
                current.end = i
                current.distance += step
                blocks[blocks.count - 1] = current
            } else {
                blocks.append(Block(label: label, start: i, end: i, distance: step))
            }
        }

        // 3. Les portions trop courtes sont absorbées par leur plus longue voisine.
        let total = blocks.reduce(0) { $0 + $1.distance }
        guard total > 0 else { return nil }
        let threshold = max(minimumSegment, total * minimumShare)
        while blocks.count > 1,
              let index = blocks.indices.filter({ blocks[$0].distance < threshold })
                .min(by: { blocks[$0].distance < blocks[$1].distance }) {
            let neighbors = [index - 1, index + 1].filter { blocks.indices.contains($0) }
            let target = neighbors.max { blocks[$0].distance < blocks[$1].distance }!
            blocks[target].start = min(blocks[target].start, blocks[index].start)
            blocks[target].end = max(blocks[target].end, blocks[index].end)
            blocks[target].distance += blocks[index].distance
            blocks.remove(at: index)
            // Deux voisines de même piste se rejoignent.
            var merged: [Block] = []
            for block in blocks {
                if var tail = merged.last, tail.label == block.label {
                    tail.end = block.end
                    tail.distance += block.distance
                    merged[merged.count - 1] = tail
                } else {
                    merged.append(block)
                }
            }
            blocks = merged
        }

        // 4. Ne garde que les portions reconnues (sans les trous « hors piste »).
        var known = blocks.filter { $0.label >= 0 }
        let matched = known.reduce(0) { $0 + $1.distance }
        guard !known.isEmpty, matched / total >= minimumCoverage else { return nil }

        var joined: [Block] = []
        for block in known {
            if var tail = joined.last, tail.label == block.label {
                tail.end = block.end
                tail.distance += block.distance
                joined[joined.count - 1] = tail
            } else {
                joined.append(block)
            }
        }
        known = joined

        let altitudes = analysis.smoothedAltitudes
        let speeds = analysis.speeds
        let result = known.map { block -> RunPisteSegment in
            let group = groups[block.label]
            return RunPisteSegment(
                groupID: group.id,
                name: group.name,
                level: group.level,
                startIndex: block.start,
                endIndex: block.end,
                distance: block.distance,
                verticalDrop: max(0, altitudes[block.start] - altitudes[block.end]),
                maxSpeed: speeds[block.start...block.end].max() ?? 0
            )
        }
        return PisteMatch(segments: result, coverage: matched / total)
    }

    private static func squaredDistance(px: Double, py: Double, _ s: Segment) -> Double {
        let dx = s.bx - s.ax
        let dy = s.by - s.ay
        let lengthSquared = dx * dx + dy * dy
        var t = lengthSquared > 0 ? ((px - s.ax) * dx + (py - s.ay) * dy) / lengthSquared : 0
        t = min(1, max(0, t))
        let cx = s.ax + t * dx - px
        let cy = s.ay + t * dy - py
        return cx * cx + cy * cy
    }
}

// MARK: - Statistiques par piste

public struct PisteStat: Identifiable, Hashable, Sendable {
    public var id: String { groupID }
    public let groupID: String
    public let name: String
    public let level: Level
    /// Nombre de descentes qui sont passées par cette piste.
    public var runs: Int
    /// Mètres skiés sur cette piste, toutes descentes confondues.
    public var distance: Double
    /// Dénivelé total descendu sur cette piste (m).
    public var verticalDrop: Double
    /// m/s
    public var maxSpeed: Double
}

public struct PisteStatistics: Sendable {
    /// Du plus descendu au moins descendu.
    public let pistes: [PisteStat]

    public init(matches: [PisteMatch]) {
        var stats: [String: PisteStat] = [:]
        var order: [String] = []
        for match in matches {
            var seenInRun = Set<String>()
            for segment in match.segments {
                if stats[segment.groupID] == nil {
                    order.append(segment.groupID)
                    stats[segment.groupID] = PisteStat(
                        groupID: segment.groupID, name: segment.name, level: segment.level,
                        runs: 0, distance: 0, verticalDrop: 0, maxSpeed: 0
                    )
                }
                if seenInRun.insert(segment.groupID).inserted { stats[segment.groupID]!.runs += 1 }
                stats[segment.groupID]!.distance += segment.distance
                stats[segment.groupID]!.verticalDrop += segment.verticalDrop
                stats[segment.groupID]!.maxSpeed = max(stats[segment.groupID]!.maxSpeed, segment.maxSpeed)
            }
        }
        pistes = order.compactMap { stats[$0] }.sorted {
            ($0.runs, $0.verticalDrop) > ($1.runs, $1.verticalDrop)
        }
    }

    public var mostDescended: PisteStat? { pistes.first }
    public var fastest: PisteStat? { pistes.max { $0.maxSpeed < $1.maxSpeed } }
    public var biggestDrop: PisteStat? { pistes.max { $0.verticalDrop < $1.verticalDrop } }
}

extension ResortCatalog {
    /// La station dont le domaine contient ce point (à `radius` mètres de son centre).
    public static func resort(near point: Coordinate, within radius: Double = 5_000) -> ResortMap? {
        withoutTerrain
            .map { ($0, Geo.distance(lat1: $0.center.latitude, lon1: $0.center.longitude, lat2: point.latitude, lon2: point.longitude)) }
            .filter { $0.1 <= radius }
            .min { $0.1 < $1.1 }?.0
    }
}
