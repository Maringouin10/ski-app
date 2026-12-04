import Foundation

public enum Geo {
    public static let earthRadius = 6_371_000.0

    /// Distance de grand cercle (haversine) en mètres.
    public static func distance(_ a: TrackPoint, _ b: TrackPoint) -> Double {
        distance(lat1: a.latitude, lon1: a.longitude, lat2: b.latitude, lon2: b.longitude)
    }

    public static func distance(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let p1 = lat1 * .pi / 180
        let p2 = lat2 * .pi / 180
        let dLat = p2 - p1
        let dLon = (lon2 - lon1) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(p1) * cos(p2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }
}

extension Geo {
    /// Longueur (m) d'un tracé.
    public static func length(of path: [Coordinate]) -> Double {
        zip(path, path.dropFirst()).reduce(0) {
            $0 + distance(lat1: $1.0.latitude, lon1: $1.0.longitude, lat2: $1.1.latitude, lon2: $1.1.longitude)
        }
    }
}
