import ActivityKit
import Foundation

/// O que o modo carro mostra na Dynamic Island e no ecrã bloqueado.
///
/// Este ficheiro é compilado na app **e** na extensão (pasta `WidgetShared`): a app cria e
/// atualiza a Live Activity, a extensão desenha-a. Não pode usar nada que só exista num dos lados
/// (`Operator`, `Palette`…), por isso a cor do operador vai em hexadecimal.
nonisolated struct CarModeActivityAttributes: ActivityAttributes {
    nonisolated struct ContentState: Codable, Hashable, Sendable {
        /// "5G SA", "5G NSA", "4G"… ou "—" sem rede.
        var technology: String
        /// A tecnologia antes da última troca (para "5G NSA → 5G SA").
        var previousTechnology: String?
        var changeCount: Int
        var lastChangeAt: Date?
        /// Antena provável do operador: distância em metros e rumo em graus.
        var towerDistance: Double?
        var towerBearing: Double?
        /// true = o rumo é relativo ao sentido de marcha (0 = em frente); false = relativo ao norte.
        var bearingIsRelative: Bool
        var speedKmh: Int?
        /// Fração do tempo da sessão passado em 5G (SA ou NSA), 0…1.
        var share5G: Double
        var speedTest: SpeedTest?
        /// Ausente nas versões antigas. Uma atualização sem operador envia Carrier(nil, nil).
        var carrier: Carrier? = nil
    }

    nonisolated struct Carrier: Codable, Hashable, Sendable {
        var name: String?
        var colorHex: UInt32?
    }

    nonisolated struct SpeedTest: Codable, Hashable, Sendable {
        enum Phase: String, Codable, Hashable, Sendable { case ping, download, upload, done, failed }
        var phase: Phase
        /// Valor ao vivo da fase atual.
        var liveMbps: Double?
        var downloadMbps: Double?
        var uploadMbps: Double?
        var pingMs: Double?
        var test: Int?
        var count: Int?
        var nextAt: Date?
        var interrupted: Bool?
        var onWiFi: Bool?
    }

    var operatorName: String?
    var operatorColorHex: UInt32?
    var startedAt: Date

    func carrier(for state: ContentState) -> Carrier {
        state.carrier ?? Carrier(name: operatorName, colorHex: operatorColorHex)
    }
}

nonisolated enum CarModeFormat {
    static func mbps(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.precision(.fractionLength(value < 10 ? 1 : 0)).grouping(.never))
    }

    static func distance(_ meters: Double?) -> String {
        guard let meters else { return "—" }
        let measurement = meters < 1000
            ? Measurement(value: (meters / 10).rounded() * 10, unit: UnitLength.meters)
            : Measurement(value: meters / 1000, unit: UnitLength.kilometers)
        return measurement.formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                                  numberFormatStyle: .number.precision(.fractionLength(meters < 1000 ? 0 : 1))))
    }

    /// Versão curta para a ilha compacta e mínima: "5G", "4G".
    static func shortTechnology(_ technology: String) -> String {
        technology.hasPrefix("5G") ? "5G" : technology
    }
}
