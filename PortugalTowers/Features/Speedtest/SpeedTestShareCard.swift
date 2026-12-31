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
    /// Onde o teste foi feito, só para pôr o ponto no mapa (as coordenadas nunca são escritas).
    var latitude: Double? = nil
    var longitude: Double? = nil
}

/// Cartão 16:9 para partilhar nas redes. A peça que fica na memória é o mapa de Portugal à direita,
/// com ondas de rádio na cor do operador a partir do sítio do teste; o resto fica calmo: fundo anil
/// com um azulejo quase invisível, o download em letra larga, as outras métricas soltas por baixo.
/// Cores fixas, porque uma imagem partilhada não segue o tema de quem a vê.
struct SpeedTestShareCard: View {
    let data: SpeedTestShareData

    static let size = CGSize(width: 800, height: 450)   // renderizado a 2× → 1600×900

    private let anil = Color(hex: 0x0C1F4F)      // fundo
    private let cobalto = Color(hex: 0x2A4FB0)   // traços do azulejo e do mapa
    private let cal = Color(hex: 0xF5F8FF)       // texto
    private let granito = Color(hex: 0x93A3CC)   // texto secundário

    private var networkOperator: Operator? {
        data.onWiFi ? nil : data.operatorName.flatMap(Operator.init(apiName:))
    }

    /// Cor das ondas e do ponto: a do operador; no Wi-Fi ou numa rede que não se conhece, um
    /// amarelo de sinal que se lê bem no anil.
    private var signal: Color { networkOperator?.color.mix(with: .white, by: 0.12) ?? Color(hex: 0xF2C14E) }

    /// Ponto do teste no mapa, só se cair dentro do continente (Açores, Madeira e estrangeiro ficam sem ponto).
    private var spot: CGPoint? {
        guard let lat = data.latitude, let lon = data.longitude else { return nil }
        return PortugalOutline.contains(latitude: lat, longitude: lon) ? PortugalOutline.unit(latitude: lat, longitude: lon) : nil
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            anil
            AzulejoPattern().stroke(cal.opacity(0.05), lineWidth: 1)
            map
            VStack(alignment: .leading, spacing: 0) {
                network
                Spacer(minLength: 0)
                headline
                Spacer(minLength: 0)
                metrics
                Spacer(minLength: 0)
                footer
            }
            .padding(.leading, 40)
            .padding(.vertical, 32)
            .frame(width: 520, alignment: .leading)
            .frame(maxHeight: .infinity)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    // MARK: Mapa

    private static let mapRect = CGRect(x: 548, y: 34, width: 214, height: 360)

    private var map: some View {
        let rect = Self.mapRect
        let fitted = PortugalOutline.fitted(in: rect)
        let center = spot.map { CGPoint(x: fitted.minX + $0.x * fitted.width, y: fitted.minY + $0.y * fitted.height) }
        return ZStack(alignment: .topLeading) {
            // Ondas: do ponto do teste, ou fracas a partir do centro do país quando não há ponto.
            let origin = center ?? CGPoint(x: fitted.midX, y: fitted.midY)
            ForEach(1..<9) { ring in
                Circle()
                    .stroke(signal.opacity((center == nil ? 0.25 : 0.7) * pow(0.74, Double(ring))), lineWidth: 2)
                    .frame(width: CGFloat(ring) * 64, height: CGFloat(ring) * 64)
                    .position(origin)
            }
            PortugalOutline()
                .fill(cal.opacity(0.07))
                .overlay(PortugalOutline().stroke(cal.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round)))
                .frame(width: fitted.width, height: fitted.height)
                .offset(x: fitted.minX, y: fitted.minY)
            if let center {
                Circle()
                    .fill(signal)
                    .overlay(Circle().stroke(anil, lineWidth: 3))
                    .frame(width: 16, height: 16)
                    .position(center)
                if let place = data.location {
                    let left = center.x > fitted.midX
                    Text(verbatim: place)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(cal)
                        .lineLimit(2)
                        .multilineTextAlignment(left ? .trailing : .leading)
                        .frame(width: 150, alignment: left ? .trailing : .leading)
                        .position(x: center.x + (left ? -89 : 89), y: center.y)
                }
            }
        }
    }

