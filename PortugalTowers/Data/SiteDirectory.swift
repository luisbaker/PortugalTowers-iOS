import Foundation
import MapKit
import Observation

/// Resumo de uma antena física tirado da base de dados `GET /database/268.pto`
/// (formato documentado no CLAUDE.md da raiz: 13 campos separados por `;`, o 12.º é o NodeID = id do site).
nonisolated struct SiteInfo: Sendable, Hashable {
    let address: String?
    let operators: Set<Operator>
    let technologies: Set<String>   // "4G", "5G"
    let bands: [Int]                // MHz, ordenadas
    let cellCount: Int
    let cells: [SiteCell]
}

/// Base de dados offline: descarrega o .pto uma vez por dia, guarda-o em cache e indexa por NodeID.
@Observable
final class SiteDirectory {
    static let shared = SiteDirectory()

    private(set) var info: [Int: SiteInfo] = [:]
    private(set) var isReady = false
    private(set) var updatedAt: Date?

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private let maxAge: TimeInterval = 24 * 3600

    private static var cacheURL: URL {
        URL.cachesDirectory.appending(path: "268.pto")
    }

    func load() {
        guard loadTask == nil else { return }
        loadTask = Task {
            // 1) O que já está em cache aparece logo.
            if let cached = try? Data(contentsOf: Self.cacheURL) {
                await apply(cached)
                let modified = (try? Self.cacheURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                updatedAt = modified
                if let modified, Date.now.timeIntervalSince(modified) < maxAge { return }
            }
            // 2) Atualiza a partir do servidor (não há sync incremental: é sempre o ficheiro inteiro).
            do {
                let (data, response) = try await URLSession.shared.data(from: APIConfig.baseURL.appending(path: "/database/268.pto"))
                guard (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { return }
                try? data.write(to: Self.cacheURL, options: .atomic)
                updatedAt = .now
                await apply(data)
            } catch {}
        }
    }

    private(set) var isRefreshing = false
    private(set) var refreshError: String?

    /// Torres de cada operador com pelo menos uma célula confirmada (eNB/gNB conhecido).
    private(set) var mappedPerOperator: [Operator: Int] = [:]

    /// Número de antenas na base offline.
    var siteCount: Int { info.count }

    /// "Atualizar agora" das Definições: descarrega o ficheiro inteiro outra vez, ignorando a idade da cache.
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let (data, response) = try await URLSession.shared.data(from: APIConfig.baseURL.appending(path: "/database/268.pto"))
            guard (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else {
                refreshError = "O servidor não devolveu a base de dados."
                return
            }
            try? data.write(to: Self.cacheURL, options: .atomic)
            updatedAt = .now
            refreshError = nil
            await apply(data)
        } catch {
            refreshError = error.localizedDescription
        }
    }

    private func apply(_ data: Data) async {
        let parsed = await Task.detached(priority: .utility) { PtoParser.parse(data) }.value
        info = parsed
        var counts: [Operator: Int] = [:]
        for site in parsed.values { for op in site.operators { counts[op, default: 0] += 1 } }
        mappedPerOperator = counts
        isReady = true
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
            guard f.count >= 12, let node = Int(f[11]) else { return }
            var a = acc[node, default: Acc()]
            if let cid = Int(f[3]) {
                a.cells.append(SiteCell(cid: cid, enb: Int(f[5]), technology: String(f[0]), mcc: Int(f[1]), mnc: Int(f[2]),
                                        pci: Int(f[6]), arfcn: Int(f[10]), bandMHz: f.count >= 13 ? Int(f[12]) : nil, tac: Int(f[4])))
            }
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
