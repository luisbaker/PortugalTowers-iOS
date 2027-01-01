import CoreLocation
import Foundation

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
