// swiftc -default-isolation MainActor PortugalTowers/{API/{Models,APIConfig},Theme/Operator,Features/Map/SitesMapModel,Features/CarMode/CarModeMapExplorer}.swift Tests/SitesMapChecks.swift -o /tmp/pt-map && /tmp/pt-map
#if os(macOS)
import MapKit
import SwiftUI

nonisolated extension Color {
    init(hex: UInt32) { self = .clear }
}

nonisolated struct BoundingBox: Sendable {
    let west, south, east, north: Double
    func contains(_ region: MKCoordinateRegion) -> Bool {
        region.center.longitude - region.span.longitudeDelta / 2 >= west
            && region.center.longitude + region.span.longitudeDelta / 2 <= east
            && region.center.latitude - region.span.latitudeDelta / 2 >= south
            && region.center.latitude + region.span.latitudeDelta / 2 <= north
    }
}

final class APIClient {
    static let shared = APIClient()
    var siteRequests = 0
    var siteResponses = 0
    var holdSites = false
    var waiting: [CheckedContinuation<Void, Never>] = []
    var sectorRequests = 0
    var offline = false
    var latitude = 38.0
    var fixtures: [Site]?
    var faces: [Sector]?

    func sites(in box: BoundingBox, operators: [Operator], technologies: [String]) async throws -> [Site] {
        siteRequests += 1
        defer { siteResponses += 1 }
        if holdSites { await withCheckedContinuation { waiting.append($0) } }
        guard !offline else { throw URLError(.notConnectedToInternet) }
        if let fixtures {
            return fixtures.filter { (box.west...box.east).contains($0.lon) && (box.south...box.north).contains($0.lat) }
        }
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
        precondition(map.items.count <= SitesMapModel.maxGroups)
        map.regionChanged(.init(center: .init(latitude: 39, longitude: -8.37),
                                span: .init(latitudeDelta: 0.32, longitudeDelta: 0.63)))
        try await wait { map.items.count == SitesMapModel.maxGroups }
        api.offline = true
        move(38, 0.061)
        try await wait { represented() == 17 }
        precondition(map.items.count <= 17 && map.visibleSectors.isEmpty)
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
        // A face nacional tem de prevalecer mesmo que a primeira com a mesma chave
        // seja de outro país ou de uma portadora 5G NSA.
        var foreign = face(1, azimuth: 110)
        foreign.mcc = 214
        var nr = face(9000, azimuth: 150)
        nr.technology = "5G NSA"
        var lte = face(1)
        lte.technology = " lte-a "
        api.faces = [foreign, nr, face(1, lat: 100), face(1, azimuth: .nan), face(1, azimuth: 360),
                     lte, face(1), face(9000), face(3)]
        move(38, 0.01)
        try await wait { map.visibleSectors.count == 2 }
        precondition(Set(map.visibleSectors.map(\.mapID)).count == 2 && map.items.count == 2)
        precondition(map.visibleSectors.allSatisfy { $0.lat == 38 && $0.azimuth == 30 })
        precondition(Set(map.visibleSectors) == [lte, face(9000)])
        move(39, .nan)
        precondition(map.items.count == 2)

        // A resposta local substituiu a lista nacional. Sem rede, recuperar a nova área
        // da lista nacional anterior, sem herdar os marcadores de outro filtro.
        api.offline = true
        move(38.1, 0.01)
        try await wait { map.error != nil && map.items.map(\.id) == ["321"] }
        precondition(map.visibleSectors.isEmpty)
        map.operators = [.vodafone]
        try await wait { map.error != nil }
        precondition(map.items.isEmpty)
        api.offline = false
        api.fixtures = []
        api.holdSites = true
        map.operators = []
        try await wait { map.items.map(\.id) == ["321"] && api.waiting.count == 1 }
        // Uma resposta local vazia é válida. A lista nacional não deve repor um mastro removido.
        api.waiting.removeFirst().resume()
        try await wait { map.sites.isEmpty && map.items.isEmpty && !map.isLoading }
        api.holdSites = false
        api.offline = true
        move(38.104, 0.018)
        try await wait { map.items.map(\.id) == ["385"] }
        map.reset()
        api.offline = false

        // Margem completa e limites inclusivos nos quatro lados. A caixa de um pedido
        // que já está em curso pode cobrir mais do que uma posição consecutiva da câmara.
        let pan = SitesMapModel(showsSectors: false)
        func panTo(_ lon: Double) {
            pan.regionChanged(.init(center: .init(latitude: 38, longitude: lon),
                                    span: .init(latitudeDelta: 0.025, longitudeDelta: 0.025)))
        }
        var borders = try (1...11).map { try site($0, 38, -9 + Double($0 - 6) * 0.002) }
        borders += try [site(12, 38, -9 - 0.025), site(13, 38, -9 + 0.025),
                        site(14, 38 - 0.025, -9), site(15, 38 + 0.025, -9)]
        api.fixtures = borders
        let requestsBefore = api.siteRequests
        api.holdSites = true
        pan.operators = [.nos]
        panTo(-9)
        try await wait { api.waiting.count == 1 }
        panTo(-9.01)
        panTo(-9)
        api.waiting.removeFirst().resume()
        try await wait { pan.items.count == 15 }
        precondition(api.siteRequests == requestsBefore + 1 && pan.error == nil)
        // O centro ainda está dentro da caixa original, mas a extremidade já ficou de fora.
        panTo(-9.02)
        try await wait { api.waiting.count == 1 }
        panTo(-9.2)
        try await wait { api.waiting.count == 2 }
        // Uma resposta atrasada de uma zona anterior não altera o mapa nem o indicador.
        let responses = api.siteResponses
        api.waiting.removeFirst().resume()
        try await wait { api.siteResponses == responses + 1 }
        precondition(pan.isLoading && pan.items.isEmpty && pan.sites.count == 15)
        pan.reset()
        api.waiting.removeFirst().resume()
        api.holdSites = false
        try await wait { api.siteResponses == responses + 2 }
        precondition(!pan.isLoading && pan.sites.isEmpty && pan.items.isEmpty && pan.operators == [.nos])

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
        // Uma antena no extremo visível não é preterida por 750 mais próximas fora do ecrã.
        api.fixtures = try order.map { try site($0, 39 + Double($0) / 1_000_000, -9.0008) }
        api.fixtures?.append(try site(9002, 39 + 0.005, -9))
        dense.regionChanged(.init(center: .init(latitude: 39, longitude: -9),
                                  span: .init(latitudeDelta: 0.01, longitudeDelta: 0.001)))
        try await wait { dense.items.first?.id == "9002" }
        precondition(dense.items.count == SitesMapModel.maxPins)
        // Modo carro: ao explorar outra zona, o mapa deixa de depender das
        // antenas próximas do GPS. A troca de operador conserva a área visível.
        let car = CarModeMapExplorer()
        let gps = MKCoordinateRegion(center: .init(latitude: 38, longitude: -9),
                                     span: .init(latitudeDelta: 0.02, longitudeDelta: 0.02))
        let away = MKCoordinateRegion(center: .init(latitude: 39, longitude: -9), span: gps.span)
        let sectorsBefore = api.sectorRequests
        api.offline = false
        api.fixtures = try (1...11).map { try site($0, 39 + Double($0) / 10_000, -9) }
        let other = #"{"id":12,"lat":39,"lon":-9,"operators":"Vodafone","technologies":"4g"}"#
        api.fixtures?.append(try JSONDecoder().decode(Site.self, from: Data(other.utf8)))
        car.update(region: gps, network: nil)
        car.update(region: away, network: nil)
        precondition(car.items(for: nil) == nil)
        car.update(network: .nos)
        try await wait { car.items(for: .nos)?.count == 11 }
        car.update(network: .vodafone)
        precondition(car.items(for: .nos) == nil)
        try await wait { car.items(for: .vodafone)?.map(\.id) == ["12"] }
        car.update(network: nil)
        precondition(car.items(for: .vodafone) == nil && api.sectorRequests == sectorsBefore)
        print("Modo carro OK · exploração longe do GPS, filtro de operador e regresso ao seguimento")
        print("Mapa OK · filtros, atualização sem rede, 6656 antenas, deslocações rápidas, setores, limites e coordenadas inválidas")
    }
}
#endif
