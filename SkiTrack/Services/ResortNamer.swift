import CoreLocation
import SkiCore

/// Donne un nom à la séance à partir du lieu (ex. « Tignes »).
enum ResortNamer {
    static func name(for points: [TrackPoint]) async -> String? {
        guard !points.isEmpty else { return nil }
        let middle = points[points.count / 2]
        let placemarks = try? await CLGeocoder().reverseGeocodeLocation(
            middle.location,
            preferredLocale: Locale(identifier: "fr_FR")
        )
        guard let placemark = placemarks?.first else { return nil }
        return placemark.locality ?? placemark.subAdministrativeArea ?? placemark.name
    }
}
