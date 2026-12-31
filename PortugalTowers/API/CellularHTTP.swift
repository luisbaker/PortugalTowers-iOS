import Foundation
import Network
import os

/// Pedidos HTTPS que saem **obrigatoriamente pela rede móvel**, mesmo com o iPhone ligado ao Wi-Fi.
///
/// O URLSession não deixa escolher a interface (só proibir a rede móvel), por isso isto usa o
/// Network.framework diretamente: `NWParameters.requiredInterfaceType = .cellular` sobre TLS, e um
/// pedido HTTP/1.1 escrito à mão. É o que permite ao servidor identificar o operador pelo IP de
/// origem (o IP de saída da rede móvel pertence ao operador; o do Wi-Fi pertence a quem dá a internet
/// lá de casa). Os pedidos são pequenos (JSON), por isso a simplicidade chega.
///
/// Sem rede móvel disponível (dados móveis desligados, sem cobertura, Simulador) falha logo com
/// `CellularHTTPError.cellularUnavailable` em vez de esperar.
nonisolated enum CellularHTTP {
    struct Response: Sendable {
        let status: Int
        let headers: [String: String]
        let body: Data
        /// Confirmação, dada pelo sistema, de que a ligação usou mesmo a interface celular.
        let usedCellular: Bool
    }

    private static let log = Logger(subsystem: "com.bakertelekom.portugaltowers", category: "CellularHTTP")

    static func send(_ request: URLRequest, timeout: Duration = .seconds(15)) async throws -> Response {
        guard let url = request.url, url.scheme == "https", let host = url.host() else {
            throw CellularHTTPError.badRequest
        }
        let port = NWEndpoint.Port(rawValue: UInt16(url.port ?? 443)) ?? .https
        let parameters = NWParameters(tls: NWProtocolTLS.Options(), tcp: NWProtocolTCP.Options())
        var forceCellular = true
        #if DEBUG
        // Só para testar o HTTP no Simulador (que não tem rede móvel): -cellularHTTPAnyInterface YES
        if UserDefaults.standard.bool(forKey: "cellularHTTPAnyInterface") { forceCellular = false }
        #endif
        if forceCellular {
            parameters.requiredInterfaceType = .cellular
            parameters.prohibitedInterfaceTypes = [.wifi, .wiredEthernet]
        }

        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: parameters)
        return try await withThrowingTaskGroup(of: Response.self) { group in
            group.addTask {
                try Task.checkCancellation()
                try await ready(connection)
                let usedCellular = connection.currentPath?.usesInterfaceType(.cellular) ?? false
                let outgoing = serialize(request, host: host)
                var raw = Data()
                #if os(iOS) && !PT_WIDGET
                let started = Date()
                #endif
                try await write(outgoing, on: connection)
                #if os(iOS) && !PT_WIDGET
                // Inclui os bytes já recebidos mesmo se a leitura ou a análise falhar.
                defer {
                    if usedCellular {
                        MobileTraffic.record(bytes: Int64(outgoing.count) + Int64(raw.count),
                                             started: started, ended: Date())
                    }
                }
                #endif
                try await readToEnd(connection, into: &raw)
                var response = try parse(raw)
                response = Response(status: response.status, headers: response.headers,
                                    body: response.body, usedCellular: usedCellular)
                return response
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw CellularHTTPError.timedOut
            }
            // O grupo espera que todas as tarefas terminem. O cancelamento da tarefa, por si
            // só, não acorda uma continuação à espera do Network.framework.
            defer {
                group.cancelAll()
                connection.cancel()
            }
            guard let first = try await group.next() else { throw CellularHTTPError.timedOut }
            return first
        }
    }

    // MARK: Ligação

    private static func ready(_ connection: NWConnection) async throws {
        let once = OSAllocatedUnfairLock(initialState: false)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            @Sendable func finish(_ result: Result<Void, Error>) {
                let first = once.withLock { done -> Bool in
                    defer { done = true }
                    return !done
                }
                if first { continuation.resume(with: result) }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(.success(()))
                // .waiting = não há caminho que cumpra os requisitos (sem rede móvel). Não vale a pena esperar.
                case .waiting(let error):
                    log.notice("sem rede móvel: \(error.localizedDescription, privacy: .public)")
                    finish(.failure(CellularHTTPError.cellularUnavailable))
                case .failed(let error): finish(.failure(error))
                case .cancelled: finish(.failure(CancellationError()))
                default: break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
        }
    }

    private static func write(_ data: Data, on connection: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    /// Lê até o servidor fechar a ligação (o pedido vai com `Connection: close`).
    private static func readToEnd(_ connection: NWConnection, into buffer: inout Data, limit: Int = 1 << 20) async throws {
        while true {
            let (chunk, isComplete): (Data?, Bool) = try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, complete, error in
                    if let error { continuation.resume(throwing: error) } else { continuation.resume(returning: (data, complete)) }
                }
            }
            if let chunk { buffer.append(chunk) }
            if buffer.count > limit { throw CellularHTTPError.malformedResponse }
            if isComplete { return }
        }
    }

    // MARK: HTTP/1.1

    static func serialize(_ request: URLRequest, host: String) -> Data {
        let url = request.url!
        var target = url.path(percentEncoded: true)
        if target.isEmpty { target = "/" }
        if let query = url.query(percentEncoded: true) { target += "?\(query)" }
        let method = request.httpMethod ?? "GET"
        let body = request.httpBody ?? Data()

        var lines = ["\(method) \(target) HTTP/1.1", "Host: \(host)", "Connection: close",
                     "User-Agent: PortugalTowers-iOS/\(APIConfig.appVersion)", "Accept-Encoding: identity"]
        for (name, value) in request.allHTTPHeaderFields ?? [:]
        where !["host", "connection", "content-length", "accept-encoding"].contains(name.lowercased()) {
            lines.append("\(name): \(value)")
        }
        if !body.isEmpty || method == "POST" || method == "PUT" { lines.append("Content-Length: \(body.count)") }
        var data = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        data.append(body)
        return data
    }

    static func parse(_ raw: Data) throws -> Response {
        guard let split = raw.firstRange(of: Data("\r\n\r\n".utf8)),
              let head = String(data: raw[..<split.lowerBound], encoding: .utf8) else {
            throw CellularHTTPError.malformedResponse
        }
        var lines = head.components(separatedBy: "\r\n")
        let statusParts = lines.removeFirst().split(separator: " ")
        guard statusParts.count >= 2, let status = Int(statusParts[1]) else { throw CellularHTTPError.malformedResponse }

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        var body = Data(raw[split.upperBound...])
        if headers["transfer-encoding"]?.lowercased().contains("chunked") == true {
            body = try dechunk(body)
        } else if let value = headers["content-length"] {
            guard let length = Int(value), length >= 0, body.count >= length else {
                throw CellularHTTPError.malformedResponse
            }
            if body.count > length { body = body.prefix(length) }
        }
        return Response(status: status, headers: headers, body: body, usedCellular: false)
    }

    static func dechunk(_ data: Data) throws -> Data {
        var output = Data()
        var index = data.startIndex
        let crlf = Data("\r\n".utf8)
        while index < data.endIndex {
            guard let lineEnd = data[index...].firstRange(of: crlf),
                  let sizeLine = String(data: data[index..<lineEnd.lowerBound], encoding: .ascii),
                  let size = Int(sizeLine.split(separator: ";", omittingEmptySubsequences: false).first?.trimmingCharacters(in: .whitespaces) ?? "", radix: 16),
                  size >= 0
            else { throw CellularHTTPError.malformedResponse }
            let start = lineEnd.upperBound
            if size == 0 {
                let trailers = data[start...]
                guard trailers.starts(with: crlf) || trailers.firstRange(of: Data("\r\n\r\n".utf8)) != nil else {
                    throw CellularHTTPError.malformedResponse
                }
                return output
            }
            guard size <= data.distance(from: start, to: data.endIndex) - 2 else { throw CellularHTTPError.malformedResponse }
            let end = start + size
            guard data[end...].starts(with: crlf) else { throw CellularHTTPError.malformedResponse }
            output.append(data[start..<end])
            index = end + 2
        }
        throw CellularHTTPError.malformedResponse
    }
}

nonisolated enum CellularHTTPError: LocalizedError, Equatable {
    case cellularUnavailable, timedOut, malformedResponse, badRequest

    var errorDescription: String? {
        switch self {
        case .cellularUnavailable: String(localized: "Os dados móveis não estão disponíveis.")
        case .timedOut: String(localized: "A rede móvel demorou demasiado a responder.")
        case .malformedResponse: String(localized: "Resposta inesperada do servidor.")
        case .badRequest: String(localized: "Pedido inválido.")
        }
    }
}
