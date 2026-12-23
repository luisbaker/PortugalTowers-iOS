import SwiftUI

@main
struct PortugalTowersApp: App {
    @State private var settings = AppSettings()
    @State private var location = LocationService()
    @State private var radio = RadioStatus()
    @State private var operatorDetector = OperatorDetector()
    @State private var directory = SiteDirectory.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(location)
                .environment(radio)
                .environment(operatorDetector)
                .environment(directory)
                .task { directory.load() }
                .preferredColorScheme(settings.appearance.colorScheme)
                .tint(Palette.accent)
        }
    }
}
