import AppIntents
import Foundation

// Usado só pelo GitHub Actions quando o Mac não tem o SDK do iOS 27: substitui, apenas na cópia
// do GitHub, WidgetShared/StartSpeedTestIntent.swift por versões vazias com os mesmos
// inicializadores, para a app compilar e se tirarem as capturas no Simulador do iOS 26 (onde este
// código nunca corre). O código da app no repositório não muda.
@available(iOS 27, *)
struct StartSpeedTestIntent: AppIntent {
    static let title: LocalizedStringResource = "Teste de velocidade"
    static var isDiscoverable: Bool { false }
    @Parameter(title: "Testes") var count: Int
    @Parameter(title: "Intervalo") var interval: Int
    @Parameter(title: "Confirmação", default: "") var approval: String
    init() {}
    init(count: Int, interval: Int, approval: String = "") {
        self.count = count
        self.interval = interval
        self.approval = approval
    }
    func perform() async throws -> some IntentResult { .result() }
}

@available(iOS 27, *)
struct StopSpeedTestIntent: AppIntent {
    static let title: LocalizedStringResource = "Cancelar teste de velocidade"
    static var isDiscoverable: Bool { false }
    @Parameter(title: "Sessão") var token: String
    init() {}
    init(token: String) { self.token = token }
    func perform() async throws -> some IntentResult { .result() }
}
