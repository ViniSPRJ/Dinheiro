import Foundation

// A moeda de aquisição pode faltar em registros legados. totalInvested é valor
// aplicado (custo), nunca cotação de mercado nem rentabilidade.
struct PortfolioDTO: Decodable, Sendable {
    struct Position: Decodable, Sendable, Identifiable {
        let id: String
        let name: String
        let ticker: String?
        let accountId: String?
        let acquisitionCurrency: String?
        let totalInvested: Money
    }
    // O agregado legado soma moedas distintas e pode perder precisão.
    let investments: [Position]
}

extension PortfolioDTO {
    func cost(in fx: DisplayFX) -> Decimal? {
        var sum: Decimal = 0
        for position in investments {
            guard let code = position.acquisitionCurrency,
                  let value = fx.convert(position.totalInvested.value, from: code) else { return nil }
            sum += value
        }
        return sum
    }
}
