import SwiftUI

enum AppTab: Hashable { case network, map, community, speedtest }

struct RootView: View {
    @Environment(LocationService.self) private var location
    @Environment(\.scenePhase) private var scenePhase
    @Environment(RadioStatus.self) private var radio
    @Environment(AppSettings.self) private var settings
    @Environment(OperatorDetector.self) private var operatorDetector
    @Environment(SiteDirectory.self) private var directory
    @Environment(SpeedTestModel.self) private var speedTest
    @State private var needsDirectoryCheck = true
    @State private var nearby = NearbySitesModel()
    @State private var tab: AppTab = .network
    @State private var showSettings = false

    /// Abre um ecrã por nome: os links `portugaltowers://…` dos widgets e da Live Activity e, nas
    /// compilações Debug, o `-captureScreen` das capturas automáticas.
    private func open(_ screen: String?) {
        switch screen {
        case "speedtest": tab = .speedtest
        case "towers": tab = .community
        case "nearby", "network", "car": tab = .network
        case "map": tab = .map
        case "settings":
            showSettings = true
            return
        default: return
        }
        showSettings = false
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Rede", systemImage: "antenna.radiowaves.left.and.right", value: .network) {
                NetworkView(showSettings: $showSettings, onOpenMap: { tab = .map }, nearby: nearby)
            }
            Tab("Mapa", systemImage: "map", value: .map) {
                SitesMapView(showSettings: $showSettings)
            }
            Tab("Comunidade", systemImage: "person.3", value: .community) {
                CommunityView(showSettings: $showSettings)
            }
            Tab("Velocidade", systemImage: "gauge.with.dots.needle.67percent", value: .speedtest) {
                SpeedtestView(showSettings: $showSettings)
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .onOpenURL { url in
            guard url.scheme == "portugaltowers" else { return }
            open(url.host)
        }
        .task { WidgetUpdates.shared.speed(SpeedTestHistory.shared.records.first) }
        #if DEBUG
        .task { SpeedTestShareCard.captureSampleIfRequested() }
        // Capturas do GitHub Actions: `-captureScreen map` abre logo nesse ecrã (o `simctl openurl`
        // mostra um aviso «Abrir em…» por cima da app).
        .task { open(UserDefaults.standard.string(forKey: "captureScreen")) }
        #endif
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            let usage = UsageStore.shared
            await usage.syncNotifications()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) } catch { break }
                if !speedTest.isBusy { usage.sample() }
            }
        }
        .onChange(of: directory.updatedAt, initial: true) { _, _ in WidgetUpdates.shared.mapped(directory) }
        .onChange(of: directory.checkedAt) { _, _ in WidgetUpdates.shared.mapped(directory) }
        .task(id: scenePhase == .active && !speedTest.isBusy) {
            if scenePhase == .active && !speedTest.isBusy { await WidgetUpdates.shared.national() }
        }
        .task(id: nearbyTrigger) {
            let trigger = nearbyTrigger
            if trigger.denied {
                nearby.clear()
                WidgetUpdates.shared.select(trigger.network, denied: true)
                return
            }
            guard trigger.active else { return }
            WidgetUpdates.shared.select(trigger.network, denied: false)
            for await fix in Observations({ location.location }) {
                guard !Task.isCancelled else { return }
                if let fix {
                    await nearby.update(for: fix, allowNetwork: trigger.allowNetwork)
                    guard !Task.isCancelled else { return }
                    if let counts = WidgetSiteCounts.nearby(in: nearby, location: fix, operator: trigger.network) {
                        WidgetUpdates.shared.nearby(counts)
                    }
                } else {
                    nearby.clear()
                }
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                radio.refresh()
                UsageStore.shared.setForeground(true)
                location.start()
                NetworkWatch.shared.refresh(radio: radio, settings: settings)
                if needsDirectoryCheck && !speedTest.isBusy {
                    needsDirectoryCheck = false
                    directory.load()
                }
            } else {
                UsageStore.shared.setForeground(false)
                location.stop()
                if phase == .background {
                    UsageStore.shared.sample(forceSave: true)
                    UsageStore.shared.scheduleRefresh()
                    needsDirectoryCheck = true
                    speedTest.enteredBackground()
                }
            }
        }
        .onChange(of: radio.sims) {
            UsageStore.shared.sample(forceSave: true)
        }
        .onChange(of: radio.dataPath) {
            UsageStore.shared.sample()
        }
        .onChange(of: settings.networkWatchEnabled) {
            NetworkWatch.shared.refresh(radio: radio, settings: settings)
        }
        .onChange(of: speedTest.isBusy) { _, busy in
            if !busy && scenePhase == .active && needsDirectoryCheck {
                needsDirectoryCheck = false
                directory.load()
            }
        }
        // Atualiza também ao voltar a Automático, mudar de eSIM ou recuperar a ligação.
        .task(id: scenePhase == .active ? OperatorDetector.Request(radio: radio, settings: settings) : nil) {
            guard scenePhase == .active else { return }
            await operatorDetector.detect(radio: radio, settings: settings)
        }
    }

    private var nearbyTrigger: NearbyTrigger {
        let line = radio.sims.first(where: \.carriesData) ?? (radio.sims.count == 1 ? radio.sims.first : nil)
        return NearbyTrigger(active: scenePhase == .active, denied: location.isDenied,
                             allowNetwork: !speedTest.isBusy || speedTest.nextTestAt != nil,
                             network: line.flatMap { settings.operatorFor(slot: $0.slot) })
    }
}

private struct NearbyTrigger: Equatable {
    let active: Bool
    let denied: Bool
    let allowNetwork: Bool
    let network: Operator?
}

/// Botão de Definições no canto superior direito, comum a todos os separadores.
struct SettingsToolbar: ToolbarContent {
    @Binding var showSettings: Bool

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("Definições", systemImage: "gearshape") { showSettings = true }
        }
    }
}
