#if os(macOS)
import SwiftUI

struct GoalAlertPanel: View {
    @Environment(\.dismiss) private var dismiss
    @State private var demo = GoalAlertDemo()
    @State private var comparing = false
    @State private var details = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Viagem · Revisão semanal").font(.system(.title, design: .serif).bold())
            Text("Ensaio fictício em BRL. Cada avanço traz um novo fechamento. Fechar descarta o ensaio.")
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Fechamento de \(date(demo.date))").font(.headline)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(title).font(.title2.bold())
                        Text(explanation).fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16).background(.indigo.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    if demo.canMute, let next = demo.nextDate {
                        HStack {
                            Button("Adiar até \(date(next))") { demo.snooze() }
                            Button("Dispensar") { demo.dismissAlert() }
                        }
                        Text("O alerta volta se a falta mínima mudar ou o adiamento vencer. A avaliação exige uma reserva confirmada.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if let plan = demo.plan(), let evidence = demo.evidence {
                        DisclosureGroup("Como calculamos", isExpanded: $details) {
                            GoalAlertDetails(plan: plan, evidence: evidence).padding(.top, 8)
                        }
                        Divider()
                        Toggle("Simular mais dois meses, até 30/09/2026", isOn: $comparing)
                        if comparing, let alternative = demo.plan(extended: true),
                           let result = try? alternative.project(), let final = result.points.last {
                            LabeledContent("Saldo com R$ 800 por mês", value: Money(final.base).formatted("BRL"))
                            LabeledContent("Falta no prazo simulado", value: Money(result.shortfall).formatted("BRL"))
                            Text("Esta hipótese não altera o prazo de julho nem resolve o alerta.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }.padding(.trailing, 12).monospacedDigit()
            }
            Divider()
            HStack {
                Button("Reiniciar ensaio") { demo = GoalAlertDemo(); comparing = false; details = false }
                Spacer()
                Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction)
                if let next = demo.nextDate {
                    Button("Avançar para \(date(next))") {
                        comparing = false
                        demo.advance()
                    }.buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(22).frame(minWidth: 660, minHeight: 540)
    }

    private var title: String {
        switch demo.state {
        case .uncertain: "Resultado incerto"
        case .new: "Novo alerta de insuficiência"
        case .ongoing: "Insuficiência persiste"
        case .snoozed(let day): "Adiado até \(date(day))"
        case .dismissed: "Alerta dispensado"
        case .suspended: "Avaliação suspensa"
        case .reopened: "Alerta reaberto"
        case .resolved: "Alerta resolvido"
        }
    }

    private var explanation: String {
        switch demo.state {
        case .uncertain: return "A faixa ainda alcança a meta. Não há alerta. No próximo fechamento, o aporte máximo cai de R$ 1.000 para R$ 900."
        case .suspended: return "Falta confirmar a reserva da conta em reais. Último fechamento válido em \(date(demo.lastValid))."
        case .resolved: return "A reserva confirmada subiu de R$ 400 para R$ 2.900. Mesmo com cinco aportes de R$ 700, a projeção alcança R$ 6.400 em julho."
        case .dismissed, .snoozed: return "O plano continua igual. Você pode conferir os dados e simular outro prazo."
        default:
            guard let gap = demo.evidence?.minimumGap else { return "Confira as fontes." }
            let reason = demo.date == "2026-02-28" ? "A reserva voltou a ser confirmada e restam cinco aportes em vez de seis. " : ""
            return reason + "Mesmo com R$ 900 por mês, faltam \(Money(gap).formatted("BRL")) em julho. A capacidade de aumentar o aporte é desconhecida."
        }
    }

    private func date(_ iso: String) -> String { CivilDate.display(iso) ?? iso }
}
#endif
