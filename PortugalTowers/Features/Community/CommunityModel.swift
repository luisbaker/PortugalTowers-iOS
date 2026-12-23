import Foundation
import Observation
import CoreLocation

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

    /// Região NUTS 3 de quem usa a app (nil sem localização ou fora de Portugal).
    var userRegion: String?
    @ObservationIgnored private var regionLookedUpAt: CLLocation?

    /// Atualiza a região só quando a pessoa se mexeu mais de 2 km (a geocodificação tem limites de uso).
    func updateRegion(for location: CLLocation?) async {
        guard let location else { return }
        if let last = regionLookedUpAt, last.distance(from: location) < 2000 { return }
        regionLookedUpAt = location
        if let region = await NUTS3.region(lat: location.coordinate.latitude, lon: location.coordinate.longitude),
           region != userRegion {
            userRegion = region
            await loadRegionalRanking()
        }
    }

    /// Os quatro operadores na região de quem usa a app (precisa de `?region=` no servidor; sem isso fica nil
    /// e o ecrã mostra só o líder e o segundo de `/api/ranking/regions`).
    var regionalRanking: OperatorRankingResponse?

    private func loadRegionalRanking() async {
        guard let userRegion else { return }
        regionalRanking = try? await APIClient.shared.operatorRanking(region: userRegion)
    }

    /// O resultado da região de quem usa a app, se o servidor tiver dados para ela.
    var userRegionRank: RegionRank? {
        guard let userRegion else { return nil }
        return regions.value?.regions.first { $0.region == userRegion }
    }

    /// Tudo falhou (normalmente sem rede): mostrar o estado de erro em ecrã inteiro.
    var everythingFailed: Bool {
        stats.error != nil && ranking.error != nil && speedTests.error != nil
            && contributors.error != nil && cells.error != nil
    }

    func load() async {
        hasLoaded = true
        let api = APIClient.shared
        // Cada secção aparece assim que a sua resposta chega, em vez de esperar pela mais lenta.
        await withDiscardingTaskGroup { group in
            group.addTask { let v = await Self.capture { try await api.stats() }; await MainActor.run { self.stats = v } }
            group.addTask { let v = await Self.capture { try await api.operatorRanking() }; await MainActor.run { self.ranking = v } }
            group.addTask { let v = await Self.capture { try await api.regionRanking() }; await MainActor.run { self.regions = v } }
            group.addTask { let v = await Self.capture { try await api.topSpeedTests(hours: 168, limit: 50) }; await MainActor.run { self.speedTests = v } }
            group.addTask { let v = await Self.capture { try await api.topContributors(days: 30, limit: 50) }; await MainActor.run { self.contributors = v } }
            group.addTask { let v = await Self.capture { try await api.recentCells(limit: 100) }; await MainActor.run { self.cells = v } }
            group.addTask { await self.loadRegionalRanking() }
        }
    }

    private nonisolated static func capture<T: Sendable>(_ work: @Sendable () async throws -> T) async -> Load<T> {
        do { return .loaded(try await work()) } catch { return .failed(error.localizedDescription) }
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
