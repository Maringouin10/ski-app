import Foundation

/// Un point GPS enregistré pendant une séance.
public struct TrackPoint: Codable, Hashable, Sendable {
    public enum Source: String, Codable, Sendable {
        case phone
        case watch
    }

    public var timestamp: Date
    public var latitude: Double
    public var longitude: Double
    /// Altitude en mètres (baromètre si disponible, sinon GPS).
    public var altitude: Double
    /// Vitesse en m/s, négative si inconnue.
    public var speed: Double
    /// Précision horizontale en mètres, négative si invalide.
    public var horizontalAccuracy: Double
    public var source: Source

    public init(
        timestamp: Date,
        latitude: Double,
        longitude: Double,
        altitude: Double,
        speed: Double = -1,
        horizontalAccuracy: Double = 5,
        source: Source = .phone
    ) {
        self.timestamp = timestamp
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude
        self.speed = speed
        self.horizontalAccuracy = horizontalAccuracy
        self.source = source
    }

    // Clés courtes : une journée de ski fait ~20 000 points.
    private enum CodingKeys: String, CodingKey {
        case timestamp = "t"
        case latitude = "la"
        case longitude = "lo"
        case altitude = "al"
        case speed = "sp"
        case horizontalAccuracy = "ha"
        case source = "s"
    }
}

public enum TrackCoding {
    public static func encode(_ points: [TrackPoint]) -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return (try? encoder.encode(points)) ?? Data()
    }

    public static func decode(_ data: Data) -> [TrackPoint] {
        guard !data.isEmpty else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return (try? decoder.decode([TrackPoint].self, from: data)) ?? []
    }
}
