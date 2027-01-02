import SwiftUI
import MapKit

struct SiteDetailView: View {
    let site: Site
    /// Falso quando a ficha abre por cima do próprio mapa (não repetir o mapa).
    var showsMap = true
    private var onStations: (([SiteRadio.MapStation]) -> Void)?
    @Environment(SiteDirectory.self) private var directory
    @State private var detail: SiteDetail?
    @State private var sectors: [Sector] = []
    @State private var sectorRetry = 0
    @State private var sectorFailed = false
    @State private var loadingSectors = true
    @State private var photos: [CommunityPhoto] = []
    @State private var previewPhoto: CommunityPhoto?
    @State private var photoLoad: PhotoLoad = .loading
    @State private var photoRetry = 0
    @State private var error: String?
    @State private var photoSource: SitePhotoSource?
    @State private var uploadState: SitePhotoStatus = .idle

    init(site: Site, showsMap: Bool = true, sectors: [Sector] = [], onStations: (([SiteRadio.MapStation]) -> Void)? = nil) {
        _sectors = State(initialValue: sectors)
        self.site = site
        self.showsMap = showsMap
        self.onStations = onStations
    }

    /// A Comunidade já precisou de obter a ficha para conhecer as coordenadas.
    init(detail: SiteDetail) {
        site = detail.site
        _detail = State(initialValue: detail)
    }

    var body: some View {
        let cells = allCells
        let radio = SiteRadio(site: detail?.site ?? site, cells: cells, sectors: sectors)
        let technologies = Set((cells.map(\.technology) + site.technologies).map { $0.uppercased() }).sorted()
        List {
            Section {
                if showsMap {
                    SiteMapPreview(site: site, stations: radio.mapStations)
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
                    FlowChips(ops: radio.networks.compactMap(\.op), technologies: technologies, ranSharing: site.ranSharing)
                }
                .accessibilityIdentifier("site.detail.\(site.id)")
                .padding(.top, 6)
                actionBar
                    .padding(.bottom, 4)
            }

            SiteDirectionSection(site: site, height: detail?.heightM, count: cells.count)
            cellsSection(radio)
            photosSection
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
        .onChange(of: radio.mapStations, initial: true) { _, stations in onStations?(stations) }
        .task(id: site.id) { if detail?.site.id != site.id { await load() } }
        .task(id: "\(site.id)-\(photoRetry)") { await loadPhotos() }
        .task(id: "\(site.id)-\(sectorRetry)") { await loadSectors() }
        .sheet(item: $previewPhoto) { photo in
            CommunityPhotoViewer(photo: photo) { previewPhoto = nil }
        }
        .modifier(SitePhotoPicker(siteID: site.id, source: $photoSource, status: $uploadState))
    }

    private var shareURL: URL { URL(string: "https://portugaltowers.eu/torre/\(site.id)")! }

    /// As três ações usam o mesmo vidro neutro.
    private var actionBar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                SiteDirectionsMenu(site: site) {
                    ActionLabel(title: "Itinerário", symbol: "arrow.triangle.turn.up.right.diamond.fill")
                }
                .buttonStyle(.glass)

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
                        Button { previewPhoto = photo } label: {
                            SitePhotoThumbnail(url: photo.url)
                                .frame(width: 110, height: 140)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(alignment: .bottomLeading) {
                                    if let nick = photo.nickname {
                                        Text(nick).font(.caption2.weight(.medium)).lineLimit(1)
                                            .padding(.horizontal, 7).padding(.vertical, 3)
                                            .glassEffect(.regular, in: .capsule)
                                            .padding(6)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(photo.url == nil)
                        .accessibilityLabel(photo.caption)
                        .accessibilityIdentifier("site.photo.\(photo.id)")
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
    private func cellsSection(_ radio: SiteRadio) -> some View {
        if radio.networks.contains(where: { !$0.stations.isEmpty }) {
            SiteSectorsView(radio: radio, loading: loadingSectors)
        } else if detail != nil && !loadingSectors {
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
        if sectorFailed {
            Section {
                Text("Não foi possível carregar os setores.").font(.subheadline)
                Button("Tentar novamente") { sectorRetry += 1 }
            }
        }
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

    // MARK: Dados

    private enum PhotoLoad { case loading, loaded, failed }

    private func loadSectors() async {
        sectorFailed = false
        loadingSectors = true
        do {
            // O mapa pode ter filtros. Pedir as faces de todos os operadores desta torre.
            let box = BoundingBox(center: site.coordinate, radius: 250)
            let faces = try await APIClient.shared.sectors(in: box)
            guard !Task.isCancelled else { return }
            sectors = faces.filter { $0.siteID == site.id }
        } catch {
            guard !Task.isCancelled else { return }
            sectorFailed = true
        }
        loadingSectors = false
    }

    private func loadPhotos() async {
        if photos.isEmpty { photoLoad = .loading }
        do {
            let result = try await APIClient.shared.photos(siteID: site.id)
            guard !Task.isCancelled else { return }
            var seen = Set<Int>()
            photos = result.filter { $0.siteID == site.id && seen.insert($0.id).inserted }
            photoLoad = .loaded
        } catch {
            if !Task.isCancelled { photoLoad = .failed }
        }
    }

    private func load() async {
        do {
            let result = try await APIClient.shared.site(id: site.id)
            guard !Task.isCancelled else { return }
            guard result.site.id == site.id else { throw APIError.decoding }
            detail = result
            error = nil
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

}

/// A posição e o rumo podem mudar sem atualizar o resto da ficha.
private struct SiteDirectionSection: View {
    let site: Site
    let height: Double?
    let count: Int
    @Environment(LocationService.self) private var location

    var body: some View {
        if let here = location.location?.coordinate {
            Section {
                SiteDirectionReadings(bearing: here.bearing(to: site.coordinate),
                                      distance: here.distance(to: site.coordinate)) {
                    if let h = height, h > 0 {
                        Label("\(Formatters.height(h)) de altura", systemImage: "arrow.up.and.down")
                            .font(.caption).foregroundStyle(SectorStyle.muted)
                    }
                    if count > 0 {
                        Label("\(count) células confirmadas",
                              systemImage: "antenna.radiowaves.left.and.right")
                            .font(.caption).foregroundStyle(SectorStyle.muted)
                    }
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("site.direction")
                .listRowBackground(SectorStyle.card)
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
