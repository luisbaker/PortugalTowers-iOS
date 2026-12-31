import CoreLocation

/// Contagens de mastros, não de células ou setores. Nenhuma coordenada sai daqui.
enum WidgetSiteCounts {
    struct Nearby: Equatable, Sendable {
        let operatorName: String
        let withinOneKm: Int
        let withinFourKm: Int
        let nearestMeters: Int?
        let timestamp: Date
        let closest: [NearbySitesModel.Nearby]
    }

    /// Somar as contagens dos operadores duplicaria as torres partilhadas.
    static func total(from stats: NetworkStats?) -> Int? {
        guard let stats, stats.totalSites > 0 else { return nil }
        return stats.totalSites
    }

    /// A mesma contagem da Comunidade (SiteDirectory.siteCount). A chave é o NodeID.
    static func mapped(in catalog: [Int: SiteInfo]) -> Int? {
        catalog.isEmpty ? nil : catalog.count
    }

    /// Algumas torres só têm células 5G cujo gNB vem como "XXX" na base.
    static func confirmed(in catalog: [Int: SiteInfo]) -> Int? {
        guard !catalog.isEmpty else { return nil }
        return catalog.values.count { site in
            site.cells.contains { $0.mcc == 268 && ($0.enb ?? 0) > 0 }
        }
    }

    /// Chamar após NearbySitesModel.update(for:), com a mesma posição usada na pesquisa.
    /// Preserva a diferença entre não ter dados fiáveis e ter procurado sem encontrar torres.
    static func nearby(in model: NearbySitesModel, location: CLLocation?, operator op: Operator?,
                       now: Date = .now) -> Nearby? {
        guard let op, let location, model.hasLoaded, !model.isLoading, model.error == nil, model.covers(location),
              CLLocationCoordinate2DIsValid(location.coordinate),
              (0...1000).contains(location.horizontalAccuracy),
              (-5...300).contains(now.timeIntervalSince(location.timestamp)) else { return nil }

        // Sem preferência por tecnologia, a primeira é sempre a mais próxima geometricamente.
        let selection = NearbySitesModel.selection(in: model.sites, for: op, technology: nil, catalog: [:])
        return Nearby(operatorName: op.rawValue, withinOneKm: selection.withinOneKm.count,
                      withinFourKm: selection.neighbors.count + (selection.primary == nil ? 0 : 1),
                      nearestMeters: selection.primary.map { Int($0.distance.rounded()) },
                      timestamp: location.timestamp,
                      closest: selection.primary.map { [$0] + selection.neighbors.prefix(4) } ?? [])
    }
}
