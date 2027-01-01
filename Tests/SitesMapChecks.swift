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
    var fixtures: [Site]?
    var faces: [Sector]?

    func sites(in box: BoundingBox, operators: [Operator], technologies: [String]) async throws -> [Site] {
        guard !offline else { throw URLError(.notConnectedToInternet) }
        if let fixtures { return fixtures }
        let json = """
        [{"id":1,"lat":\(latitude),"lon":-9,"operators":"NOS,MEO","technologies":"4g,5g"}]
        """
        return try JSONDecoder().decode([Site].self, from: Data(json.utf8))
    }

    func sectors(in box: BoundingBox) async throws -> [Sector] {
        sectorRequests += 1
        if let faces { return faces }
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

        // Ao aproximar o mapa do país inteiro, a resposta local ainda não chegou.
        // A grelha anterior podia apresentar milhares de marcadores fora do ecrã.
        func site(_ id: Int, _ lat: Double, _ lon: Double) throws -> Site {
            let json = #"{"id":\#(id),"lat":\#(lat),"lon":\#(lon),"operators":"NOS,MEO","technologies":"4g"}"#
            return try JSONDecoder().decode(Site.self, from: Data(json.utf8))
        }
        var country: [Site] = []
        for i in 0..<6656 {
            country.append(try site(i + 1, 38 + Double(i / 64) * 0.02, -9 + Double(i % 64) * 0.02))
        }
        country.append(try site(9000, 38.001, -9))
        country.append(country[0])
        country.append(try site(9001, 1e100, -9))
        api.offline = false
        api.fixtures = country
        let map = SitesMapModel()
        func move(_ lat: Double, _ delta: Double) {
            map.regionChanged(.init(center: .init(latitude: lat, longitude: -9),
                                    span: .init(latitudeDelta: delta, longitudeDelta: delta)))
        }
        func represented() -> Int {
            map.items.reduce(0) { count, item in
                switch item {
                case .site: count + 1
                case .cluster(let cluster): count + cluster.count
                }
            }
        }
        move(39, 6)
        try await wait { represented() == 6657 }
        precondition(map.items.count < 250)
        api.offline = true
        move(38, 0.061)
        try await wait { represented() == 10 }
        precondition(map.items.count <= 10 && map.visibleSectors.isEmpty)
        let ids = map.items.map(\.id)
        for i in 0..<50 { move(38 + Double(i) * 0.02, i.isMultiple(of: 2) ? 6 : 0.01) }
        move(38, 0.061)
        try await wait { map.error != nil }
        precondition(map.items.map(\.id) == ids)

        // Duas antenas podem ter o mesmo eNB. A mesma face repetida ou com coordenadas
        // inválidas não pode chegar ao MapKit.
        func face(_ siteID: Int, lat: Double = 38, azimuth: Double = 30) -> Sector {
            Sector(siteID: siteID, operatorName: "NOS", mnc: 3, enb: 1, face: 1, azimuth: azimuth,
                   uncertainty: nil, rangeMeters: nil, measured: true, lat: lat, lon: -9)
        }
        api.offline = false
        api.faces = [face(1, lat: 100), face(1, azimuth: .nan), face(1), face(1), face(9000), face(3)]
        move(38, 0.01)
        try await wait { map.visibleSectors.count == 2 }
        precondition(Set(map.visibleSectors.map(\.mapID)).count == 2 && map.items.count == 2)
        precondition(map.visibleSectors.allSatisfy { $0.lat == 38 && $0.azimuth == 30 })
        move(39, .nan)
        precondition(map.items.count == 2)

        // Numa área muito densa, os limites privilegiam as antenas junto ao centro,
        // independentemente da ordem em que o servidor devolve a resposta.
        let dense = SitesMapModel()
        let order = (1...750).reversed()
        api.fixtures = try order.map { try site($0, 38 + Double($0) / 1_000_000, -9) }
        api.faces = order.map { face($0, lat: 38 + Double($0) / 1_000_000) }
        dense.regionChanged(.init(center: .init(latitude: 38, longitude: -9),
                                  span: .init(latitudeDelta: 0.01, longitudeDelta: 0.01)))
        try await wait { !dense.visibleSectors.isEmpty }
        precondition(dense.items.map(\.id) == (1...SitesMapModel.maxPins).map(String.init))
        precondition(dense.visibleSectors.map(\.siteID) == Array(1...SitesMapModel.maxSectors))
        print("Mapa OK · filtros, atualização sem rede, 6656 antenas, deslocações rápidas, setores, limites e coordenadas inválidas")
    }
}
#endif
