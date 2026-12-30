// swiftc WidgetShared/WidgetSnapshot.swift PortugalTowersWidgets/TowerRefresh.swift Tests/TowerRefreshChecks.swift -o /tmp/pt-refresh && /tmp/pt-refresh
// Argumentos opcionais /tmp/pt-refresh DerivedData/Checks/pto-check.pto --live
// Só --live faz pedidos, com uma posição pública fixa de Lisboa.
#if os(macOS)
import CoreLocation
import Foundation

@main
struct TowerRefreshChecks {
    static func main() async throws {
        let now = Date.now
        func fix(age: Double = 0, accuracy: Double = 20) -> CLLocation {
            CLLocation(coordinate: .init(latitude: 38, longitude: -9), altitude: 0,
                       horizontalAccuracy: accuracy, verticalAccuracy: 5, timestamp: now.addingTimeInterval(-age))
        }
        precondition(TowerRefresh.isUsable(fix(), now: now))
        precondition(!TowerRefresh.isUsable(fix(age: 31), now: now))
        precondition(!TowerRefresh.isUsable(fix(age: -8), now: now))
        precondition(!TowerRefresh.isUsable(fix(accuracy: -1), now: now))
        precondition(!TowerRefresh.isUsable(fix(accuracy: 1500), now: now))

        let towers = Data("""
        {"sites":[
          {"id":1,"lat":38.001,"lon":-9,"operators":"MEO, NOS"},
          {"id":1,"lat":38.001,"lon":-9,"operators":["NOS"]},
          {"id":2,"lat":38.015,"lon":-9,"operators":["nos"]},
          {"id":3,"lat":38.051,"lon":-9,"operators":"NOS"},
          {"id":4,"lat":38.001,"lon":-9,"operators":"DIGI"},
          {"id":5,"lat":300,"lon":-9,"operators":"NOS"}
        ]}
        """.utf8)
        let nos = try TowerRefresh.countNearby(towers, at: fix(), network: "NOS")
        precondition(nos.area == 2 && nos.close == 1 && nos.nearestMeters == 111 && nos.date == now)
        precondition(nos.towers?.map(\.id) == [1, 2] && nos.towers?.first?.shared == true)
        let none = try TowerRefresh.countNearby(towers, at: fix(), network: "Vodafone")
        precondition(none.area == 0 && none.nearestMeters == nil)
        precondition((try? TowerRefresh.countNearby(Data(), at: fix(), network: "MEO")) == nil)

        let data = Data(("4G;268;03;41;30;1234;59;38;-9;Porto;1500;1;1800\r\n" +
                         "4G;268;06;42;30;5678;59;38;-9;Rua, 1;1500;1;1800\n" +
                         "5G;268;03;43;30;XXX;59;38;-9;;12345;2").utf8)
        let total = try TowerRefresh.countMapped(data)
        precondition(total == 2)
        precondition((try? TowerRefresh.countMapped(Data("<html>".utf8))) == nil)
        if let source = CommandLine.arguments.dropFirst().first(where: { $0 != "--live" }) {
            let bytes = try Data(contentsOf: URL(fileURLWithPath: source), options: .mappedIfSafe)
            print("NodeID únicos no ficheiro", try TowerRefresh.countMapped(bytes))
        }
        print("OK · GPS recente, torres por operador e NodeID únicos")
        if CommandLine.arguments.contains("--live") {
            let lisbon = CLLocation(coordinate: .init(latitude: 38.729, longitude: -9.141),
                                    altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 5, timestamp: .now)
            let reading = try await TowerRefresh.nearby(at: lisbon, network: "NOS")
            precondition(reading.area >= reading.close && reading.area > 0 && reading.nearestMeters != nil)
            print("NOS · Lisboa", reading.close, "até 1 km,", reading.area, "até 4 km")
            print("Total", try await TowerRefresh.national(), "mapeadas", try await TowerRefresh.mapped())
        }
    }
}
#endif
