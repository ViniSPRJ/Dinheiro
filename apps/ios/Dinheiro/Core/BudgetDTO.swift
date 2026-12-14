import Foundation

/// GET budgets. O limite efetivo já incorpora o saldo acumulado.
struct BudgetDTO: Decodable, Sendable {
    let budgets: [Budget]

    struct Budget: Decodable, Identifiable, Sendable {
        enum Period: String, Decodable, Sendable {
            case weekly = "WEEKLY"
            case monthly = "MONTHLY"
            case yearly = "YEARLY"
        }

        struct Category: Decodable, Sendable {
            let name: String
        }

        let id: String
        let category: Category
        let period: Period
        let effectiveAmount: Money
        let spent: Money
        let percentUsed: Decimal

        // O servidor calcula gastos do mês inclusive para limites semanais e anuais.
        // Só comparar quando o chamador confirmar uma moeda comum ao limite e às despesas.
        func usage(confirmedCurrency: String?) -> Usage? {
            guard period == .monthly, let currency = confirmedCurrency,
                  currency == "BRL" || currency == "USD" else { return nil }
            return Usage(currency: currency,
                         percentage: effectiveAmount.value > 0 ? percentUsed : nil,
                         excess: Money(max(0, spent.value - effectiveAmount.value)))
        }

        struct Usage: Sendable {
            let currency: String
            let percentage: Decimal?
            let excess: Money
        }
    }
}
