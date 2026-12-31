import AppIntents
import SwiftUI
import WidgetKit

struct TowersEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    var tests = 3
    var interval = 5

    func speedTimeline() -> Timeline<TowersEntry> {
        var entries = [self]
        // Se o processo for interrompido, o widget deixa de apresentar a fase como atual.
        // Em pausas longas, reler a validade renovada pelo motor assim que o iOS permitir.
        if let end = snapshot.run?.expires ?? snapshot.confirmation?.expires, end > date {
            entries.append(TowersEntry(date: end, snapshot: snapshot, tests: tests, interval: interval))
            return Timeline(entries: entries, policy: .after(end))
        }
        return Timeline(entries: entries, policy: .after(date.addingTimeInterval(30 * 60)))
    }
}

struct TowersProvider: TimelineProvider {
    var forSpeed = false
    func placeholder(in context: Context) -> TowersEntry { example }
    func getSnapshot(in context: Context, completion: @escaping (TowersEntry) -> Void) {
        completion(context.isPreview ? example : TowersEntry(date: .now, snapshot: .read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<TowersEntry>) -> Void) {
        let entry = TowersEntry(date: .now, snapshot: .read())
        // A app envia um pedido de atualização sempre que grava um novo resultado.
        completion(forSpeed ? entry.speedTimeline() : Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(1800))))
    }

    /// Apenas na galeria do sistema. Nunca substitui uma medição em falta.
    var example: TowersEntry {
        let time = Date.now.addingTimeInterval(-240)
        return TowersEntry(date: .now, snapshot: .init(
            speed: .init(date: time, download: 124.3, upload: 37.6, ping: 23, network: "5G"),
            total: 11186, totalDate: time, mapped: 6646, mappedDate: time,
            nearby: .init(date: time, network: "NOS", close: 4, area: 17, nearestMeters: 325, towers: [
                .init(id: 1204, meters: 325, shared: true),
                .init(id: 3727, meters: 510, shared: false),
                .init(id: 4289, meters: 660, shared: true),
                .init(id: 6830, meters: 985, shared: false),
                .init(id: 1123, meters: 1250, shared: true)
            ])))
    }
}

struct SpeedWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetSnapshot.Kind.speed.rawValue, intent: SeriesConfiguration.self,
                               provider: SpeedProvider()) { entry in
            SpeedWidgetView(data: entry.snapshot, date: entry.date, tests: entry.tests, interval: entry.interval)
                .widgetURL(URL(string: "portugaltowers://speedtest"))
        }
        .configurationDisplayName("Velocidade")
        .description("Inicia um teste ou uma série sem abrir a app. Edita o widget para indicar de 1 a 999 testes e o intervalo.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct QuickSpeedWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.Kind.speed.rawValue, provider: TowersProvider(forSpeed: true)) { entry in
            SpeedWidgetView(data: entry.snapshot, date: entry.date, tests: 2, interval: 0)
                .widgetURL(URL(string: "portugaltowers://speedtest"))
        }
        .configurationDisplayName("Velocidade")
        .description("Faz um teste rápido ou dois seguidos na rede ativa. Pode consumir dados móveis.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TowersWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.Kind.towers.rawValue, provider: TowersProvider()) { entry in
            NationalWidgetView(data: entry.snapshot)
                .widgetURL(URL(string: "portugaltowers://towers"))
        }
        .configurationDisplayName("Antenas em Portugal")
        .description("Total de torres e quantas têm células mapeadas na base da comunidade.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct NearbyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.Kind.nearby.rawValue, provider: TowersProvider()) { entry in
            NearbyWidgetView(data: entry.snapshot, date: entry.date)
                .widgetURL(URL(string: "portugaltowers://nearby"))
        }
        .configurationDisplayName("Antenas próximas")
        .description("Atualiza pelo GPS e vê quantas torres do teu operador há até 1 e 4 km. O tamanho grande mostra as cinco mais próximas.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// O CarPlay e o modo Em espera podem mostrar o widget pequeno sem o fundo da app.
// Usar o contexto visual fornecido pelo sistema, nunca para autorizar uma ação.
private extension EnvironmentValues {
    var widgetOnDashboard: Bool {
        widgetFamily == .systemSmall && !showsWidgetContainerBackground && widgetRenderingMode == .fullColor
    }
}

private enum WidgetColors {
    static let action = Color(uiColor: .init { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1.0, green: 0.65, blue: 0.38, alpha: 1)
            : UIColor(red: 0.64, green: 0.21, blue: 0.07, alpha: 1)
    })
    static let primaryButton = Color(red: 0.72, green: 0.26, blue: 0.12)
}

