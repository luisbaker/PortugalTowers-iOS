import AppIntents
import CoreLocation
import Foundation
import WidgetKit

/// Estes botões correm na extensão. Só atualizam os resumos que lhes pertencem.
struct RefreshNearbyIntent: AppIntent {
    static let title: LocalizedStringResource = "Atualizar antenas próximas"
    static var isDiscoverable: Bool { false }

    func perform() async throws -> some IntentResult {
        let start = Date.now
        let network = WidgetSnapshot.read().selectedNetwork
        var reading: WidgetSnapshot.Nearby?
        var warning: String?
        var clearPosition = false
        do {
            guard let network, !network.isEmpty else { throw RefreshIssue.missingOperator }
            let fix = try await WidgetPosition().locate()
            reading = try await TowerRefresh.nearby(at: fix, network: network)
        } catch RefreshIssue.locationDenied {
            clearPosition = true
            warning = RefreshIssue.locationDenied.message
        } catch {
            warning = (error as? RefreshIssue)?.message ?? String(localized: "Falha na atualização")
        }
        try Task.checkCancellation()
        try WidgetSnapshot.modify { state in
            guard network == state.selectedNetwork, state.nearby?.date ?? .distantPast <= start else { return }
            if clearPosition { state.nearby = nil }
            else if let reading { state.nearby = reading }
            state.nearbyMessage = warning
        }
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.Kind.nearby.rawValue)
        return .result()
    }
}

struct RefreshNationalIntent: AppIntent {
    static let title: LocalizedStringResource = "Atualizar antenas em Portugal"
    static var isDiscoverable: Bool { false }

    func perform() async throws -> some IntentResult {
        let start = Date.now
        async let pendingTotal = try? TowerRefresh.national()
        async let pendingMapped = try? TowerRefresh.mapped()
        let (total, mapped) = await (pendingTotal, pendingMapped)
        try Task.checkCancellation()
        try WidgetSnapshot.modify { state in
            if let total, state.totalDate ?? .distantPast <= start {
                state.total = total
                state.totalDate = .now
            }
            if let mapped, state.mappedDate ?? .distantPast <= start {
                state.mapped = mapped
                state.mappedDate = .now
            }
            switch (total, mapped) {
            case (nil, nil): state.nationalMessage = String(localized: "Falha na atualização")
            case (nil, _): state.nationalMessage = String(localized: "Total por atualizar")
            case (_, nil): state.nationalMessage = String(localized: "Mapeadas por atualizar")
            default: state.nationalMessage = nil
            }
        }
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.Kind.towers.rawValue)
        return .result()
    }
}

private enum RefreshIssue: Error {
    case missingOperator, locationDenied, locationUnavailable, tooManyRequests

    var message: String {
        switch self {
        case .missingOperator: String(localized: "Escolhe o operador na app")
        case .locationDenied: String(localized: "Ativa a localização para os widgets")
        case .locationUnavailable: String(localized: "Sem posição recente")
        case .tooManyRequests: String(localized: "Tenta mais tarde")
        }
    }
}

/// Um único pedido enquanto o widget está visível. O sistema pode não fornecer posição
/// mesmo que o utilizador tenha autorizado. Nunca pedir autorização na extensão.
@MainActor
private final class WidgetPosition: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?
    private var timeout: Task<Void, Never>?

    func locate() async throws -> CLLocation {
        guard manager.isAuthorizedForWidgetUpdates else { throw RefreshIssue.locationDenied }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        defer {
            manager.stopUpdatingLocation()
            manager.delegate = nil
            timeout?.cancel()
        }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                timeout = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(4)) } catch { return }
                    self?.finish(.failure(RefreshIssue.locationUnavailable))
                }
                manager.requestLocation()
            }
        } onCancel: {
            Task { @MainActor in self.finish(.failure(CancellationError())) }
        }
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        let pending = continuation
        continuation = nil
        pending?.resume(with: result)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last, TowerRefresh.isUsable(location) else {
            finish(.failure(RefreshIssue.locationUnavailable))
            return
        }
        finish(.success(location))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(.failure(manager.isAuthorizedForWidgetUpdates ? RefreshIssue.locationUnavailable : .locationDenied))
    }
}

enum TowerRefresh {
    private static let base = URL(string: "https://portugaltowers.eu")!
    private static let session: URLSession = {
        // Não persistir o URL com a área pesquisada nem aceitar resultados da cache.
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 7
        return URLSession(configuration: config)
    }()

    private static func check(_ response: URLResponse) throws {
        let code = (response as? HTTPURLResponse)?.statusCode
        if code == 429 { throw RefreshIssue.tooManyRequests }
        guard code == 200 else { throw URLError(.badServerResponse) }
    }

