import AppIntents

/// O botão na atividade só pode terminar a sessão em que foi apresentado.
struct StopNetworkWatchIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Parar monitorização da rede"
    static var supportedModes: IntentModes { .background }
    static var isDiscoverable: Bool { false }
    static var authenticationPolicy: IntentAuthenticationPolicy { .alwaysAllowed }

    @Parameter(title: "Sessão") var activityID: String

    init() {}
    init(activityID: String) { self.activityID = activityID }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !PT_WIDGET
        await NetworkWatch.shared.stopFromActivity(id: activityID)
        #endif
        return .result()
    }
}
