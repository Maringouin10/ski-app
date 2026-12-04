import Foundation

/// Phase de la séance affichée en direct.
enum SkiPhase: String, Codable, Hashable {
    case descending
    case lift
    case stopped
    case moving
    case paused

    var label: String {
        switch self {
        case .descending: "En descente"
        case .lift: "Remontée"
        case .stopped: "À l'arrêt"
        case .moving: "En mouvement"
        case .paused: "En pause"
        }
    }

    var symbol: String {
        switch self {
        case .descending: "figure.skiing.downhill"
        case .lift: "cablecar.fill"
        case .stopped: "hand.raised.fill"
        case .moving: "figure.walk"
        case .paused: "pause.fill"
        }
    }
}
