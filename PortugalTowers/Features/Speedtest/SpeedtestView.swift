import CoreLocation
import SwiftUI
import Charts

/// Ecrã do teste de velocidade. O motor é o do Android (`SpeedTestEngine`); um teste que começa
/// na rede móvel e passa para Wi-Fi é cancelado e não é enviado.
struct SpeedtestView: View {
    @Binding var showSettings: Bool
    @Environment(RadioStatus.self) private var radio
    @Environment(AppSettings.self) private var settings
    @Environment(LocationService.self) private var location
    @Environment(SpeedTestModel.self) private var model
    @Environment(SiteDirectory.self) private var directory
    @State private var showSeries = false
    @State private var history = SpeedTestHistory.shared
    @State private var confirmWiFi = false
    @State private var shareImage: UIImage?
    @State private var shareText: String?
    @State private var shareDate: Date?
    @State private var showServerPicker = false

    static let downloadTint = Palette.accent
    static let uploadTint = Color(light: 0x5B4BC4, dark: 0x9D90FF)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    SpeedGauge(value: gaugeValue, tint: gaugeTint, caption: gaugeCaption,
                               showsStart: !model.isBusy && model.phase != .done,
                               repeats: model.phase != .idle,
                               startDisabled: radio.dataPath == .none,
                               onStart: requestStart)
                    if model.isBusy {
                        SpeedTestRunControls()
                    } else {
                        if model.phase == .done {
                            Button("Repetir teste", systemImage: "arrow.clockwise", action: requestStart)
                                .buttonStyle(.glassProminent)
                                .controlSize(.large)
                                .disabled(radio.dataPath == .none)
                        }
                        if model.plan.isSeries {
                            Text(seriesSummary)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        Button("Série automática", systemImage: "repeat") { showSeries = true }
                            .buttonStyle(.glass)
                            .accessibilityHint("Escolhe o número de testes e o intervalo entre medições")
                    }
                    serverPicker
                    if model.phase != .idle {
                        PhaseSteps(phase: model.phase, progress: model.phaseProgress)
                    }
                    if model.phase == .idle {
                        SpeedTestEstimate(plan: .single, secondsPerPhase: model.durationSeconds)
                            .padding(14)
                            .background(Palette.surface, in: .rect(cornerRadius: 22))
                    } else {
                        if model.secondsUntilNext == nil { metrics }
                        if !model.isBusy {
                            SpeedTestUsageView()
                                .padding(14)
                                .background(Palette.surface, in: .rect(cornerRadius: 22))
                        }
                    }
                    if model.phase.isRunning && !model.liveSamples.isEmpty { liveChart }
                    if model.phase == .done && !model.isBusy { resultCard }
                    statusCard
                    if !history.records.isEmpty { historySection }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
                .animation(.smooth, value: model.phase)
            }
            .background(Palette.background)
            .navigationTitle("Velocidade")
            .toolbar { SettingsToolbar(showSettings: $showSettings) }
            .confirmationDialog("Estás ligado por Wi-Fi", isPresented: $confirmWiFi, titleVisibility: .visible) {
                Button("Testar o Wi-Fi na mesma") {
                    guard radio.dataPath == .wifi else { return }
                    start()
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Para medir a rede móvel, desliga o Wi-Fi. Um teste em Wi-Fi não vai para a comunidade.")
            }
            .sheet(isPresented: $showSeries) {
                SpeedTestSeriesSheet(secondsPerPhase: model.durationSeconds) { plan in
                    start(plan)
                }
            }
            .sensoryFeedback(.success, trigger: model.phase == .done && !model.isBusy) { _, done in done }
            .task(id: model.isBusy ? nil : model.finishedAt) {
                guard !model.isBusy else { return }
                await prepareShareImage()
            }
        }
    }

    // MARK: Mostrador

    private var gaugeValue: Double? {
        switch model.phase {
        case .download: model.downloadMbps
        case .upload: model.uploadMbps
        case .done: model.downloadMbps
        default: nil
        }
    }

    private var gaugeTint: Color { model.phase == .upload ? Self.uploadTint : Self.downloadTint }

    private var gaugeCaption: LocalizedStringKey {
        switch model.phase {
        case .idle: ""
        case .ping: "A medir a latência…"
        case .download, .done: "Download"
        case .upload: "Upload"
        case .aborted: "Cancelado"
        case .failed: "Falhou"
        }
    }

    private func requestStart() {
        if radio.dataPath == .wifi { confirmWiFi = true } else { start() }
    }

    private var seriesSummary: String {
        if model.completedTests == model.plan.count { return String(localized: "Série concluída · \(model.completedTests) testes") }
        let reason = model.stoppedAfterResult ?? String(localized: "Série interrompida.")
        return reason + " " + String(localized: "\(model.completedTests) de \(model.plan.count) concluídos.")
    }

    private func start(_ plan: SpeedTestPlan = .single) {
        guard !model.isBusy, radio.dataPath != .none else { return }
        shareDate = nil
        shareImage = nil
        shareText = nil
        model.start(radio: radio, settings: settings, location: location, plan: plan)
    }

    // MARK: Servidor

    private var selectedServer: SpeedTestServer? {
        SpeedTestServers.chosen(tag: settings.speedTestServerHost)
    }

    private var serverPicker: some View {
        let chosen = selectedServer
        return Button {
            showServerPicker = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "server.rack")
                ServerTitle(title: chosen?.label ?? String(localized: "Servidor automático"), region: chosen?.region)
                Image(systemName: "chevron.up.chevron.down").font(.caption)
            }
            .font(.subheadline.weight(.medium))
            .padding(.vertical, 4)
        }
        .buttonStyle(.glass)
        .disabled(model.isBusy)
        .accessibilityIdentifier("speed.server")
        .accessibilityHint("Escolhe o servidor do teste de velocidade")
        .sheet(isPresented: $showServerPicker) { ServerPickerSheet() }
    }

    // MARK: Métricas

    private var metrics: some View {
        HStack(spacing: 0) {
            metric("Latência", "timer", model.pingMs.map { $0.formatted(.number.precision(.fractionLength(0)).grouping(.never)) }, unit: "ms",
                   tint: .primary, active: model.phase == .ping)
            Divider().frame(height: 40)
            metric("Download", "arrow.down.circle.fill", model.downloadMbps.map(Self.format), unit: "Mbps",
                   tint: Self.downloadTint, active: model.phase == .download)
            Divider().frame(height: 40)
            metric("Upload", "arrow.up.circle.fill", model.uploadMbps.map(Self.format), unit: "Mbps",
                   tint: Self.uploadTint, active: model.phase == .upload)
        }
        .padding(.vertical, 14)
        .background(Palette.surface, in: .rect(cornerRadius: 22))
    }

    private func metric(_ title: LocalizedStringKey, _ symbol: String, _ value: String?, unit: String,
                        tint: Color, active: Bool) -> some View {
        VStack(spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint == .primary ? Color.secondary : tint)
                .labelStyle(.titleAndIcon)
            Text(value ?? "—")
                .font(.title2.weight(.semibold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(unit).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .opacity(active || value != nil || model.phase == .idle ? 1 : 0.55)
        .accessibilityElement(children: .combine)
    }

    // MARK: Gráfico ao vivo

    private var liveChart: some View {
        Chart(Array(model.liveSamples.enumerated()), id: \.offset) { index, value in
            AreaMark(x: .value("t", index), y: .value("Mbps", value))
                .foregroundStyle(LinearGradient(colors: [gaugeTint.opacity(0.35), gaugeTint.opacity(0.02)],
                                                startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.catmullRom)
            LineMark(x: .value("t", index), y: .value("Mbps", value))
                .foregroundStyle(gaugeTint)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .interpolationMethod(.catmullRom)
        }
        .chartXAxis(.hidden)
        .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) }
        .frame(height: 96)
        .padding(14)
        .background(Palette.surface, in: .rect(cornerRadius: 22))
        .accessibilityHidden(true)
    }

    // MARK: Resultado

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                if let op = model.testedOperator {
                    OperatorBadge(op: op, size: 36)
                } else {
                    Image(systemName: model.ranOnWiFi ? "wifi" : "antenna.radiowaves.left.and.right")
                        .font(.title3)
                        .frame(width: 36, height: 36)
                        .background(Palette.surfaceSecondary, in: .circle)
                }
                VStack(alignment: .leading, spacing: 2) {
                    (model.ranOnWiFi ? Text("Wi-Fi") : (model.testedOperator.map { Text($0.rawValue) } ?? Text("Rede móvel")))
                        .font(.headline)
                    Text([model.ranOnWiFi ? nil : model.testedTechnology, model.serverLabel].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if shareDate != model.finishedAt {
                    ProgressView()
                } else {
                    SpeedTestShareButton(text: { shareText }) { shareImage }
                }
            }

            if shareDate == model.finishedAt, let shareImage {
                Image(uiImage: shareImage)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: 14))
                    .accessibilityLabel("Pré-visualização do cartão para partilhar")
            }

            Divider()
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                if let download = model.download {
                    detail("Pico de download", "\(Self.format(download.peakMbps)) Mbps",
                           "Instabilidade", "± \(Self.format(download.jitterMbps)) Mbps")
                }
                if let upload = model.upload, let jitter = model.jitterMs {
                    detail("Pico de upload", "\(Self.format(upload.peakMbps)) Mbps",
                           "Variação da latência", "\(jitter.formatted(.number.precision(.fractionLength(1)))) ms")
                }
            }
        }
        .padding(16)
        .background(Palette.surface, in: .rect(cornerRadius: 22))
    }

    private func detail(_ t1: LocalizedStringKey, _ v1: String, _ t2: LocalizedStringKey, _ v2: String) -> some View {
        GridRow {
            VStack(alignment: .leading, spacing: 2) {
                Text(t1).font(.caption).foregroundStyle(.secondary)
                Text(v1).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(t2).font(.caption).foregroundStyle(.secondary)
                Text(v2).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
        }
    }

    private func prepareShareImage() async {
        guard model.phase == .done, let date = model.finishedAt, shareDate != date,
              let download = model.download, let upload = model.upload else { return }
        let fix = model.finishedLocation
        let place = await SpeedTestShareCard.locality(for: fix)
        guard !Task.isCancelled, model.finishedAt == date else { return }
        let tower = await shareTower(near: fix)
        guard !Task.isCancelled, model.finishedAt == date, !model.isBusy else { return }
        let data = SpeedTestShareData(
            downloadMbps: download.megabitsPerSecond, uploadMbps: upload.megabitsPerSecond,
            pingMs: model.pingMs ?? 0, jitterMs: model.jitterMs, peakDownloadMbps: download.peakMbps,
            operatorName: model.testedOperator?.rawValue, technology: model.testedTechnology,
            onWiFi: model.ranOnWiFi, server: model.serverLabel, location: place, date: date,
            downloadSamples: model.downloadSamples, uploadSamples: model.uploadSamples,
            tower: tower, device: SpeedTestShareCard.deviceLine())
        shareImage = SpeedTestShareCard.render(data)
        shareText = SpeedTestShareCard.shareText(data)
        shareDate = date
    }

    /// A antena provável do teste, como a do separador Rede: a mais próxima do operador testado
    /// que tenha a tecnologia em que o teste correu. Nada em Wi-Fi ou sem posição.
    private func shareTower(near here: CLLocation?) async -> SpeedTestShareData.Tower? {
        guard !model.ranOnWiFi, let here, let op = model.testedOperator,
              let sites = try? await APIClient.shared.sites(in: BoundingBox(center: here.coordinate, radius: 4000))
        else { return nil }
        let tech = model.testedTechnology ?? ""
        let filter = tech.contains("5G") ? "5g" : tech.contains("4G") ? "4g" : nil
        let ranked = NearbySitesModel.ranked(sites, from: here)
        guard let likely = NearbySitesModel.selection(in: ranked, for: op, technology: filter, catalog: directory.info).primary
        else { return nil }
        var address = directory.address(for: likely.site.id)
        if address == nil { address = await ReverseGeocoder.shared.address(for: likely.site) }
        let detail = likely.subtitle(for: op, catalog: directory.info)
            .components(separatedBy: " · ").dropFirst().joined(separator: " · ")
        return .init(address: address, distance: likely.distance, bearing: likely.bearing, detail: detail)
    }

    // MARK: Estado

    @ViewBuilder
    private var statusCard: some View {
        if let line = statusLine {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: line.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(line.tint)
                    .frame(width: 24)
                Text(line.text)
                    .font(.subheadline)
                    .foregroundStyle(line.tint == .secondary ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if model.submission == .sending { ProgressView() }
            }
            .padding(16)
            .background(Palette.surface, in: .rect(cornerRadius: 22))
        }
    }

    private var statusLine: (symbol: String, tint: Color, text: String)? {
        switch model.phase {
        case .aborted(let reason):
            return ("xmark.octagon.fill", Palette.warning, reason + " " + String(localized: "Nada foi enviado."))
        case .failed(let reason):
            return ("exclamationmark.triangle.fill", Palette.warning, reason)
        case .done:
            switch model.submission {
            case .none, .sending: return ("arrow.up.circle", .secondary, String(localized: "A enviar o resultado para a comunidade…"))
            case .ranked(let op):
                return ("checkmark.seal.fill", Palette.positive,
                        op.map { String(localized: "Enviado. Conta para o ranking da \($0).") } ?? String(localized: "Enviado para a comunidade."))
            case .notRanked(let why): return ("info.circle.fill", Palette.warning, why)
            case .skipped(let why): return ("info.circle", .secondary, why)
            case .failed(let why): return ("exclamationmark.triangle.fill", Palette.warning, why)
            }
        case .idle:
            return (contextSymbol, .secondary, contextLine)
        default:
            return model.serverLabel.map { ("server.rack", .secondary, String(localized: "A testar com \($0)")) }
        }
    }

    private var contextSymbol: String {
        switch radio.dataPath {
        case .wifi: "wifi"
        case .none: "wifi.slash"
        default: "antenna.radiowaves.left.and.right"
        }
    }

    private var contextLine: String {
        switch radio.dataPath {
        case .wifi: return String(localized: "Estás em Wi-Fi. Para medir a rede móvel e o teste contar, desliga o Wi-Fi.")
        case .none: return String(localized: "Sem ligação à internet.")
        default:
            guard let sim = radio.sims.first(where: \.carriesData) else { return String(localized: "Rede móvel. O teste dura cerca de 35 segundos e gasta dados.") }
            guard let op = settings.operatorFor(slot: sim.slot)?.rawValue else {
                return String(localized: "SIM \(sim.slot) · operador por definir · \(sim.technology.rawValue). Dura cerca de 35 segundos e gasta dados móveis.")
            }
            return String(localized: "SIM \(sim.slot) · \(op) · \(sim.technology.rawValue). Dura cerca de 35 segundos e gasta dados móveis.")
        }
    }

    // MARK: Histórico

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Testes anteriores").font(.title3.weight(.semibold))
                Spacer()
                if history.records.count > 5 {
                    NavigationLink("Ver todos") { SpeedTestHistoryView() }
                        .font(.subheadline)
                }
            }
            .padding(.top, 8)
            VStack(spacing: 0) {
                ForEach(Array(history.records.prefix(5).enumerated()), id: \.element.id) { index, record in
                    SpeedTestHistoryRow(record: record)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    if index < min(history.records.count, 5) - 1 { Divider().padding(.leading, 64) }
                }
            }
            .background(Palette.surface, in: .rect(cornerRadius: 22))
        }
    }

    /// Uma casa decimal abaixo de 100 Mbps, com o separador decimal da língua do iPhone.
    nonisolated static func format(_ mbps: Double) -> String {
        mbps.formatted(.number.precision(.fractionLength(mbps >= 100 ? 0 : 1)).grouping(.never))
    }
}

