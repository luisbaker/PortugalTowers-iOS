import Foundation

/// As duas linhas da atividade de sistema têm pouco espaço, sobretudo na Dynamic Island.
nonisolated struct SpeedTestPanel: Equatable, Sendable {
    enum Stage: Sendable { case ping, download, upload, result }

    let title: String
    let subtitle: String
    private let liveStage: Stage?

    /// `locale` só decide o separador decimal; os textos vêm do catálogo na língua do iPhone.
    init(_ stage: Stage, test: Int, plan: SpeedTestPlan, ping: Double? = nil,
         download: Double? = nil, upload: Double? = nil, waiting: Int? = nil, locale: Locale = .current) {
        let counter = plan.isSeries ? "\(test)/\(plan.count) · " : ""
        let latency = String(localized: "Ping \(Self.latency(ping, locale: locale)) ms")
        switch stage {
        case .ping:
            title = plan.isSeries ? String(localized: "Teste \(test) de \(plan.count)") : String(localized: "Teste de velocidade")
            subtitle = String(localized: "A medir a latência")
            liveStage = nil
        case .download, .upload:
            let speed = stage == .download ? download : upload
            let value = Self.speed(speed, locale: locale)
            if stage == .download {
                title = speed == nil ? String(localized: "Download") : String(localized: "Download \(value) Mbps")
            } else {
                title = speed == nil ? String(localized: "Upload") : String(localized: "Upload \(value) Mbps")
            }
            subtitle = counter + latency
            liveStage = speed == nil ? nil : stage
        case .result:
            title = waiting.map { "\(latency) · \($0) s" } ?? counter + latency
            subtitle = String(localized: "↓\(Self.speed(download, locale: locale)) · ↑\(Self.speed(upload, locale: locale)) Mbps")
            liveStage = nil
        }
    }

    /// Uma casa decimal abaixo de 100 Mbps, sem separador de milhares ("88,4", "1200").
    static func speed(_ value: Double?, locale: Locale = .current) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return value.formatted(.number.precision(.fractionLength(value < 100 ? 1 : 0)).grouping(.never).locale(locale))
    }

    static func latency(_ value: Double?, locale: Locale = .current) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0)).grouping(.never).locale(locale))
    }

    /// O motor mede a cada 280 ms. Atualiza o texto no máximo uma vez por segundo
    /// durante a mesma transferência, sem atrasar o início de uma fase ou a pausa.
    struct Stream {
        private(set) var current: SpeedTestPanel
        private var lastChange: ContinuousClock.Instant?

        private let locale: Locale

        init(plan: SpeedTestPlan, locale: Locale = .current) {
            self.locale = locale
            current = SpeedTestPanel(.ping, test: 1, plan: plan, locale: locale)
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
