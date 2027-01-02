import CoreLocation

nonisolated extension CLLocation {
    func isValidFix(after previous: CLLocation?, now: Date = .now) -> Bool {
        CLLocationCoordinate2DIsValid(coordinate) && horizontalAccuracy >= 0 &&
            (-5...300).contains(now.timeIntervalSince(timestamp)) &&
            (previous.map { timestamp >= $0.timestamp } ?? true)
    }

    /// Parado, atualizar a hora do último sinal real. A passagem de parado para em marcha
    /// tem de chegar aos controlos do CarPlay mesmo antes de percorrer cinco metros.
    func shouldPublish(after previous: CLLocation?, now: Date = .now) -> Bool {
        guard isValidFix(after: previous, now: now) else { return false }
        guard let previous else { return true }
        return distance(from: previous) > 5 || horizontalAccuracy != previous.horizontalAccuracy ||
            speed != previous.speed || timestamp.timeIntervalSince(previous.timestamp) >= 10
    }
}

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

/// Atenua a oscilação do rumo ao andar. O sensor pode deixar de enviar leituras
/// assim que se pára, por isso conservamos também o valor final exato.
nonisolated struct CompassHeading {
    let displayed: Double
    let target: Double

    init?(reading: Double, previous: Double?) {
        guard (0..<360).contains(reading) else { return nil }
        target = reading
        guard let previous else {
            displayed = reading
            return
        }
        let delta = (reading - previous).remainder(dividingBy: 360)
        let distance = abs(delta)
        if distance < 1 {
            displayed = previous
        } else if distance >= 8 {
            // Uma viragem intencional segue imediatamente para a animação do mostrador.
            displayed = reading
        } else {
            let weight = 0.30 + 0.70 * distance / 8
            let next = previous + weight * delta
            displayed = (next + 360).truncatingRemainder(dividingBy: 360)
        }
    }
}

/// Ângulo para o desenho de uma bússola. Só a vista acumula voltas.
/// O rumo do sensor e os azimutes geográficos continuam no intervalo 0..<360.
nonisolated struct CompassAngle: Equatable {
    private(set) var degrees: Double
    let hasHeading: Bool

    init(bearing: Double, heading: Double?) {
        degrees = bearing - (heading ?? 0)
        hasHeading = heading != nil
    }

    func continuing(from previous: Self) -> Self {
        guard previous.hasHeading == hasHeading else { return self }
        var next = self
        // A partir de 359°, o destino 1° corresponde a 361°, mesmo após várias voltas.
        next.degrees = previous.degrees + (degrees - previous.degrees).remainder(dividingBy: 360)
        return next
    }
}

enum Formatters {
    /// Arredondar só para a legenda. Após 359,5° já se lê 0° N.
    static func compassReading(_ degrees: Double?) -> String {
        guard let degrees, (0...360).contains(degrees) else { return "—" }
        let value = Int(degrees.rounded()) % 360
        return "\(value)° \(compass(Double(value)))"
    }

    /// Metros abaixo de 1 km, quilómetros com uma casa decimal acima, com os separadores
    /// e as abreviaturas da língua do iPhone ("850 m", "1,2 km", "1.2 km").
    static func distance(_ meters: CLLocationDistance) -> String {
        if meters < 1000 {
            return Measurement(value: meters.rounded(), unit: UnitLength.meters)
                .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                        numberFormatStyle: .number.precision(.fractionLength(0))))
        }
        return Measurement(value: meters / 1000, unit: UnitLength.kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(1))))
    }

    /// Altura de uma torre, em metros inteiros ("32 m").
    static func height(_ meters: Double) -> String {
        Measurement(value: meters.rounded(), unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    /// "Ligeiramente à direita"… com a bússola; "Para nordeste" sem ela.
    static func relativeDirection(bearing: Double, heading: Double?) -> String {
        guard let heading else { return towards(bearing) }
        let delta = (bearing - heading + 540).truncatingRemainder(dividingBy: 360) - 180
        switch abs(delta) {
        case ..<20: return String(localized: "Mesmo à tua frente")
        case ..<70: return delta > 0 ? String(localized: "Ligeiramente à direita") : String(localized: "Ligeiramente à esquerda")
        case ..<120: return delta > 0 ? String(localized: "À tua direita") : String(localized: "À tua esquerda")
        default: return String(localized: "Atrás de ti")
        }
    }

    /// "Para nordeste"… Frases inteiras, porque noutras línguas o artigo muda com o ponto
    /// cardeal (em francês, "vers le nord" mas "vers l’est").
    static func towards(_ bearing: Double) -> String {
        switch Int((bearing + 22.5) / 45) % 8 {
        case 0: String(localized: "Para norte")
        case 1: String(localized: "Para nordeste")
        case 2: String(localized: "Para este")
        case 3: String(localized: "Para sudeste")
        case 4: String(localized: "Para sul")
        case 5: String(localized: "Para sudoeste")
        case 6: String(localized: "Para oeste")
        default: String(localized: "Para noroeste")
        }
    }

    static func compass(_ bearing: Double) -> String {
        switch Int((bearing + 22.5) / 45) % 8 {
        case 0: String(localized: "N", comment: "Ponto cardeal abreviado: norte")
        case 1: String(localized: "NE", comment: "Ponto cardeal abreviado: nordeste")
        case 2: String(localized: "E", comment: "Ponto cardeal abreviado: este")
        case 3: String(localized: "SE", comment: "Ponto cardeal abreviado: sudeste")
        case 4: String(localized: "S", comment: "Ponto cardeal abreviado: sul")
        case 5: String(localized: "SO", comment: "Ponto cardeal abreviado: sudoeste")
        case 6: String(localized: "O", comment: "Ponto cardeal abreviado: oeste")
        default: String(localized: "NO", comment: "Ponto cardeal abreviado: noroeste")
        }
    }
}
