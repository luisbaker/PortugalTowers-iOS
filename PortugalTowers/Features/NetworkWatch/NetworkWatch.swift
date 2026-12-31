import ActivityKit
import CoreLocation
import Observation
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
    private var ending: Set<String> = []
    private var observation: Task<Void, Never>?

    private var shown: NetworkWatchActivityAttributes.ContentState?
    /// Tecnologia nova ainda por confirmar e quando foi vista pela primeira vez.
    private var candidate: (technology: String, since: Date)?
    private var confirmTask: Task<Void, Never>?

    private static let confirmDelay: TimeInterval = 30
    nonisolated private static let log = Logger(subsystem: "com.bakertelekom.portugaltowers", category: "NetworkWatch")

    override init() {
        super.init()
        manager.delegate = self
    }

    /// Chamado ao abrir a app e quando a opção muda: liga, atualiza ou desliga a vigia.
    func refresh(radio: RadioStatus, settings: AppSettings) {
        self.radio = radio
        self.settings = settings
        guard settings.networkWatchEnabled, !paused, ActivityAuthorizationInfo().areActivitiesEnabled else {
            return stop()
        }
        if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .notDetermined {
            manager.requestAlwaysAuthorization()
        }
        radio.refresh()
        if activity?.activityState != .active { begin() }
        guard activity != nil else { return stop() }
        manager.startMonitoringSignificantLocationChanges()
        sample(reading())
        // A resposta à deteção e uma troca de SIM podem chegar sem mudar a tecnologia ou o GPS.
        if observation == nil {
            observation = Task {
                for await value in Observations({ self.reading() }) {
                    guard !Task.isCancelled else { return }
                    self.sample(value)
                }
            }
        }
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
        confirmTask?.cancel()
        candidate = nil
        // Uma atividade pode sobreviver ao processo. Retomar a que já estava na ilha.
        let existing = Activity<NetworkWatchActivityAttributes>.activities.filter { !ending.contains($0.id) }
        activity = existing.first { $0.activityState == .active }
        for old in existing where old.id != activity?.id { finish(old) }
        if let activity {
            shown = activity.content.state
            return
        }
        let state = reading()
        do {
            activity = try Activity.request(
                attributes: NetworkWatchActivityAttributes(),
                content: .init(state: state, staleDate: nil))
            shown = state
        } catch {
            Self.log.error("Live Activity: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func stop() {
        manager.stopMonitoringSignificantLocationChanges()
        observation?.cancel()
        observation = nil
        confirmTask?.cancel(); confirmTask = nil
        candidate = nil
        shown = nil
        if let activity { finish(activity) }
        self.activity = nil
        for old in Activity<NetworkWatchActivityAttributes>.activities { finish(old) }
    }

    private func finish(_ old: Activity<NetworkWatchActivityAttributes>) {
        guard ending.insert(old.id).inserted else { return }
        Task {
            await old.end(nil, dismissalPolicy: .immediate)
            ending.remove(old.id)
        }
    }

    private func reading() -> NetworkWatchActivityAttributes.ContentState {
        let sim = radio?.sims.first(where: \.carriesData) ?? radio?.sims.first
        let op = sim.flatMap { settings?.operatorFor(slot: $0.slot) }
        return .init(operatorName: op?.rawValue, operatorColorHex: op?.hex,
                     technology: sim?.technology.rawValue ?? "—")
    }

    /// O operador muda logo que é identificado. Só a tecnologia precisa de 30 s de estabilidade.
    private func sample(_ value: NetworkWatchActivityAttributes.ContentState) {
        guard let activity, var state = shown else { return }
        state.operatorName = value.operatorName
        state.operatorColorHex = value.operatorColorHex
        if value.technology == state.technology {
            candidate = nil
            confirmTask?.cancel()
        } else if candidate?.technology != value.technology {
            candidate = (value.technology, .now)
            confirmTask?.cancel()
            confirmTask = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(Self.confirmDelay + 1)) } catch { return }
                self?.refreshSample()
            }
        } else if let candidate, Date.now.timeIntervalSince(candidate.since) >= Self.confirmDelay {
            state.previousTechnology = state.technology
            state.technology = value.technology
            state.changedAt = .now
            self.candidate = nil
            confirmTask?.cancel()
        }
        guard state != shown else { return }
        shown = state
        Task { await activity.update(.init(state: state, staleDate: nil)) }
    }

    private func refreshSample() {
        guard activity != nil else { return }
        radio?.refresh()
        sample(reading())
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in self.refreshSample() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        Self.log.error("localização: \(error.localizedDescription, privacy: .public)")
    }
}
