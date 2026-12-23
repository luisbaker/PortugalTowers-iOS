import CoreLocation

extension CLLocationCoordinate2D {
    /// Rumo inicial em graus (0 = norte), do ponto atual até `other`.
    func bearing(to other: CLLocationCoordinate2D) -> Double {
        let lat1 = latitude * .pi / 180, lat2 = other.latitude * .pi / 180
        let dLon = (other.longitude - longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let deg = atan2(y, x) * 180 / .pi
        return (deg + 360).truncatingRemainder(dividingBy: 360)
    }

    func distance(to other: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude))
    }
}

enum Formatters {
    static func distance(_ meters: CLLocationDistance) -> String {
        meters < 1000
            ? "\(Int(meters.rounded())) m"
            : (meters / 1000).formatted(.number.precision(.fractionLength(1))) + " km"
    }

    /// "Ligeiramente à direita"… com a bússola; "Para nordeste" sem ela.
    static func relativeDirection(bearing: Double, heading: Double?) -> String {
        guard let heading else { return "Para \(compassName(bearing))" }
        let delta = (bearing - heading + 540).truncatingRemainder(dividingBy: 360) - 180
        switch abs(delta) {
        case ..<20: return "Mesmo à tua frente"
        case ..<70: return delta > 0 ? "Ligeiramente à direita" : "Ligeiramente à esquerda"
        case ..<120: return delta > 0 ? "À tua direita" : "À tua esquerda"
        default: return "Atrás de ti"
        }
    }

    /// "norte", "nordeste"… para frases ("Para nordeste") e VoiceOver.
    static func compassName(_ bearing: Double) -> String {
        let names = ["norte", "nordeste", "este", "sudeste", "sul", "sudoeste", "oeste", "noroeste"]
        return names[Int((bearing + 22.5) / 45) % 8]
    }

    static func compass(_ bearing: Double) -> String {
        let points = ["N", "NE", "E", "SE", "S", "SO", "O", "NO"]
        return points[Int((bearing + 22.5) / 45) % 8]
    }
}
