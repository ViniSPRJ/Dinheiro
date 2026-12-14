#if os(macOS)
import SwiftUI

/// Seção de resultado da reserva para inserir em um `Form`. Não define tipos novos.
struct GoalReserveResult: View {
    let plan: GoalSimulation
    let result: GoalSimulation.Result
    let currency: String

    var body: some View {
        Section("Reserva para a meta") {
            LabeledContent("Situação", value: statusText)
            LabeledContent("Prazo", value: shortDate(plan.deadline))
            LabeledContent("Lacuna", value: money(result.gap))
            LabeledContent("Parcela exigida", value: firstRequiredText)
            LabeledContent("Última parcela", value: lastRequiredText)
            LabeledContent("Projeção no prazo", value: projectionText)
            LabeledContent("Insuficiência no plano", value: shortfallText)
            Text(capacityText)
                .font(.callout)
                .foregroundStyle(.secondary)
            if !result.required.isEmpty {
                DisclosureGroup("Parcelas necessárias por data") {
                    requiredTable
                }
            }
        }
    }

    private var requiredTable: some View {
        ScrollView(.vertical) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                GridRow {
                    Text("Data").bold()
                    Text("Valor").bold()
                }
                GridRow {
                    Divider().gridCellColumns(2)
                }
                ForEach(result.required.indices, id: \.self) { i in
                    let payment = result.required[i]
                    GridRow {
                        Text(shortDate(payment.date))
                        Text(money(payment.amount)).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(
                        "Parcela \(i + 1) de \(result.required.count): \(shortDate(payment.date)), \(money(payment.amount))"
                    )
                }
            }
            .font(.caption)
            .padding(.vertical, 4)
        }
        .frame(maxHeight: 180)
    }

    private var statusText: String {
        switch result.status {
        case .reached: "Meta atingida pela reserva"
        case .noDates: "Sem parcelas restantes. Simule um novo prazo."
        case .baseOnly: "Projeção base, sem faixa de hipóteses"
        case .shortfall: "Insuficiente no plano"
        case .uncertain: "Incerta: a faixa de hipóteses cruza a meta"
        case .covered: "Coberta pelo plano, inclusive na faixa inferior"
        }
    }

    private var firstRequiredText: String {
        result.required.first.map { money($0.amount) } ?? "Não há parcela"
    }

    private var lastRequiredText: String {
        guard let last = result.required.last else { return "Não há parcela" }
        return "\(money(last.amount)) em \(shortDate(last.date))"
    }

    private var projectionText: String {
        guard let final = result.points.last else { return "Sem projeção" }
        var text = money(final.base)
        if let low = final.low, let high = final.high {
            text += " (faixa de \(money(low)) a \(money(high)))"
        }
        return text
    }

    private var shortfallText: String {
        result.shortfall > 0 ? money(result.shortfall) : "Nenhuma"
    }

    private var capacityText: String {
        guard plan.capacity != nil else {
            return "Capacidade mensal desconhecida. Faltam dados de renda e compromissos."
        }
        switch result.affordable {
        case true: return "A parcela exigida cabe na capacidade verificada."
        case false: return "A parcela exigida excede a capacidade verificada."
        case nil: return "Sem parcelas a verificar."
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
