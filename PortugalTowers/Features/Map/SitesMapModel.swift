import MapKit
import Observation

/// Antenas próximas desenhadas como uma bolha com o número (mapa afastado).
nonisolated struct SiteCluster: Identifiable, Sendable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let count: Int
    let operatorCounts: [(op: Operator, count: Int)]
    let region: MKCoordinateRegion

    /// O anel e a região são calculados uma vez. A vista não precisa de reter e percorrer
    /// as milhares de antenas de uma bolha a cada atualização do mapa.
    init(id: String, sites: [Site]) {
        self.id = id
        count = sites.count
        var south = 90.0, north = -90.0, west = 180.0, east = -180.0
        var lat = 0.0, lon = 0.0
        var counts: [Operator: Int] = [:]
        for site in sites {
            lat += site.lat
            lon += site.lon
            south = min(south, site.lat)
            north = max(north, site.lat)
            west = min(west, site.lon)
            east = max(east, site.lon)
            for op in site.knownOperators { counts[op, default: 0] += 1 }
        }
        coordinate = .init(latitude: lat / Double(count), longitude: lon / Double(count))
        operatorCounts = Operator.allCases.compactMap { op in counts[op].map { (op, $0) } }
        region = MKCoordinateRegion(center: .init(latitude: (north + south) / 2, longitude: (east + west) / 2),
                                    span: .init(latitudeDelta: max((north - south) * 1.6, 0.004),
                                                longitudeDelta: max((east - west) * 1.6, 0.004)))
    }
}

/// O que o mapa desenha: uma antena ou uma bolha de antenas.
nonisolated enum SiteMapItem: Identifiable, Sendable {
    case site(Site)
    case cluster(SiteCluster)

    var id: String {
        switch self {
        case .site(let site): String(site.id)  // as bolhas têm «:» no id, nunca colidem
        case .cluster(let cluster): cluster.id
        }
    }
}

nonisolated extension Sector {
    /// O mesmo eNB pode aparecer em mais de um local.
    var mapID: String { "\(siteID):\(id)" }
}

/// Carrega as antenas da área visível do mapa, com filtros de operador e tecnologia.
@Observable
final class SitesMapModel {
    private(set) var sites: [Site] = [] { didSet { rebuildItems() } }
    /// Antenas e bolhas a desenhar, refeitas quando muda a área, as antenas ou os filtros.
    private(set) var items: [SiteMapItem] = []
    /// Faces das antenas (azimutes), pedidas com as antenas; só se desenham com o mapa perto.
    private var sectors: [Sector] = [] { didSet { rebuildItems() } }
    private(set) var visibleSectors: [Sector] = []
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
    @ObservationIgnored private var renderTask: Task<Void, Never>?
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
    nonisolated static let maxPins = 600
    /// Cada setor cria dois elementos do MapKit (traço e ponto).
    nonisolated static let maxSectors = 240

    // O endpoint de setores só fornece faces de eNB (4G).
    private var includesLTE: Bool { technologies.isEmpty || technologies.contains("4g") }

    /// Abaixo disto (mapa perto) cada antena tem o seu ícone; acima, as próximas juntam-se em bolhas.
    nonisolated static let clusterSpan = 0.06
    /// Abaixo disto (~3 km de altura) desenham-se os setores de cada antena; mais longe os traços
    /// ficavam escondidos debaixo dos ícones.
    static let sectorSpan = 0.03
    /// Acima disto as antenas soltas passam ao ponto pequeno, para não se taparem.
    static let compactSpan = 0.025
    /// Quantas células da grelha cabem na altura do mapa: 8 deixa as bolhas (até 42 pt) sem se taparem.
    nonisolated static let gridRows = 8.0

