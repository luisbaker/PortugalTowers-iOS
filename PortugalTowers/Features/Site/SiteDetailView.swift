import SwiftUI
import MapKit

struct SiteDetailView: View {
    let site: Site
    /// Falso quando a ficha abre por cima do próprio mapa (não repetir o mapa).
    var showsMap = true
    @Environment(SiteDirectory.self) private var directory
    @State private var detail: SiteDetail?
    @State private var photos: [CommunityPhoto] = []
    @State private var photoLoad: PhotoLoad = .loading
    @State private var photoRetry = 0
    @State private var error: String?
    @State private var photoSource: SitePhotoSource?
    @State private var uploadState: SitePhotoStatus = .idle

    init(site: Site, showsMap: Bool = true) {
        self.site = site
        self.showsMap = showsMap
    }

    /// A Comunidade já precisou de obter a ficha para conhecer as coordenadas.
    init(detail: SiteDetail) {
        site = detail.site
        _detail = State(initialValue: detail)
    }

    var body: some View {
        let cells = allCells
        let technologies = Set((cells.map(\.technology) + site.technologies).map { $0.uppercased() }).sorted()
        List {
            Section {
                if showsMap {
                    SiteMapPreview(site: site)
                        .id(site.id)
                        .listRowInsets(EdgeInsets())
                }
                VStack(alignment: .leading, spacing: 8) {
                    if let street = detail?.streetLine {
                        Text(AddressFormatter.tidy(street)).font(.title2.bold())
                    } else {
                        SiteAddress(site: site, font: .title2.bold(), lines: 3)
                    }
                    if let place = placeLine {
                        Text(place).font(.subheadline).foregroundStyle(.secondary)
                    }
                    FlowChips(ops: site.knownOperators, technologies: technologies, ranSharing: site.ranSharing)
                }
                .accessibilityIdentifier("site.detail.\(site.id)")
                .padding(.top, 6)
                actionBar
                    .padding(.bottom, 4)
            }

            SiteDirectionSection(site: site, height: detail?.heightM, count: cells.count)
            photosSection
            cellsSection(cells)
            contributorsSection

            Section {
            } footer: {
                Text("Torre n.º \(site.id) no mapa comunitário.")
                    .frame(maxWidth: .infinity)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Antena")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: shareURL)
            }
        }
        .sensoryFeedback(.success, trigger: uploadState == .sent)
        .task(id: site.id) { if detail?.site.id != site.id { await load() } }
        .task(id: "\(site.id)-\(photoRetry)") { await loadPhotos() }
        .modifier(SitePhotoPicker(siteID: site.id, source: $photoSource, status: $uploadState))
    }

    private var shareURL: URL { URL(string: "https://portugaltowers.eu/torre/\(site.id)")! }

    /// Ações principais logo debaixo do título, como nas fichas do Mapas, em Liquid Glass:
    /// a principal com vidro tingido da cor de destaque, as outras com vidro neutro.
    private var actionBar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                SiteDirectionsMenu(site: site) {
                    ActionLabel(title: "Itinerário", symbol: "arrow.triangle.turn.up.right.diamond.fill")
                }
                .buttonStyle(.glassProminent)
                .tint(Palette.accent)

                photoMenu {
                    ActionLabel(title: uploadState.progressTitle ?? "Fotografar", symbol: "camera.fill")
                }
                .buttonStyle(.glass)

