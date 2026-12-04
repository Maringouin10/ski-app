import SkiCore
import SwiftUI

/// Pastille de couleur d'une piste : ● verte, ■ bleue, ◆ noire…
struct LevelBadge: View {
    let level: Level
    var size: CGFloat = 12

    private var isDark: Bool { level == .black || level == .doubleBlack }

    var body: some View {
        Image(systemName: level.symbol)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(isDark ? .white : level.color)
            .padding(size * 0.4)
            .background(isDark ? Color.black : Color.white, in: Circle())
            .overlay(Circle().strokeBorder(level.casing.opacity(0.9), lineWidth: 1.5))
            .accessibilityLabel("Piste \(level.label.lowercased())")
    }
}
