import Foundation
import os

// Porta do `SpeedTestClient.kt` do Android para URLSession. A lógica de medição é a mesma, linha
// a linha onde dá: ver os comentários de lá para o porquê de cada decisão.

nonisolated struct SpeedTestResult: Sendable, Equatable {
    /// Bytes contados dentro da janela medida (sem aquecimento nem envios por confirmar).
    let bytesTransferred: Int64
    let elapsedMillis: Int64
    /// Bytes a dividir pelo tempo depois do aquecimento, contando as paragens.
    let megabitsPerSecond: Double
    /// Débito mais alto mantido durante pelo menos um segundo (ou a média, se for maior).
    let peakMbps: Double
    /// Diferença absoluta média entre amostras seguidas: quão instável foi a ligação sob carga.
    let jitterMbps: Double
    var serverCount: Int = 1
}

nonisolated struct PingResult: Sendable, Equatable {
    let roundTripMillis: Double
    let jitterMillis: Double
}

nonisolated struct SpeedTestFailure: Error, Sendable {
    let message: String
}

/// Um teste contra uma configuração (servidor principal + extras). Um objeto por tentativa.
///
/// `abortReason` é consultado em cada amostra, em cada bloco recebido ou enviado e entre amostras
/// de latência — tem de ser barato. Quando devolve um motivo, o teste para com `SpeedTestAborted`,
/// que **não** é um erro de rede: não salta amostras nem passa ao servidor seguinte.
nonisolated final class SpeedTestEngine: Sendable {
    private let config: SpeedTestConfig
    private let onWiFi: Bool
    private let abortReason: @Sendable () -> CellularGuard.Reason?
    private let traffic: SpeedTestTraffic?
    private let measuredPingMs = OSAllocatedUnfairLock(initialState: 45.0)
    private let downloadPool: ServerPool
    private let uploadPool: ServerPool

    init(config: SpeedTestConfig, onWiFi: Bool, abortReason: @escaping @Sendable () -> CellularGuard.Reason?,
         traffic: SpeedTestTraffic? = nil) {
        self.config = config
        self.onWiFi = onWiFi
        self.abortReason = abortReason
        self.traffic = traffic
        downloadPool = ServerPool(all: Self.unique([config.downloadURL] + config.extraDownloadURLs), primary: config.downloadURL)
        uploadPool = ServerPool(all: Self.unique([config.uploadURL] + config.extraUploadURLs), primary: config.uploadURL)
    }

    private func abortIfRequested() throws {
        if let reason = abortReason() { throw SpeedTestAborted(reason: reason) }
        try Task.checkCancellation()
    }

    // MARK: Latência

    /// RTT por handshake TCP, com um pedido HTTP ao mesmo servidor como alternativa.
    func ping(progress: @escaping @Sendable (Double) -> Void) async throws -> PingResult {
        try abortIfRequested()
        let budgetEnd = now() + SpeedTestTuning.pingTotalBudgetMillis * 1_000_000
        var stats = try await tcpPing(budgetEnd: budgetEnd, progress: progress)
        if stats == nil { stats = try await httpPing(budgetEnd: budgetEnd, progress: progress) }
        if stats == nil { stats = try await httpPing(budgetEnd: budgetEnd, progress: progress) }
        try abortIfRequested()
        guard let stats else { throw SpeedTestFailure(message: config.pingURL.host().map { String(localized: "Sem resposta de \($0)") }
                                                            ?? String(localized: "Sem resposta do servidor")) }
        measuredPingMs.withLock { $0 = stats.roundTripMillis }
        progress(1)
        return stats
    }

    private func tcpPing(budgetEnd: UInt64, progress: @Sendable (Double) -> Void) async throws -> PingResult? {
        var rtts: [Double] = []
        // A primeira ligação leva o DNS e a rota: descartada.
        _ = try? await TCPPing.connectMillis(to: config.pingURL, timeout: SpeedTestTuning.pingTimeout)
        for index in 0..<SpeedTestTuning.pingSamples {
            try abortIfRequested()
            if now() >= budgetEnd { break }
            if let rtt = try? await TCPPing.connectMillis(to: config.pingURL, timeout: SpeedTestTuning.pingTimeout),
               (0.1...2_000).contains(rtt) {
                rtts.append(rtt)
            }
            progress(Double(index + 1) / Double(SpeedTestTuning.pingSamples))
            try await Task.sleep(for: .milliseconds(SpeedTestTuning.pingSampleGapMillis))
        }
        return Self.stats(rtts)
    }

    private func httpPing(budgetEnd: UInt64, progress: @Sendable (Double) -> Void) async throws -> PingResult? {
        let configuration = Self.sessionConfiguration(timeout: 0.8)
        configuration.allowsCellularAccess = !onWiFi
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        #if os(iOS) && !PT_WIDGET
        let delegate = MobileTaskMetrics.shared
        #else
        let delegate: URLSessionTaskDelegate? = nil
        #endif
        var rtts: [Double] = []
        for index in 0..<SpeedTestTuning.pingSamples {
            try abortIfRequested()
            if now() >= budgetEnd { break }
            var request = URLRequest(url: Self.cacheBusted(config.pingURL))
            request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
            Self.noCache(&request)
            let start = now()
            // Medir até aos cabeçalhos. Nunca carregar uma descarga completa se o servidor
            // ignorar o tamanho pedido ou devolver uma página de erro.
            guard let (bytes, response) = try? await session.bytes(for: request, delegate: delegate) else { continue }
            defer { bytes.task.cancel() }
            if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                let rtt = Double(now() - start) / 1_000_000
                if (0.1...2_000).contains(rtt) { rtts.append(rtt) }
            }
            progress(Double(index + 1) / Double(SpeedTestTuning.pingSamples))
        }
        return Self.stats(rtts)
    }

    /// Mediana e desvio absoluto médio em relação a ela.
    private static func stats(_ samples: [Double]) -> PingResult? {
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        let median = sorted.count.isMultiple(of: 2)
            ? (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
            : sorted[sorted.count / 2]
        let jitter = sorted.count >= 2 ? sorted.map { abs($0 - median) }.reduce(0, +) / Double(sorted.count) : 0
        return PingResult(roundTripMillis: median, jitterMillis: jitter)
    }

    // MARK: Descarga

    /// Várias ligações em paralelo, espalhadas pelos servidores, a ler um contador agregado.
    /// Cada ligação tem a sua própria URLSession: com uma só, o URLSession negociava HTTP/2 e
    /// multiplexava tudo numa única ligação TCP — exatamente o limite que o paralelismo serve
    /// para evitar (é o mesmo motivo do `protocols(HTTP_1_1)` no Android).
    func download(progress: @escaping @Sendable (Double) -> Void,
                  sample: @escaping @Sendable (Double) -> Void) async throws -> SpeedTestResult {
        let streams = min(max(config.downloadStreams,
                              SpeedTestTuning.concurrency(onWiFi: onWiFi, pingMs: measuredPingMs.withLock { $0 })),
                          SpeedTestTuning.maxConcurrency)
        var result = try await measure(streams: streams, pool: downloadPool, progress: progress, sample: sample) { url, stream in
            try await stream.download(Self.cacheBusted(url))
        }
        result.serverCount = min(streams, downloadPool.size)
        return result
    }

    // MARK: Envio

    /// Os bytes só contam quando o servidor aceitou o POST inteiro, nunca quando foram escritos
    /// no socket (senão o buffer de envio aparecia como débito logo no início). O tamanho de cada
    /// pedido adapta-se ao débito confirmado de cada ligação.
    func upload(progress: @escaping @Sendable (Double) -> Void,
                sample: @escaping @Sendable (Double) -> Void) async throws -> SpeedTestResult {
        try abortIfRequested()
        try await Task.sleep(for: SpeedTestTuning.phaseTransitionDelay)
        try abortIfRequested()
        let streams = min(max(config.uploadStreams, 1), SpeedTestTuning.maxConcurrency)
        var result = try await measure(streams: streams, pool: uploadPool, progress: progress, sample: sample) { url, stream in
            let bytes = stream.nextUploadBytes
            let start = self.now()
            let accepted = try await stream.upload(Self.cacheBusted(url), body: UploadPayload.data(count: Int(bytes)))
            if accepted {
                stream.counter.add(bytes)
                stream.nextUploadBytes = SpeedTestTuning.nextUploadChunkBytes(bytes: bytes, elapsedNanos: self.now() - start)
            }
            return accepted
        }
        result.serverCount = min(streams, uploadPool.size)
        return result
    }

    // MARK: Medição

    private func measure(streams: Int, pool: ServerPool,
                         progress: @escaping @Sendable (Double) -> Void,
                         sample: @escaping @Sendable (Double) -> Void,
                         transfer: @escaping @Sendable (URL, TransferStream) async throws -> Bool) async throws -> SpeedTestResult {
        try abortIfRequested()
        let durationNanos = UInt64(config.measurementSeconds) * 1_000_000_000
        let warmupMillis = min(max(Int64(Double(config.measurementSeconds) * 1000 * SpeedTestTuning.warmupFraction),
                                   SpeedTestTuning.warmupMinMillis), SpeedTestTuning.warmupMaxMillis)
        let warmupNanos = UInt64(warmupMillis) * 1_000_000
        let shared = PhaseState()
        let abortReason = self.abortReason
        let shouldContinue: @Sendable () -> Bool = {
            !shared.stopped && Self.uptime() < shared.deadline && abortReason() == nil
        }

        return try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<streams {
                let stream = TransferStream(counter: shared.counter, firstByte: shared.firstByte,
                                            allowsCellular: !onWiFi, traffic: traffic, shouldContinue: shouldContinue)
                shared.register(stream)
                group.addTask {
                    await Self.runWorker(index: index, pool: pool, stream: stream, shared: shared,
                                         shouldContinue: shouldContinue, transfer: transfer)
                }
            }
            defer {
                shared.stop()
                group.cancelAll()
            }
            guard let start = try await awaitFirstByte(shared, streams: streams) else {
                throw shared.failure ?? SpeedTestFailure(message: pool.primary.host().map { String(localized: "Sem dados de \($0)") }
                                                                           ?? String(localized: "Sem dados do servidor"))
            }
            shared.deadline = start + durationNanos
            return try await self.sample(start: start, durationNanos: durationNanos, warmupNanos: warmupNanos,
                                         shared: shared, progress: progress, sample: sample)
        }
    }

    /// Uma ligação: pede, volta a pedir quando o servidor fecha a resposta, troca de servidor
    /// quando falha, desiste ao fim de três falhas seguidas. Nada pode escapar daqui.
    private static func runWorker(index: Int, pool: ServerPool, stream: TransferStream, shared: PhaseState,
                                  shouldContinue: @Sendable () -> Bool,
                                  transfer: @Sendable (URL, TransferStream) async throws -> Bool) async {
        shared.liveStreams.add(1)
        defer {
            shared.liveStreams.add(-1)
            shared.finishedStreams.add(1)
        }
        // Escalonadas, para as ligações subirem uma a uma em vez de todas em rajada.
        if index > 0 { try? await Task.sleep(for: .milliseconds(SpeedTestTuning.workerStaggerMillis * UInt64(index))) }
        var url = pool.next()
        var failures = 0
        while shouldContinue(), !Task.isCancelled {
            let served: Bool
            do {
                served = try await transfer(url, stream)
            } catch {
                if !shouldContinue() { return }
                shared.recordFailure(error)
                served = false
            }
            if served { failures = 0; continue }
            failures += 1
            if failures >= SpeedTestTuning.workerMaxConsecutiveFailures { return }
            url = pool.markFailed(url)
            try? await Task.sleep(for: .milliseconds(SpeedTestTuning.workerRetryBackoffMillis * UInt64(failures)))
        }
    }

    /// O relógio começa no **primeiro byte transferido**, não quando a fase começa: DNS, TCP e TLS
    /// na rede móvel passam bem de um segundo e diluíam a janela com tempo sem dados.
    private func awaitFirstByte(_ shared: PhaseState, streams: Int) async throws -> UInt64? {
        let giveUpAt = now() + SpeedTestTuning.firstByteTimeoutNanos
        while shared.firstByte.value == nil {
            try abortIfRequested()
            if shared.finishedStreams.value >= Int64(streams) { return nil }
            if now() >= giveUpAt { return nil }
            try await Task.sleep(for: .milliseconds(SpeedTestTuning.firstBytePollMillis))
        }
        return shared.firstByte.value
    }

    /// Lê o contador a cada 280 ms. O ecrã recebe uma média exponencial (mexe logo sem tremer);
    /// o **resultado** é bytes acumulados a dividir pelo tempo acumulado depois do aquecimento.
    private func sample(start: UInt64, durationNanos: UInt64, warmupNanos: UInt64, shared: PhaseState,
                        progress: @Sendable (Double) -> Void,
                        sample: @Sendable (Double) -> Void) async throws -> SpeedTestResult {
        var samples: [Double] = []
        var peakWindow: [(UInt64, Int64)] = []
        var previousNanos = start
        var previousBytes: Int64 = 0
        var displayed = 0.0
        var peak = 0.0
        var window = ThroughputWindow(warmupEnd: start + warmupNanos)
        var lastData = start

        while true {
            try abortIfRequested()
            let remaining = Int64(start + durationNanos) - Int64(now())
            let wait = min(Int64(SpeedTestTuning.sampleInterval.components.attoseconds / 1_000_000_000_000_000),
                           max(remaining / 1_000_000, 1))
            try await Task.sleep(for: .milliseconds(wait))

            let current = now()
            let bytes = shared.counter.value
            let elapsed = current - start
            let intervalSeconds = Double(max(current - previousNanos, 1)) / 1e9
            let intervalMbps = Double(bytes - previousBytes) * 8 / intervalSeconds / 1e6
            if bytes > previousBytes { lastData = current }

            // Uma ligação que não leva nada há 6 s não está lenta, está partida.
            if current - lastData >= SpeedTestTuning.noDataTimeoutNanos,
               shared.liveStreams.value < Int64(SpeedTestTuning.minSuccessfulConnections) {
                throw shared.failure ?? SpeedTestFailure(message: String(localized: "A transferência parou"))
            }

            window.record(now: current, totalBytes: bytes)
            if intervalMbps.isFinite, intervalMbps >= 0 {
                let alpha = elapsed < warmupNanos ? SpeedTestTuning.displayAlphaWarmup : SpeedTestTuning.displayAlphaSteady
                if intervalMbps > 0, displayed > 0 {
                    displayed = displayed * (1 - alpha) + intervalMbps * alpha
                } else if intervalMbps > 0 {
                    displayed = intervalMbps
                } else {
                    displayed *= (1 - alpha)
                }

                if elapsed >= warmupNanos {
                    peakWindow.append((current, bytes))
                    let opensAt = current &- SpeedTestTuning.peakWindowNanos
                    while peakWindow.count > 2, peakWindow[1].0 <= opensAt { peakWindow.removeFirst() }
                    if peakWindow.count >= 2 {
                        let (oldNanos, oldBytes) = peakWindow[0]
                        let seconds = Double(max(current - oldNanos, 1)) / 1e9
                        let mbps = Double(bytes - oldBytes) * 8 / seconds / 1e6
                        if current - oldNanos >= SpeedTestTuning.peakWindowNanos, mbps.isFinite { peak = max(peak, mbps) }
                    }
                    samples.append(intervalMbps)
                }
                sample(displayed)
            }

            previousNanos = current
            previousBytes = bytes
            progress(min(max(Double(elapsed) / Double(durationNanos), 0), 1))
            if elapsed >= durationNanos { break }
        }
        progress(1)

        try abortIfRequested()
        guard window.bytes > 0 else {
            throw shared.failure ?? SpeedTestFailure(message: String(localized: "Nenhuma transferência concluída depois do aquecimento"))
        }
        let average = window.mbps
        return SpeedTestResult(bytesTransferred: window.bytes, elapsedMillis: Int64(window.elapsedNanos / 1_000_000),
                               megabitsPerSecond: average, peakMbps: max(peak, average),
                               jitterMbps: Self.throughputJitter(samples))
    }

    /// Diferença absoluta média entre amostras seguidas (não o desvio padrão: o que se sente como
    /// ligação instável é a alternância, não a dispersão).
    private static func throughputJitter(_ samples: [Double]) -> Double {
        guard samples.count >= 2 else { return 0 }
        var total = 0.0
        for index in 1..<samples.count { total += abs(samples[index] - samples[index - 1]) }
        return total / Double(samples.count - 1)
    }

    // MARK: Utilitários

    private func now() -> UInt64 { Self.uptime() }
    static func uptime() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

    private static func unique(_ urls: [URL]) -> [URL] {
        var seen = Set<URL>()
        return urls.filter { seen.insert($0).inserted }
    }

    /// Parâmetro único por pedido: nenhum proxy pelo caminho pode responder da cache (há operadoras
    /// com proxies transparentes, que serviam o ficheiro à velocidade da rede deles).
    static func cacheBusted(_ url: URL) -> URL {
        url.appending(queryItems: [URLQueryItem(name: "pt", value: UUID().uuidString)])
    }

    static func noCache(_ request: inout URLRequest) {
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue("no-cache, no-store, must-revalidate", forHTTPHeaderField: "Cache-Control")
        request.setValue("no-cache", forHTTPHeaderField: "Pragma")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    }

    static func sessionConfiguration(timeout: TimeInterval = SpeedTestTuning.requestTimeout) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpMaximumConnectionsPerHost = 1
        configuration.timeoutIntervalForRequest = timeout
        configuration.waitsForConnectivity = false
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        return configuration
    }
}

