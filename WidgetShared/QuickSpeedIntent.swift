import ActivityKit
import AppIntents
import Foundation

nonisolated struct QuickSpeedAttributes: ActivityAttributes {
    let token: String

    struct ContentState: Codable, Hashable, Sendable {
        var title: String
        var subtitle: String
        var fraction: Double
        var finished = false
    }
}

/// O iOS 26 permite que uma ação iniciada pelo utilizador apresente uma atividade
/// sem abrir a app. A atividade não prolonga o tempo de execução do teste curto.
struct QuickSpeedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Medir velocidade na rede ativa"
    static var supportedModes: IntentModes { .background }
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
        if #unavailable(iOS 27) {
            if CarModeModel.active != nil {
                if let ticket = await WidgetSpeedRunner.prepare(count: count, interval: interval, approval: approval),
                   !WidgetSpeedRunner.startInCar(ticket, count: count, interval: interval) {
                    WidgetSpeedRunner.cancel(ticket.token, expired: false)
                }
            } else if approval.isEmpty {
                await QuickSpeedSession.run(count: count, interval: interval)
            }
        }
        #endif
        return .result()
    }
}

struct StopQuickSpeedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Parar o teste rápido"
    static var supportedModes: IntentModes { .background }
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Sessão", default: "") var token: String

    init() {}
    init(token: String) { self.token = token }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !PT_WIDGET
        await QuickSpeedSession.stop(token: token)
        #endif
        return .result()
    }
}

#if !PT_WIDGET
@MainActor
private enum QuickSpeedSession {
    typealias Panel = Activity<QuickSpeedAttributes>
    private static var current: String?

    static func stop(token: String) async {
        // Um botão antigo nunca deve cancelar uma medição nova.
        if let current, token.isEmpty || current == token {
            WidgetSpeedRunner.stop()
        } else {
            if !token.isEmpty { WidgetSpeedRunner.cancel(token, expired: false) }
            for panel in Panel.activities where token.isEmpty || panel.attributes.token == token {
                await panel.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    static func run(count: Int, interval: Int) async {
        guard current == nil, !Task.isCancelled else { return }
        let token = UUID().uuidString
        current = token
        defer { current = nil }
        for stale in Panel.activities { await stale.end(nil, dismissalPolicy: .immediate) }
        guard !Task.isCancelled else { return }

        let initial = QuickSpeedAttributes.ContentState(title: String(localized: "Teste na rede ativa"),
                                                        subtitle: String(localized: "A preparar…"), fraction: 0)
        let progress = Progress(totalUnitCount: 1)
        // O utilizador pode ter desativado as atividades em direto.
        let panel = try? Panel.request(attributes: .init(token: token),
                                       content: .init(state: initial, staleDate: .now.addingTimeInterval(30)))
        var last: QuickSpeedAttributes.ContentState?
        var pending: Task<Void, Never>?
        await WidgetSpeedRunner.run(count: count, interval: interval, progress: progress, short: true) { title, subtitle in
            guard let panel else { return }
            let state = QuickSpeedAttributes.ContentState(title: title, subtitle: subtitle,
                                                          fraction: progress.fractionCompleted)
            last = state
            // Serializar os envios para uma leitura atrasada nunca substituir o resultado.
            pending = Task { [previous = pending] in
                await previous?.value
                await panel.update(.init(state: state, staleDate: .now.addingTimeInterval(30)))
            }
        }
        await pending?.value
        guard let panel else { return }
        var final = last ?? .init(title: String(localized: "Teste indisponível"), subtitle: String(localized: "Tenta novamente."), fraction: 0)
        if Task.isCancelled {
            final = .init(title: String(localized: "Teste interrompido"), subtitle: String(localized: "A ação terminou."), fraction: 0)
        }
        final.finished = true
        await panel.end(.init(state: final, staleDate: nil), dismissalPolicy: .after(.now.addingTimeInterval(15)))
    }
}
#endif
