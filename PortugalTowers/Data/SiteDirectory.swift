import Foundation
import MapKit
import Observation

/// Resumo de uma antena física tirado da base de dados `GET /database/268.pto`
/// (13 campos separados por `;`, o 12.º é o NodeID = id do site).
nonisolated struct SiteInfo: Sendable, Hashable {
    let address: String?
    let operators: Set<Operator>
    let technologies: Set<String>   // "4G", "5G"
    let bands: [Int]                // MHz, ordenadas
    let cellCount: Int
    let cells: [SiteCell]
}

/// Mostra a cópia offline enquanto verifica se há uma versão mais recente no servidor.
@Observable
final class SiteDirectory {
    static let shared = SiteDirectory()

    private(set) var info: [Int: SiteInfo] = [:]
    var isReady: Bool { !info.isEmpty }
    private(set) var updatedAt: Date?
    private(set) var checkedAt: Date?
    private(set) var refreshError: String?

    /// Torres de cada operador com pelo menos uma célula na base offline.
    private(set) var mappedPerOperator: [Operator: Int] = [:]

    /// Número de antenas na base offline.
    var siteCount: Int { info.count }

    private let cacheURL: URL
    private let session: URLSession
    private var loadTask: Task<Void, Never>?
    var isRefreshing: Bool { loadTask != nil }
    @ObservationIgnored private var etag: String?
    @ObservationIgnored private var lastModified: String?

    init(cacheURL: URL = URL.cachesDirectory.appending(path: "268.pto"), session: URLSession = .shared) {
        self.cacheURL = cacheURL
        self.session = session
    }

    func load() { _ = startRefresh(forced: false) }

    /// O botão das Definições pede sempre o ficheiro completo.
    func refresh() async { await startRefresh(forced: true).value }

    private func startRefresh(forced: Bool) -> Task<Void, Never> {
        if let loadTask { return loadTask }
        let task = Task {
            defer { loadTask = nil }
            refreshError = nil
            if !isReady, let (index, date) = try? await Self.readCache(at: cacheURL) {
                apply(index, date: date)
            }
            await download(forced: forced)
        }
        loadTask = task
        return task
    }

    private func download(forced: Bool) async {
        let url = APIConfig.baseURL.appending(path: "/database/268.pto")
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let conditional = !forced && isReady && (etag != nil || lastModified != nil)
            && FileManager.default.fileExists(atPath: cacheURL.path)
        if conditional {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
            request.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since")
        }
        do {
            #if os(iOS) && !PT_WIDGET
            let (data, response) = try await session.data(for: request, delegate: MobileTaskMetrics.shared)
            #else
            let (data, response) = try await session.data(for: request)
            #endif
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            if http.statusCode == 200 {
                if let index = try await Self.replaceCache(at: cacheURL, with: data, compare: isReady && !forced) {
                    apply(index, date: .now)
                }
                etag = http.value(forHTTPHeaderField: "ETag")
                lastModified = http.value(forHTTPHeaderField: "Last-Modified")
            } else if http.statusCode != 304 || !conditional {
                throw URLError(.badServerResponse)
            }
            checkedAt = .now
        } catch {
            refreshError = isReady
                ? String(localized: "Não foi possível atualizar. A última base guardada continua disponível.")
                : String(localized: "Não foi possível obter a base de antenas. Tenta novamente.")
        }
    }

    private func apply(_ index: Index, date: Date?) {
        info = index.sites
        mappedPerOperator = index.counts
        updatedAt = date
    }

    private nonisolated struct Index: Sendable {
        let sites: [Int: SiteInfo]
        private(set) var counts: [Operator: Int] = [:]

        init(_ data: Data) throws {
            sites = PtoParser.parse(data)
            guard sites.values.contains(where: { $0.cells.contains { $0.mcc == 268 } }) else {
                throw URLError(.cannotDecodeContentData)
            }
            for site in sites.values {
                for op in site.operators { counts[op, default: 0] += 1 }
            }
        }
    }

    @concurrent
    private nonisolated static func readCache(at url: URL) async throws -> (Index, Date?) {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return (try Index(data), modified)
    }

    @concurrent
    private nonisolated static func replaceCache(at url: URL, with data: Data, compare: Bool) async throws -> Index? {
        // Sem ETag ou Last-Modified, evita reindexar e reescrever milhares de células iguais.
        if compare, let cached = try? Data(contentsOf: url, options: .mappedIfSafe), cached == data { return nil }
        let index = try Index(data)
        try data.write(to: url, options: .atomic)
        return index
    }

    func address(for siteID: Int) -> String? { info[siteID]?.address }
}