                ShareLink(item: shareURL) {
                    ActionLabel(title: "Partilhar", symbol: "square.and.arrow.up")
                }
                .buttonStyle(.glass)
            }
            .controlSize(.large)
        }
    }

    private var placeLine: String? {
        let parts = [detail?.parish, detail?.placeLine].compactMap { $0?.isEmpty == false ? $0 : nil }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Células da API, completadas com as da base offline que a API ainda não tem.
    private var allCells: [SiteCell] {
        SiteCell.merged(online: detail?.cells ?? [], offline: directory.info[site.id]?.cells ?? [])
    }

    // MARK: Fotografias

    private func photoMenu<Content: View>(@ViewBuilder label: () -> Content) -> some View {
        Menu {
            Button("Fotografia via app", systemImage: "camera.fill") { photoSource = .camera }
            Button("Galeria", systemImage: "photo.on.rectangle") { photoSource = .gallery }
            Button("Ficheiros", systemImage: "folder") { photoSource = .files }
        } label: {
            label()
        }
        .menuOrder(.fixed)
        .menuIndicator(.hidden)
        .disabled(uploadState.progressTitle != nil || photoSource != nil)
    }

    private var photosSection: some View {
        let symbol = uploadSymbol
        let label = uploadLabel
        return Section {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    photoMenu {
                        VStack(spacing: 6) {
                            Image(systemName: symbol).font(.title2)
                            Text(label).font(.caption).multilineTextAlignment(.center)
                        }
                        .frame(width: 110, height: 140)
                        .background(.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .accessibilityLabel("Adicionar fotografia")

                    ForEach(photos) { photo in
                        SitePhotoThumbnail(url: photo.url)
                            .frame(width: 110, height: 140)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(alignment: .bottomLeading) {
                                if let nick = photo.nickname {
                                    Text(nick).font(.caption2.weight(.medium))
                                        .padding(.horizontal, 7).padding(.vertical, 3)
                                        .glassEffect(.regular, in: .capsule)
                                        .padding(6)
                                }
                            }
                            .accessibilityLabel(photo.nickname.map { Text("Fotografia de \($0)") } ?? Text("Fotografia anónima"))
                    }
                }
                .padding(.vertical, 4)
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        } header: {
            Text("Fotografias")
        } footer: {
            if uploadState == .sent {
                Text("Envio concluído. As fotografias ficam visíveis depois de aprovadas.")
            } else if photoLoad == .failed {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Não foi possível carregar as fotografias.")
                    Button("Tentar novamente") { photoRetry += 1 }
                }
            } else if photoLoad == .loading {
                Text("A carregar…")
            } else if photos.isEmpty {
                Text("Ainda ninguém fotografou esta antena.")
            }
        }
    }

    private var uploadSymbol: String {
        switch uploadState {
        case .preparing: "hourglass"
        case .sending: "arrow.up.circle"
        case .sent: "checkmark.circle"
        default: "camera"
        }
    }

    private var uploadLabel: LocalizedStringKey {
        uploadState.progressTitle ?? (uploadState == .sent ? "Enviada" : "Adicionar")
    }

    // MARK: Células

    @ViewBuilder
    private func cellsSection(_ cells: [SiteCell]) -> some View {
        if !cells.isEmpty {
            ForEach(operatorGroups(cells), id: \.op) { group in
                Section {
                    ForEach(sectorGroups(group.cells), id: \.sector) { sg in
                        DisclosureGroup {
                            ForEach(sg.cells, id: \.key) { CellRow(cell: $0) }
                        } label: {
                            SectorHeader(sector: sg.sector, cells: sg.cells)
                        }
                    }
                } header: {
                    HStack(spacing: 8) {
                        if let op = group.op { OperatorBadge(op: op, size: 20) }
                        group.op.map { Text($0.rawValue) } ?? Text("Operador desconhecido")
                        Spacer()
                        Text(enbLine(group.cells)).monospacedDigit()
                    }
                    .textCase(nil)
                }
            }
        } else if detail != nil {
            Section("Células") {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Ainda sem células confirmadas", systemImage: "antenna.radiowaves.left.and.right.slash")
                        .font(.headline)
                    Text("Esta torre está no mapa, mas ainda ninguém mediu aqui nenhuma célula. Quando alguém passar por cá com a app Portugal Towers para Android, aparecem os eNB/gNB e os setores.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
        } else if let error {
            Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Palette.warning) }
        } else {
            Section("Células") {
                HStack(spacing: 10) { ProgressView(); Text("A carregar…").foregroundStyle(.secondary) }
            }
        }
    }

    private struct SectorGroup { let sector: Int?; let cells: [SiteCell] }

    private func sectorGroups(_ cells: [SiteCell]) -> [SectorGroup] {
        Dictionary(grouping: cells, by: \.sector)
            .map { SectorGroup(sector: $0.key, cells: $0.value) }
            .sorted { ($0.sector ?? 99) < ($1.sector ?? 99) }
    }

    @ViewBuilder
    private var contributorsSection: some View {
        if let contributors = detail?.contributors, !contributors.isEmpty {
            Section("Contribuidores") {
                ForEach(contributors, id: \.nickname) { c in
                    LabeledContent {
                        Text("\(c.measurements) medições")
                    } label: {
                        Label(c.nickname, systemImage: "person.crop.circle")
                    }
                }
            }
        }
    }

    private struct OperatorGroup { let op: Operator?; let cells: [SiteCell] }

    private func operatorGroups(_ cells: [SiteCell]) -> [OperatorGroup] {
        Dictionary(grouping: cells, by: \.op)
            .map { OperatorGroup(op: $0.key, cells: $0.value.sorted { ($0.technology, $0.bandMHz ?? 0, $0.cid) < ($1.technology, $1.bandMHz ?? 0, $1.cid) }) }
            .sorted { ($0.op?.rawValue ?? "~") < ($1.op?.rawValue ?? "~") }
    }

    private func enbLine(_ cells: [SiteCell]) -> String {
        ["4G", "5G"].compactMap { technology -> String? in
            let ids = Set(cells.filter { $0.technology == technology }.compactMap(\.enb)).sorted()
            guard !ids.isEmpty else { return nil }
            return (technology == "5G" ? "gNB" : "eNB") + " " + ids.map(String.init).joined(separator: ", ")
        }.joined(separator: " · ")
    }

    // MARK: Dados

    private enum PhotoLoad { case loading, loaded, failed }

    private func loadPhotos() async {
        photoLoad = .loading
        photos = []
        do {
            let result = try await APIClient.shared.photos(siteID: site.id)
            guard !Task.isCancelled else { return }
            var seen = Set<Int>()
            photos = result.filter { seen.insert($0.id).inserted }
            photoLoad = .loaded
        } catch {
            if !Task.isCancelled { photoLoad = .failed }
        }
    }

    private func load() async {
        do {
            let result = try await APIClient.shared.site(id: site.id)
            guard !Task.isCancelled else { return }
            detail = result
            error = nil
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

}

struct SiteDirectionsMenu<Content: View>: View {
    let site: Site
    var address: String? = nil
    @ViewBuilder let label: () -> Content
    @Environment(\.openURL) private var openURL
    @State private var failed = false

    var body: some View {
        Menu {
            ForEach(SiteDirections.allCases, id: \.self) { app in
                Button { open(app) } label: { Text(verbatim: app.rawValue) }
            }
        } label: {
            label()
        }
        .menuOrder(.fixed)
        .menuIndicator(.hidden)
        .alert("Não foi possível abrir o itinerário.", isPresented: $failed) {
            Button("Fechar", role: .cancel) {}
        }
    }

    private func open(_ app: SiteDirections) {
        switch app.destination(for: site.coordinate) {
        case .mapItem(let point):
            let item = MKMapItem(location: CLLocation(latitude: point.latitude, longitude: point.longitude), address: nil)
            item.name = address ?? String(localized: "Antena \(site.id)")
            failed = !item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
        case .link(let url):
            openURL(url) { accepted in failed = !accepted }
        case nil:
            failed = true
        }
    }
}

/// As leituras da bússola mudam várias vezes por segundo. Só esta secção
/// precisa de acompanhar o rumo e a posição do telefone.
private struct SiteDirectionSection: View {
    let site: Site
    let height: Double?
    let count: Int
    @Environment(LocationService.self) private var location

    var body: some View {
        if let here = location.location?.coordinate {
            Section {
                HStack(spacing: 16) {
                    CompassDial(bearing: here.bearing(to: site.coordinate), heading: location.heading,
                                distance: here.distance(to: site.coordinate), size: 104)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(Formatters.relativeDirection(bearing: here.bearing(to: site.coordinate), heading: location.heading))
                            .font(.headline)
                        if let h = height, h > 0 {
                            Label("\(Formatters.height(h)) de altura", systemImage: "arrow.up.and.down")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        if count > 0 {
                            Label("\(count) células confirmadas",
                                  systemImage: "antenna.radiowaves.left.and.right")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            } header: {
                Text("Onde fica")
            }
        }
    }
}

/// Operadores, tecnologias e RAN partilhada numa linha que quebra.
private struct FlowChips: View {
    let ops: [Operator]
    let technologies: [String]
    let ranSharing: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { content }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) { ForEach(ops) { OperatorChip(op: $0) } }
                HStack(spacing: 6) { techChips }
            }
        }
    }

    @ViewBuilder private var content: some View {
        ForEach(ops) { OperatorChip(op: $0) }
        techChips
    }

    @ViewBuilder private var techChips: some View {
        ForEach(technologies, id: \.self) { TechBadge(text: $0) }
        if ranSharing { TechBadge(text: String(localized: "RAN partilhada")) }
    }
}

private struct CellRow: View {
    let cell: SiteCell

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(cell.bandMHz.map { "\(cell.technology) · \($0) MHz" } ?? cell.technology)
                    .font(.body.weight(.medium))
                Spacer()
                (cell.measurementCount > 0 ? Text("\(cell.measurementCount) medições") : Text("base offline"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 2) {
                GridRow {
                    label("CID"); label("LCID"); label("PCI"); label("TAC"); label("ARFCN")
                }
                GridRow {
                    value(cell.cid); value(cell.localCellId); value(cell.pci); value(cell.tac); value(cell.arfcn)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.caption2).foregroundStyle(.secondary)
    }

    private func value(_ number: Int?) -> some View {
        Text(number.map(String.init) ?? "—").font(.footnote.monospacedDigit())
    }
}

/// Cabeçalho de um setor: "S1" num círculo, bandas e PCIs do setor.
private struct SectorHeader: View {
    let sector: Int?
    let cells: [SiteCell]

    var body: some View {
        HStack(spacing: 12) {
            Text(sector.map { "S\($0)" } ?? "—")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Palette.accent))
            VStack(alignment: .leading, spacing: 2) {
                Text(bands).font(.body.weight(.medium))
                Text(pcis).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(sector.map { Text("Setor \($0), \(bands), \(pcis)") } ?? Text("Setor desconhecido, \(bands), \(pcis)"))
    }

    private var bands: String {
        let b = Set(cells.compactMap(\.bandMHz)).sorted().map { "\($0)" }
        let techs = Set(cells.map(\.technology)).sorted().joined(separator: "/")
        return b.isEmpty ? techs : "\(techs) · \(b.joined(separator: ", ")) MHz"
    }

    private var pcis: String {
        let p = Set(cells.compactMap(\.pci)).sorted().map(String.init)
        let n = String(localized: "\(cells.count) células")
        return p.isEmpty ? n : "\(n) · PCI \(p.joined(separator: ", "))"
    }
}

private struct ActionLabel: View {
    let title: LocalizedStringKey
    let symbol: String

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.body.weight(.semibold))
            Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
    }
}
