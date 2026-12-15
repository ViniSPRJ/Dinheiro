#if os(macOS)
import SwiftUI

/// Apenas para uma hipótese revalidada pelo perfil de teste, sem alterar alertas do plano.
struct ReviewedGoalEvidence: View {
    let plan: GoalSimulation
    let currency: String
    var onReview: (() -> Void)? = nil

    var body: some View {
        let evidence = GoalAlertEvidence(plan: plan, complete: plan.currency == currency)
        Section("Simulação de insuficiência") {
            switch evidence.verdict {
            case .incomplete:
                if plan.currency != currency || plan.reserve.currency != currency || !["BRL", "USD"].contains(currency) {
                    Text("Confirme a moeda da meta e da reserva antes de avaliar a faixa.")
                } else if (try? plan.project().status) == .noDates {
                    Text("Não há datas de aporte restantes. Simule um novo prazo para avaliar a faixa.")
                } else if plan.low == nil || plan.high == nil {
                    Text("Informe os aportes mínimo e máximo para comparar as hipóteses.")
                } else {
                    Text("Não foi possível avaliar a faixa. Confira os valores e se há datas de aporte até o prazo.")
                }
            case .shortfall:
                if let gap = evidence.minimumGap {
                    Text("Mesmo com o maior aporte, faltariam \(Money(gap).formatted(currency)) no prazo.")
                        .font(.headline)
                }
            case .uncertain:
                Text("Só parte da faixa atingiria o objetivo. O resultado depende do aporte mensal.")
            case .covered:
                if evidence.result?.status == .reached {
                    Text("A reserva já cobre o objetivo, sem novos aportes.")
                } else {
                    Text("Mesmo o menor aporte da faixa cobriria o objetivo no prazo.")
                }
            }

            if evidence.verdict != .incomplete {
                DisclosureGroup("Conferir regra e valores") {
                    GoalAlertDetails(plan: plan, evidence: evidence)
                        .padding(.vertical, 6)
                }
            }
            Text("A faixa representa hipóteses sem probabilidade atribuída. A simulação não confirma a capacidade de aporte nem cria ou altera alertas.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let onReview {
                Button("Rever hipótese", action: onReview)
            } else {
                Text("Use “Rever hipótese” para ajustar o aporte ou o prazo.")
            }
        }
    }
}
#endif
