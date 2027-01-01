import SwiftUI

/// Separador Comunidade: o que o site mostra em /estatisticas, /ranking, /speedtest,
/// /contribuidores e /celulas, num painel nativo com "Ver tudo" para cada secção.
struct CommunityView: View {
    @Binding var showSettings: Bool
    @State private var model = CommunityModel()
    @Environment(SiteDirectory.self) private var directory
    @Environment(LocationService.self) private var location

    private static let preview = 5

    var body: some View {
        NavigationStack {
            Group {
                if model.everythingFailed {
                    ContentUnavailableView {
                        Label("Sem ligação", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text("Não conseguimos carregar os dados da comunidade. Verifica a ligação à internet.")
                    } actions: {
                        Button("Tentar novamente") { Task { await model.load() } }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    list
                }
            }
            .navigationTitle("Comunidade")
            .toolbar { SettingsToolbar(showSettings: $showSettings) }
            .task { if !model.hasLoaded { await model.load() } }
            .task(id: location.location.map { Int($0.coordinate.latitude * 50) * 100_000 + Int($0.coordinate.longitude * 50) }) {
                await model.updateRegion(for: location.location)
            }
        }
    }

    private var list: some View {
        List {
            networkSection
            regionSection
            rankingSection
            speedTestsSection
            contributorsSection
            cellsSection
            webSection
        }
        .refreshable { await model.load() }
        .navigationDestination(for: CommunityRoute.self) { route in
            switch route {
            case .ranking: OperatorRankingView(model: model)
            case .regions: RegionsView(model: model)
            case .speedTests: SpeedTestsListView(model: model)
            case .contributors: ContributorsListView(model: model)
            case .cells: RecentCellsView(model: model)
            case .tower(let tower): CommunityTowerView(tower: tower).id(tower)
            }
        }
    }

    // MARK: Rede mapeada (/estatisticas)

    @ViewBuilder
    private var networkSection: some View {
        Section {
            switch model.stats {
            case .loading: LoadingRow()
            case .failed(let message): RetryRow(message: message) { await model.load() }
            case .loaded(let stats):
                let mapped = directory.isReady ? directory.siteCount : nil
                HStack(alignment: .firstTextBaseline) {
                    BigNumber(value: stats.totalSites.formatted(), label: "torres no mapa")
                    Spacer()
                    if let mapped {
                        BigNumber(value: mapped.formatted(),
                                  label: "com células · \(Self.percent(mapped, of: stats.totalSites))",
                                  alignment: .trailing)
                    }
                }
                .padding(.vertical, 4)
                OperatorBars(totals: stats.sitesPerOperator, mapped: directory.isReady ? directory.mappedPerOperator : nil)
            }
        } header: {
            Text("Torres mapeadas")
        } footer: {
            if let stats = model.stats.value {
                Text("Uma torre conta como mapeada quando já tem pelo menos uma célula confirmada pela comunidade. As restantes estão no mapa, mas ninguém mediu lá nenhuma célula. \(stats.sharedTowers.formatted()) mastros são partilhados por mais de um operador.")
            }
        }
    }

    static func percent(_ part: Int, of total: Int) -> String {
        guard total > 0 else { return "—" }
        return (Double(part) / Double(total)).formatted(.percent.precision(.fractionLength(0...1)))
    }

    // MARK: A tua região (/ranking, por NUTS 3)

    @ViewBuilder
    private var regionSection: some View {
        if let regional = model.regionalRanking, let name = regional.region {
            Section {
                ForEach(regional.ranking) { OperatorRankRow(rank: $0) }
                NavigationLink(value: CommunityRoute.regions) {
                    Label("Ver todas as regiões", systemImage: "map")
                }
            } header: {
                Text("Mais rápida em \(name)")
            } footer: {
                let tests = regional.ranking.reduce(0) { $0 + $1.tests }
                Text("Na tua região, com base em \(tests.formatted()) testes. Um operador precisa de pelo menos \(regional.minPlaces ?? 3) locais medidos para ter posição.")
            }
        } else if let region = model.userRegionRank {
            Section {
                RegionPlaceRow(position: 1, operatorName: region.leader, mbps: region.scoreMbps)
                if let runner = region.runnerUp, let score = region.runnerUpScoreMbps {
                    RegionPlaceRow(position: 2, operatorName: runner, mbps: score)
                }
                NavigationLink(value: CommunityRoute.regions) {
                    Label("Ver todas as regiões", systemImage: "map")
                }
            } header: {
                Text("Mais rápida em \(region.region)")
            } footer: {
                let summary = Text("Velocidade típica de download na tua região, com base em \(region.tests.formatted()) testes feitos em \(region.places.formatted()) locais.")
                if region.enoughData {
                    summary
                } else {
                    summary
                    Text("Ainda há poucos locais medidos, por isso o resultado é provisório.")
                }
            }
        }
    }

    // MARK: Ranking de velocidade (/ranking)

    @ViewBuilder
    private var rankingSection: some View {
        Section {
            switch model.ranking {
            case .loading: LoadingRow()
            case .failed(let message):
                RetryRow(message: message) { await model.load() }
                if model.regions.value != nil && model.userRegionRank == nil && model.regionalRanking == nil {
                    NavigationLink(value: CommunityRoute.regions) {
                        Label("Por região", systemImage: "map")
                    }
                }
            case .loaded(let response):
                ForEach(response.ranking) { rank in
                    NavigationLink(value: CommunityRoute.ranking) { OperatorRankRow(rank: rank) }
                }
                if model.userRegionRank == nil && model.regionalRanking == nil {
                    NavigationLink(value: CommunityRoute.regions) {
                        Label("Por região", systemImage: "map")
                    }
                }
            }
        } header: {
            Text("Mais rápida em Portugal")
        } footer: {
            if let response = model.ranking.value {
                if response.provisional {
                    Text("Resultados provisórios do \(response.period). O índice combina a velocidade típica de download (70%) e de upload (30%).")
                } else {
                    Text("Resultados do \(response.period). O índice combina a velocidade típica de download (70%) e de upload (30%).")
                }
            }
        }
    }

    // MARK: Speedtests (/speedtest)

    @ViewBuilder
    private var speedTestsSection: some View {
        Section {
            switch model.speedTests {
            case .loading: LoadingRow()
            case .failed(let message): RetryRow(message: message) { await model.load() }
            case .loaded(let tests) where tests.isEmpty:
                Text("Ainda não há testes esta semana.").foregroundStyle(.secondary)
            case .loaded(let tests):
                ForEach(Array(tests.prefix(Self.preview).enumerated()), id: \.element.id) { index, test in
                    SpeedTestRow(position: index + 1, test: test)
                }
                if tests.count > Self.preview {
                    NavigationLink("Ver os \(tests.count) mais rápidos", value: CommunityRoute.speedTests)
                }
            }
        } header: {
            Text("Downloads mais rápidos da semana")
        }
    }

    // MARK: Contribuidores (/contribuidores)

    @ViewBuilder
    private var contributorsSection: some View {
        Section {
            switch model.contributors {
            case .loading: LoadingRow()
            case .failed(let message): RetryRow(message: message) { await model.load() }
            case .loaded(let people):
                ForEach(Array(people.prefix(Self.preview).enumerated()), id: \.element.id) { index, person in
                    ContributorRow(position: index + 1, contributor: person)
                }
                if people.count > Self.preview {
                    NavigationLink("Ver o ranking completo", value: CommunityRoute.contributors)
                }
            }
        } header: {
            Text("Quem mais contribuiu este mês")
        } footer: {
            Text("Cada célula vale 1 ponto a quem a encontra primeiro e meio ponto a quem a mede depois. Mapear zonas novas compensa mais.")
        }
    }

    // MARK: Células (/celulas)

    @ViewBuilder
    private var cellsSection: some View {
        Section {
            switch model.cells {
            case .loading: LoadingRow()
            case .failed(let message): RetryRow(message: message) { await model.load() }
            case .loaded(let cells):
                ForEach(cells.prefix(Self.preview)) { RecentCellRow(cell: $0) }
                if cells.count > Self.preview {
                    NavigationLink("Ver as \(cells.count) mais recentes", value: CommunityRoute.cells)
                }
            }
        } header: {
            Text("Últimas células confirmadas")
        }
    }

    // MARK: Site

    private var webSection: some View {
        Section {
            WebLink(title: "Espetro por operador", symbol: "waveform", path: "/espetro")
            WebLink(title: "Relatório semestral", symbol: "doc.richtext", path: "/relatorio")
            WebLink(title: "Estatísticas completas", symbol: "chart.bar.xaxis", path: "/estatisticas")
        } header: {
            Text("Mais no site")
        }
    }
}

enum CommunityRoute: Hashable {
    case ranking, regions, speedTests, contributors, cells
    case tower(CommunityTower)
}

private struct CommunityTowerView: View {
    let tower: CommunityTower
    @State private var result: CommunityModel.Load<SiteDetail> = .loading
    @State private var attempt = 0

    var body: some View {
        Group {
            switch result {
            case .loaded(let detail):
                SiteDetailView(detail: detail)
            case .loading:
                ProgressView("A carregar…")
                    .navigationTitle("Antena \(tower.id)")
                    .navigationBarTitleDisplayMode(.inline)
            case .failed(let message):
                ContentUnavailableView {
                    Label("Antena \(tower.id)", systemImage: "antenna.radiowaves.left.and.right")
                } description: {
                    Text(message)
                } actions: {
                    Button("Tentar novamente") {
                        result = .loading
                        attempt += 1
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .task(id: attempt) {
            guard case .loading = result else { return }
            do {
                let detail = try await APIClient.shared.site(id: tower.id)
                guard !Task.isCancelled else { return }
                guard tower.matches(detail) else { throw APIError.decoding }
                result = .loaded(detail)
            } catch {
                if !Task.isCancelled { result = .failed(error.localizedDescription) }
            }
        }
    }
}

private extension View {
    @ViewBuilder
    func towerLink(_ tower: CommunityTower?, section: String) -> some View {
        if let tower {
            NavigationLink(value: CommunityRoute.tower(tower)) { self }
                .accessibilityIdentifier("community.\(section).tower.\(tower.id)")
        } else {
            self
        }
    }
}

// MARK: - Ecrãs "Ver tudo"

struct OperatorRankingView: View {
    let model: CommunityModel

    var body: some View {
        List {
            if let response = model.ranking.value {
                ForEach(response.ranking) { rank in
                    Section {
                        OperatorRankRow(rank: rank)
                        LabeledContent("Download típico", value: "\(CommunityFormat.mbps(rank.scoreMbps)) Mbps")
                        LabeledContent("Mediana", value: "\(CommunityFormat.mbps(rank.medianDownloadMbps)) Mbps")
                        if let p90 = rank.p90DownloadMbps {
                            LabeledContent("P90", value: "\(CommunityFormat.mbps(p90)) Mbps")
                        }
                        if let best = rank.bestDownloadMbps {
                            LabeledContent("Melhor teste", value: "\(CommunityFormat.mbps(best)) Mbps")
                        }
                        LabeledContent("Upload típico", value: "\(CommunityFormat.mbps(rank.medianUploadMbps)) Mbps")
                        if let share = rank.share5GPct {
                            LabeledContent("Testes em 5G SA", value: (share / 100).formatted(.percent.precision(.fractionLength(0))))
                        }
                        LabeledContent("Testes", value: rank.tests.formatted())
                        LabeledContent("Locais", value: rank.places.formatted())
                    }
                    .monospacedDigit()
                }
                Section {
                } footer: {
                    Text("""
                    Os testes são agrupados por local e em cada local conta a mediana, para que muitos testes \
                    no mesmo sítio não pesem demasiado. O P90 é a velocidade que só 10% dos testes ultrapassam. \
                    Um operador precisa de pelo menos \(response.minPlaces ?? 5) locais medidos para entrar na \
                    classificação. Como cada pessoa escolhe onde testar, isto não é um ensaio controlado nem mede a cobertura.
                    """)
                }
            }
        }
        .navigationTitle(model.ranking.value.map { Text($0.period.capitalizedFirst) } ?? Text("Ranking"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.load() }
    }
}

struct RegionsView: View {
    let model: CommunityModel

    var body: some View {
        Group {
            switch model.regions {
            case .loading: ProgressView()
            case .failed(let message):
                ContentUnavailableView {
                    Label("Sem resultados por região", systemImage: "map")
                } description: { Text(message) } actions: {
                    Button("Tentar novamente") { Task { await model.load() } }
                }
            case .loaded(let response):
                List(response.regions) { RegionRow(region: $0) }
            }
        }
        .navigationTitle("Por região")
        .refreshable { await model.load() }
    }
}

struct SpeedTestsListView: View {
    let model: CommunityModel

    var body: some View {
        List(Array((model.speedTests.value ?? []).enumerated()), id: \.element.id) { index, test in
            SpeedTestRow(position: index + 1, test: test)
        }
        .navigationTitle("Downloads mais rápidos")
        .refreshable { await model.load() }
    }
}

struct ContributorsListView: View {
    let model: CommunityModel

    var body: some View {
        List(Array((model.contributors.value ?? []).enumerated()), id: \.element.id) { index, person in
            ContributorRow(position: index + 1, contributor: person, detailed: true)
        }
        .navigationTitle("Contribuidores")
        .refreshable { await model.load() }
    }
}

struct RecentCellsView: View {
    let model: CommunityModel

    var body: some View {
        List(model.cells.value ?? []) { RecentCellRow(cell: $0) }
            .navigationTitle("Últimas células")
            .refreshable { await model.load() }
    }
}

// MARK: - Linhas

private struct PositionBadge: View {
    let position: Int?

    var body: some View {
        Text(position.map(String.init) ?? "–")
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .foregroundStyle((position ?? 99) <= 3 ? Palette.accent : .secondary)
            .frame(minWidth: 22)
            .accessibilityLabel(position.map { Text("\($0).º lugar") } ?? Text("Sem posição"))
    }
}

private struct OperatorRankRow: View {
    let rank: OperatorRank

    var body: some View {
        HStack(spacing: 12) {
            PositionBadge(position: rank.position)
            if let op = rank.op { OperatorBadge(op: op, size: 28).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) {
                Text(rank.operatorName).font(.body.weight(.semibold))
                Text("\(CommunityFormat.mbps(rank.scoreMbps)) ↓ · \(CommunityFormat.mbps(rank.medianUploadMbps)) ↑ Mbps")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let index = rank.index, rank.enoughData {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(index.formatted(.number.precision(.fractionLength(0))))
                        .font(.title3.weight(.bold).monospacedDigit())
                    Text("/100").font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("Dados insuficientes").font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct RegionRow: View {
    let region: RegionRank

    var body: some View {
        HStack(spacing: 12) {
            if let op = Operator(apiName: region.leader) { OperatorBadge(op: op, size: 28) }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(region.region).font(.body.weight(.semibold))
                    if !region.enoughData {
                        Text("Provisório").font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Palette.warning.opacity(0.15), in: Capsule())
                            .foregroundStyle(Palette.warning)
                    }
                }
                Group {
                    if let runner = region.runnerUp, let score = region.runnerUpScoreMbps {
                        Text("2.º \(runner) · \(CommunityFormat.mbps(score)) Mbps")
                    } else {
                        Text("Só um operador medido")
                    }
                }
                .font(.subheadline).foregroundStyle(.secondary)
                Text("\(region.tests.formatted()) testes · \(region.places.formatted()) locais")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text(CommunityFormat.mbps(region.scoreMbps)).font(.body.weight(.semibold).monospacedDigit())
                Text("Mbps").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SpeedTestRow: View {
    let position: Int
    let test: CommunitySpeedTest
    private var tower: CommunityTower? { CommunityTower(test.siteID) }

    var body: some View {
        HStack(spacing: 12) {
            PositionBadge(position: position)
            if let op = test.operatorName.flatMap(Operator.init(apiName:)) { OperatorBadge(op: op, size: 28) }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    (test.nickname.map { Text($0) } ?? Text("Anónimo")).font(.body.weight(.medium)).lineLimit(1)
                    if let tech = test.technology { TechBadge(text: tech) }
                }
                Text(subtitle).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text(CommunityFormat.mbps(test.downloadMbps)).font(.body.weight(.semibold).monospacedDigit())
                Text("Mbps").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .towerLink(tower, section: "speed")
    }

    private var subtitle: String {
        var parts = ["↑ \(CommunityFormat.mbps(test.uploadMbps)) Mbps"]
        if let tower { parts.insert(String(localized: "Torre \(tower.id)"), at: 0) }
        return parts.joined(separator: " · ")
    }
}

private struct ContributorRow: View {
    let position: Int
    let contributor: Contributor
    var detailed = false

    var body: some View {
        HStack(spacing: 12) {
            PositionBadge(position: position)
            VStack(alignment: .leading, spacing: 2) {
                Text(contributor.nickname).font(.body.weight(.medium)).lineLimit(1)
                Text(subtitle).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    .lineLimit(detailed ? 2 : 1)
            }
            Spacer(minLength: 8)
            if let points = contributor.points {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(CommunityFormat.points(points)).font(.body.weight(.semibold).monospacedDigit())
                    Text("pontos").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let c = contributor.cellCount { parts.append(String(localized: "\(c) células")) }
        if let d = contributor.discoveries {
            parts.append(detailed ? String(localized: "\(d) descobertas") : String(localized: "\(d) novas", comment: "Células descobertas"))
        }
        if detailed {
            parts.append(String(localized: "\(contributor.measurementCount) medições"))
            if let s = contributor.speedtestCount, s > 0 { parts.append(String(localized: "\(s) testes de velocidade")) }
        }
        return parts.joined(separator: " · ")
    }
}

private struct RecentCellRow: View {
    let cell: RecentCell
    private var tower: CommunityTower? { CommunityTower(cell.siteID) }

    var body: some View {
        HStack(spacing: 12) {
            if let op = cell.op { OperatorBadge(op: op, size: 28) }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(cell.enb.map { "\(cell.technology == "5G" ? "gNB" : "eNB") \($0.formatted())" } ?? "CID \(cell.cid)")
                        .font(.body.weight(.medium).monospacedDigit())
                    TechBadge(text: cell.bandMHz.map { "\(cell.technology) · \($0)" } ?? cell.technology)
                }
                Text(subtitle).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .towerLink(tower, section: "cell")
    }

    private var subtitle: String {
        var parts: [String] = []
        if let sector = cell.sector { parts.append("S\(sector)") }
        if let lcid = cell.localCellId { parts.append("LCID \(lcid)") }
        if let pci = cell.pci { parts.append("PCI \(pci)") }
        if let tower { parts.insert(String(localized: "Torre \(tower.id)"), at: 0) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Peças

private struct BigNumber: View {
    let value: String
    let label: LocalizedStringKey
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(value).font(.largeTitle.weight(.bold)).monospacedDigit()
            Text(label).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Torres de cada operador: a barra enche com a parte já mapeada (com eNB/gNB confirmado).
private struct OperatorBars: View {
    let totals: [String: Int]
    let mapped: [Operator: Int]?

    var body: some View {
        ForEach(sortedOperators) { op in
            let total = total(op)
            let done = mapped?[op]
            HStack(spacing: 12) {
                OperatorBadge(op: op, size: 28)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(op.rawValue).font(.body.weight(.medium))
                        Spacer()
                        if let done {
                            Text(CommunityView.percent(done, of: total)).font(.body.weight(.semibold).monospacedDigit())
                        }
                    }
                    GeometryReader { geo in
                        Capsule().fill(.quaternary)
                            .overlay(alignment: .leading) {
                                Capsule().fill(op.color)
                                    .frame(width: max(6, geo.size.width * fraction(done ?? total, of: total)))
                            }
                    }
                    .frame(height: 6)
                    (done.map { Text("\($0.formatted()) de \(total.formatted()) torres") } ?? Text("\(total.formatted()) torres"))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(done.map { Text("\(op.rawValue): \($0.formatted()) de \(total.formatted()) torres mapeadas") }
                                ?? Text("\(op.rawValue): \(total.formatted()) torres"))
        }
    }

    /// Como no site: do operador mais mapeado para o menos mapeado.
    private var sortedOperators: [Operator] {
        guard let mapped else { return Operator.allCases }
        return Operator.allCases.sorted { fraction(mapped[$0] ?? 0, of: total($0)) > fraction(mapped[$1] ?? 0, of: total($1)) }
    }

    private func total(_ op: Operator) -> Int {
        totals.first { $0.key.caseInsensitiveCompare(op.rawValue) == .orderedSame }?.value ?? 0
    }

    private func fraction(_ part: Int, of total: Int) -> Double {
        total > 0 ? min(1, Double(part) / Double(total)) : 0
    }
}

private struct RegionPlaceRow: View {
    let position: Int
    let operatorName: String
    let mbps: Double

    var body: some View {
        HStack(spacing: 12) {
            PositionBadge(position: position)
            if let op = Operator(apiName: operatorName) { OperatorBadge(op: op, size: 28).accessibilityHidden(true) }
            Text(operatorName).font(.body.weight(.semibold))
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(CommunityFormat.mbps(mbps)).font(.title3.weight(.bold).monospacedDigit())
                Text("Mbps").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LoadingRow: View {
    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text("A carregar…").foregroundStyle(.secondary)
        }
    }
}

private struct RetryRow: View {
    let message: String
    let retry: () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(Palette.warning)
            Button("Tentar novamente") { Task { await retry() } }
        }
        .padding(.vertical, 4)
    }
}

private struct WebLink: View {
    let title: LocalizedStringKey
    let symbol: String
    let path: String

    var body: some View {
        Link(destination: APIConfig.baseURL.appending(path: path)) {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .foregroundStyle(.primary)
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
