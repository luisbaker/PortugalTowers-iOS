import Foundation
import CoreLocation
import MapKit

nonisolated enum APIError: LocalizedError {
    case http(Int, String?)
    case decoding

    var errorDescription: String? {
        switch self {
        case .http(429, _): String(localized: "Demasiados pedidos. Tenta novamente daqui a pouco.")
        case .http(let code, let message): message ?? String(localized: "O servidor respondeu com erro \(code).")
        case .decoding: String(localized: "Resposta inesperada do servidor.")
        }
    }
}

/// Leituras públicas, envio de fotografias e resultados dos testes em dados móveis.
nonisolated struct APIClient: Sendable {
    static let shared = APIClient()

    var baseURL: URL = APIConfig.baseURL
    var session: URLSession = .shared
    private var metricsDelegate: URLSessionTaskDelegate? {
        #if os(iOS) && !PT_WIDGET
        MobileTaskMetrics.shared
        #else
        nil
        #endif
    }

    // MARK: Leituras

    /// `GET /api/sites` restrito à área visível — o servidor limita a 20 000 resultados.
    func sites(in region: BoundingBox, operators: [Operator] = [], technologies: [String] = []) async throws -> [Site] {
        var items = [URLQueryItem(name: "bbox", value: region.queryValue)]
        if !operators.isEmpty { items.append(.init(name: "operators", value: operators.map(\.rawValue).joined(separator: ","))) }
        if !technologies.isEmpty { items.append(.init(name: "technologies", value: technologies.joined(separator: ","))) }
        let response: SitesResponse = try await get("/api/sites", query: items)
        return response.sites
    }

    /// `GET /api/setores` na área: as faces 4G com azimute calculado.
    func sectors(in region: BoundingBox) async throws -> [Sector] {
        let response: SectorsResponse = try await get("/api/setores", query: [.init(name: "bbox", value: region.queryValue)])
        return response.setores
    }

    /// Contornos das medições de cada célula de um operador nesta torre.
    @concurrent func coverage(siteID: Int, op: Operator) async throws -> [CoverageCell] {
        guard siteID > 0 else { return [] }
        let response: CoverageResponse = try await get("/api/coverage/cells", query: [
            .init(name: "operator", value: op.rawValue), .init(name: "site", value: String(siteID))
        ])
        try Task.checkCancellation()
        return response.cells(siteID: siteID, op: op)
    }

    func site(id: Int) async throws -> SiteDetail {
        try await get("/api/sites/\(id)")
    }

    func photos(siteID: Int) async throws -> [CommunityPhoto] {
        let response: PhotosResponse = try await get("/api/sites/\(siteID)/photos")
        return response.photos
    }

    func recentPhotos() async throws -> [CommunityPhoto] {
        let response: PhotosResponse = try await get("/api/photos/recent")
        return response.photos
    }

    /// O chamador apaga o ficheiro temporário depois de ler a miniatura.
    func downloadPhoto(at url: URL) async throws -> URL {
        guard url.scheme?.lowercased() == "https" else { throw URLError(.badURL) }
        let (file, response) = try await session.download(for: URLRequest(url: url), delegate: metricsDelegate)
        do {
            try Task.checkCancellation()
            try check(response, data: Data())
            return file
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    func stats() async throws -> NetworkStats {
        try await get("/api/stats")
    }

    func topContributors(days: Int = 30, limit: Int = 50) async throws -> [Contributor] {
        let response: ContributorsResponse = try await get("/api/measurements/top-contributors",
                                                           query: [.init(name: "days", value: "\(days)"), .init(name: "limit", value: "\(limit)")])
        return response.ranking
    }

    func topSpeedTests(hours: Int = 720, limit: Int = 50) async throws -> [CommunitySpeedTest] {
        let response: SpeedTestsResponse = try await get("/api/speedtests/top",
                                                         query: [.init(name: "hours", value: "\(hours)"), .init(name: "limit", value: "\(limit)")])
        return response.results
    }

    /// Sem região: ranking nacional. Com região (nome NUTS 3, como em `/api/ranking/regions`): os quatro
    /// operadores nessa região — devolve nil se o servidor não a reconhecer ou ainda não suportar `?region=`.
    func operatorRanking() async throws -> OperatorRankingResponse {
        try await get("/api/ranking/operators")
    }

    func operatorRanking(region: String) async throws -> OperatorRankingResponse? {
        let response: OperatorRankingResponse = try await get("/api/ranking/operators", query: [.init(name: "region", value: region)])
        return response.region == region ? response : nil
    }

    func regionRanking() async throws -> RegionRankingResponse {
        try await get("/api/ranking/regions")
    }

    func recentCells(limit: Int = 100) async throws -> [RecentCell] {
        let response: RecentCellsResponse = try await get("/api/cells", query: [.init(name: "limit", value: "\(limit)")])
        return response.cells
    }

    // MARK: Escritas

    /// `POST /api/sites/{id}/photos` (multipart, sem assinatura). Fica pendente até um admin aprovar.
    @concurrent func uploadPhoto(siteID: Int, jpeg: Data, nickname: String?) async throws {
        try Task.checkCancellation()
        let boundary = "PT-\(UUID().uuidString)"
        var request = URLRequest(url: baseURL.appending(path: "/api/sites/\(siteID)/photos"))
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        func append(_ string: String) { body.append(Data(string.utf8)) }
        if let nickname, !nickname.isEmpty {
            append("--\(boundary)\r\nContent-Disposition: form-data; name=\"nickname\"\r\n\r\n\(nickname.prefix(40))\r\n")
        }
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"photo\"; filename=\"antena.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n")
        body.append(jpeg)
        append("\r\n--\(boundary)--\r\n")

        let (data, response) = try await session.upload(for: request, from: body, delegate: metricsDelegate)
        try check(response, data: data)
    }

    /// Pergunta ao servidor que operador é dono do IP de saída **da rede móvel**. O pedido é forçado
    /// pela interface celular, mesmo com Wi-Fi ligado; sem dados móveis falha com
    /// `CellularHTTPError.cellularUnavailable`. Um 404 quer dizer que o servidor ainda não tem o endpoint.
    func whoamiOverCellular() async throws -> NetworkIdentity {
        var request = URLRequest(url: baseURL.appending(path: "/api/whoami"))
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let response = try await CellularHTTP.send(request)
        guard (200..<300).contains(response.status) else {
            let message = (try? JSONSerialization.jsonObject(with: response.body) as? [String: Any])?["error"] as? String
            throw APIError.http(response.status, message)
        }
        guard response.usedCellular else { throw CellularHTTPError.cellularUnavailable }
        do {
            return try JSONDecoder().decode(NetworkIdentity.self, from: response.body)
        } catch {
            throw APIError.decoding
        }
    }

    /// Envia um resultado do teste, assinado, **pela rede móvel** — o servidor decide o operador
    /// pelo IP de origem. Tenta outra vez em 429/5xx/falha de rede (logo a seguir a um teste é
    /// quando o rádio tem mais dificuldade em levar um pedido), como o Android.
    func submitSpeedTest(_ submission: SpeedTestSubmission,
                         send: @Sendable (URLRequest) async throws -> CellularHTTP.Response = { try await CellularHTTP.send($0) })
        async throws -> SpeedTestSubmitResponse {
        let body = try JSONEncoder().encode(submission)
        var lastError: Error = APIError.decoding
        for delay in [0, 2, 5] {
            try Task.checkCancellation()
            if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
            var request = URLRequest(url: baseURL.appending(path: "/api/speedtests"))
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            RequestSigner.sign(&request)   // assinado de novo em cada tentativa: o timestamp vale 5 min
            do {
                let response = try await send(request)
                switch response.status {
                case 200..<300:
                    // O servidor já aceitou o POST. Uma resposta inesperada não
                    // justifica repetir a escrita do mesmo teste.
                    do { return try JSONDecoder().decode(SpeedTestSubmitResponse.self, from: response.body) }
                    catch { throw APIError.decoding }
                case 429, 500...:
                    lastError = APIError.http(response.status, nil)
                default:
                    let message = (try? JSONSerialization.jsonObject(with: response.body) as? [String: Any])?["error"] as? String
                    throw APIError.http(response.status, message)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as CellularHTTPError where error == .cellularUnavailable || error == .malformedResponse {
                throw error
            } catch let error as APIError {
                throw error
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    // MARK: Infraestrutura

    // O pedido nacional pode trazer milhares de antenas. A descodificação
    // não deve ocupar a interface nem começar se o mapa já mudou de zona.
    @concurrent private func get<T: Decodable & Sendable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        try Task.checkCancellation()
        var url = baseURL.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request, delegate: metricsDelegate)
        try Task.checkCancellation()
        try check(response, data: data)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.decoding
        }
    }

    private func check(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw APIError.decoding }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw APIError.http(http.statusCode, message)
        }
    }
}

/// minLon,minLat,maxLon,maxLat — a ordem que `bbox` espera.
nonisolated struct BoundingBox: Hashable, Sendable {
    var west: Double, south: Double, east: Double, north: Double

    var queryValue: String {
        [west, south, east, north].map { String(format: "%.5f", $0) }.joined(separator: ",")
    }

    init(west: Double, south: Double, east: Double, north: Double) {
        self.west = west; self.south = south; self.east = east; self.north = north
    }

    /// A região visível cabe toda dentro desta caixa?
    func contains(_ region: MKCoordinateRegion) -> Bool {
        region.center.longitude - region.span.longitudeDelta / 2 >= west
            && region.center.longitude + region.span.longitudeDelta / 2 <= east
            && region.center.latitude - region.span.latitudeDelta / 2 >= south
            && region.center.latitude + region.span.latitudeDelta / 2 <= north
    }

    /// Caixa à volta de um ponto, com `radius` metros para cada lado.
    init(center: CLLocationCoordinate2D, radius: CLLocationDistance) {
        let dLat = radius / 111_320
        let dLon = radius / (111_320 * max(cos(center.latitude * .pi / 180), 0.01))
        self.init(west: center.longitude - dLon, south: center.latitude - dLat,
                  east: center.longitude + dLon, north: center.latitude + dLat)
    }
}
