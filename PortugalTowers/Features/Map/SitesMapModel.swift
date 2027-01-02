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

    /// Validar antes de deduplicar. A chave da face não inclui o país nem a tecnologia.
    var isPortugueseLTEFace: Bool {
        (mcc ?? 268) == 268 && Operator(apiName: operatorName)?.mnc == mnc
            && (0..<(1 << 20)).contains(enb) && (1...3).contains(face)
            && (0..<360).contains(azimuth) && CellIdentity.generation(technology ?? "4G") == "4G"
    }
}

private nonisolated extension BoundingBox {
    /// A mesma margem de meio ecrã para o pedido e para os marcadores disponíveis no arrasto.
    init(around region: MKCoordinateRegion, margin: Double) {
        let lat = region.span.latitudeDelta * margin, lon = region.span.longitudeDelta * margin
        self.init(west: region.center.longitude - lon, south: region.center.latitude - lat,
                  east: region.center.longitude + lon, north: region.center.latitude + lat)
    }

    func contains(_ site: Site) -> Bool {
        site.lon >= west && site.lon <= east && site.lat >= south && site.lat <= north
    }
}

/// Carrega as antenas da área visível do mapa, com filtros de operador e tecnologia.
@Observable
final class SitesMapModel {
    private(set) var sites: [Site] = []
    /// Antenas e bolhas a desenhar, refeitas quando muda a área, as antenas ou os filtros.
    private(set) var items: [SiteMapItem] = []
    /// Faces das antenas (azimutes), pedidas com as antenas; só se desenham com o mapa perto.
    private var sectors: [Sector] = []
    private(set) var visibleSectors: [Sector] = []
    private(set) var isLoading = false
    private(set) var tooFarOut = false
    private(set) var error: String?
    /// Mapa afastado: desenhar pontos pequenos em vez do ícone completo.
    private(set) var isCompact = false

    var operators: Set<Operator> = [] { didSet { if operators != oldValue { filtersChanged() } } }
    var technologies: Set<String> = [] { didSet { if technologies != oldValue { filtersChanged() } } }
    var sharedOnly = false { didSet { rebuildItems() } }

    private let showsSectors: Bool

    init(showsSectors: Bool = true) {
        self.showsSectors = showsSectors
    }

    private var filterKey: String {
        operators.map(\.rawValue).sorted().joined(separator: ",") + "|" + technologies.sorted().joined(separator: ",")
    }

    /// Acima disto a área é grande demais (o servidor corta aos 20 000 e o mapa fica ilegível).
    static let maxSpanDegrees = 0.35

