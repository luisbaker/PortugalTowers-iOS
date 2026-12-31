import MapKit
import Observation

/// Carrega as antenas da área visível do mapa, com filtros de operador e tecnologia.
/// Antenas próximas desenhadas como uma bolha com o número (mapa afastado).
struct SiteCluster: Identifiable, Hashable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let sites: [Site]

    /// Quantas antenas de cada operador, pela ordem de `Operator.allCases`; um mastro partilhado
    /// conta para cada operador. Dá as fatias do anel.
    var operatorCounts: [(op: Operator, count: Int)] {
        let all = sites.flatMap(\.knownOperators)
        return Operator.allCases.compactMap { op in
            let n = all.filter { $0 == op }.count
            return n > 0 ? (op, n) : nil
        }
    }

    /// Região que mostra todas as antenas da bolha, com margem.
    var region: MKCoordinateRegion {
        let lats = sites.map(\.lat), lons = sites.map(\.lon)
        let span = MKCoordinateSpan(latitudeDelta: max((lats.max()! - lats.min()!) * 1.6, 0.004),
                                    longitudeDelta: max((lons.max()! - lons.min()!) * 1.6, 0.004))
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: (lats.max()! + lats.min()!) / 2,
                                                                 longitude: (lons.max()! + lons.min()!) / 2), span: span)
    }

    static func == (a: SiteCluster, b: SiteCluster) -> Bool { a.id == b.id && a.sites.count == b.sites.count }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// O que o mapa desenha: uma antena ou uma bolha de antenas.
enum SiteMapItem: Identifiable {
    case site(Site)
    case cluster(SiteCluster)

    var id: String {
        switch self {
        case .site(let site): String(site.id)  // as bolhas têm «:» no id, nunca colidem
        case .cluster(let cluster): cluster.id
        }
    }
}

@Observable
final class SitesMapModel {
    private(set) var sites: [Site] = [] { didSet { rebuildItems() } }
    /// Antenas e bolhas a desenhar, refeitas quando muda a área, as antenas ou os filtros.
    private(set) var items: [SiteMapItem] = []
    /// Faces das antenas (azimutes), pedidas com as antenas; só se desenham com o mapa perto.
    private(set) var sectors: [Sector] = []
    private(set) var isLoading = false
    private(set) var tooFarOut = false
    private(set) var error: String?
    /// Mapa afastado: desenhar pontos pequenos em vez do ícone completo.
    private(set) var isCompact = false

    var operators: Set<Operator> = [] { didSet { if operators != oldValue { filtersChanged() } } }
    var technologies: Set<String> = [] { didSet { if technologies != oldValue { filtersChanged() } } }
    var sharedOnly = false { didSet { rebuildItems() } }

    private var filterKey: String {
        operators.map(\.rawValue).sorted().joined(separator: ",") + "|" + technologies.sorted().joined(separator: ",")
    }

    /// Acima disto a área é grande demais (o servidor corta aos 20 000 e o mapa fica ilegível).
    static let maxSpanDegrees = 0.35

    @ObservationIgnored private var region: MKCoordinateRegion?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// Área já carregada (com margem) e os filtros com que foi pedida.
    @ObservationIgnored private var loadedBox: BoundingBox?
    @ObservationIgnored private var loadedFilterKey = ""
    @ObservationIgnored private var sectorBox: BoundingBox?
    /// Todas as antenas do país (~11 000, ~1 MB), para o mapa afastado em bolhas. Pedidas uma vez
    /// por combinação de filtros e guardadas em memória.
    @ObservationIgnored private var national: (key: String, sites: [Site])?
    /// Portugal continental, Açores e Madeira.
    private static let portugal = BoundingBox(west: -31.5, south: 32.4, east: -6.1, north: 42.2)

    /// Limite de marcadores desenhados de uma vez: acima disto o mapa fica lento e ilegível.
    static let maxPins = 600

    var visibleSites: [Site] {
        let base = sharedOnly ? sites.filter(\.isShared) : sites
        guard base.count > Self.maxPins, let center = region?.center else { return base }
        // Ao aproximar a partir do país inteiro, calcular cada distância uma única vez.
        let origin = MKMapPoint(center)
        return base.map { (site: $0, distance: origin.distance(to: MKMapPoint($0.coordinate))) }
            .sorted { $0.distance < $1.distance }.prefix(Self.maxPins).map(\.site)
    }

    // O endpoint de setores só fornece faces de eNB (4G).
    private var includesLTE: Bool { technologies.isEmpty || technologies.contains("4g") }

    /// Faces das antenas que estão desenhadas (respeita os filtros de operador e de partilha).
    var visibleSectors: [Sector] {
        guard includesLTE, let region, region.span.latitudeDelta <= Self.sectorSpan else { return [] }
        let shown = Set(items.compactMap { if case .site(let site) = $0 { site.id } else { nil } })
        return sectors.filter { sector in
            shown.contains(sector.siteID)
                && (operators.isEmpty || Operator(apiName: sector.operatorName).map(operators.contains) == true)
        }
    }