    static func national() async throws -> Int {
        struct Stats: Decodable { let total_sites: Int }
        let (data, response) = try await session.data(from: base.appending(path: "/api/stats"))
        try check(response)
        let total = try JSONDecoder().decode(Stats.self, from: data).total_sites
        guard total > 0 else { throw URLError(.cannotDecodeContentData) }
        return total
    }

    static func mapped() async throws -> Int {
        let (file, response) = try await session.download(from: base.appending(path: "/database/268.pto"))
        defer { try? FileManager.default.removeItem(at: file) }
        try check(response)
        return try countMapped(Data(contentsOf: file, options: .mappedIfSafe))
    }

    /// Mesmo critério de SiteDirectory. Contar o NodeID (campo 12) uma única vez,
    /// incluindo 5G com gNB desconhecido. Não materializar o catálogo inteiro na extensão.
    static func countMapped(_ data: Data) throws -> Int {
        var ids: Set<Int> = []
        try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var start = 0
            while start < bytes.count {
                let end = bytes[start...].firstIndex(of: 10) ?? bytes.count
                let contentEnd = end > start && bytes[end - 1] == 13 ? end - 1 : end
                guard let line = String(validating: bytes[start..<contentEnd], as: UTF8.self) else {
                    throw URLError(.cannotDecodeContentData)
                }
                start = end + 1
                let fields = line.split(separator: ";", maxSplits: 12, omittingEmptySubsequences: false)
                if let cell = OfflineCell(fields) { ids.insert(cell.node) }
            }
        }
        guard !ids.isEmpty else { throw URLError(.cannotDecodeContentData) }
        return ids.count
    }

    static func isUsable(_ location: CLLocation, now: Date = .now) -> Bool {
        CLLocationCoordinate2DIsValid(location.coordinate)
            && (0...1000).contains(location.horizontalAccuracy)
            && (-5...30).contains(now.timeIntervalSince(location.timestamp))
    }

    static func nearby(at location: CLLocation, network: String) async throws -> WidgetSnapshot.Nearby {
        guard isUsable(location) else { throw RefreshIssue.locationUnavailable }
        // Igual à caixa de NearbySitesModel. Aplicar o raio exato de 4 km após a descarga.
        let center = location.coordinate
        let dy = 4250.0 / 111_320
        let dx = dy / max(cos(center.latitude * .pi / 180), 0.01)
        let bounds = [center.longitude - dx, center.latitude - dy, center.longitude + dx, center.latitude + dy]
            .map { String(format: "%.5f", $0) }.joined(separator: ",")
        let url = base.appending(path: "/api/sites").appending(queryItems: [
            .init(name: "bbox", value: bounds), .init(name: "operators", value: network)
        ])
        let (data, response) = try await session.data(from: url)
        try check(response)
        return try countNearby(data, at: location, network: network)
    }

    private struct Tower: Decodable {
        let id: Int
        let lat, lon: Double
        let operators: [String]

        enum CodingKeys: CodingKey { case id, lat, lon, operators }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            id = try fields.decode(Int.self, forKey: .id)
            lat = try fields.decode(Double.self, forKey: .lat)
            lon = try fields.decode(Double.self, forKey: .lon)
            if let list = try? fields.decode([String].self, forKey: .operators) {
                operators = list
            } else {
                operators = try fields.decode(String.self, forKey: .operators).components(separatedBy: ",")
            }
        }
    }

    static func countNearby(_ data: Data, at location: CLLocation, network: String) throws -> WidgetSnapshot.Nearby {
        struct Area: Decodable { let sites: [Tower] }
        let area = try JSONDecoder().decode(Area.self, from: data)
        var ids: Set<Int> = []
        var close = 0
        var ranked: [(distance: Double, tower: Tower)] = []
        for tower in area.sites {
            guard CLLocationCoordinate2DIsValid(.init(latitude: tower.lat, longitude: tower.lon)),
                  tower.operators.contains(where: {
                      $0.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(network) == .orderedSame
                  }) else { continue }
            let meters = location.distance(from: CLLocation(latitude: tower.lat, longitude: tower.lon))
            guard meters <= 4000, ids.insert(tower.id).inserted else { continue }
            if meters <= 1000 { close += 1 }
            ranked.append((meters, tower))
        }
        ranked.sort { ($0.distance, $0.tower.id) < ($1.distance, $1.tower.id) }
        let towers = ranked.prefix(5).map {
            WidgetSnapshot.Tower(id: $0.tower.id, meters: Int($0.distance.rounded()), shared: $0.tower.operators.count > 1)
        }
        return WidgetSnapshot.Nearby(date: location.timestamp, network: network, close: close,
                                     area: ids.count, nearestMeters: towers.first?.meters, towers: towers)
    }
}
