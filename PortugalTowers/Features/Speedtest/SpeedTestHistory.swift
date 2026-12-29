import Foundation
import Observation

/// Um teste guardado no iPhone (o Android guarda os seus na tabela `speed_test_results`).
nonisolated struct SpeedTestRecord: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    let date: Date
    let downloadMbps: Double
    let uploadMbps: Double
    let pingMs: Double
    let operatorName: String?
    let technology: String?
    let onWiFi: Bool
    let server: String?
    var jitterMs: Double? = nil
    var peakDownloadMbps: Double? = nil

    var op: Operator? { operatorName.flatMap(Operator.init(apiName:)) }
}

/// Conserva pelo menos uma série completa, mesmo com o número máximo de testes.
@Observable
final class SpeedTestHistory {
    static let shared = SpeedTestHistory()
    private static let key = "speedTestHistory"
    private static let limit = SpeedTestPlan.seriesCounts.upperBound

    private(set) var records: [SpeedTestRecord] = []

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([SpeedTestRecord].self, from: data) {
            records = decoded
        }
    }

    func add(_ record: SpeedTestRecord) {
        records.insert(record, at: 0)
        if records.count > Self.limit { records.removeLast(records.count - Self.limit) }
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
        if let data = try? JSONEncoder().encode(records) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}
