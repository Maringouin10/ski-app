import SwiftUI

/// Palette de l'app (thème sombre façon montagne de nuit).
enum Theme {
    static let background = Color(red: 0.04, green: 0.07, blue: 0.13)
    static let card = Color(red: 0.08, green: 0.12, blue: 0.20)
    static let cardRaised = Color(red: 0.11, green: 0.16, blue: 0.26)
    static let cardBorder = Color.white.opacity(0.07)

    static let ice = Color(red: 0.36, green: 0.78, blue: 0.98)
    static let deep = Color(red: 0.23, green: 0.42, blue: 0.98)
    static let speed = Color(red: 1.00, green: 0.56, blue: 0.26)
    static let vertical = Color(red: 0.62, green: 0.50, blue: 1.00)
    static let distance = Color(red: 0.30, green: 0.86, blue: 0.66)
    static let altitude = Color(red: 0.98, green: 0.80, blue: 0.30)
    static let heart = Color(red: 1.00, green: 0.34, blue: 0.43)
    static let lift = Color.white.opacity(0.45)
    static let danger = Color(red: 1.00, green: 0.33, blue: 0.36)

    static let accentGradient = LinearGradient(
        colors: [ice, deep],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}
