#if os(macOS)
import SwiftUI

struct GoalBudgetPanel: View {
    let plan: GoalSimulation
    let result: GoalSimulation.Result
    let currency: String

    @State private var text = ""
    @State private var confirmed = false
    @State private var flow: GoalCashFlow?
    @State private var failure: String?

    var body: some View {
        if result.points.count > 1, plan.currency == currency, result.currency == currency {
            Section("Orçamento hipotético · \(currency)") {
                Text("Simulação opcional com dados fictícios. A capacidade real continua desconhecida.")
                    .foregroundStyle(.secondary)
                if let flow {
                    ScrollView([.vertical, .horizontal]) {
                        GoalCashFlowView(flow: flow, currency: currency).fixedSize()
                    }
                    .frame(maxHeight: 280)
                    HStack {
                        Button("Rever orçamento") { reset() }
                        Button("Descartar") { text = ""; reset() }
                    }
                } else {
                    DisclosureGroup("Comparar parcelas com o saldo livre") {
                        Text("Cole uma linha por data da projeção, incluindo o cabeçalho. Use tabulações ou ponto e vírgula e valores com vírgula e duas casas, sem milhar. Só o saldo livre pode ser negativo.")
                        Text(GoalBudgetInput.header).font(.caption.monospaced()).textSelection(.enabled)
                        Text("Saldo livre = renda líquida − despesas essenciais e discricionárias − compromissos restantes − outras reservas. Exclua os aportes desta meta.")
                        DisclosureGroup("Datas de aporte (\(result.points.count - 1))") {
                            ScrollView {
                                Text(result.points.dropFirst().map(\.date).joined(separator: "\n"))
                                    .monospacedDigit().textSelection(.enabled)
                            }.frame(maxHeight: 100)
                        }
                        TextEditor(text: $text)
                            .font(.body.monospaced()).frame(height: 100)
                            .accessibilityLabel("Orçamento fictício por data em \(currency)")
                            .onChange(of: text) { reset() }
                        Toggle("Conferi todas as datas e não contei valores em duplicidade.", isOn: $confirmed)
                        if let failure { Text(failure).foregroundStyle(.orange) }
                        HStack {
                            Button("Comparar") {
                                do {
                                    flow = try GoalBudgetInput.assess(text, result: result, confirmed: confirmed)
                                } catch {
                                    failure = error.localizedDescription
                                }
                            }.disabled(!confirmed || text.isEmpty)
                            Button("Limpar") { text = ""; reset() }
                        }
                    }
                }
            }
            .privacySensitive()
            .onDisappear { text = ""; reset() }
        }
    }

    private func reset() {
        confirmed = false
        flow = nil
        failure = nil
    }
}
#endif
