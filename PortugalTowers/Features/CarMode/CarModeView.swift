import MapKit
import SwiftUI

/// Modo carro, como o do Android: mapa escuro a seguir o carro, o trajeto, as antenas à volta,
/// a antena provável ligada por uma linha, a tecnologia em grande com as trocas, e o speedtest
/// (manual ou em série). Ecrã sempre ligado; com o ecrã bloqueado continua na Dynamic Island.
struct CarModeView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(RadioStatus.self) private var radio
    @Environment(AppSettings.self) private var settings
    @Environment(LocationService.self) private var locationService
    @State private var model = CarModeModel()
    @State private var camera: MapCameraPosition = .userLocation(followsHeading: true, fallback: .automatic)
    @State private var showChanges = false

    var body: some View {
        ZStack {
            map
            VStack(spacing: 12) {
                topBar
                Spacer()
                towerCard
                speedTestCard
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            model.start(radio: radio, settings: settings, heading: { [locationService] in locationService.heading })
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            model.stop()
        }
        .sheet(isPresented: $showChanges) { changesSheet }
        .sensoryFeedback(.impact(weight: .medium), trigger: model.changes.count)
    }

    // MARK: Mapa

    private var map: some View {
        Map(position: $camera) {
            UserAnnotation()
            if model.trail.count > 1 {
                MapPolyline(coordinates: model.trail)
                    .stroke(Color.cyan.opacity(0.75), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            if let tower = model.likelyTower, let here = model.location {
                MapPolyline(coordinates: [here.coordinate, tower.site.coordinate])
                    .stroke(Color.green, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
            }
            ForEach(model.nearby.sites) { nearby in
                Annotation("Antena", coordinate: nearby.site.coordinate) {
                    TowerPin(site: nearby.site, highlighted: nearby.id == model.likelyTower?.id)
                }
            }
        }
        .annotationTitles(.hidden)
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        .mapControls {
            MapCompass()
            MapPitchToggle()
            MapUserLocationButton()
        }
        .ignoresSafeArea()
    }

    // MARK: Topo

    private var topBar: some View {
        HStack(alignment: .top, spacing: 10) {
            Button("Sair do modo carro", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .font(.title3.weight(.semibold))
                .frame(width: 48, height: 48)
                .buttonStyle(.glass)

            Button { showChanges = true } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        if let op = model.currentOperator {
                            Text(op.rawValue).font(.subheadline.weight(.bold)).foregroundStyle(op.color)
                        }
                        Text(model.technology.rawValue)
                            .font(.system(size: 34, weight: .heavy, design: .rounded))
                            .foregroundStyle(Self.color(for: model.technology))
                            .contentTransition(.numericText())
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
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .accessibilityHint("Mostra todas as trocas de rede")

            VStack(spacing: 0) {
                Text(model.speedKmh.map(String.init) ?? "—")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("km/h").font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: 74, height: 74)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Antena provável

    private var towerCard: some View {
        HStack(spacing: 14) {
            if let tower = model.likelyTower {
                let reference = model.referenceHeading
                Image(systemName: "location.north.fill")
                    .font(.title)
                    .foregroundStyle(.green)
                    .rotationEffect(.degrees(reference.map { tower.bearing - $0 } ?? tower.bearing))
                    .animation(.smooth, value: tower.bearing)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Formatters.distance(tower.distance))
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
                    Text("Antena provável · \(Formatters.relativeDirection(bearing: tower.bearing, heading: reference))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                Image(systemName: "antenna.radiowaves.left.and.right").font(.title2).foregroundStyle(.secondary)
                Text(model.location == nil ? "À espera do GPS…" : "Sem antenas conhecidas por perto")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("5G \(Int((model.share5G * 100).rounded()))%").font(.subheadline.weight(.semibold))
                Text("\(model.changes.count) trocas").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    // MARK: Speedtest

    private var speedTestCard: some View {
        let test = model.speedTest
        return VStack(spacing: 12) {
            HStack(spacing: 16) {
                result("Latência", test.pingMs.map { String(format: "%.0f", $0) }, "ms", .primary, test.phase == .ping)
                result("Download", test.downloadMbps.map(CarModeFormat.mbps), "Mbps", .cyan, test.phase == .download)
                result("Upload", test.uploadMbps.map(CarModeFormat.mbps), "Mbps", .purple, test.phase == .upload)
            }
            if test.phase.isRunning {
                ProgressView(value: test.overallProgress).tint(test.phase == .upload ? .purple : .cyan)
            } else if let message = statusMessage {
                Text(message).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 10) {
                if test.phase.isRunning {
                    Button("Parar", systemImage: "stop.fill") { test.stop() }
                        .buttonStyle(.glass)
                } else {
                    Button("Speedtest", systemImage: "gauge.with.dots.needle.67percent") { model.runSpeedTest() }
                        .buttonStyle(.glassProminent)
                        .disabled(radio.dataPath == .none)
                }
                Spacer()
                Toggle(isOn: $model.autoTest) {
                    Text("Em série").font(.subheadline.weight(.medium))
                }
                .fixedSize()
                Menu {
                    Picker("Intervalo", selection: $model.autoTestInterval) {
                        ForEach(CarModeModel.intervals, id: \.self) { seconds in
                            Text(seconds == 0 ? "Seguidos" : seconds < 60 ? "\(seconds) s" : "\(seconds / 60) min").tag(seconds)
                        }
                    }
                } label: {
                    Image(systemName: "timer")
                        .accessibilityLabel("Intervalo entre testes")
                }
                .buttonStyle(.glass)
            }
            .controlSize(.large)
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private var statusMessage: String? {
        switch model.speedTest.phase {
        case .aborted(let why), .failed(let why): return why
        case .done:
            if model.autoTest, let next = model.nextAutoTestAt {
                return "Próximo teste \(next.formatted(.relative(presentation: .named))) · \(model.testsDone) feitos"
            }
            return model.testsDone > 0 ? "\(model.testsDone) testes nesta viagem" : nil
        default:
            return model.autoTest ? "Testes em série ligados" : nil
        }
    }

    private func result(_ title: String, _ value: String?, _ unit: String, _ tint: Color, _ active: Bool) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(tint == .primary ? .secondary : tint)
            Text(value ?? "—")
                .font(.title3.weight(.bold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(unit).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .opacity(active || value != nil ? 1 : 0.5)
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
        case .nr: Color(hex: 0x5BE38F)
        case .nrNSA: Color(hex: 0x3DD6C6)
        case .lte: Color(hex: 0x5AA9FF)
        case .umts, .gsm: Color(hex: 0xF0A33A)
        case .unknown: .gray
        }
    }
}

/// Uma antena no mapa: cor do operador (roxo se partilhada); a provável maior e com anel verde.
private struct TowerPin: View {
    let site: Site
    let highlighted: Bool

    var body: some View {
        let tint = site.isShared ? Operator.sharedColor : (site.knownOperators.first?.color ?? .gray)
        Image(systemName: "antenna.radiowaves.left.and.right")
            .font(.system(size: highlighted ? 15 : 10, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: highlighted ? 34 : 22, height: highlighted ? 34 : 22)
            .background(tint, in: .circle)
            .overlay { if highlighted { Circle().stroke(Color.green, lineWidth: 3) } }
            .shadow(radius: highlighted ? 6 : 2)
            .accessibilityLabel(highlighted ? "Antena provável" : "Antena")
    }
}
