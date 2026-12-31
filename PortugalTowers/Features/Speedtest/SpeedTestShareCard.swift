import SwiftUI
import MapKit

/// O que o cartão desenha, tirado do teste no momento de partilhar (nunca estado vivo: o
/// utilizador pode já ter começado outro teste).
struct SpeedTestShareData: Sendable {
    let downloadMbps: Double
    let uploadMbps: Double
    let pingMs: Double
    let jitterMs: Double?
    let peakDownloadMbps: Double?
    let operatorName: String?
    let technology: String?
    let onWiFi: Bool
    let server: String?
    let location: String?
    let date: Date
    /// Débito ao longo de cada fase, para as curvas. Vazio nos testes do histórico, que não as guardam.
    var downloadSamples: [Double] = []
    var uploadSamples: [Double] = []
    /// A antena provável do teste (nada em Wi-Fi ou sem posição).
    var tower: Tower? = nil
    /// «iPhone, iOS 27.3».
    var device: String? = nil

    struct Tower: Sendable {
        let address: String?
        let distance: Double
        /// Rumo do telemóvel para a antena, em graus a partir do norte.
        let bearing: Double
        /// «4G/5G · 700, 1800, 3500 MHz».
        let detail: String
    }
}

/// Cartão 16:9 para partilhar nas redes, escuro, com o que só esta app sabe: a antena que serviu o
/// teste (bússola, distância, morada, bandas). Download e upload em cartões com a curva do teste e
/// uma barra de gradiente numa escala até 2 Gbps; por baixo a latência e a ficha do teste (local,
/// telemóvel, servidor). Cores fixas, porque uma imagem partilhada não segue o tema de quem a vê.
struct SpeedTestShareCard: View {
    let data: SpeedTestShareData

    static let size = CGSize(width: 800, height: 450)   // renderizado a 2× → 1600×900

    private let ground = Color(hex: 0x0F1115)
    private let panel = Color(hex: 0x1A1D23)
    private let hairline = Color.white.opacity(0.08)
    private let label = Color(hex: 0xF5F5F7)
    private let secondary = Color(hex: 0x8E8E93)
    private let downloadTint = Color(hex: 0x6FA6FF)   // destaque azul da app, modo escuro
    private let uploadTint = Color(hex: 0x9D90FF)
    private let towerTint = Color(hex: 0x5BE38F)      // verde da antena provável no modo carro

    private var networkOperator: Operator? {
        data.onWiFi ? nil : data.operatorName.flatMap(Operator.init(apiName:))
    }

