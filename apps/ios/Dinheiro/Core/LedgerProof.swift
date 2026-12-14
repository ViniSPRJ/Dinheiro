import Foundation

/// User-supplied evidence for one ledger version. Never substitute acquisition cost for a quote.
struct LedgerProof {
    let brl, usd: Decimal
    let inBRL, inUSD: Decimal?

    static func close(_ ledger: WealthLedger, balances: [String: String], valuations: [String: String],
                      currencies: [String: String], included: Set<String>, liabilitiesConfirmed: Bool,
                      quote: PTAX?) -> LedgerProof? {
        guard liabilitiesConfirmed, ledger.coverageReady == true,
              let date = ledger.asOf, date.count == 10, CivilDate.display(date) != nil,
              let holdings = ledger.holdings, holdings.count == ledger.positions.count,
              Set(holdings.map(\.id)).count == holdings.count,
              included.isSubset(of: Set(holdings.map(\.id))),
              !ledger.accounts.isEmpty, (try? ledger.validated()) != nil,
              ledger.totals.allSatisfy({ $0.unsplitDebt.value == 0 && $0.pendingCredits.value == 0 && $0.pendingDebits.value == 0 })
        else { return nil }

        var native = [String: Decimal]()
        for account in ledger.accounts {
            guard account.difference.value == 0, let raw = balances[account.id],
                  let value = amount(raw), value == account.closing.value else { return nil }
            native[account.currency, default: 0] += value
        }
        let brokerages = Set(ledger.accounts.filter { $0.kind == "INVESTMENT" }.map(\.id))
        for holding in holdings {
            if included.contains(holding.id) {
                guard let id = holding.brokerageId, brokerages.contains(id) else { return nil }
                continue
            }
            guard let raw = valuations[holding.id], let value = amount(raw), value >= 0,
                  let currency = currencies[holding.id], ["BRL", "USD"].contains(currency) else { return nil }
            native[currency, default: 0] += value
        }
        let brl = native["BRL"] ?? 0, usd = native["USD"] ?? 0
        guard let quote, valid(quote, on: date) else {
            return LedgerProof(brl: brl, usd: usd, inBRL: native["USD"] == nil ? brl : nil,
                               inUSD: native["BRL"] == nil ? usd : nil)
        }
        return LedgerProof(brl: brl, usd: usd, inBRL: rounded(brl + usd * quote.rate.value),
                           inUSD: rounded(usd + brl / quote.rate.value))
    }

    static func valid(_ quote: PTAX, on date: String) -> Bool {
        quote.date == date && quote.rate.value > 0 && quote.rate.value < 1_000_000 &&
            rounded(quote.rate.value, scale: 8) == quote.rate.value
    }

    static func amount(_ text: String) -> Decimal? {
        guard text.wholeMatch(of: /-?[0-9]{1,13},[0-9]{2}/) != nil else { return nil }
        return Decimal(string: text.replacing(",", with: "."), locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func rounded(_ value: Decimal, scale: Int = 2) -> Decimal {
        var input = value, result = Decimal.zero
        NSDecimalRound(&result, &input, scale, .plain)
        return result
    }
}
