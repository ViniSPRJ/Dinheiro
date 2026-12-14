import Foundation

/// GET dividends/summary sem filtro de ano. A API não informa a moeda
/// do pagamento. A moeda de aquisição do ativo não a substitui.
struct DividendDTO: Decodable, Sendable {
    struct Investment: Decodable, Sendable {
        let investmentId: String
        let name: String
        let ticker: String?
        let totalReceived: Money
    }

    // Os totais globais e por tipo podem misturar moedas. Nunca os somar
    // nem inferir rendimentos futuros a partir do resumo por ativo.
    let byInvestment: [Investment]

    /// Requer comprovação de uma única moeda de pagamento por ativo no
    /// período inteiro. Uma origem ausente impede apresentar soma parcial.
    func totalsByCurrency(confirmedPayments: [String: String]) -> [String: Decimal]? {
        var totals: [String: Decimal] = [:]
        var seen = Set<String>()
        for item in byInvestment {
            guard seen.insert(item.investmentId).inserted,
                  let code = confirmedPayments[item.investmentId],
                  code == "BRL" || code == "USD" else { return nil }
            var subtotal = totals[code] ?? 0
            var amount = item.totalReceived.value
            var sum = Decimal.zero
            guard NSDecimalAdd(&sum, &subtotal, &amount, .plain) == .noError else { return nil }
            totals[code] = sum
        }
        return totals
    }
}
