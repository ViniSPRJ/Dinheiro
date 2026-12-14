#if os(macOS)
import SwiftUI

/// Bloco "Fluxo de caixa" da visão geral: receitas, despesas e saldo derivado.
/// Sem fundo e sem data (a data fica no cabeçalho geral).
/// Valores ausentes aparecem como "Indisponível" e as barras ficam vazias.
struct OverviewCashSummary: View {
    let income: Decimal?
    let expenses: Decimal?
    let currency: String

    private var balance: Decimal? {
        guard let income, let expenses else { return nil }
        return income - expenses
    }

    private var shares: (income: Double, expenses: Double) {
        guard let income, let expenses else { return (0, 0) }
        let top = max(income, expenses, 0)
        guard top > 0 else { return (0, 0) }
        return (Self.share(income, of: top), Self.share(expenses, of: top))
    }

    private var receitaColor: Color { Color(red: 0.66, green: 0.63, blue: 0.94) }
    private var despesaColor: Color { Color(red: 0.43, green: 0.38, blue: 0.79) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Fluxo de caixa")
                .font(.system(size: 22, design: .serif).weight(.semibold))

            row("Receitas", value: income, share: shares.income, color: receitaColor)
            row("Despesas", value: expenses, share: shares.expenses, color: despesaColor)

            HStack(alignment: .firstTextBaseline) {
                Text("Saldo do mês")
                    .font(.body)
                Spacer(minLength: 8)
                Text(balanceText)
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ title: String, value: Decimal?, share: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.body)
                Spacer(minLength: 8)
                Text(money(value))
                    .font(.body.weight(.semibold)).layoutPriority(1)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            bar(share: share, color: color)
        }
        .accessibilityElement(children: .combine)
    }

    private func bar(share: Double, color: Color) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(color)
                    .frame(width: proxy.size.width * share)
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }

    private var balanceText: String {
        guard let balance else { return "Indisponível" }
        let text = Money(balance).formatted(currency)
        return balance > 0 ? "+" + text : text
    }

    private func money(_ value: Decimal?) -> String {
        guard let value else { return "Indisponível" }
        return Money(value).formatted(currency)
    }

    /// Proporção do valor em relação ao maior dos dois, limitada a 0...1.
    private static func share(_ value: Decimal, of top: Decimal) -> Double {
        let ratio = NSDecimalNumber(decimal: value / top).doubleValue
        return min(max(ratio, 0), 1)
    }
}
#endif
