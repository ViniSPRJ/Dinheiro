import Foundation

/// Razão de contas. Saldos são assinados por conta, inclusive cartão e dívida.
/// Não é patrimônio consolidado: os totais são separados por moeda e nunca misturam BRL com USD.
struct WealthLedger: Decodable, Sendable {
    // Older servers can still show the ledger but cannot attest to its coverage.
    let asOf: String?
    let coverageReady: Bool?
    let holdings: [Holding]?
    struct Holding: Identifiable, Decodable, Sendable {
        let id, name: String
        let brokerageId: String?
    }
    let accounts: [Account]
    let totals: [Total]
    let entries: [Entry]
    /// Mensagens em português.
    let issues: [String]
    /// Nomes, sem soma.
    let positions: [String]
    let availablePurchases: [Position]
    struct Position: Identifiable, Decodable, Sendable {
        let id, name, date, currency, accountId: String
        let cost: Money
    }
    let version: String

    struct Account: Identifiable, Decodable, Sendable {
        let id: String
        let name: String
        /// Valor do Prisma, em inglês.
        let kind: String
        let currency: String
        let opening: Money
        let closing: Money
        let expected: Money
        let difference: Money
    }

    struct Total: Decodable, Sendable {
        let currency: String
        let opening: Money
        let closing: Money
        let income: Money
        let expense: Money
        let internalTransfers: Money
        let cardPayments: Money
        let pendingCredits, pendingDebits, unsplitDebt: Money
        let purchases: Money
        let principal: Money
        let interest: Money
        let difference: Money
    }

    struct Entry: Identifiable, Decodable, Sendable {
        let id: String
        let date: String
        let description: String
        /// Em português, por exemplo "Pagamento de dívida".
        let kind: String
        let currency: String
        let amount: Money
        /// Ids de conta de origem e destino, quando houver.
        let from: String?
        let to: String?
        let interest: Money
    }

    /// Confere a consistência do relatório. Qualquer falha lança `APIError.invalidResponse`.
    func validated() throws -> WealthLedger {
        let supported: Set<String> = ["BRL", "USD"]
        func check(_ condition: Bool) throws {
            guard condition else { throw APIError.invalidResponse }
        }

        // Contas: ids únicos, moeda suportada e diferença igual a fechamento − esperado.
        try check(Set(accounts.map(\.id)).count == accounts.count)
        for account in accounts {
            try check(supported.contains(account.currency))
            try check(account.difference.value == account.closing.value - account.expected.value)
        }
        let accountsByID = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })

        try check(Set(availablePurchases.map(\.id)).count == availablePurchases.count)
        for position in availablePurchases {
            try check(accountsByID[position.accountId]?.currency == position.currency && position.cost.value > 0)
        }

        // Totais: uma linha por moeda, com soma exata das contas daquela moeda.
        // Toda moeda com conta precisa ter total.
        try check(Set(totals.map(\.currency)).count == totals.count)
        try check(Set(accounts.map(\.currency)).isSubset(of: Set(totals.map(\.currency))))
        for total in totals {
            try check(supported.contains(total.currency))
            let flow = total.income.value - total.expense.value - total.purchases.value
            let pending = total.pendingCredits.value - total.pendingDebits.value
            try check(total.opening.value + flow + pending + total.difference.value == total.closing.value)
            let own = accounts.filter { $0.currency == total.currency }
            try check(total.opening.value == own.reduce(Decimal.zero) { $0 + $1.opening.value })
            try check(total.closing.value == own.reduce(Decimal.zero) { $0 + $1.closing.value })
            try check(total.difference.value == own.reduce(Decimal.zero) { $0 + $1.difference.value })
        }

        // Lançamentos: ids únicos, moeda suportada, valor positivo e 0 ≤ juros ≤ valor.
        // Cada referência precisa existir e ter a mesma moeda do lançamento.
        try check(Set(entries.map(\.id)).count == entries.count)
        var expected = accountsByID.mapValues { $0.opening.value }
        for entry in entries {
            try check(entry.from != entry.to && (entry.interest.value == 0 || (entry.from != nil && entry.to != nil)))
            if let from = entry.from { expected[from, default: 0] -= entry.amount.value }
            if let to = entry.to { expected[to, default: 0] += entry.amount.value - entry.interest.value }
            try check(supported.contains(entry.currency))
            try check(entry.amount.value > 0)
            try check(entry.interest.value >= 0 && entry.interest.value <= entry.amount.value)
            for reference in [entry.from, entry.to].compactMap({ $0 }) {
                guard let account = accountsByID[reference] else { throw APIError.invalidResponse }
                try check(account.currency == entry.currency)
            }
        }
        for account in accounts { try check(expected[account.id] == account.expected.value) }
        return self
    }
}

struct WealthPair: Encodable, Sendable {
    let debitId: String
    let creditId: String
    let interest: String
}

struct WealthPurchase: Encodable, Sendable {
    let debitId: String
    let positionId: String
}
