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
        refreshAuthorization()
        guard updatesTask == nil else { return }
        if let location, !location.isValidFix(after: nil) { self.location = nil }
        session = CLServiceSession(authorization: .whenInUse)
        updatesTask = Task { [weak self] in
            defer {
                if !Task.isCancelled { self?.updatesTask = nil }
            }
            do {
                for try await update in CLLocationUpdate.liveUpdates(.otherNavigation) {
                    guard let self, !Task.isCancelled else { return }
                    if self.authorization != self.manager.authorizationStatus { self.refreshAuthorization() }
                    guard self.isAuthorized, !update.accessDenied, !update.locationUnavailable else {
                        self.location = nil
                        continue
                    }
                    if let fix = update.location, fix.shouldPublish(after: self.location) { self.location = fix }
                }
            } catch {
                if !Task.isCancelled { self?.location = nil }
            }
        }
        if isAuthorized && CLLocationManager.headingAvailable() { manager.startUpdatingHeading() }
    }

    func stop() {
        updatesTask?.cancel()
        updatesTask = nil
        session?.invalidate()
        session = nil
        manager.stopUpdatingHeading()
        heading = nil
    }

    private var isAuthorized: Bool {
        authorization == .authorizedAlways || authorization == .authorizedWhenInUse
    }

    private func refreshAuthorization() {
        let current = manager.authorizationStatus
        if authorization != current { authorization = current }
        if !isAuthorized {
            location = nil
            heading = nil
            manager.stopUpdatingHeading()
        } else if updatesTask != nil && CLLocationManager.headingAvailable() {
            manager.startUpdatingHeading()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard newHeading.headingAccuracy >= 0 else { return }
        let value = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in
            guard self.updatesTask != nil, self.isAuthorized else { return }
            // A bússola oscila sempre um pouco: ignorar variações abaixo de 3°.
            if let current = self.heading, abs(current - value) < 3 { return }
            self.heading = value
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.refreshAuthorization() }
    }
}

extension CLLocationUpdate {
    var accessDenied: Bool { authorizationDenied || authorizationDeniedGlobally || authorizationRestricted }
}
