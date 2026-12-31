import ActivityKit
import CoreLocation
import OSLog

/// «Mostrar a rede na Dynamic Island»: com a opção ligada, a app deixa uma Live Activity com o
/// operador e a rede, que o iOS mostra na ilha quando a pessoa sai da app.
///
/// - A atividade é criada com a app em primeiro plano (o iOS não deixa criá-la em segundo plano)
///   e fica escondida até a pessoa sair: o iOS não mostra a ilha da própria app aberta.
/// - Em segundo plano a app só acorda com as mudanças significativas de local (~500 m ou troca de
///   antena), sem GPS contínuo; a cada vez lê a rede e atualiza a ilha.
/// - Discreta: sem som, sem vibração, sem alertas que a expandam. Uma troca só aparece depois de
///   se manter 30 s, para a ilha não saltar a cada antena na rua.
/// - Fica em pausa enquanto o modo carro está ativo, que tem a sua própria atividade.
@MainActor
final class NetworkWatch: NSObject, CLLocationManagerDelegate {
    static let shared = NetworkWatch()

    private let manager = CLLocationManager()
    private var radio: RadioStatus?
    private var settings: AppSettings?
    private var activity: Activity<NetworkWatchActivityAttributes>?
    private var paused = false

    private var shown: NetworkWatchActivityAttributes.ContentState?
    /// Tecnologia nova ainda por confirmar e quando foi vista pela primeira vez.
    private var candidate: (technology: String, since: Date)?
    private var confirmTask: Task<Void, Never>?

    private static let confirmDelay: TimeInterval = 30
    private static let log = Logger(subsystem: "com.bakertelekom.portugaltowers", category: "NetworkWatch")

    override init() {
        super.init()
        manager.delegate = self
    }

    /// Chamado ao abrir a app e quando a opção muda: liga, atualiza ou desliga a vigia.
    func refresh(radio: RadioStatus, settings: AppSettings) {
        self.radio = radio
        self.settings = settings
        guard settings.networkWatchEnabled, !paused else { return stop() }
        if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .notDetermined {
            manager.requestAlwaysAuthorization()
        }
        manager.startMonitoringSignificantLocationChanges()
        radio.refresh()
        if activity == nil || activity?.activityState != .active { begin() } else { sample() }
    }

    /// O modo carro tem a sua atividade; enquanto está ativo, esta sai da ilha.
    func pause() {
        paused = true
        stop()
    }

    func resume() {
        paused = false
        if let radio, let settings { refresh(radio: radio, settings: settings) }
    }

    private func begin() {
        for old in Activity<NetworkWatchActivityAttributes>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled, let radio, let settings else { return }
        let sim = radio.sims.first(where: \.carriesData) ?? radio.sims.first
        let op = sim.flatMap { settings.operatorFor(slot: $0.slot) }
        let state = NetworkWatchActivityAttributes.ContentState(technology: currentTechnology(), previousTechnology: nil, changedAt: nil)
        do {
            activity = try Activity.request(
                attributes: NetworkWatchActivityAttributes(operatorName: op?.rawValue, operatorColorHex: op?.hex),
                content: .init(state: state, staleDate: nil))
            shown = state
            candidate = nil
        } catch {
            Self.log.error("Live Activity: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func stop() {
        manager.stopMonitoringSignificantLocationChanges()
        confirmTask?.cancel(); confirmTask = nil
        candidate = nil
        shown = nil
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    /// Lê a rede e decide se a ilha muda: só depois de a troca se manter 30 s.
    private func sample() {
        guard let activity, var state = shown else { return }
        radio?.refresh()
        let technology = currentTechnology()
        guard technology != state.technology else { candidate = nil; return }
        if let candidate, candidate.technology == technology,
           Date.now.timeIntervalSince(candidate.since) >= Self.confirmDelay {
            state.previousTechnology = state.technology
            state.technology = technology
            state.changedAt = .now
            shown = state
            self.candidate = nil
            Task { await activity.update(.init(state: state, staleDate: nil)) }
            return
        }
        if candidate?.technology != technology { candidate = (technology, .now) }
        confirmTask?.cancel()
        confirmTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.confirmDelay + 1))
            guard !Task.isCancelled else { return }
            self?.sample()
        }
    }

    private func currentTechnology() -> String {
        guard let radio else { return "—" }
        return ((radio.sims.first(where: \.carriesData) ?? radio.sims.first)?.technology ?? .unknown).rawValue
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in self.sample() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        Self.log.error("localização: \(error.localizedDescription, privacy: .public)")
    }
}
