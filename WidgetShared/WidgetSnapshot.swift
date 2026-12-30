import Foundation

/// Apenas resumos, sem coordenadas, identificadores de SIM ou histórico.
nonisolated struct WidgetSnapshot: Codable, Equatable, Sendable {
    enum Kind: String, CaseIterable {
        case speed = "PortugalTowers.Speed"
        case towers = "PortugalTowers.Towers"
        case nearby = "PortugalTowers.Nearby"
    }
    struct Result: Codable, Equatable, Sendable {
        let date: Date
        let download: Double
        let upload: Double
        let ping: Double
        let network: String?
    }
    struct Nearby: Codable, Equatable, Sendable {
        let date: Date
        let network: String
        let close: Int
        let area: Int
        let nearestMeters: Int?
        var towers: [Tower]?
    }

    struct Tower: Codable, Equatable, Identifiable, Sendable {
        let id: Int
        let meters: Int
        let shared: Bool
    }
    struct Confirmation: Codable, Equatable, Sendable {
        let token: String
        let count: Int
        let interval: Int
        let wifi: Bool
        let expires: Date
    }

    struct Run: Codable, Equatable, Sendable {
        let token: String
        let test: Int
        let count: Int
        let label: String
        let expires: Date
    }

    var speed: Result?
    var total: Int?
    var totalDate: Date?
    var mapped: Int?
    var mappedDate: Date?
    var nearby: Nearby?
    var selectedNetwork: String?
    var nearbyMessage: String?
    var nationalMessage: String?
    var confirmation: Confirmation?
    var run: Run?
    var speedMessage: String?

    private static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.bakertelekom.portugaltowers")?
            .appending(path: "widgets-v1.json")
    }

    static func read() -> Self {
        guard let url, let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return snapshot
    }

    /// O botão de atualização e o motor podem escrever ao mesmo tempo, em processos diferentes.
    /// A escrita atómica protege também as leituras feitas durante a renderização.
    static func modify(_ body: (inout Self) -> Void) throws {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { file in
            do {
                let old = FileManager.default.fileExists(atPath: file.path)
                    ? try JSONDecoder().decode(Self.self, from: Data(contentsOf: file)) : Self()
                var next = old
                body(&next)
                guard old != next else { return }
                try JSONEncoder().encode(next).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch { writeError = error }
        }
        if let coordinationError { throw coordinationError }
        if let writeError { throw writeError }
    }
}
