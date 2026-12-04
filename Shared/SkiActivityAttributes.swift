import ActivityKit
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

/// Live Activity (écran verrouillé + Dynamic Island) pendant l'enregistrement.
struct SkiActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var runCount: Int
        /// Vitesses en km/h.
        var speedKmh: Double
        var maxSpeedKmh: Double
        /// Dénivelé négatif en mètres.
        var verticalDrop: Double
        /// Distance skiée en mètres.
        var skiDistance: Double
        var phase: SkiPhase
        var isPaused: Bool
        /// Date fictive telle que `maintenant - timerStart` = temps actif.
        /// Permet au système d'animer le chrono sans mise à jour.
        var timerStart: Date
        /// Temps actif figé, affiché pendant une pause.
        var elapsed: TimeInterval
    }

    var startDate: Date
}