    var body: some View {
        VStack(spacing: 12) {
            header
                .padding(.bottom, 4)
            HStack(spacing: 12) {
                speedPanel("Download", symbol: "arrow.down.circle.fill", tint: downloadTint,
                           value: data.downloadMbps, samples: data.downloadSamples)
                speedPanel("Upload", symbol: "arrow.up.circle.fill", tint: uploadTint,
                           value: data.uploadMbps, samples: data.uploadSamples)
                towerPanel
            }
            HStack(spacing: 12) {
                latencyPanel
                factsPanel
            }
            .frame(height: 92)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(ground)
        .environment(\.colorScheme, .dark)
    }

    // MARK: Topo

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(hex: 0x1F5FD1))
                TowerGlyph()
                    .stroke(.white, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .padding(5)
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text("Portugal Towers")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(label)
                Text("Teste de velocidade")
                    .font(.system(size: 12))
                    .foregroundStyle(secondary)
            }
            Spacer(minLength: 12)
            if let op = networkOperator {
                OperatorBadge(op: op, size: 30)
            } else {
                Image(systemName: data.onWiFi ? "wifi" : "antenna.radiowaves.left.and.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(label)
                    .frame(width: 30, height: 30)
                    .background(panel, in: .circle)
            }
            Text(data.onWiFi ? "Wi-Fi" : (data.operatorName ?? String(localized: "Rede móvel")))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(label)
            if !data.onWiFi, let tech = data.technology {
                Text(verbatim: tech)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(label)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(networkOperator?.color ?? panel, in: .capsule)
            }
        }
    }

    // MARK: Painéis

    private func panelBackground() -> some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(panel)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(hairline, lineWidth: 1))
    }

    private func speedPanel(_ title: LocalizedStringKey, symbol: String, tint: Color,
                            value: Double, samples: [Double]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(title, systemImage: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(Self.speed(value))
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("Mbps")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(secondary)
            }
            if samples.count <= 2 { Spacer(minLength: 4) }
            if samples.count > 2 {
                ShareCurve(samples: samples)
                    .fill(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .overlay(ShareCurve(samples: samples, closed: false)
                        .stroke(tint, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)))
                    .frame(minHeight: 40, maxHeight: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
            }
            SpeedScaleBar(fraction: Self.scaleFraction(value), track: Color.white.opacity(0.08))
                .frame(height: 8)
            HStack {
                Text(verbatim: "0")
                Spacer()
                Text(verbatim: "2 Gbps")
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(secondary)
            .padding(.top, 4)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(panelBackground())
    }

    private var towerPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Antena provável", systemImage: "antenna.radiowaves.left.and.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(towerTint)
            if let tower = data.tower {
                HStack(spacing: 12) {
                    ShareCompass(bearing: tower.bearing, tint: towerTint, ink: label, faint: secondary)
                        .frame(width: 84, height: 84)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: Self.distance(tower.distance))
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(label)
                        Text(verbatim: Self.direction(tower.bearing))
                            .font(.system(size: 12))
                            .foregroundStyle(secondary)
                    }
                }
                Spacer(minLength: 0)
                if let address = tower.address {
                    Text(verbatim: address)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(label)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                }
                if !tower.detail.isEmpty {
                    Text(verbatim: tower.detail)
                        .font(.system(size: 12))
                        .foregroundStyle(secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                }
            } else {
                Spacer(minLength: 0)
                Image(systemName: data.onWiFi ? "wifi" : "antenna.radiowaves.left.and.right.slash")
                    .font(.system(size: 30))
                    .foregroundStyle(secondary)
                Text(data.onWiFi ? "Wi-Fi" : "Sem antenas conhecidas por perto")
                    .font(.system(size: 13))
                    .foregroundStyle(secondary)
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(panelBackground())
    }

    private var latencyPanel: some View {
        HStack(spacing: 8) {
            stat("Latência", Self.milliseconds(data.pingMs), unit: "ms")
            if let jitter = data.jitterMs { stat("Variação da latência", Self.milliseconds(jitter), unit: "ms") }
            if let peak = data.peakDownloadMbps { stat("Pico de download", Self.speed(peak), unit: "Mbps") }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(panelBackground())
    }

    private func stat(_ title: LocalizedStringKey, _ value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: value)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(verbatim: unit)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var factsPanel: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let place = data.location { fact("location.fill", place) }
            fact("calendar", data.date.formatted(.dateTime.day().month(.wide).year().hour().minute()))
            HStack(spacing: 12) {
                if let device = data.device { fact("iphone", device) }
                if let server = data.server { fact("server.rack", server) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(panelBackground())
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(secondary)
                .frame(width: 14)
            Text(verbatim: text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(label)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    // MARK: Contas

    /// Escala logarítmica até 2 Gbps: 10 Mbps já se vê e 1 Gbps fica perto do fim.
    static func scaleFraction(_ mbps: Double) -> Double {
        min(max(log10(max(mbps, 0) + 1) / log10(2001), 0), 1)
    }

    static func distance(_ meters: Double) -> String {
        meters < 1000
            ? Measurement(value: (meters / 10).rounded() * 10, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
            : Measurement(value: meters / 1000, unit: UnitLength.kilometers).formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))))
    }

    /// «Para nordeste» — a mesma rosa dos ventos do separador Rede.
    static func direction(_ bearing: Double) -> String {
        Formatters.relativeDirection(bearing: bearing, heading: nil)
    }

    /// O texto que segue com a imagem, só com números e símbolos (serve em qualquer língua):
    ///
    ///     ↓ 905,8 Mbps · ↑ 80,4 Mbps · ⇄ 34 ms
    ///     NOS 5G NSA · 📍 Marco de Canaveses, distrito do Porto
    ///     #PortugalTowers #NOS #5G #speedtest
    static func shareText(_ data: SpeedTestShareData) -> String {
        var lines = ["↓ \(speed(data.downloadMbps)) Mbps · ↑ \(speed(data.uploadMbps)) Mbps · ⇄ \(milliseconds(data.pingMs)) ms"]
        let network = data.onWiFi ? "Wi-Fi" : [data.operatorName, data.technology].compactMap { $0 }.joined(separator: " ")
        lines.append([network.isEmpty ? nil : network, data.location.map { "📍 \($0)" }].compactMap { $0 }.joined(separator: " · "))
        var tags = ["PortugalTowers"]
        if !data.onWiFi, let op = data.operatorName { tags.append(op.replacingOccurrences(of: " ", with: "")) }
        if !data.onWiFi, let tech = data.technology, tech.hasPrefix("5G") || tech.hasPrefix("4G") { tags.append(String(tech.prefix(2))) }
        tags.append("speedtest")
        lines.append(tags.map { "#" + $0 }.joined(separator: " "))
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// «iPhone, iOS 27.3».
    static func deviceLine() -> String {
        "\(UIDevice.current.model), iOS \(UIDevice.current.systemVersion)"
    }

    static func speed(_ mbps: Double) -> String {
        max(mbps, 0).formatted(.number.precision(.fractionLength(1)).grouping(.never))
    }

    static func milliseconds(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)).grouping(.never))
    }

    /// Renderiza o cartão a 1600×900 para partilhar.
    @MainActor
    static func render(_ data: SpeedTestShareData) -> UIImage? {
        let renderer = ImageRenderer(content: SpeedTestShareCard(data: data))
        renderer.isOpaque = true
        renderer.scale = 2
        renderer.proposedSize = .init(size)
        return renderer.uiImage
    }

    /// Localidade aproximada para o cabeçalho ("Lisboa"), sem sair do país.
    /// Localidade do teste com o distrito: «Marco de Canaveses, distrito do Porto». Nos Açores, na
    /// Madeira e fora de Portugal a região vem como o Maps a dá: «Ponta Delgada, Açores».
    @concurrent nonisolated static func locality(for location: CLLocation?) async -> String? {
        guard let location, let request = MKReverseGeocodingRequest(location: location) else { return nil }
        guard let address = try? await request.mapItems.first?.addressRepresentations,
              let city = address.cityName else { return nil }
        // `cityWithContext` é «cidade, região» — em Portugal a região é o distrito.
        let country = address.regionName
        let region = address.cityWithContext?
            .components(separatedBy: ", ").dropFirst().first { $0 != city && $0 != country }
        guard let region else { return city }
        return districtLabel(city: city, region: region)
    }

    /// «Marco de Canaveses, distrito do Porto» em português; nas outras línguas, «cidade, região».
    nonisolated static func districtLabel(city: String, region: String) -> String {
        let districts = Set("Aveiro;Beja;Braga;Bragança;Castelo Branco;Coimbra;Évora;Faro;Guarda;Leiria;Lisboa;Portalegre;Porto;Santarém;Setúbal;Viana do Castelo;Vila Real;Viseu"
            .split(separator: ";").map(String.init))
        guard districts.contains(region), Locale.current.language.languageCode == .portuguese else {
            return city + ", " + region
        }
        let preposition = region == "Porto" ? "do" : region == "Guarda" ? "da" : "de"
        return city + ", distrito " + preposition + " " + region
    }
}

