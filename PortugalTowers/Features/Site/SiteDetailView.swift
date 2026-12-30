import SwiftUI
import PhotosUI
import MapKit

struct SiteDetailView: View {
    let site: Site
    /// Falso quando a ficha abre por cima do próprio mapa (não repetir o mapa).
    var showsMap = true
    @Environment(LocationService.self) private var location
    @Environment(AppSettings.self) private var settings
    @Environment(SiteDirectory.self) private var directory
    @State private var detail: SiteDetail?
    @State private var photos: [CommunityPhoto] = []
    @State private var error: String?
    @State private var pickerItem: PhotosPickerItem?
    @State private var uploadState: UploadState = .idle

    nonisolated enum UploadState: Equatable { case idle, sending, sent, failed(String) }

    var body: some View {
        List {
            Section {
                if showsMap {
                    SiteMapPreview(site: site, height: 220, distance: 700)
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
                .padding(.top, 6)
                actionBar
                    .padding(.bottom, 4)
            }

            if let here = location.location?.coordinate {
                Section {
                    HStack(spacing: 16) {
                        CompassDial(bearing: here.bearing(to: site.coordinate), heading: location.heading,
                                    distance: here.distance(to: site.coordinate), size: 104)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(Formatters.relativeDirection(bearing: here.bearing(to: site.coordinate), heading: location.heading))
                                .font(.headline)
                            if let h = detail?.heightM, h > 0 {
                                Label("\(Formatters.height(h)) de altura", systemImage: "arrow.up.and.down")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            if let count = cellCount, count > 0 {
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

            photosSection
            cellsSection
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
        .task(id: site.id) { await load() }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await upload(item) }
        }
    }

    private var shareURL: URL { URL(string: "https://portugaltowers.eu/torre/\(site.id)")! }

    /// Ações principais logo debaixo do título, como nas fichas do Mapas, em Liquid Glass:
    /// a principal com vidro tingido da cor de destaque, as outras com vidro neutro.
    private var actionBar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button { openInMaps() } label: {
                    ActionLabel(title: "Itinerário", symbol: "arrow.triangle.turn.up.right.diamond.fill")
                }
                .buttonStyle(.glassProminent)
                .tint(Palette.accent)

                PhotosPicker(selection: $pickerItem, matching: .images) {
                    ActionLabel(title: uploadState == .sending ? "A enviar…" : "Fotografar", symbol: "camera.fill")
                }
                .buttonStyle(.glass)
                .disabled(uploadState == .sending)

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

    private var technologies: [String] {
        let fromCells = Set(detail?.cells.map(\.technology) ?? [])
        if !fromCells.isEmpty { return fromCells.sorted() }
        if !site.technologies.isEmpty { return site.technologies.map { $0.uppercased() } }
        return (directory.info[site.id]?.technologies ?? []).sorted()
    }

    /// Células da API, completadas com as da base offline que a API ainda não tem.
    private var allCells: [SiteCell] {
        let api = detail?.cells ?? []
        let known = Set(api.map(\.cid))
        let offline = (directory.info[site.id]?.cells ?? []).filter { !known.contains($0.cid) }
        return api + offline
    }

    private var cellCount: Int? {
        let n = allCells.count
        return n > 0 ? n : (detail == nil ? nil : 0)
    }

    private var fullAddress: String? {
        if let street = detail?.streetLine {
            return [AddressFormatter.tidy(street), detail?.placeLine].compactMap { $0 }.joined(separator: ", ")
        }
        return directory.address(for: site.id)
    }

    // MARK: Fotografias

    private var photosSection: some View {
        let symbol = uploadSymbol
        let label = uploadLabel
        return Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        VStack(spacing: 6) {
                            Image(systemName: symbol).font(.title2)
                            Text(label).font(.caption).multilineTextAlignment(.center)
                        }
                        .frame(width: 110, height: 140)
                        .background(.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .disabled(uploadState == .sending)
                    .accessibilityLabel("Adicionar fotografia")

                    ForEach(photos) { photo in
                        AsyncImage(url: photo.url) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Rectangle().fill(.quaternary).overlay(ProgressView())
                        }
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
            if case .failed(let message) = uploadState {
                Text(message).foregroundStyle(Palette.warning)
            } else if uploadState == .sent {
                Text("Fotografia enviada. Vai aparecer aqui depois de ser aprovada.")
            } else if photos.isEmpty {
                Text("Ainda ninguém fotografou esta antena.")
            }
        }
    }

    private var uploadSymbol: String {
        switch uploadState {
        case .sending: "arrow.up.circle"
        case .sent: "checkmark.circle"
        default: "camera"
        }
    }

    private var uploadLabel: LocalizedStringKey {
        switch uploadState {
        case .sending: "A enviar…"
        case .sent: "Enviada"
        default: "Adicionar"
        }
    }

    // MARK: Células

    @ViewBuilder
    private var cellsSection: some View {
        let cells = allCells
        if !cells.isEmpty {
            ForEach(operatorGroups(cells), id: \.op) { group in
                Section {
                    ForEach(sectorGroups(group.cells), id: \.sector) { sg in
                        DisclosureGroup {
                            ForEach(sg.cells) { CellRow(cell: $0) }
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
        let ids = Set(cells.compactMap(\.enb)).sorted()
        guard !ids.isEmpty else { return "" }
        return "eNB " + ids.map(String.init).joined(separator: ", ")
    }

    // MARK: Dados

    private func load() async {
        async let detailResult = APIClient.shared.site(id: site.id)
        async let photosResult = APIClient.shared.photos(siteID: site.id)
        do {
            detail = try await detailResult
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        photos = (try? await photosResult) ?? []
    }

    private func upload(_ item: PhotosPickerItem) async {
        uploadState = .sending
        defer { pickerItem = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let jpeg = ImageCompressor.jpeg(from: data, maxBytes: 7_500_000) else {
                uploadState = .failed(String(localized: "Não foi possível ler a imagem."))
                return
            }
            try await APIClient.shared.uploadPhoto(siteID: site.id, jpeg: jpeg, nickname: settings.nickname)
            uploadState = .sent
        } catch {
            uploadState = .failed(error.localizedDescription)
        }
    }

    private func openInMaps() {
        let item = MKMapItem(location: CLLocation(latitude: site.lat, longitude: site.lon), address: nil)
        item.name = String(localized: "Antena \(site.id)")
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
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

/// Reduz a imagem até caber no limite de 8 MB do servidor.
enum ImageCompressor {
    static func jpeg(from data: Data, maxBytes: Int) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        var quality: CGFloat = 0.85
        var current = image
        while true {
            guard let out = current.jpegData(compressionQuality: quality) else { return nil }
            if out.count <= maxBytes { return out }
            if quality > 0.5 {
                quality -= 0.15
            } else {
                let size = CGSize(width: current.size.width * 0.75, height: current.size.height * 0.75)
                current = UIGraphicsImageRenderer(size: size).image { _ in current.draw(in: CGRect(origin: .zero, size: size)) }
            }
        }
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
