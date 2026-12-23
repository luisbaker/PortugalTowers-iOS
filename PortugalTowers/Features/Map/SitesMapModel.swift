import MapKit
import Observation

/// Carrega as antenas da área visível do mapa, com filtros de operador e tecnologia.
@Observable
final class SitesMapModel {
    private(set) var sites: [Site] = []
    private(set) var isLoading = false
    private(set) var tooFarOut = false
    private(set) var error: String?
    /// Mapa afastado: desenhar pontos pequenos em vez do ícone completo.
    private(set) var isCompact = false

    var operators: Set<Operator> = [] { didSet { scheduleReload() } }
    var technologies: Set<String> = [] { didSet { scheduleReload() } }
    var sharedOnly = false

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

    /// Limite de marcadores desenhados de uma vez: acima disto o mapa fica lento e ilegível.
    static let maxPins = 600

    var visibleSites: [Site] {
        let base = sharedOnly ? sites.filter(\.isShared) : sites
        guard base.count > Self.maxPins, let center = region?.center else { return base }
        // Demasiadas antenas: mostrar as mais próximas do centro do ecrã.
        return Array(base.sorted { center.distance(to: $0.coordinate) < center.distance(to: $1.coordinate) }.prefix(Self.maxPins))
    }

    func regionChanged(_ region: MKCoordinateRegion) {
        self.region = region
        let compact = region.span.latitudeDelta > 0.012
        if compact != isCompact { isCompact = compact }
        let tooFar = max(region.span.latitudeDelta, region.span.longitudeDelta) > Self.maxSpanDegrees
        // Dentro da área já carregada e com os mesmos filtros: não há nada a pedir.
        if !tooFar, let loadedBox, loadedFilterKey == filterKey, loadedBox.contains(region) { return }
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
        guard max(region.span.latitudeDelta, region.span.longitudeDelta) <= Self.maxSpanDegrees else {
            if !tooFarOut { tooFarOut = true }
            if !sites.isEmpty { sites = [] }
            loadedBox = nil
            return
        }
        if tooFarOut { tooFarOut = false }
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
            let result = try await APIClient.shared.sites(in: box, operators: Array(operators).sorted { $0.rawValue < $1.rawValue },
                                                          technologies: Array(technologies).sorted())
            guard !Task.isCancelled else { return }
            loadedBox = box
            loadedFilterKey = key
            if result.map(\.id) != sites.map(\.id) { sites = result }
            if error != nil { error = nil }
        } catch is CancellationError {
        } catch let urlError as URLError where urlError.code == .cancelled {
        } catch {
            self.error = error.localizedDescription
        }
    }
}
