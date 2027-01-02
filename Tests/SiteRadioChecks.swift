#if os(macOS)
import SwiftUI
import MapKit

nonisolated extension Color {
    init(hex: UInt32) { self = .clear }
}

@main struct SiteRadioChecks {
    private static func checkAliases() throws {
        let decoder = JSONDecoder()
        let rows = try decoder.decode([SiteCell].self, from: Data("""
        [{"enb_gnb_id":2916525,"mcc":268,"mnc":3,"technology":"LTE"},
         {"enb_gnb_id":2916525,"mcc":268,"mnc":3,"technology":"5G NSA"},
         {"enb_gnb_id":2916525,"mcc":268,"mnc":1,"technology":"4G"},
         {"enb_gnb_id":2916525,"mcc":208,"mnc":3,"technology":"4G"}]
        """.utf8))
        func offline(_ rat: String) -> SiteCell {
            SiteCell(cid: 2916525, enb: nil, technology: rat, mcc: 268, mnc: 3,
                     pci: nil, arfcn: nil, bandMHz: nil, tac: nil)
        }
        let aliases = ["4G", " lte-a ", "4G+", "5G", "NR", "nr-nsa"].map(offline)
        precondition(SiteCell.merged(online: rows, offline: aliases) == rows)
        precondition(rows[0].key != rows[1].key && rows[0].sector == 3 && rows[1].sector == nil)
        precondition(rows[3].sector == nil)

        let recent = try decoder.decode(RecentCellsResponse.self, from: Data("""
        {"cells":[{"enb_gnb_id":310,"enb":1,"technology":"LTE","operator":"Vodafone"},
                  {"enb_gnb_id":310,"enb":1,"technology":"4G","operator":"NOS"},
                  {"enb_gnb_id":310,"enb":1,"technology":"4G"},
                  {"enb_gnb_id":310,"enb":19,"technology":"5G NSA","operator":"NOS"}]}
        """.utf8)).cells
        precondition(recent[0].localCellId == 54 && recent[0].sector == nil && recent[0].nodeLabel == "eNB 1")
        precondition(recent[1].sector == 1 && recent[2].sector == nil)
        precondition(recent[3].nodeLabel == "gNB 19" && recent[3].localCellId == 6 && recent[3].sector == nil)
    }

    private static func checkLabels() {
        let tower = CGPoint(x: 200, y: 240)
        let size = CGSize(width: 420, height: 480)
        let base = CellLabelLayout.Reference(size: size, rect: MKMapRect(x: 127600000, y: 103700000, width: 14000, height: 9000))
        let location = base.coordinate(tower)
        let projected = base.project(location)
        precondition(hypot(tower.x - projected.x, tower.y - projected.y) < 0.001)
        var layout = CellLabelLayout(size: size, tower: tower, endpoint: nil)
        let narrow = [CGPoint(x: 158, y: 240), CGPoint(x: 188, y: 242), tower]
        var frames: [CGRect] = []
        // Células que ocupam a mesma área têm etiquetas independentes e âncoras reais.
        for _ in 0..<11 {
            let item = layout.place(ring: narrow, digits: 3)!
            precondition(!frames.contains(where: { $0.intersects(item.box) }))
            precondition(!item.box.contains(tower) && CGRect(origin: .zero, size: size).contains(item.box))
            let path = CGMutablePath()
            path.addLines(between: narrow)
            path.closeSubpath()
            precondition(path.contains(item.anchor))
            let moved = item.translated(to: CGPoint(x: item.anchor.x + 82, y: item.anchor.y - 46))
            precondition(abs(moved.center.x - item.center.x - 82) < 0.001)
            precondition(abs(moved.center.y - item.center.y + 46) < 0.001)
            frames.append(item.box)
        }
        let outside = narrow.map { CGPoint(x: $0.x + size.width, y: $0.y) }
        precondition(layout.place(ring: outside, digits: 2) == nil)
        precondition(layout.place(ring: [], digits: 2) == nil)
        var preview = CellLabelLayout(size: CGSize(width: 320, height: 292), tower: nil, endpoint: nil)
        let ring = [CGPoint(x: -10, y: 75), CGPoint(x: 202, y: 75),
                    CGPoint(x: 202, y: 195), CGPoint(x: -10, y: 195)]
        let tag = preview.place(ring: ring, digits: 11)!
        precondition(!tag.needsLine && tag.box.width > 90)
        var screen = CellLabelLayout(size: size, tower: nil, endpoint: nil)
        precondition(screen.reserve(tag) && !screen.reserve(tag))
        print("OK — etiquetas de células sobrepostas, ampliação e limites da ficha")
    }

