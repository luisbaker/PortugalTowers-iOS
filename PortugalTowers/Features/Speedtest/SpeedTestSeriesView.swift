import SwiftUI

struct SpeedTestSeriesSheet: View {
    let secondsPerPhase: Int
    let onStart: (SpeedTestPlan) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(RadioStatus.self) private var radio
    @Environment(AppSettings.self) private var settings
    @State private var showServers = false
    @AppStorage("speedTestSeriesCount") private var savedCount = 3
    @State private var enteredCount: String?
    @FocusState private var editingCount: Bool
    @AppStorage("speedTestSeriesInterval") private var interval = 5

    private var countText: String { enteredCount ?? String(savedCount) }
    private var count: Int? { SpeedTestPlan.parseCount(countText) }
    private var plan: SpeedTestPlan? { count.map { SpeedTestPlan(count: $0, interval: interval) } }
    private var selectedServer: SpeedTestServer? {
        SpeedTestServers.chosen(tag: settings.speedTestServerHost, manualText: settings.speedTestManualServer)
    }
    private var estimate: String {
        guard let plan else { return "—" }
        let seconds = plan.estimatedSeconds(secondsPerPhase: secondsPerPhase)
        return Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes, .seconds],
                                                           width: .abbreviated, maximumUnitCount: 3))
    }

    private var startTitle: LocalizedStringKey {
        guard let count else { return "Iniciar" }
        return "Iniciar \(count) testes"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Número de testes").accessibilityHidden(true)
                        Spacer(minLength: 8)
                        TextField("1–999", text: Binding(get: { countText }, set: { enteredCount = $0 }))
                            .keyboardType(.numberPad)
                            .textFieldStyle(.roundedBorder)
                            .font(.body.monospacedDigit().weight(.semibold))
                            .foregroundStyle(count == nil ? Color.red : Palette.accent)
                            .multilineTextAlignment(.center)
                            .frame(width: 92)
                            .focused($editingCount)
                            .accessibilityLabel("Número de testes")
                            .accessibilityHint("Escreve um número de 1 a 999")
                            .accessibilityIdentifier("series.count")
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { editingCount = true }
                    if count == nil {
                        Text("Introduz um número inteiro de 1 a 999.")
                            .font(.footnote).foregroundStyle(.red)
                    }
                    if count != 1 {
                        Picker("Intervalo", selection: $interval) {
                            ForEach(SpeedTestPlan.intervals, id: \.self) { value in
                                (value == 0 ? Text("Sem pausa")
                                    : Text(Duration.seconds(value).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))))
                                    .tag(value)
                            }
                        }
                    }
                    LabeledContent("Duração estimada", value: estimate)
                    Button { editingCount = false; showServers = true } label: {
                        HStack(spacing: 10) {
                            Text("Servidor")
                            Spacer(minLength: 4)
                            VStack(alignment: .trailing, spacing: 2) {
                                (selectedServer.map { Text($0.label) } ?? Text("Automático"))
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
                    .accessibilityValue(selectedServer?.label ?? String(localized: "Automático"))
                    .accessibilityHint("Escolhe o servidor desta série")
                } footer: {
                    Text("Escolhe de 1 a 999 testes. O intervalo começa após cada teste. O iOS pode interromper a execução em segundo plano.")
                }

                Section {
                    Label(networkMessage, systemImage: radio.dataPath == .wifi ? "wifi" : "antenna.radiowaves.left.and.right")
                        .font(.subheadline)
                    if let count, count > 50 {
                        Label("Uma série longa pode consumir muitos dados e bateria. Confirma a duração antes de começar.", systemImage: "exclamationmark.triangle")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Palette.warning)
                    }
                    Text("A série para se mudares de rede ou perderes a ligação. Os resultados concluídos ficam no histórico.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: count) { _, value in
                if let value { savedCount = value }
            }
            .sheet(isPresented: $showServers) { ServerPickerSheet() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    guard let plan else { return }
                    editingCount = false
                    onStart(plan)
                    dismiss()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill").accessibilityHidden(true)
                        Text(startTitle)
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .center)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(radio.dataPath == .none || plan == nil)
                .accessibilityIdentifier("series.start")
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .navigationTitle("Série automática")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Concluído") { editingCount = false }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }

    private var networkMessage: LocalizedStringKey {
        switch radio.dataPath {
        case .wifi: "A medição usa o Wi-Fi. Os resultados ficam apenas neste dispositivo."
        case .none: "Sem ligação à internet."
        default: "A medição usa dados móveis e pode gastar vários GB. O consumo depende da velocidade da ligação."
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
