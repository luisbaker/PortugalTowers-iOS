import CoreLocation
import Foundation
#if os(iOS)
import MapKit
import SwiftUI
#endif

/// O destino é sempre a coordenada pública da antena. A app de navegação escolhe a origem.
nonisolated enum SiteDirections: String, CaseIterable {
    case waze = "Waze"
    case google = "Google Maps"
    case apple = "Apple Maps"

    enum Destination {
        case mapItem(CLLocationCoordinate2D)
        case link(URL)
    }

    func destination(for coordinate: CLLocationCoordinate2D) -> Destination? {
        guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        let point = "\(coordinate.latitude)%2C\(coordinate.longitude)"
        switch self {
        case .waze:
            return URL(string: "https://waze.com/ul?ll=\(point)&navigate=yes").map(Destination.link)
        case .google:
            return URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(point)&travelmode=driving")
                .map(Destination.link)
        case .apple:
            return .mapItem(coordinate)
        }
    }
}

#if os(iOS)
private extension SiteDirections {
    // Ícones das fichas da App Store (323229106, 585027354 e 915056765).
    var logoName: String {
        switch self {
        case .waze: "logo_waze"
        case .google: "logo_google_maps"
        case .apple: "logo_apple_maps"
        }
    }

    func icon(size: CGFloat) -> some View {
        Image(logoName)
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

struct SiteDirectionsMenu<Content: View>: View {
    let site: Site
    var address: String? = nil
    var inContextMenu = false
    @ViewBuilder let label: () -> Content
    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .body) private var menuWidth: CGFloat = 194
    @State private var choosing = false
    @State private var failed = false

    var body: some View {
        Group {
            if inContextMenu {
                // Na lista da Rede a âncora desaparece ao fechar o menu de contexto.
                Menu {
                    ForEach(SiteDirections.allCases, id: \.self) { app in
                        Section {
                            Button {
                                open(app)
                            } label: {
                                Label { Text(verbatim: app.rawValue) } icon: { app.icon(size: 24) }
                            }
                        }
                    }
                } label: { label() }
                .menuOrder(.fixed)
                .menuIndicator(.hidden)
            } else {
                Button { choosing = true } label: { label() }
                    .popover(isPresented: $choosing) {
                        ViewThatFits(in: .vertical) {
                            options.fixedSize(horizontal: false, vertical: true)
                            ScrollView { options }
                        }
                        .frame(width: min(menuWidth, 260))
                        .padding(9)
                        .presentationCompactAdaptation(.popover)
                    }
            }
        }
        .alert("Não foi possível abrir o itinerário.", isPresented: $failed) {
            Button("Fechar", role: .cancel) {}
        }
    }

    private var options: some View {
        VStack(spacing: 8) {
            ForEach(SiteDirections.allCases, id: \.self) { app in
                Button {
                    choosing = false
                    open(app)
                } label: {
                    HStack(spacing: 10) {
                        app.icon(size: 29)
                        Text(verbatim: app.rawValue)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 15))
                    .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Palette.divider.opacity(0.5)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: app.rawValue))
            }
        }
    }

    private func open(_ app: SiteDirections) {
        switch app.destination(for: site.coordinate) {
        case .mapItem(let point):
            let item = MKMapItem(location: CLLocation(latitude: point.latitude, longitude: point.longitude), address: nil)
            item.name = address ?? String(localized: "Antena \(site.id)")
            failed = !item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
        case .link(let url):
            openURL(url) { accepted in failed = !accepted }
        case nil:
            failed = true
        }
    }
}
#endif
