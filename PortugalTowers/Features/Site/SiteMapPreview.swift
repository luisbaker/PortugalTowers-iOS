import SwiftUI
import MapKit

/// O contorno vem exclusivamente de /coverage/cells. O azimute e o alcance
/// do catálogo de setores não descrevem os pontos observados por célula.
struct SiteMapPreview: View {
    private typealias Mast = SiteRadio.MapStation
    private enum Panel { case stations, cells, legend }
    private struct Footprint: Identifiable {
        let cell: CoverageCell
        let point: CLLocationCoordinate2D
        let distance: Double
        var id: String { cell.id }

        init?(cell: CoverageCell, origin: CLLocationCoordinate2D) {
            guard let farthest = cell.outline.map({ ($0, origin.distance(to: $0)) })
                .max(by: { $0.1 < $1.1 }) else { return nil }
            self.cell = cell
            point = farthest.0
            distance = farthest.1
        }

        var label: String {
            let code = cell.localID.map { "CID \($0)" } ?? "\(cell.technology == "4G" ? "ECI" : "NCI") \(cell.cid)"
            return cell.pci.map { "\(code) · PCI \($0)" } ?? code
        }
        var metres: String { "≈ " + Formatters.distance(distance) }
    }

    let site: Site
    private let masts: [Mast]
    private let aboveSheet: Bool
    private let style: MapStyleChoice
    @Environment(AppSettings.self) private var settings
    @Environment(RadioStatus.self) private var radio
    @State private var position: MapCameraPosition
    @State private var camera: MapCamera
    @State private var expanded = false
    @State private var moved = false
    @State private var panel: Panel?
    @State private var selectedID: String?
    @State private var selectedCell: String?
    @State private var isolated = false
    @State private var viewport: MKMapRect?
    @State private var anchors: [NumberAnchor] = []
    @State private var cache: [Operator: [Footprint]] = [:]
    @State private var failed: Operator?
    @State private var retry = 0

    init(site: Site, stations: [SiteRadio.MapStation], aboveSheet: Bool = false,
         style: MapStyleChoice = .standard) {
        self.site = site
        self.aboveSheet = aboveSheet
        self.style = style
        masts = stations
        let initial = MapCamera(centerCoordinate: site.coordinate, distance: 700)
        _camera = State(initialValue: initial)
        _position = State(initialValue: .camera(initial))
    }

    private var mast: Mast? {
        let slot = radio.sims.first(where: \.carriesData)?.slot ?? 1
        let preferred = settings.operatorFor(slot: slot)
        return masts.first { $0.id == selectedID } ?? masts.first { $0.op == preferred } ?? masts.first
    }

    private var cells: [Footprint] {
        guard let mast else { return [] }
        return cache[mast.op, default: []].filter { mast.accepts($0.cell, siteID: site.id) }
    }

    private var missing: [String] {
        guard let mast, cache[mast.op] != nil else { return [] }
        return mast.cellIDs.subtracting(cells.map(\.cell.cid)).sorted().map { id in
            if let local = CellIdentity.localCellId(cid: id, enb: mast.node, technology: mast.technology) {
                return "CID \(local)"
            }
            return String(id)
        }
    }

    private var visible: [Footprint] {
        if isolated, let focus = cells.first(where: { $0.id == selectedCell }) { return [focus] }
        return cells
    }

    var body: some View {
        Group {
            if aboveSheet {
                map
            } else {
                preview
            }
        }
        .onChange(of: mast?.id, initial: true) { _, id in
            selectedID = id
            panel = nil
            selectedCell = nil
            isolated = false
        }
        .task(id: "\(site.id):\(mast?.op.mnc ?? 0):\(retry)") {
            guard let op = mast?.op, cache[op] == nil else { return }
            failed = nil
            do {
                let rows = try await APIClient.shared.coverage(siteID: site.id, op: op)
                guard !Task.isCancelled else { return }
                cache[op] = rows.compactMap { Footprint(cell: $0, origin: site.coordinate) }
                    .sorted { $0.cell.cid < $1.cell.cid }
            } catch {
                if !Task.isCancelled { failed = op }
            }
        }
        .onChange(of: visible.map(\.id)) { _, _ in
            // Nunca recentrar em resposta a um pedido tardio depois de um gesto.
            if !moved && !position.positionedByUser { fit() }
        }
    }

