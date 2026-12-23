import SwiftUI

enum AppTab: Hashable { case network, map, community, speedtest }

struct RootView: View {
    @Environment(LocationService.self) private var location
    @Environment(\.scenePhase) private var scenePhase
    @Environment(RadioStatus.self) private var radio
    @Environment(AppSettings.self) private var settings
    @Environment(OperatorDetector.self) private var operatorDetector
    @State private var tab: AppTab = .network
    @State private var showSettings = false

    var body: some View {
        TabView(selection: $tab) {
            Tab("Rede", systemImage: "antenna.radiowaves.left.and.right", value: .network) {
                NetworkView(showSettings: $showSettings, onOpenMap: { tab = .map })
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
        .onChange(of: scenePhase, initial: true) { _, phase in
            phase == .active ? location.start() : location.stop()
        }
        // Volta a detetar o operador quando o cartão de dados muda ou a app regressa ao primeiro plano.
        .task(id: DetectionTrigger(dataSlot: radio.sims.first(where: \.carriesData)?.slot, active: scenePhase == .active)) {
            guard scenePhase == .active else { return }
            await operatorDetector.detect(radio: radio, settings: settings)
        }
    }
}

private struct DetectionTrigger: Equatable {
    let dataSlot: Int?
    let active: Bool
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
