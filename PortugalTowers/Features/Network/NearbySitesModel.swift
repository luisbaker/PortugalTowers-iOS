import CoreLocation
import Observation

/// Antenas à volta da posição atual, vindas de `GET /api/sites`.
/// Só volta a pedir quando a posição muda mais de 250 m.
@Observable
final class NearbySitesModel {
    struct Nearby: Identifiable, Hashable {
        let site: Site
        let distance: CLLocationDistance
        let bearing: Double
        var id: Int { site.id }
    }

    private(set) var sites: [Nearby] = []
    /// Todas as antenas a menos de 1 km (a lista `sites` fica pelas 40 mais próximas).
    private(set) var withinOneKm: [Site] = []
    private(set) var isLoading = false
    private(set) var error: String?

    @ObservationIgnored private var lastFetchCenter: CLLocation?
    @ObservationIgnored private var all: [Site] = []
    @ObservationIgnored private let radius: CLLocationDistance = 4000

    func update(for location: CLLocation?, force: Bool = false) async {
        guard let location else { return }
        if !force, let last = lastFetchCenter, last.distance(from: location) < 250 {
            resort(from: location)
            return
        }
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            all = try await APIClient.shared.sites(in: BoundingBox(center: location.coordinate, radius: radius))
            lastFetchCenter = location
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        resort(from: location)
    }

    private func resort(from location: CLLocation) {
        let here = location.coordinate
        let fresh = all
            .map { Nearby(site: $0, distance: here.distance(to: $0.coordinate), bearing: here.bearing(to: $0.coordinate)) }
            .sorted { $0.distance < $1.distance }
            .prefix(40)
        // Arredondar evita redesenhar a lista por diferenças de centímetros.
        let rounded = fresh.map { Nearby(site: $0.site, distance: ($0.distance / 5).rounded() * 5, bearing: $0.bearing.rounded()) }
        if rounded != sites { sites = Array(rounded) }
        let close = all.filter { here.distance(to: $0.coordinate) <= 1000 }
        if close != withinOneKm { withinOneKm = close }
    }

    /// A antena mais próxima do operador (e da tecnologia, se conhecida).
    /// É uma estimativa: o iOS não diz a que célula o telemóvel está ligado.
    func likelyServing(for op: Operator, technology: RadioStatus.Technology) -> Nearby? {
        let ofOperator = sites.filter { $0.site.knownOperators.contains(op) }
        if let tech = technology.apiFilter,
           let match = ofOperator.first(where: { $0.site.technologies.contains(tech) }) {
            return match
        }
        return ofOperator.first
    }
}
