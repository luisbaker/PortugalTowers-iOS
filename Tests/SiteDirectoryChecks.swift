// swiftc -default-isolation MainActor PortugalTowers/{API/{Models,APIConfig},Theme/Operator,Data/SiteDirectory}.swift Tests/SiteDirectoryChecks.swift -o /tmp/pt-directory && /tmp/pt-directory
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
    static func main() async throws {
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
        }
        print("Base offline OK · arranque, regresso, deduplicação, resposta igual, 304, manual, offline, HTML e 503")
    }
}
#endif
