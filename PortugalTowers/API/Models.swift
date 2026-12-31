import Foundation
import CoreLocation

// Modelos da API https://portugaltowers.eu.
//
// ATENÇÃO à armadilha de nomes: em JSON o campo `enb_gnb_id` contém o **CID** (identidade
// completa da célula), não o eNB. O eNB/gNB verdadeiro vem em `enb`.

/// Uma antena física de `GET /api/sites`.
nonisolated struct Site: Identifiable, Hashable, Sendable, Decodable {
    let id: Int
    let lat: Double
    let lon: Double
    let operators: [String]
    let technologies: [String]
    let ranSharing: Bool

    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
    var knownOperators: [Operator] { operators.compactMap(Operator.init(apiName:)) }
    var isShared: Bool { knownOperators.count > 1 }

    enum CodingKeys: String, CodingKey {
        case id, lat, lon, operators, technologies
        case ranSharing = "ran_sharing"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        lat = try c.decode(Double.self, forKey: .lat)
        lon = try c.decode(Double.self, forKey: .lon)
        operators = c.decodeFlexibleList(.operators)
        technologies = c.decodeFlexibleList(.technologies)
        ranSharing = (try? c.decode(Bool.self, forKey: .ranSharing)) ?? false
    }
}

nonisolated struct SitesResponse: Decodable, Sendable {
    let sites: [Site]
}

/// Uma face de uma antena 4G, de `GET /api/setores`: o servidor calcula o azimute a partir das
/// medições. Há sempre três por eNB (`cara` 1, 2 e 3 = S1, S2, S3); `medido` diz se esta face
/// teve medições próprias ou se foi deduzida das outras duas.
nonisolated struct Sector: Identifiable, Hashable, Sendable, Decodable {
    let siteID: Int
    let operatorName: String
    let mnc: Int
    let enb: Int
    let face: Int
    let azimuth: Double
    let uncertainty: Double?
    let rangeMeters: Double?
    let measured: Bool
    let lat: Double
    let lon: Double

    var id: String { "\(mnc)-\(enb)-\(face)" }
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }

    enum CodingKeys: String, CodingKey {
        case siteID = "site_id", operatorName = "operador", mnc, enb, face = "cara", azimuth = "azimute"
        case uncertainty = "incerteza", rangeMeters = "alcance_m", measured = "medido", lat, lon
    }
}

nonisolated struct SectorsResponse: Decodable, Sendable {
    let setores: [Sector]
}

/// Uma célula confirmada, do array `cells` de `GET /api/sites/{id}`.
nonisolated struct SiteCell: Identifiable, Hashable, Sendable, Decodable {
    let id: Int
    /// Identidade completa da célula (vem no campo JSON `enb_gnb_id`).
    let cid: Int
    /// eNB/gNB partilhado pelos setores do mastro.
    let enb: Int?
    let technology: String
    let mcc: Int?
    let mnc: Int?
    let pci: Int?
    let arfcn: Int?
    let bandMHz: Int?
    let tac: Int?
    let measurementCount: Int
    let status: String?

    var op: Operator? { mnc.flatMap(Operator.init(mnc:)) }

    enum CodingKeys: String, CodingKey {
        case id, enb, technology, mcc, mnc, pci, arfcn, tac, status
        case cid = "enb_gnb_id"
        case bandMHz = "band_mhz"
        case measurementCount = "measurement_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cid = try c.decode(Int.self, forKey: .cid)
        id = (try? c.decode(Int.self, forKey: .id)) ?? cid
        enb = try? c.decodeIfPresent(Int.self, forKey: .enb)
        technology = (try? c.decode(String.self, forKey: .technology)) ?? "—"
        mcc = try? c.decodeIfPresent(Int.self, forKey: .mcc)
        mnc = try? c.decodeIfPresent(Int.self, forKey: .mnc)
        pci = try? c.decodeIfPresent(Int.self, forKey: .pci)
        arfcn = try? c.decodeIfPresent(Int.self, forKey: .arfcn)
        bandMHz = try? c.decodeIfPresent(Int.self, forKey: .bandMHz)
        tac = try? c.decodeIfPresent(Int.self, forKey: .tac)
        measurementCount = (try? c.decode(Int.self, forKey: .measurementCount)) ?? 0
        status = try? c.decodeIfPresent(String.self, forKey: .status)
    }

    /// Célula lida da base offline (.pto).
    init(cid: Int, enb: Int?, technology: String, mcc: Int?, mnc: Int?, pci: Int?, arfcn: Int?, bandMHz: Int?, tac: Int?) {
        self.id = cid; self.cid = cid; self.enb = enb; self.technology = technology
        self.mcc = mcc; self.mnc = mnc; self.pci = pci; self.arfcn = arfcn; self.bandMHz = bandMHz; self.tac = tac
        self.measurementCount = 0; self.status = nil
    }

    var localCellId: Int? { CellIdentity.localCellId(cid: cid, enb: enb, technology: technology) }
    var sector: Int? { localCellId.flatMap(CellIdentity.sector) }

    /// O CID só é único dentro de uma tecnologia e de uma rede. O id da tabela
    /// no servidor também não corresponde ao id usado pela base offline.
    struct Key: Hashable, Sendable {
        let mcc: Int?
        let mnc: Int?
        let technology: String
        let cid: Int
    }

    var key: Key { Key(mcc: mcc, mnc: mnc, technology: technology, cid: cid) }

    static func merged(online: [Self], offline: [Self]) -> [Self] {
        var known = Set<Key>()
        // A ficha tem prioridade porque inclui medições e pode trazer o gNB.
        return (online + offline).filter { known.insert($0.key).inserted }
    }
}

