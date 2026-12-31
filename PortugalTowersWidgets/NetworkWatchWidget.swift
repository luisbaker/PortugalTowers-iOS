import ActivityKit
import SwiftUI
import WidgetKit

/// Dynamic Island e ecrã bloqueado de «Mostrar a rede na Dynamic Island». Discreta de propósito:
/// só o operador e a rede; a última troca aparece quando a pessoa toca na ilha.
struct NetworkWatchLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NetworkWatchActivityAttributes.self) { context in
            HStack(spacing: 12) {
                WatchOperatorDisc(attributes: context.attributes, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    WatchTechnology(technology: context.state.technology, large: true)
                    WatchLastChange(state: context.state)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .activityBackgroundTint(Color.black.opacity(0.55))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 10) {
                        WatchOperatorDisc(attributes: context.attributes, size: 32)
                        VStack(alignment: .leading, spacing: 0) {
                            (context.attributes.operatorName.map { Text(verbatim: $0) } ?? Text("Rede"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            WatchTechnology(technology: context.state.technology, large: true)
                        }
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    WatchLastChange(state: context.state)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
            } compactLeading: {
                WatchOperatorDisc(attributes: context.attributes, size: 20)
            } compactTrailing: {
                WatchTechnology(technology: context.state.technology, large: false)
            } minimal: {
                Text(verbatim: WatchTechnology.short(context.state.technology))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(WatchTechnology.color(context.state.technology))
            }
        }
    }
}

/// Disco na cor do operador com a inicial (a extensão não tem os logótipos da app).
private struct WatchOperatorDisc: View {
    let attributes: NetworkWatchActivityAttributes
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(attributes.operatorColorHex.map(Color.init(watchHex:)) ?? .gray)
            .overlay {
                Text(verbatim: String((attributes.operatorName ?? "?").prefix(1)))
                    .font(.system(size: size * 0.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
            .accessibilityLabel(attributes.operatorName.map { Text(verbatim: $0) } ?? Text("Rede"))
    }
}

private struct WatchTechnology: View {
    let technology: String
    let large: Bool

    var body: some View {
        Group {
            if technology == "—" { Text("Sem rede") } else { Text(verbatim: technology) }
        }
        .font(large ? .title2.weight(.heavy) : .caption.weight(.bold))
        .fontDesign(.rounded)
        .foregroundStyle(Self.color(technology))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    static func color(_ technology: String) -> Color {
        switch technology {
        case "5G SA": Color(watchHex: 0x5BE38F)
        case "5G NSA": Color(watchHex: 0x3DD6C6)
        case "4G": Color(watchHex: 0x5AA9FF)
        case "3G", "2G": Color(watchHex: 0xF0A33A)
        case "—": Color(watchHex: 0xFF453A)
        default: .gray
        }
    }

    static func short(_ technology: String) -> String {
        technology.hasPrefix("5G") ? "5G" : technology
    }
}

/// «Última troca: 4G → 5G NSA · há 12 min», ou «Sem trocas de rede».
private struct WatchLastChange: View {
    let state: NetworkWatchActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 4) {
            if let previous = state.previousTechnology, let at = state.changedAt {
                Text("Última troca").foregroundStyle(.secondary)
                Text(verbatim: previous).foregroundStyle(WatchTechnology.color(previous))
                Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                Text(verbatim: state.technology).foregroundStyle(WatchTechnology.color(state.technology))
                Text(at, style: .relative).foregroundStyle(.secondary)
            } else {
                Text("Sem trocas de rede").foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

private extension Color {
    init(watchHex hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
