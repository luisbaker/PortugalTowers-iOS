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
        let decoder = JSONDecoder()
        let tests = try decoder.decode(SpeedTestsResponse.self, from: Data("""
        {"results":[{"id":91,"download_mbps":822.5,"upload_mbps":56,"site_id":5103},
                     {"id":92,"download_mbps":741,"upload_mbps":42}]}
        """.utf8)).results
        let cells = try decoder.decode(RecentCellsResponse.self, from: Data("""
        {"cells":[{"enb_gnb_id":2916525,"enb":11392,"technology":"4G","site_id":5103},
                  {"enb_gnb_id":2916526,"technology":"4G","site_id":null}]}
        """.utf8)).cells
        let tower = CommunityTower(tests[0].siteID)
        precondition(tower?.id == 5103 && tower == CommunityTower(cells[0].siteID))
        precondition(CommunityTower(tests[1].siteID) == nil && CommunityTower(cells[1].siteID) == nil)
        precondition(CommunityTower(0) == nil && CommunityTower(-1) == nil)
        func detail(_ id: Int, latitude: Int = 38) throws -> SiteDetail {
            try decoder.decode(SiteDetail.self, from: Data("""
            {"site":{"id":\(id),"lat":\(latitude),"lon":-9}}
            """.utf8))
        }
        let correct = try detail(5103)
        let wrong = try detail(91)
        let invalid = try detail(5103, latitude: 120)
        precondition(tower?.matches(correct) == true)
        precondition(tower?.matches(wrong) == false && tower?.matches(invalid) == false)
        print("Comunidade OK · ligação à torre, registos sem torre, ID incorreto e coordenadas inválidas")

        let destination = CLLocationCoordinate2D(latitude: 38.736921, longitude: -9.142702)
        func checkLink(_ app: SiteDirections, host: String, path: String, query: [String: String]) {
            guard case .link(let link) = app.destination(for: destination),
                  let parts = URLComponents(url: link, resolvingAgainstBaseURL: false) else {
                preconditionFailure("Falta a ligação do itinerário.")
            }
            precondition(parts.scheme == "https" && parts.host == host && parts.path == path)
            let items = parts.queryItems ?? []
            precondition(items.count == query.count)
            for item in items { precondition(query[item.name] == item.value) }
        }
        checkLink(.waze, host: "waze.com", path: "/ul", query: ["ll": "38.736921,-9.142702", "navigate": "yes"])
        checkLink(.google, host: "www.google.com", path: "/maps/dir/",
                  query: ["api": "1", "destination": "38.736921,-9.142702", "travelmode": "driving"])
        guard case .mapItem(let point) = SiteDirections.apple.destination(for: destination) else {
            preconditionFailure("Falta o destino do Apple Maps.")
        }
        precondition(point.latitude == destination.latitude && point.longitude == destination.longitude)
        for app in SiteDirections.allCases {
            precondition(app.destination(for: invalid.site.coordinate) == nil)
            precondition(app.destination(for: .init(latitude: .nan, longitude: -9)) == nil)
        }
        print("Itinerários OK · Waze, Google Maps e Apple Maps usam a posição da antena")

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
