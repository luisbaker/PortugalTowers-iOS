import Foundation

/// As duas linhas da atividade de sistema têm pouco espaço, sobretudo na Dynamic Island.
nonisolated struct SpeedTestPanel: Equatable, Sendable {
    enum Stage: Sendable { case ping, download, upload, result }

    let title: String
    let subtitle: String
    private let liveStage: Stage?

    init(_ stage: Stage, test: Int, plan: SpeedTestPlan, ping: Double? = nil,
         download: Double? = nil, upload: Double? = nil, waiting: Int? = nil) {
        let counter = plan.isSeries ? "\(test)/\(plan.count) · " : ""
        let latency = "Ping \(Self.latency(ping)) ms"
        switch stage {
        case .ping:
            title = plan.isSeries ? "Teste \(test) de \(plan.count)" : "Teste de velocidade"
            subtitle = "A medir a latência"
            liveStage = nil
        case .download, .upload:
            let speed = stage == .download ? download : upload
            let label = stage == .download ? "Download" : "Upload"
            title = speed == nil ? label : "\(label) \(Self.speed(speed)) Mbps"
            subtitle = counter + latency
            liveStage = speed == nil ? nil : stage
        case .result:
            title = waiting.map { "\(latency) · \($0) s" } ?? counter + latency
            subtitle = "↓\(Self.speed(download)) · ↑\(Self.speed(upload)) Mbps"
            liveStage = nil
        }
    }

    static func speed(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return String(format: value < 100 ? "%.1f" : "%.0f", value).replacingOccurrences(of: ".", with: ",")
    }

    static func latency(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return String(format: "%.0f", value)
    }

    /// O motor mede a cada 280 ms. Atualiza o texto no máximo uma vez por segundo
    /// durante a mesma transferência, sem atrasar o início de uma fase ou a pausa.
    struct Stream {
        private(set) var current: SpeedTestPanel
        private var lastChange: ContinuousClock.Instant?

        init(plan: SpeedTestPlan) {
            current = SpeedTestPanel(.ping, test: 1, plan: plan)
        }

        mutating func receive(_ next: SpeedTestPanel, now: ContinuousClock.Instant = .now) -> Bool {
            guard current != next else { return false }
            if let stage = next.liveStage, stage == current.liveStage, let lastChange,
               lastChange.duration(to: now) < .seconds(1) { return false }
            current = next
            lastChange = now
            return true
        }
    }
}
