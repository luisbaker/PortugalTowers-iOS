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
    @ObservationIgnored private var settleHeadingTask: Task<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.headingFilter = 1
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
        stopHeading()
    }

    private func stopHeading() {
        manager.stopUpdatingHeading()
        settleHeadingTask?.cancel()
        settleHeadingTask = nil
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
            stopHeading()
        } else if updatesTask != nil && CLLocationManager.headingAvailable() {
            manager.startUpdatingHeading()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard newHeading.headingAccuracy >= 0 else { return }
        let value = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor [weak self] in
            guard let self, self.updatesTask != nil, self.isAuthorized,
                  let sample = CompassHeading(reading: value, previous: self.heading) else { return }
            self.settleHeadingTask?.cancel()
            self.settleHeadingTask = nil
            if self.heading != sample.displayed { self.heading = sample.displayed }
            guard sample.displayed != sample.target else { return }
            // Só a última amostra de uma sequência pode acertar o rumo em repouso.
            self.settleHeadingTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
                guard !Task.isCancelled, let self, self.updatesTask != nil, self.isAuthorized else { return }
                self.heading = sample.target
                self.settleHeadingTask = nil
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.refreshAuthorization() }
    }
}

extension CLLocationUpdate {
    var accessDenied: Bool { authorizationDenied || authorizationDeniedGlobally || authorizationRestricted }
}
