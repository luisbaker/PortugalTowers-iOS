import ActivityKit
import Foundation

/// A rede na Dynamic Island com a app em segundo plano («Mostrar a rede na Dynamic Island»).
///
/// Compilado na app e na extensão (pasta `WidgetShared`), como o do modo carro: a app cria e
/// atualiza a atividade, a extensão desenha-a.
nonisolated struct NetworkWatchActivityAttributes: ActivityAttributes {
    nonisolated struct ContentState: Codable, Hashable, Sendable {
        /// A deteção automática pode concluir depois de a atividade começar.
        var operatorName: String?
        var operatorColorHex: UInt32?
        /// "5G SA", "5G NSA", "4G", "3G"… ou "—" sem rede.
        var technology: String
        /// A tecnologia antes da última troca confirmada, para "4G → 5G NSA".
        var previousTechnology: String?
        var changedAt: Date?
        var speedTest: CarModeActivityAttributes.SpeedTest?
    }
}
