import MapKit
import SwiftUI

struct CarPlayTripSheet: View {
    let model: CarModeModel
    @Environment(LocationService.self) private var location
    @Environment(OperatorDetector.self) private var detector
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @State private var failed = false
    @State private var showServers = false

    private func selection(_ key: WritableKeyPath<WidgetSnapshot.CarPlan, Int>) -> Binding<Int> {
        Binding(get: { model.carPlan[keyPath: key] }, set: { value in
            var next = model.carPlan
            next[keyPath: key] = value
            model.setCarPlan(next)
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
                    ForEach(WidgetSnapshot.CarPlan.pauses, id: \.self) { Text(verbatim: Duration.seconds($0).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))).tag($0) }
                }
                .accessibilityIdentifier("carplay.interval")
            }
            Button { showServers = true } label: {
                let server = SpeedTestServers.chosen(tag: settings.speedTestServerHost)
                let region = server?.region.map { " · " + $0.rawValue } ?? ""
                LabeledContent("Servidor") {
                    HStack(spacing: 6) {
                        Text((server?.label ?? String(localized: "Servidor automático")) + region)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
                    }
                }
            }
            .accessibilityIdentifier("carplay.server")
        } header: {
            Text("Teste de velocidade")
        } footer: {
            Text("O número de testes e o intervalo ficam guardados. O servidor é o mesmo que escolhes em Velocidade.")
        }
        .disabled(model.speedTest.isBusy)
    }

    private var widgetSettings: some View {
        Section {
            Toggle(isOn: Binding(get: { model.allowsLockedTests }, set: model.setLockedTests)) {
                Label("Testes com o iPhone bloqueado", systemImage: "speedometer")
            }
            .accessibilityIdentifier("carplay.authorize")

            DisclosureGroup {
                Text("No iPhone, abre Definições → Geral → CarPlay → o teu carro → Widgets → Adicionar widgets. Escolhe Portugal Towers e adiciona o widget Velocidade.")
                Text("Com o carro estacionado, usa os botões do widget no ecrã tátil para ajustar a série e iniciar o teste.")
            } label: {
                Label("Adicionar o widget ao CarPlay", systemImage: "steeringwheel")
            }
            .font(.subheadline)
        } footer: {
            Text("A app guarda a tua escolha. Com esta opção ligada e o Modo carro ativo, quem usar o widget Velocidade pode iniciar testes e gastar dados móveis.")
        }
    }

    private var destinations: some View {
        let likely = model.likelyTower
        // A lista GPS já está ordenada por distância e é independente do mapa que se explora.
        let sites = model.operatorSites
        return Section {
            if location.isDenied {
                Text("Localização desativada").foregroundStyle(.secondary)
            } else if model.location == nil {
                Text("À espera do GPS…").foregroundStyle(.secondary)
            } else if model.currentOperator == nil && detector.state == .detecting {
                ProgressView("A identificar o operador do cartão de dados…")
            } else if model.currentOperator == nil {
                Text("Escolhe o operador do cartão de dados nas Definições para veres as torres.")
                    .foregroundStyle(.secondary)
            } else if sites.isEmpty {
                if model.nearby.isLoading {
                    ProgressView("A procurar antenas…")
                } else if model.nearby.error != nil {
                    Text("Não foi possível obter as antenas").foregroundStyle(.secondary)
                } else {
                    Text("Sem antenas deste operador num raio de 4 km.").foregroundStyle(.secondary)
                }
            } else {
                if let op = model.currentOperator {
                    HStack {
                        OperatorBadge(op: op, size: 22)
                        Text(op.rawValue).fontWeight(.medium)
                        Text("Até 4 km da tua posição").foregroundStyle(.secondary)
                        Spacer()
                        Text(verbatim: String(sites.count)).monospacedDigit().fontWeight(.semibold)
                    }
                    .font(.subheadline)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("carplay.nearby")
                }
                if let likely { destination(likely, probable: true) }
                ForEach(sites.filter { $0.id != likely?.id }) { destination($0, probable: false) }
            }
        } header: {
            Text("Navegar até à antena")
        } footer: {
            Text("A lista acompanha a tua posição GPS. Escolhe uma antena para abrir o percurso no Mapas.")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                widgetSettings
                speedSettings
                destinations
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
