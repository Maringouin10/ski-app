import Foundation

public struct Coordinate: Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// Difficulté d'une piste, selon la convention OpenStreetMap.
public enum Difficulty: String, Codable, Sendable, CaseIterable {
    case novice, easy, intermediate, advanced, expert, freeride

    public var level: Level {
        switch self {
        case .novice, .easy: .green
        case .intermediate: .blue
        case .advanced: .black
        case .expert: .doubleBlack
        case .freeride: .freeride
        }
    }
}

/// Catégorie affichée sur la carte (couleur de la piste).
public enum Level: String, Sendable, CaseIterable, Hashable {
    case green, blue, black, doubleBlack, freeride

    public var label: String {
        switch self {
        case .green: "Verte"
        case .blue: "Bleue"
        case .black: "Noire"
        case .doubleBlack: "Double noire"
        case .freeride: "Hors-piste"
        }
    }

    /// Nom d'un symbole SF correspondant à la forme sur les panneaux (●, ■, ◆).
    public var symbol: String {
        switch self {
        case .green: "circle.fill"
        case .blue: "square.fill"
        case .black: "diamond.fill"
        case .doubleBlack: "diamond.inset.filled"
        case .freeride: "tree.fill"
        }
    }
}

/// Courbe de niveau (relief).
public struct ContourLine: Hashable, Sendable {
    /// Altitude en mètres.
    public let elevation: Int
    /// Courbe maîtresse (tous les 50 m), affichée plus marquée et de loin.
    public let isMajor: Bool
    public let path: [Coordinate]
    public var midpoint: Coordinate { path[path.count / 2] }
}

/// Zone d'ombre du relief (polygone à poser sur la carte).
/// Les zones de niveaux 1 à 4 se superposent : plus il y en a, plus c'est sombre.
public struct ShadingZone: Hashable, Sendable {
    public let level: Int
    /// Premier anneau = contour extérieur, les suivants = trous.
    public let rings: [[Coordinate]]
}

/// Un segment de piste (une « way » OpenStreetMap).
public struct Piste: Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String?
    public let ref: String?
    public let difficulty: Difficulty
    public let isClosed: Bool
    public let path: [Coordinate]

    /// Longueur en mètres.
    public var length: Double { Geo.length(of: path) }
    public var level: Level { difficulty.level }
    public var midpoint: Coordinate { path[path.count / 2] }
}

public struct Lift: Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String?
    public let kind: String
    public let path: [Coordinate]

    public var length: Double { Geo.length(of: path) }
    public var midpoint: Coordinate { path[path.count / 2] }

    public var kindLabel: String {
        switch kind {
        case "chair_lift": "Télésiège"
        case "mixed_lift": "Télécabine / télésiège"
        case "gondola", "cable_car": "Télécabine"
        case "magic_carpet": "Tapis magique"
        case "t-bar", "j-bar", "platter", "drag_lift", "rope_tow": "Remonte-pente"
        case "funicular": "Funiculaire"
        default: "Remontée"
        }
    }

    /// Nom affichable : « Mt Soleil » plutôt que « 2 (Mt Soleil) ».
    public var displayName: String {
        guard let name else { return kindLabel }
        if let open = name.firstIndex(of: "("), let close = name.lastIndex(of: ")"), open < close {
            let inside = name[name.index(after: open)..<close].trimmingCharacters(in: .whitespaces)
            if !inside.isEmpty { return inside }
        }
        return name
    }

    /// Numéro de la remontée sur le plan (« 2 » dans « 2 (Mt Soleil) »).
    public var number: String? {
        guard let name, let open = name.firstIndex(of: "(") else { return nil }
        let prefix = name[..<open].trimmingCharacters(in: .whitespaces)
        return prefix.isEmpty ? nil : prefix
    }
}

/// Toutes les portions de piste qui portent le même nom et la même difficulté.
public struct PisteGroup: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let level: Level
    public let isClosed: Bool
    public let pistes: [Piste]

    public var length: Double { pistes.reduce(0) { $0 + $1.length } }
    /// Le plus long segment, sur lequel on pose l'étiquette.
    public var labelPiste: Piste { pistes.max { $0.length < $1.length } ?? pistes[0] }
}

