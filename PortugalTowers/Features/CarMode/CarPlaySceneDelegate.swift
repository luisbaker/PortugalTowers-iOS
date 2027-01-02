#if PT_CARPLAY
import CarPlay
import MapKit
import SwiftUI

/// Pré-visualização de itinerários para antenas. Apenas na configuração de desenvolvimento
/// de navegação CarPlay. O ciclo de vida do mapa é independente da viagem do iPhone.
@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private weak var controller: CPInterfaceController?
    private let map = CPMapTemplate()
    private let model = CarPlayMapModel()
    private var calculation: Task<Void, Never>?
    private var speedUpdates: Task<Void, Never>?

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didConnect controller: CPInterfaceController, to window: CPWindow) {
        self.controller = controller
        window.rootViewController = UIHostingController(rootView: CarPlayNavigationMap(model: model) { [weak self] in
            guard let self else { return }
            self.calculation?.cancel()
            self.clearRoute()
            self.controller?.popToRootTemplate(animated: false, completion: nil)
        })
        map.leadingNavigationBarButtons = [
            CPBarButton(title: String(localized: "Navegar até à antena")) { [weak self] _ in
                self?.showTowers()
            },
            CPBarButton(image: UIImage(systemName: "speedometer")!) { [weak self] _ in
                self?.showSpeed()
            }
        ]
        controller.setRootTemplate(map, animated: false) { [weak self] success, _ in
            if !success { self?.suspend() }
        }
        model.visible = true
    }

    func sceneDidBecomeActive(_ scene: UIScene) { model.visible = true }
    func sceneDidEnterBackground(_ scene: UIScene) { suspend() }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didDisconnect controller: CPInterfaceController, from window: CPWindow) {
        suspend()
        clearRoute()
        speedUpdates?.cancel()
        speedUpdates = nil
        self.controller = nil
        window.rootViewController = nil
    }

    private func suspend() {
        model.visible = false
        model.gps.stop()
        calculation?.cancel()
        calculation = nil
    }

    private func showTowers() {
        guard let controller, controller.topTemplate === map else { return }
        let choices = model.choices
        let list = CPListTemplate(title: model.network?.rawValue ?? String(localized: "Rede"), sections: [])
        var rows: [CPListItem] = []
        for tower in choices {
            let distance = Formatters.distance(tower.distance)
            let detail = tower.id == model.probableID
                ? String(localized: "Antena provável · \(distance)") : distance
            let row = CPListItem(text: String(localized: "Antena \(tower.id)"), detailText: detail,
                                 image: UIImage(systemName: "antenna.radiowaves.left.and.right"))
            row.handler = { [weak self, weak list] _, complete in
                guard let self, let start = self.model.position else { complete(); return }
                self.calculation?.cancel()
                self.calculation = Task { [weak self, weak list] in
                    defer { complete() }
                    let query = MKDirections.Request()
                    query.source = MKMapItem(location: start, address: nil)
                    query.destination = MKMapItem(location: CLLocation(latitude: tower.site.lat,
                                                                      longitude: tower.site.lon), address: nil)
                    query.transportType = .automobile
                    let response = try? await MKDirections(request: query).calculate()
                    guard let self, !Task.isCancelled, self.model.position != nil,
                          let controller = self.controller, let list, controller.topTemplate === list else { return }
                    guard let route = response?.routes.first else {
                        let cancel = CPAlertAction(title: String(localized: "Fechar"), style: .cancel) { _ in }
                        let alert = CPAlertTemplate(titleVariants: [String(localized: "Não foi possível calcular o itinerário.")],
                                                    actions: [cancel])
                        controller.presentTemplate(alert, animated: true, completion: nil)
                        return
                    }
                    self.model.destination = tower.site
                    self.model.route = route.polyline
                    self.map.trailingNavigationBarButtons = [
                        CPBarButton(title: String(localized: "Fechar")) { [weak self] _ in self?.clearRoute() }
                    ]
                    controller.popToRootTemplate(animated: true, completion: nil)
                }
            }
            rows.append(row)
        }
        if !rows.isEmpty { list.updateSections([CPListSection(items: rows)]) }
        list.emptyViewTitleVariants = [model.emptyMessage]
        controller.pushTemplate(list, animated: true, completion: nil)
    }

    private func clearRoute() {
        model.destination = nil
        model.route = nil
        map.trailingNavigationBarButtons = []
    }

    // Protótipo PT_CARPLAY de desenvolvimento. O mapa fica reservado à navegação.
    // A app instalada sem a autorização de navegação usa o widget e a atividade em direto.
    private func showSpeed() {
        guard let controller, controller.topTemplate === map else { return }
        let list = CPListTemplate(title: String(localized: "Modo carro"), sections: [])
        speedUpdates?.cancel()
        updateSpeed(list)
        controller.pushTemplate(list, animated: true) { [weak self, weak list] success, _ in
            guard success, let self else { return }
            self.speedUpdates = Task { [weak self, weak list] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    guard let self, let list, self.controller?.topTemplate === list else { return }
                    if self.model.visible, self.controller?.presentedTemplate == nil { self.updateSpeed(list) }
                }
            }
        }
    }

    private var stationary: Bool {
        guard let fix = model.position, abs(fix.timestamp.timeIntervalSinceNow) < 15 else { return false }
        return fix.speed >= 0 && fix.speed < 0.5
    }

    private func updateSpeed(_ list: CPListTemplate) {
        guard let trip = CarWidgetTrip.current, let car = CarModeModel.active else {
            if !list.sections.isEmpty { list.updateSections([]) }
            list.emptyViewTitleVariants = [String(localized: "Ativa os testes no iPhone em Modo carro → CarPlay antes de conduzir.")]
            return
        }
        let test = car.speedTest
        let plan = car.carPlan
        let server = SpeedTestServers.chosen(tag: model.settings.speedTestServerHost)
        let info = [car.currentOperator?.rawValue, car.technology.rawValue,
                    car.likelyTower.map { Formatters.distance($0.distance) }].compactMap { $0 }.joined(separator: " · ")
        let reading = car.ownsTest ? test.carPlayReading : nil
        let detail = reading.map {
            "↓\(CarModeFormat.mbps($0.downloadMbps)) ↑\(CarModeFormat.mbps($0.uploadMbps)) Mbps · \(CarModeFormat.mbps($0.pingMs)) ms"
        } ?? server?.label ?? String(localized: "Servidor automático")
        let status = CPListItem(text: info, detailText: detail)
        status.isEnabled = false
        var rows = [status]
        if test.isBusy {
            let id = test.runID
            let stop = CPListItem(text: String(localized: "Parar"), detailText: "\(test.currentTest)/\(test.plan.count)")
            stop.isEnabled = car.ownsTest
            stop.handler = { [weak car] _, complete in
                if CarWidgetTrip.permits(trip), car?.speedTest.runID == id { car?.stopSpeedTest() }
                complete()
            }
            rows.append(stop)
        } else {
            let parked = stationary
            for count in [true, false] {
                let row = CPListItem(text: count ? String(localized: "Número de testes") : String(localized: "Intervalo"),
                                     detailText: count ? "×\(plan.count)" : "\(plan.interval) s")
                row.isEnabled = parked && (count || plan.count > 1)
                row.handler = { [weak self, weak list] _, complete in
                    if let self, let list, self.stationary {
                        CarWidgetTrip.advance(trip, count: count)
                        self.updateSpeed(list)
                    }
                    complete()
                }
                rows.append(row)
            }
            let path = model.radio.dataPath
            let title = path == .wifi ? String(localized: "Estás ligado por Wi-Fi") :
                path == .cellular ? String(localized: "Consome dados móveis") : String(localized: "Sem rede disponível")
            let action = CPListItem(text: String(localized: "Iniciar teste"), detailText: title)
            action.isEnabled = parked && (path == .wifi || path == .cellular)
            action.handler = { [weak self, weak list, weak car] _, complete in
                defer { complete() }
                guard let self, let list, self.controller?.topTemplate === list, self.stationary,
                      CarWidgetTrip.permits(trip), car?.carPlan == plan else { return }
                let confirm = CPAlertAction(title: String(localized: "Confirmar"), style: .default) { [weak self, weak car] _ in
                    guard let self, let car, self.stationary, CarWidgetTrip.permits(trip), car.carPlan == plan,
                          self.model.radio.dataPath == path, path == .wifi || path == .cellular else { return }
                    car.runSpeedTest(SpeedTestPlan(count: plan.count, interval: plan.interval))
                }
                let cancel = CPAlertAction(title: String(localized: "Cancelar"), style: .cancel) { _ in }
                let alert = CPAlertTemplate(titleVariants: ["\(title) · ×\(plan.count) · \(plan.interval) s"],
                                            actions: [cancel, confirm])
                self.controller?.presentTemplate(alert, animated: true, completion: nil)
            }
            rows.append(action)
        }
        let previous = list.sections.flatMap(\.items).compactMap { $0 as? CPListItem }
        if previous.count == rows.count && zip(previous, rows).allSatisfy({
            $0.text == $1.text && $0.detailText == $1.detailText && $0.isEnabled == $1.isEnabled
        }) { return }
        list.updateSections([CPListSection(items: rows)])
    }
}

