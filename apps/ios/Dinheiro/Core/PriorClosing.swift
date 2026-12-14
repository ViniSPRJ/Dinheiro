import Foundation

/// A manual reconstruction with the same scope and investment inclusions as today's proof.
struct PriorClosing {
    let date: String
    let balances: [String: String]
    let valuations: [String: String]
    let confirmed: Bool

    func point(ledger: WealthLedger, currencies: [String: String], included: Set<String>,
               quote: PTAX?) -> ClosingPoint? {
        guard confirmed, let end = ledger.asOf, date >= "1994-07-01", date < end,
              CivilDay(serverDate: date)?.iso == date, ledger.coverageReady == true,
              let holdings = ledger.holdings, !ledger.accounts.isEmpty,
              Set(balances.keys) == Set(ledger.accounts.map(\.id)),
              included.isSubset(of: Set(holdings.map(\.id))),
              Set(valuations.keys) == Set(holdings.map(\.id)).subtracting(included)
        else { return nil }
        var totals = ["BRL": Decimal.zero, "USD": Decimal.zero]
        for account in ledger.accounts {
            guard let raw = balances[account.id], let value = LedgerProof.amount(raw),
                  account.kind != "LOAN" || value <= 0,
                  totals[account.currency] != nil else { return nil }
            totals[account.currency, default: 0] += value
        }
        for holding in holdings {
            if included.contains(holding.id) {
                guard let id = holding.brokerageId,
                      ledger.accounts.contains(where: { $0.id == id && $0.kind == "INVESTMENT" })
                else { return nil }
                continue
            }
            guard let raw = valuations[holding.id], let value = LedgerProof.amount(raw), value >= 0,
                  let currency = currencies[holding.id], totals[currency] != nil else { return nil }
            totals[currency, default: 0] += value
        }
        let rate = quote.flatMap { LedgerProof.valid($0, on: date) ? $0.rate.value : nil }
        return ClosingPoint(date: date, brl: totals["BRL"] ?? 0, usd: totals["USD"] ?? 0, rate: rate)
    }
}
