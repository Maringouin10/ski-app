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
    /// Longueur en mètres (calculée une fois).
    public let length: Double

    public init(id: Int, name: String?, ref: String?, difficulty: Difficulty, isClosed: Bool, path: [Coordinate]) {
        self.id = id
        self.name = name
        self.ref = ref
        self.difficulty = difficulty
        self.isClosed = isClosed
        self.path = path
        self.length = Geo.length(of: path)
    }

    public var level: Level { difficulty.level }
    public var midpoint: Coordinate { path[path.count / 2] }
}

public struct Lift: Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String?
    public let kind: String
    public let path: [Coordinate]
    public let length: Double

    public init(id: Int, name: String?, kind: String, path: [Coordinate]) {
        self.id = id
        self.name = name
        self.kind = kind
        self.path = path
        self.length = Geo.length(of: path)
    }

    public var midpoint: Coordinate { path.isEmpty ? Coordinate(latitude: 0, longitude: 0) : path[path.count / 2] }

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
    public let length: Double
    /// Le plus long segment, sur lequel on pose l'étiquette.
    public let labelPiste: Piste

    public init(id: String, name: String, level: Level, isClosed: Bool, pistes: [Piste]) {
        self.id = id
        self.name = name
        self.level = level
        self.isClosed = isClosed
        self.pistes = pistes
        self.length = pistes.reduce(0) { $0 + $1.length }
        self.labelPiste = pistes.max { $0.length < $1.length } ?? pistes[0]
    }
}

public struct ResortMap: Identifiable, Sendable {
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
    public let contours: [ContourLine]
    /// Ombrage du relief, pour le mode relief de la carte.
    public let shading: [ShadingZone]

    /// Pistes regroupées par nom (calculé une fois : la carte le lit à chaque affichage).
    public let pisteGroups: [PisteGroup]
    /// Pistes ouvertes et damées : sans les hors-piste ni les pistes fermées.
    public let totalPisteLength: Double
    public let openPisteCount: Int

    public init(
        id: String, name: String, region: String, center: Coordinate, cameraDistance: Double,
        attribution: String, pistes: [Piste], lifts: [Lift],
        contours: [ContourLine] = [], shading: [ShadingZone] = []
    ) {
        self.id = id
        self.name = name
        self.region = region
        self.center = center
        self.cameraDistance = cameraDistance
        self.attribution = attribution
        self.pistes = pistes
        self.lifts = lifts
        self.contours = contours
        self.shading = shading

        var order: [String] = []
        var buckets: [String: [Piste]] = [:]
        for piste in pistes {
            let key = piste.name.map { "\($0)|\(piste.level.rawValue)" } ?? "id\(piste.id)"
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(piste)
        }
        let groups = order.map { key -> PisteGroup in
            let group = buckets[key]!
            return PisteGroup(
                id: key,
                name: group[0].name ?? "Piste sans nom",
                level: group[0].level,
                isClosed: group.allSatisfy(\.isClosed),
                pistes: group
            )
        }
        self.pisteGroups = groups
        self.totalPisteLength = pistes.filter { !$0.isClosed && $0.level != .freeride }.reduce(0) { $0 + $1.length }
        self.openPisteCount = groups.filter { !$0.isClosed && $0.level != .freeride }.count
    }

    /// Même station avec son relief.
    func withTerrain(contours: [ContourLine], shading: [ShadingZone]) -> ResortMap {
        ResortMap(
            id: id, name: name, region: region, center: center, cameraDistance: cameraDistance,
            attribution: attribution, pistes: pistes, lifts: lifts, contours: contours, shading: shading
        )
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

    let id: String
    let name: String
    let region: String
    let center: [Double]
    let cameraDistance: Double
    let attribution: String
    let pistes: [PisteFile]
    let lifts: [LiftFile]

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
            }
        )
    }
}

/// Relief d'une station (fichier séparé, plus lourd : on ne le charge que pour la carte).
private struct TerrainFile: Decodable {
    struct ContourFile: Decodable {
        let e: Int
        let major: Bool
        let p: [[Double]]
    }

    struct ShadingFile: Decodable {
        let s: Int
        let r: [[[Double]]]
    }

    let contours: [ContourFile]
    let shading: [ShadingFile]
}

public enum ResortCatalog {
    /// Une station = un fichier `<id>.json` (+ `<id>-terrain.json`) dans Resources.
    private static let ids = ["bromont", "orford", "stbruno"]

    /// Stations sans leur relief : se charge en quelques millisecondes.
    /// Suffit pour reconnaître les pistes d'une séance.
    public static let withoutTerrain: [ResortMap] = ids.compactMap { load($0, includeTerrain: false) }

    /// Stations avec relief (courbes de niveau, ombrage) : pour la carte.
    /// À appeler hors du thread principal la première fois.
    public static let all: [ResortMap] = ids.compactMap { load($0, includeTerrain: true) }

    public static func load(_ id: String, includeTerrain: Bool = true) -> ResortMap? {
        guard let url = Bundle.module.url(forResource: id, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(ResortFile.self, from: data)
        else { return nil }
        let resort = file.resort
        guard includeTerrain,
              let terrainURL = Bundle.module.url(forResource: "\(id)-terrain", withExtension: "json"),
              let terrainData = try? Data(contentsOf: terrainURL),
              let terrain = try? JSONDecoder().decode(TerrainFile.self, from: terrainData)
        else { return resort }
        return resort.withTerrain(
            contours: terrain.contours.filter { $0.p.count >= 2 }.map {
                ContourLine(elevation: $0.e, isMajor: $0.major, path: $0.p.map(Coordinate.init(pair:)))
            },
            shading: terrain.shading.map {
                ShadingZone(level: $0.s, rings: $0.r.map { $0.map(Coordinate.init(pair:)) })
            }
        )
    }
}
