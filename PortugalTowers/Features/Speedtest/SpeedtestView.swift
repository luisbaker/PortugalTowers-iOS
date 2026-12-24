import SwiftUI
import Charts

/// Ecrã do teste de velocidade. O motor é o do Android (`SpeedTestEngine`); um teste que começa
/// na rede móvel e passa para Wi-Fi é cancelado e não é enviado.
struct SpeedtestView: View {
    @Binding var showSettings: Bool
    @Environment(RadioStatus.self) private var radio
    @Environment(AppSettings.self) private var settings
    @Environment(LocationService.self) private var location
    @State private var model = SpeedTestModel()
    @State private var history = SpeedTestHistory.shared
    @State private var confirmWiFi = false
    @State private var shareImage: ShareCardImage?
    @State private var showManualServer = false
    @State private var manualDraft = ""

    static let downloadTint = Palette.accent
    static let uploadTint = Color(light: 0x5B4BC4, dark: 0x9D90FF)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    SpeedGauge(value: gaugeValue, tint: gaugeTint, caption: gaugeCaption,
                               showsStart: !model.phase.isRunning && model.phase != .done,
                               startTitle: model.phase == .idle ? "Iniciar" : "Repetir",
                               startDisabled: radio.dataPath == .none,
                               onStart: requestStart)
                    serverPicker
                    if model.phase != .idle {
                        PhaseSteps(phase: model.phase, progress: model.phaseProgress)
                    }
                    metrics
                    if model.phase.isRunning && !model.liveSamples.isEmpty { liveChart }
                    if model.phase.isRunning {
                        Button("Parar", role: .cancel) { model.stop() }
                            .buttonStyle(.glass)
                            .controlSize(.large)
                    }
                    if model.phase == .done { resultCard }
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
                Button("Testar o Wi-Fi na mesma") { start() }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Para medir a rede móvel, desliga o Wi-Fi. Um teste em Wi-Fi não vai para a comunidade.")
            }
            .sensoryFeedback(.success, trigger: model.phase == .done)
            .task(id: model.finishedAt) { await prepareShareImage() }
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

    private var gaugeCaption: String {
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

    private func start() {
        shareImage = nil
        model.start(radio: radio, settings: settings, location: location)
    }

    // MARK: Servidor

    /// Como no Android: automático (o servidor de referência e os do operador, pela latência),
    /// um servidor da lista, ou um URL escrito à mão.
    private var serverPicker: some View {
        let chosen = SpeedTestServers.chosen(tag: settings.speedTestServerHost, manualText: settings.speedTestManualServer)
        let operators = SpeedTestServers.all.reduce(into: [String]()) { names, server in
            if !names.contains(server.operatorName) { names.append(server.operatorName) }
        }
        // Escolher "URL manual…" abre o campo de texto; só fica escolhido quando o URL é válido.
        let selection = Binding<String>(
            get: { settings.speedTestServerHost },
            set: { tag in
                if tag == SpeedTestServers.manualTag {
                    manualDraft = settings.speedTestManualServer
                    showManualServer = true
                } else {
                    settings.speedTestServerHost = tag
                }
            }
        )
        return Menu {
            Picker("Servidor", selection: selection) {
                Label("Automático", systemImage: "wand.and.stars").tag("")
                Label("URL manual…", systemImage: "keyboard").tag(SpeedTestServers.manualTag)
                ForEach(operators, id: \.self) { name in
                    Section(name) {
                        ForEach(SpeedTestServers.all.filter { $0.operatorName == name }, id: \.host) { server in
                            Text(server.city).tag(server.host)
                        }
                    }
                }
            }
        } label: {
            Label(chosen?.label ?? "Servidor automático", systemImage: "server.rack")
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
        }
        .buttonStyle(.glass)
        .disabled(model.phase.isRunning)
        .accessibilityHint("Escolhe o servidor do teste de velocidade")
        .alert("URL do servidor", isPresented: $showManualServer) {
            TextField("speedtest.exemplo.pt:8080", text: $manualDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Button("Usar") {
                if SpeedTestServer(custom: manualDraft) != nil {
                    settings.speedTestManualServer = manualDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    settings.speedTestServerHost = SpeedTestServers.manualTag
                }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Um servidor com o protocolo da Ookla. Basta o nome: usa-se https e a porta 8080.")
        }
    }

    // MARK: Métricas

    private var metrics: some View {
        HStack(spacing: 0) {
            metric("Latência", "timer", model.pingMs.map { String(format: "%.0f", $0) }, unit: "ms",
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

    private func metric(_ title: String, _ symbol: String, _ value: String?, unit: String,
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
                    Text(model.ranOnWiFi ? "Wi-Fi" : (model.testedOperator?.rawValue ?? "Rede móvel"))
                        .font(.headline)
                    Text([model.ranOnWiFi ? nil : model.testedTechnology, model.serverLabel].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if let shareImage {
                    ShareLink(item: shareImage,
                              preview: SharePreview("Teste de velocidade", image: Image(uiImage: shareImage.image))) {
                        Label("Partilhar", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Palette.accent)
                } else {
                    ProgressView()
                }
            }

            if let shareImage {
                Image(uiImage: shareImage.image)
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
                           "Variação da latência", String(format: "%.1f ms", jitter).replacingOccurrences(of: ".", with: ","))
                }
            }
        }
        .padding(16)
        .background(Palette.surface, in: .rect(cornerRadius: 22))
    }

    private func detail(_ t1: String, _ v1: String, _ t2: String, _ v2: String) -> some View {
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
        guard model.phase == .done, let download = model.download, let upload = model.upload else { return }
        let place = await SpeedTestShareCard.locality(for: location.location)
        let data = SpeedTestShareData(
            downloadMbps: download.megabitsPerSecond, uploadMbps: upload.megabitsPerSecond,
            pingMs: model.pingMs ?? 0, jitterMs: model.jitterMs ?? 0, peakDownloadMbps: download.peakMbps,
            streams: download.serverCount > 0 ? max(download.serverCount, 1) : 1,
            operatorName: model.testedOperator?.rawValue, technology: model.testedTechnology,
            onWiFi: model.ranOnWiFi, server: model.serverLabel, location: place, date: model.finishedAt ?? .now)
        if let image = SpeedTestShareCard.render(data) { shareImage = ShareCardImage(image: image) }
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
            return ("xmark.octagon.fill", Palette.warning, "\(reason) Nada foi enviado.")
        case .failed(let reason):
            return ("exclamationmark.triangle.fill", Palette.warning, reason)
        case .done:
            switch model.submission {
            case .none, .sending: return ("arrow.up.circle", .secondary, "A enviar o resultado para a comunidade…")
            case .ranked(let op):
                return ("checkmark.seal.fill", Palette.positive,
                        op.map { "Enviado. Conta para o ranking da \($0)." } ?? "Enviado para a comunidade.")
            case .notRanked(let why): return ("info.circle.fill", Palette.warning, why)
            case .skipped(let why): return ("info.circle", .secondary, why)
            case .failed(let why): return ("exclamationmark.triangle.fill", Palette.warning, why)
            }
        case .idle:
            return (contextSymbol, .secondary, contextLine)
        default:
            return model.serverLabel.map { ("server.rack", .secondary, "A testar com \($0)") }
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
        case .wifi: return "Estás em Wi-Fi. Para medir a rede móvel e o teste contar, desliga o Wi-Fi."
        case .none: return "Sem ligação à internet."
        default:
            guard let sim = radio.sims.first(where: \.carriesData) else { return "Rede móvel. O teste dura cerca de 35 segundos e gasta dados." }
            let op = settings.operatorFor(slot: sim.slot)?.rawValue ?? "operador por definir"
            return "SIM \(sim.slot) · \(op) · \(sim.technology.rawValue). Dura cerca de 35 segundos e gasta dados móveis."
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

    static func format(_ mbps: Double) -> String {
        mbps >= 100 ? String(format: "%.0f", mbps) : String(format: "%.1f", mbps).replacingOccurrences(of: ".", with: ",")
    }
}

// MARK: - Mostrador

/// Arco de 270° em escala logarítmica até 2 Gbit/s, com as marcas 0 · 10 · 50 · 100 · 250 · 500 · 1000.
/// Parado, o centro é o botão de iniciar.
private struct SpeedGauge: View {
    let value: Double?
    let tint: Color
    let caption: String
    let showsStart: Bool
    let startTitle: String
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
                Text(startTitle)
                    .font(.title2.weight(.bold))
                    .fontDesign(.rounded)
                    .frame(width: 136, height: 136)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .tint(Palette.accent)
            .disabled(startDisabled)
            .accessibilityLabel(startTitle == "Iniciar" ? "Iniciar teste" : "Repetir teste")
        } else {
            VStack(spacing: 0) {
                Text(value.map(SpeedtestView.format) ?? "—")
                    .font(.system(size: 64, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: value ?? 0))
                    .animation(.smooth(duration: 0.25), value: value)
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

    private func step(_ index: Int, _ title: String, tint: Color) -> some View {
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
        }
        .accessibilityElement(children: .combine)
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
