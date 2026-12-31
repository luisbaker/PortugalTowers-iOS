import BackgroundTasks
import Darwin
import Foundation
import Observation
import UserNotifications

/// O iOS suprime por omissão os avisos quando a app está à frente, por exemplo durante um teste.
private final class UsageNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = UsageNotificationDelegate()

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
        completion([.banner, .list, .sound])
    }
}

/// Medições privadas do aparelho. Este ficheiro não é partilhado com a API, widgets ou iCloud.
@MainActor @Observable
final class UsageStore {
    static let shared = UsageStore()
    static let refreshID = (Bundle.main.bundleIdentifier ?? "com.bakertelekom.portugaltowers") + ".usage"
    private static let notificationID = "mobile-usage"
    private let file = URL.applicationSupportDirectory.appending(path: "Consumo/dados.json")

    enum Status { case waiting, paused, noInterface, unavailable, normal, limited }
    private(set) var status = Status.waiting
    private(set) var lastRead: Date?
    private(set) var periods: [UsagePeriod]
    private(set) var plan: UsagePlan
    private(set) var storageError = false
    private(set) var notificationsAllowed: Bool?
    private(set) var backgroundUnavailable = false
    @ObservationIgnored private var history: UsageHistory
    @ObservationIgnored private var needsReload = false
    @ObservationIgnored private var lastSave: Date?
    @ObservationIgnored private var speedSampling: Task<Void, Never>?
    @ObservationIgnored private var inForeground = false
    @ObservationIgnored private var continuous = false

    var current: UsagePeriod { periods[0] }
    var calendar: Calendar { history.calendar }
    var reachedAlert: Bool {
        guard let threshold = plan.threshold, let used = current.total else { return false }
        return used >= threshold
    }

    private init() {
        UNUserNotificationCenter.current().delegate = UsageNotificationDelegate.shared
        let saved = try? Self.load(from: file)
        let state = saved ?? UsageHistory()
        history = state
        plan = state.plan
        periods = state.recent(at: .now).map { state.period($0) }
        lastRead = state.lastRead
        if saved == nil {
            needsReload = true
            storageError = true
        }
    }

    private static func load(from file: URL) throws -> UsageHistory {
        do { return try JSONDecoder().decode(UsageHistory.self, from: Data(contentsOf: file)) }
        catch CocoaError.fileReadNoSuchFile { return UsageHistory() }
    }

    private func persist() {
        do {
            var folder = file.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: folder.path) {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try folder.setResourceValues(attributes)
            try JSONEncoder().encode(history).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            storageError = false
            lastSave = .now
        } catch { storageError = true }
    }

    /// Fecha o intervalo visível. Uma pausa pode esconder várias mudanças de cartão.
    func setForeground(_ active: Bool) {
        guard active != inForeground else { return }
        if !active { sample(forceSave: true) }
        inForeground = active
        if speedSampling == nil { continuous = false }
        if active { sample(forceSave: true) }
    }

    private var dataLine: UsageLine? {
        let radio = AppServices.radio
        guard let sim = radio.sims.first(where: \.carriesData), !sim.id.isEmpty else { return nil }
        // A leitura só inclui interfaces móveis. Um serviço único também pode transportar
        // tráfego do hotspot ou da Assistência Wi-Fi quando a app está suspensa.
        if radio.sims.count == 1, let token = radio.singleServiceToken {
            return UsageLine(id: sim.id, slot: sim.slot, singleToken: token)
        }
        guard (inForeground || speedSampling != nil), radio.dataPath == .cellular else { return nil }
        return UsageLine(id: sim.id, slot: sim.slot)
    }

    /// O relógio monotónico inclui o tempo de suspensão. Permite distinguir uma leitura após reinício.
    func sample(forceSave: Bool = false) {
        if needsReload {
            guard let restored = try? Self.load(from: file) else { return }
            history = restored
            plan = restored.plan
            needsReload = false
        }
        let now = Date()
        let transfers = MobileTraffic.drain()
        if plan.automatic {
            for transfer in transfers { transfer.apply(to: &history) }
            if let counters = CellularByteReader.read() {
                let uptime = TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1e9
                let line = dataLine
                history.record(counters, at: now, uptime: uptime, line: line, continuous: continuous)
                continuous = line != nil && !counters.isEmpty
                status = counters.isEmpty ? .noInterface : history.limitedPrecision ? .limited : .normal
            } else {
                status = .unavailable
                continuous = false
            }
        } else {
            status = .paused
            continuous = false
        }
        update(now: now, forceSave: forceSave)
    }

    private func update(now: Date, forceSave: Bool) {
        if lastSave == nil || !current.cycle.contains(now) { history.prune(at: now) }
        let results = history.recent(at: now).map { history.period($0) }
        if periods != results { periods = results }
        lastRead = history.lastRead
        let message = notificationsAllowed == true ? history.takeAlert(for: current) : nil
        if forceSave || message != nil || now.timeIntervalSince(lastSave ?? .distantPast) >= 60 { persist() }
        if let message {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Aviso de dados móveis")
            content.body = message
            content.sound = .default
            let request = UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request) { error in
                if error != nil {
                    Task { @MainActor in
                        let store = UsageStore.shared
                        store.notificationsAllowed = false
                        store.history.retryAlert()
                        store.persist()
                    }
                }
            }
        }
    }

    func apply(_ value: UsagePlan) async {
        guard !needsReload else { return }
        // Fechar a leitura corrente antes de mudar a regra ou pausar.
        if plan.automatic, !value.automatic { sample(forceSave: true) }
        if plan.automatic != value.automatic { MobileTraffic.reset() }
        history.configure(value)
        plan = value
        notificationsAllowed = nil
        sample(forceSave: true)
        scheduleRefresh()
        let center = UNUserNotificationCenter.current()
        if value.threshold == nil {
            center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
            center.removeDeliveredNotifications(withIdentifiers: [Self.notificationID])
            return
        }
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        await syncNotifications()
    }

    func syncNotifications() async {
        guard plan.threshold != nil else { return }
        let authorization = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        notificationsAllowed = [.authorized, .provisional, .ephemeral].contains(authorization)
        sample()
    }

    func adjust(to amount: Int64?, for cycle: UsageCycle) {
        sample()
        if cycle == current.cycle { MobileTraffic.reset() }
        guard !needsReload else { return }
        history.adjust(amount, for: cycle, at: .now)
        update(now: .now, forceSave: true)
    }

    // Também cobre as séries iniciadas pelo widget e o Modo carro com a app em segundo plano.
    func startSpeedSampling() {
        guard speedSampling == nil, plan.automatic else { return }
        speedSampling = Task { [weak self] in
            await self?.syncNotifications()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { break }
                self?.sample()
            }
        }
        sample()
    }

    func stopSpeedSampling() {
        guard speedSampling != nil else { return }
        speedSampling?.cancel()
        sample(forceSave: true)
        speedSampling = nil
        if !inForeground { continuous = false }
    }

    func scheduleRefresh() {
        if !plan.automatic {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshID)
            backgroundUnavailable = false
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 3600)
        do {
            try BGTaskScheduler.shared.submit(request)
            backgroundUnavailable = false
        } catch { backgroundUnavailable = true }
    }

    func backgroundRefresh() async {
        scheduleRefresh()
        AppServices.radio.refresh()
        sample(forceSave: true)
        await syncNotifications()
    }
}
