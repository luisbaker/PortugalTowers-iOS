import SwiftUI
import MapKit

struct SitesMapView: View {
    @Binding var showSettings: Bool
    @State private var model = SitesMapModel()
    @State private var position: MapCameraPosition = {
        #if DEBUG
        if UserDefaults.standard.integer(forKey: "captureSite") > 0 { return .region(.portugal) }
        #endif
        return .userLocation(fallback: .region(.portugal))
    }()
    @State private var selection: Site?
    @State private var siteDetent: PresentationDetent = .fraction(0.4)
    @State private var lastCamera: MapCamera?
    @State private var mapHeading = 0.0
    @State private var selectedStations: [SiteRadio.MapStation] = []
    #if DEBUG
    @State private var captureHandled = false
    #endif
    @AppStorage("mapStyle") private var style: MapStyleChoice = .standard
    @Namespace private var mapScope
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        NavigationStack {
            ZStack {
                if let selection {
                    GeometryReader { proxy in
                        SiteMapPreview(site: selection, stations: selectedStations,
                                       aboveSheet: true, style: style)
                            .id(selection.id)
                            .frame(height: proxy.size.height * 0.60 + proxy.safeAreaInsets.bottom * 0.45)
                    }
                } else {
                    browsingMap
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $selection) { site in
                NavigationStack {
                    SiteDetailView(site: site, showsMap: false,
                                   sectors: model.visibleSectors.filter { $0.siteID == site.id }) { stations in
                        guard selection?.id == site.id else { return }
                        selectedStations = stations.filter {
                            (model.operators.isEmpty || model.operators.contains($0.op)) &&
                            (model.technologies.isEmpty || model.technologies.contains($0.technology.lowercased()))
                        }
                    }
                    .id(site.id)
                }
                .presentationDetents([.fraction(0.4), .fraction(0.73), .large], selection: $siteDetent)
                .presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.4)))
            }
        }
        #if DEBUG
        // Uma captura por arranque. Nunca substituir um gesto ou uma ficha já aberta.
        .task {
            guard !captureHandled, UserDefaults.standard.string(forKey: "captureScreen") == "map" else { return }
            let id = UserDefaults.standard.integer(forKey: "captureSite")
            if id > 0 {
                guard let result = try? await APIClient.shared.site(id: id), !Task.isCancelled,
                      result.site.id == id, CLLocationCoordinate2DIsValid(result.site.coordinate),
                      !position.positionedByUser, selection == nil else { return }
                captureHandled = true
                position = .region(MKCoordinateRegion(center: result.site.coordinate,
                                                       span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)))
                if !UserDefaults.standard.bool(forKey: "captureMapOnly") {
                    lastCamera = nil
                    open(result.site)
                }
                return
            }
            #if targetEnvironment(simulator)
            captureHandled = true
            // Só as capturas automáticas do simulador usam o Saldanha como cenário.
            position = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 38.7369, longitude: -9.1427),
                                                   span: MKCoordinateSpan(latitudeDelta: 0.014, longitudeDelta: 0.014)))
            #endif
        }
        #endif
    }

    private func open(_ site: Site) {
        // A ficha tem a sua própria câmara. Ao voltar, manter até o zoom e a rotação do mapa.
        if let lastCamera { position = .camera(lastCamera) }
        selectedStations = []
        siteDetent = .fraction(0.4)
        selection = site
    }

    private var browsingMap: some View {
        let byTower = Dictionary(grouping: model.visibleSectors, by: \.siteID)
        return Map(position: $position, scope: mapScope) {
            UserAnnotation()
            ForEach(model.items) { item in
                switch item {
                case .site(let site):
                    Annotation("", coordinate: site.coordinate, anchor: .center) {
                        // A ficha e as fotografias em edição sobrevivem à remoção do marcador
                        // quando se desloca o mapa ou se volta a agrupar as antenas.
                        Button {
                            open(site)
                        } label: {
                            SitePin(site: site, compact: model.isCompact)
                                .background {
                                    if let faces = byTower[site.id] {
                                        AzimuthMarks(faces: faces, heading: mapHeading)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("map.site.\(site.id)")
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
        .onMapCameraChange(frequency: .continuous) { context in
            if mapHeading != context.camera.heading { mapHeading = context.camera.heading }
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            lastCamera = context.camera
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
    }

    // MARK: Filtros (inspirado no GeoRadio: operador + tecnologia sempre à mão)

    private var filterBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { operatorFilters; otherFilters(compact: false) }
            HStack(spacing: 8) { operatorFilters; otherFilters(compact: true) }
            VStack(spacing: 6) { operatorFilters; otherFilters(compact: false) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private var operatorFilters: some View {
        HStack(spacing: 0) {
            ForEach(Operator.allCases) { op in
                FilterChip(title: op.rawValue, isOn: model.operators.contains(op)) {
                    model.operators.formSymmetricDifference([op])
                } label: {
                    OperatorBadge(op: op, size: 28)
                }
                .accessibilityIdentifier("map.filter.\(op.mnc)")
            }
        }
        .glassEffect(.regular, in: .capsule)
    }

    private func otherFilters(compact: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(["4g", "5g"], id: \.self) { tech in
                FilterChip(title: tech.uppercased(), isOn: model.technologies.contains(tech)) {
                    model.technologies.formSymmetricDifference([tech])
                } label: {
                    Text(verbatim: tech.uppercased())
                }
                .accessibilityIdentifier("map.filter.\(tech)")
            }
            Divider().frame(height: 18)
            let shared = String(localized: "Partilhadas", comment: "Filtro do mapa: antenas partilhadas por vários operadores")
            FilterChip(title: shared, isOn: model.sharedOnly) {
                model.sharedOnly.toggle()
            } label: {
                if compact {
                    Image(systemName: "person.2.fill")
                } else {
                    Text(verbatim: shared).padding(.horizontal, 12)
                }
            }
            .accessibilityIdentifier("map.filter.shared")
        }
        .font(.subheadline.weight(.semibold))
        .glassEffect(.regular, in: .capsule)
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

private struct FilterChip<Label: View>: View {
    let title: String
    let isOn: Bool
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
                .frame(minWidth: 44, minHeight: 44)
                .background {
                    if isOn {
                        Capsule().fill(Palette.accent.opacity(0.16))
                            .overlay(Capsule().strokeBorder(Palette.accent, lineWidth: 2))
                            .padding(2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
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

/// Símbolos de orientação presos ao pino. O seu tamanho em pontos é independente
/// da escala do mapa. Só na ficha aberta se representam distâncias geográficas.
private struct AzimuthMarks: View {
    let faces: [Sector]
    let heading: Double

    var body: some View {
        Canvas { context, size in
            let origin = CGPoint(x: size.width / 2, y: size.height / 2)
            for face in faces {
                let angle = (face.azimuth - heading) * .pi / 180
                let end = CGPoint(x: origin.x + 37 * sin(angle), y: origin.y - 37 * cos(angle))
                let color = Operator(apiName: face.operatorName)?.color ?? .gray
                var path = Path()
                path.move(to: origin)
                path.addLine(to: end)
                context.stroke(path, with: .color(color),
                               style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: face.measured ? [] : [4, 4]))
                let dot = Path(ellipseIn: CGRect(x: end.x - 3, y: end.y - 3, width: 6, height: 6))
                context.fill(dot, with: .color(.white))
                context.stroke(dot, with: .color(color))
            }
        }
        .frame(width: 84, height: 84)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
