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

/// Cartão 16:9 para partilhar nas redes, no estilo das imagens de partilha da Apple (Music Replay,
/// Tempo): um gradiente «mesh» nas cores do operador, o download enorme em SF Pro Rounded branco,
/// e o resto em placas translúcidas de cantos contínuos. Espaçamento em múltiplos de 8 pt.
/// Cores fixas, porque uma imagem partilhada não segue o tema de quem a vê.
struct SpeedTestShareCard: View {
    let data: SpeedTestShareData

    static let size = CGSize(width: 800, height: 450)   // renderizado a 2× → 1600×900

    private var networkOperator: Operator? {
        data.onWiFi ? nil : data.operatorName.flatMap(Operator.init(apiName:))
    }

    /// Cor de base do gradiente: a do operador, ou índigo no Wi-Fi e numa rede que não se conhece.
    private var base: Color { networkOperator?.color ?? Color(hex: 0x4B3FD1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Spacer(minLength: 0)
            hero
            Spacer(minLength: 0)
            platters
                .padding(.bottom, 24)
            footer
        }
        .padding(40)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .foregroundStyle(.white)
        .background(backdrop)
        .environment(\.colorScheme, .dark)
    }

    // MARK: Fundo

    /// Mesh 3×3: escuro em cima à esquerda, a cor pura ao centro, um brilho claro em baixo à direita.
    private var backdrop: some View {
        let deep = base.mix(with: .black, by: 0.55)
        let dark = base.mix(with: .black, by: 0.3)
        let light = base.mix(with: .white, by: 0.22)
        return MeshGradient(
            width: 3, height: 3,
            points: [[0, 0], [0.5, 0], [1, 0],
                     [0, 0.5], [0.62, 0.45], [1, 0.5],
                     [0, 1], [0.5, 1], [1, 1]],
            colors: [deep, dark, base,
                     dark, base, light,
                     base, light, base.mix(with: .white, by: 0.35)])
        .overlay(LinearGradient(colors: [.black.opacity(0.28), .clear], startPoint: .bottomLeading, endPoint: .center))
    }

    // MARK: Topo

    private var header: some View {
        HStack(spacing: 8) {
            if let op = networkOperator {
                OperatorBadge(op: op, size: 32)
                    .overlay(Circle().stroke(.white.opacity(0.6), lineWidth: 1.5))
            } else {
                Image(systemName: data.onWiFi ? "wifi" : "antenna.radiowaves.left.and.right")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(.white.opacity(0.2), in: .circle)
            }
            Text(data.onWiFi ? "Wi-Fi" : (data.operatorName ?? String(localized: "Rede móvel")))
                .font(.system(size: 20, weight: .semibold))
            if !data.onWiFi, let tech = data.technology {
                Text(verbatim: tech)
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.22), in: .rect(cornerRadius: 8, style: .continuous))
            }
            Spacer(minLength: 16)
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white)
                    TowerGlyph()
                        .stroke(base, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                        .padding(5)
                }
                .frame(width: 26, height: 26)
                Text("Portugal Towers")
                    .font(.system(size: 15, weight: .semibold))
            }
        }
    }

    // MARK: Download

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Self.speed(data.downloadMbps))
                    .font(.system(size: 132, weight: .bold, design: .rounded))
                    .kerning(-3)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("Mbps")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75))
            }
            Label("Download", systemImage: "arrow.down.circle.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.leading, 4)
        }
    }

    // MARK: Placas

    private var platters: some View {
        HStack(spacing: 8) {
            platter("Upload", symbol: "arrow.up.circle.fill", value: Self.speed(data.uploadMbps), unit: "Mbps")
            platter("Ping", symbol: "timer", value: Self.milliseconds(data.pingMs), unit: "ms")
            if let jitter = data.jitterMs {
                platter("Jitter", symbol: "waveform.path", value: Self.milliseconds(jitter), unit: "ms")
            }
        }
    }

    private func platter(_ title: LocalizedStringKey, symbol: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: value)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(verbatim: unit)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.14), in: .rect(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.18), lineWidth: 1))
    }

    // MARK: Rodapé

    private var footer: some View {
        HStack(spacing: 16) {
            if let place = data.location {
                Label { Text(verbatim: place) } icon: { Image(systemName: "location.fill") }
            }
            Label { Text(verbatim: data.date.formatted(.dateTime.day().month(.wide).year().hour().minute())) }
                icon: { Image(systemName: "calendar") }
            Spacer(minLength: 16)
            Text(verbatim: "portugaltowers.eu")
                .fontWeight(.semibold)
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white.opacity(0.8))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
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