nonisolated enum PtoParser {
    /// 4G;MCC;MNC;CI;TAC;eNB;PCI;Lat;Lon;Location;EARFCN;NodeID;Band
    static func parse(_ data: Data) -> [Int: SiteInfo] {
        guard let text = String(data: data, encoding: .utf8) else { return [:] }
        struct Acc {
            var addresses: [String: Int] = [:]
            var operators: Set<Operator> = []
            var technologies: Set<String> = []
            var bands: Set<Int> = []
            var cells: [SiteCell] = []
        }
        var acc: [Int: Acc] = [:]
        text.enumerateLines { line, _ in
            // Dividir só em ';' — a morada tem vírgulas.
            let f = line.split(separator: ";", omittingEmptySubsequences: false)
            guard let cell = OfflineCell(f) else { return }
            let node = cell.node
            var a = acc[node, default: Acc()]
            a.cells.append(SiteCell(cid: cell.cid, enb: cell.enb, technology: String(f[0]), mcc: 268, mnc: Int(f[2]),
                                    pci: Int(f[6]), arfcn: Int(f[10]), bandMHz: f.count >= 13 ? Int(f[12]) : nil, tac: Int(f[4])))
            a.technologies.insert(String(f[0]))
            if let mnc = Int(f[2]), let op = Operator(mnc: mnc) { a.operators.insert(op) }
            if f.count >= 13, let band = Int(f[12]) { a.bands.insert(band) }
            let address = f[9].trimmingCharacters(in: .whitespaces)
            if !address.isEmpty { a.addresses[address, default: 0] += 1 }
            acc[node] = a
        }
        return acc.mapValues { a in
            SiteInfo(
                address: a.addresses.max { $0.value < $1.value }.map { AddressFormatter.tidy($0.key) },
                operators: a.operators,
                technologies: a.technologies,
                bands: a.bands.sorted(),
                cellCount: a.cells.count,
                cells: a.cells
            )
        }
    }
}

nonisolated enum AddressFormatter {
    /// "R DAMIÃO DE GÓIS, 15 Amadora" → "Rua Damião de Góis, 15 Amadora"
    static func tidy(_ input: String) -> String {
        // A indicação da partilha de rede não faz parte da rua.
        let prefix = input.prefix(9).uppercased()
        if prefix == "[RAN VDF]" || prefix == "[RAN NOS]" {
            let street = input.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            return street.isEmpty ? prefix : prefix + " " + tidyStreet(street)
        }
        return tidyStreet(input)
    }

    private static func tidyStreet(_ input: String) -> String {
        // Limpar vírgulas repetidas e espaços ("Pátria,, Lisboa").
        var raw = input
        while raw.contains(",,") { raw = raw.replacingOccurrences(of: ",,", with: ",") }
        raw = raw.replacingOccurrences(of: " ,", with: ",").trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
        let abbreviations = ["R": "Rua", "AV": "Avenida", "TV": "Travessa", "LG": "Largo", "PC": "Praça", "PCT": "Praceta",
                             "EST": "Estrada", "AL": "Alameda", "CALC": "Calçada", "BC": "Beco", "QTA": "Quinta", "URB": "Urbanização"]
        let lowerWords: Set<String> = ["de", "da", "do", "das", "dos", "e", "a", "o"]
        let words = raw.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard words.contains(where: { $0.count > 2 && $0 == $0.uppercased() && $0.rangeOfCharacter(from: .letters) != nil }) else {
            return raw
        }
        return words.enumerated().map { index, word in
            if index == 0, let full = abbreviations[word.uppercased()] { return full }
            if word.rangeOfCharacter(from: .letters) == nil { return word }
            let lower = word.lowercased()
            if index > 0, lowerWords.contains(lower) { return lower }
            return lower.prefix(1).uppercased() + lower.dropFirst()
        }.joined(separator: " ")
    }
}

/// Morada por geocodificação inversa (MapKit, iOS 26) para antenas que não estão no .pto.
/// Fica em memória para não repetir pedidos.
@Observable
final class ReverseGeocoder {
    static let shared = ReverseGeocoder()
    private(set) var addresses: [Int: String] = [:]
    @ObservationIgnored private var inFlight: Set<Int> = []

    func address(for site: Site) async -> String? {
        if let known = addresses[site.id] { return known }
        guard !inFlight.contains(site.id) else { return nil }
        inFlight.insert(site.id)
        defer { inFlight.remove(site.id) }
        guard let text = await Self.lookup(lat: site.lat, lon: site.lon) else { return nil }
        addresses[site.id] = text
        return text
    }

    /// Pedido fora do MainActor: só devolve texto (Sendable).
    @concurrent
    private nonisolated static func lookup(lat: Double, lon: Double) async -> String? {
        guard let request = MKReverseGeocodingRequest(location: CLLocation(latitude: lat, longitude: lon)),
              let item = try? await request.mapItems.first else { return nil }
        return item.address?.shortAddress ?? item.address?.fullAddress
    }
}
