// swiftc WidgetShared/OfflineCell.swift -default-isolation MainActor PortugalTowers/{API/{Models,APIConfig},Theme/Operator,Data/SiteDirectory,Shared/Geo,Features/Network/{NearbySitesModel,WidgetSiteCounts}}.swift Tests/WidgetSiteCountsChecks.swift -o /tmp/pt-widget-counts && /tmp/pt-widget-counts
#if os(macOS)
import SwiftUI
import CoreLocation

nonisolated extension Color {
    init(hex: UInt32) { self = .clear }
}

struct BoundingBox {
    init(center: CLLocationCoordinate2D, radius: CLLocationDistance) {}
}

final class APIClient {
    static let shared = APIClient()
    var offline = false
    func sites(in box: BoundingBox) async throws -> [Site] {
        guard !offline else { throw URLError(.notConnectedToInternet) }
        let json = """
        [
          {"id":1,"lat":38.001,"lon":-9,"operators":"NOS,MEO","technologies":"4g"},
          {"id":1,"lat":38.001,"lon":-9,"operators":"NOS,MEO","technologies":"4g"},
          {"id":2,"lat":38.019,"lon":-9,"operators":"NOS","technologies":"5g"},
          {"id":3,"lat":38.051,"lon":-9,"operators":"NOS","technologies":"4g"},
          {"id":4,"lat":38.001,"lon":-9,"operators":"DIGI","technologies":"5g"}
        ]
        """
        return try JSONDecoder().decode([Site].self, from: Data(json.utf8))
    }
}

@main
struct WidgetSiteCountsChecks {
    static func main() async throws {
        let stats = NetworkStats(totalSites: 4, sharedTowers: 1, sitesPerOperator: ["NOS": 3, "MEO": 1, "DIGI": 1])
        precondition(WidgetSiteCounts.total(from: stats) == 4 && WidgetSiteCounts.total(from: nil) == nil)
        let catalog = PtoParser.parse(Data("""
        4G;268;03;41;30;1234;59;38.001;-9;A;1500;1;1800
        4G;268;06;42;30;5678;59;38.001;-9;A;1500;1;1800
        5G;268;03;123456;30;XXX;99;38.019;-9;B;645120;2;3500
        """.utf8))
        precondition(WidgetSiteCounts.mapped(in: catalog) == 2)
        precondition(WidgetSiteCounts.confirmed(in: catalog) == 1)
        precondition(WidgetSiteCounts.mapped(in: [:]) == nil)
        let model = NearbySitesModel()
        let now = Date()
        func fix(accuracy: Double = 10) -> CLLocation {
            CLLocation(coordinate: .init(latitude: 38, longitude: -9), altitude: 0,
                       horizontalAccuracy: accuracy, verticalAccuracy: 5, timestamp: now)
        }
        let here = fix()
        func nearby(_ op: Operator?) -> WidgetSiteCounts.Nearby? {
            WidgetSiteCounts.nearby(in: model, location: here, operator: op)
        }
        precondition(nearby(.nos) == nil)
        await model.update(for: here)
        precondition(nearby(.nos)?.withinFourKm == 2 && nearby(.nos)?.withinOneKm == 1)
        precondition(nearby(.nos)?.timestamp == now && nearby(.nos)?.nearestMeters == 111)
        precondition(nearby(.nos)?.closest.map(\.id) == [1, 2])
        precondition(nearby(.meo)?.withinFourKm == 1)
        precondition(nearby(.vodafone)?.withinFourKm == 0 && nearby(.vodafone)?.nearestMeters == nil)
        precondition(nearby(nil) == nil)
        precondition(WidgetSiteCounts.nearby(in: model, location: fix(accuracy: 1500), operator: .nos) == nil)
        precondition(WidgetSiteCounts.nearby(in: model, location: here, operator: .nos, now: now.addingTimeInterval(301)) == nil)
        APIClient.shared.offline = true
        await model.update(for: here, force: true)
        precondition(nearby(.nos) == nil)
        if let source = CommandLine.arguments.dropFirst().first {
            let all = PtoParser.parse(try Data(contentsOf: URL(fileURLWithPath: source)))
            print("Torres com células", WidgetSiteCounts.mapped(in: all) ?? 0,
                  "com identificador de estação", WidgetSiteCounts.confirmed(in: all) ?? 0)
        }
        print("OK · nós únicos, operadores, partilha de mastro, raios, GPS e indisponibilidade")
    }
}
#endif
