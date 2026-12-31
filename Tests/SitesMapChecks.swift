// swiftc -default-isolation MainActor PortugalTowers/{API/{Models,APIConfig},Theme/Operator,Features/Map/SitesMapModel}.swift Tests/SitesMapChecks.swift -o /tmp/pt-map && /tmp/pt-map
#if os(macOS)
import MapKit
import SwiftUI

nonisolated extension Color {
    init(hex: UInt32) { self = .clear }
}

struct BoundingBox {
    let west, south, east, north: Double
    func contains(_ region: MKCoordinateRegion) -> Bool {
        (west...east).contains(region.center.longitude) && (south...north).contains(region.center.latitude)
    }
}

final class APIClient {
    static let shared = APIClient()
    var sectorRequests = 0
    var offline = false
    var latitude = 38.0

    func sites(in box: BoundingBox, operators: [Operator], technologies: [String]) async throws -> [Site] {
        guard !offline else { throw URLError(.notConnectedToInternet) }
        let json = """
        [{"id":1,"lat":\(latitude),"lon":-9,"operators":"NOS,MEO","technologies":"4g,5g"}]
        """
        return try JSONDecoder().decode([Site].self, from: Data(json.utf8))
    }

    func sectors(in box: BoundingBox) async throws -> [Sector] {
        sectorRequests += 1
        return [Sector(siteID: 1, operatorName: "NOS", mnc: 3, enb: 1, face: 1,
                       azimuth: 30, uncertainty: nil, rangeMeters: nil, measured: true,
                       lat: latitude, lon: -9)]
    }
}

@main
struct SitesMapChecks {
    static func main() async throws {
        func wait(until ready: () -> Bool) async throws {
            for _ in 0..<200 {
                if ready() { return }
                try await Task.sleep(for: .milliseconds(10))
            }
            preconditionFailure("O mapa não recebeu a resposta local.")
        }

        let model = SitesMapModel()
        let api = APIClient.shared
        func zoom(_ latitude: Double) {
            model.regionChanged(MKCoordinateRegion(center: .init(latitude: latitude, longitude: -9),
                                                  span: .init(latitudeDelta: 0.01, longitudeDelta: 0.01)))
        }

        zoom(38)
        model.technologies = ["5g"]
        try await wait { !model.items.isEmpty }
        precondition(model.visibleSectors.isEmpty && api.sectorRequests == 0)
        model.technologies = ["4g", "5g"]
        try await wait { model.visibleSectors.count == 1 }
        model.technologies = ["5g"]
        try await wait { !model.items.isEmpty }
        precondition(model.visibleSectors.isEmpty && api.sectorRequests == 1)

        // A torre pode mudar de posição sem mudar de identificador.
        api.latitude = 38.02
        zoom(api.latitude)
        try await wait { model.sites.first?.lat == api.latitude }
        api.offline = true
        model.operators = [.vodafone]
        try await wait { model.error != nil }
        precondition(model.items.isEmpty && model.visibleSectors.isEmpty)
        print("Mapa OK · setores só em 4G, atualização de coordenadas e mudança de filtro sem rede")
    }
}
#endif
