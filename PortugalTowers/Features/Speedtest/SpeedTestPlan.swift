import Foundation

/// Uma série iniciada pelo utilizador. O limite coincide com a capacidade do histórico local.
nonisolated struct SpeedTestPlan: Equatable, Sendable {
    static let single = SpeedTestPlan(count: 1, interval: 0)
    static let seriesCounts = 2...50
    static let intervals = [0, 5, 10, 15, 30, 60, 120, 300]

    let count: Int
    let interval: Int
    var isSeries: Bool { count > 1 }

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
