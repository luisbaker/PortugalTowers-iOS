import Foundation
import Network
import os

/// Vigia a ligação durante um teste de velocidade, como o `DefaultNetworkWatcher` do Android:
/// um teste que começa na rede móvel tem de acabar na rede móvel, senão a velocidade do Wi-Fi seria
/// atribuída ao operador. O motor consulta o primeiro motivo de cancelamento entre amostras e
/// em cada bloco transferido. Uma troca de interface confirmada invalida o teste inteiro.
///
/// `SpeedTestAborted` **não** é um `URLError` de propósito: o motor salta amostras que falham com
/// erros de rede e tenta outro servidor, e um teste abortado não deve fazer nenhuma das duas coisas.
nonisolated final class CellularGuard: Sendable {
    enum Reason: Sendable {
        case switchedToWiFi, switchedToEthernet, stopped, leftWiFi, backgroundExpired, foregroundRequired, changedSIM

        /// Texto para o utilizador, na língua do iPhone.
        var message: String {
            switch self {
            case .switchedToWiFi: String(localized: "A ligação passou para Wi-Fi a meio do teste.")
            case .switchedToEthernet: String(localized: "A ligação passou para uma rede por cabo.")
            case .stopped: String(localized: "Paraste o teste.")
            case .leftWiFi: String(localized: "A ligação saiu do Wi-Fi.")
            case .backgroundExpired: String(localized: "O iOS interrompeu o teste em segundo plano.")
            case .foregroundRequired: String(localized: "O iOS não autorizou a continuação em segundo plano. Mantém a app aberta durante o teste.")
            case .changedSIM: String(localized: "O cartão de dados mudou.")
            }
        }
    }

    private let monitor = NWPathMonitor()
    private let state = OSAllocatedUnfairLock<Reason?>(initialState: nil)

    /// Começa a vigiar. O estado inicial chega pelo `pathUpdateHandler` logo a seguir.
    ///
    /// Não se pode ler `monitor.currentPath` aqui: logo depois do `start()` o monitor ainda não
    /// recebeu o primeiro caminho e devolve um caminho vazio, `unsatisfied`. Lê-lo cancelava todos
    /// os testes na rede móvel com "A ligação caiu" antes do primeiro byte.
    func start(onWiFi: Bool = false) {
        monitor.pathUpdateHandler = { [state] path in
            guard let reason = Self.problem(with: path, onWiFi: onWiFi) else { return }
            // Fica com o primeiro problema: voltar à rede móvel depois não salva o teste.
            state.withLock { current in if current == nil { current = reason } }
        }
        monitor.start(queue: DispatchQueue(label: "CellularGuard"))
    }

    func stop() { monitor.cancel() }

    func cancel(_ reason: Reason) {
        state.withLock { if $0 == nil { $0 = reason } }
    }

    var abortReason: Reason? { state.withLock { $0 } }

    /// O CoreTelephony pode omitir o serviço durante uma passagem entre 4G e 5G.
    /// A ausência momentânea de uma das leituras não prova uma troca de SIM.
    static func changedSIM(from initial: String?, to current: String?) -> Bool {
        guard let initial, !initial.isEmpty, let current, !current.isEmpty else { return false }
        return initial != current
    }

    func checkpoint() throws {
        if let reason = abortReason { throw SpeedTestAborted(reason: reason) }
    }

    static func problem(with path: NWPath, onWiFi: Bool = false) -> Reason? {
        problem(status: path.status, wifi: path.usesInterfaceType(.wifi),
                ethernet: path.usesInterfaceType(.wiredEthernet), onWiFi: onWiFi)
    }

    /// Numa passagem 5G ↔ 4G, o caminho pode ficar indisponível por instantes. IMS e
    /// Private Relay podem ainda aparecer como «other». Só uma troca confirmada cancela.
    /// Perdas reais de conectividade são detetadas pelas transferências e pelos seus prazos.
    static func problem(status: NWPath.Status, wifi: Bool, ethernet: Bool, onWiFi: Bool) -> Reason? {
        guard status == .satisfied else { return nil }
        if onWiFi { return wifi ? nil : .leftWiFi }
        if wifi { return .switchedToWiFi }
        if ethernet { return .switchedToEthernet }
        return nil
    }
}

nonisolated struct SpeedTestAborted: Error, Sendable {
    let reason: CellularGuard.Reason
}
