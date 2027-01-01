import SwiftUI
import MapKit

struct SitesMapView: View {
    @Binding var showSettings: Bool
    @State private var model = SitesMapModel()
    @State private var position: MapCameraPosition = .userLocation(fallback: .region(.portugal))
    @State private var selection: Site?
    @AppStorage("mapStyle") private var style: MapStyleChoice = .standard
    @Namespace private var mapScope
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        NavigationStack {
            Map(position: $position, scope: mapScope) {
                UserAnnotation()
                // Cada setor é um traço na cor do operador, do mastro para onde a face aponta, com um
                // ponto branco na ponta; tracejado quando o azimute ainda é estimado.
                ForEach(model.visibleSectors, id: \.mapID) { sector in
                    let tint = Operator(apiName: sector.operatorName)?.color ?? .gray
                    let tip = SectorWedge.tip(for: sector)
                    MapPolyline(coordinates: [sector.coordinate, tip])
                        .stroke(tint, style: StrokeStyle(lineWidth: 3.5, lineCap: .round,
                                                         dash: sector.measured ? [] : [6, 5]))
                    Annotation("", coordinate: tip, anchor: .center) {
                        Circle()
                            .fill(.white)
                            .frame(width: 9, height: 9)
                            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
                            .allowsHitTesting(false)
                    }
                    .annotationTitles(.hidden)
                }
                ForEach(model.items) { item in
                    switch item {
                    case .site(let site):
                        Annotation("", coordinate: site.coordinate, anchor: .center) {
                            // A ficha e as fotografias em edição sobrevivem à remoção do marcador
                            // quando se desloca o mapa ou se volta a agrupar as antenas.
                            let selected = selection?.id == site.id
                            Button { selection = site } label: {
                                SitePin(site: site, selected: selected, compact: model.isCompact && !selected)
                            }
                            .buttonStyle(.plain)
                        }
                        .annotationTitles(.hidden)
                    case .cluster(let cluster):
                        Annotation("", coordinate: cluster.coordinate, anchor: .center) {
                            Button {
                                withAnimation(.smooth) { position = .region(cluster.region) }
                            } label: {
                                ClusterPin(cluster: cluster)
                            }
                            .buttonStyle(.plain)
                        }
                        .annotationTitles(.hidden)
                    }
                }
            }
            .mapStyle(style.mapStyle)
            .mapControls { }
            .onMapCameraChange(frequency: .onEnd) { context in
                model.regionChanged(context.region)
            }
            .overlay(alignment: .top) {
                VStack(spacing: 10) {
                    filterBar
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 6) {
                            TowerLegendButton(mode: .map)
                            MapScaleView(scope: mapScope)
                                .allowsHitTesting(false)
                        }
                        Spacer(minLength: 4)
                        sideControls
                    }
                    .padding(.horizontal, 16)
                }
            }
            .overlay(alignment: .bottom) { statusBanner }
            .mapScope(mapScope)
            #if DEBUG
            // Capturas do GitHub Actions: o mapa perto do Saldanha, para se verem os setores.
            .task {
                if UserDefaults.standard.string(forKey: "captureScreen") == "map" {
                    position = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 38.7369, longitude: -9.1427),
                                                          span: MKCoordinateSpan(latitudeDelta: 0.014, longitudeDelta: 0.014)))
                }
            }
            #endif
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $selection) { site in
                NavigationStack {
                    SiteDetailView(site: site, showsMap: false)
                        .id(site.id)
                }
                .presentationDetents([.fraction(0.4), .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.4)))
            }
        }
    }

    // MARK: Filtros (inspirado no GeoRadio: operador + tecnologia sempre à mão)

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(Operator.allCases) { op in
                        FilterChip(title: op.rawValue, color: op.color, isOn: model.operators.contains(op)) {
                            model.operators.formSymmetricDifference([op])
                        }
                    }
                    ForEach(["4g", "5g"], id: \.self) { tech in
                        FilterChip(title: tech.uppercased(), color: Palette.accent, isOn: model.technologies.contains(tech)) {
                            model.technologies.formSymmetricDifference([tech])
                        }
                    }
                    FilterChip(title: String(localized: "Partilhadas", comment: "Filtro do mapa: antenas partilhadas por vários operadores"), color: Operator.sharedColor, isOn: model.sharedOnly) {
                        model.sharedOnly.toggle()
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.vertical, 6)
    }

    private var sideControls: some View {
        let layout = verticalSizeClass == .compact
            ? AnyLayout(HStackLayout(spacing: 10))
            : AnyLayout(VStackLayout(spacing: 10))
        return GlassEffectContainer(spacing: 10) {
            layout {
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape").frame(width: 22, height: 22)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Definições")

                MapUserLocationButton(scope: mapScope)
                    .buttonBorderShape(.circle)

                Menu {
                    Picker("Tipo de mapa", selection: $style) {
                        ForEach(MapStyleChoice.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                    }
                } label: {
                    Image(systemName: "square.3.layers.3d").frame(width: 22, height: 22)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Tipo de mapa")
                .accessibilityIdentifier("map.style")

                // A bússola ocupa uma posição própria, sem a sobreposição automática do MapKit.
                MapCompass(scope: mapScope)
                    .mapControlVisibility(.visible)
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("Orientar para norte")
            }
        }
    }

    @ViewBuilder
    private var statusBanner: some View {
        let text: String? = if model.tooFarOut {
            String(localized: "Aproxima o mapa para veres as antenas")
        } else if let error = model.error {
            error
        } else if model.isLoading {
            String(localized: "A carregar antenas…")
        } else {
            nil
        }
        if let text {
            Text(text)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: .capsule)
                .padding(.bottom, 24)
                .transition(.opacity)
        }
    }
}

