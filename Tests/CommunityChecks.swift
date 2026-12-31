#if os(macOS)
import SwiftUI
import CoreLocation

nonisolated extension Color {
    init(hex: UInt32) { self = .clear }
}

/// As continuações deixam repetir a ordem exata das respostas sem rede nem temporizadores.
final class APIClient {
    static let shared = APIClient()
    var pending: CheckedContinuation<NetworkStats, Error>?
    var byRegion: CheckedContinuation<OperatorRankingResponse?, Never>?
    var delay = true
    var offline = false

    func stats() async throws -> NetworkStats {
        if delay { return try await withCheckedThrowingContinuation { pending = $0 } }
        if offline { throw URLError(.notConnectedToInternet) }
        return NetworkStats(totalSites: 3, sharedTowers: 1, sitesPerOperator: [:])
    }
    func operatorRanking(region: String) async throws -> OperatorRankingResponse? {
        await withCheckedContinuation { byRegion = $0 }
    }
    func regionRanking() async throws -> RegionRankingResponse {
        RegionRankingResponse(period: "2026", regions: [])
    }
    func operatorRanking() async throws -> OperatorRankingResponse { throw URLError(.timedOut) }
    func topSpeedTests(hours: Int, limit: Int) async throws -> [CommunitySpeedTest] { throw URLError(.timedOut) }
    func topContributors(days: Int, limit: Int) async throws -> [Contributor] { throw URLError(.timedOut) }
    func recentCells(limit: Int) async throws -> [RecentCell] { throw URLError(.timedOut) }
}

@main
struct CommunityChecks {
    static func main() async throws {
        func wait(for condition: () -> Bool) async throws {
            for _ in 0..<200 {
                if condition() { return }
                try await Task.sleep(for: .milliseconds(5))
            }
            preconditionFailure("O pedido simulado não arrancou.")
        }
        let model = CommunityModel()
        let api = APIClient.shared
        let cancelled = Task { await model.load() }
        try await wait { api.pending != nil }
        cancelled.cancel()
        api.pending?.resume(throwing: CancellationError())
        await cancelled.value
        precondition(!model.hasLoaded && model.stats.error == nil)

        api.pending = nil
        let old = Task { await model.load() }
        try await wait { api.pending != nil }
        api.delay = false
        await model.load()
        api.pending?.resume(returning: NetworkStats(totalSites: 1, sharedTowers: 0, sitesPerOperator: [:]))
        await old.value
        precondition(model.hasLoaded && model.stats.value?.totalSites == 3)
        api.offline = true
        await model.load()
        precondition(model.stats.error != nil && model.regions.value != nil && !model.everythingFailed)

        precondition(NUTS3.islandRegion(lat: 38.9, lon: -77.0) == nil)
        precondition(NUTS3.mainlandRegion(city: "Vila Nova de Milfontes", address: nil) == "Alentejo Litoral")
        precondition(NUTS3.mainlandRegion(city: "Beja", address: "Rua de Beja, 7645-000 Odemira, Portugal") == "Alentejo Litoral")
        precondition(NUTS3.mainlandRegion(city: "Beja", address: nil) == "Baixo Alentejo")
        precondition(NUTS3.mainlandRegion(city: "Localidade desconhecida", address: "Rua de Beja, Portugal") == nil)
        precondition(NUTS3.islandRegion(lat: 39.46, lon: -31.13) == "Região Autónoma dos Açores")
        let local = Task { await model.updateRegion(for: CLLocation(latitude: 32.65, longitude: -16.9)) }
        try await wait { api.byRegion != nil }
        precondition(model.userRegion == "Região Autónoma da Madeira")
        await model.updateRegion(for: nil)
        api.byRegion?.resume(returning: OperatorRankingResponse(region: "Região Autónoma da Madeira",
            period: "2026", provisional: false, closesAt: nil, minPlaces: nil, ranking: []))
        await local.value
        precondition(model.regionalRanking == nil && model.userRegion == nil)
        print("Comunidade OK · cancelamento, pedidos concorrentes, falhas parciais, ilhas e localização revogada")
    }
}
#endif
