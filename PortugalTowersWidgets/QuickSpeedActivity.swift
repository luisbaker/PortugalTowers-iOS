import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct SpeedActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: QuickSpeedAttributes.self) { context in
            ActivityPresentation {
                if context.isStale {
                    Label("Teste sem atualização", systemImage: "clock.badge.exclamationmark")
                        .font(.subheadline.weight(.semibold))
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            symbol.font(.subheadline)
                            Text(verbatim: context.state.title).font(.headline.bold())
                        }
                        Text(verbatim: context.state.subtitle)
                            .font(.subheadline.weight(.semibold))
                    }
                }
            } standard: {
                HStack(spacing: 12) {
                    symbol.font(.title)
                    readings(context)
                    stop(context)
                }
                .padding()
                .activitySystemActionForegroundColor(.orange)
            }
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { symbol.font(.title2) }
                DynamicIslandExpandedRegion(.trailing) { stop(context) }
                DynamicIslandExpandedRegion(.bottom) {
                    readings(context).padding(.horizontal, 8)
                }
            } compactLeading: {
                symbol
            } compactTrailing: {
                if context.isStale {
                    Image(systemName: "clock.badge.exclamationmark")
                } else {
                    Text(context.state.fraction, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit().font(.caption.bold())
                }
            } minimal: {
                symbol
            }
            .keylineTint(.orange)
        }
        .supplementalActivityFamilies([.small])
    }

    private var symbol: some View {
        Image(systemName: "gauge.with.dots.needle.67percent")
            .foregroundStyle(.orange).accessibilityLabel("Portugal Towers")
    }

    private func readings(_ context: ActivityViewContext<QuickSpeedAttributes>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            (context.isStale ? Text("Teste sem atualização") : Text(context.state.title))
                .font(.headline)
            (context.isStale ? Text("Confirma o resultado no widget.") : Text(context.state.subtitle))
                .font(.subheadline).foregroundStyle(.secondary)
            if !context.isStale && !context.state.finished {
                ProgressView(value: context.state.fraction).tint(.orange)
            }
        }
        .monospacedDigit().lineLimit(2).minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func stop(_ context: ActivityViewContext<QuickSpeedAttributes>) -> some View {
        if !context.state.finished {
            Button(intent: StopQuickSpeedIntent(token: context.attributes.token)) {
                Image(systemName: context.isStale ? "xmark" : "stop.fill")
                    .frame(width: 26, height: 32)
            }
            .accessibilityLabel(context.isStale ? "Fechar atividade" : "Parar teste")
            .buttonStyle(.bordered).buttonBorderShape(.circle).tint(.orange)
        }
    }
}
