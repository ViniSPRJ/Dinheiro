#if os(macOS)
import SwiftUI

/// Viabilidade do fluxo frente à meta, em largura de até 620 pt. Não define modelo: usa `GoalCashFlow` já validado.
struct GoalCashFlowView: View {
    let flow: GoalCashFlow
    let currency: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            viability
            if flow.months.isEmpty {
                Text("Sem meses para exibir.")
                    .foregroundStyle(.secondary)
            } else {
                monthlyTable
            }
            Text("Renda líquida menos despesas, compromissos restantes e outras reservas.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 620, alignment: .leading)
    }

    private var viability: some View {
        GroupBox("Orçamento previsto por mês") {
            VStack(alignment: .leading, spacing: 6) {
                Label(requiredText, systemImage: flow.required ? "checkmark.circle" : "xmark.octagon")
                Label(plannedText, systemImage: plannedIcon)
                Text("Os aportes param ao atingir a meta. A sobra de um mês não passa para o seguinte.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var monthlyTable: some View {
        Group {
            Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 2) {
                GridRow {
                    Text("Data").gridColumnAlignment(.leading)
                    Text("Renda")
                    Text("Essencial")
                    Text("Discricionária")
                    Text("Compromissos")
                    Text("Reservas")
                    Text("Saldo livre")
                }
                .bold()
                GridRow {
                    Divider().gridCellColumns(7)
                }
                ForEach(flow.months.indices, id: \.self) { i in
                    let month = flow.months[i]
                    GridRow {
                        Text(shortDate(month.date)).gridColumnAlignment(.leading)
                        Text(money(month.income))
                        Text(money(month.essential))
                        Text(money(month.discretionary))
                        Text(money(month.commitments))
                        Text(money(month.reserved))
                        Text(money(month.free)).bold()
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(rowLabel(month))
                }
            }
            .font(.caption)
            .monospacedDigit()
            .padding(.vertical, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var requiredText: String {
        guard let gap = flow.firstRequiredGap else { return "O plano de parcelas uniformes cabe no orçamento." }
        return "O plano uniforme exige \(money(gap.amount)) em \(shortDate(gap.date)), acima do saldo livre."
    }

    private var plannedText: String {
        guard let planned = flow.planned else { return "Sem parcelas planejadas." }
        return planned
            ? "O aporte escolhido cabe no orçamento até a meta ou o fim do prazo."
            : "O aporte escolhido supera o saldo livre em pelo menos um mês."
    }

    private var plannedIcon: String {
        switch flow.planned {
        case .none: "minus.circle"
        case .some(true): "checkmark.circle"
        case .some(false): "xmark.octagon"
        }
    }

    private func rowLabel(_ month: GoalCashFlow.Month) -> String {
        "\(shortDate(month.date)): renda \(money(month.income)), essencial \(money(month.essential)), "
            + "discricionária \(money(month.discretionary)), compromissos \(money(month.commitments)), "
            + "reservas \(money(month.reserved)), saldo livre \(money(month.free))"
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
