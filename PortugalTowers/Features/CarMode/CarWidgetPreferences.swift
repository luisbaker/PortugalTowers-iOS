import Foundation

/// Preferências privadas da app. A chave da viagem e as confirmações de
/// testes pertencem à sessão em curso e nunca são restauradas daqui.
struct CarWidgetPreferences {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var allowsLockedTests: Bool {
        get { defaults.bool(forKey: "carWidget.allowWhileLocked") }
        nonmutating set { defaults.set(newValue, forKey: "carWidget.allowWhileLocked") }
    }

    var plan: WidgetSnapshot.CarPlan {
        get {
            guard let data = defaults.data(forKey: "carWidget.plan"),
                  let plan = try? JSONDecoder().decode(WidgetSnapshot.CarPlan.self, from: data),
                  plan.matches(count: plan.count, interval: plan.interval) else { return .init() }
            return plan
        }
        nonmutating set {
            guard newValue.matches(count: newValue.count, interval: newValue.interval),
                  let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: "carWidget.plan")
        }
    }
}
