import AppIntents
import Foundation

/// O processo da app tem o motor, as preferências e o histórico. Não precisa de apresentar uma janela.
@available(iOS 27, *)
struct StartSpeedTestIntent: LongRunningIntent, CancellableIntent {
    static let title: LocalizedStringResource = "Teste de velocidade"
    static var supportedModes: IntentModes { .background }
    static var allowedExecutionTargets: IntentExecutionTargets { .main }
    static var isDiscoverable: Bool { false }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }

    @Parameter(title: "Testes") var count: Int
    @Parameter(title: "Intervalo") var interval: Int
    @Parameter(title: "Confirmação", default: "") var approval: String

    init() {}
    init(count: Int, interval: Int, approval: String = "") {
        self.count = count
        self.interval = interval
        self.approval = approval
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !PT_WIDGET
        if let ticket = await WidgetSpeedRunner.prepare(count: count, interval: interval, approval: approval) {
            if WidgetSpeedRunner.startInCar(ticket, count: count, interval: interval) { return .result() }
            do {
                try await performBackgroundTask {
                    await WidgetSpeedRunner.run(count: count, interval: interval, progress: progress,
                                                short: false, ticket: ticket)
                } onCancel: { reason in
                    Task { @MainActor in
                        WidgetSpeedRunner.cancel(ticket.token, expired: reason != .userCancelled)
                    }
                }
            } catch {
                WidgetSpeedRunner.unavailable(ticket.token)
                throw error
            }
        }
        #endif
        return .result()
    }
}

@available(iOS 27, *)
struct StopSpeedTestIntent: AppIntent {
    static let title: LocalizedStringResource = "Cancelar teste de velocidade"
    static var supportedModes: IntentModes { .background }
    static var allowedExecutionTargets: IntentExecutionTargets { .main }
    static var isDiscoverable: Bool { false }
    @Parameter(title: "Sessão") var token: String
    init() {}
    init(token: String) { self.token = token }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !PT_WIDGET
        WidgetSpeedRunner.cancel(token, expired: false)
        #endif
        return .result()
    }
}
