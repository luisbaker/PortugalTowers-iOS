import SwiftUI

/// Os quatro operadores com rede própria em Portugal (MCC 268).
/// Ver cell/PortugalOperators.kt no Android.
nonisolated enum Operator: String, CaseIterable, Identifiable, Codable {
    case meo = "MEO"
    case nos = "NOS"
    case vodafone = "Vodafone"
    case digi = "DIGI"

    var id: String { rawValue }

    /// MNC sem zeros à esquerda, como os endpoints JSON o esperam.
    var mnc: Int {
        switch self {
        case .vodafone: 1
        case .digi: 2
        case .nos: 3
        case .meo: 6
        }
    }

    var color: Color {
        switch self {
        case .meo: Color(hex: 0x17337F)
        case .nos: Color(hex: 0xE06C1B)
        case .vodafone: Color(hex: 0xD6231F)
        case .digi: Color(hex: 0x0F86B8)
        }
    }

    var logoName: String { "logo_operator_\(rawValue.lowercased())" }

    static let sharedColor = Color(hex: 0x6B4EA8)

    /// A API devolve "MEO", "NOS", "Vodafone", "DIGI" — aceitar também variantes de maiúsculas.
    init?(apiName: String) {
        guard let match = Operator.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(apiName) == .orderedSame }) else {
            return nil
        }
        self = match
    }

    init?(mnc: Int) {
        guard let match = Operator.allCases.first(where: { $0.mnc == mnc }) else { return nil }
        self = match
    }
}
