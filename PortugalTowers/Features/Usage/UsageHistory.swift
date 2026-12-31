import Foundation

/// A unidade do tarifário é decimal. Mantemos contadores e limites sempre em bytes.
nonisolated enum MobileAmount {
    static let gb: Int64 = 1_000_000_000

    static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).map { character -> String in
            if character == "," || character == "٫" { return "." }
            if character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first,
               CharacterSet.decimalDigits.contains(scalar), let digit = character.wholeNumberValue {
                return String(digit)
            }
            return String(character)
        }.joined()
    }

    static func parse(_ text: String) -> Int64? {
        let s = normalized(text)
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count),
              parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let whole = Int64(parts[0]), whole < 1_000_000 else { return nil }
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        guard fraction.count <= 3 else { return nil }
        let mb = Int64(fraction + String(repeating: "0", count: 3 - fraction.count)) ?? 0
        return whole * gb + mb * 1_000_000
    }

    static func field(_ bytes: Int64) -> String {
        let mb = bytes / 1_000_000
        let fraction = String(format: "%03lld", mb % 1000).replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
        return "\(mb / 1000)" + (fraction.isEmpty ? "" : (Locale.current.decimalSeparator ?? ".") + fraction)
    }

    static func display(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 GB" }
        guard bytes >= 1_000 else { return "< 1 kB" }
        let (unit, divisor): (String, Int64) = bytes >= gb ? ("GB", gb) :
            (bytes >= 1_000_000 ? ("MB", 1_000_000) : ("kB", 1_000))
        let value = Double(bytes) / Double(divisor)
        let style = FloatingPointFormatStyle<Double>.number.locale(Locale.autoupdatingCurrent)
            .precision(.fractionLength(0...2)).rounded(rule: .down)
        return "\(value.formatted(style)) \(unit)"
    }
}

nonisolated struct UsagePlan: Codable, Equatable, Sendable {
    enum Alert: Codable, Equatable, Sendable {
        case off, percent(Int), amount(Int64)
    }
    var day = 1
    var allowance: Int64?
    var alert = Alert.off
    var automatic = true

    var threshold: Int64? {
        switch alert {
        case .off: return nil
        case .percent(let percent):
            guard (1...100).contains(percent), let allowance, allowance > 0 else { return nil }
            return allowance / 100 * Int64(percent)
        case .amount(let amount): return amount > 0 ? amount : nil
        }
    }

    func totalLabel(_ bytes: Int64) -> String {
        let used = MobileAmount.display(bytes)
        guard let allowance else { return used }
        return String(localized: "\(used) de \(MobileAmount.display(allowance))")
    }
}

nonisolated struct UsageCycle: Hashable, Codable, Identifiable, Sendable {
    let start: Date
    let end: Date // exclusivo
    var id: Date { start }
    func contains(_ date: Date) -> Bool { start <= date && date < end }

    /// Cada limite parte do primeiro dia do mês. O dia 31 passa por fevereiro sem ficar no dia 28 em março.
    static func recent(day: Int, at now: Date, calendar: Calendar) -> [Self] {
        let first = calendar.dateInterval(of: .month, for: now)!.start
        func boundary(_ offset: Int) -> Date {
            let month = calendar.date(byAdding: .month, value: offset, to: first)!
            let lastDay = calendar.range(of: .day, in: .month, for: month)!.count
            return calendar.date(byAdding: .day, value: min(max(day, 1), lastDay) - 1, to: month)!
        }
        let offset = now >= boundary(0) ? 0 : -1
        let limits = (0...12).map { boundary(offset + 1 - $0) }
        return (0..<12).map { Self(start: limits[$0 + 1], end: limits[$0]) }
    }
}

/// Identificação temporária do serviço que fornece os dados móveis.
nonisolated struct UsageLine: Codable, Equatable, Sendable {
    let id: String
    let slot: Int
    var singleToken: UUID? = nil
}

