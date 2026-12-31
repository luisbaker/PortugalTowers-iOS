#if os(macOS) || PT_CARPLAY
import MapKit
import SwiftUI

struct CarPlayTower: Identifiable {
    let id: Int
    let coordinate: CLLocationCoordinate2D
    let probable: Bool
    let color: Color
}

/// Só a cartografia. Os controlos e as instruções de navegação pertencem ao CPMapTemplate.
struct CarPlayTowerMap: View {
    let position: CLLocationCoordinate2D?
    let towers: [CarPlayTower]
    let targetID: Int?
    let route: MKPolyline?

    @State private var camera: MapCameraPosition = .automatic
    @State private var lastFrame: Focus?

    var body: some View {
        let sites = towers.filter { CLLocationCoordinate2DIsValid($0.coordinate) }
        let here = position.flatMap { CLLocationCoordinate2DIsValid($0) ? $0 : nil }
        let target = sites.first { $0.id == targetID }
        let probable = sites.first { $0.probable }
        let reference = probable?.coordinate ?? (here == nil ? sites.first?.coordinate : nil)
        let focus = Focus(position: here.map { Point($0) }, targetID: targetID,
                          destination: target.map { Point($0.coordinate) }, reference: reference.map { Point($0) },
                          hasSites: !sites.isEmpty, route: route.flatMap { $0.pointCount > 1 ? $0 : nil })

        Map(position: $camera, interactionModes: []) {
            if let route, route.pointCount > 1 {
                MapPolyline(route)
                    .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                MapPolyline(route)
                    .stroke(Color(red: 0.02, green: 0.37, blue: 0.96),
                            style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }
            ForEach(sites) { site in
                let destination = site.id == targetID
                Annotation("", coordinate: site.coordinate, anchor: destination ? .bottom : .center) {
                    TowerMarker(tower: site, destination: destination)
                }
                .annotationTitles(.hidden)
            }
            if let here {
                Annotation("", coordinate: here) {
                    Circle()
                        .fill(Color.blue)
                        .frame(width: 19, height: 19)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                        .background(Circle().fill(.blue.opacity(0.18)).padding(-9))
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControls { }
        .ignoresSafeArea()
        .onChange(of: focus, initial: true) { _, next in
            if let lastFrame, !next.needsUpdate(from: lastFrame) { return }
            let frame = next.cameraPosition(sites: sites)
            if lastFrame == nil {
                camera = frame
            } else {
                withAnimation(.easeInOut(duration: 0.6)) { camera = frame }
            }
            lastFrame = next
        }
    }

    private struct Point: Equatable {
        let mapPoint: MKMapPoint
        init(_ coordinate: CLLocationCoordinate2D) { mapPoint = MKMapPoint(coordinate) }
        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.mapPoint.x == rhs.mapPoint.x && lhs.mapPoint.y == rhs.mapPoint.y
        }
    }

    private struct Focus: Equatable {
        let position: Point?
        let targetID: Int?
        let destination: Point?
        let reference: Point?
        let hasSites: Bool
        let route: MKPolyline?

        func needsUpdate(from previous: Focus) -> Bool {
            guard targetID == previous.targetID, destination == previous.destination,
                  route === previous.route, hasSites == previous.hasSites else { return true }
            if destination == nil && route == nil && reference != previous.reference { return true }
            guard let position, let origin = previous.position else { return position != previous.position }
            // Acumula o movimento desde o último enquadramento, em vez de comparar leituras consecutivas.
            return position.mapPoint.distance(to: origin.mapPoint) >= 60
        }

        func cameraPosition(sites: [CarPlayTower]) -> MapCameraPosition {
            guard let center = position ?? destination ?? reference ?? route.map({ Point($0.coordinate) }) else {
                return .automatic
            }
            let origin = center.mapPoint
            let scale = MKMapPointsPerMeterAtLatitude(origin.coordinate.latitude)
            var bounds = MKMapRect(origin: origin, size: MKMapSize(width: 1, height: 1))
            func include(_ point: MKMapPoint) {
                bounds = bounds.union(MKMapRect(origin: point, size: MKMapSize(width: 1, height: 1)))
            }
            if let destination { include(destination.mapPoint) }
            if let route {
                bounds = bounds.union(route.boundingMapRect)
            } else if destination == nil {
                if let reference { include(reference.mapPoint) }
                // Sem itinerário, as antenas distantes não devem afastar o mapa da zona do carro.
                for site in sites {
                    let point = MKMapPoint(site.coordinate)
                    if position == nil || point.distance(to: origin) <= 650 { include(point) }
                }
            }
            let width = max(850 * scale, bounds.width * 1.4)
            let height = max(650 * scale, bounds.height * 1.6)
            return .rect(MKMapRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2,
                                   width: width, height: height))
        }
    }

    private struct TowerMarker: View {
        let tower: CarPlayTower
        let destination: Bool

        var body: some View {
            let prominent = tower.probable || destination
            VStack(spacing: -3) {
                HStack(spacing: 4) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: prominent ? 17 : 14, weight: .bold))
                        .foregroundStyle(Color(white: 0.14))
                        .frame(width: prominent ? 31 : 26, height: prominent ? 31 : 26)
                        .background(.white, in: Circle())
                        .overlay(Circle().strokeBorder(tower.color, lineWidth: 3))
                    if prominent {
                        Text(verbatim: String(tower.id))
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.trailing, 7)
                    }
                }
                .padding(prominent ? 3 : 1)
                .background(prominent ? Color(white: 0.10) : .white, in: Capsule())
                .overlay(Capsule().strokeBorder(tower.probable ? .green : .white, lineWidth: tower.probable ? 3 : 1))
                if destination {
                    Image(systemName: "mappin")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.red)
                        .shadow(color: .white, radius: 1)
                }
            }
            .fixedSize()
            .shadow(color: .black.opacity(0.32), radius: prominent ? 4 : 2, y: 2)
        }
    }
}
#endif
