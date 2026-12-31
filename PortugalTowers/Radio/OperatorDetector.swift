import Foundation
import Observation

/// O pedido a /api/whoami sai pela rede móvel, mesmo com Wi-Fi ligado.
/// O servidor só pode reconhecer o operador do cartão que fornece os dados.
@Observable
final class OperatorDetector {
    struct Request: Equatable {
        let service: String
        let slot: Int
        let revision: Int
        let dataServiceRevision: Int
        let path: RadioStatus.DataPath

        init?(radio: RadioStatus, settings: AppSettings) {
            guard let sim = radio.sims.first(where: \.carriesData),
                  settings.manualOperator(slot: sim.slot) == nil else { return nil }
            service = sim.id
            slot = sim.slot
            revision = settings.operatorRevision(slot: sim.slot)
            dataServiceRevision = settings.dataServiceRevision
            path = radio.dataPath
        }
    }

    enum State: Equatable {
        case idle, detecting, detected, unrecognized, unavailable

        var message: String {
            switch self {
            case .idle, .detected: String(localized: "À espera da identificação do operador.")
            case .detecting: String(localized: "A identificar o operador pela rede móvel…")
            case .unrecognized: String(localized: "Rede móvel desconhecida. Verifica se estás em roaming ou a usar uma VPN.")
            case .unavailable: String(localized: "Não foi possível identificar o operador. Confirma que tens os dados móveis ativos.")
            }
        }
    }

    private(set) var state: State = .idle
    @ObservationIgnored private var current: Request?
    @ObservationIgnored private var pending: Task<Void, Never>?

    /// As vistas e o motor podem pedir a mesma deteção. Só a consulta mais recente pode
    /// alterar o operador, e só se o SIM, o modo e a ligação ainda forem os mesmos.
    func detect(radio: RadioStatus, settings: AppSettings, ifNeeded: Bool = false) async {
        guard !Task.isCancelled else { return }
        let request = Request(radio: radio, settings: settings)
        if let request, request == current {
            if let pending { await pending.value; return }
            if ifNeeded, settings.operatorFor(slot: request.slot) != nil { return }
        }

        let previous = pending
        previous?.cancel()
        current = request
        settings.clearDetection()
        guard let request else { state = .idle; return }

        state = .detecting
        let task = Task {
            defer { if !Task.isCancelled { pending = nil } }
            // Evita sobrepor pedidos quando o iOS notifica a mudança da rede e do cartão em separado.
            await previous?.value
            guard !Task.isCancelled else { return }
            let network: Operator?
            let outcome: State
            do {
                network = try await APIClient.shared.whoamiOverCellular().detectedOperator
                outcome = network == nil ? .unrecognized : .detected
            } catch {
                network = nil
                outcome = .unavailable
            }
            guard !Task.isCancelled else { return }
            guard request == Request(radio: radio, settings: settings) else { state = .idle; return }
            settings.setDetectedOperator(network, slot: request.slot)
            state = outcome
        }
        pending = task
        await task.value
    }
}