    private func rebuildItems() {
        renderTask?.cancel()
        guard let region, !sites.isEmpty else {
            items = []
            visibleSectors = []
            return
        }
        let faces = includesLTE && region.span.latitudeDelta <= Self.sectorSpan ? sectors : []
        renderTask = Task { [weak self, sites, operators, sharedOnly] in
            let result = await Self.prepare(region, sites: sites, sectors: faces, operators: operators, sharedOnly: sharedOnly)
            guard !Task.isCancelled else { return }
            self?.items = result.items
            self?.visibleSectors = result.sectors
        }
    }

    /// Recortar antes de agrupar ou ordenar. Durante um zoom podemos ainda ter a lista do país
    /// inteiro. A margem de 25% de cada lado deixa os marcadores próximos disponíveis ao arrastar.
    @concurrent nonisolated private static func prepare(
        _ region: MKCoordinateRegion, sites: [Site], sectors: [Sector], operators: Set<Operator>, sharedOnly: Bool
    ) async -> (items: [SiteMapItem], sectors: [Sector]) {
        let center = region.center, span = region.span
        var seen = Set<Int>()
        var nearby: [Site] = []
        for site in sites {
            if Task.isCancelled { return ([], []) }
            guard abs(site.lat - center.latitude) <= span.latitudeDelta * 0.75,
                  abs(site.lon - center.longitude) <= span.longitudeDelta * 0.75,
                  CLLocationCoordinate2DIsValid(site.coordinate), !sharedOnly || site.isShared,
                  seen.insert(site.id).inserted else { continue }
            nearby.append(site)
        }

        if span.latitudeDelta > clusterSpan {
            // Grelha fixa ao globo, limitada também na horizontal para o modo paisagem.
            let cellLat = span.latitudeDelta / gridRows
            let cellLon = max(cellLat / max(cos(center.latitude * .pi / 180), 0.2), span.longitudeDelta / 12)
            var cells: [String: [Site]] = [:]
            for site in nearby {
                let key = "\(Int((site.lat / cellLat).rounded(.down))):\(Int((site.lon / cellLon).rounded(.down)))"
                cells[key, default: []].append(site)
            }
            var items: [SiteMapItem] = []
            for key in cells.keys.sorted() {
                if Task.isCancelled { return ([], []) }
                guard let group = cells[key], let first = group.first else { continue }
                items.append(group.count == 1 ? .site(first) : .cluster(SiteCluster(id: key, sites: group)))
            }
            return (items, [])
        }

        // Dar prioridade ao centro quando a zona é muito densa.
        if nearby.count > maxPins || sectors.count > maxSectors {
            let origin = MKMapPoint(center)
            nearby = nearby.map { (site: $0, distance: origin.distance(to: MKMapPoint($0.coordinate))) }
                .sorted { $0.distance < $1.distance }.prefix(maxPins).map(\.site)
        }
        let items = nearby.map(SiteMapItem.site)
        guard !sectors.isEmpty, !items.isEmpty else { return (items, []) }
        let shown = Set(nearby.map(\.id))
        var faces: [Int: [Sector]] = [:]
        var unique = Set<String>()
        for sector in sectors {
            guard shown.contains(sector.siteID), CLLocationCoordinate2DIsValid(sector.coordinate),
                  (0...360).contains(sector.azimuth), (sector.rangeMeters ?? 1) > 0,
                  operators.isEmpty || Operator(apiName: sector.operatorName).map(operators.contains) == true,
                  unique.insert(sector.mapID).inserted else { continue }
            faces[sector.siteID, default: []].append(sector)
        }
        var visible: [Sector] = []
        for site in nearby {
            guard let group = faces[site.id] else { continue }
            if visible.count + group.count > maxSectors { break }
            visible.append(contentsOf: group)
        }
        return (items, visible)
    }

    func regionChanged(_ region: MKCoordinateRegion) {
        guard CLLocationCoordinate2DIsValid(region.center),
              region.span.latitudeDelta.isFinite, region.span.latitudeDelta > 0,
              region.span.longitudeDelta.isFinite, region.span.longitudeDelta > 0 else { return }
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
