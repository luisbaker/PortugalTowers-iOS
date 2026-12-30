import Foundation
import Observation
import os

/// Descobre o operador do cartão de dados pelo IP, como o nPerf e o Speedtest: um pedido a
/// `/api/whoami` forçado pela rede móvel (funciona mesmo com Wi-Fi ligado, desde que os dados
/// móveis estejam ativos) e o servidor responde a que operador pertence esse IP.
///
/// Só dá o operador do SIM que tem os dados; o outro continua a ser escolhido à mão. Uma escolha
/// manual tem sempre prioridade. Com VPN, roaming ou sem dados móveis o servidor não reconhece o IP
/// e nada muda.
@Observable
final class OperatorDetector {
    enum State: Equatable {
        case idle, detecting
        case detected(Operator)
        /// O IP não é de uma rede móvel portuguesa conhecida (VPN, roaming, outro país).
        case unrecognized
        case unavailable(String)
    }

    private(set) var state: State = .idle

    @ObservationIgnored private var lastAttempt: [Int: Date] = [:]
    @ObservationIgnored private let client = APIClient()
    private static let log = Logger(subsystem: "com.bakertelekom.portugaltowers", category: "OperatorDetector")
    private static let minimumInterval: TimeInterval = 10 * 60

    /// Deteta para o SIM de dados atual. `force` ignora o intervalo mínimo (ex.: botão nas Definições).
    func detect(radio: RadioStatus, settings: AppSettings, force: Bool = false) async {
        guard let dataSim = radio.sims.first(where: \.carriesData) else { return }
        let slot = dataSim.slot
        if !force, let last = lastAttempt[slot], Date.now.timeIntervalSince(last) < Self.minimumInterval { return }
        lastAttempt[slot] = .now

        state = .detecting
        do {
            let identity = try await client.whoamiOverCellular()
            Self.log.notice("whoami: operator=\(identity.operatorName ?? "nil", privacy: .public) mobile=\(identity.mobile) asn=\(identity.asn ?? 0)")
            if let op = identity.detectedOperator {
                settings.setDetectedOperator(op, slot: slot)
                state = .detected(op)
            } else {
                state = .unrecognized
            }
        } catch APIError.http(404, _) {
            // O servidor ainda não tem o endpoint: tentar outra vez mais tarde, sem incomodar.
            state = .unavailable(String(localized: "A deteção automática ainda não está disponível."))
        } catch let error as CellularHTTPError where error == .cellularUnavailable {
            state = .unavailable(String(localized: "Liga os dados móveis para o operador ser detetado."))
        } catch {
            Self.log.error("whoami falhou: \(error.localizedDescription, privacy: .public)")
            state = .unavailable(error.localizedDescription)
        }
    }
}
