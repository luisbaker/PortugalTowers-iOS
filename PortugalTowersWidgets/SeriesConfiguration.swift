import AppIntents
import WidgetKit

enum WidgetPause: Int, AppEnum {
    case none = 0, five = 5, ten = 10, fifteen = 15, thirty = 30, minute = 60
    case twoMinutes = 120, fiveMinutes = 300
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Intervalo"
    static let caseDisplayRepresentations: [WidgetPause: DisplayRepresentation] = [
        .none: "Sem intervalo", .five: "5 segundos", .ten: "10 segundos",
        .fifteen: "15 segundos", .thirty: "30 segundos", .minute: "1 minuto",
        .twoMinutes: "2 minutos", .fiveMinutes: "5 minutos"
    ]
}

struct SeriesConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Série automática"
    static let description = IntentDescription("O intervalo começa no fim de cada teste. A série usa o servidor escolhido na app.")
    @Parameter(title: "Número de testes (1 a 999)", default: 3, controlStyle: .field, inclusiveRange: (1, 999))
    var count: Int
    @Parameter(title: "Intervalo entre testes", default: .five) var pause: WidgetPause
}

struct SpeedProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TowersEntry { TowersProvider().example }
    func snapshot(for configuration: SeriesConfiguration, in context: Context) async -> TowersEntry {
        var entry = context.isPreview ? TowersProvider().example : TowersEntry(date: .now, snapshot: .read())
        entry.tests = configuration.count
        entry.interval = configuration.pause.rawValue
        return entry
    }
    func timeline(for configuration: SeriesConfiguration, in context: Context) async -> Timeline<TowersEntry> {
        let entry = TowersEntry(date: .now, snapshot: .read(), tests: configuration.count, interval: configuration.pause.rawValue)
        return entry.speedTimeline()
    }
}
