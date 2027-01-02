import Foundation
import MapKit

/// Coordenadas do ecrã, em pontos. Nenhum deslocamento das etiquetas altera a geometria medida.
nonisolated struct CellLabelLayout {
    /// Uma base comum para todas as células da estação, independente do arrasto
    /// e do zoom. Permite converter a âncora escolhida uma só vez em coordenadas.
    struct Reference {
        let size: CGSize
        let rect: MKMapRect

        private var scale: Double {
            min(size.width / rect.width, size.height / rect.height)
        }

        func project(_ coordinate: CLLocationCoordinate2D) -> CGPoint {
            let point = MKMapPoint(coordinate)
            return CGPoint(x: size.width / 2 + (point.x - rect.midX) * scale,
                           y: size.height / 2 + (point.y - rect.midY) * scale)
        }

        func coordinate(_ point: CGPoint) -> CLLocationCoordinate2D {
            MKMapPoint(x: rect.midX + (point.x - size.width / 2) / scale,
                       y: rect.midY + (point.y - size.height / 2) / scale).coordinate
        }
    }

    struct Placement {
        let anchor: CGPoint
        let box: CGRect
        var center: CGPoint { CGPoint(x: box.midX, y: box.midY) }
        var needsLine: Bool { !box.insetBy(dx: 2, dy: 6).contains(anchor) }

        func translated(to location: CGPoint) -> Placement {
            Placement(anchor: location, box: box.offsetBy(dx: location.x - anchor.x, dy: location.y - anchor.y))
        }
    }

    private let bounds: CGRect
    private let tower: CGPoint?
    private var occupied: [CGRect]

    init(size: CGSize, tower: CGPoint?, endpoint: CGPoint?) {
        self.tower = tower
        // Reservar as barras de seleção, os botões de zoom, o pino e a distância.
        bounds = CGRect(x: 6, y: 58, width: max(0, size.width - 12), height: max(0, size.height - 122))
        occupied = [CGRect(x: size.width - 65, y: 0, width: 65, height: 190)]
        if let tower {
            occupied.append(CGRect(x: tower.x - 26, y: tower.y - 26, width: 52, height: 52))
        }
        if let endpoint {
            occupied.append(CGRect(x: endpoint.x - 52, y: endpoint.y - 40, width: 104, height: 44))
        }
    }

    mutating func place(ring: [CGPoint], digits: Int) -> Placement? {
        let width = max(44, 18 + CGFloat(digits) * 8)
        let height: CGFloat = 40
        guard bounds.width >= width, bounds.height >= height,
              ring.count >= 3, ring.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }

        func box(at point: CGPoint) -> CGRect {
            CGRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height)
        }
        let points = interiorPoints(ring)
        guard let anchor = points.first else { return nil }

        // Tentar diferentes pontos dentro da própria célula antes de desenhar uma chamada.
        for point in points {
            let frame = box(at: point)
            if available(frame) {
                occupied.append(frame)
                return Placement(anchor: point, box: frame)
            }
        }

        // Nos setores estreitos ou coincidentes, procurar o lugar livre mais próximo
        // na direção da célula, evitando que a linha atravesse o centro da torre.
        let angle = tower.map { atan2(anchor.y - $0.y, anchor.x - $0.x) } ?? 0
        for radius in stride(from: 24.0, through: 152, by: 16) {
            for step in 0..<24 {
                let offset = Double((step + 1) / 2) * (step.isMultiple(of: 2) ? -1 : 1)
                let direction = angle + offset * .pi / 12
                let frame = box(at: CGPoint(x: anchor.x + radius * cos(direction),
                                            y: anchor.y + radius * sin(direction)))
                if available(frame) {
                    occupied.append(frame)
                    return Placement(anchor: anchor, box: frame)
                }
            }
        }
        // Sem espaço, a célula continua disponível na lista e ao ampliar o mapa.
        return nil
    }

    /// Se o mapa comprimir dois números, ocultar o de menor prioridade sem
    /// redistribuir os vizinhos. Toda a lista permanece acessível no seletor.
    mutating func reserve(_ placement: Placement) -> Bool {
        let frame = placement.box.insetBy(dx: 2, dy: 5)
        guard available(frame) else { return false }
        occupied.append(frame)
        return true
    }

    private func available(_ frame: CGRect) -> Bool {
        bounds.contains(frame) && !occupied.contains { $0.intersects(frame) }
    }

    /// Intersetar linhas horizontais com a parte visível do anel. Os pontos ficam
    /// no interior mesmo num polígono côncavo, ao contrário da média dos vértices.
    private func interiorPoints(_ ring: [CGPoint]) -> [CGPoint] {
        let top = max(bounds.minY, ring.map(\.y).min()!)
        let bottom = min(bounds.maxY, ring.map(\.y).max()!)
        guard bottom > top else { return [] }
        var candidates: [(point: CGPoint, score: CGFloat)] = []
        for i in 0..<9 {
            let y = top + (bottom - top) * (CGFloat(i) + 0.5) / 9
            var crossings: [CGFloat] = []
            var previous = ring[ring.count - 1]
            for next in ring {
                if (previous.y > y) != (next.y > y) {
                    crossings.append(previous.x + (next.x - previous.x) * (y - previous.y) / (next.y - previous.y))
                }
                previous = next
            }
            crossings.sort()
            for index in stride(from: 1, to: crossings.count, by: 2) {
                let left = max(bounds.minX, crossings[index - 1])
                let right = min(bounds.maxX, crossings[index])
                guard right > left else { continue }
                for fraction: CGFloat in [0.5, 0.25, 0.75, 0.1, 0.9] {
                    let x = left + (right - left) * fraction
                    let margin = min(x - left, right - x, y - top, bottom - y)
                    let separation = tower.map { min(52, hypot(x - $0.x, y - $0.y)) } ?? 0
                    let score = margin + separation * 0.4 - abs(y - (bottom + top) / 2) * 0.18
                    candidates.append((CGPoint(x: x, y: y), score))
                }
            }
        }
        return candidates.sorted { $0.score > $1.score }.map(\.point)
    }
}
