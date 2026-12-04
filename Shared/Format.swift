import Foundation

/// Mise en forme des valeurs (unités métriques, conventions françaises).
enum Format {
    private static func formatter(decimals: Int) -> NumberFormatter {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.numberStyle = .decimal
        f.minimumFractionDigits = decimals
        f.maximumFractionDigits = decimals
        return f
    }

    private static let integer = formatter(decimals: 0)
    private static let oneDecimal = formatter(decimals: 1)

    static func kmh(_ metersPerSecond: Double) -> Double { max(0, metersPerSecond) * 3.6 }

    /// Vitesse en km/h, sans l'unité.
    static func speed(_ metersPerSecond: Double, decimals: Int = 0) -> String {
        number(kmh(metersPerSecond), decimals: decimals)
    }

    /// Mètres, sans l'unité : « 1 234 ».
    static func meters(_ meters: Double) -> String {
        number(meters.rounded(), decimals: 0)
    }

    /// Kilomètres, sans l'unité : « 12,3 ».
    static func kilometers(_ meters: Double) -> String {
        number(meters / 1000, decimals: 1)
    }

    static func number(_ value: Double, decimals: Int = 0) -> String {
        let f = decimals == 0 ? integer : oneDecimal
        return f.string(from: NSNumber(value: value.isFinite ? value : 0)) ?? "0"
    }

    /// Durée lisible : « 2 h 05 », « 14 min », « 42 s ».
    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds).rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d h %02d", h, m) }
        if m > 0 { return "\(m) min" }
        return "\(s) s"
    }

    /// Chrono : « 1:02:03 » ou « 12:34 ».
    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