public struct ResortMap: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let region: String
    public let center: Coordinate
    /// Distance de la caméra (m) qui cadre toute la station.
    public let cameraDistance: Double
    public let attribution: String
    public let pistes: [Piste]
    public let lifts: [Lift]
    /// Courbes de niveau, pour le mode relief de la carte.
    public var contours: [ContourLine] = []
    /// Ombrage du relief, pour le mode relief de la carte.
    public var shading: [ShadingZone] = []

    public var pisteGroups: [PisteGroup] {
        var order: [String] = []
        var buckets: [String: [Piste]] = [:]
        for piste in pistes {
            let key = piste.name.map { "\($0)|\(piste.level.rawValue)" } ?? "id\(piste.id)"
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(piste)
        }
        return order.map { key in
            let group = buckets[key]!
            return PisteGroup(
                id: key,
                name: group[0].name ?? "Piste sans nom",
                level: group[0].level,
                isClosed: group.allSatisfy(\.isClosed),
                pistes: group
            )
        }
    }

    /// Pistes ouvertes et damées : sans les hors-piste ni les pistes fermées.
    private var openPistes: [Piste] { pistes.filter { !$0.isClosed && $0.level != .freeride } }

    public var totalPisteLength: Double { openPistes.reduce(0) { $0 + $1.length } }

    public var openPisteCount: Int {
        pisteGroups.filter { !$0.isClosed && $0.level != .freeride }.count
    }
}

// MARK: - Chargement

extension Coordinate {
    fileprivate init(pair: [Double]) {
        self.init(latitude: pair[0], longitude: pair[1])
    }
}

private struct ResortFile: Decodable {
    struct PisteFile: Decodable {
        let id: Int
        let name: String?
        let ref: String?
        let d: Difficulty
        let closed: Bool?
        let p: [[Double]]
    }

    struct LiftFile: Decodable {
        let id: Int
        let name: String?
        let kind: String
        let p: [[Double]]
    }

    struct ContourFile: Decodable {
        let e: Int
        let major: Bool
        let p: [[Double]]
    }

    struct ShadingFile: Decodable {
        let s: Int
        let r: [[[Double]]]
    }

    let id: String
    let name: String
    let region: String
    let center: [Double]
    let cameraDistance: Double
    let attribution: String
    let pistes: [PisteFile]
    let lifts: [LiftFile]
    let contours: [ContourFile]?
    let shading: [ShadingFile]?

    var resort: ResortMap {
        ResortMap(
            id: id,
            name: name,
            region: region,
            center: Coordinate(pair: center),
            cameraDistance: cameraDistance,
            attribution: attribution,
            pistes: pistes.filter { $0.p.count >= 2 }.map {
                Piste(id: $0.id, name: $0.name, ref: $0.ref, difficulty: $0.d,
                      isClosed: $0.closed ?? false, path: $0.p.map(Coordinate.init(pair:)))
            },
            lifts: lifts.filter { $0.p.count >= 2 }.map {
                Lift(id: $0.id, name: $0.name, kind: $0.kind, path: $0.p.map(Coordinate.init(pair:)))
            },
            contours: (contours ?? []).filter { $0.p.count >= 2 }.map {
                ContourLine(elevation: $0.e, isMajor: $0.major, path: $0.p.map(Coordinate.init(pair:)))
            },
            shading: (shading ?? []).map {
                ShadingZone(level: $0.s, rings: $0.r.map { $0.map(Coordinate.init(pair:)) })
            }
        )
    }
}

public enum ResortCatalog {
    /// Stations disponibles (pour l'instant : Bromont).
    public static let all: [ResortMap] = ["bromont"].compactMap(load)

    public static func load(_ id: String) -> ResortMap? {
        guard let url = Bundle.module.url(forResource: id, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(ResortFile.self, from: data)
        else { return nil }
        return file.resort
    }
}
