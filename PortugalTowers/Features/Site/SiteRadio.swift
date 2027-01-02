import Foundation

/// Índice de uma única ficha. As células já pertencem ao site (online + .pto),
/// mas o catálogo de azimutes pode abranger o país inteiro.
nonisolated struct SiteRadio: Sendable {
    struct Network: Identifiable, Sendable {
        let id: String
        let mcc: Int?
        let mnc: Int?
        let op: Operator?
        let stations: [Station]
        var cellCount: Int { stations.reduce(0) { $0 + $1.cellCount } }
    }

    struct Station: Identifiable, Sendable {
        let id: String
        let technology: String
        let node: Int?
        let groups: [Group]
        var isLTE: Bool { technology == "4G" }
        var isNR: Bool { technology == "5G" }
        var directions: [Sector] { groups.compactMap(\.direction) }
        var cellCount: Int { groups.reduce(0) { $0 + $1.cells.count } }
    }

    /// Uma estação por rede, tecnologia e nó. Um PCI pode repetir-se mesmo na mesma torre.
    struct MapStation: Identifiable, Equatable, Sendable {
        let id: String
        let op: Operator
        let node: Int
        let technology: String
        let cellIDs: Set<Int>

        var title: String { "\(op.rawValue) · \(technology == "5G" ? "gNB" : "eNB") \(node)" }

        func accepts(_ cell: CoverageCell, siteID: Int) -> Bool {
            cell.siteID == siteID && cell.op == op && cell.technology == technology &&
                cell.enb == node && (cellIDs.isEmpty || cellIDs.contains(cell.cid))
        }
    }

    var mapStations: [MapStation] {
        networks.flatMap { network -> [MapStation] in
            guard let op = network.op else { return [] }
            return network.stations.compactMap { station -> MapStation? in
                guard let node = station.node, station.isLTE || station.isNR else { return nil }
                let ids = Set(station.groups.flatMap { $0.cells.map(\.cid) })
                return MapStation(id: station.id, op: op, node: node, technology: station.technology, cellIDs: ids)
            }
        }
    }

    struct Group: Identifiable, Sendable {
        let id: String
        let face: Int?
        let direction: Sector?
        let cells: [SiteCell]
    }

    /// O iOS não fornece esta leitura. Aceitar apenas uma identidade explícita
    /// da mesma estação, nunca a antena mais próxima ou o resultado de um teste.
    struct ServingCell: Sendable {
        let siteID: Int
        let node: Int
        let key: SiteCell.Key
    }

    let networks: [Network]
    let currentCell: SiteCell.Key?

    private struct PLMN: Hashable {
        let mcc: Int?
        let mnc: Int?
        var op: Operator? { mcc == 268 ? mnc.flatMap(Operator.init(mnc:)) : nil }
        var id: String { "\(mcc.map(String.init) ?? "-"):\(mnc.map(String.init) ?? "-")" }
    }

    private struct Node: Hashable {
        let network: PLMN
        let technology: String
        let number: Int?
        // Sem nó ou sem PLMN completo, não assumir que duas células são da mesma estação.
        let isolatedCID: Int?

        init(network: PLMN, technology: String, number: Int?, cid: Int? = nil) {
            self.network = network
            self.technology = technology
            self.number = number
            isolatedCID = number == nil || network.mcc == nil || network.mnc == nil ? cid : nil
        }

        init(_ cell: SiteCell) {
            let network = PLMN(mcc: cell.mcc, mnc: cell.mnc)
            let technology = CellIdentity.generation(cell.technology)
            var number: Int?
            switch technology {
            case "4G":
                if (0..<(1 << 28)).contains(cell.cid) {
                    let enb = cell.cid >> 8
                    if cell.enb == nil || cell.enb == enb { number = enb }
                }
            case "5G":
                // Sem gNB explícito e compatível com o NCI não se escolhe um comprimento.
                if CellIdentity.localCellId(cid: cell.cid, enb: cell.enb, technology: technology) != nil {
                    number = cell.enb
                }
            default: break
            }
            self.init(network: network, technology: technology, number: number, cid: cell.cid)
        }

        var order: (Int, String, Int, Int) {
            (technology == "4G" ? 0 : technology == "5G" ? 1 : 2,
             technology, number ?? .max, isolatedCID ?? -1)
        }
    }

    init(site: Site, cells: [SiteCell], sectors: [Sector], serving: ServingCell? = nil) {
        if let serving, serving.siteID == site.id,
           serving.key.mcc != nil, serving.key.mnc != nil,
           cells.contains(where: { $0.key == serving.key && Node($0).number == serving.node }) {
            currentCell = serving.key
        } else {
            currentCell = nil
        }
        let byNode = Dictionary(grouping: cells, by: Node.init)
        var bearings: [Node: [Int: Set<Sector>]] = [:]
        for sector in sectors where sector.siteID == site.id {
            guard (sector.mcc ?? 268) == 268, CellIdentity.generation(sector.technology ?? "4G") == "4G",
                  let op = Operator(apiName: sector.operatorName), op.mnc == sector.mnc,
                  (0..<(1 << 20)).contains(sector.enb), (1...3).contains(sector.face),
                  (0..<360).contains(sector.azimuth),
                  sector.uncertainty.map({ (0...180).contains($0) }) ?? true else { continue }
            let network = PLMN(mcc: 268, mnc: sector.mnc)
            let node = Node(network: network, technology: "4G", number: sector.enb)
            bearings[node, default: [:]][sector.face, default: []].insert(sector)
        }

        let nodes = Dictionary(grouping: Set(byNode.keys).union(bearings.keys), by: \.network)
        let advertised = site.knownOperators.map { PLMN(mcc: 268, mnc: $0.mnc) }
        let order: [Operator] = [.digi, .meo, .nos, .vodafone]
        func rank(_ network: PLMN) -> (Int, String) {
            (network.op.flatMap { order.firstIndex(of: $0) } ?? order.count, network.id)
        }
        networks = Set(advertised).union(nodes.keys).sorted { rank($0) < rank($1) }.map { network in
            let id = "\(site.id):\(network.id)"
            let stations = (nodes[network] ?? []).sorted { $0.order < $1.order }.map { node in
                // Se os registos se contradizem, preservar as células sem escolher um azimute.
                let directions = (bearings[node] ?? [:]).compactMapValues { $0.count == 1 ? $0.first : nil }
                let stationID = "\(id):\(node.technology):\(node.number ?? -1):\(node.isolatedCID ?? -1)"
                let groups = Self.groups(id: stationID, cells: byNode[node] ?? [], directions: directions)
                return Station(id: stationID, technology: node.technology, node: node.number, groups: groups)
            }
            return Network(id: id, mcc: network.mcc, mnc: network.mnc, op: network.op, stations: stations)
        }
    }

    private static func groups(id: String, cells: [SiteCell], directions: [Int: Sector]) -> [Group] {
        let sorted = cells.sorted { ($0.arfcn ?? .max, $0.cid, $0.id) < ($1.arfcn ?? .max, $1.cid, $1.id) }
        let grouped = Dictionary(grouping: sorted) { cell -> Int in
            guard !directions.isEmpty, let face = cell.sector else { return 0 }
            return directions[face] == nil ? 0 : face
        }
        var groups = directions.keys.sorted().map { face in
            Group(id: "\(id):\(face)", face: face, direction: directions[face], cells: grouped[face] ?? [])
        }
        if let unassigned = grouped[0] {
            groups.append(Group(id: "\(id):0", face: nil, direction: nil, cells: unassigned))
        }
        return groups
    }
}