    // MARK: Texto

    private var network: some View {
        HStack(spacing: 10) {
            if let op = networkOperator {
                OperatorBadge(op: op, size: 28)
            } else {
                Image(systemName: data.onWiFi ? "wifi" : "antenna.radiowaves.left.and.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(anil)
                    .frame(width: 28, height: 28)
                    .background(signal, in: .circle)
            }
            Text(data.onWiFi ? "Wi-Fi" : (data.operatorName ?? String(localized: "Rede móvel")))
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(cal)
            if !data.onWiFi, let tech = data.technology {
                Text(verbatim: tech)
                    .font(.system(size: 13, weight: .bold).width(.expanded))
                    .foregroundStyle(anil)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(cal, in: .capsule)
            }
        }
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("Download", systemImage: "arrow.down")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(granito)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Self.speed(data.downloadMbps))
                    .font(.system(size: 92, weight: .black).width(.expanded))
                    .kerning(-2)
                    .monospacedDigit()
                    .foregroundStyle(cal)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("Mbps")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(granito)
            }
        }
    }

    private var metrics: some View {
        HStack(alignment: .top, spacing: 22) {
            metric("Upload", Self.speed(data.uploadMbps), unit: "Mbps")
            rule
            metric("Ping", Self.milliseconds(data.pingMs), unit: "ms")
            if let jitter = data.jitterMs {
                rule
                metric("Jitter", Self.milliseconds(jitter), unit: "ms")
            }
        }
        .fixedSize()
    }

    private var rule: some View { Rectangle().fill(cobalto).frame(width: 1, height: 52) }

    private func metric(_ title: LocalizedStringKey, _ value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(granito)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: value)
                    .font(.system(size: 30, weight: .bold).width(.expanded))
                    .monospacedDigit()
                    .foregroundStyle(cal)
                Text(verbatim: unit)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(granito)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: data.date.formatted(.dateTime.day().month(.wide).year().hour().minute()))
                .foregroundStyle(cal.opacity(0.85))
            if let server = data.server {
                HStack(spacing: 5) {
                    Text("Servidor")
                    Text(verbatim: server)
                }
                .foregroundStyle(granito)
            }
            HStack(spacing: 7) {
                TowerGlyph()
                    .stroke(cal, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                    .frame(width: 13, height: 15)
                Text("Portugal Towers").fontWeight(.bold)
                Text(verbatim: "portugaltowers.eu").foregroundStyle(granito)
            }
            .foregroundStyle(cal)
            .padding(.top, 6)
        }
        .font(.system(size: 13, weight: .medium))
        .lineLimit(1)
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