    @ObservationIgnored private var region: MKCoordinateRegion?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var renderTask: Task<Void, Never>?
    private struct Request {
        let box: BoundingBox
        let key: String
        let national: Bool
        let needsSites: Bool
        let needsSectors: Bool
    }
    @ObservationIgnored private var pending: Request?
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
    /// Manter a grelha leve mesmo com a margem adicional em modo paisagem.
    nonisolated static let maxGroups = 240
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
        // A resposta local prevalece dentro da sua caixa, mesmo que esteja vazia.
        // Fora dela a lista nacional evita zonas em branco durante o pedido ou sem rede.
        let fallback = loadedBox != nil && national?.key == filterKey ? national?.sites ?? [] : []
        guard let region, !sites.isEmpty || !fallback.isEmpty else {
            items = []
            visibleSectors = []
            return
        }
        let faces = showsSectors && includesLTE && region.span.latitudeDelta <= Self.sectorSpan ? sectors : []
        renderTask = Task { [weak self, sites, loadedBox, operators, sharedOnly] in
            let result = await Self.prepare(region, sites: sites, loadedBox: loadedBox, fallback: fallback,
                                            sectors: faces, operators: operators, sharedOnly: sharedOnly)
            guard !Task.isCancelled else { return }
            self?.items = result.items
            self?.visibleSectors = result.sectors
        }
    }

    /// Recortar antes de agrupar ou ordenar. Durante um zoom podemos ainda ter a lista do país
    /// inteiro. O recorte só é refeito no fim do gesto ou quando chegam novos dados.
    @concurrent nonisolated private static func prepare(
        _ region: MKCoordinateRegion, sites: [Site], loadedBox: BoundingBox?, fallback: [Site],
        sectors: [Sector], operators: Set<Operator>, sharedOnly: Bool
    ) async -> (items: [SiteMapItem], sectors: [Sector]) {
        let center = region.center, span = region.span
        let viewport = BoundingBox(around: region, margin: 0.5)
        let area = BoundingBox(around: region, margin: 1)
        var seen = Set<Int>()
        var nearby: [Site] = []
        func matches(_ site: Site) -> Bool {
            guard !operators.isEmpty || sharedOnly else { return true }
            let networks = site.knownOperators
            return (!sharedOnly || networks.count > 1) && (operators.isEmpty || !operators.isDisjoint(with: networks))
        }
        for site in sites {
            if Task.isCancelled { return ([], []) }
            guard area.contains(site), CLLocationCoordinate2DIsValid(site.coordinate),
                  matches(site), seen.insert(site.id).inserted else { continue }
            nearby.append(site)
        }
        if let loadedBox, !fallback.isEmpty,
           area.west < loadedBox.west || area.east > loadedBox.east ||
            area.south < loadedBox.south || area.north > loadedBox.north {
            // Uma antena pode ter mudado de posição desde o pedido nacional.
            seen.formUnion(sites.lazy.map(\.id))
            for site in fallback {
                if Task.isCancelled { return ([], []) }
                guard area.contains(site), !loadedBox.contains(site), CLLocationCoordinate2DIsValid(site.coordinate),
                      matches(site), seen.insert(site.id).inserted else { continue }
                nearby.append(site)
            }
        }

        if span.latitudeDelta > clusterSpan {
            // Grelha fixa ao globo, limitada também na horizontal para o modo paisagem.
            let cellLat = span.latitudeDelta / gridRows
            let cellLon = max(cellLat / max(cos(center.latitude * .pi / 180), 0.2), span.longitudeDelta / 12)
            var cells: [String: [Site]] = [:]
            var visible = Set<String>()
            for site in nearby {
                let key = "\(Int((site.lat / cellLat).rounded(.down))):\(Int((site.lon / cellLon).rounded(.down)))"
                cells[key, default: []].append(site)
                if viewport.contains(site) { visible.insert(key) }
            }
            var keys = cells.keys.sorted()
            if keys.count > maxGroups {
                keys.sort { visible.contains($0) && !visible.contains($1) }
            }
            var items: [SiteMapItem] = []
            for key in keys.prefix(maxGroups) {
                if Task.isCancelled { return ([], []) }
                guard let group = cells[key], let first = group.first else { continue }
                items.append(group.count == 1 ? .site(first) : .cluster(SiteCluster(id: key, sites: group)))
            }
            return (items, [])
        }

        // Nunca trocar um marcador visível por outro da margem só por estar mais perto do centro.
        if nearby.count > maxPins || sectors.count > maxSectors {
            let origin = MKMapPoint(center)
            nearby = nearby.map { (site: $0, visible: viewport.contains($0), distance: origin.distance(to: MKMapPoint($0.coordinate))) }
                .sorted { $0.visible != $1.visible ? $0.visible : $0.distance < $1.distance }
                .prefix(maxPins).map(\.site)
        }
        let items = nearby.map(SiteMapItem.site)
        guard !sectors.isEmpty, !items.isEmpty else { return (items, []) }
        let shown = Set(nearby.map(\.id))
        var faces: [Int: [Sector]] = [:]
        var unique = Set<String>()
        for sector in sectors {
            guard shown.contains(sector.siteID), CLLocationCoordinate2DIsValid(sector.coordinate),
                  sector.isPortugueseLTEFace, (sector.rangeMeters ?? 1) > 0,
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
        scheduleReload()
    }

    private func filtersChanged() {
        // Se a nova consulta falhar, não deixar antenas da rede anterior sob os novos filtros.
        loadedBox = nil
        sites = national?.key == filterKey ? national?.sites ?? [] : []
        error = nil
        rebuildItems()
        scheduleReload()
    }

    /// Ao deixar de explorar o mapa, cancelar o trabalho e manter só as preferências.
    func reset() {
        cancelLoad()
        region = nil
        loadedBox = nil
        sectorBox = nil
        national = nil
        sites = []
        sectors = []
        error = nil
        isCompact = false
        rebuildItems()
    }

    private func cancelLoad() {
        loadTask?.cancel()
        pending = nil
        loadTask = nil
        isLoading = false
    }

    private func scheduleReload() {
        guard let region else { return }
        let key = filterKey
        let country = max(region.span.latitudeDelta, region.span.longitudeDelta) > Self.maxSpanDegrees
        let needsSites = country ? national?.key != key : loadedFilterKey != key || loadedBox?.contains(region) != true
        let needsSectors = !country && showsSectors && includesLTE && region.span.latitudeDelta <= Self.sectorSpan
            && sectorBox?.contains(region) != true
        guard needsSites || needsSectors else {
            cancelLoad()
            error = nil
            return
        }
        // Pequenos movimentos dentro da caixa pedida não devem recomeçar a espera
        // ou interromper uma transferência que já cobre a nova região.
        if let pending, pending.key == key, pending.national == country,
           country || pending.box.contains(region), !needsSites || pending.needsSites,
           !needsSectors || pending.needsSectors { return }
        cancelLoad()
        let request = Request(box: country ? Self.portugal : BoundingBox(around: region, margin: 1),
                              key: key, national: country, needsSites: needsSites, needsSectors: needsSectors)
        pending = request
        loadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }
            self.isLoading = true
            await self.load(request)
            // Uma resposta cancelada não pode desligar o indicador de um pedido posterior.
            guard !Task.isCancelled else { return }
            self.pending = nil
            self.loadTask = nil
            self.isLoading = false
        }
    }

    private func load(_ request: Request) async {
        do {
            if request.needsSites {
                let result = try await APIClient.shared.sites(in: request.box, operators: Array(operators).sorted { $0.rawValue < $1.rawValue },
                                                              technologies: Array(technologies).sorted())
                guard !Task.isCancelled else { return }
                if request.national { national = (request.key, result) }
                loadedBox = request.national ? nil : request.box
                loadedFilterKey = request.key
                sites = result
                rebuildItems()
            }
            if error != nil { error = nil }
            // Carregar só a área próxima e guardar a cobertura apenas após uma resposta válida.
            if request.needsSectors, let faces = try? await APIClient.shared.sectors(in: request.box), !Task.isCancelled {
                sectorBox = request.box
                if faces != sectors {
                    sectors = faces
                    rebuildItems()
                }
            }
        } catch is CancellationError {
        } catch let urlError as URLError where urlError.code == .cancelled {
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