    static func main() throws {
        checkLabels()
        try checkAliases()
        let site = try JSONDecoder().decode(Site.self, from: Data(
            #"{"id":3503,"lat":38,"lon":-9,"operators":["NOS","MEO","Vodafone","DIGI"]}"#.utf8))
        func cell(_ mnc: Int?, _ cid: Int, _ enb: Int? = nil, _ rat: String = "4G",
                  mcc: Int? = 268, pci: Int = 59) -> SiteCell {
            SiteCell(cid: cid, enb: enb, technology: rat, mcc: mcc, mnc: mnc, pci: pci,
                     arfcn: 1500, bandMHz: 1800, tac: 30)
        }
        func sector(_ op: Operator, _ enb: Int, _ face: Int, _ azimuth: Double = 21,
                    siteID: Int = 3503, mnc: Int? = nil, uncertainty: Double? = 16,
                    measured: Bool = true) -> Sector {
            Sector(siteID: siteID, operatorName: op.rawValue, mnc: mnc ?? op.mnc, enb: enb,
                   face: face, azimuth: azimuth, uncertainty: uncertainty, rangeMeters: nil,
                   measured: measured, lat: 38, lon: -9)
        }

        // No site 3503, NOS e Vodafone têm o mesmo eNB. Só a Vodafone tem azimutes.
        let base = 271062 << 8
        let directions = [sector(.vodafone, 271062, 1), sector(.vodafone, 271062, 2, 141),
                          sector(.vodafone, 271062, 3, 261)]
        let online = [cell(1, base + 51, 271062, pci: 10), cell(3, base + 51, 271062)]
        let offline = [cell(1, base + 51), cell(1, base + 54), cell(1, base + 53), cell(1, base + 257)]
        let cells = SiteCell.merged(online: online, offline: offline)
        let radio = SiteRadio(site: site, cells: cells, sectors: directions.reversed())
        precondition(radio.currentCell == nil)
        let mast = radio.mapStations.first { $0.op == .vodafone && $0.node == 271062 }!
        func accepted(_ op: Operator = .vodafone, _ cid: Int = 51, node: Int = 271062,
                      tech: String = "4G", tower: Int? = nil) -> Bool {
            mast.accepts(CoverageCell(op: op, siteID: tower ?? site.id, cid: base + cid, enb: node,
                                      technology: tech, pci: 10, localID: cid, count: 8, outline: []), siteID: site.id)
        }
        precondition(accepted() && !accepted(.nos) && !accepted(.vodafone, 52))
        precondition(!accepted(node: 271063) && !accepted(tech: "5G") && !accepted(tower: site.id + 1))
        func connected(_ id: Int, _ node: Int, _ key: SiteCell.Key) -> SiteCell.Key? {
            SiteRadio(site: site, cells: cells, sectors: directions,
                      serving: .init(siteID: id, node: node, key: key)).currentCell
        }
        precondition(connected(site.id, 271062, online[0].key) == online[0].key)
        precondition(connected(site.id, 271062, online[1].key) != online[0].key)
        precondition(connected(site.id + 1, 271062, online[0].key) == nil)
        precondition(connected(site.id, 271063, online[0].key) == nil)
        precondition(radio.networks.compactMap(\.op) == [.digi, .meo, .nos, .vodafone])
        precondition(radio.networks[0].stations.isEmpty && radio.networks[1].stations.isEmpty)
        precondition(radio.networks[2].stations[0].directions.isEmpty)
        let vodafone = radio.networks[3]
        precondition(vodafone.stations.map(\.node) == [271062, 271063] && vodafone.cellCount == 4)
        let station = vodafone.stations[0]
        precondition(station.isLTE && station.directions == directions)
        precondition(station.groups.map(\.face) == [1, 2, 3, nil])
        precondition(station.groups.map(\.cells) == [[online[0]], [], [offline[2]], [offline[1]]])
        precondition(vodafone.stations[1].directions.isEmpty)
        precondition(station.id != radio.networks[2].stations[0].id)

        // Largura variável do gNB, incluindo NSA e números de nó reutilizados em LTE.
        let lte = cell(3, 2916525)
        let apiCell = try JSONDecoder().decode(SiteCell.self, from: Data(
            #"{"enb_gnb_id":2916525,"mcc":268,"mnc":3,"technology":"4G","measurement_count":0}"#.utf8))
        precondition(lte.fromOfflineDirectory && !apiCell.fromOfflineDirectory)
        precondition(SiteCell.merged(online: [apiCell], offline: [lte]) == [apiCell])
        let nr = [cell(3, 181485781, 11077, "5G NSA"), cell(3, 509165699, 31077, "5G"),
                  cell(3, 509165700, 31077, "NR"), cell(3, 509165779, nil, "5G"),
                  cell(3, 509165780, nil, "5G")]
        let bearings = [sector(.nos, 11077, 1), sector(.nos, 11392, 3, 0, uncertainty: nil, measured: false)]
        let mixed = SiteRadio(site: site, cells: nr + [lte], sectors: bearings).networks[2]
        precondition(mixed.stations.map(\.node) == [11077, 11392, 11077, 31077, nil, nil])
        precondition(mixed.stations[0].cellCount == 0 && mixed.stations[0].directions == [bearings[0]])
        precondition(mixed.stations[1].groups[0].cells == [lte] && mixed.stations[1].directions == [bearings[1]])
        precondition(mixed.stations.dropFirst(2).allSatisfy { $0.isNR && $0.directions.isEmpty })
        precondition(mixed.stations[3].cellCount == 2 && Set(mixed.stations.map(\.id)).count == 6)

        // Todos os algarismos, incluindo o zero, com o mesmo PCI.
        for op in Operator.allCases {
            let rows = (0...9).map { cell(op.mnc, 256 + $0) }
            let faces = (1...3).map { sector(op, 1, $0) }
            let result = SiteRadio(site: site, cells: rows, sectors: faces)
            let groups = result.networks.first { $0.op == op }!.stations[0].groups
            let expected = op == .digi || op == .nos
                ? [[0, 1, 4, 7], [2, 5, 8], [3, 6, 9]] : [[1], [2], [3], [0, 4, 5, 6, 7, 8, 9]]
            precondition(groups.map { $0.cells.compactMap(\.localCellId) } == expected)
        }

        var foreign = sector(.nos, 1, 1)
        foreign.mcc = 208
        var nrSector = sector(.nos, 1, 1)
        nrSector.technology = "5G NSA"
        let invalid = [foreign, nrSector, sector(.nos, 1, 1, siteID: 1), sector(.nos, 1, 1, mnc: 1),
                       sector(.nos, 1, 0), sector(.nos, 1, 4), sector(.nos, -1, 1), sector(.nos, 1 << 20, 1),
                       sector(.nos, 1, 1, -1), sector(.nos, 1, 1, 360), sector(.nos, 1, 1, .nan),
                       sector(.nos, 1, 1, uncertainty: .infinity), sector(.nos, 1, 1, uncertainty: -1)]
        precondition(SiteRadio(site: site, cells: [], sectors: invalid).networks.allSatisfy { $0.stations.isEmpty })
        let rows = [cell(3, 257, 1, mcc: 208), cell(3, 257, 1, mcc: nil), cell(nil, 257, 1),
                    cell(3, 257, 2), cell(3, 1 << 28, 1), cell(3, -1, 1), cell(3, 257, 1, "3G")]
        let isolated = SiteRadio(site: site, cells: rows, sectors: [sector(.nos, 1, 1)])
        precondition(isolated.networks.filter { $0.op == nil }.count == 3)
        precondition(isolated.networks.reduce(0) { $0 + $1.cellCount } == rows.count)
        precondition(isolated.networks.flatMap(\.stations).allSatisfy { $0.directions.isEmpty || $0.cellCount == 0 })
        let repeats = [sector(.nos, 1, 1), sector(.nos, 1, 1)]
        let matched = SiteRadio(site: site, cells: [cell(3, 257)], sectors: repeats)
        precondition(matched.networks[2].stations[0].directions.count == 1)
        let conflict = SiteRadio(site: site, cells: [cell(3, 257)], sectors: repeats + [sector(.nos, 1, 1, 90)])
        precondition(conflict.networks[2].stations[0].directions.isEmpty)
        print("OK — associação de operadores, estações, setores LTE e células 4G/5G.")
    }
}
#endif