/// Barra de gradiente à nPerf (azul → verde → amarelo → vermelho), preenchida até ao valor.
private struct SpeedScaleBar: View {
    let fraction: Double
    let track: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule()
                    .fill(LinearGradient(colors: [Color(hex: 0x2F6BFF), Color(hex: 0x2EC4B6), Color(hex: 0x9BE15D),
                                                  Color(hex: 0xF9D423), Color(hex: 0xFF4E50)],
                                         startPoint: .leading, endPoint: .trailing))
                    .mask(alignment: .leading) {
                        Capsule().frame(width: max(proxy.size.height, proxy.size.width * fraction))
                    }
            }
        }
    }
}

/// Bússola pequena como a do separador Rede: anel com marcas, «N» em cima e a seta para a antena.
private struct ShareCompass: View {
    let bearing: Double
    let tint: Color
    let ink: Color
    let faint: Color

    var body: some View {
        ZStack {
            Circle().fill(Color.white.opacity(0.06))
            ForEach(0..<24) { tick in
                Capsule()
                    .fill(faint.opacity(tick % 6 == 0 ? 0.9 : 0.4))
                    .frame(width: 1.2, height: tick % 6 == 0 ? 6 : 3)
                    .offset(y: -38)
                    .rotationEffect(.degrees(Double(tick) * 15))
            }
            Text(verbatim: "N")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(ink)
                .offset(y: -25)
            Image(systemName: "location.north.fill")
                .font(.system(size: 24))
                .foregroundStyle(tint)
                .rotationEffect(.degrees(bearing))
        }
    }
}

