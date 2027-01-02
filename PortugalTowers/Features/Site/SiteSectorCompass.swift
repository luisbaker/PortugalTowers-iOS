import SwiftUI

/// A escala é a mesma para a direção da torre e para os azimutes dos setores.
private struct SiteCompassRose: View {
    let size: CGFloat
    var rotation: Angle = .zero

    static func radius(_ size: CGFloat) -> CGFloat { size * 0.409 }

    var body: some View {
        let radius = Self.radius(size)
        let center = CGPoint(x: size / 2, y: size / 2)
        ZStack {
            Canvas { context, _ in
                for scale in [1.0, 0.52] {
                    let r = radius * scale
                    let ring = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r,
                                                      width: r * 2, height: r * 2))
                    context.stroke(ring, with: .color(SectorStyle.muted.opacity(0.36)), lineWidth: 1)
                }
                for step in 0..<24 {
                    let major = step.isMultiple(of: 3)
                    let azimuth = Double(step * 15)
                    var mark = Path()
                    mark.move(to: point(center, radius, azimuth))
                    mark.addLine(to: point(center, radius - (major ? 7 : 4), azimuth))
                    context.stroke(mark, with: .color(SectorStyle.muted.opacity(major ? 0.9 : 0.55)),
                                   lineWidth: major ? 1.5 : 1)
                }
            }
            ForEach(0..<4, id: \.self) { i in
                let a = Double(i * 90)
                Text(verbatim: Formatters.compass(a))
                    .font(.system(size: min(13, size * 0.077), weight: .bold, design: .rounded))
                    .foregroundStyle(i == 0 ? SectorStyle.text : SectorStyle.muted)
                    .rotationEffect(.degrees(-rotation.degrees))
                    .position(point(center, size * 0.463, a))
            }
        }
        .frame(width: size, height: size)
        .rotationEffect(rotation)
        .accessibilityHidden(true)
    }
}

private func point(_ center: CGPoint, _ radius: CGFloat, _ azimuth: Double) -> CGPoint {
    let angle = azimuth * .pi / 180
    return CGPoint(x: center.x + radius * sin(angle), y: center.y - radius * cos(angle))
}

