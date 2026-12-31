// swiftc PortugalTowers/Radio/CellularGuard.swift PortugalTowers/Features/Speedtest/Engine/*.swift Tests/SpeedTestNetworkChecks.swift -o /tmp/pt-network && /tmp/pt-network
// Só exercita a decisão de rede, o tratamento de erros e o cancelamento anterior ao arranque.
import Foundation
import Network

@main
struct SpeedTestNetworkChecks {
    static func main() async throws {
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
