import Foundation
import Network
import os

/// Um servidor de teste com o protocolo HTTP da Ookla, de um operador português.
nonisolated struct SpeedTestServer: Hashable, Sendable {
    enum Region: String, Sendable {
        case north = "Norte"
        case centre = "Centro"
        case lisbon = "Lisboa"
        case setubal = "Península de Setúbal"
        case algarve = "Algarve"
        case madeira = "Madeira"
        case azores = "Açores"
    }

    let operatorName: String
    let city: String
    let region: Region?
    let host: String
    let downloadURL: URL
    let uploadURL: URL
    var pingURL: URL { downloadURL }

    var label: String { "\(operatorName) - \(city)" }

    init(_ operatorName: String, _ city: String, region: Region, host: String, downloadSize: Int = 25_000_000) {
        self.operatorName = operatorName
        self.city = city
        self.region = region
        self.host = host
        downloadURL = URL(string: "https://\(host):8080/download?size=\(downloadSize)")!
        uploadURL = URL(string: "https://\(host):8080/upload")!
    }

    /// Servidor escrito à mão (o "URL manual" do Android). Aceita só o nome (`speedtest.meo.pt`,
    /// assume https e a porta 8080 da Ookla), `nome:porta` ou um URL completo; o caminho, se houver,
    /// é ignorado e usam-se o `/download` e o `/upload` do protocolo Ookla.
    init?(custom text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let parsed = URLComponents(string: withScheme), let host = parsed.host, !host.isEmpty,
              parsed.user == nil, parsed.password == nil, (1...65535).contains(parsed.port ?? 8080),
              let scheme = parsed.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        var base = URLComponents()
        base.scheme = scheme
        base.host = host
        base.port = parsed.port ?? (trimmed.contains("://") ? nil : 8080)
        base.path = "/download"
        base.queryItems = [URLQueryItem(name: "size", value: "25000000")]
        guard let download = base.url else { return nil }
        base.path = "/upload"
        base.queryItems = nil
        guard let upload = base.url else { return nil }
        operatorName = String(localized: "Manual", comment: "Servidor de teste escrito à mão")
        city = host
        region = nil
        self.host = host
        downloadURL = download
        uploadURL = upload
    }
}

