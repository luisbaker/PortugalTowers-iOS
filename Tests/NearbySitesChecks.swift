// Teste isolado no Mac. Dados locais, sem permissões de GPS nem tráfego.
// swiftc WidgetShared/OfflineCell.swift -default-isolation MainActor PortugalTowers/{API/{Models,APIConfig},Theme/Operator,Data/SiteDirectory,Shared/Geo,Features/Network/NearbySitesModel}.swift Tests/NearbySitesChecks.swift -o /tmp/pt-nearby && /tmp/pt-nearby
#if os(macOS)
import CoreLocation
import Foundation
import SwiftUI

// As dependências da UI e da rede não são necessárias para ordenar as torres.
nonisolated extension Color {
    init(hex: UInt32) { self = .clear }
}

struct BoundingBox {
    init(center: CLLocationCoordinate2D, radius: CLLocationDistance) {}
}

final class APIClient {
    static let shared = APIClient()
    var response: [Site] = []
    var pause = false
    var pending: CheckedContinuation<[Site], Never>?
    func sites(in box: BoundingBox) async throws -> [Site] {
        if pause { return await withCheckedContinuation { pending = $0 } }
        return response
    }
}

@main
struct NearbySitesChecks {
    private static func site(_ id: Int, latitude: Double, operators: String = "NOS",
                             technologies: String = "4g") throws -> Site {
        let json = """
        {"id":\(id),"lat":\(latitude),"lon":-9,"operators":"\(operators)","technologies":"\(technologies)"}
        """
        return try JSONDecoder().decode(Site.self, from: Data(json.utf8))
    }

