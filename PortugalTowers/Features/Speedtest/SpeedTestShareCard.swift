import SwiftUI
import MapKit

/// O que o cartão desenha, tirado do teste no momento de partilhar (nunca estado vivo: o
/// utilizador pode já ter começado outro teste).
struct SpeedTestShareData: Sendable {
    let downloadMbps: Double
    let uploadMbps: Double
    let pingMs: Double
    let jitterMs: Double
    let peakDownloadMbps: Double
    let streams: Int
    let operatorName: String?
    let technology: String?
    let onWiFi: Bool
    let server: String?
    let location: String?
    let date: Date
}

/// Cartão 16:9 para partilhar nas redes. Fundo escuro de cores fixas (uma imagem partilhada nunca
/// segue o tema de quem a vê) e o mínimo de caixas: os dois números grandes, uma linha de detalhes
/// e quem fez o teste.
struct SpeedTestShareCard: View {
    let data: SpeedTestShareData

    static let size = CGSize(width: 800, height: 450)   // renderizado a 2× → 1600×900

    private let background = Color(hex: 0x0B0C14)
    private let hairline = Color.white.opacity(0.10)
    private let text = Color(hex: 0xF6F5FA)
    private let muted = Color(hex: 0x8E90A6)
    private let downloadTint = Color(hex: 0xFF8A5C)
    private let uploadTint = Color(hex: 0x9D90FF)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                speed("Download", data.downloadMbps, tint: downloadTint, symbol: "arrow.down")
                Rectangle().fill(hairline).frame(width: 1, height: 120)
                speed("Upload", data.uploadMbps, tint: uploadTint, symbol: "arrow.up")
                    .padding(.leading, 44)
            }
            Spacer(minLength: 0)
            details
            Rectangle().fill(hairline).frame(height: 1).padding(.vertical, 20)
            footer
        }
        .padding(.horizontal, 48)
        .padding(.vertical, 40)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(background)
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack {
            Text("Portugal Towers")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(text)
            Spacer()
            Text([data.location,
                  data.date.formatted(.dateTime.day().month(.wide).year().hour().minute()
                      .locale(Locale(identifier: "pt_PT")))]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(muted)
        }
    }

    private func speed(_ title: String, _ mbps: Double, tint: Color, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Self.speed(mbps))
                    .font(.system(size: 96, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("Mbps")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var details: some View {
        HStack(spacing: 36) {
            detail("Ping", String(format: "%.0f ms", data.pingMs))
            detail("Jitter", String(format: "%.0f ms", data.jitterMs))
            detail("Pico", "\(Self.speed(data.peakDownloadMbps)) Mbps")
        }
    }

    private func detail(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(muted)
            Text(value)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(text)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if !data.onWiFi, let op = data.operatorName.flatMap(Operator.init(apiName:)) {
                OperatorBadge(op: op, size: 24)
            }
            Text([data.onWiFi ? "Wi-Fi" : (data.operatorName ?? "Rede móvel"),
                  data.onWiFi ? nil : data.technology].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(text)
            if let server = data.server {
                Text(server)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 12)
            Text("portugaltowers.eu")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(muted)
        }
    }

    static func speed(_ mbps: Double) -> String {
        String(format: "%.1f", max(mbps, 0)).replacingOccurrences(of: ".", with: ",")
    }

    /// Renderiza o cartão a 1600×900 para partilhar.
    @MainActor
    static func render(_ data: SpeedTestShareData) -> UIImage? {
        let renderer = ImageRenderer(content: SpeedTestShareCard(data: data))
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

/// O cartão como `Transferable`, para o ShareLink o enviar como imagem PNG.
struct ShareCardImage: Transferable {
    let image: UIImage

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.image.pngData() ?? Data() }
            .suggestedFileName("teste-velocidade.png")
    }
}
