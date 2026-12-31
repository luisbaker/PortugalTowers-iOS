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
    /// Operador detetado pelo IP da rede móvel (`OperatorDetector`), por posição do SIM.
    /// A escolha manual tem sempre prioridade sobre isto.
    private var detectedOperatorRaw: [String: String] { didSet { defaults.set(detectedOperatorRaw, forKey: "detectedOperators") } }
    /// Servidor do teste de velocidade escolhido pelo utilizador (o `host`); vazio = automático.
    var speedTestServerHost: String { didSet { defaults.set(speedTestServerHost, forKey: "speedTestServerHost") } }
    /// «Mostrar a rede na Dynamic Island» (`NetworkWatch`). Desligado de origem.
    var networkWatchEnabled: Bool { didSet { defaults.set(networkWatchEnabled, forKey: "networkWatchEnabled") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        nickname = defaults.string(forKey: "nickname") ?? ""
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .automatic
        simOperatorRaw = (defaults.dictionary(forKey: "simOperators") as? [String: String]) ?? [:]
        detectedOperatorRaw = (defaults.dictionary(forKey: "detectedOperators") as? [String: String]) ?? [:]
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
        return manualOperator(slot: slot) ?? detectedOperator(slot: slot)
    }

    func manualOperator(slot: Int) -> Operator? {
        simOperatorRaw["\(slot)"].flatMap(Operator.init(rawValue:))
    }

    func detectedOperator(slot: Int) -> Operator? {
        detectedOperatorRaw["\(slot)"].flatMap(Operator.init(rawValue:))
    }

    /// true quando o operador mostrado veio da deteção automática e não de uma escolha do utilizador.
    func isOperatorDetected(slot: Int) -> Bool {
        manualOperator(slot: slot) == nil && detectedOperator(slot: slot) != nil
    }

    /// `nil` = Automático. Escolher Automático apaga também o operador detetado antes: podia ser de
    /// outro cartão na mesma ranhura (trocar de eSIM não muda a ranhura) e, se ficasse, o seletor
    /// voltava a mostrá-lo como se a escolha manual não tivesse saído. A deteção seguinte decide.
    func setOperator(_ op: Operator?, slot: Int) {
        simOperatorRaw["\(slot)"] = op?.rawValue
        if op == nil { detectedOperatorRaw["\(slot)"] = nil }
    }

    func setDetectedOperator(_ op: Operator?, slot: Int) {
        guard detectedOperatorRaw["\(slot)"] != op?.rawValue else { return }
        detectedOperatorRaw["\(slot)"] = op?.rawValue
    }
}