/// Contorno simplificado de Portugal continental (longitude, latitude), no sentido dos ponteiros
/// do relógio a partir da foz do Minho.
struct PortugalOutline: Shape {
    static let points: [(lon: Double, lat: Double)] = [
        (-8.87, 41.87), (-8.75, 41.97), (-8.63, 42.05), (-8.40, 42.08), (-8.20, 42.15), (-8.08, 42.06),
        (-7.90, 41.92), (-7.60, 41.87), (-7.42, 41.83), (-7.20, 41.88), (-7.00, 41.95), (-6.80, 41.99),
        (-6.55, 41.95), (-6.40, 41.80), (-6.20, 41.58), (-6.50, 41.30), (-6.80, 41.05), (-6.93, 40.85),
        (-6.80, 40.50), (-6.85, 40.25), (-7.02, 40.18), (-6.95, 39.95), (-7.00, 39.66), (-7.33, 39.64),
        (-7.25, 39.45), (-7.03, 39.20), (-7.15, 38.95), (-7.03, 38.80), (-7.25, 38.60), (-7.30, 38.40),
        (-6.95, 38.20), (-7.30, 37.98), (-7.50, 37.60), (-7.45, 37.40), (-7.40, 37.18), (-7.75, 37.08),
        (-7.95, 36.97), (-8.30, 37.08), (-8.65, 37.10), (-8.90, 37.02), (-8.99, 37.03), (-8.80, 37.35),
        (-8.80, 37.80), (-8.88, 38.10), (-8.78, 38.40), (-8.95, 38.48), (-9.20, 38.42), (-9.18, 38.65),
        (-9.42, 38.70), (-9.50, 38.78), (-9.40, 39.10), (-9.36, 39.36), (-9.10, 39.60), (-8.90, 40.15),
        (-8.72, 40.60), (-8.65, 41.00), (-8.78, 41.40), (-8.87, 41.87),
    ]
    private static let west = -9.50, east = -6.20, south = 36.97, north = 42.15
    /// Um grau de longitude a 39,5° N mede ~0,77 de um de latitude.
    static let aspect = (east - west) * 0.77 / (north - south)

    /// Posição relativa (0…1) dentro do retângulo do contorno.
    static func unit(latitude: Double, longitude: Double) -> CGPoint {
        CGPoint(x: (longitude - west) / (east - west), y: (north - latitude) / (north - south))
    }

    /// O maior retângulo com as proporções do país que cabe em `rect`, centrado.
    static func fitted(in rect: CGRect) -> CGRect {
        let width = min(rect.width, rect.height * aspect)
        let height = width / aspect
        return CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
    }

    /// Ponto dentro do contorno (par-ímpar).
    static func contains(latitude: Double, longitude: Double) -> Bool {
        var inside = false
        for (a, b) in zip(points, points.dropFirst()) where (a.lat > latitude) != (b.lat > latitude) {
            let crossing = a.lon + (latitude - a.lat) / (b.lat - a.lat) * (b.lon - a.lon)
            if longitude < crossing { inside.toggle() }
        }
        return inside
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (index, point) in Self.points.enumerated() {
            let unit = Self.unit(latitude: point.lat, longitude: point.lon)
            let position = CGPoint(x: rect.minX + unit.x * rect.width, y: rect.minY + unit.y * rect.height)
            if index == 0 { path.move(to: position) } else { path.addLine(to: position) }
        }
        path.closeSubpath()
        return path
    }
}

/// Azulejo de padrão: quadrícula de 45 pt com um círculo e quatro pétalas em cada peça.
private struct AzulejoPattern: Shape {
    func path(in rect: CGRect) -> Path {
        let tile: CGFloat = 45
        var path = Path()
        var y = rect.minY
        while y < rect.maxY {
            var x = rect.minX
            while x < rect.maxX {
                let cell = CGRect(x: x, y: y, width: tile, height: tile)
                path.addRect(cell)
                path.addEllipse(in: cell.insetBy(dx: tile * 0.28, dy: tile * 0.28))
                let c = CGPoint(x: cell.midX, y: cell.midY)
                for corner in [CGPoint(x: cell.minX, y: cell.minY), CGPoint(x: cell.maxX, y: cell.minY),
                               CGPoint(x: cell.maxX, y: cell.maxY), CGPoint(x: cell.minX, y: cell.maxY)] {
                    path.move(to: CGPoint(x: c.x, y: corner.y))
                    path.addQuadCurve(to: CGPoint(x: corner.x, y: c.y), control: c)
                }
                x += tile
            }
            y += tile
        }
        return path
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
            location: "Marco de Canaveses, distrito do Porto", date: .now,
            latitude: 41.18, longitude: -8.15)
        guard let png = render(sample)?.pngData(),
              let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? png.write(to: folder.appendingPathComponent("partilha.png"))
    }
}
#endif
