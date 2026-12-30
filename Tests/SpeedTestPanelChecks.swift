import Foundation

/// swiftc PortugalTowers/Features/Speedtest/{SpeedTestPlan,SpeedTestPanel}.swift Tests/SpeedTestPanelChecks.swift -o /tmp/pt-panel
@main
struct SpeedTestPanelChecks {
    static func main() {
        // Os textos ficam em português (sem catálogo, String(localized:) devolve a chave);
        // o locale fixo garante a vírgula decimal em qualquer Mac.
        let pt = Locale(identifier: "pt_PT")
        let plan = SpeedTestPlan(count: 3, interval: 5)
        var updates = SpeedTestPanel.Stream(plan: plan, locale: pt)
        let now = ContinuousClock.now
        precondition(updates.current.title == "Teste 1 de 3")
        let first = SpeedTestPanel(.download, test: 1, plan: plan, ping: 23.2, download: 124.3, locale: pt)
        precondition(updates.receive(first, now: now))
        precondition(first.title == "Download 124 Mbps" && first.subtitle == "1/3 · Ping 23 ms")
        let next = SpeedTestPanel(.download, test: 1, plan: plan, ping: 23.2, download: 88.4, locale: pt)
        precondition(!updates.receive(next, now: now + .milliseconds(280)))
        precondition(updates.receive(next, now: now + .seconds(1)))
        precondition(updates.current.title == "Download 88,4 Mbps")
        precondition(!updates.receive(next, now: now + .seconds(2)))
        let upload = SpeedTestPanel(.upload, test: 1, plan: plan, ping: 23.2, download: 87, upload: 6.3, locale: pt)
        precondition(updates.receive(upload, now: now + .seconds(2)))
        precondition(updates.current.title == "Upload 6,3 Mbps")
        for seconds in stride(from: plan.interval, through: 1, by: -1) {
            let summary = SpeedTestPanel(.result, test: 1, plan: plan, ping: 23.2, download: 100.4,
                                         upload: 6.5, waiting: seconds, locale: pt)
            precondition(updates.receive(summary, now: now + .seconds(7 - seconds)))
            precondition(updates.current.title == "Ping 23 ms · \(seconds) s")
            precondition(updates.current.subtitle == "↓100 · ↑6,5 Mbps")
        }
        precondition(updates.receive(SpeedTestPanel(.ping, test: 2, plan: plan, locale: pt), now: now + .seconds(7)))
        precondition(updates.current.title == "Teste 2 de 3")
        let single = SpeedTestPanel(.result, test: 1, plan: .single, ping: 8, download: 1200, upload: 121, locale: pt)
        precondition(single.title == "Ping 8 ms" && single.subtitle == "↓1200 · ↑121 Mbps")
        precondition(SpeedTestPanel.speed(.nan) == "—" && SpeedTestPanel.latency(nil) == "—")
        print("OK — painel ao vivo, limites de frequência, resultados e contagem decrescente")
    }
}
