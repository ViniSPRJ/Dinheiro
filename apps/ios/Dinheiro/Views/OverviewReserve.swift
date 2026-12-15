#if os(macOS)
import SwiftUI

struct OverviewReserve: View {
    let currency: String
    @State private var editing = false
    @State private var confirmed: Inputs?
    @State private var draft = Inputs()
    @State private var reviewed = false

    private let accent = Color(hex: 0xAAA4FF)

    private struct Inputs: Equatable {
        var available = ""
        var monthly = ""
        var goal = 6

        var goalLabel: String { goal == 1 ? "Meta de 1 mês" : "Meta de \(goal) meses" }

        private func amount(_ text: String) -> Decimal? {
            guard text.wholeMatch(of: /[0-9]{1,14},[0-9]{2}/) != nil else { return nil }
            return Decimal(string: text.replacing(",", with: "."), locale: Locale(identifier: "en_US_POSIX"))
        }

        func coverage(reviewed: Bool) -> ReserveCoverage? {
            guard let liquid = amount(available), let budget = amount(monthly) else { return nil }
            return ReserveCoverage.calculate(available: liquid, monthly: budget, goalMonths: goal, complete: reviewed)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Reserva de emergência").font(.system(size: 23, weight: .medium, design: .serif))
            if let confirmed, let result = confirmed.coverage(reviewed: true) {
                HStack(alignment: .firstTextBaseline) {
                    let months = result.months.formatted(.number.rounded(rule: .down)
                        .precision(.fractionLength(1)).locale(Locale(identifier: "pt_BR")))
                    Text("\(months) \(months == "1,0" ? "mês" : "meses")")
                        .font(.title2.bold()).monospacedDigit()
                    Spacer()
                    Text(confirmed.goalLabel).foregroundStyle(.secondary)
                }
                ProgressView(value: NSDecimalNumber(decimal: result.progress).doubleValue)
                    .tint(accent).accessibilityLabel("Cobertura da meta")
                Text(result.gap > 0 ? "Simulação · Faltam \(Money(result.gap).formatted(currency)) para a meta."
                     : "Simulação · A reserva cobre a meta.")
            } else {
                Text("Simule por quantos meses sua reserva livre cobriria as despesas essenciais.")
                    .lineSpacing(4).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(confirmed == nil ? "Simular cobertura ›" : "Rever simulação ›") {
                    draft = confirmed ?? Inputs()
                    reviewed = false
                    editing = true
                }
                .buttonStyle(.plain).foregroundStyle(accent)
                .popover(isPresented: $editing) { editor }
                if confirmed != nil {
                    Spacer()
                    Button("Limpar") { confirmed = nil; draft = Inputs() }.buttonStyle(.borderless)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Simular reserva em \(currency)").font(.headline)
            Text("Use valores fictícios, sem separador de milhar e com duas casas após a vírgula. A simulação é temporária.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            LabeledContent("Reserva livre") { TextField("0,00", text: $draft.available) }
            LabeledContent("Gasto essencial mensal") { TextField("0,00", text: $draft.monthly) }
            Stepper(draft.goalLabel, value: $draft.goal, in: 1...24)
            Toggle("Conferi a reserva livre e os gastos em \(currency)", isOn: $reviewed)
            if reviewed && draft.coverage(reviewed: reviewed) == nil {
                Text("Confira os valores. A reserva deve ser não negativa e o gasto maior que zero.")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancelar") { editing = false }.keyboardShortcut(.cancelAction)
                Button("Simular") {
                    confirmed = draft
                    editing = false
                }
                .disabled(draft.coverage(reviewed: reviewed) == nil)
                .keyboardShortcut(.defaultAction)
            }
        }
        .onChange(of: draft) { reviewed = false }
        .onDisappear { draft = Inputs(); reviewed = false }
        .padding(20).frame(width: 360)
    }
}
#endif
