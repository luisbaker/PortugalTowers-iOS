import Foundation

/// swiftc PortugalTowers/Features/Speedtest/SpeedTestPlan.swift Tests/SpeedTestPlanChecks.swift -o /tmp/pt-plans
@main
struct SpeedTestPlanChecks {
    static func main() {
        precondition(SpeedTestPlan(count: 0, interval: 60) == .single)
        precondition(SpeedTestPlan(count: 1000, interval: 42) == SpeedTestPlan(count: 50, interval: 0))
        for count in [1, 2, 3, 10, 50] {
            for interval in SpeedTestPlan.intervals {
                let plan = SpeedTestPlan(count: count, interval: interval)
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
        print("OK — 40 combinações de séries e intervalos, limites e progresso")
    }
}
