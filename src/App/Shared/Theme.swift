import SwiftUI
import UIKit

extension Color {
    static var watchAccent: Color { Color("AccentColor") }

    static var watchOnAccent: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 11.0 / 255.0, green: 17.0 / 255.0, blue: 32.0 / 255.0, alpha: 1)
                : .white
        })
    }

    static var watchHeroSurface: Color { Color("OceanHero") }
    static var watchHeroHighlight: Color { Color("OceanHighlight") }
    static var watchArtworkPlaceholderEnd: Color {
        Color(red: 11.0 / 255.0, green: 17.0 / 255.0, blue: 32.0 / 255.0)
    }
    static var watchPaper: Color { Color("Paper") }
    static var watchCard: Color { Color("Card") }
}

extension RegistryTheme {
    static var watch: RegistryTheme {
        RegistryTheme(
            accent: .watchAccent,
            onAccent: .watchOnAccent,
            surface: .watchCard,
            border: .primary.opacity(0.06),
            positive: .watchAccent,
            metrics: RegistryMetrics(
                controlRadius: 15,
                cardRadius: 24
            ),
            fontDesign: .rounded
        )
    }
}
