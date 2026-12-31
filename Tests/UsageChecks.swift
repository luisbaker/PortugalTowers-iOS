import Foundation

@main
struct UsageChecks {
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!
        func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
        }
        let gb = MobileAmount.gb
        let boundary = date(2026, 4, 1)
        let prior = boundary.addingTimeInterval(-15)
        MobileTraffic.observe(id: "A", slot: 1, at: prior)
        MobileTraffic.record(bytes: 100, started: prior, ended: prior)
        MobileTraffic.observe(id: "B", slot: 2, at: prior.addingTimeInterval(2))
        MobileTraffic.record(bytes: 200, started: prior, ended: boundary) // troca de linha durante o pedido
        MobileTraffic.record(bytes: 90, started: boundary.addingTimeInterval(-5), ended: boundary.addingTimeInterval(10))
        MobileTraffic.observe(id: nil, slot: nil, at: boundary.addingTimeInterval(15))
        MobileTraffic.record(bytes: 1000, started: boundary, ended: boundary)
        let transfers = MobileTraffic.drain()
        precondition(transfers.count == 2 && MobileTraffic.drain().isEmpty)
        var own = UsageHistory(timeZone: calendar.timeZone)
        own.configure(UsagePlan(day: 1))
        for transfer in transfers { transfer.apply(to: &own) }
        let ownPeriods = own.recent(at: boundary)
        precondition(own.period(ownPeriods[1]).sim1 == 100)
        precondition(own.period(ownPeriods[1]).sim2 == 30)
        precondition(own.period(ownPeriods[0]).sim2 == 60)
        MobileTraffic.observe(id: "B", slot: 2, at: prior)
        MobileTraffic.reset(at: boundary)
        MobileTraffic.record(bytes: 5, started: prior, ended: boundary)
        precondition(MobileTraffic.drain().isEmpty)
        precondition(MobileAmount.parse("١٠٫٢٥") == 10_250_000_000)
        precondition(MobileAmount.parse("১০,২৫") == 10_250_000_000)
        precondition(MobileAmount.parse("10,25") == 10_250_000_000)
        precondition(MobileAmount.parse(" 0.001 ") == 1_000_000)
        for text in ["", "-1", "NaN", "1.1.1", "2,3.4", "1e9", "2,", "10 0", "999999999999"] {
            precondition(MobileAmount.parse(text) == nil)
        }
        for bytes: Int64 in [0, 10_000_000, 10_001_000_000, gb * 8, 999_999 * gb] {
            precondition(MobileAmount.parse(MobileAmount.field(bytes)) == bytes)
        }
        for year in 2024...2027 {
            for month in 1...12 {
                for day in 1...31 {
                    let today = date(year, month, 20)
                    let list = UsageCycle.recent(day: day, at: today, calendar: calendar)
                    precondition(list.count == 12 && list[0].contains(today))
                    precondition(Set(list).count == 12)
                    for i in 1...11 { precondition(list[i].end == list[i-1].start) }
                    for cycle in list {
                        let lastDay = calendar.range(of: .day, in: .month, for: cycle.start)!.count
                        precondition(calendar.component(.day, from: cycle.start) == min(lastDay, day))
                    }
                }
            }
        }
        let start = date(2026, 1, 31, 12)
        func reading(_ received: Int64, _ sent: Int64 = 0, narrow: Bool = false) -> CellularBytes {
            .init(received: UInt64(received), sent: UInt64(sent), is32Bit: narrow)
        }
        var state = UsageHistory(timeZone: calendar.timeZone)
        var plan = UsagePlan(day: 31, allowance: 10 * gb, alert: .percent(80))
        state.configure(plan)
        func tick(_ seconds: Double, _ data: [Int: CellularBytes], uptime: Double? = nil) {
            state.record(data, at: start.addingTimeInterval(seconds), uptime: uptime ?? seconds + 1000)
        }
        let period = state.recent(at: start)[0]
        precondition(period.start == date(2026,1,31) && period.end == date(2026,2,28))
        precondition(state.period(period).total == nil)
        tick(0, [4: reading(100 * gb), 5: reading(2 * gb)])
        precondition(state.period(period).total == 0)
        tick(20, [4: reading(106 * gb, gb), 5: reading(3 * gb)])
        precondition(state.period(period).total == 8 * gb)
        let text = state.takeAlert(for: state.period(period))
        precondition(text?.contains("8 GB de 10 GB") == true)
        state = try JSONDecoder().decode(UsageHistory.self, from: JSONEncoder().encode(state))
        precondition(state.takeAlert(for: state.period(period)) == nil)
        tick(21, [4: reading(106 * gb, gb), 5: reading(3 * gb)])
        precondition(state.period(period).total == 8 * gb)
        tick(22, [6: reading(200 * gb)])
        tick(23, [6: reading(1)])
        tick(24, [6: reading(9 * gb)], uptime: 1)
        precondition(state.period(period).total == 8 * gb)
        tick(25, [:], uptime: 2)
        tick(26, [7: reading(500 * gb)], uptime: 3)
        precondition(state.period(period).total == 8 * gb)
        state.adjust(9 * gb, for: period, at: start.addingTimeInterval(26))
        tick(27, [7: reading(501 * gb)], uptime: 4)
        precondition(state.period(period).total == 10 * gb)
        plan.allowance = nil
        plan.alert = .amount(10 * gb)
        state.configure(plan)
        precondition(state.takeAlert(for: state.period(period))?.contains("10 GB neste ciclo") == true)
        precondition(state.takeAlert(for: state.period(period)) == nil)
        let next = state.recent(at: period.end)[0]
        precondition(next.start == period.end && next.end == date(2026,3,31))
        state.adjust(12 * gb, for: next, at: period.end)
        precondition(state.takeAlert(for: state.period(next)) != nil)
        state.adjust(nil, for: next, at: period.end)
        precondition(state.period(next).total == nil)
        state.adjust(80 * gb, for: period, at: next.start)
        precondition(state.period(period).total == 80 * gb)
        plan.day = 1
        state.configure(plan)
        precondition(state.period(state.recent(at: start)[0]).total == 9 * gb)
        plan.day = 31
        plan.alert = .off
        state.configure(plan)
        precondition(state.takeAlert(for: state.period(period)) == nil)
        plan.automatic = false
        state.configure(plan)
        tick(40, [7: reading(601 * gb)], uptime: 17)
        plan.automatic = true
        state.configure(plan)
        tick(45, [7: reading(651 * gb)], uptime: 22)
        precondition(state.period(period).total == 80 * gb)
        state.prune(at: date(2027,4,30))
        precondition(state.period(period).total == nil)
        let first = UsageLine(id: "linha-móvel-1", slot: 1)
        let second = UsageLine(id: "linha-móvel-2", slot: 2)
        let replaced = UsageLine(id: "linha-substituta", slot: 2)
        var edge = UsageHistory(timeZone: calendar.timeZone)
        edge.configure(UsagePlan(day: 31))
        edge.record([1: reading(0)], at: period.end.addingTimeInterval(-15), uptime: 100)
        edge.record([1: reading(4 * gb)], at: period.end.addingTimeInterval(45), uptime: 160)
        precondition(edge.period(period).total == gb && edge.period(next).total == 3 * gb)
        edge.record([1: reading(4_294_967_296 - 5, narrow: true)], at: period.end.addingTimeInterval(46), uptime: 161, line: first)
        edge.record([1: reading(5, narrow: true)], at: period.end.addingTimeInterval(48), uptime: 163, line: first)
        precondition(edge.period(next).total == 3 * gb + 10)
        precondition(edge.period(next).unassigned == 3 * gb + 10)
        var dual = UsageHistory(timeZone: calendar.timeZone)
        dual.configure(UsagePlan(day: 31))
        func sample(_ seconds: Double, _ bytes: Int64, _ line: UsageLine?, continuous: Bool = true) {
            dual.record([1: reading(bytes)], at: start.addingTimeInterval(seconds), uptime: 100 + seconds,
                        line: line, continuous: continuous)
        }
        func check(_ sim1: Int64, _ sim2: Int64, _ other: Int64) {
            let p = dual.period(period)
            precondition(p.total == sim1 + sim2 + other)
            precondition(p.sim1 == sim1 && p.sim2 == sim2 && p.unassigned == other)
        }
        // Formato anterior, sem campos por cartão, com acerto.
        sample(0, 0, nil)
        sample(10, 10, nil)
        dual.adjust(5, for: period, at: start.addingTimeInterval(10))
        let oldData = try JSONEncoder().encode(dual)
        let oldText = String(decoding: oldData, as: UTF8.self)
        precondition(!oldText.contains("sim1") && !oldText.contains("sim2"))
        dual = try JSONDecoder().decode(UsageHistory.self, from: oldData)
        check(0, 0, 5)
        sample(20, 20, first)
        sample(25, 30, first)
        sample(30, 40, second)
        sample(65, 50, second) // limite de 35 s
        check(10, 10, 25)
        sample(101, 60, second) // intervalo demasiado longo
        sample(102, 70, replaced)
        sample(103, 80, nil)
        sample(104, 90, replaced)
        check(10, 10, 65)
        dual.adjust(2, for: period, at: start.addingTimeInterval(104))
        check(0, 0, 2)
        sample(105, 100, replaced)
        check(0, 10, 2)
        let saved = try JSONEncoder().encode(dual)
        precondition(!String(decoding: saved, as: UTF8.self).contains(replaced.id))
        dual = try JSONDecoder().decode(UsageHistory.self, from: saved)
        sample(106, 110, replaced)
        check(0, 10, 12)
        dual.adjust(nil, for: period, at: start.addingTimeInterval(106))
        check(10, 20, 80)
        sample(107, 120, replaced, continuous: false) // regresso após suspensão
        sample(108, 130, replaced)
        check(10, 30, 90)
        sample(109, 140, UsageLine(id: replaced.id, slot: 1))
        check(10, 30, 100)

        // Uma só linha com a mesma etiqueta local antes e depois de uma pausa.
        dual = UsageHistory(timeZone: calendar.timeZone)
        dual.configure(UsagePlan(day: 31))
        let token = UUID()
        let single = UsageLine(id: first.id, slot: 1, singleToken: token)
        sample(0, 0, single)
        sample(600, 10, single, continuous: false)
        check(10, 0, 0)
        let paused = try JSONEncoder().encode(dual)
        let pausedText = String(decoding: paused, as: UTF8.self)
        precondition(pausedText.contains(token.uuidString) && !pausedText.contains(single.id))
        dual = try JSONDecoder().decode(UsageHistory.self, from: paused)
        sample(3600, 20, single, continuous: false)
        sample(3601, 30, single) // também satisfaz o limite de 35 s, somar só uma vez
        check(30, 0, 0)
        let moved = UsageLine(id: first.id, slot: 2, singleToken: token)
        sample(3602, 40, moved)
        let changed = UsageLine(id: first.id, slot: 2, singleToken: UUID())
        sample(3603, 50, changed)
        let swapped = UsageLine(id: second.id, slot: 2, singleToken: changed.singleToken)
        sample(3604, 60, swapped)
        sample(3605, 70, second)
        sample(3606, 80, swapped)
        check(30, 0, 50)
        sample(3610, 90, swapped, continuous: false)
        check(30, 10, 50)
        dual.record([1: reading(100)], at: start.addingTimeInterval(3611), uptime: 1, line: swapped)
        check(30, 10, 50) // reinício
        dual.record([1: reading(100, narrow: true)], at: start.addingTimeInterval(3612), uptime: 2, line: swapped)
        dual.record([1: reading(110, narrow: true)], at: start.addingTimeInterval(3613), uptime: 3,
                    line: swapped, continuous: false)
        check(30, 10, 60)

        // Sem contadores, o tráfego móvel identificado pela app é um mínimo parcial.
        dual = UsageHistory(timeZone: calendar.timeZone)
        dual.configure(UsagePlan(day: 31, automatic: false))
        dual.recordApp(bytes: 20, slot: 1, at: start)
        dual.configure(UsagePlan(day: 31))
        for invalid: Int64 in [0, -1, .max] { dual.recordApp(bytes: invalid, slot: 1, at: start) }
        for slot in [0, 3] { dual.recordApp(bytes: 10, slot: slot, at: start) }
        precondition(dual.period(period).total == nil)
        dual.recordApp(bytes: 40, slot: 1, at: start)
        dual.recordApp(bytes: 30, slot: 2, at: start)
        check(40, 30, 0)
        precondition(dual.period(period).partial)
        sample(0, 0, first)
        sample(1, 100, first)
        check(100, 30, 0)
        sample(2, 170, nil)
        check(100, 30, 40)
        dual.adjust(500, for: period, at: start.addingTimeInterval(2))
        dual.recordApp(bytes: 10, slot: 1, at: start.addingTimeInterval(3))
        check(10, 0, 500) // o acerto não absorve o novo consumo
        dual = try JSONDecoder().decode(UsageHistory.self, from: JSONEncoder().encode(dual))
        sample(4, 180, nil)
        check(10, 0, 500) // chegada tardia do contador global, sem duplicar
        dual.recordApp(bytes: 5, slot: 2, at: start.addingTimeInterval(1))
        check(10, 0, 500) // medição anterior ao acerto
        dual.recordApp(bytes: 60, slot: 2, at: date(2026, 2, 1))
        check(10, 60, 500)
        dual.adjust(nil, for: period, at: date(2026, 2, 1))
        check(100, 95, 45) // os mínimos aplicam-se a cada dia

        // O formato original guardava apenas o total e a medição do ciclo no acerto.
        var oldObject = try JSONSerialization.jsonObject(with: oldData) as! [String: Any]
        var oldCorrections = oldObject["corrections"] as! [Any]
        oldCorrections[1] = ["total": 5, "measured": 10]
        oldObject["corrections"] = oldCorrections
        dual = try JSONDecoder().decode(UsageHistory.self, from: JSONSerialization.data(withJSONObject: oldObject))
        check(0, 0, 5)
        dual.recordApp(bytes: 4, slot: 2, at: start.addingTimeInterval(11))
        check(0, 4, 5)

        // Antes do acerto só foi possível medir o tráfego da app. Depois do acerto
        // contam as novas leituras do aparelho sem descontar outra vez o mínimo antigo.
        dual = UsageHistory(timeZone: calendar.timeZone)
        dual.configure(UsagePlan(day: 31, alert: .amount(515)))
        dual.recordApp(bytes: 70, slot: 1, at: start)
        dual.recordApp(bytes: 30, slot: 2, at: start)
        sample(1, 200, first)
        dual.adjust(500, for: period, at: start.addingTimeInterval(1))
        sample(2, 205, first)
        check(5, 0, 500)
        dual.recordApp(bytes: 5, slot: 1, at: start.addingTimeInterval(2))
        check(5, 0, 500) // o mesmo tráfego da app e do aparelho só conta uma vez
        dual = try JSONDecoder().decode(UsageHistory.self, from: JSONEncoder().encode(dual))
        sample(3, 210, second)
        check(5, 0, 505)
        precondition(dual.takeAlert(for: dual.period(period)) == nil)
        sample(4, 215, second)
        check(5, 5, 505)
        precondition(dual.takeAlert(for: dual.period(period)) != nil)
        precondition(dual.takeAlert(for: dual.period(period)) == nil)
        dual = UsageHistory(timeZone: calendar.timeZone)
        dual.configure(UsagePlan(day: 31))
        sample(0, 0, first)
        dual.adjust(200, for: period, at: start)
        dual.adjust(nil, for: period, at: start.addingTimeInterval(5))
        sample(10, 30, first)
        check(30, 0, 0) // retirar o acerto sem nova leitura não interrompe a contagem
        let returned = UsageLine(id: first.id, slot: 1, dataServiceRevision: 2)
        sample(12, 50, returned)
        check(30, 0, 20) // A → B → A entre leituras, sem atribuir dados do outro cartão
        sample(15, 60, returned)
        check(40, 0, 20)
        print("OK — 12 ciclos, renovação de 1 a 31, limites em GB e %, acertos, memória, pausa, contadores, reinícios e estimativas por SIM")
    }
}