// MARK: - Estado partilhado de uma fase

nonisolated final class AtomicInt64: Sendable {
    private let storage = OSAllocatedUnfairLock<Int64>(initialState: 0)
    var value: Int64 { storage.withLock { $0 } }
    func add(_ delta: Int64) { storage.withLock { $0 += delta } }
}

nonisolated final class FirstByteLatch: Sendable {
    private let storage = OSAllocatedUnfairLock<UInt64?>(initialState: nil)
    var value: UInt64? { storage.withLock { $0 } }
    func mark() { storage.withLock { if $0 == nil { $0 = SpeedTestEngine.uptime() } } }
}

private nonisolated final class PhaseState: Sendable {
    let counter = AtomicInt64()
    let firstByte = FirstByteLatch()
    let liveStreams = AtomicInt64()
    let finishedStreams = AtomicInt64()
    private let state = OSAllocatedUnfairLock(initialState: (stopped: false, deadline: UInt64.max,
                                                             failure: Error?.none, streams: [TransferStream]()))

    var stopped: Bool { state.withLock { $0.stopped } }
    var deadline: UInt64 {
        get { state.withLock { $0.deadline } }
        set { state.withLock { $0.deadline = newValue } }
    }
    var failure: Error? { state.withLock { $0.failure } }

    func register(_ stream: TransferStream) { state.withLock { $0.streams.append(stream) } }
    func recordFailure(_ error: Error) { state.withLock { if $0.failure == nil { $0.failure = error } } }

    /// Fecha a janela e cancela tudo o que está em curso, para nenhuma ligação ficar a correr.
    func stop() {
        let streams = state.withLock { current -> [TransferStream] in
            current.stopped = true
            return current.streams
        }
        streams.forEach { $0.invalidate() }
    }
}

