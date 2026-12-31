import Foundation
import WidgetKit
import OSLog

/// Escreve uma cópia pequena por alteração. Os widgets nunca precisam de abrir a base offline.
@MainActor
final class WidgetUpdates {
    static let shared = WidgetUpdates()
    private var fetching = false
    private let logger = Logger(subsystem: "com.bakertelekom.portugaltowers", category: "Widgets")

    func publish(_ kind: WidgetSnapshot.Kind, reload: Bool = true, change: (inout WidgetSnapshot) -> Void) {
        do {
            var changed = false
            try WidgetSnapshot.modify { state in
                let old = state
                change(&state)
                changed = state != old
            }
            if changed && reload { WidgetCenter.shared.reloadTimelines(ofKind: kind.rawValue) }
        } catch {
            logger.error("Falha ao atualizar o widget: \(error.localizedDescription)")
        }
    }

    func speed(_ record: SpeedTestRecord?) {
        publish(.speed) { state in
            if CarModeModel.active == nil {
                if state.carTrip != nil { state.confirmation = nil }
                state.carTrip = nil
                state.carPlan = nil
            }
            if state.speed?.date != record?.date { state.speedMessage = nil }
            state.speed = record.map {
                .init(date: $0.date, download: $0.downloadMbps, upload: $0.uploadMbps, ping: $0.pingMs,
                      network: $0.onWiFi ? "Wi-Fi" : ($0.operatorName ?? $0.technology))
            }
        }
    }

    func mapped(_ directory: SiteDirectory) {
        guard let count = WidgetSiteCounts.mapped(in: directory.info) else { return }
        publish(.towers) {
            let date = directory.checkedAt ?? directory.updatedAt
            guard ($0.mappedDate ?? .distantPast) <= (date ?? .distantPast) else { return }
            $0.mapped = count
            $0.mappedDate = date
        }
    }

    func national() async {
        guard !fetching, WidgetSnapshot.read().totalDate.map({ Date.now.timeIntervalSince($0) > 900 }) ?? true else { return }
        fetching = true
        defer { fetching = false }
        guard let total = WidgetSiteCounts.total(from: try? await APIClient.shared.stats()) else { return }
        publish(.towers) {
            $0.total = total
            $0.totalDate = .now
            $0.nationalMessage = nil
        }
    }

    func select(_ network: Operator?, denied: Bool) {
        publish(.nearby) {
            let selected = denied ? nil : network?.rawValue
            if $0.selectedNetwork != selected || (!denied && $0.nearby == nil) {
                $0.nearbyMessage = nil
            }
            $0.selectedNetwork = selected
            if denied || $0.nearby?.network != network?.rawValue { $0.nearby = nil }
            if denied { $0.nearbyMessage = String(localized: "Localização desativada") }
        }
    }

    func nearby(_ counts: WidgetSiteCounts.Nearby) {
        let towers = counts.closest.map {
            WidgetSnapshot.Tower(id: $0.id, meters: Int($0.distance.rounded()), shared: $0.site.isShared)
        }
        if let old = WidgetSnapshot.read().nearby, old.network == counts.operatorName,
           old.towers?.map(\.id) == towers.map(\.id),
           old.close == counts.withinOneKm, old.area == counts.withinFourKm,
           counts.timestamp.timeIntervalSince(old.date) < 60 { return }
        publish(.nearby) {
            guard $0.selectedNetwork == counts.operatorName, ($0.nearby?.date ?? .distantPast) <= counts.timestamp else { return }
            $0.nearbyMessage = nil
            $0.nearby = .init(date: counts.timestamp, network: counts.operatorName,
                              close: counts.withinOneKm, area: counts.withinFourKm,
                              nearestMeters: counts.nearestMeters, towers: towers)
        }
    }
}
