import Foundation
import Observation
import CoreLocation

/// Só o site_id identifica a torre. O ID do teste e o CID pertencem a outras entidades.
nonisolated struct CommunityTower: Hashable {
    let id: Int

    init?(_ siteID: Int?) {
        guard let siteID, siteID > 0 else { return nil }
        id = siteID
    }

    func matches(_ detail: SiteDetail) -> Bool {
        detail.site.id == id && CLLocationCoordinate2DIsValid(detail.site.coordinate)
    }
}

/// Dados do separador Comunidade. Cada fonte carrega à parte: se uma falhar, as outras aparecem na mesma.
@Observable
final class CommunityModel {
    nonisolated enum Load<Value: Sendable>: Sendable {
        case loading
        case loaded(Value)
        case failed(String)

        var value: Value? { if case .loaded(let v) = self { v } else { nil } }
        var error: String? { if case .failed(let e) = self { e } else { nil } }
    }

    var stats: Load<NetworkStats> = .loading
    var ranking: Load<OperatorRankingResponse> = .loading
    var regions: Load<RegionRankingResponse> = .loading
    var speedTests: Load<[CommunitySpeedTest]> = .loading
    var contributors: Load<[Contributor]> = .loading
    var cells: Load<[RecentCell]> = .loading

    private(set) var hasLoaded = false
    @ObservationIgnored private var loadID = UUID()
    @ObservationIgnored private var locationID = UUID()
    @ObservationIgnored private var rankingID = UUID()

    /// Região NUTS 3 de quem usa a app (nil sem localização ou fora de Portugal).
    var userRegion: String?
    @ObservationIgnored private var regionLookedUpAt: CLLocation?

    /// Atualiza a região só quando a pessoa se mexeu mais de 2 km (a geocodificação tem limites de uso).
    func updateRegion(for location: CLLocation?) async {
        locationID = UUID()
        let current = locationID
        guard let location else {
            userRegion = nil
            regionalRanking = nil
            regionLookedUpAt = nil
            rankingID = UUID()
            return
        }
        if let last = regionLookedUpAt, last.distance(from: location) < 2000 { return }
        let region = await NUTS3.region(lat: location.coordinate.latitude, lon: location.coordinate.longitude)
        guard !Task.isCancelled, locationID == current else { return }
        if region != userRegion {
            regionalRanking = nil
            userRegion = region
            rankingID = UUID()
        }
        if region != nil && regionalRanking == nil { await loadRegionalRanking() }
        guard !Task.isCancelled, locationID == current else { return }
        regionLookedUpAt = region == nil ? nil : location
    }

    /// Os quatro operadores na região de quem usa a app (precisa de `?region=` no servidor; sem isso fica nil
    /// e o ecrã mostra só o líder e o segundo de `/api/ranking/regions`).
    var regionalRanking: OperatorRankingResponse?

    private func loadRegionalRanking() async {
        guard let userRegion else { return }
        let id = UUID()
        rankingID = id
        let result = try? await APIClient.shared.operatorRanking(region: userRegion)
        guard !Task.isCancelled, rankingID == id, self.userRegion == userRegion else { return }
        regionalRanking = result
    }

    /// O resultado da região de quem usa a app, se o servidor tiver dados para ela.
    var userRegionRank: RegionRank? {
        guard let userRegion else { return nil }
        return regions.value?.regions.first { $0.region == userRegion }
    }

    /// Tudo falhou (normalmente sem rede): mostrar o estado de erro em ecrã inteiro.
    var everythingFailed: Bool {
        stats.error != nil && ranking.error != nil && regions.error != nil && regionalRanking == nil && speedTests.error != nil
            && contributors.error != nil && cells.error != nil
    }

    func load() async {
        let id = UUID()
        loadID = id
        let api = APIClient.shared
        // Cada secção aparece assim que a sua resposta chega, em vez de esperar pela mais lenta.
        async let national: Void = fetch(id, work: { try await api.stats() }) { self.stats = $0 }
        async let operators: Void = fetch(id, work: { try await api.operatorRanking() }) { self.ranking = $0 }
        async let regional: Void = fetch(id, work: { try await api.regionRanking() }) { self.regions = $0 }
        async let tests: Void = fetch(id, work: { try await api.topSpeedTests(hours: 168, limit: 50) }) { self.speedTests = $0 }
        async let people: Void = fetch(id, work: { try await api.topContributors(days: 30, limit: 50) }) { self.contributors = $0 }
        async let recent: Void = fetch(id, work: { try await api.recentCells(limit: 100) }) { self.cells = $0 }
        async let local: Void = loadRegionalRanking()
        _ = await (national, operators, regional, tests, people, recent, local)
        if !Task.isCancelled, loadID == id { hasLoaded = true }
    }

    private func fetch<T: Sendable>(_ id: UUID, work: @Sendable () async throws -> T,
                                    apply: @MainActor (Load<T>) -> Void) async {
        guard !Task.isCancelled, loadID == id else { return }
        let result: Load<T>
        do { result = .loaded(try await work()) }
        catch { result = .failed(error.localizedDescription) }
        guard !Task.isCancelled, loadID == id else { return }
        apply(result)
    }
}

enum CommunityFormat {
    /// "98,9" abaixo de 100 Mbps, "1238" acima, como no site.
    static func mbps(_ value: Double) -> String {
        value < 100
            ? value.formatted(.number.precision(.fractionLength(1)))
            : value.formatted(.number.precision(.fractionLength(0)))
    }

    static func points(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }
}
