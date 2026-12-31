#if os(macOS) && DEBUG
import Foundation
import Network

/// Um servidor no próprio Mac aceita a ligação mas não termina a negociação TLS.
/// A aplicação deve interromper a espera sem depender do fecho pelo servidor.
@main
struct OperatorHTTPChecks {
    static func main() async throws {
        UserDefaults.standard.register(defaults: ["cellularHTTPAnyInterface": true])
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { connection.cancel() }
        }
        listener.start(queue: .global())
        defer { listener.cancel() }
        for _ in 0..<200 where (listener.port?.rawValue ?? 0) == 0 { try await Task.sleep(for: .milliseconds(10)) }
        guard let port = listener.port, port.rawValue > 0 else { exit(EXIT_FAILURE) }
        let request = URLRequest(url: URL(string: "https://127.0.0.1:\(port.rawValue)/")!)
        let elapsed = await ContinuousClock().measure {
            do {
                _ = try await CellularHTTP.send(request, timeout: .milliseconds(150))
                preconditionFailure("O servidor local não devolve uma resposta.")
            } catch CellularHTTPError.timedOut {
            } catch {
                print("Resposta inesperada no teste local: \(error)")
                exit(EXIT_FAILURE)
            }
        }
        print("Prazo de 150 ms, ligação liberta em \(elapsed)")
        guard elapsed < .seconds(1.5) else { exit(EXIT_FAILURE) }
        let cancelled = await ContinuousClock().measure {
            let pending = Task { try await CellularHTTP.send(request) }
            try? await Task.sleep(for: .milliseconds(150))
            pending.cancel()
            do {
                _ = try await pending.value
                preconditionFailure("O pedido cancelado não pode ser aceite.")
            } catch is CancellationError {
            } catch {
                print("Resposta inesperada ao cancelar: \(error)")
                exit(EXIT_FAILURE)
            }
        }
        guard cancelled < .seconds(1.5) else { exit(EXIT_FAILURE) }
        print("OK — a ligação terminou ao expirar o prazo e ao cancelar o pedido")
    }
}
#endif
