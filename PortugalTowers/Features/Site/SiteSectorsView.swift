import SwiftUI

/// Uma secção da ficha por rede. A seleção de um setor é local a cada estação.
struct SiteSectorsView: View {
    let radio: SiteRadio
    let loading: Bool

    var body: some View {
        ForEach(radio.networks) { network in
            if !network.stations.isEmpty {
                Section {
                    ForEach(network.stations) { station in
                        StationRows(network: network, station: station,
                                    first: station.id == network.stations.first?.id,
                                    current: radio.currentCell, loading: loading)
                    }
                }
                .listRowBackground(SectorStyle.card)
                .listRowSeparatorTint(SectorStyle.line)
            }
        }
    }
}

enum SectorStyle {
    static let background = Color(light: 0xFFFFFF, dark: 0x121317)
    static let card = Color(light: 0xFFFFFF, dark: 0x1D1F24)
    static let line = Color(light: 0xDADDE4, dark: 0x343742)
    static let text = Color.primary
    static let muted = Color(light: 0x555C68, dark: 0xACB1BC)

    // Cores dominantes dos ficheiros logo_operator_*. No fundo escuro
    // aclaramos o tom da marca para que as legendas e os traços continuem legíveis.
    static func color(_ op: Operator?) -> Color {
        switch op {
        case .digi: Color(light: 0x002BFF, dark: 0x8095FF)
        case .meo: Color(light: 0x2E26FF, dark: 0x9793FF)
        case .nos: Color(light: 0x000000, dark: 0xFFFFFF)
        case .vodafone: Color(light: 0xEE3023, dark: 0xFF8279)
        case nil: muted
        }
    }
}

private struct StationRows: View {
    let network: SiteRadio.Network
    let station: SiteRadio.Station
    let first: Bool
    let current: SiteCell.Key?
    let loading: Bool
    @State private var selected: Int?
    @State private var showingHelp = false
    @State private var expanded: Set<String> = []

    private var accent: Color { SectorStyle.color(network.op) }
    private var selection: Int? { station.directions.first { $0.face == selected }?.face }
    private var currentFace: Int? {
        station.groups.first { $0.cells.contains { $0.key == current } }?.face
    }

    // O centro repõe também as linhas abertas manualmente, mesmo sem filtro ativo.
    private var compassSelection: Binding<Int?> {
        Binding(get: { selection }, set: { face in
            expanded.removeAll()
            selected = face
        })
    }

    var body: some View {
        VStack(spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    if first { operatorLabel }
                    Spacer(minLength: 0)
                    stationLabel
                }
                VStack(alignment: .leading, spacing: 6) {
                    if first { operatorLabel }
                    stationLabel
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !station.directions.isEmpty {
                SiteSectorCompass(stationID: station.id, directions: station.directions, accent: accent,
                                  currentFace: currentFace, selected: compassSelection)
            }
        }
        .padding(.top, first ? 4 : 0)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))

        ForEach(station.groups.filter { selection == nil || $0.face == selection }) { group in
            CellGroupRow(group: group, station: station, accent: accent, current: current,
                         filtered: selection != nil, expanded: $expanded)
                .listRowInsets(EdgeInsets(top: 3, leading: 16, bottom: 3, trailing: 16))
        }
    }

    private var operatorLabel: some View {
        HStack(spacing: 8) {
            if let op = network.op {
                OperatorBadge(op: op, size: 23)
                Text(verbatim: op.rawValue)
            } else if let mcc = network.mcc, let mnc = network.mnc {
                Text(verbatim: String(format: "%03d-%02d", mcc, mnc))
            } else {
                Text("Operador desconhecido")
            }
        }
        .font(.headline)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("site.operator.\(network.mnc ?? -1)")
    }

    private var stationLabel: some View {
        HStack(spacing: 8) {
            Text(verbatim: station.technology)
                .font(.caption.bold()).foregroundStyle(accent)
                .padding(.vertical, 4).padding(.horizontal, 8)
                .background(accent.opacity(0.10), in: Capsule())
            if station.isLTE || station.isNR {
                let label = station.isNR ? "gNB" : "eNB"
                Text(verbatim: "\(label) \(station.node.map(String.init) ?? "—")")
                    .font(.subheadline.monospacedDigit().weight(.medium))
                    .accessibilityIdentifier("site.station.\(station.id)")
            }
            if loading && station.isLTE && station.directions.isEmpty {
                ProgressView().controlSize(.small)
            } else if !station.directions.isEmpty {
                Button("Setores", systemImage: "info.circle") { showingHelp = true }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(accent)
                    .popover(isPresented: $showingHelp) {
                        Text("A área sombreada indica a incerteza do azimute. A associação das células aos setores é estimada pelo Cell ID local.")
                            .font(.subheadline)
                            .padding()
                            .frame(idealWidth: 280)
                            .presentationCompactAdaptation(.popover)
                    }
            }
        }
    }
}