/// Regras partilhadas pela ficha da antena e pelas células recentes da Comunidade.
nonisolated enum CellIdentity {
    /// Local cell id: o que sobra da identidade da célula depois do eNB/gNB.
    static func localCellId(cid: Int, enb: Int?, technology: String) -> Int? {
        guard cid >= 0 else { return nil }
        if technology.hasPrefix("4") || technology.hasPrefix("LTE") {
            return cid < (1 << 28) ? cid & 0xFF : nil
        }
        // O número de bits do gNB varia. Só inferir o CID local se a ficha
        // identificar o gNB e o prefixo do NCI coincidir (22 a 32 bits).
        guard technology.hasPrefix("5") || technology.hasPrefix("NR"),
              cid < (1 << 36), let enb, enb > 0 else { return nil }
        for shift in 4...14 where cid >> shift == enb {
            return cid & ((1 << shift) - 1)
        }
        return nil
    }

    /// Setor físico S1/S2/S3 (regra comum aos 4 operadores portugueses; ver SectorLabel.kt no Android):
    /// último dígito do local cell id 0,1,4,7 → S1 · 2,5,8 → S2 · 3,6,9 → S3.
    static func sector(localCellId id: Int) -> Int? {
        guard id >= 0 else { return nil }
        switch id % 10 {
        case 0, 1, 4, 7: return 1
        case 2, 5, 8: return 2
        default: return 3
        }
    }
}

nonisolated struct SiteContributor: Hashable, Sendable, Decodable {
    let nickname: String
    let measurements: Int

    enum CodingKeys: String, CodingKey {
        case nickname
        case measurements = "medicoes"
    }
}

/// `GET /api/sites/{id}` — morada, altura e células confirmadas.
nonisolated struct SiteDetail: Sendable, Decodable {
    let site: Site
    let street: String?
    let houseNumber: String?
    let parish: String?
    let city: String?
    let postalCode: String?
    let heightM: Double?
    let cells: [SiteCell]
    let contributors: [SiteContributor]

    var streetLine: String? {
        guard let street, !street.isEmpty else { return nil }
        guard let houseNumber, !houseNumber.isEmpty else { return street }
        return "\(street), \(houseNumber)"
    }

    var placeLine: String? {
        let parts = [postalCode, city].compactMap { $0?.isEmpty == false ? $0 : nil }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private enum RootKeys: String, CodingKey { case site, cells, contribuidores }
    private enum SiteKeys: String, CodingKey {
        case street, parish, city
        case houseNumber = "house_number"
        case postalCode = "postal_code"
        case heightM = "height_m"
    }

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: RootKeys.self)
        site = try root.decode(Site.self, forKey: .site)
        cells = (try? root.decode([SiteCell].self, forKey: .cells)) ?? []
        contributors = (try? root.decode([SiteContributor].self, forKey: .contribuidores)) ?? []
        let s = try root.nestedContainer(keyedBy: SiteKeys.self, forKey: .site)
        street = try? s.decodeIfPresent(String.self, forKey: .street)
        houseNumber = try? s.decodeIfPresent(String.self, forKey: .houseNumber)
        parish = try? s.decodeIfPresent(String.self, forKey: .parish)
        city = try? s.decodeIfPresent(String.self, forKey: .city)
        postalCode = try? s.decodeIfPresent(String.self, forKey: .postalCode)
        heightM = try? s.decodeIfPresent(Double.self, forKey: .heightM)
    }
}

