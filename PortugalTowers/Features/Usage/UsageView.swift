import SwiftUI

struct UsageLink: View {
    private let store = UsageStore.shared

    var body: some View {
        NavigationLink {
            UsageView()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: store.reachedAlert ? "bell.fill" : "chart.bar.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 29, height: 29)
                    .background((store.reachedAlert ? Palette.warning : Palette.accent).gradient,
                                in: .rect(cornerRadius: 7))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Dados móveis")
                    if store.reachedAlert {
                        Text("Limite de aviso atingido").foregroundStyle(Palette.warning).font(.caption)
                    } else {
                        Text("Ciclo atual · Todos os SIM").foregroundStyle(.secondary).font(.caption)
                    }
                }
                Spacer(minLength: 4)
                Text(store.current.total.map { store.plan.totalLabel($0) } ?? String(localized: "Configurar"))
                    .font(.subheadline.monospacedDigit().weight(.medium))
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(store.reachedAlert ? Palette.warning : Color.secondary)
            }
        }
        .accessibilityIdentifier("usage.open")
    }
}

private extension UsageCycle {
    var dates: String {
        let calendar = UsageStore.shared.calendar
        let first = Date.FormatStyle(date: .omitted, time: .omitted, locale: Locale.autoupdatingCurrent,
                                     calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
        let last = end.addingTimeInterval(-1)
        return "\(start.formatted(first)) – \(last.formatted(first.year()))"
    }
}

struct UsageView: View {
    private let store = UsageStore.shared
    @State private var editPlan = false
    @State private var editPeriod: UsagePeriod?
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                summary
                Button { editPlan = true } label: {
                    HStack {
                        Label("Configurar tarifário", systemImage: "slider.horizontal.3")
                        Spacer()
                        Text(store.plan.allowance.map(MobileAmount.display) ?? String(localized: "Ilimitado"))
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("usage.plan")
                Button {
                    editPeriod = store.current
                } label: {
                    Label("Acertar consumo", systemImage: "pencil")
                }
                .accessibilityIdentifier("usage.adjust")
            } footer: {
                Text("A contagem começa na primeira leitura. Se o ciclo já começou, introduz o total indicado pela operadora. Os novos consumos somam-se a esse valor.")
            }

            Section {
                SIMBreakdown(period: store.current)
            } header: {
                Text("Consumo estimado por SIM")
            } footer: {
                Text("Se o iPhone indicar o mesmo SIM como único cartão de dados antes e depois de uma pausa, estimamos o consumo desse SIM. Com dois SIMs, só atribuímos o consumo entre leituras próximas na mesma linha. O restante fica por atribuir. O plafond e os avisos aplicam-se ao total.")
            }

            Section {
                LabeledContent("Aviso", value: alertLabel)
                if store.reachedAlert {
                    Label("Atingiste o valor de aviso deste ciclo.", systemImage: "bell.badge.fill")
                        .foregroundStyle(Palette.warning)
                }
                if store.plan.threshold != nil && store.notificationsAllowed == false {
                    Button("Permitir notificações nas Definições") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                }
                if store.storageError {
                    Label("Não foi possível guardar ou ler o histórico neste aparelho.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Palette.warning)
                }
                Label(statusText, systemImage: "iphone")
                    .foregroundStyle(.secondary).font(.subheadline)
                if store.backgroundUnavailable {
                    Text("A atualização em segundo plano está indisponível. Abre a app para atualizar o consumo.")
                        .font(.footnote).foregroundStyle(Palette.warning)
                }
            } footer: {
                Text("Estimativa de todos os SIM, sem Wi-Fi. As leituras podem ficar incompletas se o iPhone reiniciar ou mudar de ligação. Os avisos surgem na leitura seguinte, quando o iOS deixar a app atualizar.")
            }

            Section {
                ForEach(store.periods) { period in
                    Button { editPeriod = period } label: {
                        periodRow(period)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Últimos 12 ciclos")
            } footer: {
                Text("Toca num ciclo para introduzir o total da operadora. Um traço indica que não há leituras. Os valores ficam só neste aparelho. 1 GB equivale a 1000 MB.")
            }
        }
        .listSectionSpacing(.compact)
        .navigationTitle("Dados móveis")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Atualizar consumo", systemImage: "arrow.clockwise") { store.sample(forceSave: true) }
            }
        }
        .onAppear { store.sample() }
        .refreshable { store.sample(forceSave: true) }
        .sheet(isPresented: $editPlan) { PlanEditor(plan: store.plan) }
        .sheet(item: $editPeriod) { period in TotalEditor(period: period) }
    }