private struct CellGroupRow: View {
    let group: SiteRadio.Group
    let station: SiteRadio.Station
    let accent: Color
    let current: SiteCell.Key?
    let filtered: Bool
    @Binding var expanded: Set<String>

    private var bands: String {
        let bands = Set(group.cells.compactMap(\.bandMHz)).sorted().map(String.init)
        return bands.isEmpty ? station.technology : bands.joined(separator: " · ") + " MHz"
    }

    private var pcis: String {
        Set(group.cells.compactMap(\.pci)).sorted().map(String.init).joined(separator: ", ")
    }

    private var isOpen: Bool { filtered || expanded.contains(group.id) }
    private var containsCurrent: Bool { group.cells.contains { $0.key == current } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if filtered || group.cells.isEmpty {
                heading
            } else {
                Button {
                    if isOpen { expanded.remove(group.id) } else { expanded.insert(group.id) }
                } label: {
                    HStack(spacing: 6) {
                        heading
                        Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                            .font(.caption.bold()).foregroundStyle(SectorStyle.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("site.group.\(group.id)")
            }
            if isOpen {
                if station.directions.isEmpty {
                    Text("Sem azimutes disponíveis").font(.caption).foregroundStyle(SectorStyle.muted)
                }
                ForEach(group.cells, id: \.key) { cell in
                    CellMetrics(cell: cell, station: station, accent: accent, isCurrent: current == cell.key)
                }
                .padding(.bottom, 6)
            }
        }
    }

    private var heading: some View {
        HStack(spacing: 10) {
            if let face = group.face {
                Text(verbatim: "S\(face)")
                    .font(.footnote.bold()).foregroundStyle(accent)
                    .frame(width: 32, height: 32)
                    .background(accent.opacity(0.10), in: Circle())
            }
            VStack(alignment: .leading, spacing: 2) {
                if group.face == nil && !station.directions.isEmpty {
                    Text("Sem setor identificado").font(.caption).foregroundStyle(SectorStyle.muted)
                }
                if group.cells.isEmpty {
                    Text("Sem células associadas").font(.subheadline).foregroundStyle(SectorStyle.muted)
                } else {
                    Text(verbatim: bands).font(.subheadline.weight(.semibold))
                    HStack(spacing: 5) {
                        Text("\(group.cells.count) células")
                        if !pcis.isEmpty { Text(verbatim: "· PCI \(pcis)") }
                    }
                    .font(.caption).foregroundStyle(SectorStyle.muted)
                    if containsCurrent { Text("Célula atual").font(.caption.bold()).foregroundStyle(accent) }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
    }
}

private struct CellMetrics: View {
    let cell: SiteCell
    let station: SiteRadio.Station
    let accent: Color
    let isCurrent: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(verbatim: cell.bandMHz.map { "\(cell.technology) · \($0) MHz" } ?? cell.technology)
                    .font(.subheadline.bold()).foregroundStyle(accent)
                Spacer(minLength: 4)
                if isCurrent {
                    Text("Célula atual").font(.caption.bold()).foregroundStyle(accent)
                } else {
                    (cell.fromOfflineDirectory ? Text("base offline") : Text("\(cell.measurementCount) medições"))
                        .font(.caption).foregroundStyle(SectorStyle.muted)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading),
                                     count: typeSize.isAccessibilitySize ? 1 : 3),
                      alignment: .leading, spacing: 9) {
                metric(station.isNR ? "NCI" : station.isLTE ? "ECI" : "CID", cell.cid)
                metric("Cell ID", CellIdentity.localCellId(cid: cell.cid, enb: station.node, technology: station.technology))
                if station.isNR || station.isLTE { metric(station.isNR ? "gNB" : "eNB", station.node) }
                metric(station.isNR ? "NR-ARFCN" : station.isLTE ? "EARFCN" : "ARFCN", cell.arfcn)
                metric("PCI", cell.pci)
                metric("TAC", cell.tac)
            }
        }
        .padding(12)
        .background(Palette.background, in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            if isCurrent { RoundedRectangle(cornerRadius: 14).strokeBorder(accent, lineWidth: 1.5) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("site.cell.\(cell.mnc ?? -1).\(cell.cid)")
    }

    private func metric(_ key: String, _ value: Int?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: key).font(.caption2).foregroundStyle(SectorStyle.muted)
            Text(verbatim: value.map(String.init) ?? "—")
                .font(.footnote.monospacedDigit().weight(.medium))
                .lineLimit(1).minimumScaleFactor(0.68)
        }
    }
}
