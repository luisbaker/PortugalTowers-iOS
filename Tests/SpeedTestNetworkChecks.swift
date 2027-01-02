// swiftc PortugalTowers/Radio/CellularGuard.swift PortugalTowers/Features/Speedtest/Engine/*.swift Tests/SpeedTestNetworkChecks.swift -o /tmp/pt-network && /tmp/pt-network
// Só exercita a decisão de rede, os contadores e o tratamento de erros. Não inicia pedidos.
import Foundation
import Network

@main
struct SpeedTestNetworkChecks {
    static func checkTraffic() {
        let traffic = SpeedTestTraffic()
        let measured = AtomicInt64()
        let session = URLSession(configuration: .ephemeral)
        // A tarefa fica sempre suspensa. Os eventos do delegate são produzidos aqui.
        let task = session.dataTask(with: URL(fileURLWithPath: "/dev/null"))
        defer { session.invalidateAndCancel() }
        func stream() -> TransferStream {
            TransferStream(counter: measured, firstByte: FirstByteLatch(), allowsCellular: false,
                           traffic: traffic, shouldContinue: { true })
        }
        let first = stream()
        defer { first.invalidate() }
        precondition(traffic.bytes == 0)
        first.urlSession(session, dataTask: task, didReceive: Data(count: 2_048))
        precondition(traffic.bytes == 2_048)
        first.urlSession(session, task: task, didSendBodyData: 256, totalBytesSent: 256, totalBytesExpectedToSend: 4_096)
        first.urlSession(session, task: task, didSendBodyData: 512, totalBytesSent: 768, totalBytesExpectedToSend: 4_096)
        first.urlSession(session, task: task, didSendBodyData: 0, totalBytesSent: 768, totalBytesExpectedToSend: 4_096)
        first.urlSession(session, task: task, didCompleteWithError: URLError(.cancelled))
        precondition(traffic.bytes == 2_048 + 768 && measured.value == 0)
        traffic.reconcile(sent: 800, received: 2_056, reportedSent: 768, reportedReceived: 2_048)
        traffic.reconcile(sent: 800, received: 2_056, reportedSent: 800, reportedReceived: 2_056)
        precondition(traffic.bytes == 2_056 + 800)

        // Tentativas independentes em paralelo, com o mesmo contador. Nenhum POST é confirmado.
        let streams = (0..<8).map { _ in stream() }
        defer { streams.forEach { $0.invalidate() } }
        let data = Data(count: 4_096)
        DispatchQueue.concurrentPerform(iterations: streams.count) { i in
            for _ in 0..<1_000 {
                streams[i].urlSession(session, dataTask: task, didReceive: data)
            }
            streams[i].urlSession(session, task: task, didSendBodyData: 64, totalBytesSent: 64, totalBytesExpectedToSend: 512)
            streams[i].urlSession(session, task: task, didCompleteWithError: URLError(.networkConnectionLost))
        }
        precondition(traffic.bytes == 2_056 + 800 + 8 * (1_000 * 4_096 + 64))
        precondition(measured.value == 0 && SpeedTestTraffic().bytes == 0 && task.state == .suspended)
        print("OK · tráfego simultâneo, envios parciais e novas tentativas sem alterar a medição de Mbps")
    }

    static func main() async throws {
        checkTraffic()
        func check(_ status: NWPath.Status = .satisfied, wifi: Bool = false,
                   cable: Bool = false, startedWiFi: Bool = false) -> CellularGuard.Reason? {
            CellularGuard.problem(status: status, wifi: wifi, ethernet: cable, onWiFi: startedWiFi)
        }
        precondition(check(.unsatisfied) == nil)
        precondition(check(.requiresConnection, wifi: true) == nil)
        precondition(check() == nil) // Caminho móvel com ou sem interfaces adicionais.
        precondition(check(wifi: true) == .switchedToWiFi)
        precondition(check(cable: true) == .switchedToEthernet)
        precondition(check(.unsatisfied, startedWiFi: true) == nil)
        precondition(check(wifi: true, startedWiFi: true) == nil)
        precondition(check(startedWiFi: true) == .leftWiFi)
        precondition(check(cable: true, startedWiFi: true) == .leftWiFi)

        precondition(!CellularGuard.changedSIM(from: nil, to: "A"))
        precondition(!CellularGuard.changedSIM(from: "A", to: ""))
        precondition(!CellularGuard.changedSIM(from: "A", to: nil))
        precondition(!CellularGuard.changedSIM(from: "A", to: "A"))
        let switched = CellularGuard()
        for id: String? in [nil, "A", "B", "A"] {
            if CellularGuard.changedSIM(from: "A", to: id) { switched.cancel(.changedSIM) }
        }
        precondition(switched.abortReason == .changedSIM)

        let cancelled = URLError(.cancelled)
        let partialDownload = try TransferStream.accepted(status: 206, countsDownload: true, error: cancelled)
        let partialUpload = try TransferStream.accepted(status: 200, countsDownload: false, error: cancelled)
        let completedUpload = try TransferStream.accepted(status: 204, countsDownload: false, error: nil,
                                                          sent: 16384, expected: 16384)
        let earlyResponse = try TransferStream.accepted(status: 200, countsDownload: false, error: nil,
                                                        sent: 512, expected: 16384)
        let noBody = try TransferStream.accepted(status: 200, countsDownload: false, error: nil,
                                                 sent: 0, expected: 16384)
        let cancelledAfterSend = try TransferStream.accepted(status: 200, countsDownload: false, error: cancelled,
                                                             sent: 16384, expected: 16384)
        precondition(partialDownload && !partialUpload && completedUpload)
        precondition(!earlyResponse && !noBody && !cancelledAfterSend)
        for download in [true, false] {
            do {
                _ = try TransferStream.accepted(status: 503, countsDownload: download, error: download ? cancelled : nil)
                preconditionFailure("HTTP 503 foi ignorado")
            } catch let failure as SpeedTestFailure {
                precondition(failure.message.contains("503"))
            }
            do {
                _ = try TransferStream.accepted(status: 0, countsDownload: download, error: URLError(.serverCertificateUntrusted))
                preconditionFailure("Erro TLS ignorado")
            } catch let error as URLError {
                precondition(error.code == .serverCertificateUntrusted)
            }
        }

        let guardState = CellularGuard()
        guardState.cancel(.switchedToWiFi)
        guardState.cancel(.stopped)
        precondition(guardState.abortReason == .switchedToWiFi)
        print("OK · transições 5G/4G, Wi-Fi e cabo, HTTP e TLS, cancelamento e envios incompletos")
    }
}