/// Curva do débito de uma fase: escala de 0 a 110 % do máximo, suavizada a ~48 pontos.
private struct ShareCurve: Shape {
    let samples: [Double]
    var closed = true

    func path(in rect: CGRect) -> Path {
        let points = Self.resample(samples, to: 48)
        guard points.count > 1, let top = points.max(), top > 0 else { return Path() }
        let ceiling = top * 1.1
        let step = rect.width / CGFloat(points.count - 1)
        let positions = points.enumerated().map { index, value in
            CGPoint(x: rect.minX + CGFloat(index) * step, y: rect.maxY - rect.height * CGFloat(value / ceiling))
        }
        var path = Path()
        path.move(to: positions[0])
        for (previous, point) in zip(positions, positions.dropFirst()) {
            path.addQuadCurve(to: CGPoint(x: (previous.x + point.x) / 2, y: (previous.y + point.y) / 2), control: previous)
        }
        path.addLine(to: positions[positions.count - 1])
        if closed {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }

    /// Médias por grupos, para a curva não tremer com centenas de amostras.
    static func resample(_ values: [Double], to count: Int) -> [Double] {
        guard values.count > count else { return values }
        let size = Double(values.count) / Double(count)
        return (0..<count).map { bucket in
            let slice = values[Int(Double(bucket) * size)..<min(values.count, Int(Double(bucket + 1) * size))]
            return slice.isEmpty ? 0 : slice.reduce(0, +) / Double(slice.count)
        }
    }
}

#if DEBUG
extension SpeedTestShareCard {
    /// Só para as capturas do GitHub Actions (`-captureShareCard YES`, compilação Debug): grava um
    /// cartão de exemplo em Documents/partilha.png, que o `capturas.sh` junta às capturas.
    static func captureSampleIfRequested() {
        let check = ProcessInfo.processInfo.arguments.contains("-ptCheckShare")
        guard check || UserDefaults.standard.bool(forKey: "captureShareCard") else { return }
        let steps: [Double] = (0..<80).map(Double.init)
        let downloadCurve: [Double] = steps.map { step in
            let ramp: Double = 1 - exp(-step / 9)
            return 120 + 840 * ramp + 45 * sin(step / 3)
        }
        let uploadCurve: [Double] = steps.map { step in
            let ramp: Double = 1 - exp(-step / 7)
            return 30 + 52 * ramp + 6 * sin(step / 2)
        }
        let sample = SpeedTestShareData(
            downloadMbps: 905.8, uploadMbps: 80.4, pingMs: 34, jitterMs: 26, peakDownloadMbps: 1005.9,
            operatorName: "NOS", technology: "5G NSA", onWiFi: false, server: "NOS - Carnaxide",
            location: "Marco de Canaveses, distrito do Porto", date: .now,
            downloadSamples: downloadCurve, uploadSamples: uploadCurve,
            tower: .init(address: "Rua Alves Redol 15, Lisboa", distance: 204, bearing: 92,
                         detail: "4G/5G · 700, 1800, 3500 MHz"),
            device: deviceLine())
        guard let image = render(sample) else { return }
        if check {
            // Ensaio local com dados de demonstração e o mesmo PNG que vai para a folha de partilha.
            guard let file = try? SpeedTestShareFile(image: image) else { return }
            file.text = shareText(sample)
            let folder = URL.cachesDirectory.appending(path: "PTEnsaioPartilha", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? Data(contentsOf: file.url).write(to: folder.appending(path: "cartao.png"), options: .atomic)
            try? file.text?.write(to: folder.appending(path: "texto.txt"), atomically: true, encoding: .utf8)
            return
        }
        guard let png = image.pngData(),
              let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? png.write(to: folder.appendingPathComponent("partilha.png"))
    }
}
#endif
