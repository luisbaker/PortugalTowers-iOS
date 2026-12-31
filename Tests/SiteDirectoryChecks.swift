// swiftc WidgetShared/OfflineCell.swift -default-isolation MainActor PortugalTowers/{API/{Models,APIConfig},Theme/Operator,Data/SiteDirectory}.swift Tests/SiteDirectoryChecks.swift -o /tmp/pt-directory && /tmp/pt-directory
#if os(macOS)
import Foundation
import SwiftUI
import Synchronization

nonisolated extension Color {
    init(hex: UInt32) { self = .clear }
}

/// Simula o endpoint público. Nenhum pedido sai deste processo.
private nonisolated final class DirectoryProtocol: URLProtocol, @unchecked Sendable {
    static let requests = Mutex(0)
    static let initial = Data("4G;268;03;41;30;1234;59;38.001;-9;Porto;1500;90;1800".utf8)
    static let updated = Data("5G;268;06;163335698;58520;XXX;798;38.77;-9.35;Sintra;648480;5343;3500".utf8)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let n = Self.requests.withLock { $0 += 1; return $0 }
        precondition(request.url?.path == "/database/268.pto")
        precondition(request.value(forHTTPHeaderField: "Cache-Control") == "no-cache")
        let tag = request.value(forHTTPHeaderField: "If-None-Match")
        let modified = request.value(forHTTPHeaderField: "If-Modified-Since")
        let stamp = "Mon, 28 Dec 2026 12:00:00 GMT"
        let response: (Int, [String: String], Data)
        switch n {
        case 1:
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        case 2:
            response = (200, [:], Self.updated)
        case 3:
            response = (200, ["ETag": "\"v2\"", "Last-Modified": stamp], Self.updated)
        case 4:
            precondition(tag == "\"v2\"" && modified == stamp)
            response = (304, [:], Data())
        case 5:
            precondition(tag == nil && modified == nil, "A atualização manual deve ignorar os validadores.")
            response = (200, [:], Self.initial)
        case 6:
            response = (200, [:], Data("<html>Erro</html>".utf8))
        case 7:
            response = (503, [:], Self.updated)
        default:
            preconditionFailure("Pedido duplicado")
        }
        let http = HTTPURLResponse(url: request.url!, statusCode: response.0,
                                   httpVersion: nil, headerFields: response.1)!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: response.2)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main
struct SiteDirectoryChecks {
    private static func checkCellIdentity() throws {
        // Torre 5103. A API publica 905217, 905220, 905223 para os CI 1, 4 e 7.
        let rows = """
        4G;268;01;1;8;3536;261;38;-9;;6300;5103;800
        4G;268;01;4;8;3536;261;38;-9;;1300;5103;1800
        4G;268;01;7;8;3536;417;38;-9;;2950;5103;2600
        4G;268;03;1;8;3536;261;38;-9;;6300;5103;800
        5G;268;01;3607953410;58140;XXX;343;38;-9;;154570;4533;700
        4G;268;01;905217;8;3536;261;38;-9;;6300;5103;800
        4G;268;01;-1;8;3536;261;38;-9;;6300;123;800
        4G;268;01;1;8;1048576;261;38;-9;;6300;124;800
        5G;268;01;68719476736;8;XXX;261;38;-9;;6300;125;800
        """
        let catalog = PtoParser.parse(Data(rows.utf8))
        precondition(catalog.count == 2)
        let site = catalog[5103]!.cells
        precondition(site.prefix(3).map(\.cid) == [905217, 905220, 905223])
        precondition(site.prefix(3).compactMap(\.localCellId) == [1, 4, 7])
        let api = try JSONDecoder().decode(SiteCell.self, from: Data("""
        {"id":16359,"enb_gnb_id":905217,"enb":3536,"technology":"4G","mcc":268,"mnc":1}
        """.utf8))
        let merged = SiteCell.merged(online: [api], offline: site)
        precondition(merged.count == 4 && merged.first?.id == 16359)
        precondition(merged.filter { $0.cid == 905217 }.count == 2)
        let nr = catalog[4533]!.cells[0]
        precondition(nr.cid == 3607953410 && nr.enb == nil && nr.localCellId == nil)
        for shift in 4...14 {
            let cid = (12345 << shift) + 13
            precondition(CellIdentity.localCellId(cid: cid, enb: 12345, technology: "5G") == 13)
        }
        precondition(CellIdentity.localCellId(cid: 2916525, enb: 11392, technology: "4G") == 173)
        precondition(CellIdentity.localCellId(cid: 3607953410, enb: 220212, technology: "5G") == 2)
        precondition(CellIdentity.localCellId(cid: 3607953410, enb: 111, technology: "5G") == nil)
    }

    static func main() async throws {
        try checkCellIdentity()
        precondition(AddressFormatter.tidy("[RAN VDF] R DA PRAIA") == "[RAN VDF] Rua da Praia")
        precondition(AddressFormatter.tidy("[ran Nos] Rua de Cima") == "[RAN NOS] Rua de Cima")
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try DirectoryProtocol.initial.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DirectoryProtocol.self]
        let directory = SiteDirectory(cacheURL: url, session: URLSession(configuration: config))
        func openApp() async {
            directory.load()
            directory.load()
            precondition(directory.isRefreshing)
            while directory.isRefreshing { await Task.yield() }
        }
        await openApp()
        precondition(directory.isReady && directory.address(for: 90) == "Porto")
        precondition(directory.refreshError != nil && directory.checkedAt == nil)
        await openApp()
        precondition(directory.info[90] == nil && directory.address(for: 5343) == "Sintra")
        precondition(directory.mappedPerOperator == [.meo: 1])
        precondition(directory.refreshError == nil && directory.checkedAt != nil)
        let changed = directory.updatedAt
        await openApp()
        await openApp()
        precondition(directory.updatedAt == changed && directory.refreshError == nil)
        await directory.refresh()
        precondition(directory.address(for: 90) == "Porto" && directory.mappedPerOperator == [.nos: 1])
        for _ in 1...2 {
            await openApp()
            let disk = try Data(contentsOf: url)
            precondition(directory.refreshError != nil && disk == DirectoryProtocol.initial)
            precondition(directory.address(for: 90) == "Porto" && directory.siteCount == 1)
        }
        precondition(DirectoryProtocol.requests.withLock { $0 } == 7)
        if let file = CommandLine.arguments.dropFirst().first {
            let sites = PtoParser.parse(try Data(contentsOf: URL(fileURLWithPath: file)))
            precondition(!sites.isEmpty)
            print("Base real · \(sites.count) torres e \(sites.values.reduce(0) { $0 + $1.cellCount }) células")
            for path in CommandLine.arguments.dropFirst(2) {
                let detail = try JSONDecoder().decode(SiteDetail.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
                let offline = sites[detail.site.id]!.cells
                let combined = SiteCell.merged(online: detail.cells, offline: offline)
                precondition(Set(offline.map(\.key)) == Set(detail.cells.map(\.key)))
                precondition(combined.count == detail.cells.count)
                print("Torre \(detail.site.id) · \(detail.cells.count) API + \(offline.count) offline → \(combined.count) distintas")
            }
        }
        print("Base offline OK · arranque, regresso, deduplicação, resposta igual, 304, manual, offline, HTML e 503")
    }
}
#endif
