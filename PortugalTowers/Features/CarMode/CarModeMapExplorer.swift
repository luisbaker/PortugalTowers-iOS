import MapKit

/// Só a exploração manual consulta a área do mapa. A antena provável, as distâncias
/// e o percurso continuam a usar a posição real do carro.
@MainActor
final class CarModeMapExplorer {
    private let map = SitesMapModel(showsSectors: false)
    private var lastRegion: MKCoordinateRegion?

    /// O MapKit pode comunicar a nova região antes de sair do seguimento do GPS.
    /// Conservar a última área permite também mudar de operador sem mexer no mapa.
    func update(region: MKCoordinateRegion? = nil, network: Operator?) {
        if let region { lastRegion = region }
        guard let network else {
            if !map.operators.isEmpty {
                map.reset()
                map.operators = []
            }
            return
        }
        if map.operators != [network] { map.operators = [network] }
        if let lastRegion { map.regionChanged(lastRegion) }
    }

    /// Enquanto não chegam os primeiros dados, mantêm-se as antenas do GPS.
    func items(for network: Operator?) -> [SiteMapItem]? {
        guard let network, map.operators == [network], !map.items.isEmpty else { return nil }
        return map.items
    }
}
