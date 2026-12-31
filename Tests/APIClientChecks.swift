#if os(macOS)
import Foundation
import SwiftUI
import Synchronization

nonisolated extension Color {
    init(hex: UInt32) { self = .clear }
}

@main
struct APIClientChecks {
    static func main() async throws {
        let client = APIClient()
        let sample = SpeedTestSubmission(technology: "4G", mcc: 268, mnc: 3, downloadMbps: 100,
            uploadMbps: 20, lat: 38.71, lon: -9.14, deviceModel: "Teste", appVersion: "0", nickname: nil)

        // Sem tráfego. Uma falha ao interpretar um 2xx não deve reenviar o POST.
        let calls = Mutex(0)
        do {
            _ = try await client.submitSpeedTest(sample) { request in
                precondition(request.httpMethod == "POST")
                calls.withLock { $0 += 1 }
                return .init(status: 201, headers: [:], body: Data("{}".utf8), usedCellular: true)
            }
            preconditionFailure("Resposta sem ID")
        } catch APIError.decoding {}
        precondition(calls.withLock { $0 } == 1)

        let result = try await client.submitSpeedTest(sample) { _ in
            .init(status: 200, headers: [:], body: Data(#"{"id":7,"ranked":false}"#.utf8), usedCellular: true)
        }
        precondition(result.id == 7 && result.ranked == false)
        let chunked = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
        let valid = try CellularHTTP.parse(Data((chunked + "2\r\n{}\r\n0\r\n\r\n").utf8))
        precondition(valid.body == Data("{}".utf8))
        for value in ["HTTP/1.1 200 OK\r\nContent-Length: 8\r\n\r\n{}",
                      chunked + "2\r\n{}", chunked + "2\r\n{}\r\n", chunked + "2\r\n{}\r\n0\r\n"] {
            do {
                _ = try CellularHTTP.parse(Data(value.utf8))
                preconditionFailure("Uma resposta incompleta não é válida")
            } catch CellularHTTPError.malformedResponse {}
        }
        print("OK — sem reenvio após 2xx, resposta válida e respostas interrompidas")

        // Apenas leituras públicas da app, ativadas explicitamente.
        if CommandLine.arguments.contains("--live") {
            let stats = try await client.stats()
            let ranking = try await client.operatorRanking()
            let regions = try await client.regionRanking()
            let tests = try await client.topSpeedTests(hours: 168, limit: 50)
            let people = try await client.topContributors()
            let cells = try await client.recentCells()
            let photos = try await client.photos(siteID: 5103)
            let box = BoundingBox(west: -9.15, south: 38.71, east: -9.13, north: 38.72)
            let sites = try await client.sites(in: box)
            let sectors = try await client.sectors(in: box)
            print("Dados públicos · \(stats.totalSites) torres, \(ranking.ranking.count) operadores, \(regions.regions.count) regiões, \(tests.count) testes, \(people.count) contribuidores, \(cells.count) células, \(photos.count) fotografias na torre 5103. Lisboa · \(sites.count) torres e \(sectors.count) setores na área de teste.")
        }
    }
}
#endif
