import ActivityKit
import CoreLocation
import Observation
import os

/// Sessão do modo carro: o `CarModeScreen` do Android, com o que o iOS deixa saber.
///
/// - Posição em contínuo, também com o ecrã bloqueado: `CLBackgroundActivitySession` (autorização
///   "Durante a utilização" chega) e o modo de fundo `location`. É isto que mantém a app acordada,
///   por isso só corre enquanto o modo carro está ligado.
/// - Tecnologia da rede lida a cada segundo; cada troca (5G NSA → 5G SA, 5G → 4G…) fica registada.
///   Não há RSRP nem célula servidora no iOS: a antena mostrada é a **provável**, a mais próxima
///   do operador com essa tecnologia.
/// - Speedtest manual ou automático (testes em série com intervalo, como o drive test do Android).
/// - Tudo isto vai para uma Live Activity (Dynamic Island e ecrã bloqueado).
@Observable
final class CarModeModel {
    struct TechChange: Identifiable, Hashable {
        let id = UUID()
        let from: RadioStatus.Technology
        let to: RadioStatus.Technology
        let at: Date
    }

    private(set) var isRunning = false
    private(set) var location: CLLocation?
    private(set) var trail: [CLLocationCoordinate2D] = []
    private(set) var technology: RadioStatus.Technology = .unknown
    private(set) var changes: [TechChange] = []
    private(set) var share5G = 0.0
    private(set) var startedAt: Date?
    private(set) var testsDone = 0
    let nearby = NearbySitesModel()
    let speedTest = AppServices.speedTest
    private var ownedRunID: UUID?
    var ownsTest: Bool { ownedRunID == speedTest.runID }
    private var lastTestPhase: SpeedTestModel.Phase = .idle

    @ObservationIgnored private var techTime: [RadioStatus.Technology: TimeInterval] = [:]
    @ObservationIgnored private var lastTechSample: Date?
    @ObservationIgnored private var backgroundSession: CLBackgroundActivitySession?
    @ObservationIgnored private var serviceSession: CLServiceSession?
    @ObservationIgnored private var locationTask: Task<Void, Never>?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var lastTrailPoint: CLLocation?
    @ObservationIgnored private let activity = CarModeActivityController()
    @ObservationIgnored private weak var radio: RadioStatus?
    @ObservationIgnored private weak var settings: AppSettings?
    @ObservationIgnored private var heading: () -> Double? = { nil }

    private static let log = Logger(subsystem: "com.bakertelekom.portugaltowers", category: "CarMode")

    // MARK: Ligar e desligar

