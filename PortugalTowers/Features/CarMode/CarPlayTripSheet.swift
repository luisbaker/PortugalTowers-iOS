import MapKit
import SwiftUI

struct CarPlayTripSheet: View {
    let model: CarModeModel
    @Binding var allowTests: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @State private var failed = false
    @State private var showServers = false

    private func selection(_ key: WritableKeyPath<WidgetSnapshot.CarPlan, Int>) -> Binding<Int> {
        Binding(get: { model.carPlan[keyPath: key] }, set: { value in
            var next = model.carPlan
            next[keyPath: key] = value
            CarWidgetTrip.configure(next, for: model)
        })
    }

    private var speedSettings: some View {
        Section {
            Picker("Número de testes", selection: selection(\.count)) {
                ForEach(WidgetSnapshot.CarPlan.counts, id: \.self) { Text(verbatim: "×\($0)").tag($0) }
            }
            .accessibilityIdentifier("carplay.count")
            if model.carPlan.count > 1 {
                Picker("Intervalo", selection: selection(\.pause)) {
                    ForEach(WidgetSnapshot.CarPlan.pauses, id: \.self) { Text(verbatim: "\($0) s").tag($0) }
                }
                .accessibilityIdentifier("carplay.interval")
            }
            Button { showServers = true } label: {
                let server = SpeedTestServers.chosen(tag: settings.speedTestServerHost)
                let region = server?.region.map { " · " + $0.rawValue } ?? ""
                LabeledContent("Servidor") {
                    Text((server?.label ?? String(localized: "Servidor automático")) + region)
                        .multilineTextAlignment(.trailing)
                    Image(systemName: "chevron.right").font(.caption)
                }
            }
            .accessibilityIdentifier("carplay.server")
        } header: {
            Text("Teste de velocidade")
        } footer: {
            Text("Com o carro estacionado, toca em × ou no temporizador no widget Velocidade para mudar a série. Toca em Iniciar para começar.")
        }
        .disabled(model.speedTest.isBusy)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: Binding(get: { allowTests }, set: { enabled in
                        CarWidgetTrip.set(enabled, for: model)
                        allowTests = enabled
                    })) {
                        Label("Testes com o iPhone bloqueado", systemImage: "speedometer")
                    }
                    .accessibilityIdentifier("carplay.authorize")
                } footer: {
                    Text("Só nesta viagem. Quem tiver acesso ao widget pode iniciar testes e gastar dados móveis. A autorização termina ao sair do Modo carro.")
                }
                if allowTests { speedSettings }
                Section {
                    let likely = model.likelyTower
                    let sites = model.operatorSites
                    if let likely { destination(likely, probable: true) }
                    ForEach(sites.filter { $0.id != likely?.id }.sorted { $0.distance < $1.distance }.prefix(5)) {
                        destination($0, probable: false)
                    }
                    if likely == nil && sites.isEmpty {
                        Text("Sem antenas conhecidas por perto").foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Navegar até à antena")
                } footer: {
                    Text("Escolhe uma antena para abrir o itinerário no Mapas. A antena provável pode mudar durante a viagem. O destino escolhido mantém-se.")
                }
                Section {
                    Label("Antes de conduzir, adiciona o widget Velocidade em Definições → Geral → CarPlay → o teu carro → Widgets → Portugal Towers. Os botões exigem um ecrã tátil.", systemImage: "steeringwheel")
                        .font(.subheadline)
                }
            }
            .navigationTitle("CarPlay")
            .sheet(isPresented: $showServers) { ServerPickerSheet().presentationCompactAdaptation(.sheet) }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fechar", systemImage: "checkmark") { dismiss() }
                }
            }
            .alert("Não foi possível abrir o Mapas.", isPresented: $failed) {
                Button("Fechar", role: .cancel) {}
            }
        }
    }

    private func destination(_ tower: NearbySitesModel.Nearby, probable: Bool) -> some View {
        Button {
            let item = MKMapItem(location: CLLocation(latitude: tower.site.lat, longitude: tower.site.lon), address: nil)
            item.name = String(localized: "Antena \(tower.id)")
            failed = !item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    if probable { Text("Antena provável").font(.caption.weight(.semibold)) }
                    Text("Antena \(tower.id)").foregroundStyle(.primary)
                    if let address = SiteDirectory.shared.address(for: tower.id) ?? ReverseGeocoder.shared.addresses[tower.id],
                       !address.isEmpty {
                        Text(address).lineLimit(2).font(.caption).foregroundStyle(Color.secondary)
                    }
                }
                Spacer(minLength: 4)
                Text(Formatters.distance(tower.distance)).monospacedDigit().foregroundStyle(Color.secondary)
                    .layoutPriority(1)
                Image(systemName: "arrow.triangle.turn.up.right.diamond.fill").foregroundStyle(.tint)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
