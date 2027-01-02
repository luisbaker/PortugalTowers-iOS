import SwiftUI

enum SpeedTestUnits {
    static func time(_ seconds: Double) -> String {
        Duration.seconds(max(0, seconds.rounded(.down)))
            .formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 3))
    }

    static func data(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .decimal, allowedUnits: [.kb, .mb, .gb, .tb], spellsOutZero: false))
    }
}

/// A mesma previsão para o teste avulso, a série e a série do Modo carro.
struct SpeedTestEstimate: View {
    let plan: SpeedTestPlan?
    let secondsPerPhase: Int
    @Environment(RadioStatus.self) private var radio
    @Environment(AppSettings.self) private var settings

    private var references: [SpeedTestRecord] {
        let sim = radio.sims.first(where: \.carriesData)
        guard radio.dataPath == .wifi || radio.dataPath == .cellular else { return [] }
        return SpeedTestHistory.shared.references(onWiFi: radio.dataPath == .wifi,
                                                 op: sim.flatMap { settings.operatorFor(slot: $0.slot) },
                                                 technology: sim?.technology.rawValue)
    }

    private func dataLabel(_ range: ClosedRange<Int64>?) -> String {
        guard let range else { return "—" }
        let lower = SpeedTestUnits.data(range.lowerBound)
        let upper = SpeedTestUnits.data(range.upperBound)
        return lower == upper ? "≈ " + lower : "\(lower) – \(upper)"
    }

    var body: some View {
        let seconds = plan.map { $0.estimatedSeconds(secondsPerPhase: secondsPerPhase) }
        let history = references
        let range = plan?.estimatedTraffic(secondsPerPhase: secondsPerPhase, references: history)
        VStack(spacing: 9) {
            SpeedTestAmounts(
                timeTitle: "Duração estimada",
                time: seconds.map { SpeedTestUnits.time(Double($0)) } ?? "—",
                dataTitle: "Consumo estimado",
                data: dataLabel(range)
            )
            if plan != nil && radio.dataPath != .none {
                Group {
                    if range == nil {
                        Text("O consumo pode ser estimado após o primeiro teste neste tipo de ligação.")
                    } else if history.count > 1 {
                        if radio.dataPath == .wifi {
                            Text("Com base em até 5 testes recentes em Wi-Fi. O consumo pode variar.")
                        } else {
                            Text("Com base em até 5 testes recentes com este operador e tecnologia. O consumo pode variar.")
                        }
                    } else if radio.dataPath == .wifi {
                        Text("Estimativa baseada no último teste em Wi-Fi.")
                    } else {
                        Text("Estimativa baseada no último teste com este operador e tecnologia.")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("speed.estimate")
    }
}

struct SpeedTestUsageView: View {
    @Environment(SpeedTestModel.self) private var model

    var body: some View {
        if model.isBusy {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                amounts
            }
        } else {
            VStack(spacing: 8) {
                amounts
                Text("Estes valores incluem o download e o upload. O consumo faturado pelo operador pode variar.")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var amounts: some View {
        SpeedTestAmounts(timeTitle: model.isBusy ? "Tempo decorrido" : "Duração total",
                         time: SpeedTestUnits.time(model.elapsedSeconds),
                         dataTitle: "Dados transferidos", data: SpeedTestUnits.data(model.transferredBytes))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("speed.totals")
    }
}

private struct SpeedTestAmounts: View {
    let timeTitle: LocalizedStringKey
    let time: String
    let dataTitle: LocalizedStringKey
    let data: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 6))
        layout {
            amount(timeTitle, symbol: "clock", value: time)
            if !typeSize.isAccessibilitySize { Divider().frame(height: 32) }
            amount(dataTitle, symbol: "arrow.up.arrow.down", value: data)
        }
    }

    private func amount(_ label: LocalizedStringKey, symbol: String, value: String) -> some View {
        VStack(spacing: 5) {
            Label(label, systemImage: symbol)
                .labelStyle(.titleAndIcon)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(verbatim: value)
                .font(.headline.weight(.semibold).monospacedDigit())
                .fontDesign(.rounded)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(0.75)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}