nonisolated struct UsagePeriod: Identifiable, Equatable, Sendable {
    let cycle: UsageCycle
    let total: Int64?
    let sim1: Int64
    let sim2: Int64
    var unassigned: Int64 { (total ?? 0) - sim1 - sim2 }
    let adjusted: Bool
    let partial: Bool
    var id: Date { cycle.id }
}

nonisolated struct UsageHistory: Codable, Sendable {
    private struct Sample: Codable, Sendable {
        let at: Date
        let uptime: TimeInterval
        let interfaces: [Int: CellularBytes]
        // Só persistir uma etiqueta aleatória e a posição quando há um único serviço.
        let singleToken: UUID?
        let singleSlot: Int?
        var line: UsageLine?
        private enum CodingKeys: String, CodingKey { case at, uptime, interfaces, singleToken, singleSlot }
    }
    private struct Day: Codable, Sendable {
        var bytes: Int64 = 0
        var partial = false
        // Os históricos anteriores à separação por SIM só têm o total.
        var sim1: Int64?
        var sim2: Int64?
        var app1: Int64?
        var app2: Int64?

        var minimum1: Int64 { max(sim1 ?? 0, app1 ?? 0) }
        var minimum2: Int64 { max(sim2 ?? 0, app2 ?? 0) }
        var total: Int64 { max(bytes, minimum1 + minimum2) }

        mutating func addApp(_ amount: Int64, slot: Int) {
            if slot == 1 { app1 = (app1 ?? 0) + amount }
            if slot == 2 { app2 = (app2 ?? 0) + amount }
        }

        mutating func add(_ amount: Int64, slot: Int?) {
            bytes += amount
            if slot == 1 { sim1 = (sim1 ?? 0) + amount }
            if slot == 2 { sim2 = (sim2 ?? 0) + amount }
        }
    }
    private struct Adjustment: Codable, Sendable {
        let total: Int64
        // Os acertos antigos guardavam apenas os totais do ciclo.
        var measured: Int64?
        var sim1: Int64?
        var sim2: Int64?
        var at: Date?
        var baseline: Day?
    }
    private struct AlertMark: Codable, Sendable, Equatable {
        let period: UsageCycle
        let rule: UsagePlan.Alert
        let threshold: Int64
    }
    private var last: Sample?
    private var days: [Date: Day] = [:]
    private var corrections: [UsageCycle: Adjustment] = [:]
    private var sent: AlertMark?
    private let timeZone: TimeZone
    private(set) var plan = UsagePlan()
    var lastRead: Date? { last?.at }
    var limitedPrecision: Bool { last?.interfaces.values.contains(where: \.is32Bit) == true }

    init(timeZone: TimeZone = .current) { self.timeZone = timeZone }

    var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal
    }

    mutating func configure(_ newPlan: UsagePlan) {
        if newPlan.automatic != plan.automatic { last = nil }
        plan = newPlan
    }

    /// Um acerto substitui apenas o total até agora. O consumo posterior continua a somar.
    mutating func adjust(_ amount: Int64?, for cycle: UsageCycle, at now: Date) {
        guard recent(at: now).contains(cycle), amount.map({ $0 >= 0 }) ?? true else { return }
        corrections[cycle] = amount.map { total in
            Adjustment(total: total, at: now, baseline: cycle.contains(now) ? days[calendar.startOfDay(for: now)] : nil)
        }
        if cycle.contains(now), let last, now.timeIntervalSince(last.at) > 2 {
            self.last = nil // não voltar a somar o tráfego anterior a um acerto feito sem rede
        }
    }

    func recent(at now: Date) -> [UsageCycle] {
        UsageCycle.recent(day: plan.day, at: now, calendar: calendar)
    }

    /// O chamador só comunica tráfego móvel confirmado, nunca Wi-Fi.
    mutating func recordApp(bytes: Int64, slot: Int, at date: Date) {
        guard plan.automatic, (1...2).contains(slot), bytes > 0, date.timeIntervalSinceReferenceDate.isFinite else { return }
        let day = calendar.startOfDay(for: date)
        let current = days[day] ?? Day()
        guard bytes <= 1_000_000_000_000_000 - (current.app1 ?? 0) - (current.app2 ?? 0) else { return }
        days[day, default: Day()].addApp(bytes, slot: slot)
        // Uma medição tardia anterior ao acerto continua abrangida por ele.
        for (cycle, var correction) in corrections where cycle.contains(date) {
            guard let at = correction.at, date < at, day == calendar.startOfDay(for: at) else { continue }
            var baseline = correction.baseline ?? Day()
            baseline.addApp(bytes, slot: slot)
            correction.baseline = baseline
            corrections[cycle] = correction
        }
    }

    private func measured(in cycle: UsageCycle, after adjustment: Adjustment?) -> Day? {
        var sum: Day?
        let start = adjustment?.at.map { calendar.startOfDay(for: $0) }
        for (date, sample) in days where cycle.contains(date) {
            if let start, date < start { continue }
            let base = date == start ? adjustment?.baseline : nil
            // O tráfego da app já pode estar incluído nos contadores globais.
            // Recomeçar os mínimos no instante do acerto, antes de somar os dias.
            let first = max(0, (sample.sim1 ?? 0) - (base?.minimum1 ?? 0), (sample.app1 ?? 0) - (base?.app1 ?? 0))
            let second = max(0, (sample.sim2 ?? 0) - (base?.minimum2 ?? 0), (sample.app2 ?? 0) - (base?.app2 ?? 0))
            let global = max(0, sample.bytes - (base?.total ?? 0))
            var value = sum ?? Day()
            value.bytes += max(global, first + second)
            value.sim1 = (value.sim1 ?? 0) + first
            value.sim2 = (value.sim2 ?? 0) + second
            value.app1 = (value.app1 ?? 0) + (sample.app1 ?? 0)
            value.app2 = (value.app2 ?? 0) + (sample.app2 ?? 0)
            value.partial = value.partial || sample.partial || global < first + second
            sum = value
        }
        return sum
    }

    func period(_ cycle: UsageCycle) -> UsagePeriod {
        let adjustment = corrections[cycle]
        let usage = measured(in: cycle, after: adjustment)
        // Antes da introdução dos mínimos, os acertos não distinguiam o tráfego da app.
        let legacy = adjustment?.measured != nil
        let sim1 = max(legacy ? usage?.app1 ?? 0 : 0, (usage?.sim1 ?? 0) - (adjustment?.sim1 ?? 0))
        let sim2 = max(legacy ? usage?.app2 ?? 0 : 0, (usage?.sim2 ?? 0) - (adjustment?.sim2 ?? 0))
        let corrected = adjustment.map { $0.total + max(sim1 + sim2, (usage?.bytes ?? 0) - ($0.measured ?? 0)) }
        return UsagePeriod(cycle: cycle, total: corrected ?? usage?.bytes, sim1: sim1, sim2: sim2, adjusted: adjustment != nil,
                           partial: usage?.partial == true || (!plan.automatic && adjustment == nil))
    }

    /// Assinala cada limite uma única vez por ciclo. O alerta na app não depende das permissões do iOS.
    mutating func takeAlert(for current: UsagePeriod) -> String? {
        guard let threshold = plan.threshold, let used = current.total, used >= threshold else { return nil }
        let mark = AlertMark(period: current.cycle, rule: plan.alert, threshold: threshold)
        guard sent != mark else { return nil }
        sent = mark
        return String(localized: "Já usaste \(plan.totalLabel(used)) neste ciclo. Consumo estimado no dispositivo.")
    }

    mutating func retryAlert() { sent = nil }

    mutating func prune(at now: Date) {
        guard let cutoff = calendar.date(byAdding: .month, value: -12, to: calendar.dateInterval(of: .month, for: now)!.start) else { return }
        days = days.filter { $0.key >= cutoff }
        corrections = corrections.filter { $0.key.start >= cutoff }
    }

    /// Os contadores só têm significado em relação a uma leitura anterior da mesma interface.
    /// Um primeiro arranque, reinício ou mudança de interface não pode importar todo o tráfego acumulado.
    mutating func record(_ interfaces: [Int: CellularBytes], at now: Date, uptime: TimeInterval,
                         line: UsageLine? = nil, continuous: Bool = true) {
        guard plan.automatic else { return }
        let cal = calendar
        let today = cal.startOfDay(for: now)
        let previous = last
        let line: UsageLine? = line.flatMap { !$0.id.isEmpty && (1...2).contains($0.slot) ? $0 : nil }
        last = Sample(at: now, uptime: uptime, interfaces: interfaces,
                      singleToken: line?.singleToken, singleSlot: line?.singleToken == nil ? nil : line?.slot,
                      line: line)
        guard !interfaces.isEmpty else { return }
        guard let previous else {
            days[today, default: Day()].partial = true
            return
        }
        let elapsed = now.timeIntervalSince(previous.at)
        let monotonic = uptime - previous.uptime
        guard elapsed >= 0, monotonic >= 0, abs(elapsed - monotonic) < 120 else {
            days[today, default: Day()].partial = true
            return
        }
        var bytes: Int64 = 0
        var partial = previous.interfaces.keys != interfaces.keys
        var wrapped = false
        for (index, current) in interfaces {
            guard let before = previous.interfaces[index], before.is32Bit == current.is32Bit else {
                partial = true
                continue
            }
            func add(_ old: UInt64, _ new: UInt64) {
                if new >= old {
                    bytes += Int64(clamping: min(new - old, 1_000_000_000_000_000))
                } else if current.is32Bit && old > 0xC0000000 && new < 0x40000000 && elapsed <= 30 {
                    bytes += Int64((1 << 32) - old + new)
                    wrapped = true
                } else {
                    partial = true
                }
            }
            add(before.received, current.received)
            add(before.sent, current.sent)
            if current.is32Bit && elapsed > 30 { partial = true }
        }
        // O iOS indica o cartão de dados, mas os contadores pertencem ao aparelho.
        // Após uma pausa, exigir a mesma linha única nas duas leituras e contadores de 64 bits.
        let nearby = continuous && elapsed <= 35 && monotonic <= 35 && line == previous.line
        let single = line?.singleToken != nil && line?.singleToken == previous.singleToken
            && line?.slot == previous.singleSlot && (previous.line == nil || previous.line == line)
            && !interfaces.values.contains(where: \.is32Bit)
        let slot = !partial && !wrapped && (nearby || single) ? line?.slot : nil
        // Entre leituras que atravessam a meia-noite, repartir proporcionalmente ao tempo
        // em cada dia. Isto também permite recalcular os ciclos se mudar o dia de renovação.
        let firstDay = cal.startOfDay(for: previous.at)
        if firstDay == today {
            days[today, default: Day()].add(bytes, slot: slot)
            if partial { days[today]?.partial = true }
            return
        }
        var upper = now
        var remaining = bytes
        for _ in 0...378 {
            let date = upper == now && upper > today ? today : cal.startOfDay(for: upper.addingTimeInterval(-1))
            let lower = max(date, previous.at)
            let seconds = upper.timeIntervalSince(lower)
            let amount = lower == previous.at ? remaining : min(remaining, Int64(Double(bytes) * seconds / elapsed))
            days[date, default: Day()].add(amount, slot: slot)
            if partial || (bytes > 0 && elapsed > 60) { days[date]?.partial = true }
            remaining -= amount
            if lower <= previous.at { break }
            upper = lower
        }
        if days[today] == nil { days[today] = Day(partial: partial) }
    }
}
