import CoreLocation
import Observation

/// Posição e orientação do telemóvel.
/// Usa `CLLocationUpdate.liveUpdates()` + `CLServiceSession` para a posição e o delegate só para a bússola.
@Observable
final class LocationService: NSObject, CLLocationManagerDelegate {
    private(set) var location: CLLocation?
    private(set) var heading: Double?
    private(set) var authorization: CLAuthorizationStatus = .notDetermined

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var session: CLServiceSession?
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.headingFilter = 3
        authorization = manager.authorizationStatus
    }

    var isDenied: Bool { authorization == .denied || authorization == .restricted }

    func start() {
        guard updatesTask == nil else { return }
        session = CLServiceSession(authorization: .whenInUse)
        updatesTask = Task { [weak self] in
            do {
                for try await update in CLLocationUpdate.liveUpdates(.otherNavigation) {
                    guard let self else { return }
                    if let loc = update.location,
                       self.location.map({ $0.distance(from: loc) > 5 || $0.horizontalAccuracy != loc.horizontalAccuracy }) ?? true {
                        self.location = loc
                    }
                    let status = self.manager.authorizationStatus
                    if status != self.authorization { self.authorization = status }
                }
            } catch {}
        }
        if CLLocationManager.headingAvailable() { manager.startUpdatingHeading() }
    }

    func stop() {
        updatesTask?.cancel()
        updatesTask = nil
        session?.invalidate()
        session = nil
        manager.stopUpdatingHeading()
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let value = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in
            // A bússola oscila sempre um pouco: ignorar variações abaixo de 3°.
            if let current = self.heading, abs(current - value) < 3 { return }
            self.heading = value
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in if self.authorization != status { self.authorization = status } }
    }
}