private struct WidgetSurface: View {
    @Environment(\.colorScheme) var scheme
    var body: some View {
        LinearGradient(colors: scheme == .dark
                       ? [Color(red: 0.13, green: 0.14, blue: 0.18), Color(red: 0.06, green: 0.065, blue: 0.09)]
                       : [Color.white, Color(red: 0.97, green: 0.96, blue: 0.94)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

private struct WidgetTitle: View {
    let symbol: String
    let text: LocalizedStringKey
    var trailing: String? = nil
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).foregroundStyle(WidgetColors.action).widgetAccentable()
            Text(text)
            Spacer(minLength: 0)
            if let trailing {
                Text(trailing).foregroundStyle(.secondary)
            }
        }
        .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
    }
}

private struct ReadingTime: View {
    let date: Date
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "clock")
            Text(date, style: .relative)
        }
        .font(.caption2.weight(.medium)).foregroundStyle(.secondary)
        .lineLimit(1).minimumScaleFactor(0.8)
        .accessibilityLabel("Atualizado \(date.formatted(date: .abbreviated, time: .shortened))")
    }
}

private struct NoData: View {
    var message: LocalizedStringKey
    var body: some View {
        Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(3).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SpeedWidgetView: View {
    let data: WidgetSnapshot
    var date: Date = .now
    var tests = 3
    var interval = 5
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetOnDashboard) private var dashboard
    // O CarPlay também pode manter o fundo do widget. Durante a autorização, todos os
    // widgets pequenos do mesmo iPhone controlam a mesma viagem.
    private var trip: String? { small ? data.carTrip : nil }
    private var canConfigure: Bool {
        trip != nil && data.carPlan != nil && (data.run?.expires ?? .distantPast) <= date
            && (data.confirmation?.expires ?? .distantPast) <= date
    }
    private var buttonColor: Color { dashboard ? .blue : WidgetColors.primaryButton }
    private var small: Bool { family == .systemSmall }
    private var note: String? {
        if let run = data.run, run.expires <= date { return String(localized: "Sem atualização do teste") }
        return data.speedMessage
    }

    private var showingResult: Bool {
        data.speed != nil && (data.run?.expires ?? .distantPast) <= date
            && (data.confirmation?.expires ?? .distantPast) <= date
    }

    var body: some View {
        VStack(alignment: .leading, spacing: small ? 1 : 3) {
            if canConfigure, let trip, let plan = data.carPlan {
                carControls(trip, plan: plan)
            } else {
                standardControls
            }
        }
        .containerBackground(for: .widget) { WidgetSurface() }
    }

    @ViewBuilder private func carControls(_ trip: String, plan: WidgetSnapshot.CarPlan) -> some View {
        if let note {
            status(note)
        } else if let result = data.speed {
            let down = result.download.formatted(.number.precision(.fractionLength(0)).grouping(.never))
            let up = result.upload.formatted(.number.precision(.fractionLength(0)).grouping(.never))
            Text("Último teste").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
            Text(verbatim: "↓\(down) ↑\(up) Mbps · \(Int(result.ping.rounded())) ms")
                .font(.subheadline.monospacedDigit().bold()).lineLimit(1).minimumScaleFactor(0.65)
                .privacySensitive()
        } else {
            Label("Modo carro", systemImage: "steeringwheel").font(.subheadline.bold())
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        Spacer(minLength: 0)
        HStack(spacing: 5) {
            Button(intent: AdjustCarSpeedIntent(trip: trip, changeCount: true)) {
                Text(verbatim: "×\(plan.count)").frame(maxWidth: .infinity, minHeight: 28)
            }
            .accessibilityLabel("Testes").accessibilityValue(Text(verbatim: "\(plan.count)"))
            Button(intent: AdjustCarSpeedIntent(trip: trip, changeCount: false)) {
                HStack(spacing: 2) {
                    Image(systemName: "timer")
                    let pause = Duration.seconds(plan.pause).formatted(.units(allowed: [.minutes, .seconds], width: .narrow))
                    Text(verbatim: plan.count == 1 ? "–" : pause)
                }.frame(maxWidth: .infinity, minHeight: 28)
            }
            .disabled(plan.count == 1)
            .accessibilityLabel("Intervalo")
            .accessibilityValue(Text(verbatim: "\(plan.interval) s"))
        }
        .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.68)
        .buttonStyle(.bordered).controlSize(.small)
        Spacer(minLength: 0)
        testButton(plan.count, interval: plan.interval) {
            Label("Iniciar", systemImage: "play.fill").font(.subheadline.bold())
                .frame(maxWidth: .infinity, minHeight: 28).lineLimit(1).minimumScaleFactor(0.75)
        }
        .buttonStyle(.borderedProminent).tint(buttonColor).controlSize(.small)
    }

    @ViewBuilder private var standardControls: some View {
        Group {
            if dashboard, showingResult, let test = data.speed {
                if let note { status(note) }
                else {
                    HStack(spacing: 4) {
                        Text("Último teste").fontWeight(.semibold)
                        Spacer(minLength: 0)
                        Text(test.date, style: .relative).foregroundStyle(.secondary)
                    }
                    .lineLimit(1).minimumScaleFactor(0.75).font(.caption)
                }
            } else {
                WidgetTitle(symbol: "gauge.with.dots.needle.67percent", text: showingResult ? "Último teste" : "Velocidade",
                            trailing: small || !showingResult ? nil : data.speed?.network)
            }
            Spacer(minLength: 0)
            if let run = data.run, run.expires > date {
                Text(run.label).font(dashboard ? .title3.bold() : .headline).lineLimit(1).minimumScaleFactor(0.7)
                Text("Teste \(run.test) de \(run.count)").font(dashboard ? .subheadline : .caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if #available(iOS 27, *) {
                    Button(intent: StopSpeedTestIntent(token: run.token)) { stopLabel }
                        .buttonStyle(.borderedProminent).tint(.red).controlSize(dashboard ? .regular : .small)
                } else {
                    Button(intent: StopQuickSpeedIntent(token: run.token)) { stopLabel }
                        .buttonStyle(.borderedProminent).tint(.red).controlSize(dashboard ? .regular : .small)
                }
            } else if let ask = data.confirmation, ask.expires > date {
                let pause = Duration.seconds(ask.interval).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))
                (ask.count == 1 ? Text("Teste em Wi-Fi")
                    : ask.interval == 0 ? Text("\(ask.count) testes · sem pausa") : Text("\(ask.count) testes · pausa \(pause)"))
                    .font(.subheadline.bold()).lineLimit(2).minimumScaleFactor(0.75)
                Text(ask.wifi ? "Wi-Fi · Só no iPhone" : "Consome dados móveis")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                HStack(spacing: 5) {
                    Group {
                        if #available(iOS 27, *) {
                            Button(intent: StopSpeedTestIntent(token: ask.token)) { cancelLabel }
                        } else {
                            Button(intent: StopQuickSpeedIntent(token: ask.token)) { cancelLabel }
                        }
                    }.accessibilityLabel("Cancelar").buttonStyle(.bordered)
                    testButton(ask.count, interval: ask.interval, approval: ask.token) {
                        Text("Confirmar").font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: dashboard ? .infinity : nil, minHeight: dashboard ? 26 : nil)
                    }.buttonStyle(.borderedProminent).tint(buttonColor)
                }.controlSize(dashboard ? .regular : .small)
            } else {
                if let test = data.speed {
                    if small {
                        VStack(alignment: .leading, spacing: 0) { metrics(test) }.privacySensitive()
                    } else {
                        HStack(spacing: 10) { metrics(test) }.privacySensitive()
                    }
                } else if note == nil {
                    NoData(message: "Mede a velocidade da rede ativa.")
                }
                Spacer(minLength: 0)
                if small && !(dashboard && showingResult) {
                    if let note { status(note) }
                    else if let test = data.speed { ReadingTime(date: test.date) }
                }
                HStack(spacing: 5) {
                    if !small {
                        VStack(alignment: .leading, spacing: 0) {
                            if let note { status(note) }
                            if let test = data.speed { ReadingTime(date: test.date) }
                        }
                        Spacer(minLength: 0)
                    }
                    testButton(1, interval: 0) { singleLabel }
                        .buttonStyle(.borderedProminent).tint(buttonColor)
                    if tests > 1 {
                        testButton(tests, interval: interval) { seriesLabel }
                            .buttonStyle(.bordered).tint(dashboard ? .primary : WidgetColors.action)
                    }
                }
                .controlSize(dashboard ? .regular : .small)
            }
        }
    }

    @ViewBuilder private func testButton<Content: View>(_ count: Int, interval: Int, approval: String = "",
                                                        @ViewBuilder label: () -> Content) -> some View {
        if let trip = approval.isEmpty ? trip : data.confirmation?.trip {
            Button(intent: CarSpeedIntent(trip: trip, count: count, interval: interval, approval: approval), label: label)
        } else if #available(iOS 27, *) {
            Button(intent: StartSpeedTestIntent(count: count, interval: interval, approval: approval), label: label)
        } else {
            Button(intent: QuickSpeedIntent(count: count, interval: interval, approval: approval), label: label)
        }
    }

    private var cancelLabel: some View {
        Image(systemName: "xmark").font(dashboard ? .body.bold() : .caption.bold())
            .frame(minHeight: dashboard ? 26 : nil)
    }

    private func status(_ text: String) -> some View {
        Text(text).font(.caption2.weight(.semibold)).lineLimit(small ? 1 : 2).minimumScaleFactor(0.65)
    }

    private var stopLabel: some View {
        Label("Parar", systemImage: "stop.fill").font(dashboard ? .body.bold() : .caption.bold())
            .frame(maxWidth: dashboard ? .infinity : nil, minHeight: dashboard ? 26 : nil)
    }

    private var singleLabel: some View {
        HStack(spacing: 4) {
            Image(systemName: "play.fill")
            if !small || tests == 1 { Text("Iniciar") }
        }.font(dashboard ? .body.bold() : .caption.bold())
            .frame(maxWidth: dashboard ? .infinity : nil, minHeight: dashboard ? 26 : nil)
            .accessibilityLabel("Iniciar teste na rede ativa")
    }

    private var seriesLabel: some View {
        HStack(spacing: 3) {
            Image(systemName: "repeat")
            (small ? Text(verbatim: "×\(tests)") : Text("Série ×\(tests)"))
        }
        .font(dashboard ? .subheadline.bold() : .caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: dashboard ? .infinity : nil, minHeight: dashboard ? 26 : nil)
        .accessibilityLabel("Série de \(tests) testes, intervalo de \(interval) segundos")
    }

    @ViewBuilder private func metrics(_ result: WidgetSnapshot.Result) -> some View {
        metric("arrow.down", "Download", result.download, color: WidgetColors.action)
        metric("arrow.up", "Upload", result.upload, color: .indigo)
        metric("timer", "Ping", result.ping, color: .secondary, ping: true)
    }

    private func metric(_ symbol: String, _ title: LocalizedStringKey, _ value: Double, color: Color, ping: Bool = false) -> some View {
        let unit = ping ? "ms" : "Mbps"
        let number = value.formatted(.number.precision(.fractionLength(ping || value >= 100 ? 0 : 1)).grouping(.never))
        return Group {
            if small {
                HStack(spacing: 4) {
                    Image(systemName: symbol).foregroundStyle(dashboard ? .primary : color).frame(width: 14)
                    Text(number).font(.system(dashboard ? .headline : .subheadline, design: .rounded, weight: .bold)).monospacedDigit()
                    if dashboard { Spacer(minLength: 0) }
                    Text(unit).font(dashboard ? .caption.bold() : .caption2).foregroundStyle(.secondary)
                }.font(.caption.weight(.bold))
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 3) {
                        Image(systemName: symbol).foregroundStyle(color)
                        Text(title)
                    }.font(.caption.weight(.semibold))
                    Text(number).font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
                    Text(unit).font(.caption2).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: "\(number) \(unit)"))
    }
}

