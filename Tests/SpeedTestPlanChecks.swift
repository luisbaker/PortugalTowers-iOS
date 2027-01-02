import Foundation

/// swiftc PortugalTowers/Features/Speedtest/SpeedTestPlan.swift Tests/SpeedTestPlanChecks.swift -o /tmp/pt-plans
@main
struct SpeedTestPlanChecks {
    static func main() {
        precondition(SpeedTestPlan(count: 0, interval: 60) == .single)
        precondition(SpeedTestPlan(count: 1000, interval: 42) == SpeedTestPlan(count: 999, interval: 0))
        for invalid in ["", " ", "0", "000", "-3", "+10", "9.9", "1a0", "1 0", "1000", "9999"] {
            precondition(SpeedTestPlan.parseCount(invalid) == nil)
        }
        precondition(SpeedTestPlan.parseCount(" 42 ") == 42)
        precondition(SpeedTestPlan(count: 1, interval: 300).estimatedSeconds(secondsPerPhase: 15) == 35)
        precondition(SpeedTestPlan(count: 999, interval: 300).estimatedSeconds(secondsPerPhase: 15) == 35 * 999 + 998 * 300)
        let single = SpeedTestPlan.single
        precondition(single.estimatedBytes(secondsPerPhase: 15, downloadMbps: 100, uploadMbps: 20) == 225_000_000)
        precondition(single.estimatedBytes(secondsPerPhase: 3, downloadMbps: 100, uploadMbps: 20) == 45_000_000)
        precondition(single.estimatedBytes(secondsPerPhase: 0, downloadMbps: 100, uploadMbps: 20) == nil)
        for invalid: Double in [-1, 0, .nan, .infinity, .greatestFiniteMagnitude] {
            precondition(single.estimatedBytes(secondsPerPhase: 15, downloadMbps: invalid, uploadMbps: 2) == nil)
            precondition(single.estimatedBytes(secondsPerPhase: 15, downloadMbps: 8, uploadMbps: invalid) == nil)
        }
        for count in [1, 2, 3, 10, 50, 51, 100, 999] {
            precondition(SpeedTestPlan.parseCount(String(count)) == count)
            for interval in SpeedTestPlan.intervals {
                let plan = SpeedTestPlan(count: count, interval: interval)
                precondition(plan.estimatedBytes(secondsPerPhase: 15, downloadMbps: 100, uploadMbps: 20) == 225_000_000 * Int64(count))
                precondition(plan.estimatedSeconds(secondsPerPhase: 15) == count * 35 + (count - 1) * interval)
                var last: Int64 = 0
                for test in 1...plan.count {
                    for fraction in [0.0, 0.1, 0.5, 0.9, 1.0] {
                        let current = plan.units(test: test, fraction: fraction)
                        precondition(current >= last && current <= plan.totalUnits)
                        last = current
                    }
                    if test < count {
                        for seconds in stride(from: plan.interval, through: 0, by: -1) {
                            let current = plan.units(test: test, fraction: 1, waiting: seconds)
                            precondition(current >= last && current < plan.totalUnits)
                            last = current
                        }
                    }
                    precondition(last == Int64(test * 1000))
                }
                precondition(last == plan.totalUnits)
            }
        }
        print("OK — 64 combinações de séries e intervalos, validação, duração, tráfego e progresso")
    }
}
