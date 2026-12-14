import Foundation

/// Local evidence only. Neither the document nor these filters leave the Mac.
struct ReceiptReview: Equatable {
    var accountID = ""
    var date = ""
    var currency = ""
    var amount = ""

    init(text: String) {
        guard ReceiptHint.isExample(text), let hint = ReceiptHint.total(text) else { return }
        currency = String(hint.prefix(3))
        amount = String(hint.dropFirst(4))
        let dates = text.matches(of: /\b([0-9]{2})\/([0-9]{2})\/([0-9]{4})\b/)
        if dates.count == 1, let match = dates.first, let day = Int(match.1), day > 12 {
            let iso = "\(match.3)-\(match.2)-\(match.1)"
            if CivilDay(serverDate: iso)?.iso == iso, iso >= "1994-07-01" { date = iso }
        }
    }

    func matches(_ ledger: WealthLedger) -> [WealthLedger.Entry]? {
        guard ledger.coverageReady == true, !ledger.version.isEmpty,
              let end = ledger.asOf, CivilDay(serverDate: end)?.iso == end, date <= end,
              ledger.accounts.contains(where: { $0.id == accountID && $0.currency == currency && $0.difference.value == 0 })
        else { return nil }
        return ReceiptMatch.candidates(in: ledger.entries, accountID: accountID, date: date,
                                       currency: currency, amount: amount)
    }

    func revalidated(_ selected: WealthLedger.Entry, version: String,
                     latest: WealthLedger) -> WealthLedger.Entry? {
        guard version == latest.version, let matches = matches(latest), matches.count == 1,
              let current = matches.first, !current.id.isEmpty, current.id == selected.id,
              current.description == selected.description, current.kind == selected.kind
        else { return nil }
        return current
    }
}

extension ReceiptReview {
    static func example() throws -> WealthLedger {
        let opening = Money(100), paid = Money(35.50), closing = Money(64.50), zero = Money(0)
        let account = WealthLedger.Account(id: "paper", name: "Conta de exemplo", kind: "CHECKING",
            currency: "BRL", opening: opening, closing: closing, expected: closing, difference: zero)
        let total = WealthLedger.Total(currency: "BRL", opening: opening, closing: closing,
            income: zero, expense: paid, internalTransfers: zero, cardPayments: zero,
            pendingCredits: zero, pendingDebits: zero, unsplitDebt: zero, purchases: zero,
            principal: zero, interest: zero, difference: zero)
        let entry = WealthLedger.Entry(id: "purchase", date: "2026-12-13", description: "Papelaria · Caderno",
            kind: "Saída", currency: "BRL", amount: paid, from: account.id, to: nil, interest: zero)
        return try WealthLedger(asOf: entry.date, coverageReady: true, holdings: [], accounts: [account],
            totals: [total], entries: [entry], issues: [], positions: [], availablePurchases: [],
            version: "example-1").validated()
    }
}