struct NationalWidgetView: View {
    let data: WidgetSnapshot
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetOnDashboard) private var dashboard
    private var small: Bool { family == .systemSmall }
    var body: some View {
        VStack(alignment: .leading, spacing: small ? 1 : 4) {
            HStack(spacing: 2) {
                WidgetTitle(symbol: "antenna.radiowaves.left.and.right", text: small ? "Portugal" : "Antenas em Portugal")
                Button(intent: RefreshNationalIntent()) { refreshLabel(small: small, dashboard: dashboard) }
                    .accessibilityLabel("Atualizar antenas em Portugal")
                    .buttonStyle(.bordered).controlSize(dashboard ? .regular : .small)
                    .tint(dashboard ? .primary : WidgetColors.action)
            }
            Spacer(minLength: 0)
            if data.total != nil || data.mapped != nil {
                if small {
                    towerNumber(data.total, title: "Antenas", compact: !dashboard)
                    Text("\(count(data.mapped)) mapeadas")
                        .font(dashboard ? .subheadline.bold() : .caption.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                } else {
                    HStack {
                        towerNumber(data.total, title: "Antenas")
                        towerNumber(data.mapped, title: "Mapeadas")
                    }
                }
                if !dashboard, let total = data.total, let mapped = data.mapped, total > 0, mapped <= total,
                   !small || data.nationalMessage == nil {
                    HStack(spacing: 6) {
                        ProgressView(value: Double(mapped), total: Double(total)).tint(WidgetColors.action)
                        Text(Double(mapped) / Double(total), format: .percent.precision(.fractionLength(0)))
                            .font(.caption2.bold())
                    }
                }
                Spacer(minLength: 0)
                if let date = [data.totalDate, data.mappedDate].compactMap({$0}).min() {
                    ReadingTime(date: date)
                }
            } else {
                NoData(message: "Toca em atualizar para ver as contagens.")
                Spacer(minLength: 0)
            }
            if let error = data.nationalMessage { widgetWarning(error) }
        }
        .containerBackground(for: .widget) { WidgetSurface() }
    }
}