/// Os servidores portugueses da lista oficial da Ookla (speedtest.net, dezembro de 2026), mais o
/// Palmela 2 da NOWO, que funciona mas não aparece na pesquisa. O NOS Ponta Delgada saiu: já não está
/// na lista e recusa ligações. O GitHub Actions testa-os todos os dias (`verificar_servidores.py`).
nonisolated enum SpeedTestServers {
    /// Servidor de referência: é sempre o primeiro a tentar (como no Android).
    static let preferred = SpeedTestServer("LigaT Telecom", "Lisboa", region: .lisbon, host: "speedtest-ls1.ligat.cloud")

    /// Fora de `meo.pt`, `digi.pt` e afins, o nome tem de ser o `.prod.hosts.ooklaserver.net`: no
    /// nome curto o certificado não corresponde e todas as transferências HTTPS falham, embora o
    /// ping TCP que os ordena funcione (a mesma nota do Android).
    static let all: [SpeedTestServer] = [
        preferred,
        SpeedTestServer("NOS", "Porto", region: .north, host: "porto.speedtest.net.zon.pt.prod.hosts.ooklaserver.net"),
        SpeedTestServer("Final Space", "Porto", region: .north, host: "speedtest.finalspace.pt.prod.hosts.ooklaserver.net"),
        SpeedTestServer("Vodafone", "Porto", region: .north, host: "speedtest-boav.vodafone.pt.prod.hosts.ooklaserver.net"),
        SpeedTestServer("Vodafone", "Lisboa", region: .lisbon, host: "speedtest-alfr.vodafone.pt.prod.hosts.ooklaserver.net"),
        SpeedTestServer("MEO", "Vila Nova de Gaia", region: .north, host: "speedtest-ga1.meo.pt"),
        SpeedTestServer("DIGI", "Lisboa", region: .lisbon, host: "speedtest.digi.pt"),
        SpeedTestServer("NOS", "Lisboa", region: .lisbon, host: "lisboa.speedtest.net.zon.pt.prod.hosts.ooklaserver.net"),
        SpeedTestServer("NOS", "Carnaxide", region: .lisbon, host: "test.speedtest.net.zon.pt.prod.hosts.ooklaserver.net"),
        SpeedTestServer("MEO", "Lisboa", region: .lisbon, host: "speedtest-pcs1.meo.pt", downloadSize: 38_872_001),
        SpeedTestServer("MEO", "Oeiras", region: .lisbon, host: "speedtest3-lab.meo.pt"),
        SpeedTestServer("MEO", "Funchal", region: .madeira, host: "speedtest-fx1.meo.pt"),
        SpeedTestServer("MEO", "Ponta Delgada", region: .azores, host: "speedtest-pd1.meo.pt"),
        SpeedTestServer("NOWO", "Palmela 1", region: .setubal, host: "ookla01.nowo.pt.prod.hosts.ooklaserver.net"),
        SpeedTestServer("NOWO", "Palmela 2", region: .setubal, host: "ookla02.nowo.pt.prod.hosts.ooklaserver.net"),
        SpeedTestServer("ONI", "Lisboa", region: .lisbon, host: "speedtest.oni.pt"),
        SpeedTestServer("ONI", "Madeira", region: .madeira, host: "speedmadeira.oni.pt"),
        SpeedTestServer("Lazer", "Almancil", region: .algarve, host: "speed.lazertelecom.com.prod.hosts.ooklaserver.net"),
        SpeedTestServer("Vodafone", "Aveiro", region: .centre, host: "speedtest-avei.vodafone.pt.prod.hosts.ooklaserver.net"),
        SpeedTestServer("Vodafone", "Vila Nova de Gaia", region: .north, host: "speedtest-ranh.vodafone.pt.prod.hosts.ooklaserver.net"),
        SpeedTestServer("NOS", "Madeira", region: .madeira, host: "speedtest.nosmadeira.com"),
        SpeedTestServer("MEO", "Coimbra", region: .centre, host: "speedtest-coi1.meo.pt"),
        SpeedTestServer("MEO", "Portimão", region: .algarve, host: "speedtest-ptm1.meo.pt"),
        SpeedTestServer("CLOUD Telecom", "Lisboa", region: .lisbon, host: "speed.net.cloudtelecom.pt.prod.hosts.ooklaserver.net"),
        SpeedTestServer("Innov4web", "Lisboa", region: .lisbon, host: "speedtest.innov4web.pt.prod.hosts.ooklaserver.net"),
        SpeedTestServer("PTServidor", "Lisboa", region: .lisbon, host: "speedtest.ptservidor.pt.prod.hosts.ooklaserver.net"),
        SpeedTestServer("VTS", "Lisboa", region: .lisbon, host: "speedtest-lis.vts.bf.prod.hosts.ooklaserver.net"),
        SpeedTestServer("Município de Portimão", "Portimão", region: .algarve, host: "ookla.cm-portimao.pt.prod.hosts.ooklaserver.net"),
        SpeedTestServer("Edgoo Networks", "Riba de Ave", region: .north, host: "speedtest.rav1.edgoo.net.prod.hosts.ooklaserver.net"),
        SpeedTestServer("Cloudity", "Vila Nova de Famalicão", region: .north, host: "speedtest.cloudity.net.prod.hosts.ooklaserver.net"),
        SpeedTestServer("OTNETVTEL", "Vila Nova de Paiva", region: .centre, host: "speedtest.netvtel.pt.prod.hosts.ooklaserver.net"),
        // O fdcservers tem certificado próprio no nome curto (não existe o `.prod.hosts.ooklaserver.net`).
        SpeedTestServer("fdcservers", "Lisboa", region: .lisbon, host: "speedtest.lis.fdcservers.net"),
    ]

    /// Só a lista agrupa os servidores por operador. O modo automático mantém a ordem original.
    static let menuServers: [SpeedTestServer] = {
        var groups = Dictionary(grouping: all, by: \.operatorName)
        return all.flatMap { groups.removeValue(forKey: $0.operatorName) ?? [] }
    }()

    /// Valor guardado nas definições quando o utilizador escolhe "URL manual".
    static let manualTag = "manual"

    /// O servidor escolhido: nil = automático; `manualTag` = o URL escrito à mão; senão, o da lista.
    static func chosen(tag: String, manualText: String) -> SpeedTestServer? {
        if tag == manualTag { return SpeedTestServer(custom: manualText) }
        return tag.isEmpty ? nil : all.first { $0.host == tag }
    }

    /// Servidores do operador (ou todos, se não houver nenhum dele), ordenados pela latência
    /// de um handshake TCP — o mesmo critério do cliente da Ookla. Os que não respondem vão para o fim.
    static func ranked(for operatorName: String?) async -> [SpeedTestServer] {
        let candidates = all.filter { $0.operatorName.caseInsensitiveCompare(operatorName ?? "") == .orderedSame }
        let pool = candidates.isEmpty ? all : candidates
        let timed = await withTaskGroup(of: (Int, Double?).self) { group in
            for (index, server) in pool.enumerated() {
                group.addTask { (index, try? await TCPPing.connectMillis(to: server.pingURL, timeout: .milliseconds(1_500))) }
            }
            var results: [(Int, Double?)] = []
            for await result in group { results.append(result) }
            return results
        }
        return timed
            .sorted { ($0.1 ?? .infinity, $0.0) < ($1.1 ?? .infinity, $1.0) }
            .map { pool[$0.0] }
    }
}

