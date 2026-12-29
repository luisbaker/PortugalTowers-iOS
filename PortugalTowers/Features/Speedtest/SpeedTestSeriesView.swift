import SwiftUI

struct SpeedTestSeriesSheet: View {
    let secondsPerPhase: Int
    let onStart: (SpeedTestPlan) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(RadioStatus.self) private var radio
    @Environment(AppSettings.self) private var settings
    @State private var showServers = false
    @AppStorage("speedTestSeriesCount") private var count = 3
    @AppStorage("speedTestSeriesInterval") private var interval = 5

    private var plan: SpeedTestPlan { SpeedTestPlan(count: count, interval: interval) }
    private var selectedServer: SpeedTestServer? {
        SpeedTestServers.chosen(tag: settings.speedTestServerHost, manualText: settings.speedTestManualServer)
    }
    private var estimate: String {
        let seconds = (2 * secondsPerPhase + 5) * plan.count + (plan.count - 1) * plan.interval
        return Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Número de testes", selection: $count) {
                        ForEach(SpeedTestPlan.seriesCounts, id: \.self) { Text("\($0)").tag($0) }
                    }
                    Picker("Intervalo", selection: $interval) {
                        ForEach(SpeedTestPlan.intervals, id: \.self) { value in
                            Text(value == 0 ? "Sem pausa" : value < 60 ? "\(value) s" : "\(value / 60) min").tag(value)
                        }
                    }
                    LabeledContent("Duração estimada", value: estimate)
                    Button { showServers = true } label: {
                        HStack(spacing: 10) {
                            Text("Servidor")
                            Spacer(minLength: 4)
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(selectedServer?.label ?? "Automático")
                                    .multilineTextAlignment(.trailing)
                                    .fixedSize(horizontal: false, vertical: true)
                                if let region = selectedServer?.region {
                                    Text(region.rawValue).font(.caption)
                                }
                            }
                            .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("series.server")
                    .accessibilityLabel("Servidor da série")
                    .accessibilityValue(selectedServer?.label ?? "Automático")
                    .accessibilityHint("Escolhe o servidor desta série")
                } footer: {
                    Text("O intervalo começa depois de cada teste. Podes sair da app enquanto o iOS permitir a execução em segundo plano.")
                }

                Section {
                    Label(networkMessage, systemImage: radio.dataPath == .wifi ? "wifi" : "antenna.radiowaves.left.and.right")
                        .font(.subheadline)
                    Text("A série para se mudares de rede ou perderes a ligação. Os resultados concluídos ficam no histórico.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .sheet(isPresented: $showServers) { ServerPickerSheet() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    onStart(plan)
                    dismiss()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill").accessibilityHidden(true)
                        Text("Iniciar \(plan.count) testes")
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .center)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(radio.dataPath == .none)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .navigationTitle("Série automática")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }

    private var networkMessage: String {
        switch radio.dataPath {
        case .wifi: "A série vai medir o Wi-Fi. Estes testes ficam apenas no iPhone."
        case .none: "Sem ligação à internet."
        default: "A série usa dados móveis e pode gastar vários GB. O consumo depende da velocidade da ligação."
        }
    }
}

struct SpeedTestRunControls: View {
    @Environment(SpeedTestModel.self) private var model

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    if model.plan.isSeries {
                        Text("Teste \(model.currentTest) de \(model.plan.count)")
                            .font(.headline).monospacedDigit()
                    }
                    if let seconds = model.secondsUntilNext {
                        Text("Próximo teste em \(seconds) s")
                            .font(.subheadline).monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                    } else if model.phase == .done {
                        Text("A concluir…").font(.subheadline)
                    }
                    if model.phase != .done || model.plan.isSeries {
                        switch model.background.state {
                        case .running:
                            Label("Podes sair da app", systemImage: "rectangle.on.rectangle")
                                .font(.caption).foregroundStyle(.secondary)
                        case .foregroundOnly:
                            Text("Mantém a app aberta. O iOS não autorizou o segundo plano.")
                                .font(.caption).foregroundStyle(Palette.warning)
                        case .idle, .requesting:
                            Text("Mantém a app aberta até o iOS autorizar o segundo plano.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                Button("Parar", systemImage: "stop.fill", role: .cancel) { model.stop() }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .tint(.red)
                    .fixedSize()
                    .accessibilityLabel(model.plan.isSeries ? "Parar série" : "Parar teste")
            }
            if model.secondsUntilNext != nil {
                Divider()
                ViewThatFits(in: .horizontal) {
                    HStack { results }.fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 6) { results }
                }
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .frame(maxWidth: .infinity)
            }
            if model.plan.isSeries {
                let units = model.plan.units(test: model.currentTest, fraction: model.overallProgress,
                                             waiting: model.secondsUntilNext)
                ProgressView(value: Double(units), total: Double(model.plan.totalUnits))
                    .accessibilityLabel("Progresso da série")
            }
        }
        .padding(16)
        .background(Palette.surface, in: .rect(cornerRadius: 22))
    }

    @ViewBuilder private var results: some View {
        Text("Ping \(SpeedTestPanel.latency(model.pingMs)) ms")
        Text("↓ \(SpeedTestPanel.speed(model.downloadMbps)) Mbps")
            .foregroundStyle(SpeedtestView.downloadTint)
            .accessibilityLabel("Download \(SpeedTestPanel.speed(model.downloadMbps)) megabits por segundo")
        Text("↑ \(SpeedTestPanel.speed(model.uploadMbps)) Mbps")
            .foregroundStyle(SpeedtestView.uploadTint)
            .accessibilityLabel("Upload \(SpeedTestPanel.speed(model.uploadMbps)) megabits por segundo")
    }
}
