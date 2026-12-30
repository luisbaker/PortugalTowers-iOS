import SwiftUI

/// Cada mapa usa os seus próprios marcadores. A legenda reutiliza os mesmos desenhos.
struct TowerLegendButton: View {
    enum Mode {
        case map
        case car(Operator?)
    }

    let mode: Mode
    @State private var isPresented = false
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button {
            isPresented = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet")
                if verticalSizeClass != .compact && !typeSize.isAccessibilitySize {
                    Text("Legenda")
                }
            }
            .font(.subheadline.weight(.semibold))
            .frame(minWidth: 22, minHeight: 22)
        }
        .buttonStyle(.glass)
        .accessibilityLabel("Legenda das antenas")
        .popover(isPresented: $isPresented) {
            ViewThatFits(in: .vertical) {
                legend.fixedSize(horizontal: false, vertical: true)
                ScrollView { legend }
            }
            .frame(width: 280)
            .presentationCompactAdaptation(.popover)
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Legenda").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Fechar legenda", systemImage: "xmark") { isPresented = false }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
            }
            switch mode {
            case .map:
                let columns = typeSize >= .xLarge ? 1 : 2
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: columns),
                          alignment: .leading, spacing: 12) {
                    ForEach(Operator.allCases) { op in
                        row(Text(op.rawValue)) { SitePin(operators: [op]) }
                    }
                }
                Divider()
                row(Text("Torre partilhada"), detail: Text("Uma cor por operador")) {
                    SitePin(operators: [.nos, .meo])
                }
                row(Text("Operador desconhecido")) { SitePin(operators: []) }
            case .car(let op):
                if let op {
                    row(Text("Só \(op.rawValue)")) { CarTowerPin(tint: op.color, highlighted: false) }
                    row(Text("Torre partilhada"), detail: Text("\(op.rawValue) e outros operadores")) {
                        CarTowerPin(tint: Operator.sharedColor, highlighted: false)
                    }
                    row(Text("Antena provável"), detail: Text("Contorno verde")) {
                        CarTowerPin(tint: op.color, highlighted: true)
                    }
                } else {
                    Text("Escolhe o operador do cartão de dados nas Definições para veres as torres.")
                }
                row(Text("Percurso")) { Capsule().fill(.cyan.opacity(0.75)).frame(width: 28, height: 5) }
                if op != nil {
                    Divider()
                    Text("A app estima a antena pelo GPS e pela tecnologia de rede. O iPhone não confirma a ligação à torre.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .font(.subheadline)
        .padding(18)
    }

    private func row(_ title: Text, detail: Text? = nil, @ViewBuilder symbol: () -> some View) -> some View {
        HStack(spacing: 10) {
            symbol().frame(width: 36, height: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                title.fontWeight(.medium)
                if let detail { detail.font(.caption).foregroundStyle(.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
