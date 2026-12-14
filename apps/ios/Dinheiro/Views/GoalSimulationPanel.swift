#if os(macOS)
import SwiftUI

struct GoalSimulationPanel: View {
    @Environment(\.dismiss) private var dismiss
    @State private var monthly = 800
    @State private var months = 6
    @State private var showRange = true
    @State private var table = false

    // All dates are anchored at the end of January in this synthetic example.
    private var example: GoalSimulation {
        let end = CivilDate.saoPaulo.date(from: DateComponents(year: 2026, month: months + 2, day: 1))
        let deadline = end.flatMap { CivilDate.saoPaulo.date(byAdding: .day, value: -1, to: $0) }
        return GoalSimulation(goalID: "trip", currency: "BRL", target: 6400,
            reserve: .init(id: "trip-fund", currency: "BRL", balance: 400, linkedGoals: ["trip"]),
            asOf: "2026-01-31", deadline: deadline.map { PTAXHistory.key(for: $0) } ?? "",
            day: 31, monthly: Decimal(monthly), low: showRange ? 700 : nil, high: showRange ? 1000 : nil)
    }

    var body: some View {
        let plan = example
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Viagem").font(.system(.largeTitle, design: .serif).bold())
                Spacer()
                Text("Exemplo fictício · sem rendimento").foregroundStyle(.secondary)
            }
            Text("Em 31/01/2026, há \(money(plan.reserve.balance)) reservados para uma meta de \(money(plan.target)).")
            HStack(spacing: 26) {
                Stepper("Aporte mensal de \(money(plan.monthly))", value: $monthly, in: 700...1000, step: 50)
                Stepper("Prazo até \(CivilDate.display(plan.deadline) ?? "—")", value: $months, in: 1...10)
            }.monospacedDigit()
            HStack {
                Toggle("Comparar aportes mensais de R$ 700 a R$ 1.000", isOn: $showRange)
                Spacer()
                Picker("Trajetória", selection: $table) {
                    Text("Gráfico").tag(false)
                    Text("Tabela").tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 175)
            }
            if let result = try? plan.project(), let final = result.points.last {
                if table {
                    Table(result.points) {
                        TableColumn("Data") { Text(CivilDate.display($0.date) ?? $0.date) }
                        TableColumn("Saldo base") { Text(money($0.base)) }
                        TableColumn("Mínimo") { Text($0.low.map(money) ?? "—") }
                        TableColumn("Máximo") { Text($0.high.map(money) ?? "—") }
                    }.frame(height: 205).monospacedDigit()
                } else {
                    GoalPathChart(points: result.points, target: plan.target, currency: "BRL")
                }
                VStack(alignment: .leading, spacing: 7) {
                    LabeledContent("Projeção com \(final.index) aportes de \(money(plan.monthly))",
                                   value: money(final.base)).font(.headline)
                    if let low = final.low, let high = final.high {
                        LabeledContent("Faixa final sem probabilidade atribuída", value: "\(money(low)) a \(money(high))")
                    }
                    if result.shortfall > 0 {
                        Text("Na base, faltam \(money(result.shortfall)).")
                    } else {
                        Text("O aporte escolhido cobre a meta dentro do prazo.")
                    }
                    switch result.status {
                    case .uncertain: Text("Resultado incerto. Só parte dos valores da faixa cobre a meta.")
                    case .shortfall: Text("Mesmo o maior aporte da faixa deixa uma diferença.")
                    case .covered: Text("Todos os aportes da faixa cobrem a meta.")
                    default: EmptyView()
                    }
                    if let first = result.required.first, let last = result.required.last {
                        Text("Para cobrir a diferença de \(money(result.gap)) no prazo, a simulação exige \(money(first.amount)) por mês" +
                             (last.amount == first.amount ? "." : " e \(money(last.amount)) no último mês."))
                    }
                    if let last = result.planned.last, result.shortfall == 0, last.amount < plan.monthly {
                        Text("Mantendo o valor escolhido, basta \(money(last.amount)) em \(CivilDate.display(last.date) ?? last.date) para completar a meta.")
                    }
                }.monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            } else {
                Text("Não foi possível calcular a trajetória. Restaure o exemplo.")
            }
            Text("Capacidade de aporte desconhecida. Este exemplo não consulta a renda nem as despesas.")
                .font(.callout).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack {
                Button("Restaurar") { months = 6; monthly = 800; showRange = true; table = false }
                Button("6 × R$ 1.000") { months = 6; monthly = 1000 }
                Button("8 × até R$ 800") { months = 8; monthly = 800 }
                Spacer()
                Button("Fechar sem salvar") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(minWidth: 715, minHeight: 680)
    }

    private func money(_ amount: Decimal) -> String { Money(amount).formatted("BRL") }
}
#endif
