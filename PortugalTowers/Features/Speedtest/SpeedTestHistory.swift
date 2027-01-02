import Foundation
import Observation

/// Um teste guardado no iPhone (o Android guarda os seus na tabela `speed_test_results`).
nonisolated struct SpeedTestRecord: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    let date: Date
    let downloadMbps: Double
    let uploadMbps: Double
    let pingMs: Double
    var operatorName: String?
    let technology: String?
    let onWiFi: Bool
    let server: String?
    var jitterMs: Double? = nil
    var peakDownloadMbps: Double? = nil
    var elapsedSeconds: Double? = nil
    var transferBytes: Int64? = nil
    var secondsPerPhase: Int? = nil

    var op: Operator? { operatorName.flatMap(Operator.init(apiName:)) }
}

nonisolated extension SpeedTestPlan {
    /// Consumos de medições recentes, projetados para a série escolhida.
    /// Um teste curto do widget não é diretamente comparável a um teste normal.
    func estimatedTraffic(secondsPerPhase: Int, references: [SpeedTestRecord]) -> ClosedRange<Int64>? {
        guard secondsPerPhase > 0 else { return nil }
        let totals = references.compactMap { record -> Int64? in
            let projection = estimatedBytes(secondsPerPhase: secondsPerPhase,
                                            downloadMbps: record.downloadMbps, uploadMbps: record.uploadMbps)
            guard let bytes = record.transferBytes, bytes > 0, bytes <= Int64.max / Int64(count) else {
                return projection
            }
            let measured = bytes * Int64(count)
            if let phase = record.secondsPerPhase {
                return phase == secondsPerPhase ? measured : projection
            }
            // Os primeiros registos com tráfego só guardavam a duração total.
            // Se houve tempo para as duas fases, conservar pelo menos o consumo
            // observado. Nunca reduzir a previsão com um possível teste curto.
            guard let elapsed = record.elapsedSeconds, elapsed >= 2 * Double(secondsPerPhase) else {
                return projection
            }
            return max(measured, projection ?? 0)
        }
        guard let low = totals.min(), let high = totals.max() else { return nil }
        return low...high
    }
}

/// Conserva pelo menos uma série completa, mesmo com o número máximo de testes.
@Observable
final class SpeedTestHistory {
    static let shared = SpeedTestHistory()
    private static let key = "speedTestHistory"
    private static let limit = SpeedTestPlan.seriesCounts.upperBound
    private let defaults: UserDefaults

    private(set) var records: [SpeedTestRecord] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([SpeedTestRecord].self, from: data) {
            records = decoded
        }
    }

    /// O histórico não guarda o SSID. Nos dados móveis distinguimos inclusive 5G SA de NSA.
    func references(onWiFi: Bool, op: Operator?, technology: String?) -> [SpeedTestRecord] {
        if !onWiFi {
            guard op != nil, let technology, !technology.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  technology != "—", technology != "Wi-Fi" else { return [] }
        }
        let matches = records.filter { record in
            record.onWiFi == onWiFi &&
            record.downloadMbps.isFinite && record.downloadMbps > 0 &&
            record.uploadMbps.isFinite && record.uploadMbps > 0 &&
            (onWiFi || (record.technology == technology && record.op == op))
        }.sorted { $0.date > $1.date }
        return Array(matches.prefix(5))
    }

    func add(_ record: SpeedTestRecord) {
        // Um único valor não finito impediria a gravação de todo o histórico em JSON.
        guard record.downloadMbps.isFinite, record.uploadMbps.isFinite else { return }
        records.insert(record, at: 0)
        if records.count > Self.limit { records.removeLast(records.count - Self.limit) }
        save()
    }

    /// A resposta pode chegar depois de a pessoa já ter apagado o resultado.
    func correctOperator(_ op: Operator, for id: UUID) {
        guard let index = records.firstIndex(where: { $0.id == id }),
              !records[index].onWiFi, records[index].operatorName != op.rawValue else { return }
        records[index].operatorName = op.rawValue
        save()
    }

    func remove(_ record: SpeedTestRecord) {
        records.removeAll { $0.id == record.id }
        save()
    }

    func removeAll() {
        records = []
        save()
    }

    private func save() {
        WidgetUpdates.shared.speed(records.first)
        if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: Self.key) }
    }
}
