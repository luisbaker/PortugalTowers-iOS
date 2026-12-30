import ActivityKit
import SwiftUI
import WidgetKit

/// Dynamic Island e ecrã bloqueado do modo carro.
///
/// - Compacta: tecnologia à esquerda; à direita a antena (seta + distância) ou, durante um
///   speedtest, os Mbps ao vivo.
/// - Expandida: operador e tecnologia, a última troca ("5G NSA → 5G SA · há 2 min"), a antena,
///   a velocidade, o tempo em 5G e o speedtest.
/// - Ecrã bloqueado: o mesmo da expandida.
struct CarModeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CarModeActivityAttributes.self) { context in
            LockScreenCarMode(attributes: context.attributes, state: context.state)
                .padding(16)
                .activityBackgroundTint(Color.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        (context.attributes.operatorName.map { Text($0) } ?? Text("Rede"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TechBadge(technology: state.technology, large: true)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TowerPointer(state: state, large: true)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        if let test = state.speedTest {
                            SpeedTestRow(test: test)
                        } else {
                            LastChangeRow(state: state)
                        }
                        StatsRow(state: state)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Text(state.technology)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(TechColor.of(state.technology))
                    .minimumScaleFactor(0.7)
            } compactTrailing: {
                if let test = state.speedTest, test.phase == .download || test.phase == .upload {
                    HStack(spacing: 2) {
                        Image(systemName: test.phase == .upload ? "arrow.up" : "arrow.down")
                        Text(CarModeFormat.mbps(test.liveMbps)).monospacedDigit()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(test.phase == .upload ? TechColor.upload : TechColor.download)
                } else {
                    TowerPointer(state: state, large: false)
                }
            } minimal: {
                Text(CarModeFormat.shortTechnology(state.technology))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(TechColor.of(state.technology))
            }
            .keylineTint(TechColor.of(state.technology))
        }
    }
}

// MARK: - Ecrã bloqueado

private struct LockScreenCarMode: View {
    let attributes: CarModeActivityAttributes
    let state: CarModeActivityAttributes.ContentState

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: "car.fill")
                        (attributes.operatorName.map { Text($0) } ?? Text("Modo carro"))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(attributes.operatorColorHex.map { Color(hex: $0) } ?? .secondary)
                    TechBadge(technology: state.technology, large: true)
                }
                Spacer()
                TowerPointer(state: state, large: true)
            }
            if let test = state.speedTest {
                SpeedTestRow(test: test)
            } else {
                LastChangeRow(state: state)
            }
            StatsRow(state: state)
        }
        .foregroundStyle(.white)
    }
}

// MARK: - Peças

private struct TechBadge: View {
    let technology: String
    let large: Bool

    var body: some View {
        Text(technology)
            .font(large ? .title2.weight(.heavy) : .caption.weight(.bold))
            .fontDesign(.rounded)
            .foregroundStyle(TechColor.of(technology))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

/// Seta para a antena provável e a distância.
private struct TowerPointer: View {
    let state: CarModeActivityAttributes.ContentState
    let large: Bool

    var body: some View {
        if let bearing = state.towerBearing {
            HStack(spacing: large ? 6 : 3) {
                Image(systemName: state.bearingIsRelative ? "location.north.fill" : "location.north.line.fill")
                    .rotationEffect(.degrees(bearing))
                    .font(large ? .title3 : .caption2)
                    .accessibilityLabel(state.bearingIsRelative ? "Direção da antena" : "Direção da antena em relação ao norte")
                VStack(alignment: .trailing, spacing: 0) {
                    Text(CarModeFormat.distance(state.towerDistance))
                        .font(large ? .headline : .caption.weight(.semibold))
                        .monospacedDigit()
                    if large {
                        Text("antena provável").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        } else {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(large ? .title3 : .caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct LastChangeRow: View {
    let state: CarModeActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 6) {
            if let previous = state.previousTechnology, let at = state.lastChangeAt {
                Image(systemName: "arrow.triangle.swap")
                Text(previous).foregroundStyle(TechColor.of(previous))
                Image(systemName: "arrow.right").font(.caption2)
                Text(state.technology).foregroundStyle(TechColor.of(state.technology))
                Spacer(minLength: 4)
                Text(at, style: .relative)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            } else {
                Image(systemName: "checkmark.circle")
                Text("Sem trocas de rede")
                Spacer()
            }
        }
        .font(.subheadline.weight(.medium))
        .lineLimit(1)
    }
}

private struct SpeedTestRow: View {
    let test: CarModeActivityAttributes.SpeedTest

    var body: some View {
        HStack(spacing: 8) {
            if let count = test.count, count > 1, let index = test.test {
                Text(verbatim: "\(index)/\(count)").font(.caption.bold())
            } else {
                Image(systemName: "gauge.with.dots.needle.67percent")
            }
            switch test.phase {
            case .ping:
                Text("A medir a latência…")
                Spacer()
            case .download, .upload, .done:
                value("arrow.down", test.downloadMbps, TechColor.download, active: test.phase == .download)
                value("arrow.up", test.uploadMbps, TechColor.upload, active: test.phase == .upload)
                Spacer(minLength: 2)
                if let ping = test.pingMs {
                    Text(verbatim: "\(Int(ping.rounded())) ms").foregroundStyle(.secondary)
                }
                if let end = test.nextAt {
                    Text(timerInterval: min(.now, end)...end, countsDown: true)
                        .font(.caption.bold()).frame(width: 38)
                }
            case .failed:
                Text(test.interrupted == true ? "Teste interrompido" : "O teste falhou")
                Spacer()
            }
        }
        .font(.subheadline.weight(.semibold))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.65)
    }

    private func value(_ symbol: String, _ mbps: Double?, _ tint: Color, active: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
            Text(CarModeFormat.mbps(mbps))
            Text("Mbps").font(.caption2).foregroundStyle(.secondary)
        }
        .foregroundStyle(tint)
        .opacity(active || mbps != nil ? 1 : 0.5)
    }
}

private struct StatsRow: View {
    let state: CarModeActivityAttributes.ContentState

    var body: some View {
        HStack {
            Label("\(state.changeCount) trocas", systemImage: "arrow.triangle.swap")
            Spacer()
            Label("5G \(state.share5G.formatted(.percent.precision(.fractionLength(0))))", systemImage: "chart.pie.fill")
            Spacer()
            Label(state.speedKmh.map { "\($0) km/h" } ?? "— km/h", systemImage: "speedometer")
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .labelStyle(.titleAndIcon)
        .lineLimit(1)
    }
}

// MARK: - Cores (a extensão não tem a Palette da app)

private enum TechColor {
    static let download = Color(hex: 0x4FC3F7)
    static let upload = Color(hex: 0x9D90FF)

    static func of(_ technology: String) -> Color {
        switch technology {
        case "5G SA": Color(hex: 0x5BE38F)
        case "5G NSA": Color(hex: 0x3DD6C6)
        case "4G": Color(hex: 0x5AA9FF)
        case "3G", "2G": Color(hex: 0xF0A33A)
        default: .gray
        }
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
