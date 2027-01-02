// Histórico isolado. Sem tocar nos dados da app ou atualizar widgets reais.
#if os(macOS)
import Foundation
import SwiftUI

nonisolated extension Color {
    init(hex: UInt32) { self = .clear }
}

final class WidgetUpdates {
    static let shared = WidgetUpdates()
    private(set) var latest: SpeedTestRecord?
    func speed(_ record: SpeedTestRecord?) { latest = record }
}

@main
struct SpeedTestHistoryChecks {
    private static func checkReference(_ defaults: UserDefaults) {
        // Formato original, antes de se guardarem a duração e os bytes transferidos.
        let legacy = """
        [{"id":"00000000-0000-0000-0000-000000000001","date":10,"downloadMbps":30,"uploadMbps":4,
          "pingMs":12,"operatorName":"NOS","technology":"4G","onWiFi":false,"server":"Porto"}]
        """
        defaults.set(Data(legacy.utf8), forKey: "speedTestHistory")
        let history = SpeedTestHistory(defaults: defaults)
        func reference(_ op: Operator? = .nos, _ tech: String? = "4G") -> SpeedTestRecord? {
            history.references(onWiFi: false, op: op, technology: tech).first
        }
        func test(_ timestamp: Double, _ tech: String?, _ op: String? = "NOS", wifi: Bool = false,
                  down: Double = 200, up: Double = 25) -> SpeedTestRecord {
            SpeedTestRecord(date: Date(timeIntervalSinceReferenceDate: timestamp), downloadMbps: down, uploadMbps: up,
                            pingMs: 21, operatorName: op, technology: tech, onWiFi: wifi, server: "Lisboa",
                            elapsedSeconds: 21.75, transferBytes: 5_000_000_001)
        }
        guard let old = reference() else { preconditionFailure("Histórico antigo ilegível") }
        precondition(old.elapsedSeconds == nil && old.transferBytes == nil)
        precondition(history.references(onWiFi: true, op: nil, technology: nil).isEmpty)
        let latest = test(30, "4G"), earlier = test(20, "4G")
        let sa = test(40, "5G SA"), nsa = test(50, "5G NSA")
        let wifi = test(60, "Wi-Fi", nil, wifi: true)
        let other = test(70, "4G", "MEO")
        for value in [latest, earlier, sa, nsa, wifi, other, test(80, "4G", nil),
                      test(90, nil), test(100, "—"), test(110, "4G", down: 0), test(120, "4G", up: -1),
                      test(130, "4G", down: .infinity), test(140, "4G", up: .nan)] {
            history.add(value)
        }
        precondition(reference() == latest && reference(.meo) == other)
        precondition(reference(.nos, "5G SA") == sa && reference(.nos, "5G NSA") == nsa)
        precondition(reference(nil) == nil && reference(.nos, nil) == nil && reference(.nos, "—") == nil)
        precondition(reference(.digi) == nil && reference(.nos, "5G") == nil)
        precondition(history.references(onWiFi: true, op: .meo, technology: "4G").first == wifi)
        let comparable = history.references(onWiFi: false, op: .nos, technology: "4G")
        precondition(comparable.first == latest && comparable.contains(earlier))
        let series = SpeedTestPlan(count: 10, interval: 5)
        var measured = test(200, "4G", down: 232, up: 4.5)
        measured.transferBytes = 458_000_000
        measured.elapsedSeconds = 31
        let single = SpeedTestPlan.single
        precondition(single.estimatedTraffic(secondsPerPhase: 15, references: [measured])?.upperBound == 458_000_000)
        measured.elapsedSeconds = 8
        precondition(single.estimatedTraffic(secondsPerPhase: 15, references: [measured])?.upperBound == 443_437_500)
        measured.secondsPerPhase = 15
        let slow = test(199, "4G", down: 30, up: 2)
        precondition(series.estimatedTraffic(secondsPerPhase: 15, references: []) == nil)
        precondition(series.estimatedTraffic(secondsPerPhase: 15, references: [measured, slow]) == 600_000_000...4_580_000_000)
        precondition(series.estimatedTraffic(secondsPerPhase: 3, references: [measured])?.upperBound == 886_875_000)
        history.correctOperator(.vodafone, for: latest.id)
        precondition(reference() == earlier && reference(.vodafone)?.transferBytes == latest.transferBytes)
        let reopened = SpeedTestHistory(defaults: defaults)
        precondition(reopened.records == history.records && reopened.records.last == old)
        precondition(reopened.references(onWiFi: false, op: .vodafone, technology: "4G").first?.elapsedSeconds == 21.75)
        history.remove(latest)
        history.correctOperator(.nos, for: latest.id)
        precondition(reference(.vodafone) == nil && reference() == earlier)
        for time in 201...210 { history.add(test(Double(time), "4G")) }
        let recent = history.references(onWiFi: false, op: .nos, technology: "4G")
        precondition(recent.map { Int($0.date.timeIntervalSinceReferenceDate) } == [210,209,208,207,206])
        history.removeAll()
        precondition(reference() == nil && history.references(onWiFi: true, op: nil, technology: nil).isEmpty)
    }

    static func main() {
        let suite = "SpeedTestHistoryChecks." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = SpeedTestHistory(defaults: defaults)
        func record(wifi: Bool = false) -> SpeedTestRecord {
            SpeedTestRecord(date: Date(timeIntervalSince1970: 123), downloadMbps: 305, uploadMbps: 45,
                            pingMs: 21, operatorName: wifi ? nil : "NOS", technology: wifi ? "Wi-Fi" : "4G",
                            onWiFi: wifi, server: "Porto")
        }
        let first = record(), second = record(), wifi = record(wifi: true)
        history.add(first)
        history.add(second)
        history.correctOperator(.vodafone, for: first.id)
        var corrected = first
        corrected.operatorName = "Vodafone"
        precondition(history.records == [second, corrected])
        precondition(WidgetUpdates.shared.latest == second)
        history.correctOperator(.meo, for: second.id)
        precondition(WidgetUpdates.shared.latest?.op == .meo)
        precondition(SpeedTestHistory(defaults: defaults).records == history.records)
        history.remove(second)
        history.correctOperator(.digi, for: second.id)
        precondition(history.records == [corrected])
        history.add(wifi)
        history.correctOperator(.digi, for: wifi.id)
        precondition(history.records == [wifi, corrected])
        checkReference(defaults)
        print("Histórico OK · referência por rede e tecnologia, formato antigo, duração, bytes e respostas tardias")
    }
}
#endif
