import SwiftUI

@main
struct PortugalTowersApp: App {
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

/// A ação iniciada pelo widget e as vistas usam sempre o mesmo motor, mesmo num arranque a frio.
@MainActor
enum AppServices {
    static let settings = AppSettings()
    static let radio = RadioStatus()
    static let operatorDetector = OperatorDetector()
    static let speedTest = SpeedTestModel()
    static let location = LocationService()
}
