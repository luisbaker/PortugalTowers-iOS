import Foundation
import Network
import os

/// Vigia a ligação durante um teste de velocidade, como o `DefaultNetworkWatcher` do Android:
/// um teste que começa na rede móvel tem de acabar na rede móvel, senão a velocidade do Wi-Fi seria
/// atribuída ao operador. O motor do teste chama `checkpoint()` entre amostras e em cada bloco
/// transferido; se a ligação saiu da rede móvel (Wi-Fi, VPN, sem rede), lança `SpeedTestAborted`.
///
/// `SpeedTestAborted` **não** é um `URLError` de propósito: o motor salta amostras que falham com
/// erros de rede e tenta outro servidor, e um teste abortado não deve fazer nenhuma das duas coisas.
nonisolated final class CellularGuard: Sendable {
    enum Reason: String, Sendable {
        case switchedToWiFi = "A ligação passou para Wi-Fi a meio do teste."
        case vpn = "Há uma VPN ativa, por isso não dá para saber por que rede passou o teste."
        case lostConnection = "A ligação caiu a meio do teste."
        case notCellular = "O teste só conta na rede móvel."
        case stopped = "Paraste o teste."
    }

    private let monitor = NWPathMonitor()
    private let state = OSAllocatedUnfairLock<Reason?>(initialState: nil)

    /// Começa a vigiar. O estado inicial chega pelo `pathUpdateHandler` logo a seguir.
    ///
    /// Não se pode ler `monitor.currentPath` aqui: logo depois do `start()` o monitor ainda não
    /// recebeu o primeiro caminho e devolve um caminho vazio, `unsatisfied`. Lê-lo cancelava todos
    /// os testes na rede móvel com "A ligação caiu" antes do primeiro byte.
    func start() {
        monitor.pathUpdateHandler = { [state] path in
            guard let reason = Self.problem(with: path) else { return }
            // Fica com o primeiro problema: voltar à rede móvel depois não salva o teste.
            state.withLock { current in if current == nil { current = reason } }
        }
        monitor.start(queue: DispatchQueue(label: "CellularGuard"))
    }

    func stop() { monitor.cancel() }

    var abortReason: Reason? { state.withLock { $0 } }

    func checkpoint() throws {
        if let reason = abortReason { throw SpeedTestAborted(reason: reason) }
    }

    /// Só a passagem para Wi-Fi (ou cabo) cancela o teste, como o `DefaultNetworkWatcher` do Android,
    /// que só reage a `TRANSPORT_WIFI`.
    ///
    /// Esta função era mais estrita e cancelava testes bons na rede móvel:
    /// - um caminho `unsatisfied` aparece por instantes numa passagem 5G ↔ 4G; se a ligação cair
    ///   mesmo, as transferências falham sozinhas;
    /// - o iPhone mostra interfaces "other" (ipsec do VoWiFi/IMS, Private Relay) sem haver VPN.
    ///   Uma VPN a sério não precisa de ser apanhada aqui: o servidor vê o IP e responde
    ///   `ip_not_mobile`, e o teste não conta para o ranking.
    static func problem(with path: NWPath) -> Reason? {
        guard path.status == .satisfied else { return nil }
        if path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet) { return .switchedToWiFi }
        return nil
    }
}

nonisolated struct SpeedTestAborted: Error, Sendable {
    let reason: CellularGuard.Reason
}