// MARK: - Escolha do servidor

private struct ServerTitle: View {
    let title: String
    let region: SpeedTestServer.Region?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            if let region {
                Text(region.rawValue).font(.caption).foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.leading)
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ServerPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings

    var body: some View {
        NavigationStack {
            List {
                Section {
                    option(String(localized: "Automático"), tag: "", symbol: "wand.and.stars")
                }
                Section("Servidores em Portugal") {
                    ForEach(SpeedTestServers.menuServers, id: \.host) { server in
                        option(server.label, tag: server.host, region: server.region)
                    }
                }
            }
            .navigationTitle("Servidor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }

    private func option(_ title: String, tag: String, symbol: String? = nil,
                        region: SpeedTestServer.Region? = nil) -> some View {
        let selected = settings.speedTestServerHost == tag
        return Button {
            select(tag)
        } label: {
            HStack {
                if let symbol { Image(systemName: symbol).frame(width: 24) }
                ServerTitle(title: title, region: region)
                Spacer(minLength: 8)
                if selected { Image(systemName: "checkmark").foregroundStyle(Palette.accent) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func select(_ tag: String) {
        settings.speedTestServerHost = tag
        dismiss()
    }
}

// MARK: - Mostrador

/// Arco de 270° em escala logarítmica até 2 Gbit/s, com as marcas 0 · 10 · 50 · 100 · 250 · 500 · 1000.
/// Parado, o centro é o botão de iniciar.
private struct SpeedGauge: View {
    let value: Double?
    let tint: Color
    let caption: LocalizedStringKey
    let showsStart: Bool
    let repeats: Bool
    let startDisabled: Bool
    let onStart: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let marks: [Double] = [0, 10, 50, 100, 250, 500, 1000]
    private let lineWidth: CGFloat = 18
    private let size: CGFloat = 280

    static func fraction(_ mbps: Double) -> Double { min(max(log10(1 + mbps) / log10(2_001), 0), 1) }

    var body: some View {
        ZStack {
            arc(to: 1).stroke(Palette.surfaceSecondary, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            arc(to: Self.fraction(value ?? 0))
                .stroke(AngularGradient(colors: [tint.opacity(0.55), tint], center: .center,
                                        startAngle: .degrees(135), endAngle: .degrees(405)),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .shadow(color: tint.opacity(value == nil ? 0 : 0.35), radius: 10)
                .opacity((value ?? 0) > 0 ? 1 : 0)
                .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: value)
            ForEach(marks, id: \.self) { mark in
                Text(mark >= 1000 ? "1G" : String(Int(mark)))
                    .font(.caption2.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .position(point(for: Self.fraction(mark), radius: size / 2 - lineWidth - 16))
            }
            center
        }
        .frame(width: size, height: size)
        .padding(.top, 4)
    }

    @ViewBuilder
    private var center: some View {
        if showsStart {
            Button(action: onStart) {
                Text(repeats ? "Repetir" : "Iniciar")
                    .font(.title2.weight(.bold))
                    .fontDesign(.rounded)
                    .frame(width: 136, height: 136)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .tint(Palette.accent)
            .disabled(startDisabled)
            .accessibilityLabel(repeats ? "Repetir teste" : "Iniciar teste")
            #if DEBUG
            .accessibilityIdentifier(UserDefaults.standard.bool(forKey: "ptLocalSpeedCheck") && AppServices.radio.dataPath == .cellular ? "speed.localOnly" : "speed.start")
            #endif
        } else {
            VStack(spacing: 0) {
                Text(value.map(SpeedtestView.format) ?? "—")
                    .font(.system(size: 64, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    // A velocidade pode mudar antes de terminar uma animação dos algarismos.
                    .contentTransition(.identity)
                    .animation(nil, value: value)
                Text("Mbps").font(.headline).foregroundStyle(.secondary)
                Text(caption)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(tint)
                    .padding(.top, 6)
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// Arco de 135° a 405° (270° de abertura, a abrir em baixo).
    private func arc(to fraction: Double) -> some Shape {
        ArcShape(fraction: fraction, inset: lineWidth / 2)
    }

    private func point(for fraction: Double, radius: CGFloat) -> CGPoint {
        let angle = Angle.degrees(135 + 270 * fraction).radians
        return CGPoint(x: size / 2 + radius * cos(angle), y: size / 2 + radius * sin(angle))
    }
}

private struct ArcShape: Shape {
    var fraction: Double
    let inset: CGFloat
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2 - inset,
                    startAngle: .degrees(135), endAngle: .degrees(135 + 270 * max(fraction, 0.0001)), clockwise: false)
        return path
    }
}

// MARK: - Fases

private struct PhaseSteps: View {
    let phase: SpeedTestModel.Phase
    let progress: Double

    var body: some View {
        HStack(spacing: 6) {
            step(0, "Latência", tint: .primary)
            step(1, "Download", tint: SpeedtestView.downloadTint)
            step(2, "Upload", tint: SpeedtestView.uploadTint)
        }
        .frame(maxWidth: 320)
        .accessibilityHidden(true)
    }

    private var current: Int {
        switch phase {
        case .ping: 0
        case .download: 1
        case .upload: 2
        case .done: 3
        default: -1
        }
    }

    private func step(_ index: Int, _ title: LocalizedStringKey, tint: Color) -> some View {
        let fill: Double = current > index ? 1 : (current == index ? progress : 0)
        return VStack(spacing: 5) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.surfaceSecondary)
                    Capsule().fill(tint == .primary ? Color.secondary : tint)
                        .frame(width: proxy.size.width * fill)
                }
            }
            .frame(height: 4)
            Text(title)
                .font(.caption2.weight(current == index ? .semibold : .regular))
                .foregroundStyle(current == index ? .primary : .secondary)
        }
    }
}

// MARK: - Histórico

struct SpeedTestHistoryRow: View {
    let record: SpeedTestRecord

    private var shareData: SpeedTestShareData {
        SpeedTestShareData(
            downloadMbps: record.downloadMbps, uploadMbps: record.uploadMbps,
            pingMs: record.pingMs, jitterMs: record.jitterMs, peakDownloadMbps: record.peakDownloadMbps,
            operatorName: record.operatorName, technology: record.technology, onWiFi: record.onWiFi,
            server: record.server, location: nil, date: record.date)
    }

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let op = record.op {
                    OperatorBadge(op: op, size: 36)
                } else {
                    Image(systemName: record.onWiFi ? "wifi" : "antenna.radiowaves.left.and.right")
                        .font(.subheadline)
                        .frame(width: 36, height: 36)
                        .background(Palette.surfaceSecondary, in: .circle)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.onWiFi ? "Wi-Fi" : [record.operatorName, record.technology].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline.weight(.medium))
                Text(record.date, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let elapsed = record.elapsedSeconds, let bytes = record.transferBytes {
                    Text(verbatim: "\(SpeedTestUnits.time(elapsed)) · \(SpeedTestUnits.data(bytes))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("speed.history.usage")
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Label(SpeedtestView.format(record.downloadMbps), systemImage: "arrow.down")
                    .foregroundStyle(SpeedtestView.downloadTint)
                Label(SpeedtestView.format(record.uploadMbps), systemImage: "arrow.up")
                    .foregroundStyle(SpeedtestView.uploadTint)
            }
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .labelStyle(.titleAndIcon)
            SpeedTestShareButton(compact: true, text: { SpeedTestShareCard.shareText(shareData) }) {
                SpeedTestShareCard.render(shareData)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

struct SpeedTestHistoryView: View {
    @State private var history = SpeedTestHistory.shared

    var body: some View {
        List {
            ForEach(history.records) { record in
                SpeedTestHistoryRow(record: record)
                    .swipeActions {
                        Button("Apagar", systemImage: "trash", role: .destructive) { history.remove(record) }
                    }
            }
        }
        .navigationTitle("Testes anteriores")
        .navigationBarTitleDisplayMode(.inline)
    }
}