/// Byte/tempo independentes do alisamento do ecrã, incluindo intervalos sem tráfego.
nonisolated struct ThroughputWindow {
    let warmupEnd: UInt64
    private var startNanos: UInt64?
    private var startBytes: Int64 = 0
    private var endNanos: UInt64 = 0
    private var endBytes: Int64 = 0

    init(warmupEnd: UInt64) { self.warmupEnd = warmupEnd }

    mutating func record(now: UInt64, totalBytes: Int64) {
        guard now >= warmupEnd else { return }
        if startNanos == nil { startNanos = now; startBytes = totalBytes }
        endNanos = now
        endBytes = totalBytes
    }

    var elapsedNanos: UInt64 { startNanos.map { endNanos >= $0 ? endNanos - $0 : 0 } ?? 0 }
    var bytes: Int64 { max(endBytes - startBytes, 0) }
    var mbps: Double { elapsedNanos == 0 ? 0 : Double(bytes) * 8_000 / Double(elapsedNanos) }
}

/// Os servidores por onde as ligações se espalham. Uma ligação cujo servidor falha recebe outro;
/// o principal nunca é marcado como falhado e é o último recurso.
nonisolated final class ServerPool: Sendable {
    let primary: URL
    private let all: [URL]
    private let state = OSAllocatedUnfairLock(initialState: (failed: Set<URL>(), cursor: 0))

    init(all: [URL], primary: URL) {
        self.all = all.isEmpty ? [primary] : all
        self.primary = primary
    }

    var size: Int { all.count }

    func next() -> URL {
        state.withLock { current in
            for _ in all.indices {
                let candidate = all[current.cursor % all.count]
                current.cursor += 1
                if !current.failed.contains(candidate) { return candidate }
            }
            return primary
        }
    }

    func markFailed(_ url: URL) -> URL {
        state.withLock { current in
            if url != primary { current.failed.insert(url) }
            for _ in all.indices {
                let candidate = all[current.cursor % all.count]
                current.cursor += 1
                if !current.failed.contains(candidate), candidate != url { return candidate }
            }
            return url == primary || current.failed.contains(primary) ? url : primary
        }
    }
}

/// Dados incompressíveis para o envio: 1 MiB aleatório gerado uma vez e repetido (gerar
/// aleatório por cada pedido punha o envio limitado pelo CPU em vez da rede).
nonisolated enum UploadPayload {
    private static let block: Data = {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<(1024 * 1024)).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }()

    /// Um buffer do tamanho máximo de um pedido, feito uma vez; cada POST leva uma fatia dele
    /// (partilha a memória, sem copiar), em vez de montar até 16 MB novos em cada pedido.
    private static let maxBody: Data = {
        var data = Data(capacity: Int(SpeedTestTuning.maxUploadChunkBytes))
        while data.count < Int(SpeedTestTuning.maxUploadChunkBytes) { data.append(block) }
        return data
    }()

    static func data(count: Int) -> Data {
        maxBody.prefix(min(max(count, 0), maxBody.count))
    }
}
