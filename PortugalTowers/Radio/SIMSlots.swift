import Foundation

/// O iOS pode omitir temporariamente uma linha sem serviço. Renumerar os restantes
/// cartões faria o SIM 2 herdar o operador escolhido para o SIM 1.
nonisolated struct SIMSlots {
    private let defaults: UserDefaults
    private static let key = "simServiceSlots"
    private static let singleKey = "usageSingleServiceToken"
    private(set) var singleToken: UUID?
    private var positions: [String: Int]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.dictionary(forKey: Self.key) as? [String: Int] ?? [:]
        let valid = saved.values.allSatisfy { (1...max(2, saved.count)).contains($0) }
        positions = valid && Set(saved.values).count == saved.count ? saved : [:]
        if positions.count == 1, let raw = defaults.string(forKey: Self.singleKey) {
            singleToken = UUID(uuidString: raw)
        }
    }

    mutating func update(_ services: Set<String>) -> [(id: String, slot: Int)] {
        // Etiqueta aleatória local. Uma interrupção, uma segunda linha ou uma troca
        // invalidam a continuidade sem guardar o identificador no histórico de consumos.
        if services.count != 1 || services.first?.isEmpty != false {
            if singleToken != nil {
                singleToken = nil
                defaults.removeObject(forKey: Self.singleKey)
            }
        } else if singleToken == nil || Set(positions.keys) != services {
            let token = UUID()
            singleToken = token
            defaults.set(token.uuidString, forKey: Self.singleKey)
        }
        guard !services.isEmpty else { return [] }
        let previous = positions
        positions = positions.filter { services.contains($0.key) }
        var available = 1
        for id in services.sorted() where positions[id] == nil {
            while positions.values.contains(available) { available += 1 }
            positions[id] = available
        }
        // A associação entre chaves de serviço e posições é local. Não identifica o titular
        // nem confirma o operador e é reavaliada quando o iOS apresenta outras chaves.
        if positions != previous { defaults.set(positions, forKey: Self.key) }
        return positions.map { (id: $0.key, slot: $0.value) }.sorted { $0.slot < $1.slot }
    }
}