    /// Abaixo disto (mapa perto) cada antena tem o seu ícone; acima, as próximas juntam-se em bolhas.
    static let clusterSpan = 0.06
    /// Abaixo disto (~3 km de altura) desenham-se os setores de cada antena; mais longe os traços
    /// ficavam escondidos debaixo dos ícones.
    static let sectorSpan = 0.03
    /// Acima disto as antenas soltas passam ao ponto pequeno, para não se taparem.
    static let compactSpan = 0.025
    /// Quantas células da grelha cabem na altura do mapa: 8 deixa as bolhas (até 42 pt) sem se taparem.
    static let gridRows = 8.0

    /// Junta as antenas numa grelha fixa ao globo (não ao ecrã), para que as bolhas não saltem
    /// ao arrastar o mapa; só o tamanho da célula muda com o zoom.
    private func rebuildItems() {
        let base = sharedOnly ? sites.filter(\.isShared) : sites
        guard let region, region.span.latitudeDelta > Self.clusterSpan else {
            items = visibleSites.map(SiteMapItem.site)
            return
        }
        let cellLat = region.span.latitudeDelta / Self.gridRows
        let cellLon = cellLat / max(cos(region.center.latitude * .pi / 180), 0.2)
        var cells: [String: [Site]] = [:]
        for site in base {
            let key = "\(Int((site.lat / cellLat).rounded(.down))):\(Int((site.lon / cellLon).rounded(.down)))"
            cells[key, default: []].append(site)
        }
        items = cells.map { key, group in
            if group.count == 1 { return .site(group[0]) }
            let lat = group.map(\.lat).reduce(0, +) / Double(group.count)
            let lon = group.map(\.lon).reduce(0, +) / Double(group.count)
            return .cluster(SiteCluster(id: key, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                                        sites: group))
        }
    }

    func regionChanged(_ region: MKCoordinateRegion) {
        self.region = region
        let compact = region.span.latitudeDelta > Self.compactSpan
        if compact != isCompact { isCompact = compact }
        rebuildItems()
        let tooFar = max(region.span.latitudeDelta, region.span.longitudeDelta) > Self.maxSpanDegrees
        // Os setores podem ter falhado ou ainda não ter sido pedidos neste nível de zoom.
        if !tooFar, let loadedBox, loadedFilterKey == filterKey, loadedBox.contains(region),
           !includesLTE || region.span.latitudeDelta > Self.sectorSpan || sectorBox?.contains(region) == true {
            loadTask?.cancel()
            error = nil
            return
        }
        scheduleReload()
    }

    private func filtersChanged() {
        // Se a nova consulta falhar, não deixar antenas da rede anterior sob os novos filtros.
        loadedBox = nil
        sites = []
        error = nil
        scheduleReload()
    }

    private func scheduleReload() {
        loadTask?.cancel()
        loadTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await load()
        }
    }

    private func load() async {
        guard let region else { return }
        if tooFarOut { tooFarOut = false }
        guard max(region.span.latitudeDelta, region.span.longitudeDelta) <= Self.maxSpanDegrees else {
            // Mapa afastado: o país inteiro, juntado em bolhas pelo rebuildItems (como no georadio).
            loadedBox = nil
            let key = filterKey
            if let national, national.key == key {
                if national.sites != sites { sites = national.sites }
                error = nil
                return
            }
            isLoading = true
            defer { isLoading = false }
            do {
                let all = try await APIClient.shared.sites(in: Self.portugal, operators: Array(operators).sorted { $0.rawValue < $1.rawValue },
                                                           technologies: Array(technologies).sorted())
                guard !Task.isCancelled else { return }
                national = (key, all)
                sites = all
                if error != nil { error = nil }
            } catch is CancellationError {
            } catch let urlError as URLError where urlError.code == .cancelled {
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            return
        }
        // Pede o dobro da área visível para que pequenos movimentos não obriguem a novo pedido.
        let box = BoundingBox(
            west: region.center.longitude - region.span.longitudeDelta,
            south: region.center.latitude - region.span.latitudeDelta,
            east: region.center.longitude + region.span.longitudeDelta,
            north: region.center.latitude + region.span.latitudeDelta
        )
        let key = filterKey
        isLoading = true
        defer { isLoading = false }
        do {
            if loadedBox?.contains(region) != true || loadedFilterKey != key {
                let result = try await APIClient.shared.sites(in: box, operators: Array(operators).sorted { $0.rawValue < $1.rawValue },
                                                              technologies: Array(technologies).sorted())
                guard !Task.isCancelled else { return }
                loadedBox = box
                loadedFilterKey = key
                if result != sites { sites = result }
            }
            if error != nil { error = nil }
            // Carregar só a área próxima e guardar a cobertura apenas após uma resposta válida.
            if includesLTE, region.span.latitudeDelta <= Self.sectorSpan, sectorBox?.contains(region) != true,
               let faces = try? await APIClient.shared.sectors(in: box), !Task.isCancelled {
                sectorBox = box
                if faces != sectors { sectors = faces }
            }
        } catch is CancellationError {
        } catch let urlError as URLError where urlError.code == .cancelled {
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
