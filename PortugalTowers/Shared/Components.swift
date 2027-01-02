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

/// A linha mostra o operador efetivo. A marca de seleção segue sempre a escolha manual.
struct SIMOperatorMenu<Label: View>: View {
    enum Context: String { case settings, network }

    let slot: Int
    let context: Context
    @ViewBuilder let label: (Text) -> Label
    @Environment(AppSettings.self) private var settings
    @ScaledMetric private var menuWidth: CGFloat = 280
    @State private var choosing = false

    private func title(_ op: Operator?) -> Text {
        if let op { return Text(verbatim: op.rawValue) }
        if let detected = settings.detectedOperator(slot: slot) {
            return Text("Automático (\(detected.rawValue))")
        }
        return Text("Automático")
    }

    var body: some View {
        Button { choosing = true } label: {
            label(title(settings.manualOperator(slot: slot)))
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("\(context.rawValue).operator.\(slot)")
        .popover(isPresented: $choosing) {
            ViewThatFits(in: .vertical) {
                options.fixedSize(horizontal: false, vertical: true)
                ScrollView { options }
            }
            .frame(width: min(menuWidth, 288))
            .presentationCompactAdaptation(.popover)
        }
    }

    private var options: some View {
        VStack(spacing: 0) {
            option(nil)
            Divider()
            ForEach(Operator.allCases) { op in option(op) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Operador")
        .accessibilityIdentifier("\(context.rawValue).choices")
    }

    private func option(_ op: Operator?) -> some View {
        let selected = settings.manualOperator(slot: slot) == op
        return Button {
            settings.setOperator(op, slot: slot)
            choosing = false
        } label: {
            HStack(spacing: 10) {
                if let op {
                    OperatorBadge(op: op, size: 25).accessibilityHidden(true)
                } else {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .foregroundStyle(.secondary)
                        .frame(width: 25, height: 25)
                }
                title(op).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "checkmark").font(.body.bold()).foregroundStyle(.tint)
                    .opacity(selected ? 1 : 0)
            }
            .padding(.vertical, 6)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title(op))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("\(context.rawValue).choice." + (op.map { String($0.mnc) } ?? "auto"))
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

/// Um único ângulo contínuo para o mostrador e a compensação das legendas.
struct CompassRotation<Content: View>: View {
    let target: CompassAngle
    @ViewBuilder let content: (Angle) -> Content
    @State private var displayed: CompassAngle?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content(.degrees((displayed ?? target).degrees))
            .onChange(of: target, initial: true) { _, next in
                guard let displayed, displayed.hasHeading == next.hasHeading, !reduceMotion else {
                    // A primeira leitura e a perda de sinal mudam o referencial.
                    withTransaction(Transaction(animation: nil)) { self.displayed = next }
                    return
                }
                withAnimation(.linear(duration: 0.11)) {
                    self.displayed = next.continuing(from: displayed)
                }
            }
    }
}

extension View {
    func compassRotation(bearing: Double, heading: Double?) -> some View {
        CompassRotation(target: CompassAngle(bearing: bearing, heading: heading)) { angle in
            self.rotationEffect(angle)
        }
    }
}

/// A Rede e a ficha usam a mesma escala. Só esta vista observa o rumo em tempo real.
struct SiteDirectionReadings<Details: View>: View {
    let bearing: Double
    let distance: Double
    @ViewBuilder let details: () -> Details
    @Environment(LocationService.self) private var location
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let heading = location.heading
        let stacked = typeSize >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 16))
        layout {
            SiteDirectionCompass(bearing: bearing, heading: heading)
                .frame(minWidth: 120, idealWidth: 150, maxWidth: 158)
            VStack(alignment: .leading, spacing: 5) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: Formatters.distance(distance))
                        .font(.system(.title3, design: .rounded, weight: .bold))
                    let direction = Text(Formatters.relativeDirection(bearing: bearing, heading: heading))
                        .font(.subheadline)
                    if stacked {
                        direction
                    } else {
                        // Evita deslocar o mostrador se a nova indicação ocupar duas linhas.
                        direction.lineLimit(2, reservesSpace: true)
                    }
                }
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 3) {
                    GridRow {
                        Text(verbatim: "iPhone")
                        Text(verbatim: Formatters.compassReading(heading))
                            .fontWeight(.semibold)
                    }
                    GridRow {
                        Text("Antena")
                        Text(verbatim: Formatters.compassReading(bearing))
                            .fontWeight(.semibold)
                    }
                    .foregroundStyle(Palette.accent)
                }
                .font(.subheadline)
                .padding(.vertical, 2)
                details()
            }
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: stacked ? .infinity : 210, alignment: .leading)
        }
    }
}

/// Seta que aponta para um rumo, compensando a orientação do telemóvel.
struct BearingArrow: View {
    let bearing: Double
    let heading: Double?

    var body: some View {
        Image(systemName: "location.north.fill")
            .compassRotation(bearing: bearing, heading: heading)
            .foregroundStyle(heading == nil ? Palette.textSecondary : Palette.accent)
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

    var body: some View {
        Text(resolved.map(AddressFormatter.tidy) ?? String(localized: "A obter morada…"))
            .font(font)
            .foregroundStyle(resolved == nil ? Palette.textSecondary : Palette.textPrimary)
            .lineLimit(lines)
            .task(id: site.id) {
                guard directory.address(for: site.id) == nil else { return }
                _ = await ReverseGeocoder.shared.address(for: site)
            }
    }

    /// Uma linha pode passar a representar outra torre antes de a geocodificação terminar.
    private var resolved: String? {
        directory.address(for: site.id) ?? ReverseGeocoder.shared.addresses[site.id]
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
