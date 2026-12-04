import CoreLocation
import SkiCore

extension TrackPoint {
    /// - Parameter altitude: altitude barométrique, plus précise que celle du GPS.
    init(location: CLLocation, altitude: Double? = nil, source: Source) {
        self.init(
            timestamp: location.timestamp,
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            altitude: altitude ?? location.altitude,
            speed: location.speed,
            horizontalAccuracy: location.horizontalAccuracy,
            source: source
        )
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var location: CLLocation {
        CLLocation(
            coordinate: coordinate,
            altitude: altitude,
            horizontalAccuracy: horizontalAccuracy,
            verticalAccuracy: 10,
            course: -1,
            speed: speed,
            timestamp: timestamp
        )
    }
}

extension TrackAnalysis {
    /// Coordonnées entre deux index, sous-échantillonnées pour la carte.
    func coordinates(from start: Int = 0, to end: Int? = nil, maxCount: Int = 400) -> [CLLocationCoordinate2D] {
        guard !points.isEmpty else { return [] }
        let last = min(end ?? points.count - 1, points.count - 1)
        guard start <= last else { return [] }
        let step = max(1, (last - start + 1) / maxCount)
        var result = stride(from: start, through: last, by: step).map { points[$0].coordinate }
        if (last - start) % step != 0 { result.append(points[last].coordinate) }
        return result
    }
}
