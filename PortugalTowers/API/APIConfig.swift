import Foundation

nonisolated enum APIConfig {
    static let baseURL = URL(string: "https://portugaltowers.eu")!

    /// Segredo HMAC partilhado, injetado a partir de Config/Secrets.xcconfig.
    /// Vazio numa build sem esse ficheiro: os pedidos assinados vão dar 401.
    static var appSecret: String {
        (Bundle.main.object(forInfoDictionaryKey: "PTAppSecret") as? String) ?? ""
    }

    static var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
    }
}