@Observable
private final class CarPlayMapModel {
    var visible = false
    var destination: Site?
    var route: MKPolyline?
    let gps = LocationService()
    let nearby = NearbySitesModel()
    let radio = AppServices.radio
    let settings = AppServices.settings

    var position: CLLocation? {
        guard visible, !gps.isDenied, let fix = gps.location, fix.horizontalAccuracy >= 0 else { return nil }
        return fix
    }
    private var sim: RadioStatus.SimLine? {
        radio.sims.first(where: \.carriesData) ?? (radio.sims.count == 1 ? radio.sims.first : nil)
    }
    var network: Operator? { sim.flatMap { settings.operatorFor(slot: $0.slot) } }
    private var selection: NearbySitesModel.Selection? {
        guard position != nil, let network else { return nil }
        return NearbySitesModel.selection(in: nearby.sites, for: network, technology: sim?.technology.apiFilter,
                                          catalog: SiteDirectory.shared.info)
    }
    var probableID: Int? { selection?.primary?.id }
    var choices: [NearbySitesModel.Nearby] {
        guard let selection, let primary = selection.primary else { return [] }
        return [primary] + selection.neighbors.prefix(5)
    }
    var towers: [CarPlayTower] {
        let options = choices
        var sites = options.map(\.site)
        if let destination, !sites.contains(where: { $0.id == destination.id }) { sites.append(destination) }
        return sites.map {
            CarPlayTower(id: $0.id, coordinate: $0.coordinate, probable: $0.id == options.first?.id,
                         color: $0.isShared ? Operator.sharedColor : network?.color ?? .gray)
        }
    }
    var emptyMessage: String {
        if gps.isDenied { return String(localized: "Localização desativada") }
        if position == nil { return String(localized: "À espera do GPS…") }
        if network == nil { return String(localized: "Escolhe o operador nas Definições") }
        if nearby.isLoading { return String(localized: "A carregar antenas…") }
        if nearby.error != nil { return String(localized: "Não foi possível obter as antenas") }
        return String(localized: "Sem antenas conhecidas por perto")
    }
}

private struct CarPlayNavigationMap: View {
    let model: CarPlayMapModel
    let accessRevoked: () -> Void

    var body: some View {
        CarPlayTowerMap(position: model.position?.coordinate, towers: model.towers,
                        targetID: model.destination?.id, route: model.route)
            .onChange(of: model.gps.isDenied) { _, denied in
                if denied {
                    model.nearby.clear()
                    accessRevoked()
                }
            }
            .task(id: model.visible) {
                guard model.visible else { return }
                model.radio.refresh()
                model.gps.start()
                await CarModeModel.observeTowerRefresh {
                    for await fix in Observations({ model.position }) {
                        guard !Task.isCancelled, model.visible else { return }
                        await model.nearby.update(for: fix, allowNetwork: CarModeModel.allowsTowerRefresh)
                    }
                }
            }
            .task(id: model.visible ? OperatorDetector.Request(radio: model.radio, settings: model.settings) : nil) {
                guard model.visible else { return }
                await AppServices.operatorDetector.detect(radio: model.radio, settings: model.settings, ifNeeded: true)
            }
    }
}
#endif
