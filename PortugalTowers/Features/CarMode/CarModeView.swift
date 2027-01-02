import MapKit
import SwiftUI

/// Modo carro, como o do Android: mapa a seguir o carro, o trajeto, as antenas à volta,
/// a antena provável ligada por uma linha, a tecnologia em grande com as trocas, e o speedtest
/// (manual ou em série). Ecrã sempre ligado; com o ecrã bloqueado continua na Dynamic Island.
struct CarModeView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(RadioStatus.self) private var radio
    @Environment(AppSettings.self) private var settings
    @Environment(LocationService.self) private var locationService
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Namespace private var mapScope
    @State private var model = CarModeModel()
    @State private var camera: MapCameraPosition = .userLocation(followsHeading: true, fallback: .automatic)
    @State private var exploration = CarModeMapExplorer()
    @State private var showChanges = false
    @State private var showSeries = false
    @State private var showServers = false
    @State private var showCarPlay = false
    @State private var confirmWiFi = false

    private var compact: Bool { verticalSizeClass == .compact }

    var body: some View {
        ZStack {
            map
            VStack(spacing: 10) {
                if compact {
                    HStack(spacing: 14) {
                        topBar
                        mapButtons
                    }
                    Spacer(minLength: 0)
                    HStack(alignment: .bottom, spacing: 10) {
                        towerCard
                        speedTestCard
                    }
                } else {
                    topBar
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 8) {
                            TowerLegendButton(mode: .car(model.currentOperator))
                            carPlayButton
                        }
                        Spacer(minLength: 4)
                        mapButtons
                    }
                    Spacer(minLength: 0)
                    towerCard
                    speedTestCard
                }
            }
            .frame(maxWidth: compact ? .infinity : 620)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .mapScope(mapScope)
        #if DEBUG && targetEnvironment(simulator)
        // Capturas do percurso no simulador, sem alterar a autorização ou iniciar testes.
        .task {
            guard UserDefaults.standard.string(forKey: "captureScreen") == "car",
                  UserDefaults.standard.bool(forKey: "captureDestinations") else { return }
            showCarPlay = true
        }
        #endif
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            model.start(radio: radio, settings: settings, heading: { [locationService] in locationService.heading })
        }
        .onChange(of: locationService.isDenied, initial: true) { _, denied in
            if denied { model.clearPosition() }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            model.stop()
        }
        // Em paisagem as folhas não devem ocultar a viagem e acionar onDisappear.
        .sheet(isPresented: $showChanges) { changesSheet.presentationCompactAdaptation(.sheet) }
        .sheet(isPresented: $showCarPlay) {
            CarPlayTripSheet(model: model)
                .presentationCompactAdaptation(.sheet)
        }
        .sheet(isPresented: $showServers) { ServerPickerSheet().presentationCompactAdaptation(.sheet) }
        .sheet(isPresented: $showSeries) {
            SpeedTestSeriesSheet(secondsPerPhase: model.speedTest.durationSeconds) { plan in
                model.runSpeedTest(plan)
            }
            .presentationCompactAdaptation(.sheet)
        }
        .confirmationDialog("Estás ligado por Wi-Fi", isPresented: $confirmWiFi, titleVisibility: .visible) {
            Button("Testar o Wi-Fi na mesma") {
                if radio.dataPath == .wifi { model.runSpeedTest() }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Para medir a rede móvel, desliga o Wi-Fi. Um teste em Wi-Fi não vai para a comunidade.")
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: model.changeCount)
    }

    // MARK: Mapa

    private var explorationNetwork: Operator? {
        guard !camera.followsUserLocation, CarModeModel.allowsTowerRefresh else { return nil }
        return model.currentOperator
    }

    private var map: some View {
        let likely = model.likelyTower
        let likelyID = likely?.id
        let network = model.currentOperator
        let filter = explorationNetwork
        let markers = exploration.items(for: filter) ?? model.operatorSites.map { SiteMapItem.site($0.site) }
        return Map(position: $camera, scope: mapScope) {
            UserAnnotation()
            if model.trail.count > 1 {
                MapPolyline(coordinates: model.trail)
                    .stroke(Color.cyan.opacity(0.75), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            if let tower = likely, let here = model.location {
                MapPolyline(coordinates: [here.coordinate, tower.site.coordinate])
                    .stroke(Color.green, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
            }
            ForEach(markers) { marker in
                switch marker {
                case .site(let site):
                    Annotation("Antena", coordinate: site.coordinate) {
                        CarTowerPin(tint: site.isShared ? Operator.sharedColor : network?.color ?? .gray,
                                    highlighted: site.id == likelyID)
                    }
                    .annotationTitles(.hidden)
                case .cluster(let cluster):
                    Annotation("", coordinate: cluster.coordinate) {
                        Button {
                            withAnimation(.smooth) { camera = .region(cluster.region) }
                        } label: {
                            ClusterPin(cluster: cluster)
                        }
                        .buttonStyle(.plain)
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        .mapControls { }
        .onMapCameraChange(frequency: .onEnd) { context in
            exploration.update(region: context.region, network: explorationNetwork)
        }
        .onChange(of: filter) { _, network in
            exploration.update(network: network)
        }
        .ignoresSafeArea()
    }

    // Os controlos e os cartões partilham a área segura. Só o mapa cobre a barra de estado.
    private var carPlayButton: some View {
        Button { showCarPlay = true } label: {
            if compact {
                Image(systemName: "steeringwheel").frame(width: 32, height: 32)
            } else {
                Label("CarPlay", systemImage: "steeringwheel")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minHeight: 32)
            }
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .accessibilityLabel("CarPlay")
    }

    private var mapButtons: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if compact {
                    carPlayButton
                    TowerLegendButton(mode: .car(model.currentOperator))
                }
                MapUserLocationButton(scope: mapScope)
                    .accessibilityLabel("Centrar no carro")
                    .accessibilityIdentifier("car.map.locate")
                MapPitchToggle(scope: mapScope)
                    .accessibilityLabel("Inclinar mapa")
                MapCompass(scope: mapScope)
                    .mapControlVisibility(.visible)
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("Orientar para norte")
            }
            .buttonBorderShape(.circle)
        }
    }

    // MARK: Topo

    private func technologyTitle(badgeSize: CGFloat) -> some View {
        let op = model.currentOperator
        return Text(model.technology.rawValue)
            .font(.largeTitle.weight(.heavy))
            .fontDesign(.rounded)
            .foregroundStyle(Self.color(for: model.technology))
            .contentTransition(.numericText())
            .minimumScaleFactor(0.35)
            .accessibilityIdentifier("car.technology")
            // Reservar o mesmo espaço dos dois lados para o símbolo não desviar o texto.
            .padding(.horizontal, op == nil ? 0 : badgeSize + 6)
            .overlay(alignment: .leading) {
                if let op {
                    OperatorBadge(op: op, size: badgeSize)
                        .accessibilityLabel(op.rawValue)
                }
            }
    }

    private var topBar: some View {
        // Dar a mesma largura aos controlos laterais centra também o cartão em retrato.
        let sideWidth: CGFloat = 66
        return HStack(spacing: 10) {
            Button("Sair do modo carro", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .font(.title3.weight(.semibold))
                .frame(width: 48, height: 48)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .frame(width: sideWidth)

            Button { showChanges = true } label: {
                VStack(spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        technologyTitle(badgeSize: 30).fixedSize(horizontal: true, vertical: false)
                        technologyTitle(badgeSize: 22)
                    }
                    if let change = model.changes.first {
                        HStack(spacing: 4) {
                            Text(change.from.rawValue).foregroundStyle(Self.color(for: change.from))
                            Image(systemName: "arrow.right").font(.caption2)
                            Text(change.to.rawValue).foregroundStyle(Self.color(for: change.to))
                            Text("·")
                            Text(change.at, style: .relative)
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    } else {
                        Text("Sem trocas de rede").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .frame(minHeight: 74)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("car.networkCard")
            .accessibilityInputLabels(["Trocas de rede"])
            .accessibilityHint("Mostra todas as trocas de rede")

            VStack(spacing: 0) {
                Text(model.speedKmh.map(String.init) ?? "—")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("km/h").font(.caption2).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: sideWidth, height: 74)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Antena provável

    private var towerCard: some View {
        HStack(spacing: 10) {
            if let tower = model.likelyTower {
                CarTowerDirection(model: model, tower: tower)
            } else {
                Image(systemName: "antenna.radiowaves.left.and.right").font(.title2).foregroundStyle(.secondary)
                Text(towerStatus)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text("5G \(model.share5G.formatted(.percent.precision(.fractionLength(0))))").font(.subheadline.weight(.semibold))
                Text("\(model.changeCount) trocas").font(.caption).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity)
        .padding(compact ? 10 : 14)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    /// O rumo muda a cada grau. Só esta vista precisa de o observar, sem refazer o mapa e o trajeto.
    private struct CarTowerDirection: View {
        let model: CarModeModel
        let tower: NearbySitesModel.Nearby

        var body: some View {
            let reference = model.referenceHeading
            Image(systemName: "location.north.fill")
                .font(.title)
                .foregroundStyle(Color(light: 0x167248, dark: 0x68EB9D))
                .compassRotation(bearing: tower.bearing, heading: reference)
            VStack(alignment: .leading, spacing: 2) {
                Text(Formatters.distance(tower.distance))
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                Text("Antena provável · \(Formatters.relativeDirection(bearing: tower.bearing, heading: reference))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
        }
    }

    private var towerStatus: LocalizedStringKey {
        if locationService.isDenied { return "Localização desativada" }
        if model.location == nil { return "À espera do GPS…" }
        if model.currentOperator == nil { return "Escolhe o operador nas Definições" }
        if model.nearby.isLoading { return "A procurar antenas…" }
        if model.nearby.error != nil { return "Não foi possível obter as antenas" }
        return "Sem antenas conhecidas por perto"
    }

    // MARK: Speedtest

    private var speedTestCard: some View {
        let test = model.speedTest
        let showValues = test.isBusy || model.ownsTest
        return VStack(spacing: compact ? 6 : 8) {
            HStack(spacing: 8) {
                result("Latência", showValues ? test.pingMs.map { $0.formatted(.number.precision(.fractionLength(0)).grouping(.never)) } : nil,
                       "ms", .primary, test.phase == .ping)
                result("Download", showValues ? test.downloadMbps.map(CarModeFormat.mbps) : nil,
                       "Mbps", Color(light: 0x006486, dark: 0x52DCFE), test.phase == .download)
                result("Upload", showValues ? test.uploadMbps.map(CarModeFormat.mbps) : nil,
                       "Mbps", Color(light: 0x5C3BA0, dark: 0xD6A4FF), test.phase == .upload)
            }
            if test.isBusy {
                runningControls(test)
            } else {
                if let message = statusMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                chooseServer
                HStack(spacing: 8) {
                    let repeatTest = model.ownsTest && test.phase != .idle
                    Button {
                        if radio.dataPath == .wifi {
                            confirmWiFi = true
                        } else {
                            model.runSpeedTest()
                        }
                    } label: {
                        Label(repeatTest ? "Repetir" : "Speedtest",
                              systemImage: repeatTest ? "arrow.clockwise" : "gauge.with.dots.needle.67percent")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(radio.dataPath == .none)
                    .accessibilityLabel(repeatTest ? "Repetir teste" : "Speedtest")
                    .accessibilityValue(radio.dataPath == .wifi ? Text(verbatim: "Wi-Fi") : Text("Rede móvel"))
                    Button {
                        showSeries = true
                    } label: {
                        Label("Em série", systemImage: "repeat").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .accessibilityHint("Escolhe o número de testes, o intervalo e o servidor.")
                }
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .controlSize(compact ? .regular : .large)
            }
        }
        .padding(compact ? 10 : 14)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private var chooseServer: some View {
        let server = SpeedTestServers.chosen(tag: settings.speedTestServerHost)
        let name = server?.label ?? String(localized: "Servidor automático")
        let region = server?.region.map { " · " + $0.rawValue } ?? ""
        return Button {
            showServers = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "server.rack")
                Text(name + region).lineLimit(2).minimumScaleFactor(0.8)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .font(.subheadline.weight(.medium))
            .frame(maxWidth: .infinity, minHeight: compact ? 32 : 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Servidor")
        .accessibilityValue(name + region)
    }

    private func runningControls(_ test: SpeedTestModel) -> some View {
        let series = test.plan.isSeries
        let progress = test.plan.units(test: test.currentTest, fraction: test.overallProgress, waiting: test.secondsUntilNext)
        return VStack(spacing: 8) {
            ProgressView(value: Double(progress), total: Double(test.plan.totalUnits))
                .tint(test.phase == .upload ? .purple : .cyan)
                .accessibilityLabel(series ? "Progresso da série" : "Progresso do teste")
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    (series ? Text("Teste \(test.currentTest) de \(test.plan.count)") : Text("Teste em curso"))
                        .font(.subheadline.weight(.semibold))
                    if let seconds = test.secondsUntilNext {
                        Text("Próximo teste em \(seconds) s")
                            .contentTransition(.numericText(countsDown: true))
                    } else if test.phase == .done {
                        Text("A concluir…")
                    } else if let server = test.serverLabel {
                        Text(server).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .font(.caption)
                .monospacedDigit()
                Spacer(minLength: 0)
                if model.ownsTest {
                    Button("Parar", systemImage: "stop.fill", role: .cancel) { model.stopSpeedTest() }
                        .buttonStyle(.glass)
                        .tint(.red)
                        .controlSize(compact ? .regular : .large)
                        .fixedSize()
                        .accessibilityLabel(series ? "Parar série" : "Parar teste")
                }
            }
        }
    }

    private var statusMessage: String? {
        guard model.ownsTest else { return nil }
        let test = model.speedTest
        switch test.phase {
        case .aborted(let why), .failed(let why):
            return why
        case .done:
            if let reason = test.stoppedAfterResult { return reason }
            if model.testsDone == 0 { return nil }
            let trip = String(localized: "\(model.testsDone) testes nesta viagem")
            return test.plan.isSeries ? String(localized: "Série concluída · \(trip)") : trip
        default:
            return nil
        }
    }

    private func result(_ title: LocalizedStringKey, _ value: String?, _ unit: String, _ tint: Color, _ active: Bool) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(tint == .primary ? .primary : tint)
            Text(value ?? "—")
                .font(.title3.weight(.bold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(unit).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .opacity(active || value != nil ? 1 : 0.95)
        .accessibilityElement(children: .combine)
    }

    // MARK: Trocas

    private var changesSheet: some View {
        NavigationStack {
            List {
                if model.changes.isEmpty {
                    ContentUnavailableView("Sem trocas de rede", systemImage: "arrow.triangle.swap",
                                           description: Text("Cada passagem entre 5G SA, 5G NSA, 4G… aparece aqui."))
                }
                ForEach(model.changes) { change in
                    HStack {
                        Text(change.from.rawValue).foregroundStyle(Self.color(for: change.from))
                        Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                        Text(change.to.rawValue).foregroundStyle(Self.color(for: change.to))
                        Spacer()
                        Text(change.at, format: .dateTime.hour().minute().second())
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .font(.body.weight(.medium))
                }
            }
            .navigationTitle("Trocas de rede")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { showChanges = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    static func color(for technology: RadioStatus.Technology) -> Color {
        switch technology {
        case .nr: Color(light: 0x116240, dark: 0x5BE38F)
        case .nrNSA: Color(light: 0x006658, dark: 0x3DD6C6)
        case .lte: Color(light: 0x155B9F, dark: 0x5AA9FF)
        case .umts, .gsm: Color(light: 0x915012, dark: 0xF0A33A)
        case .unknown: .gray
        }
    }
}

/// Uma antena no mapa: cor do operador (roxo se partilhada); a provável maior e com anel verde.
struct CarTowerPin: View {
    let tint: Color
    let highlighted: Bool

    /// O mesmo desenho do `SitePin` do Mapa (disco claro, torre, anel na cor), com a cor do modo
    /// carro: a do operador, ou roxo nas partilhadas. A antena provável leva o contorno verde.
    var body: some View {
        let size: CGFloat = highlighted ? 40 : 28
        let ring: CGFloat = highlighted ? 5 : 4
        ZStack {
            Circle().stroke(tint, lineWidth: ring)
            Circle()
                .fill(RadialGradient(colors: [.white, Color(white: 0.84)], center: .init(x: 0.4, y: 0.35),
                                     startRadius: 0, endRadius: size * 0.5))
                .padding(ring / 2)
            TowerGlyph()
                .stroke(Color(white: 0.32), style: StrokeStyle(lineWidth: highlighted ? 1.4 : 1.1,
                                                               lineCap: .round, lineJoin: .round))
                .padding(size * 0.24)
        }
        .frame(width: size, height: size)
        .overlay(Circle().stroke(.white, lineWidth: 1.5).padding(-ring / 2 - 0.75))
        .overlay {
            if highlighted { Circle().stroke(Color.green, lineWidth: 3).padding(-ring / 2 - 3) }
        }
        .shadow(color: .black.opacity(highlighted ? 0.4 : 0.3), radius: highlighted ? 5 : 2, y: 1)
        .animation(.snappy, value: highlighted)
        .accessibilityLabel(highlighted ? "Antena provável" : "Antena")
    }
}
