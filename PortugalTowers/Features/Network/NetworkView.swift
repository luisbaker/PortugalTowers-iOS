import SwiftUI
import MapKit

/// Separador Rede: responde primeiro a "a que antena estou ligado e para que lado fica?",
/// depois resume o que há à volta e só então lista as antenas.
struct NetworkView: View {
    @Binding var showSettings: Bool
    var onOpenMap: () -> Void = {}
    @Environment(LocationService.self) private var location
    @Environment(RadioStatus.self) private var radio
    @Environment(AppSettings.self) private var settings
    @Environment(SiteDirectory.self) private var directory
    @State private var nearby = NearbySitesModel()
    @State private var filter: Operator?
    @State private var showExplanation = false
    @State private var showCarMode = false

    private static let previewCount = 5

    var body: some View {
        NavigationStack {
            Group {
                if location.isDenied {
                    locationDenied
                } else {
                    list
                }
            }
            .navigationTitle("Rede")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Porque é que a antena é provável?", systemImage: "info.circle") { showExplanation = true }
                        .labelStyle(.iconOnly)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Modo carro", systemImage: "car.fill") { showCarMode = true }
                }
                SettingsToolbar(showSettings: $showSettings)
            }
            .sheet(isPresented: $showExplanation) { ExplanationSheet() }
            .fullScreenCover(isPresented: $showCarMode) { CarModeView() }
            .navigationDestination(for: Site.self) { SiteDetailView(site: $0) }
            .navigationDestination(for: NearbyListRoute.self) { _ in
                NearbyListView(nearby: nearby, filter: $filter, subtitle: subtitle)
            }
            .task(id: location.location.map { Int($0.coordinate.latitude * 400) * 100_000 + Int($0.coordinate.longitude * 400) }) {
                await nearby.update(for: location.location)
            }
        }
    }

    private var list: some View {
        List {
            heroSection
            surroundingsSection
            nearestSection
        }
        .listSectionSpacing(.compact)
        .refreshable {
            radio.refresh()
            await nearby.update(for: location.location)
        }
    }

    // MARK: Destaque: a antena provável (ou a mais próxima, sem SIM)

    @ViewBuilder
    private var heroSection: some View {
        if nearby.sites.isEmpty {
            Section {
                if let error = nearby.error {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Palette.warning)
                        Button("Tentar novamente") { Task { await nearby.update(for: location.location, force: true) } }
                    }
                    .padding(.vertical, 4)
                } else {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(location.location == nil ? "À espera da tua localização…" : "A procurar antenas à tua volta…")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                }
            }
        } else if radio.sims.isEmpty {
            if let first = nearby.sites.first {
                Section {
                    NavigationLink(value: first.site) {
                        HeroCard(title: "Antena mais próxima", item: first, heading: location.heading,
                                 detail: subtitle(first.site))
                    }
                    .siteContextMenu(first.site, address: directory.address(for: first.site.id))
                } footer: {
                    Label(dataPathText + " · sem cartão SIM", systemImage: dataPathSymbol)
                }
            }
        } else {
            ForEach(radio.sims) { sim in
                let op = settings.operatorFor(slot: sim.slot)
                Section {
                    SimHeader(sim: sim, op: op, onPick: { settings.setOperator($0, slot: sim.slot) })
                    if let op, let likely = nearby.likelyServing(for: op, technology: sim.technology) {
                        NavigationLink(value: likely.site) {
                            HeroCard(title: "Antena provável", item: likely, heading: location.heading,
                                     detail: subtitle(likely.site))
                        }
                        .siteContextMenu(likely.site, address: directory.address(for: likely.site.id))
                    } else if op == nil {
                        Text("Escolhe o operador deste cartão para veres a que antena deves estar ligado.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Não há antenas deste operador num raio de 4 km.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    if sim.carriesData || radio.sims.count == 1 {
                        Label(dataPathText, systemImage: dataPathSymbol)
                    }
                }
            }
        }
    }

    // MARK: À tua volta

    @ViewBuilder
    private var surroundingsSection: some View {
        let close = nearby.withinOneKm
        if !nearby.sites.isEmpty {
            Section {
                Button(action: onOpenMap) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(close.count == 1 ? "1 antena" : "\(close.count) antenas")
                                .font(.title2.weight(.bold))
                                .monospacedDigit()
                            Text("a menos de 1 km").foregroundStyle(.secondary)
                            Spacer()
                            Image(systemName: "map")
                                .foregroundStyle(Palette.accent)
                                .accessibilityHidden(true)
                        }
                        OperatorCounts(sites: close)
                        let with5G = close.filter { site in
                            site.technologies.contains { $0.uppercased() == "5G" } || (directory.info[site.id]?.technologies.contains("5G") ?? false)
                        }.count
                        Text(with5G == 0 ? "Nenhuma tem 5G confirmado." : with5G == 1 ? "Uma delas tem 5G." : "\(with5G) delas têm 5G.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Abre o mapa")
            } header: {
                Text("À tua volta")
            }
        }
    }

    // MARK: Mais perto

    @ViewBuilder
    private var nearestSection: some View {
        let items = filtered
        if !nearby.sites.isEmpty {
            Section {
                if items.isEmpty {
                    Text("Não há antenas da \(filter?.rawValue ?? "") por perto.").foregroundStyle(.secondary)
                }
                ForEach(items.prefix(Self.previewCount)) { item in
                    NavigationLink(value: item.site) {
                        NearbyRow(item: item, heading: location.heading, subtitle: subtitle(item.site))
                    }
                    .siteContextMenu(item.site, address: directory.address(for: item.site.id))
                }
                if items.count > Self.previewCount {
                    NavigationLink("Ver as \(items.count) antenas", value: NearbyListRoute())
                }
            } header: {
                HStack {
                    Text("Mais perto")
                    Spacer()
                    OperatorFilterMenu(filter: $filter)
                }
            }
        }
    }

    private var filtered: [NearbySitesModel.Nearby] {
        guard let filter else { return nearby.sites }
        return nearby.sites.filter { $0.site.knownOperators.contains(filter) }
    }

    // MARK: Sem localização

    private var locationDenied: some View {
        ContentUnavailableView {
            Label("Localização desativada", systemImage: "location.slash")
        } description: {
            Text("Ativa a localização para veres as antenas à tua volta e para que lado fica cada uma.")
        } actions: {
            Button("Abrir Ajustes") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    // MARK: Textos

    private var dataPathSymbol: String {
        switch radio.dataPath {
        case .wifi: "wifi"
        case .cellular: "antenna.radiowaves.left.and.right"
        case .wired: "cable.connector"
        case .none: "wifi.slash"
        }
    }

    private var dataPathText: String {
        switch radio.dataPath {
        case .wifi: "Dados por Wi-Fi"
        case .cellular: "Dados pela rede móvel"
        case .wired: "Dados por cabo"
        case .none: "Sem ligação à internet"
        }
    }

    /// "MEO e DIGI · 4G/5G · 800, 1800 MHz"
    private func subtitle(_ site: Site) -> String {
        var parts: [String] = []
        let ops = site.knownOperators.map(\.rawValue)
        parts.append(ops.isEmpty ? "Operador desconhecido" : ops.formatted(.list(type: .and, width: .standard)))
        let techs = site.technologies.isEmpty ? (directory.info[site.id]?.technologies ?? []).sorted() : site.technologies.map { $0.uppercased() }
        if !techs.isEmpty { parts.append(techs.joined(separator: "/")) }
        if let bands = directory.info[site.id]?.bands, !bands.isEmpty {
            parts.append(bands.map(String.init).joined(separator: ", ") + " MHz")
        }
        return parts.joined(separator: " · ")
    }
}

struct NearbyListRoute: Hashable {}

// MARK: - Destaque

/// Mostrador que aponta para a antena, com a distância ao centro.
private struct HeroCard: View {
    let title: String
    let item: NearbySitesModel.Nearby
    let heading: Double?
    let detail: String

    var body: some View {
        HStack(spacing: 16) {
            CompassDial(bearing: item.bearing, heading: heading, distance: item.distance)
            VStack(alignment: .leading, spacing: 6) {
                Text(title.uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(0.5)
                    .foregroundStyle(.secondary)
                SiteAddress(site: item.site, font: .headline, lines: 3)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Text(directionText)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(heading == nil ? .secondary : Palette.accent)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private var directionText: String {
        Formatters.relativeDirection(bearing: item.bearing, heading: heading)
    }
}

/// Anel com marcas de bússola; o triângulo terracota aponta para a antena e o "N" para norte.
struct CompassDial: View {
    let bearing: Double
    let heading: Double?
    let distance: Double
    var size: CGFloat = 124

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let rotation = heading ?? 0
        ZStack {
            Circle().fill(.quaternary.opacity(0.5))
            // Marcas a cada 10°, maiores a cada 90°.
            ForEach(0..<36) { tick in
                Capsule()
                    .fill(tick % 9 == 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
                    .frame(width: tick % 9 == 0 ? 2 : 1, height: tick % 9 == 0 ? 9 : 5)
                    .offset(y: -size / 2 + 9)
                    .rotationEffect(.degrees(Double(tick) * 10 - rotation))
            }
            // No mostrador pequeno o "N" chocava com a distância: aí a marca de 0° chega.
            if size >= 120 {
                Text("N")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                    .offset(y: -size / 2 + 24)
                    .rotationEffect(.degrees(-rotation))
            }
            Triangle()
                .fill(Palette.accent)
                .frame(width: 16, height: 14)
                .offset(y: -size / 2 + 2)
                .rotationEffect(.degrees(bearing - rotation))
            VStack(spacing: 0) {
                Text(Formatters.distance(distance))
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(Formatters.compass(bearing))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18)
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : .spring(duration: 0.35), value: heading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Formatters.distance(distance)) para \(Formatters.compassName(bearing))")
    }
}

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.midX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.closeSubpath()
        }
    }
}

/// Cabeçalho de cada cartão SIM: operador (escolhido pelo utilizador) e tecnologia atual.
private struct SimHeader: View {
    let sim: RadioStatus.SimLine
    let op: Operator?
    let onPick: (Operator?) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Menu {
                Picker("Operador", selection: Binding(get: { op }, set: onPick)) {
                    Text("Não sei").tag(Operator?.none)
                    ForEach(Operator.allCases) { Text($0.rawValue).tag(Optional($0)) }
                }
            } label: {
                HStack(spacing: 10) {
                    if let op {
                        OperatorBadge(op: op, size: 32)
                    } else {
                        Image(systemName: "simcard").font(.title3).frame(width: 32, height: 32)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("SIM \(sim.slot)\(sim.carriesData ? " · cartão de dados" : "")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 4) {
                            Text(op?.rawValue ?? "Escolher operador").font(.headline)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .tint(.primary)
            Spacer()
            if sim.technology != .unknown { TechBadge(text: sim.technology.rawValue) }
        }
    }
}

/// "MEO 4 · NOS 3 · Vodafone 2 · DIGI 5" com os logótipos.
private struct OperatorCounts: View {
    let sites: [Site]

    var body: some View {
        HStack(spacing: 14) {
            ForEach(Operator.allCases) { op in
                let count = sites.filter { $0.knownOperators.contains(op) }.count
                HStack(spacing: 5) {
                    OperatorBadge(op: op, size: 22).accessibilityHidden(true)
                    Text("\(count)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(count == 0 ? .secondary : .primary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(op.rawValue): \(count)")
            }
        }
    }
}

private struct OperatorFilterMenu: View {
    @Binding var filter: Operator?

    var body: some View {
        Menu {
            Picker("Operador", selection: $filter) {
                Text("Todos os operadores").tag(Operator?.none)
                ForEach(Operator.allCases) { Text($0.rawValue).tag(Optional($0)) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(filter?.rawValue ?? "Todos")
                Image(systemName: "line.3.horizontal.decrease.circle")
            }
            .font(.subheadline)
            .textCase(nil)
        }
        .accessibilityLabel("Filtrar por operador")
    }
}

private struct ExplanationSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("O iOS não deixa as apps ler os dados de rádio do telemóvel: intensidade do sinal (RSRP), PCI ou eNB/gNB da célula a que estás ligado.")
                    Text("Por isso, a antena provável é a mais próxima do operador que escolheste para cada cartão, segundo a base de dados da comunidade. Na maior parte dos casos é essa, mas o telemóvel pode estar ligado a outra mais afastada com melhor sinal.")
                    Text("No Android, a app Portugal Towers mostra a célula exata e envia as medições para o mapa.")
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("Antena provável")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Concluído", systemImage: "checkmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Lista completa

private struct NearbyListView: View {
    let nearby: NearbySitesModel
    @Binding var filter: Operator?
    let subtitle: (Site) -> String
    @Environment(LocationService.self) private var location
    @Environment(SiteDirectory.self) private var directory

    var body: some View {
        let items = filter.map { op in nearby.sites.filter { $0.site.knownOperators.contains(op) } } ?? nearby.sites
        List(items) { item in
            NavigationLink(value: item.site) {
                NearbyRow(item: item, heading: location.heading, subtitle: subtitle(item.site))
            }
            .siteContextMenu(item.site, address: directory.address(for: item.site.id))
        }
        .navigationTitle(filter.map { "Antenas \($0.rawValue)" } ?? "Antenas perto de ti")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { OperatorFilterMenu(filter: $filter) }
        }
    }
}

// MARK: - Linha da lista

private struct NearbyRow: View {
    let item: NearbySitesModel.Nearby
    let heading: Double?
    let subtitle: String

    var body: some View {
        HStack(spacing: 12) {
            OperatorStack(ops: item.site.knownOperators)
                .frame(width: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                SiteAddress(site: item.site, font: .body, lines: 1)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            DistanceLabel(distance: item.distance, bearing: item.bearing, heading: heading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Distância com seta da bússola, alinhada à direita como um valor de célula.
struct DistanceLabel: View {
    let distance: Double
    let bearing: Double
    let heading: Double?
    var prominent = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(Formatters.distance(distance))
                .font(prominent ? .title3.weight(.semibold) : .subheadline)
                .monospacedDigit()
                .foregroundStyle(prominent ? .primary : .secondary)
            HStack(spacing: 3) {
                BearingArrow(bearing: bearing, heading: heading)
                Text(Formatters.compass(bearing))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }
}

/// Logótipos sobrepostos (antenas partilhadas).
struct OperatorStack: View {
    let ops: [Operator]

    var body: some View {
        ZStack(alignment: .leading) {
            if ops.isEmpty {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
            }
            ForEach(Array(ops.prefix(3).enumerated()), id: \.offset) { index, op in
                OperatorBadge(op: op, size: 30)
                    .background(Circle().fill(Palette.surface))
                    .offset(x: CGFloat(index) * 12)
            }
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// Menu de contexto comum às antenas (HIG: ações relacionadas com o conteúdo).
    func siteContextMenu(_ site: Site, address: String?) -> some View {
        contextMenu {
            Button("Obter direções", systemImage: "arrow.triangle.turn.up.right.diamond") {
                let item = MKMapItem(location: CLLocation(latitude: site.lat, longitude: site.lon), address: nil)
                item.name = address ?? "Antena \(site.id)"
                item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
            }
            if let address {
                Button("Copiar morada", systemImage: "doc.on.doc") { UIPasteboard.general.string = address }
            }
            ShareLink(item: URL(string: "https://portugaltowers.eu/torre/\(site.id)")!) {
                Label("Partilhar", systemImage: "square.and.arrow.up")
            }
        }
    }
}