    private var preview: some View {
        ZStack(alignment: .topLeading) {
            if !expanded {
                map
                if panel == nil {
                    Button {
                        position = .camera(camera)
                        expanded = true
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 28, height: 28)
                    }
                    .buttonBorderShape(.circle)
                    .buttonStyle(.glass)
                    .accessibilityLabel("Abrir mapa em ecrã inteiro")
                    .accessibilityIdentifier("site.map.expand")
                    .padding(10)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: masts.isEmpty ? 220 : 292)
        .fullScreenCover(isPresented: $expanded) {
            NavigationStack {
                map
                    .navigationTitle("Antena \(site.id)")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Fechar", systemImage: "xmark") {
                                position = .camera(camera)
                                panel = nil
                                expanded = false
                            }
                        }
                    }
            }
        }
    }

    private var map: some View {
        let contours = visible
        let tint = mast?.op.color ?? Color.accentColor
        return MapReader { proxy in
            coverageMap(contours, tint: tint)
                .onTapGesture { location in
                    tapMap(location, proxy: proxy, contours: contours)
                }
                .overlay {
                    GeometryReader { geo in
                        let key = NumberLayoutKey(ids: contours.map(\.id), size: geo.size)
                        cellNumbers(contours, proxy: proxy, size: geo.size, tint: tint)
                            .onChange(of: key, initial: true) { _, layout in
                                anchors = fixedAnchors(for: contours, size: layout.size)
                            }
                    }
                }
        }
        .overlay(alignment: .top) {
            if let mast {
                Button { panel = .stations } label: {
                    HStack(spacing: 5) {
                        stationLabel(mast)
                        if masts.count > 1 { Image(systemName: "chevron.up.chevron.down").font(.caption) }
                    }
                }
                .buttonStyle(.glass)
                .allowsHitTesting(masts.count > 1)
                .accessibilityLabel(Text(verbatim: mast.title))
                .accessibilityIdentifier("site.map.station")
                .padding(.top, 10)
                .padding(.horizontal, 58)
            }
        }
        .overlay(alignment: .topTrailing) { zoomButtons }
        .overlay(alignment: .bottom) {
            if let mast { controls(mast).padding(.bottom, 18).padding(.horizontal, 8) }
        }
        .overlay {
            if let panel { selector(panel) }
        }
    }

    private func coverageMap(_ contours: [Footprint], tint: Color) -> some View {
        let chosen = contours.first { $0.id == selectedCell }
        let dim = chosen != nil && contours.count > 1
        return Map(position: $position, interactionModes: [.pan, .zoom]) {
            ForEach(contours) { footprint in
                MapPolygon(coordinates: footprint.cell.outline)
                    .foregroundStyle(tint.opacity(dim ? 0.018 : contours.count == 1 ? 0.19 : 0.065))
                    .stroke(tint.opacity(dim ? 0.37 : 1), lineWidth: dim ? 1 : contours.count == 1 ? 2.8 : 1.5)
                    .mapOverlayLevel(level: .aboveLabels)
            }
            if let chosen {
                MapPolygon(coordinates: chosen.cell.outline)
                    .foregroundStyle(tint.opacity(dim ? 0.30 : 0.12))
                    .stroke(tint, lineWidth: 3.5)
                    .mapOverlayLevel(level: .aboveLabels)
            }
            if contours.count == 1, let footprint = contours.first {
                Annotation("", coordinate: footprint.point, anchor: .bottom) {
                    VStack(spacing: 0) {
                        Text(verbatim: footprint.metres)
                            .font(.caption.bold().monospacedDigit())
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(.regularMaterial, in: Capsule())
                            .overlay(Capsule().strokeBorder(tint))
                        Circle().fill(tint).frame(width: 8, height: 8)
                    }
                    .accessibilityIdentifier("site.map.distance")
                }
                .annotationTitles(.hidden)
            }
            Annotation("", coordinate: site.coordinate) {
                SitePin(site: site, selected: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Antena \(site.id)")
                    .accessibilityIdentifier("site.pin.\(site.id)")
            }
            .annotationTitles(.hidden)
        }
        .mapStyle(style.mapStyle)
        .mapControls { }
        .onMapCameraChange(frequency: .continuous) { context in
            viewport = context.rect
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            camera = context.camera
            if position.positionedByUser { moved = true }
        }
    }

    private var zoomButtons: some View {
        GlassEffectContainer(spacing: 6) {
            VStack(spacing: 8) {
                Button { fit() } label: {
                    Image(systemName: "scope").frame(width: 28, height: 28)
                }
                .accessibilityLabel("Centrar na antena")
                .accessibilityIdentifier("site.map.center")
                Button { move(distance: camera.distance / 2) } label: {
                    Image(systemName: "plus").frame(width: 28, height: 28)
                }
                .accessibilityLabel("Aproximar")
                .accessibilityIdentifier("site.map.in")
                Button { move(distance: camera.distance * 2) } label: {
                    Image(systemName: "minus").frame(width: 28, height: 28)
                }
                .accessibilityLabel("Afastar")
                .accessibilityIdentifier("site.map.out")
            }
            .buttonBorderShape(.circle)
            .buttonStyle(.glass)
        }
        .padding(10)
    }

    private func stationLabel(_ station: Mast) -> some View {
        HStack(spacing: 7) {
            OperatorBadge(op: station.op, size: 23).accessibilityHidden(true)
            Text(verbatim: station.title).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.74)
        }
    }

    @ViewBuilder private func controls(_ station: Mast) -> some View {
        if failed == station.op {
            Button { retry += 1 } label: {
                Label("Tentar novamente", systemImage: "arrow.clockwise")
            }
            .accessibilityHint("Não foi possível carregar os contornos.")
            .buttonStyle(.glass)
        } else if cache[station.op] == nil {
            ProgressView("A carregar contornos…").padding(8).glassEffect()
        } else if cells.isEmpty {
            Text("Sem contornos registados").font(.subheadline).padding(10).glassEffect()
                .accessibilityIdentifier("site.map.empty")
        } else {
            HStack(spacing: 8) {
                Button { panel = .cells } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.3.layers.3d")
                        if let choice = cells.first(where: { $0.id == selectedCell }) {
                            Text(verbatim: choice.label + (isolated ? "" : " · " + choice.metres))
                        } else {
                            Text("Células")
                            Text(verbatim: "\(cells.count)").monospacedDigit()
                        }
                        Image(systemName: "chevron.up").font(.caption2.bold())
                    }
                    .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.8)
                }
                .accessibilityIdentifier("site.map.cells")
                Button { panel = .legend } label: { Image(systemName: "info.circle") }
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Contornos das células")
                    .accessibilityIdentifier("site.map.legend")
            }
            .buttonStyle(.glass)
        }
    }

    private func selector(_ kind: Panel) -> some View {
        ZStack {
            Color.black.opacity(0.16).onTapGesture { panel = nil }.accessibilityHidden(true)
            VStack(spacing: 0) {
                HStack {
                    if kind == .stations { Text("Operador") } else { Text("Contornos das células") }
                    Spacer()
                    Button("Fechar", systemImage: "xmark") { panel = nil }
                        .labelStyle(.iconOnly)
                        .frame(width: 38, height: 38)
                }
                .font(.subheadline.bold())
                Divider()
                ScrollView {
                    VStack(spacing: 0) {
                        switch kind {
                        case .stations:
                            ForEach(masts) { other in
                                Button {
                                    selectedID = other.id
                                    select(nil)
                                } label: {
                                    row(checked: selectedID == other.id) { stationLabel(other) }
                                }
                                .accessibilityIdentifier("site.map.station.\(other.op.mnc).\(other.node)")
                                Divider()
                            }
                        case .cells:
                            Button { select(nil) } label: {
                                row(checked: selectedCell == nil) { Text("Todas as células").fontWeight(.semibold) }
                            }
                            .accessibilityIdentifier("site.map.cells.all")
                            ForEach(cells) { footprint in
                                Divider()
                                Button { select(footprint.id) } label: {
                                    row(checked: selectedCell == footprint.id) {
                                        Text(verbatim: footprint.label)
                                        Spacer(minLength: 4)
                                        Text(verbatim: footprint.metres).foregroundStyle(.secondary)
                                    }
                                }
                                .accessibilityIdentifier("site.map.cell.\(footprint.cell.cid)")
                            }
                            if !missing.isEmpty {
                                Divider()
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Sem contornos registados").font(.caption.weight(.medium))
                                    Text(verbatim: missing.joined(separator: " · "))
                                }
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 10)
                                .accessibilityIdentifier("site.map.unmeasured")
                            }
                        case .legend:
                            Text("Os contornos unem os pontos registados por célula. A distância é medida da antena ao ponto mais afastado do contorno. Pode haver zonas sem cobertura no interior.")
                                .padding(.vertical, 14)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: kind == .cells ? 510 : kind == .stations ? CGFloat(masts.count) * 47 : 158)
            }
            .font(.subheadline.monospacedDigit())
            .buttonStyle(.plain)
            .padding(.horizontal, 16).padding(.vertical, 6)
            .frame(maxWidth: 330)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
            .padding(12)
        }
    }

    private func row<Content: View>(checked: Bool, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 6) {
            content()
            Spacer(minLength: 0)
            Image(systemName: "checkmark").font(.caption.bold())
                .foregroundStyle(Color.accentColor).opacity(checked ? 1 : 0)
        }
        .frame(minHeight: 46).contentShape(Rectangle())
    }

    private func select(_ id: String?) {
        isolated = id != nil
        selectedCell = id
        panel = nil
        moved = false
        fit()
    }

    private func fittedRect(_ contours: [Footprint]) -> MKMapRect {
        let origin = MKMapPoint(site.coordinate)
        var rect = MKMapRect(origin: origin, size: MKMapSize(width: 1, height: 1))
        for footprint in contours {
            for coordinate in footprint.cell.outline {
                rect = rect.union(MKMapRect(origin: MKMapPoint(coordinate), size: .init(width: 1, height: 1)))
            }
        }
        return rect.insetBy(dx: -rect.width * 0.24, dy: -rect.height * 0.34)
    }

    private func fit() {
        let contours = visible
        position = contours.isEmpty
            ? .camera(MapCamera(centerCoordinate: site.coordinate, distance: 700))
            : .rect(fittedRect(contours))
    }

    private func move(distance: Double) {
        moved = true
        camera = MapCamera(centerCoordinate: camera.centerCoordinate, distance: max(40, min(distance, 40_000_000)))
        withAnimation(.snappy) { position = .camera(camera) }
    }

    // MARK: Números e seleção de células

    private struct NumberLayoutKey: Equatable {
        let ids: [String]
        let size: CGSize
    }

    private struct NumberAnchor {
        let id: String
        let coordinate: CLLocationCoordinate2D
        let reference: CellLabelLayout.Placement
    }

    private struct NumberTag: Identifiable {
        let footprint: Footprint
        let text: String
        let placement: CellLabelLayout.Placement
        var id: String { footprint.id }
    }

    /// O destaque direto mantém o enquadramento para comparar células. A lista
    /// continua a permitir isolar uma célula e ampliar o respetivo contorno.
    private func highlight(_ id: String?) {
        if isolated {
            select(nil)
        } else {
            selectedCell = id == selectedCell ? nil : id
        }
    }

    private func tapMap(_ point: CGPoint, proxy: MapProxy, contours: [Footprint]) {
        if let pin = proxy.convert(site.coordinate, to: .local), hypot(point.x - pin.x, point.y - pin.y) < 27 {
            highlight(nil)
            return
        }
        guard let coordinate = proxy.convert(point, from: .local) else { return }
        let location = MKMapPoint(coordinate)
        let hits = contours.filter { contour in
            let path = CGMutablePath()
            path.addLines(between: contour.cell.outline.map {
                let p = MKMapPoint($0)
                return CGPoint(x: p.x, y: p.y)
            })
            path.closeSubpath()
            return path.contains(CGPoint(x: location.x, y: location.y))
        }
        // Um toque repetido percorre as células que partilham a mesma área.
        if let current = hits.firstIndex(where: { $0.id == selectedCell }) {
            highlight(hits.dropFirst(current + 1).first?.id)
        } else {
            highlight(hits.first?.id)
        }
    }

    /// Distribuir apenas quando muda o conjunto de células ou o tamanho da vista.
    /// Um movimento da câmara nunca decide outra vez onde fica o número no setor.
    private func fixedAnchors(for contours: [Footprint], size: CGSize) -> [NumberAnchor] {
        guard !contours.isEmpty, size.width > 0, size.height > 0 else { return [] }
        let base = CellLabelLayout.Reference(size: size, rect: fittedRect(contours))
        let tip = contours.count == 1 ? contours.first.map { base.project($0.point) } : nil
        var layout = CellLabelLayout(size: size, tower: base.project(site.coordinate), endpoint: tip)
        return contours.sorted { $0.cell.count > $1.cell.count }.compactMap { footprint in
            let cell = footprint.cell
            let ring = cell.outline.map(base.project)
            let digits = String(cell.localID ?? cell.cid).count
            guard let ref = layout.place(ring: ring, digits: digits) else { return nil }
            return NumberAnchor(id: cell.id, coordinate: base.coordinate(ref.anchor), reference: ref)
        }
    }

    private func numbers(_ contours: [Footprint], proxy: MapProxy, size: CGSize) -> [NumberTag] {
        guard viewport != nil, !anchors.isEmpty else { return [] }
        let tower = proxy.convert(site.coordinate, to: .local)
        let endpoint = contours.count == 1 ? contours.first.flatMap { proxy.convert($0.point, to: .local) } : nil
        var layout = CellLabelLayout(size: size, tower: tower, endpoint: endpoint)
        let byID = Dictionary(uniqueKeysWithValues: contours.map { ($0.id, $0) })
        return anchors.compactMap { anchor in
            guard let footprint = byID[anchor.id],
                  let point = proxy.convert(anchor.coordinate, to: .local) else { return nil }
            let placement = anchor.reference.translated(to: point)
            guard layout.reserve(placement) else { return nil }
            let number = String(footprint.cell.localID ?? footprint.cell.cid)
            return NumberTag(footprint: footprint, text: number, placement: placement)
        }
    }

    private func cellNumbers(_ contours: [Footprint], proxy: MapProxy, size: CGSize, tint: Color) -> some View {
        let tags = numbers(contours, proxy: proxy, size: size)
        return ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for tag in tags where tag.placement.needsLine {
                    let p = tag.placement.anchor
                    let active = tag.id == selectedCell
                    context.opacity = selectedCell == nil || active ? 1 : 0.38
                    var pointer = Path()
                    pointer.move(to: tag.placement.center)
                    pointer.addLine(to: p)
                    context.stroke(pointer, with: .color(.white.opacity(0.82)), lineWidth: active ? 4 : 3)
                    context.stroke(pointer, with: .color(tint), lineWidth: active ? 2.5 : 1.25)
                    context.fill(Path(ellipseIn: CGRect(x: p.x - 2, y: p.y - 2, width: 4, height: 4)), with: .color(tint))
                }
            }
            .allowsHitTesting(false)
            ForEach(tags) { tag in
                let active = selectedCell == tag.id
                let muted = selectedCell != nil && !active
                Button {
                    highlight(tag.id)
                } label: {
                    Text(verbatim: tag.text)
                        .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(active ? Color.white : Color.primary)
                        .frame(width: tag.placement.box.width - (active ? 1 : 6), height: active ? 30 : 25)
                        .background(active ? tint.mix(with: .black, by: 0.23) : Color(uiColor: .systemBackground), in: Capsule())
                        .overlay(Capsule().strokeBorder(active ? Color.white : tint, lineWidth: active ? 2 : 1.5))
                        .shadow(color: .black.opacity(active ? 0.32 : 0.15), radius: 2, y: 1)
                        .opacity(muted ? 0.60 : 1)
                        .frame(width: tag.placement.box.width, height: tag.placement.box.height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: tag.footprint.label))
                .accessibilityValue(Text(verbatim: tag.footprint.metres))
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("site.map.number.\(tag.footprint.cell.cid)")
                .position(tag.placement.center)
            }
        }
    }
}
