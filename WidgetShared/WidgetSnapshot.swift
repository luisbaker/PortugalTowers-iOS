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
        // A confirmação segue a autorização de origem mesmo se aparecer noutro widget.
        var trip: String?

        func accepts(_ approval: String, for trip: String?, count: Int, interval: Int) -> Bool {
            !approval.isEmpty && token == approval && self.trip == trip &&
                self.count == count && self.interval == interval
        }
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
    // Chave efémera de uma viagem autorizada. Só é válida com o Modo carro aberto na app.
    var carTrip: String?
    var carPlan: CarPlan?

    /// Escolhas curtas para os dois botões do painel. Um teste avulso não tem pausa.
    struct CarPlan: Codable, Equatable, Sendable {
        static let counts = [1, 2, 3, 5, 10]
        static let pauses = [15, 30, 60, 120, 300]
        var count = 1
        var pause = 60
        var interval: Int { count == 1 ? 0 : pause }

        mutating func advance(count changeCount: Bool) {
            if changeCount { count = Self.counts.first { $0 > count } ?? 1 }
            else { pause = Self.pauses.first { $0 > pause } ?? 15 }
        }

        func matches(count: Int, interval: Int) -> Bool {
            self.count == count && self.interval == interval &&
                Self.counts.contains(count) && Self.pauses.contains(pause)
        }
    }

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