    private var summary: some View {
        let total = store.current.total
        let cycle = store.current.cycle
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Ciclo atual").font(.subheadline.weight(.semibold))
                Spacer()
                Text(cycle.dates).font(.caption).foregroundStyle(.secondary)
            }
            Text(total.map(MobileAmount.display) ?? String(localized: "Sem leitura"))
                .font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit()
                .contentTransition(.numericText())
            if let limit = store.plan.allowance, let used = total {
                let fraction = Double(used) / Double(limit)
                ProgressView(value: min(1, fraction))
                    .tint(used >= limit ? Palette.warning : Palette.accent)
                HStack {
                    Text("de \(MobileAmount.display(limit))")
                    Spacer()
                    Text(fraction.formatted(.percent.precision(.fractionLength(0...1))))
                        .monospacedDigit().bold()
                }.font(.subheadline)
                Text(used <= limit ? String(localized: "Restam \(MobileAmount.display(limit - used))") :
                     String(localized: "Ultrapassaste o plafond em \(MobileAmount.display(used - limit))"))
                    .foregroundStyle(used > limit ? Palette.warning : Color.secondary).font(.subheadline)
            }
            if store.current.adjusted || store.current.partial {
                Text(store.current.adjusted ? String(localized: "Total ajustado") : String(localized: "Leitura parcial"))
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Palette.surfaceSecondary, in: .capsule)
            }
            Label("Renova a \(cycle.end.formatted(Date.FormatStyle(date: .omitted, time: .omitted, locale: Locale.autoupdatingCurrent, calendar: store.calendar, timeZone: store.calendar.timeZone).day().month(.wide)))", systemImage: "calendar")
                .font(.footnote).foregroundStyle(.secondary)
        }.padding(.vertical, 8)
    }

    private var alertLabel: String {
        switch store.plan.alert {
        case .off: return String(localized: "Desligado")
        case .amount(let bytes): return MobileAmount.display(bytes)
        case .percent(let n): return "\((Double(n) / 100).formatted(.percent)) · \(store.plan.threshold.map(MobileAmount.display) ?? "—")"
        }
    }

    private var statusText: String {
        switch store.status {
        case .waiting: return String(localized: "A preparar a primeira leitura.")
        case .paused: return String(localized: "Contagem automática desativada.")
        case .noInterface: return String(localized: "Sem interface móvel ativa. Podes indicar o total manualmente.")
        case .unavailable: return String(localized: "O iOS não disponibilizou os contadores. Podes introduzir o total manualmente.")
        case .limited: return String(localized: "Contadores de precisão limitada. Confirma o valor com a operadora.")
        case .normal:
            let date = store.lastRead?.formatted(date: .abbreviated, time: .standard) ?? "—"
            return String(localized: "Última leitura a \(date)")
        }
    }

    private func periodRow(_ period: UsagePeriod) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(period.cycle.dates).font(.subheadline)
                Spacer()
                Text(period.total.map(MobileAmount.display) ?? "—")
                    .monospacedDigit().font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            if let bytes = period.total, let peak = store.periods.compactMap(\.total).max(), peak > 0 {
                ProgressView(value: Double(bytes), total: Double(peak))
                    .tint(period.id == store.current.id ? Palette.accent : Palette.accent.opacity(0.55))
                    .accessibilityHidden(true)
            }
            if period.adjusted || period.partial {
                Text(period.adjusted ? String(localized: "Ajustado") : String(localized: "Parcial")).font(.caption).foregroundStyle(.secondary)
            }
        }.contentShape(Rectangle()).padding(.vertical, 3)
    }
}

private struct SIMBreakdown: View {
    let period: UsagePeriod

    var body: some View {
        row(Text("SIM \(1)"), bytes: period.sim1, color: Palette.accent)
        row(Text("SIM \(2)"), bytes: period.sim2, color: .teal)
        row(Text("Por atribuir"), bytes: period.unassigned, color: .secondary)
    }

    private func row(_ title: Text, bytes: Int64, color: Color) -> some View {
        HStack(spacing: 10) {
            Circle().fill(color).frame(width: 9, height: 9).accessibilityHidden(true)
            title
            Spacer()
            Text(period.total == nil ? "—" : MobileAmount.display(bytes))
                .font(.body.monospacedDigit().weight(.medium))
        }
        .accessibilityElement(children: .combine)
    }
}

private struct TotalEditor: View {
    let period: UsagePeriod
    @State private var total = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Consumo (GB)") {
                        TextField("Ex. 10,5", text: $total)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("usage.total")
                    }
                } header: {
                    Text(period.cycle.dates)
                } footer: {
                    if !total.isEmpty && MobileAmount.parse(total) == nil {
                        Text("Indica um valor em GB com até três casas decimais.").foregroundStyle(.red)
                    } else {
                        Text("Introduz o total já gasto neste ciclo. Este valor substitui a estimativa até agora. O consumo dos dois SIM é contado em conjunto.")
                    }
                }
                if period.total != nil {
                    Section("Consumo estimado por SIM") {
                        SIMBreakdown(period: period)
                    }
                }
                if period.adjusted {
                    Button("Remover acerto", role: .destructive) {
                        UsageStore.shared.adjust(to: nil, for: period.cycle)
                        dismiss()
                    }
                }
            }
            .navigationTitle("Acertar consumo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        if let amount = MobileAmount.parse(total) {
                            UsageStore.shared.adjust(to: amount, for: period.cycle)
                            dismiss()
                        }
                    }
                    .disabled(MobileAmount.parse(total) == nil)
                    .accessibilityIdentifier("usage.saveTotal")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
