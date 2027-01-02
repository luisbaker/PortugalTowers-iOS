import Foundation
import Synchronization
import os

/// Corpos HTTP observados em todos os fluxos e tentativas da série, incluindo o aquecimento.
/// O total é independente da janela de Mbps e dos contadores móveis do sistema.
nonisolated final class SpeedTestTraffic: Sendable {
    private let total = Atomic<Int64>(0)
    var bytes: Int64 { total.load(ordering: .relaxed) }

    fileprivate func add(_ count: Int64) {
        guard count > 0 else { return }
        total.wrappingAdd(count, ordering: .relaxed)
    }

    /// Num cancelamento pode faltar a última notificação de progresso.
    func reconcile(sent: Int64, received: Int64, reportedSent: Int64, reportedReceived: Int64) {
        if sent > reportedSent { add(sent - reportedSent) }
        if received > reportedReceived { add(received - reportedReceived) }
    }
}

/// Uma ligação do teste: uma URLSession só sua (uma ligação TCP própria, com a sua janela de
/// congestão) e o delegate que conta os bytes à medida que chegam.
///
/// - Descarga: cada bloco recebido soma ao contador agregado logo que chega; uma resposta de erro
///   (≠ 200/206) é cancelada **antes** de se ler o corpo, para uma página de erro não contar como débito.
/// - Envio: devolve só se o servidor aceitou o POST inteiro; quem chama é que soma os bytes.
/// - Quando a janela fecha (`shouldContinue` falso) o pedido é cancelado a meio.
nonisolated final class TransferStream: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    let counter: AtomicInt64
    private let traffic: SpeedTestTraffic?
    private let firstByte: FirstByteLatch
    private let shouldContinue: @Sendable () -> Bool
    private let lock = OSAllocatedUnfairLock(initialState: State())
    private var session: URLSession!

    /// Tamanho do próximo POST desta ligação (adapta-se ao débito confirmado).
    var nextUploadBytes: Int64 {
        get { lock.withLock { $0.nextUploadBytes } }
        set { lock.withLock { $0.nextUploadBytes = newValue } }
    }

    private struct State {
        var invalidated = false
        var countsDownload = false
        var expectedUpload: Int64 = 0
        var sent: Int64 = 0
        var received: Int64 = 0
        var status = 0
        var continuation: CheckedContinuation<Bool, Error>?
        var nextUploadBytes = SpeedTestTuning.minUploadChunkBytes
    }

    init(counter: AtomicInt64, firstByte: FirstByteLatch, allowsCellular: Bool, traffic: SpeedTestTraffic? = nil,
         shouldContinue: @escaping @Sendable () -> Bool) {
        self.counter = counter
        self.traffic = traffic
        self.firstByte = firstByte
        self.shouldContinue = shouldContinue
        super.init()
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        let configuration = SpeedTestEngine.sessionConfiguration()
        configuration.allowsCellularAccess = allowsCellular
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    }

    func invalidate() {
        let alreadyInvalidated = lock.withLock { state -> Bool in
            defer { state.invalidated = true }
            return state.invalidated
        }
        if !alreadyInvalidated { session.invalidateAndCancel() }
    }

    /// Descarrega até o servidor acabar a resposta ou a janela fechar. true = o servidor serviu.
    func download(_ url: URL) async throws -> Bool {
        var request = URLRequest(url: url)
        SpeedTestEngine.noCache(&request)
        let finalRequest = request
        return try await run(countsDownload: true) { $0.dataTask(with: finalRequest) }
    }

    /// Envia `body` num POST. true = o servidor aceitou-o inteiro.
    func upload(_ url: URL, body: Data) async throws -> Bool {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        SpeedTestEngine.noCache(&request)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let finalRequest = request
        return try await run(countsDownload: false, expectedUpload: Int64(body.count)) {
            $0.uploadTask(with: finalRequest, from: body)
        }
    }

    private func run(countsDownload: Bool, expectedUpload: Int64 = 0,
                     makeTask: @escaping @Sendable (URLSession) -> URLSessionTask) async throws -> Bool {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, Error>) in
                let task: URLSessionTask? = lock.withLock { state in
                    // Criar uma tarefa numa sessão já invalidada faz o URLSession abortar a app.
                    guard !state.invalidated, shouldContinue() else { return nil }
                    state.countsDownload = countsDownload
                    state.expectedUpload = expectedUpload
                    state.sent = 0
                    state.received = 0
                    state.status = 0
                    state.continuation = continuation
                    return makeTask(session)
                }
                guard let task else {
                    continuation.resume(returning: false)
                    return
                }
                task.resume()
            }
        } onCancel: {
            self.invalidate()
        }
    }

    // MARK: URLSessionDataDelegate

    #if os(iOS) && !PT_WIDGET
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        MobileTaskMetrics.record(metrics)
    }
    #endif

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let countsDownload = lock.withLock { state -> Bool in
            state.status = status
            return state.countsDownload
        }
        if countsDownload, !(200..<300).contains(status) {
            completionHandler(.cancel)
        } else {
            completionHandler(.allow)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let size = Int64(data.count)
        let countsDownload = lock.withLock { state in
            state.received += size
            return state.countsDownload
        }
        // A resposta de um POST também consome dados, mas não mede o débito da descarga.
        traffic?.add(size)
        guard countsDownload else { return }
        firstByte.mark()
        counter.add(size)
        if !shouldContinue() { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        let previous = lock.withLock { state in
            defer { state.sent = totalBytesSent }
            return state.sent
        }
        traffic?.add(totalBytesSent >= previous ? totalBytesSent - previous : bytesSent)
        firstByte.mark()
        if !shouldContinue() { task.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (continuation, status, countsDownload, sent, expected, received) = lock.withLock { state in
            defer { state.continuation = nil }
            return (state.continuation, state.status, state.countsDownload, state.sent, state.expectedUpload, state.received)
        }
        guard let continuation else { return }
        let sentBytes = max(sent, task.countOfBytesSent)
        traffic?.reconcile(sent: sentBytes, received: task.countOfBytesReceived, reportedSent: sent, reportedReceived: received)
        continuation.resume(with: Result {
            try Self.accepted(status: status, countsDownload: countsDownload, error: error,
                              sent: sentBytes, expected: expected)
        })
    }

    static func accepted(status: Int, countsDownload: Bool, error: Error?,
                         sent: Int64 = 0, expected: Int64 = 0) throws -> Bool {
        let ok = (200..<300).contains(status)
        // O delegate cancela propositadamente respostas de erro antes de ler o corpo.
        // Conservar o código HTTP em vez de mostrar um cancelamento ou um débito nulo.
        if status > 0 && !ok { throw SpeedTestFailure(message: String(localized: "O servidor devolveu HTTP \(status)")) }
        if let error {
            guard (error as? URLError)?.code == .cancelled else { throw error }
            // Na descarga os bytes já contaram. Um POST incompleto nunca conta.
            return countsDownload && ok
        }
        // Uma resposta antecipada pode ser 2xx mesmo antes de o POST ter saído todo.
        return ok && (countsDownload || (expected > 0 && sent == expected))
    }
}
