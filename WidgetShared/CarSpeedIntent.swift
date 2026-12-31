import AppIntents
import Foundation

/// O botão não abre a app. Só uma sessão iniciada e autorizada no iPhone pode aceitar a ação.
struct CarSpeedIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Teste de velocidade"
    static var supportedModes: IntentModes { .background }
    static var isDiscoverable: Bool { false }
    static var authenticationPolicy: IntentAuthenticationPolicy { .alwaysAllowed }

    @Parameter(title: "Sessão") var trip: String
    @Parameter(title: "Testes") var count: Int
    @Parameter(title: "Intervalo") var interval: Int
    @Parameter(title: "Confirmação", default: "") var approval: String

    init() {}
    init(trip: String, count: Int, interval: Int, approval: String = "") {
        self.trip = trip
        self.count = count
        self.interval = interval
        self.approval = approval
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !PT_WIDGET
        guard CarWidgetTrip.matches(trip, count: count, interval: interval),
              let ticket = await WidgetSpeedRunner.prepare(count: count, interval: interval, approval: approval, trip: trip)
        else { return .result() }
        guard !Task.isCancelled, CarWidgetTrip.matches(trip, count: count, interval: interval),
              WidgetSpeedRunner.startInCar(ticket, count: count, interval: interval) else {
            WidgetSpeedRunner.cancel(ticket.token, expired: false)
            return .result()
        }
        #endif
        return .result()
    }
}

/// Alterar a série nunca inicia o motor nem renova a autorização de uma viagem.
struct AdjustCarSpeedIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Série automática"
    static var supportedModes: IntentModes { .background }
    static var isDiscoverable: Bool { false }
    static var authenticationPolicy: IntentAuthenticationPolicy { .alwaysAllowed }

    @Parameter(title: "Sessão") var trip: String
    @Parameter(title: "Testes") var changeCount: Bool

    init() {}
    init(trip: String, changeCount: Bool) {
        self.trip = trip
        self.changeCount = changeCount
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !PT_WIDGET
        if !Task.isCancelled { CarWidgetTrip.advance(trip, count: changeCount) }
        #endif
        return .result()
    }
}

#if !PT_WIDGET
@MainActor
enum CarWidgetTrip {
    private static weak var owner: CarModeModel?
    private static var token: String?

    static func permits(_ value: String) -> Bool {
        guard let owner, owner === CarModeModel.active, owner.isRunning else { return false }
        return token == value && !value.isEmpty
    }

    static var current: String? {
        guard let token, permits(token) else { return nil }
        return token
    }

    static func matches(_ value: String, count: Int, interval: Int) -> Bool {
        permits(value) && owner?.carPlan.matches(count: count, interval: interval) == true
    }

    static func advance(_ value: String, count: Bool) {
        guard permits(value), let owner, !owner.speedTest.isBusy else { return }
        var plan = owner.carPlan
        plan.advance(count: count)
        configure(plan, for: owner)
    }

    static func configure(_ plan: WidgetSnapshot.CarPlan, for car: CarModeModel) {
        guard let current, owner === car, !car.speedTest.isBusy,
              plan.matches(count: plan.count, interval: plan.interval), plan != car.carPlan else { return }
        car.carPlan = plan
        WidgetUpdates.shared.publish(.speed) {
            guard $0.carTrip == current else { return }
            $0.confirmation = nil
            $0.carPlan = plan
            $0.speedMessage = nil
        }
    }

    static func set(_ enabled: Bool, for car: CarModeModel) {
        if enabled {
            guard car.isRunning, car === CarModeModel.active else { return }
            owner = car
            token = UUID().uuidString
        } else {
            guard owner == nil || owner === car else { return }
            owner = nil
            token = nil
        }
        let current = token
        WidgetUpdates.shared.publish(.speed) {
            if !enabled || $0.carTrip != current { $0.confirmation = nil }
            $0.carTrip = current
            $0.carPlan = enabled ? car.carPlan : nil
        }
    }
}
#endif
