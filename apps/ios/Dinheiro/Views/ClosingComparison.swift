#if os(macOS)
import SwiftUI

struct ClosingComparison: View {
    let points: [ClosingPoint]

    @State private var currency = "BRL"

    private var before: ClosingPoint? { points.first }
    private var after: ClosingPoint? { points.last }
    private var change: ClosingChange? {
        guard let before, let after else { return nil }
        return ClosingChange.compare(before, after, currency: currency)
    }

    var body: some View {
        Form {
            if points.count != 2 {
                Text("Sem fechamentos.").foregroundStyle(.secondary)
            } else {
                Section("Simulação · valores informados") {
                    LabeledContent("Início e fim", value: points.map { CivilDate.display($0.date) ?? $0.date }.joined(separator: " → "))
                    Picker("Moeda", selection: $currency) {
                        Text("BRL").tag("BRL")
                        Text("USD").tag("USD")
                    }
                    .pickerStyle(.segmented)
                }
                if let before, let after {
                    Section("Valores nativos") {
                        LabeledContent("BRL", value: "\(Money(before.brl).formatted("BRL")) → \(Money(after.brl).formatted("BRL"))")
                        LabeledContent("USD", value: "\(Money(before.usd).formatted("USD")) → \(Money(after.usd).formatted("USD"))")
                    }
                    Section("PTAX de venda · Banco Central") {
                        LabeledContent("PTAX (BRL por USD)", value: "\(rateText(before)) → \(rateText(after))")
                    }
                    if let change {
                        Section("Decomposição em \(currency)") {
                            LabeledContent("Início", value: money(change.before))
                            LabeledContent("Fim", value: money(change.after))
                            LabeledContent("Variação", value: money(change.change))
                            LabeledContent("Mudança dos saldos", value: money(change.balance))
                            LabeledContent("Câmbio", value: money(change.fx))
                            LabeledContent("Ajuste de arredondamento", value: money(change.adjustment))
                            Text("A mudança dos saldos usa a taxa final. O efeito do câmbio aplica a diferença das taxas ao saldo inicial. A variação inclui movimentações e não mede rentabilidade.").font(.caption)
                        }
                    } else {
                        Section("Estado") {
                            Text("Comparação indisponível. Confira as duas datas, os valores e as taxas de venda.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 480, minHeight: 420)
    }

    private func money(_ value: Decimal) -> String {
        Money(value).formatted(currency)
    }

    private func rateText(_ point: ClosingPoint) -> String {
        point.rate.map { "\($0)" } ?? "sem taxa"
    }
}
#endif