nonisolated struct CommunityPhoto: Identifiable, Hashable, Sendable, Decodable {
    let id: Int
    let siteID: Int
    let path: String
    let nickname: String?
    let submittedAt: String?

    var url: URL? { URL(string: path, relativeTo: APIConfig.baseURL)?.absoluteURL }

    enum CodingKeys: String, CodingKey {
        case id, nickname
        case siteID = "site_id"
        case path = "url"
        case submittedAt = "submitted_at"
    }
}

nonisolated struct PhotosResponse: Decodable, Sendable {
    let photos: [CommunityPhoto]
}

/// `GET /api/stats`
nonisolated struct NetworkStats: Sendable, Decodable {
    let totalSites: Int
    let sharedTowers: Int
    let sitesPerOperator: [String: Int]

    enum CodingKeys: String, CodingKey {
        case totalSites = "total_sites"
        case sharedTowers = "shared_towers"
        case sitesPerOperator = "sites_per_operator"
    }
}

/// `GET /api/measurements/top-contributors`
nonisolated struct Contributor: Identifiable, Hashable, Sendable, Decodable {
    let nickname: String
    let points: Double?
    let discoveries: Int?
    let cellCount: Int?
    let measurementCount: Int
    let speedtestCount: Int?

    var id: String { nickname }

    enum CodingKeys: String, CodingKey {
        case nickname, points, discoveries
        case cellCount = "cell_count"
        case measurementCount = "measurement_count"
        case speedtestCount = "speedtest_count"
    }
}

nonisolated struct ContributorsResponse: Decodable, Sendable {
    let ranking: [Contributor]
}

/// Um teste de `GET /api/speedtests/top` (a lista vem na chave `results`).
nonisolated struct CommunitySpeedTest: Identifiable, Hashable, Sendable, Decodable {
    let id: Int
    let technology: String?
    let operatorName: String?
    let downloadMbps: Double
    let uploadMbps: Double
    let nickname: String?
    let siteID: Int?
    let submittedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, technology, nickname
        case operatorName = "operator"
        case downloadMbps = "download_mbps"
        case uploadMbps = "upload_mbps"
        case siteID = "site_id"
        case submittedAt = "submitted_at"
    }
}

nonisolated struct SpeedTestsResponse: Decodable, Sendable {
    let results: [CommunitySpeedTest]
}