    func start(radio: RadioStatus, settings: AppSettings, heading: @escaping () -> Double?) {
        guard !isRunning else { return }
        self.radio = radio
        self.settings = settings
        self.heading = heading
        isRunning = true
        startedAt = .now
        radio.refresh()
        technology = Self.dataTechnology(radio)
        lastTechSample = .now

        // Têm de ser criadas com a app em primeiro plano (é o caso: o utilizador acabou de tocar).
        serviceSession = CLServiceSession(authorization: .whenInUse)
        backgroundSession = CLBackgroundActivitySession()

        locationTask = Task { [weak self] in
            do {
                for try await update in CLLocationUpdate.liveUpdates(.automotiveNavigation) {
                    guard let self, self.isRunning else { return }
                    if let fix = update.location { await self.handle(fix) }
                }
            } catch {
                Self.log.error("localização: \(error.localizedDescription, privacy: .public)")
            }
        }
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .seconds(1))
            }
        }

        NetworkWatch.shared.pause()
        let op = currentOperator
        activity.start(
            attributes: CarModeActivityAttributes(operatorName: op?.rawValue, operatorColorHex: op?.hex, startedAt: .now),
            state: activityState()
        )
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        stopSpeedTest()
        locationTask?.cancel(); locationTask = nil
        tickTask?.cancel(); tickTask = nil
        backgroundSession?.invalidate(); backgroundSession = nil
        serviceSession?.invalidate(); serviceSession = nil
        activity.end()
        NetworkWatch.shared.resume()
    }

    func runSpeedTest(_ plan: SpeedTestPlan = .single) {
        guard isRunning, let radio, let settings, radio.dataPath != .none, !speedTest.isBusy else { return }
        speedTest.start(radio: radio, settings: settings, location: AppServices.location, plan: plan,
                        carLocation: { [weak self] in self?.location },
                        onResult: { [weak self] in self?.testsDone += 1 }) { [weak self] _, _ in
            guard let self, self.isRunning else { return }
            self.activity.update(self.activityState(), force: self.speedTest.secondsUntilNext == nil ||
                                 self.speedTest.secondsUntilNext == plan.interval)
        }
        ownedRunID = speedTest.runID
        activity.update(activityState(), force: true)
    }

    func stopSpeedTest() {
        guard ownsTest, speedTest.isBusy else { return }
        speedTest.stop()
    }

    // MARK: Estado derivado

    var currentOperator: Operator? {
        guard let radio, let settings, let sim = radio.sims.first(where: \.carriesData) ?? radio.sims.first else { return nil }
        return settings.operatorFor(slot: sim.slot)
    }

    /// km/h pelo GPS; abaixo de 3 km/h é ruído e conta como parado.
    var speedKmh: Int? {
        guard let location, location.speed >= 0 else { return nil }
        let kmh = location.speed * 3.6
        return kmh < 3 ? 0 : Int(kmh.rounded())
    }

    var operatorSites: [NearbySitesModel.Nearby] {
        guard let op = currentOperator else { return [] }
        return nearby.sites.filter { $0.site.knownOperators.contains(op) }
    }

    var likelyTower: NearbySitesModel.Nearby? {
        guard let op = currentOperator else { return nil }
        return NearbySitesModel.selection(in: nearby.sites, for: op, technology: technology.apiFilter,
                                          catalog: SiteDirectory.shared.info).primary
    }

    /// Rumo da antena relativo ao sentido de marcha (a andar) ou à bússola (parado). nil = relativo ao norte.
    var referenceHeading: Double? {
        if let location, location.speed > 2, location.course >= 0 { return location.course }
        return heading()
    }

    // MARK: Atualizações

    private func handle(_ fix: CLLocation) async {
        location = fix
        if lastTrailPoint.map({ $0.distance(from: fix) >= 15 }) ?? true {
            lastTrailPoint = fix
            trail.append(fix.coordinate)
            if trail.count > 3000 { trail.removeFirst(trail.count - 3000) }
        }
        await nearby.update(for: fix)
        guard isRunning, !Task.isCancelled else { return }
        if let counts = WidgetSiteCounts.nearby(in: nearby, location: fix, operator: currentOperator) {
            WidgetUpdates.shared.nearby(counts)
        }
    }

    /// Uma vez por segundo: tecnologia, tempo em 5G, testes automáticos e a Live Activity.
    private func tick() {
        guard isRunning, let radio else { return }
        radio.refresh()
        let now = Date.now
        if let last = lastTechSample { techTime[technology, default: 0] += now.timeIntervalSince(last) }
        lastTechSample = now

        var force = false
        let fresh = Self.dataTechnology(radio)
        if fresh != technology {
            changes.insert(TechChange(from: technology, to: fresh, at: now), at: 0)
            if changes.count > 50 { changes.removeLast() }
            technology = fresh
            force = true
        }
        let total = techTime.values.reduce(0, +)
        share5G = total > 0 ? ((techTime[.nr] ?? 0) + (techTime[.nrNSA] ?? 0)) / total : 0

        if lastTestPhase != speedTest.phase {
            lastTestPhase = speedTest.phase
            force = true
        }
        activity.update(activityState(), force: force)
    }

    private func activityState() -> CarModeActivityAttributes.ContentState {
        let tower = likelyTower
        let reference = referenceHeading
        let bearing = tower.map { site in
            reference.map { r in (site.bearing - r + 360).truncatingRemainder(dividingBy: 360) } ?? site.bearing
        }
        return .init(
            technology: technology.rawValue,
            previousTechnology: changes.first?.from.rawValue,
            changeCount: changes.count,
            lastChangeAt: changes.first?.at,
            towerDistance: tower?.distance,
            towerBearing: bearing,
            bearingIsRelative: reference != nil,
            speedKmh: speedKmh,
            share5G: share5G,
            speedTest: speedTestState()
        )
    }

    private func speedTestState() -> CarModeActivityAttributes.SpeedTest? {
        let model = speedTest
        guard ownsTest else { return nil }
        let phase: CarModeActivityAttributes.SpeedTest.Phase
        switch model.phase {
        case .idle: return nil
        case .ping: phase = .ping
        case .download: phase = .download
        case .upload: phase = .upload
        case .done: phase = .done
        case .aborted, .failed: phase = .failed
        }
        let interrupted: Bool
        if case .aborted = model.phase { interrupted = true } else { interrupted = model.stoppedAfterResult != nil }
        return .init(phase: phase, liveMbps: model.phase == .upload ? model.uploadMbps : model.downloadMbps,
                     downloadMbps: model.downloadMbps, uploadMbps: model.uploadMbps, pingMs: model.pingMs,
                     test: model.currentTest, count: model.plan.count,
                     nextAt: model.nextTestAt,
                     interrupted: interrupted)
    }

    /// Tecnologia do cartão de dados (no Wi-Fi o rádio continua ligado à rede móvel e conta na mesma).
    private static func dataTechnology(_ radio: RadioStatus) -> RadioStatus.Technology {
        radio.sims.first(where: \.carriesData)?.technology ?? .unknown
    }
}

