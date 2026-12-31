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

/// Cartão 16:9 para partilhar nas redes, com o desenho da própria app: o fundo agrupado do iOS,
/// um cartão branco como o do resultado no separador Velocidade (logo do operador, nome, tecnologia
/// e servidor), o download e o upload grandes nas cores do ecrã do teste e os pormenores numa grelha.
/// Cores fixas do modo claro, porque uma imagem partilhada não segue o tema de quem a vê.
struct SpeedTestShareCard: View {
    let data: SpeedTestShareData

    static let size = CGSize(width: 800, height: 450)   // renderizado a 2× → 1600×900

    // Os valores claros da Palette e do SpeedtestView.
    private let ground = Color(hex: 0xF2F2F7)      // systemGroupedBackground
    private let surface = Color.white              // secondarySystemGroupedBackground
    private let label = Color(hex: 0x1C1C1E)
    private let secondary = Color(hex: 0x6C6C70)
    private let separator = Color(hex: 0xC6C6C8)
    private let fill = Color(hex: 0xE9E9EB)        // tertiarySystemFill sobre branco
    private let downloadTint = Color(hex: 0x1F5FD1)
    private let uploadTint = Color(hex: 0x5B4BC4)

    private var networkOperator: Operator? {
        data.onWiFi ? nil : data.operatorName.flatMap(Operator.init(apiName:))
    }

    var body: some View {
        VStack(spacing: 16) {
            card
            footer
        }
        .padding(.horizontal, 32)
        .padding(.top, 28)
        .padding(.bottom, 20)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(ground)
        .environment(\.colorScheme, .light)
    }

    // MARK: Cartão

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Spacer(minLength: 12)
            HStack(alignment: .top, spacing: 0) {
                figure("Download", symbol: "arrow.down.circle.fill", tint: downloadTint, value: data.downloadMbps)
                Rectangle().fill(separator).frame(width: 0.5).padding(.vertical, 6)
                figure("Upload", symbol: "arrow.up.circle.fill", tint: uploadTint, value: data.uploadMbps)
                    .padding(.leading, 28)
            }
            Spacer(minLength: 12)
            Rectangle().fill(separator).frame(height: 0.5)
            details
                .padding(.top, 14)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(surface, in: .rect(cornerRadius: 22, style: .continuous))
    }

    private var header: some View {
        HStack(spacing: 12) {
            if let op = networkOperator {
                OperatorBadge(op: op, size: 40)
            } else {
                Image(systemName: data.onWiFi ? "wifi" : "antenna.radiowaves.left.and.right")
                    .font(.system(size: 18))
                    .foregroundStyle(label)
                    .frame(width: 40, height: 40)
                    .background(fill, in: .circle)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(data.onWiFi ? "Wi-Fi" : (data.operatorName ?? String(localized: "Rede móvel")))
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(label)
                if let server = data.server {
                    Text(verbatim: server)
                        .font(.system(size: 13))
                        .foregroundStyle(secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            if !data.onWiFi, let tech = data.technology {
                // A mesma etiqueta da tecnologia do separador Rede.
                Text(verbatim: tech)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(label)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(fill, in: .capsule)
            }
        }
    }

    private func figure(_ title: LocalizedStringKey, symbol: String, tint: Color, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Self.speed(value))
                    .font(.system(size: 76, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("Mbps")
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .foregroundStyle(secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var details: some View {
        HStack(alignment: .top, spacing: 0) {
            detail("Latência", Self.milliseconds(data.pingMs) + " ms")
            if let jitter = data.jitterMs { detail("Variação da latência", Self.milliseconds(jitter) + " ms") }
            if let peak = data.peakDownloadMbps { detail("Pico de download", Self.speed(peak) + " Mbps") }
        }
    }

    private func detail(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(secondary)
            Text(verbatim: value)
                .font(.system(size: 19, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Rodapé

    private var footer: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(downloadTint)
                TowerGlyph()
                    .stroke(.white, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                    .padding(4)
            }
            .frame(width: 22, height: 22)
            Text("Portugal Towers")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(label)
            Text(verbatim: [data.location, data.date.formatted(.dateTime.day().month(.wide).year().hour().minute())]
                .compactMap { $0 }.joined(separator: ", "))
                .font(.system(size: 13))
                .foregroundStyle(secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 12)
            Text(verbatim: "portugaltowers.eu")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(secondary)
        }
        .padding(.horizontal, 4)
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

#if DEBUG
extension SpeedTestShareCard {
    /// Só para as capturas do GitHub Actions (`-captureShareCard YES`, compilação Debug): grava um
    /// cartão de exemplo em Documents/partilha.png, que o `capturas.sh` junta às capturas.
    static func captureSampleIfRequested() {
        guard UserDefaults.standard.bool(forKey: "captureShareCard") else { return }
        let sample = SpeedTestShareData(
            downloadMbps: 905.8, uploadMbps: 80.4, pingMs: 34, jitterMs: 26, peakDownloadMbps: 1005.9,
            operatorName: "NOS", technology: "5G NSA", onWiFi: false, server: "NOS - Carnaxide",
            location: "Marco de Canaveses, distrito do Porto", date: .now)
        guard let png = render(sample)?.pngData(),
              let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? png.write(to: folder.appendingPathComponent("partilha.png"))
    }
}
#endif