extension KeyedDecodingContainer {
    /// A API emite arrays, mas linhas antigas podem trazer CSV ou null (como no SitesApi.kt).
    nonisolated func decodeFlexibleList(_ key: Key) -> [String] {
        if let list = try? decode([String].self, forKey: key) {
            return list.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        if let csv = try? decode(String.self, forKey: key) {
            return csv.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        return []
    }
}

// MARK: - Comunidade (as mesmas fontes das páginas /ranking, /celulas e /contribuidores do site)

/// `GET /api/ranking/operators` — índice de velocidade do semestre, como em portugaltowers.eu/ranking.
nonisolated struct OperatorRankingResponse: Decodable, Sendable {
    /// Região NUTS 3 a que o ranking se refere; nil no ranking nacional. Um servidor que ainda não
    /// conheça `?region=` não devolve este campo, e o app nunca confunde o nacional com o regional.
    let region: String?
    let period: String
    let provisional: Bool
    let closesAt: String?
    let minPlaces: Int?
    let ranking: [OperatorRank]

    enum CodingKeys: String, CodingKey {
        case region, period, provisional, ranking
        case closesAt = "closes_at"
        case minPlaces = "min_places"
    }
}

nonisolated struct OperatorRank: Identifiable, Hashable, Sendable, Decodable {
    let position: Int?
    let operatorName: String
    let index: Double?
    let scoreMbps: Double
    let medianDownloadMbps: Double
    let medianUploadMbps: Double
    let p90DownloadMbps: Double?
    let bestDownloadMbps: Double?
    let tests: Int
    let places: Int
    let enoughData: Bool
    let share5GPct: Double?

    var id: String { operatorName }
    var op: Operator? { Operator(apiName: operatorName) }

    enum CodingKeys: String, CodingKey {
        case position, index, tests, places
        case operatorName = "operator"
        case scoreMbps = "score_mbps"
        case medianDownloadMbps = "median_download_mbps"
        case medianUploadMbps = "median_upload_mbps"
        case p90DownloadMbps = "p90_download_mbps"
        case bestDownloadMbps = "best_download_mbps"
        case enoughData = "enough_data"
        case share5GPct = "share_5g_pct"
    }
}

/// `GET /api/ranking/regions` — líder por região NUTS 3.
nonisolated struct RegionRankingResponse: Decodable, Sendable {
    let period: String
    let regions: [RegionRank]
}

nonisolated struct RegionRank: Identifiable, Hashable, Sendable, Decodable {
    let region: String
    let leader: String
    let scoreMbps: Double
    let tests: Int
    let places: Int
    let runnerUp: String?
    let runnerUpScoreMbps: Double?
    let enoughData: Bool

    var id: String { region }

    enum CodingKeys: String, CodingKey {
        case region, leader, tests, places
        case scoreMbps = "score_mbps"
        case runnerUp = "runner_up"
        case runnerUpScoreMbps = "runner_up_score_mbps"
        case enoughData = "enough_data"
    }
}

/// Uma célula de `GET /api/cells` (as validadas mais recentes). `enb_gnb_id` é o CID.
nonisolated struct RecentCell: Identifiable, Hashable, Sendable, Decodable {
    let cid: Int
    let enb: Int?
    let technology: String
    let operatorName: String?
    let siteID: Int?
    let pci: Int?
    let bandMHz: Int?

    var id: String { "\(operatorName ?? "")-\(technology)-\(cid)" }
    var op: Operator? { operatorName.flatMap(Operator.init(apiName:)) }
    var localCellId: Int? { CellIdentity.localCellId(cid: cid, enb: enb, technology: technology) }
    /// Setor físico 1/2/3, igual à ficha da antena (nunca o local cell id em bruto).
    var sector: Int? { localCellId.flatMap(CellIdentity.sector) }

    enum CodingKeys: String, CodingKey {
        case enb, technology, pci
        case cid = "enb_gnb_id"
        case operatorName = "operator"
        case siteID = "site_id"
        case bandMHz = "band_mhz"
    }
}

nonisolated struct RecentCellsResponse: Decodable, Sendable {
    let cells: [RecentCell]
}

/// `GET /api/whoami` — o que o servidor conclui do IP de onde chegou o pedido
/// (especificação em API-OPERADOR-IP.md). Só tem significado se o pedido saiu pela rede móvel.
nonisolated struct NetworkIdentity: Decodable, Sendable, Equatable {
    /// Operador móvel português dono do IP, ou nil se o IP não é de uma rede móvel conhecida.
    let operatorName: String?
    /// true quando o IP está numa gama de saída da rede móvel (e não numa linha fixa do mesmo operador).
    let mobile: Bool
    let asn: Int?
    let asnName: String?
    let country: String?

    enum CodingKeys: String, CodingKey {
        case operatorName = "operator", mobile, asn, asnName = "asn_name", country
    }

    var detectedOperator: Operator? {
        guard mobile else { return nil }
        return operatorName.flatMap(Operator.init(apiName:))
    }
}

/// Corpo de `POST /api/speedtests`. O iOS não sabe a célula (sem CID nem PCI), por isso esses vão vazios.
nonisolated struct SpeedTestSubmission: Encodable, Sendable {
    let technology: String          // "4G" | "5G"
    let mcc: Int
    let mnc: Int
    let downloadMbps: Double
    let uploadMbps: Double
    let lat: Double
    let lon: Double
    let deviceModel: String
    let appVersion: String
    let nickname: String?

    enum CodingKeys: String, CodingKey {
        case technology, mcc, mnc, lat, lon, nickname
        case downloadMbps = "download_mbps", uploadMbps = "upload_mbps"
        case deviceModel = "device_model", appVersion = "app_version"
    }
}

/// Resposta de `POST /api/speedtests`: o servidor decide o operador pelo IP e se o teste conta.
nonisolated struct SpeedTestSubmitResponse: Decodable, Sendable {
    let id: Int
    let operatorName: String?
    let ranked: Bool?
    let reason: String?

    enum CodingKeys: String, CodingKey { case id, operatorName = "operator", ranked, reason }
}
