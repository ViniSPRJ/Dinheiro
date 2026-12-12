import Foundation

// Rota "investments": a moeda não vem no payload. totalInvested é valor
// aplicado (custo), nunca cotação de mercado nem rentabilidade.
struct PortfolioDTO: Decodable, Sendable {
    struct Position: Decodable, Sendable, Identifiable {
        let id: String
        let name: String
        let ticker: String?
        let accountId: String?
        let totalInvested: Money
    }
    let investments: [Position]
    let totalInvested: Money
}
