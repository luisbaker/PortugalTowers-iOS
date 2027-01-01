import SwiftUI
import MapKit

/// Superfície opaca com cantos de 12 pt, como na especificação.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Palette.divider, lineWidth: 0.5))
    }
}

struct OperatorBadge: View {
    let op: Operator
    var size: CGFloat = 28

    var body: some View {
        content
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Palette.divider, lineWidth: 0.5))
            .accessibilityLabel(op.rawValue)
    }

    @ViewBuilder
    private var content: some View {
        switch op {
        case .nos:
            // O logótipo da NOS é a palavra inteira: num círculo pequeno fica ilegível.
            // Usa-se só o símbolo (o "O" em sol) sobre branco, com margem.
            Image("logo_operator_nos_symbol")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .padding(size * 0.14)
                .background(Color.white)
        default:
            Image(op.logoName)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .background(Color.white)
        }
    }
}

struct TechBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Palette.surfaceSecondary, in: Capsule())
            .foregroundStyle(Palette.textPrimary)
    }
}

struct SectionLabel: View {
    let text: LocalizedStringResource
    init(_ text: LocalizedStringResource) { self.text = text }

    var body: some View {
        Text(text)
            .textCase(.uppercase)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Palette.textSecondary)
            .tracking(0.5)
    }
}

/// Seta que aponta para um rumo, compensando a orientação do telemóvel.
struct BearingArrow: View {
    let bearing: Double
    let heading: Double?

    var body: some View {
        Image(systemName: "location.north.fill")
            .rotationEffect(.degrees(bearing - (heading ?? 0)))
            .foregroundStyle(heading == nil ? Palette.textSecondary : Palette.accent)
            .animation(.easeOut(duration: 0.2), value: heading)
            .accessibilityHidden(true)
    }
}

// MARK: - Componentes do redesign

/// Morada de uma antena: primeiro a base de dados .pto, senão geocodificação inversa do MapKit.
struct SiteAddress: View {
    let site: Site
    var font: Font = .body.weight(.semibold)
    var lines = 2
    @Environment(SiteDirectory.self) private var directory
    @State private var geocoded: String?

    var body: some View {
        Text(resolved.map(AddressFormatter.tidy) ?? String(localized: "A obter morada…"))
            .font(font)
            .foregroundStyle(resolved == nil ? Palette.textSecondary : Palette.textPrimary)
            .lineLimit(lines)
            .task(id: site.id) {
                guard directory.address(for: site.id) == nil else { return }
                geocoded = await ReverseGeocoder.shared.address(for: site)
            }
    }

    /// A cache partilhada conta: se outra linha já pediu esta antena, o pedido daqui volta vazio.
    private var resolved: String? {
        directory.address(for: site.id) ?? geocoded ?? ReverseGeocoder.shared.addresses[site.id]
    }
}

/// Pastilha com a cor do operador.
struct OperatorChip: View {
    let op: Operator

    var body: some View {
        HStack(spacing: 5) {
            OperatorBadge(op: op, size: 16)
            Text(op.rawValue).font(.caption.weight(.semibold))
        }
        .padding(.leading, 3).padding(.trailing, 8).padding(.vertical, 3)
        .background(op.color.opacity(0.12), in: Capsule())
        .foregroundStyle(Palette.textPrimary)
    }
}

/// Linha "4G · 5G · 800 · 1800 · 2600" com tecnologias e bandas.
struct TechBandLine: View {
    let technologies: [String]
    let bands: [Int]

    var body: some View {
        let techs = technologies.map { $0.uppercased() }
        let parts = techs + bands.map { "\($0) MHz" }
        if !parts.isEmpty {
            Text(parts.joined(separator: " · "))
                .font(.caption.monospacedDigit())
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
        }
    }
}

/// Distância + seta da bússola numa cápsula.
struct DistancePill: View {
    let distance: Double
    let bearing: Double
    let heading: Double?

    var body: some View {
        HStack(spacing: 5) {
            BearingArrow(bearing: bearing, heading: heading).font(.caption)
            Text(Formatters.distance(distance)).font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Palette.surfaceSecondary, in: Capsule())
    }
}

/// Métrica pequena (rótulo por cima, valor grande).
struct MetricTile: View {
    let label: LocalizedStringResource
    let value: String
    var symbol: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.caption2) }
                Text(label).font(.caption)
            }
            .foregroundStyle(Palette.textSecondary)
            Text(value).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(Palette.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A ficha mantém uma só antena mesmo ao explorar outra parte do mapa.
struct SiteMapPreview: View {
    let site: Site
    @State private var position: MapCameraPosition
    @State private var camera: MapCamera
    @State private var expanded = false

    init(site: Site) {
        self.site = site
        let initial = MapCamera(centerCoordinate: site.coordinate, distance: 700)
        _camera = State(initialValue: initial)
        _position = State(initialValue: .camera(initial))
    }

    var body: some View {
        // Manter a altura da linha sem duplicar o mapa e os controlos de acessibilidade.
        ZStack(alignment: .topLeading) {
            if !expanded {
                map(fullScreen: false)
                Button {
                    position = .camera(camera)
                    expanded = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 28, height: 28)
                }
                .buttonBorderShape(.circle)
                .buttonStyle(.glass)
                .accessibilityLabel("Abrir mapa em ecrã inteiro")
                .accessibilityIdentifier("site.map.expand")
                .padding(10)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 220)
        .fullScreenCover(isPresented: $expanded) {
            NavigationStack {
                map(fullScreen: true)
                    .navigationTitle("Antena \(site.id)")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Fechar", systemImage: "xmark") {
                                position = .camera(camera)
                                expanded = false
                            }
                        }
                    }
            }
        }
    }

    private func map(fullScreen: Bool) -> some View {
        Map(position: $position, interactionModes: [.pan, .zoom]) {
            Annotation("", coordinate: site.coordinate) {
                SitePin(site: site, selected: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Antena \(site.id)")
                    .accessibilityIdentifier("site.pin.\(site.id)")
            }
            .annotationTitles(.hidden)
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls { }
        .onMapCameraChange(frequency: .onEnd) { context in
            // Depois de um gesto, a posição pode já não conter a câmara.
            if expanded == fullScreen { camera = context.camera }
        }
        .overlay(alignment: .topTrailing) {
            GlassEffectContainer(spacing: 6) {
                VStack(spacing: 8) {
                    Button { move(to: site.coordinate, distance: 700) } label: {
                        Image(systemName: "scope").frame(width: 28, height: 28)
                    }
                    .accessibilityLabel("Centrar na antena")
                    .accessibilityIdentifier("site.map.center")
                    Button { move(to: camera.centerCoordinate, distance: camera.distance / 2) } label: {
                        Image(systemName: "plus").frame(width: 28, height: 28)
                    }
                    .accessibilityLabel("Aproximar")
                    .accessibilityIdentifier("site.map.in")
                    Button { move(to: camera.centerCoordinate, distance: camera.distance * 2) } label: {
                        Image(systemName: "minus").frame(width: 28, height: 28)
                    }
                    .accessibilityLabel("Afastar")
                    .accessibilityIdentifier("site.map.out")
                }
                .buttonBorderShape(.circle)
                .buttonStyle(.glass)
            }
            .padding(10)
        }
    }

    private func move(to center: CLLocationCoordinate2D, distance: Double) {
        camera = MapCamera(centerCoordinate: center, distance: max(40, min(distance, 40_000_000)))
        withAnimation(.snappy) { position = .camera(camera) }
    }
}
