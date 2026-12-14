#if os(macOS)
import SwiftUI

/// Detalhes de um alerta da meta, para o conteúdo de um `DisclosureGroup` de 620 pt.
/// Dados fictícios: não cria nem envia ordens. Números incompletos não são exibidos.
struct GoalAlertDetails: View {
    let plan: GoalSimulation
    let evidence: GoalAlertEvidence

    private var currency: String { evidence.result?.currency ?? "" }

    private var showsProjection: Bool {
        evidence.verdict != .incomplete && evidence.result != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Situação", value: verdictText)
            Text(ruleText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            LabeledContent("Fechamento", value: shortDate(plan.asOf))
            LabeledContent("Prazo", value: shortDate(plan.deadline))
            LabeledContent("Reserva", value: money(plan.reserve.balance))
            LabeledContent("Meta", value: money(plan.target))
            LabeledContent("Faixa de aportes", value: monthlyRangeText)
            LabeledContent("Saldo base final", value: baseFinalText)
            LabeledContent("Faixa final", value: finalRangeText)
            if evidence.verdict == .shortfall {
                LabeledContent("Impacto mínimo", value: minimumGapText)
            }
            Divider()
            Text("Dados fictícios. Nenhuma ordem é criada.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 620, alignment: .leading)
    }

    private var verdictText: String {
        switch evidence.verdict {
        case .incomplete: "Incompleto: não é possível avaliar"
        case .uncertain: "Incerto: a faixa cruza a meta"
        case .shortfall: "Insuficiente: a faixa final fica abaixo da meta"
        case .covered: "Coberto pelo plano"
        }
    }

    private var ruleText: String {
        switch evidence.verdict {
        case .incomplete: "Dados incompletos: nenhuma conclusão é exibida."
        case .uncertain: "Só parte da faixa alcança a meta. Não há alerta de insuficiência."
        case .shortfall: "Mesmo o maior aporte da faixa deixa o saldo final abaixo da meta."
        case .covered: "Sem alerta: a meta é alcançada no cenário inferior ou já foi atingida."
        }
    }

    private var monthlyRangeText: String {
        guard let low = plan.low, let high = plan.high else { return "Indisponível" }
        return "\(money(low)) a \(money(high))"
    }

    private var lastPoint: GoalPathPoint? {
        guard showsProjection else { return nil }
        return evidence.result?.points.max(by: { $0.index < $1.index })
    }

    private var baseFinalText: String {
        guard let point = lastPoint else { return "Indisponível" }
        return money(point.base)
    }

    private var finalRangeText: String {
        guard let point = lastPoint, let low = point.low, let high = point.high else {
            return "Indisponível"
        }
        return "\(money(low)) a \(money(high))"
    }

    private var minimumGapText: String {
        guard let gap = evidence.minimumGap else { return "Indisponível" }
        return money(gap)
    }

    private func money(_ value: Decimal) -> String {
        guard showsProjection, !currency.isEmpty else { return "Indisponível" }
        return Money(value).formatted(currency)
    }

    /// Converte `yyyy-MM-dd` (com ou sem horário) em `dd/MM/yyyy`.
    private func shortDate(_ raw: String) -> String {
        let parts = raw.prefix(10).split(separator: "-")
        guard parts.count == 3 else { return raw }
        return "\(parts[2])/\(parts[1])/\(parts[0])"
    }
}
#endif
