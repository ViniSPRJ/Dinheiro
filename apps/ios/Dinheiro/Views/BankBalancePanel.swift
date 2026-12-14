#if os(macOS)
import SwiftUI

struct BankBalancePanel: View {
    let review: BankReview
    let currency: String
    @State private var opening = ""
    @State private var closing = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Conferir saldos").font(.system(size: 19, weight: .medium, design: .serif))
                Spacer()
                Text(currency).font(.caption.bold())
            }
            Text("Movimento do extrato inteiro, incluindo linhas já conhecidas. Informe os saldos do mesmo período.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                TextField("Saldo inicial", text: $opening, prompt: Text("Inicial · 0,00"))
                TextField("Saldo final", text: $closing, prompt: Text("Final · 0,00"))
            }
            .textFieldStyle(.roundedBorder)
            if let result = review.balance(opening: opening, closing: closing) {
                let credits = Money(review.statement.credits[currency] ?? 0).formatted(currency)
                let debits = Money(review.statement.debits[currency] ?? 0).formatted(currency)
                Text("Inicial + \(credits) − \(debits) = \(Money(result.expected).formatted(currency))")
                    .font(.callout.monospacedDigit())
                Label(result.difference == 0 ? "Saldo do extrato confere" :
                    "Final informado menos calculado · \(Money(result.difference).formatted(currency))",
                    systemImage: result.difference == 0 ? "checkmark.circle" : "exclamationmark.triangle")
                    .foregroundStyle(result.difference == 0 ? Color.primary : Color.warning)
            } else {
                Text("Use vírgula e dois decimais, sem separador de milhar.").font(.caption)
            }
        }
        .padding(14)
        .background(Color.primaryBrand.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
    }
}
#endif