private struct FilterChip: View {
    let title: String
    let color: Color
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(title).font(.subheadline.weight(.medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .glassEffect(isOn ? .regular.tint(color.opacity(0.35)).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Bolha de antenas próximas: disco claro com o número e um anel com a parte de cada operador.
/// Tocar aproxima o mapa até as antenas se separarem.
struct ClusterPin: View {
    let cluster: SiteCluster

    var body: some View {
        let counts = cluster.operatorCounts
        let total = max(counts.map(\.count).reduce(0, +), 1)
        let n = cluster.count
        let size: CGFloat = n < 10 ? 30 : n < 100 ? 36 : 42
        let ring: CGFloat = 4.5
        let starts = counts.indices.map { i in counts[..<i].map(\.count).reduce(0, +) }
        ZStack {
            if counts.isEmpty {
                Circle().stroke(Color.gray, lineWidth: ring)
            } else {
                ForEach(Array(counts.enumerated()), id: \.offset) { i, entry in
                    Circle()
                        .trim(from: CGFloat(starts[i]) / CGFloat(total),
                              to: CGFloat(starts[i] + entry.count) / CGFloat(total))
                        .stroke(entry.op.color, style: StrokeStyle(lineWidth: ring, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
            }
            Circle()
                .fill(RadialGradient(colors: [.white, Color(white: 0.86)], center: .init(x: 0.4, y: 0.35),
                                     startRadius: 0, endRadius: size * 0.5))
                .padding(ring / 2)
            Text(n.formatted(.number.grouping(.never)))
                .font(.system(size: n < 100 ? 13 : 12, weight: .bold, design: .rounded))
                .foregroundStyle(Color(white: 0.2))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(ring + 1)
        }
        .frame(width: size, height: size)
        .overlay(Circle().stroke(.white, lineWidth: 1.5).padding(-ring / 2 - 0.75))
        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
        .contentShape(Circle())
        .accessibilityLabel(String(localized: "\(n) antenas"))
        .accessibilityAddTraits(.isButton)
    }
}

/// Marcador de antena: disco claro com uma torre e um anel grosso na cor do operador,
/// dividido em arcos iguais nas antenas partilhadas.
struct SitePin: View {
    let operators: [Operator]
    var selected = false
    var compact = false

    var body: some View {
        if compact { dot } else { full }
    }

    /// Versão pequena para o mapa afastado: disco na cor do operador (em fatias nas partilhadas)
    /// com a antena a branco. Continua a ler-se como uma antena, não como um ponto solto.
    private var dot: some View {
        let ops = operators
        return ZStack {
            if ops.count <= 1 {
                Circle().fill(ops.first?.color ?? .gray)
            } else {
                ForEach(Array(ops.enumerated()), id: \.offset) { index, op in
                    Circle()
                        .trim(from: CGFloat(index) / CGFloat(ops.count), to: CGFloat(index + 1) / CGFloat(ops.count))
                        .stroke(op.color, lineWidth: 9)
                        .rotationEffect(.degrees(-90))
                        .padding(4.5)
                }
            }
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: 18, height: 18)
        .overlay(Circle().stroke(.white, lineWidth: 1.5))
        .shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5)
    }

    private var full: some View {
        let ops = operators
        let size: CGFloat = selected ? 48 : 34
        let ring: CGFloat = selected ? 9 : 7
        return ZStack {
            // Anel grosso por operador; nas partilhadas, metades de cima e de baixo (começa às 9 h).
            if ops.isEmpty {
                Circle().stroke(Color.gray, lineWidth: ring).padding(ring / 2)
            } else {
                ForEach(Array(ops.enumerated()), id: \.offset) { index, op in
                    Circle()
                        .trim(from: CGFloat(index) / CGFloat(ops.count), to: CGFloat(index + 1) / CGFloat(ops.count))
                        .stroke(op.color, style: StrokeStyle(lineWidth: ring, lineCap: .butt))
                        .rotationEffect(.degrees(180))
                        .padding(ring / 2)
                }
            }
            // Disco interior cinzento claro, com um fio branco a separá-lo do anel
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.96), Color(white: 0.82)], startPoint: .top, endPoint: .bottom))
                .overlay(Circle().stroke(.white, lineWidth: 1.2))
                .padding(ring)
            TowerGlyph()
                .stroke(Color(white: 0.38), style: StrokeStyle(lineWidth: selected ? 1.6 : 1.3, lineCap: .round, lineJoin: .round))
                .padding(ring + size * 0.12)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.35), radius: 2.5, y: 1)
        .animation(.snappy, value: selected)
        .accessibilityLabel(ops.isEmpty ? String(localized: "Antena") : String(localized: "Antena \(ops.map(\.rawValue).formatted(.list(type: .and)))"))
    }
}

extension SitePin {
    init(site: Site, selected: Bool = false, compact: Bool = false) {
        self.init(operators: site.knownOperators, selected: selected, compact: compact)
    }
}

/// Torre treliçada com ondas de rádio, desenhada à mão (não existe símbolo SF equivalente).
struct TowerGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width, h = rect.height
        let top = CGPoint(x: rect.midX, y: rect.minY + h * 0.30)
        let left = CGPoint(x: rect.midX - w * 0.20, y: rect.maxY)
        let right = CGPoint(x: rect.midX + w * 0.20, y: rect.maxY)
        // Pernas
        p.move(to: left); p.addLine(to: top); p.addLine(to: right)
        // Travessas e diagonais
        func point(_ t: CGFloat, _ from: CGPoint) -> CGPoint {
            CGPoint(x: top.x + (from.x - top.x) * t, y: top.y + (from.y - top.y) * t)
        }
        for t in [0.45, 0.75] as [CGFloat] {
            p.move(to: point(t, left)); p.addLine(to: point(t, right))
        }
        p.move(to: point(0.45, left)); p.addLine(to: point(0.75, right))
        p.move(to: point(0.45, right)); p.addLine(to: point(0.75, left))
        // Antena no topo
        p.addEllipse(in: CGRect(x: top.x - w * 0.05, y: top.y - h * 0.10, width: w * 0.10, height: w * 0.10))
        // Ondas
        let c = CGPoint(x: top.x, y: top.y - h * 0.05)
        for (r, span) in [(w * 0.22, 40.0), (w * 0.38, 38.0)] {
            p.move(to: CGPoint(x: c.x + r * cos(Angle.degrees(-span).radians), y: c.y + r * sin(Angle.degrees(-span).radians)))
            p.addArc(center: c, radius: r, startAngle: .degrees(-span), endAngle: .degrees(span), clockwise: false)
            p.move(to: CGPoint(x: c.x + r * cos(Angle.degrees(180 - span).radians), y: c.y + r * sin(Angle.degrees(180 - span).radians)))
            p.addArc(center: c, radius: r, startAngle: .degrees(180 - span), endAngle: .degrees(180 + span), clockwise: false)
        }
        return p
    }
}

