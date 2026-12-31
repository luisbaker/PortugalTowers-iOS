import CoreLocation
import Observation

/// A área descarregada tem margem para atualizar a ordem por GPS entre pedidos.
@Observable
final class NearbySitesModel {
    nonisolated struct Nearby: Identifiable, Hashable, Sendable {
        let site: Site
        let distance: CLLocationDistance
        let bearing: Double
        var id: Int { site.id }

        /// Uma torre partilhada pode ter tecnologias diferentes para cada operador.
        func technologies(for op: Operator, catalog: [Int: SiteInfo]) -> [String] {
            let cells = catalog[site.id]?.cells.filter { $0.mcc == 268 && $0.mnc == op.mnc } ?? []
            let names = cells.isEmpty && !site.isShared ? site.technologies : cells.map(\.technology)
            return Set(names.map { $0.uppercased() }).sorted()
        }

        func subtitle(for op: Operator, catalog: [Int: SiteInfo]) -> String {
            var parts = [op.rawValue]
            let tech = technologies(for: op, catalog: catalog)
            if !tech.isEmpty { parts.append(tech.joined(separator: "/")) }
            let bands = Set(catalog[site.id]?.cells.compactMap { cell -> Int? in
                guard cell.mcc == 268, cell.mnc == op.mnc, let band = cell.bandMHz, band > 0 else { return nil }
                return band
            } ?? [])
            if !bands.isEmpty { parts.append(bands.sorted().map(String.init).joined(separator: ", ") + " MHz") }
            return parts.joined(separator: " · ")
        }
    }

    nonisolated struct Selection {
        let primary: Nearby?
        let neighbors: [Nearby]
        let withinOneKm: [Nearby]
    }

    private(set) var sites: [Nearby] = []
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var hasLoaded = false

    @ObservationIgnored private var lastFetchCenter: CLLocation?
    @ObservationIgnored private var requestCenter: CLLocation?
    @ObservationIgnored private var latestLocation: CLLocation?
    @ObservationIgnored private var all: [Site] = []
    @ObservationIgnored private var request: Task<[Site], Error>?
    private nonisolated static let radius: CLLocationDistance = 4000
    private let reloadDistance: CLLocationDistance = 250

    /// Sem localização não há uma área válida para a lista de vizinhas.
    func clear() {
        request?.cancel()
        request = nil
        requestCenter = nil
        latestLocation = nil
        isLoading = false
        lastFetchCenter = nil
        all = []
        sites = []
        hasLoaded = false
        error = nil
    }

    func covers(_ location: CLLocation) -> Bool {
        guard let lastFetchCenter else { return false }
        return lastFetchCenter.distance(from: location) < reloadDistance
    }

    func update(for location: CLLocation?, force: Bool = false, allowNetwork: Bool = true) async {
        guard !Task.isCancelled else { return }
        guard let location, CLLocationCoordinate2DIsValid(location.coordinate),
              location.horizontalAccuracy >= 0 else { return clear() }
        latestLocation = location
        sites = Self.ranked(all, from: location)
        // Um novo ponto GPS na mesma área não deve interromper a atualização manual.
        if !force, let center = requestCenter, let request, !request.isCancelled,
           center.distance(from: location) < reloadDistance { return }
        if request != nil {
            request?.cancel()
            request = nil
            requestCenter = nil
            isLoading = false
        }
        guard allowNetwork, force || !covers(location) else { return }
        let box = BoundingBox(center: location.coordinate, radius: Self.radius + reloadDistance)
        let loading = Task { try await APIClient.shared.sites(in: box) }
        request = loading
        requestCenter = location
        isLoading = true
        defer {
            if request == loading {
                isLoading = false
                request = nil
                requestCenter = nil
            }
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await loading.value
            } onCancel: { loading.cancel() }
            guard !Task.isCancelled, request == loading else { return }
            all = result
            sites = Self.ranked(result, from: latestLocation ?? location)
            lastFetchCenter = location
            hasLoaded = true
            error = nil
        } catch {
            if !Task.isCancelled, request == loading { self.error = error.localizedDescription }
        }
    }

    static func ranked(_ sites: [Site], from location: CLLocation) -> [Nearby] {
        let here = location.coordinate
        guard CLLocationCoordinate2DIsValid(here), location.horizontalAccuracy >= 0 else { return [] }
        var seen = Set<Int>()
        return sites.compactMap { site -> Nearby? in
            guard CLLocationCoordinate2DIsValid(site.coordinate) else { return nil }
            let meters = here.distance(to: site.coordinate)
            guard meters <= radius, seen.insert(site.id).inserted else { return nil }
            return Nearby(site: site, distance: meters, bearing: here.bearing(to: site.coordinate))
        }.sorted { ($0.distance, $0.id) < ($1.distance, $1.id) }
    }

    /// A tecnologia influencia apenas a escolha da antena provável.
    /// Todas as outras antenas do operador mantêm a ordem de distância.
    nonisolated static func selection(in ranked: [Nearby], for op: Operator, technology: String?,
                                       catalog: [Int: SiteInfo]) -> Selection {
        let matching = ranked.filter { $0.site.knownOperators.contains(op) }
        let preferred = technology.flatMap { tech in
            matching.first { $0.technologies(for: op, catalog: catalog).contains(tech.uppercased()) }
        }
        let primary = preferred ?? matching.first
        return Selection(primary: primary, neighbors: matching.filter { $0.id != primary?.id },
                         withinOneKm: matching.filter { $0.distance <= 1000 })
    }
}