/// Configuração de uma tentativa (um servidor principal + extras para espalhar as ligações).
nonisolated struct SpeedTestConfig: Sendable {
    var downloadURL: URL
    var uploadURL: URL
    var pingURL: URL
    var extraDownloadURLs: [URL] = []
    var extraUploadURLs: [URL] = []
    var measurementSeconds: Int = 15
    var uploadStreams: Int = 4
    var downloadStreams: Int = 6

    /// Como o `SpeedTestConfig.forSeconds` do Android: aumenta o `size=` da descarga para uma
    /// resposta durar a janela toda (cada novo pedido custa uma ida e volta sem dados).
    static func forSeconds(_ seconds: Int, server: SpeedTestServer, extras: [SpeedTestServer] = [],
                           uploadStreams: Int = 4) -> SpeedTestConfig {
        SpeedTestConfig(
            downloadURL: sized(server.downloadURL, seconds: seconds),
            uploadURL: server.uploadURL,
            pingURL: server.pingURL,
            extraDownloadURLs: extras.map { sized($0.downloadURL, seconds: seconds) },
            extraUploadURLs: extras.map(\.uploadURL),
            measurementSeconds: seconds,
            uploadStreams: uploadStreams
        )
    }

    private static func sized(_ url: URL, seconds: Int, streams: Int = 6) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let index = components.queryItems?.firstIndex(where: { $0.name == "size" }) else { return url }
        let perStream = Int64(2_500) * 1_000_000 / 8 * Int64(seconds) / Int64(max(streams, 1))
        let size = min(max(perStream, 25_000_000), 200_000_000)
        components.queryItems?[index].value = String(size)
        return components.url ?? url
    }
}

/// Latência por handshake TCP (o método da Ookla): pura ida e volta de rede, sem TLS nem HTTP.
nonisolated enum TCPPing {
    static func connectMillis(to url: URL, timeout: Duration) async throws -> Double {
        try Task.checkCancellation()
        guard let host = url.host(), let number = UInt16(exactly: url.port ?? (url.scheme == "http" ? 80 : 443)),
              number > 0, let port = NWEndpoint.Port(rawValue: number) else {
            throw URLError(.badURL)
        }
        let parameters = NWParameters.tcp
        // Sem fallback lento: queremos o tempo do handshake, não o de tentativas.
        if let tcp = parameters.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            tcp.connectionTimeout = Int(timeout.components.seconds) + 1
            tcp.noDelay = true
        }
        let connection = NWConnection(host: .init(host), port: port, using: parameters)
        return try await withThrowingTaskGroup(of: Double.self) { group in
            group.addTask {
                try Task.checkCancellation()
                let start = DispatchTime.now().uptimeNanoseconds
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    let resumed = OSAllocatedUnfairLock(initialState: false)
                    @Sendable func finish(_ result: Result<Void, Error>) {
                        let first = resumed.withLock { done -> Bool in defer { done = true }; return !done }
                        if first { continuation.resume(with: result) }
                    }
                    connection.stateUpdateHandler = { state in
                        switch state {
                        case .ready: finish(.success(()))
                        case .failed(let error), .waiting(let error): finish(.failure(error))
                        case .cancelled: finish(.failure(CancellationError()))
                        default: break
                        }
                    }
                    connection.start(queue: .global(qos: .userInitiated))
                }
                return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw URLError(.timedOut)
            }
            // O grupo espera que a continuação do handshake termine. Fechar a ligação
            // antes dessa espera é essencial quando vence o temporizador ou se toca em Parar.
            defer {
                group.cancelAll()
                connection.cancel()
            }
            return try await group.next()!
        }
    }
}