/// Cria, atualiza e fecha a Live Activity do modo carro.
///
/// As atualizações são limitadas a uma a cada 4 s (o sistema tem um orçamento e ignora o excesso),
/// exceto as forçadas: troca de tecnologia, início ou fim de um speedtest.
@MainActor
final class CarModeActivityController {
    typealias State = CarModeActivityAttributes.ContentState

    private var activity: Activity<CarModeActivityAttributes>?
    private var lastState: State?
    private var lastPush = Date.distantPast
    /// As atualizações vão em fila, para uma mais antiga nunca chegar depois de uma mais nova.
    private var chain: Task<Void, Never>?

    func start(attributes: CarModeActivityAttributes, state: State) {
        // Restos de uma sessão anterior (app fechada à força) ficariam na ilha para sempre.
        for old in Activity<CarModeActivityAttributes>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            activity = try Activity.request(attributes: attributes, content: .init(state: state, staleDate: nil))
            lastState = state
            lastPush = .now
        } catch {
            Logger(subsystem: "com.bakertelekom.portugaltowers", category: "CarMode")
                .error("Live Activity: \(error.localizedDescription, privacy: .public)")
        }
    }

    func update(_ state: State, force: Bool) {
        guard let activity, state != lastState else { return }
        if !force, Date.now.timeIntervalSince(lastPush) < 4 { return }
        lastState = state
        lastPush = .now
        let previous = chain
        chain = Task {
            await previous?.value
            await activity.update(.init(state: state, staleDate: nil))
        }
    }

    func end() {
        guard let activity else { return }
        self.activity = nil
        let previous = chain
        chain = Task {
            await previous?.value
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}

extension Operator {
    /// A mesma cor de `color`, em hexadecimal, para a extensão da Live Activity.
    var hex: UInt32 {
        switch self {
        case .meo: 0x17337F
        case .nos: 0xE06C1B
        case .vodafone: 0xD6231F
        case .digi: 0x0F86B8
        }
    }
}