private func count(_ value: Int?) -> String {
    value.map { $0.formatted(.number) } ?? "—"
}

private func towerNumber(_ value: Int?, title: LocalizedStringKey, compact: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 0) {
        Text(count(value)).font(.system(compact ? .title2 : .title, design: .rounded, weight: .bold)).monospacedDigit()
        Text(title).font(.caption).foregroundStyle(.secondary)
    }
    .lineLimit(1).minimumScaleFactor(0.7)
    .frame(maxWidth: .infinity, alignment: .leading)
    .invalidatableContent()
}

struct NearbyWidgetView: View {
    let data: WidgetSnapshot
    let date: Date
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetOnDashboard) private var dashboard
    private var small: Bool { family == .systemSmall }

    var body: some View {
        VStack(alignment: .leading, spacing: small ? 1 : 4) {
            HStack(spacing: 2) {
                if dashboard, let network = data.nearby?.network ?? data.selectedNetwork {
                    Label { Text(verbatim: network) } icon: { Image(systemName: "antenna.radiowaves.left.and.right") }
                        .font(.headline).lineLimit(1).minimumScaleFactor(0.7).privacySensitive()
                    Spacer(minLength: 0)
                } else {
                    WidgetTitle(symbol: "location.fill", text: "Por perto", trailing: small ? nil : data.selectedNetwork ?? data.nearby?.network)
                }
                Button(intent: RefreshNearbyIntent()) { refreshLabel(small: small, dashboard: dashboard) }
                    .accessibilityLabel("Atualizar antenas próximas por GPS")
                    .buttonStyle(.bordered).controlSize(dashboard ? .regular : .small)
                    .tint(dashboard ? .primary : WidgetColors.action)
            }
            Spacer(minLength: 0)
            if let nearby = data.nearby {
                VStack(alignment: .leading, spacing: small ? 1 : 4) {
                    if dashboard {
                        HStack(spacing: 6) {
                            towerNumber(nearby.close, title: "Até 1 km", compact: true)
                            towerNumber(nearby.area, title: "Até 4 km", compact: true)
                        }
                        if let meters = nearby.nearestMeters, date.timeIntervalSince(nearby.date) < 1800,
                           data.nearbyMessage == nil {
                            let distance = Measurement(value: Double(meters), unit: UnitLength.meters)
                            Label {
                                Text(distance.formatted(.measurement(width: .abbreviated, usage: .asProvided)))
                                    .monospacedDigit()
                            } icon: { Image(systemName: "location.fill") }
                            .font(.subheadline.bold()).lineLimit(1)
                        }
                    } else if small {
                        towerNumber(nearby.close, title: "Até 1 km · \(nearby.network)", compact: true)
                        Text("\(nearby.area) até 4 km").font(.caption.weight(.semibold))
                    } else {
                        HStack(spacing: 8) {
                            towerNumber(nearby.close, title: "Até 1 km")
                            towerNumber(nearby.area, title: "Até 4 km")
                            if let meters = nearby.nearestMeters {
                                towerNumber(meters, title: "Mais perto (m)")
                            }
                        }
                    }
                    if family == .systemLarge {
                        nearestList(nearby)
                    }
                    if date.timeIntervalSince(nearby.date) >= 1800 && data.nearbyMessage == nil {
                        Text("Última posição").font(.caption2.bold()).foregroundStyle(.secondary)
                    }
                }
                .privacySensitive()
                Spacer(minLength: 0)
                ReadingTime(date: nearby.date)
            } else {
                if data.nearbyMessage == nil {
                    NoData(message: data.selectedNetwork == nil ? "Escolhe o operador na app." : "Toca em atualizar para usar o GPS.")
                }
                Spacer(minLength: 0)
            }
            if let error = data.nearbyMessage { widgetWarning(error) }
        }
        .containerBackground(for: .widget) { WidgetSurface() }
    }

    @ViewBuilder private func nearestList(_ nearby: WidgetSnapshot.Nearby) -> some View {
        Divider().padding(.vertical, 4)
        if let towers = nearby.towers, !towers.isEmpty {
            Text("Antenas por distância")
                .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            ForEach(towers.prefix(5)) { tower in
                HStack(spacing: 6) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .foregroundStyle(WidgetColors.action)
                    Text("Torre \(tower.id)").fontWeight(.semibold)
                    (tower.shared ? Text("Partilhada") : Text("Só \(nearby.network)"))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(Measurement(value: Double(tower.meters), unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .asProvided)))
                        .monospacedDigit().fontWeight(.semibold)
                }
                .font(.subheadline)
                .lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxHeight: 28)
                .accessibilityElement(children: .combine)
                .invalidatableContent()
            }
        } else {
            NoData(message: nearby.area == 0 ? "Não há torres deste operador até 4 km." : "Toca em atualizar para ver a lista.")
        }
    }
}

private func refreshLabel(small: Bool, dashboard: Bool) -> some View {
    HStack(spacing: 3) {
        Image(systemName: "arrow.clockwise")
        if !small { Text("Atualizar") }
    }.font(dashboard ? .body.bold() : .caption.bold()).lineLimit(1).fixedSize()
        .frame(minHeight: dashboard ? 26 : nil)
}

private func widgetWarning(_ text: String) -> some View {
    Text(text).font(.caption2.bold()).lineLimit(1).minimumScaleFactor(0.7)
        .foregroundStyle(.secondary)
}
