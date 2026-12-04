import SwiftUI

struct CardModifier: ViewModifier {
    var padding: CGFloat = 16
    var color: Color = Theme.card

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(color, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Theme.cardBorder)
            )
    }
}

extension View {
    func card(padding: CGFloat = 16, color: Color = Theme.card) -> some View {
        modifier(CardModifier(padding: padding, color: color))
    }
}

/// Titre de section en petites capitales.
struct SectionHeader: View {
    let title: String
    var trailing: String?

    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.footnote.weight(.semibold))
                .tracking(1)
                .foregroundStyle(.secondary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
    }
}
