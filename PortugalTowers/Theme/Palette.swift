import SwiftUI
import UIKit

/// Cores da app. Superfícies e texto usam as cores semânticas do iOS (HIG: modo escuro,
/// contraste aumentado e Liquid Glass ficam corretos sem esforço). Só o destaque terracota e
/// os estados vêm da especificação de design (portugal-towers-design/LE-ME-PRIMEIRO.md §3).
nonisolated enum Palette {
    static let background = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let surfaceSecondary = Color(uiColor: .tertiarySystemFill)
    static let textPrimary = Color.primary
    static let textSecondary = Color.secondary
    static let divider = Color(uiColor: .separator)
    static let accent = Color(light: 0xB8492C, dark: 0xF19C78)
    static let positive = Color(light: 0x387051, dark: 0xACD4A0)
    static let warning = Color(light: 0x916322, dark: 0xE7BC6E)
}

nonisolated extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
    }
}
