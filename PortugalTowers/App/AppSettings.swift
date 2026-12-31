import SwiftUI
import Observation

/// Preferências simples guardadas em UserDefaults (equivalente ao AppPreferences do Android).
@Observable
final class AppSettings {
    enum Appearance: String, CaseIterable, Identifiable {
        case automatic, light, dark
        var id: String { rawValue }
        var label: String {
            switch self {
            case .automatic: String(localized: "Automático", comment: "Tema da app")
            case .light: String(localized: "Claro", comment: "Tema da app")
            case .dark: String(localized: "Escuro", comment: "Tema da app")
            }
        }
        var colorScheme: ColorScheme? {
            switch self {
            case .automatic: nil
            case .light: .light
            case .dark: .dark
            }
        }
    }

    @ObservationIgnored private let defaults: UserDefaults

    var nickname: String { didSet { defaults.set(nickname, forKey: "nickname") } }
    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    private var simOperatorRaw: [String: String] { didSet { defaults.set(simOperatorRaw, forKey: "simOperators") } }
    // O IP só identifica o cartão de dados no momento da consulta. Uma troca de eSIM pode
    // reutilizar a mesma posição, por isso só a escolha manual é guardada entre arranques.
    private var detection: (slot: Int, network: Operator)?
    private var operatorChanges: [Int: Int] = [:]
    private(set) var dataServiceRevision = 0
    /// Servidor do teste de velocidade escolhido pelo utilizador (o `host`); vazio = automático.
    var speedTestServerHost: String { didSet { defaults.set(speedTestServerHost, forKey: "speedTestServerHost") } }
    /// «Mostrar a rede na Dynamic Island» (`NetworkWatch`). Desligado de origem.
    var networkWatchEnabled: Bool { didSet { defaults.set(networkWatchEnabled, forKey: "networkWatchEnabled") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        nickname = defaults.string(forKey: "nickname") ?? ""
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .automatic
        simOperatorRaw = (defaults.dictionary(forKey: "simOperators") as? [String: String]) ?? [:]
        defaults.removeObject(forKey: "detectedOperators")
        speedTestServerHost = defaults.string(forKey: "speedTestServerHost") ?? ""
        networkWatchEnabled = defaults.bool(forKey: "networkWatchEnabled")
        // O servidor escrito à mão deixou de existir: quem o tinha passa ao automático.
        defaults.removeObject(forKey: "speedTestManualServer")
    }

    /// Operador escolhido para o SIM na posição `slot` (1 ou 2).
    func operatorFor(slot: Int) -> Operator? {
        #if DEBUG
        // -simulateOperator NOS (ou "NOS,MEO" para dois cartões), a par de -simulateSIM no RadioStatus.
        if simOperatorRaw["\(slot)"] == nil, let simulated = defaults.string(forKey: "simulateOperator") {
            let names = simulated.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            if slot <= names.count, let op = Operator(apiName: names[slot - 1]) { return op }
        }
        #endif
        return manualOperator(slot: slot) ?? (detection?.slot == slot ? detection?.network : nil)
    }

    func manualOperator(slot: Int) -> Operator? {
        simOperatorRaw["\(slot)"].flatMap(Operator.init(rawValue:))
    }

    func detectedOperator(slot: Int) -> Operator? {
        manualOperator(slot: slot) == nil ? operatorFor(slot: slot) : nil
    }

    func operatorRevision(slot: Int) -> Int {
        operatorChanges[slot, default: 0]
    }

    /// O cartão de dados pode mudar e voltar ao anterior entre duas leituras.
    /// Uma resposta anterior à troca deixa de ser válida, mesmo que a posição coincida.
    func dataServiceDidChange() {
        dataServiceRevision += 1
        clearDetection()
    }

    func setOperator(_ op: Operator?, slot: Int) {
        if detection?.slot == slot { detection = nil }
        simOperatorRaw["\(slot)"] = op?.rawValue
        operatorChanges[slot, default: 0] += 1
    }

    func setDetectedOperator(_ op: Operator?, slot: Int) {
        guard manualOperator(slot: slot) == nil else { return }
        detection = op.map { (slot, $0) }
    }

    func clearDetection() {
        if detection != nil { detection = nil }
    }
}