enum MapStyleChoice: String, CaseIterable, Identifiable {
    case standard, hybrid, imagery
    var id: String { rawValue }

    var label: String {
        switch self {
        case .standard: String(localized: "Mapa", comment: "Tipo de mapa")
        case .hybrid: String(localized: "Híbrido", comment: "Tipo de mapa")
        case .imagery: String(localized: "Satélite", comment: "Tipo de mapa")
        }
    }

    var symbol: String {
        switch self {
        case .standard: "map"
        case .hybrid: "map.fill"
        case .imagery: "globe.europe.africa.fill"
        }
    }

    var mapStyle: MapStyle {
        switch self {
        case .standard: .standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false)
        case .hybrid: .hybrid(elevation: .realistic, pointsOfInterest: .excludingAll, showsTraffic: false)
        case .imagery: .imagery(elevation: .realistic)
        }
    }
}

extension MKCoordinateRegion {
    static let portugal = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 39.5, longitude: -8.0),
        span: MKCoordinateSpan(latitudeDelta: 6.0, longitudeDelta: 4.5)
    )
}

/// Leque de uma face no mapa, como nas apps de rádio: ±30° à volta do azimute (as três faces
/// ficam separadas por um vão) e um raio curto, porque o alcance real tapava o mapa todo.
nonisolated enum SectorWedge {
    static let halfAngle = 30.0
    static let radiusMeters = 260.0

    static func coordinates(for sector: Sector) -> [CLLocationCoordinate2D] {
        let center = sector.coordinate
        let radius = min(radiusMeters, sector.rangeMeters ?? radiusMeters)
        let metersPerDegreeLat = 111_320.0
        let metersPerDegreeLon = metersPerDegreeLat * max(cos(center.latitude * .pi / 180), 0.2)
        let arc = stride(from: sector.azimuth - halfAngle, through: sector.azimuth + halfAngle, by: 6).map { bearing in
            let radians = bearing * .pi / 180
            return CLLocationCoordinate2D(latitude: center.latitude + radius * cos(radians) / metersPerDegreeLat,
                                          longitude: center.longitude + radius * sin(radians) / metersPerDegreeLon)
        }
        return [center] + arc + [center]
    }

    /// Ponta do traço de um setor: na direção do azimute, a ~200 m do mastro (menos se o alcance
    /// medido for mais curto).
    static let lineMeters = 200.0

    static func tip(for sector: Sector) -> CLLocationCoordinate2D {
        let center = sector.coordinate
        let length = min(lineMeters, sector.rangeMeters ?? lineMeters)
        let radians = sector.azimuth * .pi / 180
        let metersPerDegreeLat = 111_320.0
        let metersPerDegreeLon = metersPerDegreeLat * max(cos(center.latitude * .pi / 180), 0.2)
        return CLLocationCoordinate2D(latitude: center.latitude + length * cos(radians) / metersPerDegreeLat,
                                      longitude: center.longitude + length * sin(radians) / metersPerDegreeLon)
    }
}
