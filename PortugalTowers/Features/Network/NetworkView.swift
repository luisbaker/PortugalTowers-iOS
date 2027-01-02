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
    @Environment(OperatorDetector.self) private var operatorDetector
    let nearby: NearbySitesModel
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
            .fullScreenCover(isPresented: $showCarMode) { CarModeView() }
            #if DEBUG
            // Capturas do GitHub Actions: `-captureScreen car` abre o modo carro.
            .task { if UserDefaults.standard.string(forKey: "captureScreen") == "car" { showCarMode = true } }
            #endif
            .sheet(isPresented: $showExplanation) { ExplanationSheet() }
            .navigationDestination(for: Site.self) { SiteDetailView(site: $0) }
            .navigationDestination(for: NearbyListRoute.self) { route in
                NearbyListView(nearby: nearby, slot: route.slot)
            }
        }
    }

    private var list: some View {
        List {
            if !nearby.hasLoaded {
                loadingSection
            } else if radio.sims.isEmpty {
                Section {
                    Label("Sem dados de SIM", systemImage: "simcard")
                    Text("É preciso um cartão com operador identificado para ver as antenas vizinhas.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                ForEach(radio.sims) { sim in
                    let op = settings.operatorFor(slot: sim.slot)
                    let selection = op.map {
                        NearbySitesModel.selection(in: nearby.sites, for: $0, technology: sim.technology.apiFilter,
                                                   catalog: directory.info)
                    }
                    heroSection(sim: sim, op: op, primary: selection?.primary)
                    if let op, let selection, selection.primary != nil {
                        surroundingsSection(op: op, close: selection.withinOneKm)
                        nearestSection(op: op, items: selection.neighbors, slot: sim.slot)
                    }
                }
            }
        }
        .listSectionSpacing(.compact)
        .refreshable {
            radio.refresh()
            await operatorDetector.detect(radio: radio, settings: settings)
            await nearby.update(for: location.location, force: true)
        }
    }

    private var loadingSection: some View {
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
    }

    private func heroSection(sim: RadioStatus.SimLine, op: Operator?, primary: NearbySitesModel.Nearby?) -> some View {
        Section {
            SimHeader(sim: sim, op: op)
            if let op, let likely = primary {
                NavigationLink(value: likely.site) {
                    HeroCard(item: likely, detail: likely.subtitle(for: op, catalog: directory.info))
                        .id(likely.site.id)
                }
                .accessibilityIdentifier("network.direction.\(sim.slot)")
                .siteContextMenu(likely.site, address: directory.address(for: likely.site.id))
            } else if op == nil {
                Text(sim.carriesData ? operatorDetector.state.message
                     : String(localized: "O modo automático identifica apenas o cartão de dados. Podes escolher o operador deste cartão manualmente."))
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("Não há antenas deste operador num raio de 4 km.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        } footer: {
            if sim.carriesData || radio.sims.count == 1 {
                Label(dataPathText, systemImage: dataPathSymbol)
            }
            if nearby.error != nil {
                Text("Não foi possível atualizar as antenas. Puxa para baixo para repetir.")
            }
        }
    }

    private func surroundingsSection(op: Operator, close: [NearbySitesModel.Nearby]) -> some View {
        Section {
            Button(action: onOpenMap) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(close.count) antenas")
                            .font(.title2.weight(.bold)).monospacedDigit()
                        Text("a menos de 1 km").foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "map").foregroundStyle(Palette.accent).accessibilityHidden(true)
                    }
                    let with5G = close.filter {
                        $0.technologies(for: op, catalog: directory.info).contains("5G")
                    }.count
                    HStack(spacing: 8) {
                        OperatorBadge(op: op, size: 22)
                        Text(op.rawValue).fontWeight(.semibold)
                        Text(verbatim: "·")
                        Text("\(with5G) com 5G confirmado").foregroundStyle(.secondary)
                    }.font(.subheadline)
                }.padding(.vertical, 4)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Abre o mapa")
        } header: {
            Text("À tua volta")
        }
    }

    private func nearestSection(op: Operator, items: [NearbySitesModel.Nearby], slot: Int) -> some View {
        Section {
            if items.isEmpty {
                Text("Sem outras antenas da \(op.rawValue) num raio de 4 km.").foregroundStyle(.secondary)
            }
            ForEach(items.prefix(Self.previewCount)) { item in
                NeighborLink(item: item, op: op)
            }
            if items.count > Self.previewCount {
                NavigationLink("Ver as \(items.count) vizinhas", value: NearbyListRoute(slot: slot))
            }
        } header: {
            Text("Vizinhas por GPS · \(op.rawValue)")
        } footer: {
            Text("Por distância à tua posição. O GPS não confirma a receção do sinal.")
        }
    }

    // MARK: Sem localização

    private var locationDenied: some View {
        ContentUnavailableView {
            Label("Localização desativada", systemImage: "location.slash")
        } description: {
            Text("Ativa a localização para veres as antenas à tua volta e para que lado fica cada uma.")
        } actions: {
            Button("Abrir Definições") {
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

    private var dataPathText: LocalizedStringKey {
        switch radio.dataPath {
        case .wifi: "Dados por Wi-Fi"
        case .cellular: "Dados pela rede móvel"
        case .wired: "Dados por cabo"
        case .none: "Sem ligação à internet"
        }
    }
}

private struct NearbyListRoute: Hashable { let slot: Int }

// MARK: - Destaque

/// A indicação é uma estimativa com base na proximidade e tecnologia.
private struct HeroCard: View {
    let item: NearbySitesModel.Nearby
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Antena provável")
            SiteAddress(site: item.site, font: .headline, lines: 3)
                .fixedSize(horizontal: false, vertical: true)
            SiteDirectionReadings(bearing: item.bearing, distance: item.distance) {
                Text(verbatim: detail).font(.caption).foregroundStyle(SectorStyle.muted)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

/// Cabeçalho de cada cartão SIM: operador efetivo e tecnologia atual.
private struct SimHeader: View {
    let sim: RadioStatus.SimLine
    let op: Operator?
    @Environment(AppSettings.self) private var settings

    var body: some View {
        HStack(spacing: 12) {
            SIMOperatorMenu(slot: sim.slot, context: .network) { _ in
                HStack(spacing: 10) {
                    if let op {
                        OperatorBadge(op: op, size: 32).accessibilityHidden(true)
                    } else {
                        Image(systemName: "simcard").font(.title3).frame(width: 32, height: 32)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        (sim.carriesData ? Text("SIM \(sim.slot) · cartão de dados") : Text("SIM \(sim.slot)"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 4) {
                            (op.map { Text(verbatim: $0.rawValue) } ?? Text("Escolher operador")).font(.headline)
                            if settings.manualOperator(slot: sim.slot) == nil && op != nil {
                                Text("Auto").font(.caption).foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .frame(minHeight: 44)
            }
            Spacer()
            if sim.technology != .unknown { TechBadge(text: sim.technology.rawValue) }
        }
    }
}

private struct ExplanationSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("O iOS não indica à app a que antena estás ligado. A antena provável é a mais próxima do operador do cartão que tenha a tecnologia atual, quando essa informação está disponível.")
                    Text("As vizinhas são as outras antenas desse operador num raio de 4 km, ordenadas por distância GPS. O relevo e os edifícios podem fazer com que o iPhone se ligue a uma antena mais afastada.")
                    Text("Podes mudar o operador tocando no nome junto ao cartão SIM.")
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
    let slot: Int
    @Environment(RadioStatus.self) private var radio
    @Environment(AppSettings.self) private var settings
    @Environment(SiteDirectory.self) private var directory
    @Environment(LocationService.self) private var location

    var body: some View {
        if let sim = radio.sims.first(where: { $0.slot == slot }),
           let op = settings.operatorFor(slot: slot), !location.isDenied {
            let selection = NearbySitesModel.selection(in: nearby.sites, for: op,
                                                        technology: sim.technology.apiFilter, catalog: directory.info)
            List(selection.neighbors) { item in
                NeighborLink(item: item, op: op)
            }
            .overlay {
                if selection.neighbors.isEmpty {
                    ContentUnavailableView("Sem vizinhas por perto", systemImage: "antenna.radiowaves.left.and.right")
                }
            }
            .navigationTitle("Vizinhas · \(op.rawValue)")
        } else {
            ContentUnavailableView("Operador ou posição indisponível", systemImage: "location.slash")
        }
    }
}

private struct NeighborLink: View {
    let item: NearbySitesModel.Nearby
    let op: Operator
    @Environment(LocationService.self) private var location
    @Environment(SiteDirectory.self) private var directory

    var body: some View {
        NavigationLink(value: item.site) {
            HStack(spacing: 12) {
                OperatorBadge(op: op, size: 30).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    SiteAddress(site: item.site, font: .body, lines: 2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(item.subtitle(for: op, catalog: directory.info))
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 8)
                DistanceLabel(distance: item.distance, bearing: item.bearing, heading: location.heading)
                    .layoutPriority(1)
            }
            .accessibilityElement(children: .combine)
        }
        .siteContextMenu(item.site, address: directory.address(for: item.id))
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
            SiteDirectionsMenu(site: site, address: address, inContextMenu: true) {
                Label("Obter itinerário", systemImage: "arrow.triangle.turn.up.right.diamond")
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
