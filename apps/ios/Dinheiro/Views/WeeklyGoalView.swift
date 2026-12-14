#if os(macOS)
import SwiftUI

/// Resumo semanal da meta de viagem, em BRL, para uma `ScrollView` de 680 pt.
struct WeeklyGoalView: View {
    let plan: GoalSimulation
    let result: GoalSimulation.Result

    @State private var showsTable = false

    private var currency: String { result.currency }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            summary
            Picker("Visualização", selection: $showsTable) {
                Text("Gráfico").tag(false)
                Text("Tabela").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if showsTable {
                pathTable
            } else {
                GoalPathChart(points: result.points, target: plan.target, currency: currency)
            }
        }
        .frame(maxWidth: 680, alignment: .leading)
    }

    private var summary: some View {
        GroupBox("Meta viagem") {
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent("Reserva", value: money(plan.reserve.balance))
                LabeledContent("Objetivo", value: money(plan.target))
                LabeledContent("Prazo", value: shortDate(plan.deadline))
                LabeledContent("Projeção base no prazo", value: money(finalPoint?.base ?? plan.reserve.balance))
                LabeledContent("Faixa de hipóteses", value: rangeText)
                LabeledContent("Incerteza", value: uncertaintyText)
                LabeledContent("Falta hoje", value: money(result.gap))
                LabeledContent("Falta no prazo com \(money(plan.monthly)) por mês", value: money(result.shortfall))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var pathTable: some View {
        Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 4) {
            GridRow {
                Text("Data").gridColumnAlignment(.leading)
                Text("Base")
                Text("Faixa inferior")
                Text("Faixa superior")
            }
            .bold()
            GridRow {
                Divider().gridCellColumns(4)
            }
            ForEach(result.points.indices, id: \.self) { i in
                let point = result.points[i]
                GridRow {
                    Text(shortDate(point.date)).gridColumnAlignment(.leading)
                    Text(money(point.base))
                    Text(point.low.map(money) ?? "—")
                    Text(point.high.map(money) ?? "—")
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(
                    "\(shortDate(point.date)): base \(money(point.base)), "
                        + "faixa de \(point.low.map(money) ?? "não informada") a \(point.high.map(money) ?? "não informada")"
                )
            }
        }
        .font(.callout)
        .monospacedDigit()
    }

    private var finalPoint: GoalPathPoint? {
        result.points.max(by: { $0.index < $1.index })
    }

    private var rangeText: String {
        guard let final = finalPoint, let low = final.low, let high = final.high else {
            return "Sem faixa"
        }
        return "\(money(low)) a \(money(high))"
    }

    private var uncertaintyText: String {
        switch result.status {
        case .reached: "Nenhuma: meta atingida pela reserva"
        case .noDates: "Não se aplica: sem parcelas até o prazo"
        case .baseOnly: "Só projeção base, sem faixa"
        case .shortfall: "Abaixo da meta em toda a faixa"
        case .uncertain: "Só parte da faixa alcança a meta"
        case .covered: "Coberta, inclusive na faixa inferior"
        }
    }

    private func money(_ value: Decimal) -> String {
        value.formatted(.currency(code: currency).locale(Locale(identifier: "pt_BR")))
    }

    /// Converte `yyyy-MM-dd` (com ou sem horário) em `dd/MM/yyyy`.
    private func shortDate(_ raw: String) -> String {
        let parts = raw.prefix(10).split(separator: "-")
        guard parts.count == 3 else { return raw }
        return "\(parts[2])/\(parts[1])/\(parts[0])"
    }
}
#endif
