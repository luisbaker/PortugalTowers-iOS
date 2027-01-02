import Foundation

/// Um teste avulso ou uma série iniciada pelo utilizador.
nonisolated struct SpeedTestPlan: Equatable, Sendable {
    static let single = SpeedTestPlan(count: 1, interval: 0)
    static let seriesCounts = 1...999
    static let intervals = [0, 5, 10, 15, 30, 60, 120, 300]

    let count: Int
    let interval: Int
    var isSeries: Bool { count > 1 }

    /// Rejeita uma entrada inválida por inteiro. Colar 1000 nunca deve iniciar 100 ou 999 testes.
    static func parseCount(_ text: String) -> Int? {
        let digits = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...3).contains(digits.utf8.count),
              digits.utf8.allSatisfy({ (48...57).contains($0) }),
              let value = Int(digits), seriesCounts.contains(value) else { return nil }
        return value
    }

    func estimatedSeconds(secondsPerPhase: Int) -> Int {
        (2 * secondsPerPhase + 5) * count + (count - 1) * interval
    }

    /// Mbps decimais. A latência e as pausas acrescentam tempo, sem tráfego de medição.
    func estimatedBytes(secondsPerPhase: Int, downloadMbps: Double, uploadMbps: Double) -> Int64? {
        guard secondsPerPhase > 0, downloadMbps > 0, uploadMbps > 0 else { return nil }
        let bytes = (downloadMbps + uploadMbps) * 125_000 * Double(secondsPerPhase) * Double(count)
        guard bytes.isFinite, bytes >= 1, bytes < Double(Int64.max) else { return nil }
        return Int64(bytes.rounded())
    }

    init(count: Int, interval: Int) {
        self.count = min(max(count, 1), Self.seriesCounts.upperBound)
        self.interval = self.count > 1 && Self.intervals.contains(interval) ? interval : 0
    }

    /// Um teste ocupa 1000 unidades. A pausa entre medições também comunica progresso ao iOS.
    var totalUnits: Int64 { Int64(count * 1000) }

    func units(test: Int, fraction: Double, waiting: Int? = nil) -> Int64 {
        let hasPause = test < count && interval > 0
        let phaseUnits = hasPause ? 900 : 1000
        var value = (test - 1) * 1000 + Int(min(max(fraction, 0), 1) * Double(phaseUnits))
        if hasPause, let waiting { value += 100 * (interval - waiting) / interval }
        return max(0, min(totalUnits, Int64(value)))
    }
}
