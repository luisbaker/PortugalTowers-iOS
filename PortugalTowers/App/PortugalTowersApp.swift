import ActivityKit
import SwiftUI

@main
struct PortugalTowersApp: App {
    @UIApplicationDelegateAdaptor(LifecycleDelegate.self) private var lifecycle
    @State private var settings = AppServices.settings
    @State private var location = AppServices.location
    @State private var radio = AppServices.radio
    @State private var operatorDetector = AppServices.operatorDetector
    @State private var directory = SiteDirectory.shared
    @State private var speedTest = AppServices.speedTest

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(location)
                .environment(radio)
                .environment(operatorDetector)
                .environment(directory)
                .environment(speedTest)
                .background { WindowAppearance(colorScheme: settings.appearance.colorScheme) }
                .tint(Palette.accent)
        }
        .backgroundTask(.appRefresh(UsageStore.refreshID)) {
            await UsageStore.shared.backgroundRefresh()
        }
    }
}

/// O iOS pode terminar uma app já suspensa sem a avisar. Não usar a passagem
/// para segundo plano como sinal de fecho, pois interromperia uma viagem.
private final class LifecycleDelegate: NSObject, UIApplicationDelegate {
    func applicationWillTerminate(_ application: UIApplication) {
        // Ao regressar deste método, o processo pode terminar imediatamente.
        // O trabalho do ActivityKit é independente do MainActor.
        let finished = DispatchSemaphore(value: 0)
        Task.detached(priority: .high) {
            defer { finished.signal() }
            for panel in Activity<NetworkWatchActivityAttributes>.activities {
                await panel.end(nil, dismissalPolicy: .immediate)
            }
            for panel in Activity<CarModeActivityAttributes>.activities {
                await panel.end(nil, dismissalPolicy: .immediate)
            }
            for panel in Activity<QuickSpeedAttributes>.activities {
                await panel.end(nil, dismissalPolicy: .immediate)
            }
        }
        _ = finished.wait(timeout: .now() + .milliseconds(200))
    }
}

/// A ação iniciada pelo widget e as vistas usam sempre o mesmo motor, mesmo num arranque a frio.
@MainActor
enum AppServices {
    static let settings = AppSettings()
    static let radio = RadioStatus()
    static let operatorDetector = OperatorDetector()
    static let speedTest = SpeedTestModel()
    static let location = LocationService()
}