/// O iPhone está ao centro. A linha aponta para a torre e os símbolos ficam direitos.
struct SiteDirectionCompass: View {
    let bearing: Double
    let heading: Double?

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let radius = SiteCompassRose.radius(size)
            ZStack {
                CompassRotation(target: CompassAngle(bearing: 0, heading: heading)) { rotation in
                    SiteCompassRose(size: size, rotation: rotation)
                }
                CompassRotation(target: CompassAngle(bearing: bearing, heading: heading)) { rotation in
                    ZStack {
                        Capsule()
                            .frame(width: 2, height: radius * 0.74)
                            .offset(y: -radius * 0.37)
                        Image(systemName: "arrowtriangle.up.fill")
                            .font(.system(size: 10, weight: .bold))
                            .offset(y: -radius + 4)
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .font(.system(size: radius * 0.235, weight: .semibold))
                            .frame(width: radius * 0.42, height: radius * 0.42)
                            .foregroundStyle(SectorStyle.card)
                            .background(Palette.accent, in: Circle())
                            .rotationEffect(.degrees(-rotation.degrees))
                            .offset(y: -radius * 0.70)
                    }
                    .foregroundStyle(Palette.accent)
                    .rotationEffect(rotation)
                }
                Image(systemName: "iphone")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 29, height: 29)
                    .foregroundStyle(Palette.accent)
                    .background(SectorStyle.card, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.accent.opacity(0.35)))
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Os azimutes são geográficos. Rodar o telefone não roda esta rosa dos ventos.
struct SiteSectorCompass: View {
    let stationID: String
    let directions: [Sector]
    let accent: Color
    let currentFace: Int?
    @Binding var selected: Int?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if !typeSize.isAccessibilitySize {
                HStack(spacing: 18) {
                    dial.frame(minWidth: 130, idealWidth: 150, maxWidth: 158)
                    legend.fixedSize(horizontal: true, vertical: true)
                }
            }
            VStack(spacing: 8) {
                dial.frame(width: 158, height: 158)
                legend
            }
        }
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func toggle(_ face: Int) {
        selected = selected == face ? nil : face
    }

    private func emphasis(_ face: Int) -> Double {
        selected == nil || selected == face ? 1 : 0.42
    }

    private func bearing(_ sector: Sector) -> String {
        let angle = sector.azimuth.formatted(.number.precision(.fractionLength(0...1)))
        return "\(angle)° \(Formatters.compass(sector.azimuth))"
    }

    private func confidence(_ sector: Sector) -> String {
        let label = sector.measured ? String(localized: "Medido") : String(localized: "Estimado")
        guard let spread = sector.uncertainty else { return label }
        return "\(label) ±\(spread.formatted(.number.precision(.fractionLength(1))))°"
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(directions) { sector in
                Button {
                    toggle(sector.face)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(verbatim: "S\(sector.face)").foregroundStyle(accent)
                            Text(verbatim: "· \(bearing(sector))")
                        }
                        .font(.subheadline.bold())
                        Text(verbatim: confidence(sector))
                            .font(.caption)
                            .foregroundStyle(SectorStyle.muted)
                        if currentFace == sector.face {
                            Text("Célula atual").font(.caption.bold()).foregroundStyle(accent)
                        }
                    }
                    .monospacedDigit()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(minHeight: 44, alignment: .leading)
                    .background(accent.opacity(selected == sector.face ? 0.16 : 0),
                                in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected == sector.face ? .isSelected : [])
                .accessibilityIdentifier("site.sector.\(stationID).\(sector.face)")
            }
        }
    }

    private var dial: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let center = CGPoint(x: size / 2, y: size / 2)
            let radius = SiteCompassRose.radius(size)
            ZStack {
                SiteCompassRose(size: size)
                Canvas { context, _ in
                    for sector in directions {
                        let a = sector.azimuth
                        let ink = accent.opacity(emphasis(sector.face))
                        if let spread = sector.uncertainty, spread > 0 {
                            var wedge = Path()
                            wedge.move(to: center)
                            wedge.addArc(center: center, radius: radius, startAngle: .degrees(a - 90 - spread),
                                         endAngle: .degrees(a - 90 + spread), clockwise: false)
                            wedge.closeSubpath()
                            context.fill(wedge, with: .color(ink.opacity(selected == sector.face ? 0.34 : 0.16)))
                        }
                        var ray = Path()
                        ray.move(to: center)
                        ray.addLine(to: point(center, radius, a))
                        context.stroke(ray, with: .color(ink),
                                       style: StrokeStyle(lineWidth: selected == sector.face ? 3 : 1.8,
                                                          lineCap: .round, dash: sector.measured ? [] : [4, 4]))
                    }
                }
                .accessibilityHidden(true)
                Button {
                    selected = nil
                } label: {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 29, height: 29)
                        .foregroundStyle(selected == nil ? accent : SectorStyle.background)
                        .background(selected == nil ? SectorStyle.background : accent, in: Circle())
                        .overlay(Circle().strokeBorder(accent.opacity(0.35)))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ver todos")
                .accessibilityIdentifier("site.all.\(stationID)")
                ForEach(directions) { sector in
                    marker(sector, size: min(31, radius * 0.41))
                        .position(point(center, radius * 0.74, sector.azimuth))
                }
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func marker(_ sector: Sector, size: CGFloat) -> some View {
        let focused = selected == sector.face
        return Button {
            toggle(sector.face)
        } label: {
            Text(verbatim: "S\(sector.face)")
                .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
                .foregroundStyle(sector.measured ? SectorStyle.background : accent)
                .frame(width: size, height: size)
                .background(sector.measured ? accent : SectorStyle.card, in: Circle())
                .overlay(Circle().strokeBorder(accent, lineWidth: 1.6))
                .overlay {
                    if focused || currentFace == sector.face {
                        Circle().stroke(SectorStyle.text, lineWidth: 2).padding(-3)
                    }
                }
                .opacity(emphasis(sector.face))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "S\(sector.face), \(bearing(sector)), \(confidence(sector))"))
        .accessibilityAddTraits(focused ? .isSelected : [])
        .accessibilityIdentifier("site.compass.\(stationID).\(sector.face)")
    }
}
