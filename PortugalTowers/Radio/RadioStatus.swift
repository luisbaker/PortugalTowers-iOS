import CoreTelephony
import Network
import Observation

/// O que o iOS deixa saber sobre a rede móvel: a tecnologia de acesso de cada SIM e se os dados
/// vão por Wi-Fi ou rede móvel. Não há RSRP, PCI, TAC nem eNB — a Apple não expõe esses dados a apps.
/// O nome do operador também deixou de ser fiável (CTCarrier devolve "--" desde o iOS 16),
/// por isso o operador de cada SIM é escolhido pelo utilizador nas Definições.
@Observable
final class RadioStatus {
    struct SimLine: Identifiable, Hashable {
        let id: String          // identificador de serviço do CoreTelephony
        let slot: Int           // 1 ou 2, por ordem estável dos identificadores
        let technology: Technology
        let carriesData: Bool
    }

    enum Technology: String {
        case nr = "5G SA", nrNSA = "5G NSA", lte = "4G", umts = "3G", gsm = "2G", unknown = "—"

        init(radioAccess: String?) {
            switch radioAccess {
            case CTRadioAccessTechnologyNR: self = .nr
            case CTRadioAccessTechnologyNRNSA: self = .nrNSA
            case CTRadioAccessTechnologyLTE: self = .lte
            case CTRadioAccessTechnologyWCDMA, CTRadioAccessTechnologyHSDPA, CTRadioAccessTechnologyHSUPA,
                 CTRadioAccessTechnologyeHRPD, CTRadioAccessTechnologyCDMAEVDORev0,
                 CTRadioAccessTechnologyCDMAEVDORevA, CTRadioAccessTechnologyCDMAEVDORevB: self = .umts
            case CTRadioAccessTechnologyGPRS, CTRadioAccessTechnologyEdge, CTRadioAccessTechnologyCDMA1x: self = .gsm
            default: self = .unknown
            }
        }

        /// Filtro de tecnologia da API (`4g`/`5g`).
        var apiFilter: String? {
            switch self {
            case .nr, .nrNSA: "5g"
            case .lte: "4g"
            default: nil
            }
        }
    }

    enum DataPath: Equatable { case wifi, cellular, wired, none }

    private(set) var sims: [SimLine] = []
    private(set) var dataPath: DataPath = .none

    @ObservationIgnored private let telephony = CTTelephonyNetworkInfo()
    @ObservationIgnored private let pathMonitor = NWPathMonitor()
    @ObservationIgnored private var pathTask: Task<Void, Never>?

    init() {
        refresh()
        NotificationCenter.default.addObserver(forName: .CTServiceRadioAccessTechnologyDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        pathTask = Task { [weak self] in
            for await path in self?.pathMonitor ?? NWPathMonitor() {
                guard let self else { return }
                let newPath = Self.classify(path)
                if newPath != self.dataPath { self.dataPath = newPath }
                self.refresh()
            }
        }
    }

    func refresh() {
        #if DEBUG
        // O Simulador não tem cartão SIM. Para testar o ecrã Rede:
        //   xcrun simctl launch <UDID> com.bakertelekom.portugaltowers -simulateSIM "5G NSA" -simulateOperator NOS
        // (os argumentos de arranque chegam ao UserDefaults; "4G,5G SA" simula dois cartões).
        if let simulated = UserDefaults.standard.string(forKey: "simulateSIM") {
            let fake = simulated.split(separator: ",").enumerated().map { index, raw in
                SimLine(id: "simulado-\(index + 1)", slot: index + 1,
                        technology: Technology(rawValue: raw.trimmingCharacters(in: .whitespaces)) ?? .lte,
                        carriesData: index == 0)
            }
            if fake != sims { sims = fake }
            return
        }
        #endif
        let techs = telephony.serviceCurrentRadioAccessTechnology ?? [:]
        let dataID = telephony.dataServiceIdentifier
        let fresh = techs.keys.sorted().enumerated().map { index, id in
            SimLine(id: id, slot: index + 1, technology: Technology(radioAccess: techs[id]), carriesData: id == dataID)
        }
        if fresh != sims { sims = fresh }
    }

    private static func classify(_ path: NWPath) -> DataPath {
        guard path.status == .satisfied else { return .none }
        if path.usesInterfaceType(.wifi) { return .wifi }
        if path.usesInterfaceType(.cellular) { return .cellular }
        if path.usesInterfaceType(.wiredEthernet) { return .wired }
        return .none
    }
}
