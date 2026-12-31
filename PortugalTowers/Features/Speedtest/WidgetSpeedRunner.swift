import CoreLocation
import Foundation

/// Durante uma viagem o Modo carro gere o teste. Fora dela, o intent aguarda o motor até ao fim.
@MainActor
enum WidgetSpeedRunner {
    struct Ticket: Sendable {
        let token: String
        let wifi: Bool
        let plan: SpeedTestPlan
    }

    private static var pending: String?
    private static var active: String?
    private static var activeRunID: UUID?
    private static var model: SpeedTestModel { AppServices.speedTest }
    private static var radio: RadioStatus { AppServices.radio }

    private static func waitForNetwork() async -> Bool {
        for _ in 0..<30 where radio.dataPath == .none {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return false }
        }
        return !Task.isCancelled && (radio.dataPath == .wifi || radio.dataPath == .cellular)
    }

    /// Confirma no próprio widget a rede Wi-Fi e qualquer série (pode gastar muitos dados).
    static func prepare(count: Int, interval: Int, approval: String, trip: String? = nil) async -> Ticket? {
        let tripStarted = CarModeModel.active?.startedAt
        let connected = await waitForNetwork()
        guard active == nil, pending == nil, !Task.isCancelled,
              tripStarted == CarModeModel.active?.startedAt else { return nil }
        // A rede pode demorar a chegar. Entretanto, a pessoa pode ter mudado a
        // série ou retirado a autorização ao widget sem sair do Modo carro.
        if let trip, !CarWidgetTrip.matches(trip, count: count, interval: interval) { return nil }
        guard !model.isBusy else { message(String(localized: "Já há um teste a decorrer")); return nil }
        guard connected else { message(String(localized: "Sem rede disponível")); return nil }
        let plan = SpeedTestPlan(count: count, interval: interval)
        guard plan.count == count else { message(String(localized: "Escolhe entre 1 e 999 testes")); return nil }
        let wifi = radio.dataPath == .wifi
        let proposal = WidgetSnapshot.read().confirmation
        if !approval.isEmpty {
            guard let proposal, proposal.accepts(approval, for: trip, count: plan.count,
                                                 interval: plan.interval) else { return nil }
            guard proposal.expires > .now, proposal.wifi == wifi else {
                message(String(localized: "Confirma de novo a rede"))
                return nil
            }
        } else if wifi || plan.isSeries {
            WidgetUpdates.shared.publish(.speed) {
                $0.run = nil
                $0.speedMessage = nil
                $0.confirmation = .init(token: UUID().uuidString, count: plan.count, interval: plan.interval,
                                        wifi: wifi, expires: .now.addingTimeInterval(60), trip: trip)
            }
            return nil
        }
        let ticket = Ticket(token: UUID().uuidString, wifi: wifi, plan: plan)
        pending = ticket.token
        return ticket
    }

    /// Devolve false só quando o intent deve seguir o fluxo normal, fora de uma viagem.
    /// O Modo carro já tem GPS e uma atividade em direto. O teste pertence a essa viagem.
    static func startInCar(_ ticket: Ticket, count: Int, interval: Int) -> Bool {
        guard let car = CarModeModel.active, car.isRunning else { return false }
        guard pending == ticket.token else { return true }
        pending = nil
        let status = AppServices.location.authorization
        guard status == .authorizedAlways || status == .authorizedWhenInUse else {
            message(String(localized: "Localização desativada"))
            return true
        }
        guard active == nil, !model.isBusy, !Task.isCancelled,
              ticket.plan == SpeedTestPlan(count: count, interval: interval),
              radio.dataPath == (ticket.wifi ? .wifi : .cellular) else {
            message(String(localized: "Teste não iniciado"))
            return true
        }
        car.runSpeedTest(ticket.plan)
        if !car.ownsTest || !model.isBusy { message(String(localized: "Teste não iniciado")) }
        return true
    }

    static func stop() {
        if let active { cancel(active, expired: false) }
    }

    static func unavailable(_ token: String) {
        if pending == token {
            pending = nil
            message(String(localized: "O iOS não iniciou o teste"))
        } else if active == token {
            cancel(token, expired: true)
        }
    }

    static func cancel(_ token: String, expired: Bool) {
        if let car = CarModeModel.active, car.ownsTest, token == model.runID.uuidString {
            car.stopSpeedTest()
        } else if active == token, activeRunID == model.runID {
            if expired { model.expireWidgetTest() } else { model.stop() }
        } else if pending == token {
            pending = nil
            message(String(localized: "Teste cancelado"))
        } else {
            WidgetUpdates.shared.publish(.speed) {
                if $0.confirmation?.token == token { $0.confirmation = nil }
                if $0.run?.token == token { $0.run = nil }
            }
        }
    }

    private static func message(_ text: String?) {
        // Um segundo toque não deve apagar a ação Parar de uma viagem em curso.
        guard !model.isBusy || CarModeModel.active?.ownsTest != true else { return }
        WidgetUpdates.shared.publish(.speed) {
            $0.confirmation = nil
            $0.run = nil
            $0.speedMessage = text
        }
    }

    static func run(count: Int, interval: Int, progress: Progress, short: Bool, ticket: Ticket? = nil,
                    display: (@MainActor (String, String) -> Void)? = nil) async {
        if let ticket {
            guard pending == ticket.token else { return }
            pending = nil
        } else {
            guard short, await waitForNetwork() else {
                display?(String(localized: "Sem ligação"), String(localized: "Verifica a rede."))
                if active == nil { message(String(localized: "Sem rede disponível")) }
                return
            }
        }
        guard active == nil, !model.isBusy else {
            display?(String(localized: "Já há um teste a decorrer"), String(localized: "Aguarda o resultado."))
            if active == nil { message(String(localized: "Já há um teste a decorrer")) }
            return
        }
        guard CarModeModel.active == nil, !Task.isCancelled, !progress.isCancelled,
              (radio.dataPath == .cellular || radio.dataPath == .wifi),
              ticket == nil || ticket?.wifi == (radio.dataPath == .wifi) else {
            message(String(localized: "Teste não iniciado"))
            display?(String(localized: "Teste não iniciado"), String(localized: "Confirma a rede."))
            return
        }
        let plan = SpeedTestPlan(count: short ? min(count, 2) : count, interval: short ? 0 : interval)
        let token = ticket?.token ?? UUID().uuidString
        let previousDuration = model.durationSeconds
        active = token
        if short { model.durationSeconds = 3 }
        defer {
            model.durationSeconds = previousDuration
            active = nil
            activeRunID = nil
        }
        let report = progressReporter(plan: plan, token: token, short: short)
        model.start(radio: radio, settings: AppServices.settings, location: AppServices.location,
                    plan: plan, intent: progress, onPanel: { title, subtitle in
            display?(title, subtitle)
            report()
        })
        let runID = model.runID
        activeRunID = runID
        let watchdog = Task {
            let start = ContinuousClock.now
            while !Task.isCancelled {
                if progress.isCancelled || (short && start.duration(to: .now) >= .seconds(25)) {
                    cancel(token, expired: true)
                    return
                }
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
        }
        await withTaskCancellationHandler {
            await model.waitForCompletion()
        } onCancel: {
            Task { @MainActor in cancel(token, expired: true) }
        }
        watchdog.cancel()
        guard model.runID == runID else { return }
        finish(plan: plan, display: display)
    }

    /// Na viagem usa o identificador do próprio motor, incluindo nos testes iniciados no iPhone.
    static func progressReporter(plan: SpeedTestPlan, token: String? = nil, short: Bool = false) -> @MainActor () -> Void {
        var previousPhase: SpeedTestModel.Phase?
        var lastSaved = Date.distantPast
        var lastTest = 0
        return {
            let phase = model.phase
            let changed = previousPhase != phase || model.currentTest != lastTest
            guard changed || Date.now.timeIntervalSince(lastSaved) >= 10 else { return }
            previousPhase = phase
            lastSaved = .now
            lastTest = model.currentTest
            let expiry = short ? 32 : max(90, (phase == .done ? plan.interval : 0) + 60)
            let label: String
            switch phase {
            case .download: label = String(localized: "Download")
            case .upload: label = String(localized: "Upload")
            case .done: label = model.currentTest < plan.count ? String(localized: "Intervalo") : String(localized: "A concluir")
            default: label = String(localized: "Latência")
            }
            WidgetUpdates.shared.publish(.speed, reload: changed) {
                $0.confirmation = nil
                $0.speedMessage = nil
                $0.run = .init(token: token ?? model.runID.uuidString, test: model.currentTest, count: plan.count, label: label,
                               expires: .now.addingTimeInterval(TimeInterval(expiry)))
            }
        }
    }

    static func finish(plan: SpeedTestPlan, display: (@MainActor (String, String) -> Void)? = nil) {
        let completed = model.completedTests
        if completed == plan.count {
            message(plan.isSeries ? String(localized: "Série concluída · \(completed)/\(plan.count)") : nil)
            let last = SpeedTestPanel(.result, test: completed, plan: plan, ping: model.pingMs,
                                      download: model.downloadMbps, upload: model.uploadMbps)
            display?(last.title, last.subtitle)
        } else {
            let text = plan.isSeries ? String(localized: "Série parada · \(completed)/\(plan.count)") : String(localized: "Teste interrompido")
            message(text)
            display?(text, String(localized: "Verifica a ligação."))
        }
    }
}
