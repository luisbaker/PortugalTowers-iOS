import SwiftUI
import CoreLocation

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(RadioStatus.self) private var radio
    @Environment(OperatorDetector.self) private var operatorDetector
    @Environment(LocationService.self) private var location
    @Environment(SiteDirectory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @FocusState private var nicknameFocused: Bool

    private static let nicknameLimit = 40

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                communitySection(nickname: $settings.nickname)
                simSection
                Section { UsageLink() }
                Section("Aspeto") {
                    Picker("Tema", selection: $settings.appearance) {
                        ForEach(AppSettings.Appearance.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    Toggle("Mostrar a rede na Dynamic Island", isOn: $settings.networkWatchEnabled)
                } header: {
                    Text(verbatim: "Dynamic Island")
                } footer: {
                    Text("Mostra o operador e a rede quando sais da app. Para atualizar em movimento, precisa da localização «Sempre». Toca em «Parar» no ecrã bloqueado ou na Dynamic Island expandida para desligar esta opção.")
                }
                permissionsSection
                databaseSection
                aboutSection
            }
            .navigationTitle("Definições")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Concluído", systemImage: "checkmark") { dismiss() }
                }
            }
        }
    }

    // MARK: Comunidade

    private func communitySection(nickname: Binding<String>) -> some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Palette.accent)
                    .accessibilityHidden(true)
                TextField("Alcunha", text: nickname, prompt: Text("Escolhe uma alcunha"))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.nickname)
                    .submitLabel(.done)
                    .focused($nicknameFocused)
                    .onChange(of: nickname.wrappedValue) { _, value in
                        if value.count > Self.nicknameLimit { nickname.wrappedValue = String(value.prefix(Self.nicknameLimit)) }
                    }
                if nicknameFocused || nickname.wrappedValue.count > Self.nicknameLimit - 10 {
                    Text(verbatim: "\(nickname.wrappedValue.count)/\(Self.nicknameLimit)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Nome na comunidade")
        } footer: {
            Text(nickname.wrappedValue.isEmpty
                 ? "Sem alcunha, as tuas fotografias e testes ficam anónimos e não contam para o ranking."
                 : "É o nome que aparece nas fotografias que envias e no ranking de contribuidores.")
        }
    }

    // MARK: SIM

    private var simSection: some View {
        Section {
            ForEach(1...max(2, radio.sims.count), id: \.self) { slot in
                // A seleção é a escolha manual: nil = Automático. Mostrar aqui o operador efetivo
                // (manual ou detetado) impedia que "Automático" ficasse escolhido.
                Picker(selection: Binding(
                    get: { settings.manualOperator(slot: slot) },
                    set: { settings.setOperator($0, slot: slot) }
                )) {
                    (settings.detectedOperator(slot: slot).map { Text("Automático (\($0.rawValue))") } ?? Text("Automático"))
                        .tag(Operator?.none)
                    ForEach(Operator.allCases) { op in
                        // O Picker também apresenta a opção selecionada na linha do formulário.
                        Text(op.rawValue).tag(Optional(op))
                    }
                } label: {
                    HStack(spacing: 12) {
                        if let op = settings.operatorFor(slot: slot) {
                            OperatorBadge(op: op, size: 28)
                                .accessibilityHidden(true)
                        } else {
                            Image(systemName: "simcard")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("SIM \(slot)")
                            Text(operatorSource(slot: slot))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .pickerStyle(.menu)
                .tint(.secondary)
                .accessibilityIdentifier("settings.operator.\(slot)")
            }
            if let sim = radio.sims.first(where: \.carriesData), settings.manualOperator(slot: sim.slot) == nil {
                Button("Voltar a detetar o operador") {
                    radio.refresh()
                    Task { await operatorDetector.detect(radio: radio, settings: settings) }
                }
                .disabled(operatorDetector.state == .detecting)
            }
        } header: {
            Text("Operador de cada SIM")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Em modo automático, a app tenta identificar o operador do SIM que está a usar os dados móveis. Para o outro SIM, escolhe o operador na lista.")
                Text("A WTF e a WOO usam a rede da NOS. A UZO e a MOCHE usam a rede da MEO. A amigo e a Yorn usam a rede da Vodafone.")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func operatorSource(slot: Int) -> LocalizedStringKey {
        if settings.manualOperator(slot: slot) != nil { return "Escolhido por ti" }
        if settings.detectedOperator(slot: slot) != nil { return "Automático · detetado pela rede móvel" }
        if case .detecting = operatorDetector.state, radio.sims.first(where: \.carriesData)?.slot == slot {
            return "Automático · a detetar…"
        }
        return radio.sims.first(where: \.carriesData)?.slot == slot
            ? "Automático · liga os dados móveis para detetar"
            : "Automático · só o cartão de dados é detetado"
    }

    // MARK: Permissões

    private var permissionsSection: some View {
        Section {
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                HStack(spacing: 12) {
                    SettingsIcon(symbol: "location.fill", color: .blue)
                    Text("Localização").foregroundStyle(.primary)
                    Spacer()
                    Text(locationStatus.text).foregroundStyle(locationStatus.isProblem ? Palette.warning : .secondary)
                    Image(systemName: "arrow.up.forward.app")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                }
            }
            .foregroundStyle(.primary)
            .accessibilityHint("Abre as Definições do iPhone")
        } header: {
            Text("Permissões")
        } footer: {
            if locationStatus.isProblem {
                Text("Sem acesso à localização, a app não consegue mostrar as antenas perto de ti nem indicar para que lado fica cada uma.")
            }
        }
    }

    private var locationStatus: (text: LocalizedStringKey, isProblem: Bool) {
        switch location.authorization {
        case .authorizedAlways: ("Sempre", false)
        case .authorizedWhenInUse: ("Ao usar a app", false)
        case .denied: ("Recusada", true)
        case .restricted: ("Restrita", true)
        default: ("Ainda não pedida", true)
        }
    }

    // MARK: Base de dados offline

    private var databaseSection: some View {
        Section {
            HStack(spacing: 12) {
                SettingsIcon(symbol: "externaldrive.fill", color: .gray)
                Text("Antenas guardadas")
                Spacer()
                Text(directory.isReady ? directory.siteCount.formatted() : "—")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                SettingsIcon(symbol: "clock.fill", color: .gray)
                Text("Última atualização")
                Spacer()
                Group {
                    if let date = directory.updatedAt {
                        Text(date, format: .relative(presentation: .named))
                    } else {
                        Text("Nunca")
                    }
                }
                .foregroundStyle(.secondary)
            }
            Button {
                Task { await directory.refresh() }
            } label: {
                HStack {
                    Text("Atualizar agora")
                    Spacer()
                    if directory.isRefreshing { ProgressView() }
                }
            }
            .disabled(directory.isRefreshing)
        } header: {
            Text("Base de dados offline")
        } footer: {
            if let error = directory.refreshError {
                Text(error).foregroundStyle(Palette.warning)
            } else {
                Text("Ao abrir a app ou voltar a ela, verificamos se há uma nova versão. As moradas, células e bandas ficam disponíveis mesmo sem rede.")
                if let date = directory.checkedAt {
                    Text("Última verificação às \(date, format: .dateTime.hour().minute()).")
                }
            }
        }
    }

    // MARK: Sobre

    private var aboutSection: some View {
        Section {
            LabeledContent("Versão", value: versionText)
            SiteLinkRow(title: "portugaltowers.eu", symbol: "globe", color: Palette.accent, path: "/")
            SiteLinkRow(title: "Créditos e fontes", symbol: "heart.fill", color: .pink, path: "/creditos")
            SiteLinkRow(title: "Privacidade", symbol: "hand.raised.fill", color: .blue, path: "/privacidade")
        } header: {
            Text("Sobre")
        } footer: {
            Text("As torres vêm do mapa comunitário do grupo CellMapper PT e as células das medições enviadas pela comunidade.")
        }
    }

    private var versionText: String {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return build.map { "\(APIConfig.appVersion) (\($0))" } ?? APIConfig.appVersion
    }
}

/// Ícone quadrado colorido, como nos Ajustes do iOS.
private struct SettingsIcon: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 29, height: 29)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct SiteLinkRow: View {
    let title: LocalizedStringKey
    let symbol: String
    let color: Color
    let path: String

    var body: some View {
        Link(destination: APIConfig.baseURL.appending(path: path)) {
            HStack(spacing: 12) {
                SettingsIcon(symbol: symbol, color: color)
                Text(title).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
    }
}
