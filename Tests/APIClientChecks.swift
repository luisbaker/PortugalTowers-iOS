#if os(macOS)
import Foundation
import SwiftUI
import Synchronization

nonisolated extension Color {
    init(hex: UInt32) { self = .clear }
}

@main
struct APIClientChecks {
    private static func checkCoverage() throws {
        let hull = #"{"type":"Polygon","coordinates":[[[-8.781,37.723],[-8.788,37.724],[-8.79,37.726],[-8.792,37.728],[-8.792,37.73],[-8.78196,37.728398],[-8.78,37.726],[-8.78,37.723],[-8.781,37.723]]]}"#
        let nos = #"{"cid":56548525,"enb":220892,"sector":173,"pci":209,"technology":"4G","band":"3","site_id":5357,"site_lat":37.7283978,"site_lon":-8.78196,"n":1658,"hull":\#(hull)}"#
        let nr = #"{"cid":3607953410,"enb":220212,"technology":"5G NSA","site_id":5357,"n":15,"hull":\#(hull)}"#
        func decode(_ lines: [String]) throws -> [CoverageCell] {
            let json = #"{"cells":[\#(lines.joined(separator: ","))]}"#
            let response = try JSONDecoder().decode(CoverageResponse.self, from: Data(json.utf8))
            return response.cells(siteID: 5357, op: .nos)
        }
        // As linhas inválidas vêm primeiro para verificar a ordem de validação e de deduplicação.
        let invalid = [
            "null", "{}", nos.replacingOccurrences(of: hull, with: "null"),
            nos.replacingOccurrences(of: "5357", with: "5424"),
            nos.replacingOccurrences(of: "220892", with: "220893"),
            nos.replacingOccurrences(of: "173", with: "2"),
            nos.replacingOccurrences(of: "209", with: "504"),
            nos.replacingOccurrences(of: "1658", with: "0"),
            nos.replacingOccurrences(of: "4G", with: "UMTS"),
            nos.replacingOccurrences(of: "Polygon", with: "LineString"),
            nos.replacingOccurrences(of: "37.724", with: "91"),
            nos.replacingOccurrences(of: "-8.788", with: "-181"),
            nos.replacingOccurrences(of: "[-8.788,37.724]", with: "[]"),
            nos.replacingOccurrences(of: ",[-8.781,37.723]", with: ""),
            nos.replacingOccurrences(of: hull, with: #"{"type":"Polygon","coordinates":[[[0,0],[1,1],[2,2],[0,0]]]}"#),
            nr.replacingOccurrences(of: "220212", with: "111")
        ] + [#""mcc":214"#, #""mnc":1"#, #""operator":"MEO""#].map { "{\($0),\(nos.dropFirst())" }
        let rejected = try decode(invalid)
        precondition(rejected.isEmpty)
        let rows = try decode(invalid + [nos, nr, nos])
        precondition(rows.count == 2 && rows[0].id != rows[1].id)
        let first = rows[0]
        precondition(first.op == .nos && first.siteID == 5357 && first.technology == "4G")
        precondition(first.enb == 220892 && first.cid == 56548525 && first.localID == 173)
        precondition(first.pci == 209 && first.count == 1658 && first.outline.count == 9)
        precondition(first.outline[0].latitude == 37.723 && first.outline[0].longitude == -8.781)
        precondition(rows[1].technology == "5G" && rows[1].pci == nil && rows[1].localID == nil)
        let response = try JSONDecoder().decode(CoverageResponse.self, from: Data(#"{"operator":"NOS","cells":[\#(nos)]}"#.utf8))
        precondition(response.cells(siteID: 5357, op: .meo).isEmpty)
        precondition(response.cells(siteID: 5357, op: .nos).first?.id == first.id)
        print("OK — Milfontes, polígonos GeoJSON, identificação LTE e NR e rejeição de linhas inválidas")
    }

    static func main() async throws {
        try checkCoverage()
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
