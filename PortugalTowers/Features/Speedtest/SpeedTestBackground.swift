import BackgroundTasks
import Foundation
import Observation

/// Na app o iOS gere uma BGContinuedProcessingTask. No widget o próprio intent
/// mantém a execução e recebe o progresso, sem submeter uma tarefa de primeiro plano.
@MainActor @Observable
final class SpeedTestBackground {
    enum State { case idle, requesting, running, foregroundOnly }
    static let shared = SpeedTestBackground()
    private(set) var state: State = .idle

    private let identifier = (Bundle.main.bundleIdentifier ?? "com.bakertelekom.portugaltowers") + ".speedtest"
    @ObservationIgnored private var registered = false
    @ObservationIgnored private var task: BGContinuedProcessingTask?
    @ObservationIgnored private var expiration: (() -> Void)?
    @ObservationIgnored private var plan = SpeedTestPlan.single
    @ObservationIgnored private var reported: Int64 = 0
    @ObservationIgnored private var panel = SpeedTestPanel.Stream(plan: .single)
    @ObservationIgnored private var intentProgress: Progress?
    @ObservationIgnored private var onPanel: (@MainActor (String, String) -> Void)?

    private init() {
        registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                guard let self, self.state == .requesting, let continued = task as? BGContinuedProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                self.attach(continued)
            }
        }
    }

    func begin(_ plan: SpeedTestPlan, inCar: Bool, intent: Progress?, onPanel: (@MainActor (String, String) -> Void)?,
               onExpiration: @escaping () -> Void) {
        self.plan = plan
        reported = 0
        panel = SpeedTestPanel.Stream(plan: plan)
        // O Modo carro gere a sua sessão de localização e a sua atividade em direto.
        self.onPanel = onPanel
        if inCar {
            state = .running
            return
        }
        if let intent {
            intentProgress = intent
            intent.totalUnitCount = plan.totalUnits
            intent.completedUnitCount = 0
            state = .running
            send(panel.current)
            return
        }
        guard registered else { state = .foregroundOnly; return }
        self.expiration = onExpiration
        state = .requesting
        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: panel.current.title,
                                                       subtitle: panel.current.subtitle)
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            state = .foregroundOnly
            expiration = nil
        }
    }

    private func attach(_ continued: BGContinuedProcessingTask) {
        task = continued
        let identity = ObjectIdentifier(continued)
        continued.expirationHandler = { [weak self] in
            Task { @MainActor in
                guard let self, let current = self.task, ObjectIdentifier(current) == identity else { return }
                self.expiration?()
                self.finish(success: false)
            }
        }
        continued.progress.totalUnitCount = plan.totalUnits
        continued.progress.completedUnitCount = reported
        continued.updateTitle(panel.current.title, subtitle: panel.current.subtitle)
        state = .running
    }

    func update(test: Int, fraction: Double, waiting: Int?, display: SpeedTestPanel) {
        guard state == .requesting || state == .running else { return }
        // Reservar a última unidade para a gravação do resultado e a conclusão da tarefa.
        let units = min(plan.totalUnits - 1, plan.units(test: test, fraction: fraction, waiting: waiting))
        if units > reported {
            reported = units
            task?.progress.completedUnitCount = units
            intentProgress?.completedUnitCount = units
        }
        if panel.receive(display) { send(display) }
    }

    private func send(_ display: SpeedTestPanel) {
        task?.updateTitle(display.title, subtitle: display.subtitle)
        intentProgress?.localizedDescription = display.title
        intentProgress?.localizedAdditionalDescription = display.subtitle
        onPanel?(display.title, display.subtitle)
    }

    func finish(success: Bool) {
        if state == .requesting { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier) }
        if let task {
            task.expirationHandler = nil
            if success { task.progress.completedUnitCount = plan.totalUnits }
            task.setTaskCompleted(success: success)
        }
        task = nil
        if success { intentProgress?.completedUnitCount = plan.totalUnits }
        intentProgress = nil
        onPanel = nil
        expiration = nil
        state = .idle
    }
}
