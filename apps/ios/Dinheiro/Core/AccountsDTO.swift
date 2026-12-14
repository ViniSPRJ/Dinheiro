import Foundation

// Modelagem de contas para os endpoints de accounts. isActive e isArchived
// são obrigatórios: sem eles, não dá para distinguir saldo ativo de encerrado.
struct AccountsDTO: Decodable, Sendable {
    struct Account: Decodable, Sendable, Identifiable {
        let id: String
        let name: String
        let institution: String?
        let currency: String
        let currentBalance: Money
        let isActive: Bool
        let isArchived: Bool
    }

    let accounts: [Account]

    // Saldos ativos por moeda. Contas inativas ou arquivadas não compõem o
    // total, e moedas distintas nunca são mescladas.
    var activeBalances: [String: Decimal] {
        var totals: [String: Decimal] = [:]
        for account in accounts where account.isActive && !account.isArchived {
            totals[account.currency, default: 0] += account.currentBalance.value
        }
        return totals
    }
}