    static func main() async throws {
        let here = CLLocation(latitude: 38, longitude: -9)
        let now = Date()
        func fix(_ age: Double, speed: Double = 0, accuracy: Double = 5) -> CLLocation {
            CLLocation(coordinate: here.coordinate, altitude: 0, horizontalAccuracy: accuracy,
                       verticalAccuracy: 5, course: 0, speed: speed, timestamp: now.addingTimeInterval(-age))
        }
        precondition(!fix(301).isValidFix(after: nil, now: now))
        precondition(!fix(1, accuracy: -1).isValidFix(after: nil, now: now))
        precondition(!fix(5).isValidFix(after: fix(1), now: now))
        precondition(!fix(1).shouldPublish(after: fix(2), now: now))
        precondition(fix(1, speed: 2).shouldPublish(after: fix(2), now: now))
        precondition(fix(1).shouldPublish(after: fix(12), now: now))
        // As 45 antenas mais próximas pertencem a outra rede. Filtrar só após
        // limitar a lista às primeiras 40 perderia todas as antenas da NOS.
        var sites = try (1...45).map { id in
            try site(id, latitude: 38 + Double(id) / 100_000, operators: "MEO")
        }
        let shared = try site(90, latitude: 38.001, operators: "NOS,Vodafone", technologies: "4g,5g")
        sites += [
            shared, shared,
            try site(89, latitude: 38.001001),
            try site(72, latitude: 38.003),
            try site(71, latitude: 38.003),
            try site(80, latitude: 38.005, technologies: "5g"),
            try site(92, latitude: 38.035),
            try site(93, latitude: 38.037)
        ]
        let catalog = PtoParser.parse(Data("""
        4G;268;03;41;30;1234;59;38.001;-9;A;1500;90;1800
        5G;268;01;3607953412;30;XXX;99;38.001;-9;A;645120;90;3500
        5G;262;03;3607953411;30;XXX;97;38.001;-9;A;156750;90;700
        5G;268;03;3607953413;30;XXX;98;38.005;-9;B;156750;80;700
        """.utf8))
        let ranked = NearbySitesModel.ranked(sites, from: here)
        precondition(ranked.map(\.id) == Array(1...45) + [90, 89, 71, 72, 80, 92],
                     "Remover duplicados e excluir torres a mais de 4 km antes da seleção.")
        let a = ranked[45].distance, b = ranked[46].distance
        precondition(a < b && a.rounded() == b.rounded(), "Só arredondar ao apresentar distâncias.")
        precondition(ranked[47].distance == ranked[48].distance && ranked[47].id < ranked[48].id)

        func select(_ op: Operator, _ technology: String?) -> NearbySitesModel.Selection {
            NearbySitesModel.selection(in: ranked, for: op, technology: technology, catalog: catalog)
        }
        let nos5G = select(.nos, "5g")
        precondition(nos5G.primary?.id == 80, "O 5G da torre 90 é da Vodafone.")
        precondition(nos5G.neighbors.map(\.id) == [90, 89, 71, 72, 92])
        precondition(nos5G.withinOneKm.map(\.id) == [90, 89, 71, 72, 80])
        let tower = nos5G.neighbors[0]
        precondition(tower.technologies(for: .nos, catalog: catalog) == ["4G"])
        precondition(tower.technologies(for: .vodafone, catalog: catalog) == ["5G"])
        precondition(tower.technologies(for: .nos, catalog: [:]).isEmpty)
        let bands = tower.subtitle(for: .nos, catalog: catalog)
        precondition(bands.contains("1800") && !bands.contains("3500") && !bands.contains("700"))
        precondition(select(.nos, "4g").primary?.id == 90)
        precondition(select(.nos, "4g").neighbors.map(\.id) == [89, 71, 72, 80, 92])
        precondition(select(.nos, nil).primary?.id == 90)
        let vodafone = select(.vodafone, "5g")
        precondition(vodafone.primary?.id == 90 && vodafone.neighbors.isEmpty)
        let meo = select(.meo, nil)
        precondition(meo.primary?.id == 1 && meo.neighbors.map(\.id) == Array(2...45))
        let digi = select(.digi, nil)
        precondition(digi.primary == nil && digi.neighbors.isEmpty && digi.withinOneKm.isEmpty)

        let moved = NearbySitesModel.ranked(sites, from: CLLocation(latitude: 38.035, longitude: -9))
        let next = NearbySitesModel.selection(in: moved, for: .nos, technology: "4g", catalog: catalog)
        precondition(next.primary?.id == 92 && next.neighbors.first?.id == 93)
        precondition(next.withinOneKm.map(\.id) == [92, 93])
        let model = NearbySitesModel()
        let api = APIClient.shared
        api.response = sites
        await model.update(for: here)
        precondition(model.hasLoaded && !model.isLoading && model.error == nil)
        precondition(model.sites.map(\.id) == ranked.map(\.id))

        // A resposta antiga pode chegar depois da revogação e de uma nova autorização.
        api.pause = true
        let delayed = Task { await model.update(for: here, force: true) }
        for _ in 0..<200 where api.pending == nil { try await Task.sleep(for: .milliseconds(5)) }
        guard let pending = api.pending else { preconditionFailure("A pesquisa simulada não arrancou.") }
        model.clear()
        precondition(!model.isLoading && !model.hasLoaded && model.sites.isEmpty)
        api.pause = false
        api.response = [shared]
        await model.update(for: here)
        pending.resume(returning: sites)
        await delayed.value
        precondition(model.sites.map(\.id) == [90] && model.error == nil && !model.isLoading)
        api.pause = true
        api.pending = nil
        let manual = Task { await model.update(for: here, force: true) }
        for _ in 0..<200 where api.pending == nil { try await Task.sleep(for: .milliseconds(5)) }
        guard let update = api.pending else { preconditionFailure("A atualização manual não arrancou.") }
        let nextFix = CLLocation(latitude: 38.001, longitude: -9)
        await model.update(for: nextFix)
        precondition(model.isLoading)
        update.resume(returning: sites)
        await manual.value
        precondition(model.sites == NearbySitesModel.ranked(sites, from: nextFix))
        api.pause = false
        let far = CLLocation(latitude: 38.035, longitude: -9)
        await model.update(for: far, allowNetwork: false)
        precondition(!model.covers(far) && model.sites == moved)
        await model.update(for: far)
        precondition(model.covers(far) && model.sites.map(\.id) == [90])
        await model.update(for: nil)
        precondition(!model.hasLoaded && model.sites.isEmpty)
        await model.update(for: CLLocation(latitude: 91, longitude: -9))
        precondition(!model.hasLoaded && model.sites.isEmpty)
        print("GPS OK · operador, torres partilhadas, tecnologias, distâncias, deslocação e revogação durante a pesquisa")
    }
}
#endif
