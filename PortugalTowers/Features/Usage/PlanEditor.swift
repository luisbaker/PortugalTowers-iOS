import SwiftUI

struct PlanEditor: View {
    private enum Rule: Hashable { case off, percentage, amount }
    @Environment(\.dismiss) private var dismiss
    @State private var unlimited: Bool
    @State private var allowance: String
    @State private var day: Int
    @State private var automatic: Bool
    @State private var rule: Rule
    @State private var percentage = "80"
    @State private var amount = "10"
    @State private var applying = false
    @FocusState private var field: Input?
    private enum Input: Hashable { case amount, allowance, percentage }

    init(plan: UsagePlan) {
        _unlimited = State(initialValue: plan.allowance == nil)
        _allowance = State(initialValue: plan.allowance.map(MobileAmount.field) ?? "")
        _day = State(initialValue: plan.day)
        _automatic = State(initialValue: plan.automatic)
        switch plan.alert {
        case .off:
            _rule = State(initialValue: .off)
        case .amount(let bytes):
            _rule = State(initialValue: .amount)
            _amount = State(initialValue: MobileAmount.field(bytes))
        case .percent(let value):
            _rule = State(initialValue: .percentage)
            _percentage = State(initialValue: String(value))
        }
    }

    private var plan: UsagePlan? {
        let limit = unlimited ? nil : MobileAmount.parse(allowance)
        guard unlimited || (limit ?? 0) > 0 else { return nil }
        let alert: UsagePlan.Alert
        switch rule {
        case .off: alert = .off
        case .percentage:
            guard !unlimited, let percent = Int(MobileAmount.normalized(percentage)), (1...100).contains(percent) else { return nil }
            alert = .percent(percent)
        case .amount:
            guard let bytes = MobileAmount.parse(amount), bytes > 0 else { return nil }
            alert = .amount(bytes)
        }
        return UsagePlan(day: day, allowance: limit, alert: alert, automatic: automatic)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Dia de renovação", selection: $day) {
                        ForEach(1...31, id: \.self) { Text("Dia \($0)").tag($0) }
                    }
                    .accessibilityIdentifier("usage.day")
                    Toggle("Dados ilimitados", isOn: $unlimited)
                        .accessibilityIdentifier("usage.unlimited")
                        .onChange(of: unlimited) { _, isUnlimited in
                            if isUnlimited && rule == .percentage { rule = .off }
                            field = isUnlimited ? nil : .allowance
                        }
                    if !unlimited {
                        input("Plafond (GB)", hint: "Ex. 50", text: $allowance, id: .allowance)
                    }
                } header: {
                    Text("Tarifário")
                } footer: {
                    if !unlimited, (MobileAmount.parse(allowance) ?? 0) == 0 {
                        Text("Indica o plafond em GB.").foregroundStyle(Palette.warning)
                    } else if day >= 29 {
                        Text("Nos meses mais curtos, o ciclo renova no último dia do mês.")
                    }
                    if day != UsageStore.shared.plan.day {
                        Text("O histórico será recalculado. Os acertos manuais só aparecem nos ciclos com as mesmas datas.")
                    }
                }

                Section {
                    Picker("Avisar ao atingir", selection: $rule) {
                        Text("Sem aviso").tag(Rule.off)
                        if !unlimited { Text("Percentagem").tag(Rule.percentage) }
                        Text("Valor em GB").tag(Rule.amount)
                    }
                    .accessibilityIdentifier("usage.rule")
                    if rule == .percentage {
                        input("Percentagem", hint: "1 a 100", text: $percentage, id: .percentage)
                    } else if rule == .amount {
                        input("Aviso (GB)", hint: "Ex. 10", text: $amount, id: .amount)
                    }
                } header: {
                    Text("Aviso de consumo")
                } footer: {
                    if rule != .off {
                        if let threshold = plan?.threshold {
                            Text("Um aviso por ciclo ao atingir \(MobileAmount.display(threshold)). Permite as notificações para receberes o aviso fora da app. A entrega depende da próxima leitura do iOS.")
                        } else if rule == .percentage {
                            Text("Indica uma percentagem de 1 a 100 e um plafond válido.")
                        } else {
                            Text("Indica um valor positivo em GB, com até três casas decimais.")
                        }
                    }
                }

                Section {
                    Toggle("Contagem automática", isOn: $automatic)
                        .accessibilityIdentifier("usage.automatic")
                } footer: {
                    Text("Soma o tráfego móvel de todos os SIM deste aparelho, incluindo outras apps. Podes desativar a contagem e introduzir os valores manualmente. Os totais ficam apenas neste dispositivo.")
                }
            }
            .disabled(applying)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Tarifário e avisos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }.disabled(applying)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        guard let plan, !applying else { return }
                        applying = true
                        field = nil
                        Task {
                            await UsageStore.shared.apply(plan)
                            dismiss()
                        }
                    }
                    .accessibilityIdentifier("usage.save")
                    .disabled(plan == nil || applying)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Concluído") { field = nil }
                }
            }
            .interactiveDismissDisabled(applying)
        }
    }

    private func input(_ title: LocalizedStringKey, hint: LocalizedStringKey, text: Binding<String>, id: Input) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(hint, text: text)
                .keyboardType(id == .percentage ? .numberPad : .decimalPad)
                .multilineTextAlignment(.trailing).monospacedDigit()
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 120)
                .focused($field, equals: id)
                .accessibilityLabel(title)
                .accessibilityIdentifier("usage.\(id)")
        }
        .contentShape(Rectangle())
        .onTapGesture { field = id }
    }
}
