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
}

/// Cartão 16:9 para partilhar nas redes. Fundo escuro de cores fixas (uma imagem partilhada nunca
/// segue o tema de quem a vê), com o brilho na cor do operador. O download vai num velocímetro
/// grande; o upload e as métricas ao lado; a rede, o local e a data em cima e em baixo.
struct SpeedTestShareCard: View {
    let data: SpeedTestShareData

    static let size = CGSize(width: 800, height: 450)   // renderizado a 2× → 1600×900

    private let backgroundTop = Color(hex: 0x0B0C14)
    private let backgroundBottom = Color(hex: 0x15172E)
    private let tile = Color.white.opacity(0.05)
    private let hairline = Color.white.opacity(0.09)
    private let text = Color(hex: 0xF6F5FA)
    private let muted = Color(hex: 0x8E90A6)
    private let downloadTint = Color(hex: 0xFF8A5C)
    private let downloadEnd = Color(hex: 0xFF4F8B)
    private let uploadTint = Color(hex: 0x9D90FF)

    private var networkOperator: Operator? {
        data.onWiFi ? nil : data.operatorName.flatMap(Operator.init(apiName:))
    }

    /// Cor do brilho do fundo e da etiqueta da tecnologia.
    private var accent: Color { networkOperator?.color ?? uploadTint }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Spacer(minLength: 0)
            HStack(alignment: .center, spacing: 40) {
                gauge
                VStack(alignment: .leading, spacing: 18) {
                    upload
                    HStack(spacing: 10) {
                        metric("Ping", Self.milliseconds(data.pingMs), unit: "ms")
                        if let jitter = data.jitterMs { metric("Jitter", Self.milliseconds(jitter), unit: "ms") }
                        if let peak = data.peakDownloadMbps { metric("Pico", Self.speed(peak), unit: "Mbps") }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            footer
        }
        .padding(.horizontal, 44)
        .padding(.vertical, 34)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(backdrop)
        .environment(\.colorScheme, .dark)
    }

    // MARK: Fundo

    private var backdrop: some View {
        ZStack {
            LinearGradient(colors: [backgroundTop, backgroundBottom], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [accent.opacity(0.40), .clear], center: .init(x: 0.18, y: 0.30),
                           startRadius: 0, endRadius: 360)
            RadialGradient(colors: [downloadEnd.opacity(0.14), .clear], center: .init(x: 0.95, y: 1.0),
                           startRadius: 0, endRadius: 320)
            // Ondas de rádio discretas no canto, como as do ícone das antenas.
            ForEach(1..<6) { ring in
                Circle()
                    .stroke(Color.white.opacity(0.045 - Double(ring) * 0.006), lineWidth: 1.5)
                    .frame(width: CGFloat(ring) * 130, height: CGFloat(ring) * 130)
                    .position(x: Self.size.width - 20, y: -10)
            }
        }
    }

    // MARK: Cabeçalho

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(colors: [downloadTint, uploadTint], startPoint: .topLeading, endPoint: .bottomTrailing))
                TowerGlyph()
                    .stroke(.white, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    .padding(7)
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("Portugal Towers")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(text)
                Text("Teste de velocidade")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(muted)
            }
            Spacer(minLength: 12)
            network
        }
    }

    private var network: some View {
        HStack(spacing: 10) {
            if let op = networkOperator {
                OperatorBadge(op: op, size: 28)
            } else {
                Image(systemName: data.onWiFi ? "wifi" : "antenna.radiowaves.left.and.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(text)
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.10), in: .circle)
            }
            Text(data.onWiFi ? "Wi-Fi" : (data.operatorName ?? String(localized: "Rede móvel")))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(text)
            if !data.onWiFi, let tech = data.technology {
                Text(verbatim: tech)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(accent, in: .capsule)
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .padding(.vertical, 6)
        .background(tile, in: .capsule)
        .overlay(Capsule().stroke(hairline, lineWidth: 1))
    }

    // MARK: Velocímetro do download

    /// Fração do arco numa escala logarítmica até 2 Gbps: 10 Mbps já mexe o ponteiro e 1 Gbps
    /// fica perto do fim, como nos velocímetros das apps de teste.
    private var fraction: Double {
        min(max(log10(max(data.downloadMbps, 0) + 1) / log10(2001), 0), 1)
    }

    private var gauge: some View {
        let sweep = 0.75
        return ZStack {
            Circle()
                .trim(from: 0, to: sweep)
                .stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle()
                .trim(from: 0, to: sweep * fraction)
                .stroke(AngularGradient(colors: [downloadTint, downloadEnd], center: .center,
                                        startAngle: .degrees(0), endAngle: .degrees(360 * sweep * fraction)),
                        style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(135))
                .shadow(color: downloadEnd.opacity(0.5), radius: 10)
            VStack(spacing: 2) {
                Label("Download", systemImage: "arrow.down")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(downloadTint)
                Text(Self.speed(data.downloadMbps))
                    .font(.system(size: 62, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("Mbps")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(muted)
            }
            .padding(.horizontal, 34)
        }
        .frame(width: 250, height: 250)
    }

    // MARK: Upload e métricas

    private var upload: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("Upload", systemImage: "arrow.up")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(uploadTint)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Self.speed(data.uploadMbps))
                    .font(.system(size: 54, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("Mbps")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(muted)
            }
        }
    }

    private func metric(_ title: LocalizedStringKey, _ value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: value)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(text)
                Text(verbatim: unit)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(muted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tile, in: .rect(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(hairline, lineWidth: 1))
    }

    // MARK: Rodapé

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(muted)
            Text(verbatim: [data.location,
                            data.date.formatted(.dateTime.day().month(.wide).year().hour().minute()),
                            data.server].compactMap { $0 }.joined(separator: "  ·  "))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(muted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 12)
            Text(verbatim: "portugaltowers.eu")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(text.opacity(0.85))
        }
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
    @concurrent nonisolated static func locality(for location: CLLocation?) async -> String? {
        guard let location, let request = MKReverseGeocodingRequest(location: location) else { return nil }
        let item = try? await request.mapItems.first
        return item?.addressRepresentations?.cityName
    }
}

#if DEBUG
extension SpeedTestShareCard {
    /// Só para as capturas do GitHub Actions (`-captureShareCard YES`, compilação Debug): grava um
    /// cartão de exemplo em Documents/partilha.png, que o `capturas.sh` junta às capturas.
    static func captureSampleIfRequested() {
        guard UserDefaults.standard.bool(forKey: "captureShareCard") else { return }
        let sample = SpeedTestShareData(
            downloadMbps: 905.8, uploadMbps: 80.4, pingMs: 34, jitterMs: 26, peakDownloadMbps: 1005.9,
            operatorName: "NOS", technology: "5G NSA", onWiFi: false, server: "NOS - Carnaxide",
            location: "Lisboa", date: .now)
        guard let png = render(sample)?.pngData(),
              let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? png.write(to: folder.appendingPathComponent("partilha.png"))
    }
}
#endif
