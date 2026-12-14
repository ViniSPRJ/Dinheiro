import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private func history(version: String = "v1", ready: Bool = true, count: Int = 1) throws -> WealthLedger {
    let value = Money(35.50)
    let closing = Money(100 - value.value * Decimal(count))
    let account = WealthLedger.Account(id: "a", name: "Conta teste", kind: "CHECKING", currency: "BRL",
                                      opening: Money(100), closing: closing, expected: closing, difference: Money(0))
    let total = WealthLedger.Total(currency: "BRL", opening: Money(100), closing: closing, income: Money(0),
        expense: Money(100 - closing.value), internalTransfers: Money(0), cardPayments: Money(0),
        pendingCredits: Money(0), pendingDebits: Money(0), unsplitDebt: Money(0), purchases: Money(0),
        principal: Money(0), interest: Money(0), difference: Money(0))
    let entries = (0..<count).map {
        WealthLedger.Entry(id: "e\($0)", date: "2026-12-01", description: "Livraria", kind: "Saída",
                           currency: "BRL", amount: value, from: "a", to: nil, interest: Money(0))
    }
    return try WealthLedger(asOf: "2026-12-02", coverageReady: ready, holdings: [], accounts: [account],
        totals: [total], entries: entries, issues: [], positions: [], availablePurchases: [], version: version).validated()
}

@Test func receiptReviewRequiresRevalidation() throws {
    var draft = ReceiptReview(text: "Recibo fictício\nTOTAL R$ 35,50")
    let ledger = try history()
    #expect(draft.matches(ledger) == nil)
    draft.accountID = "a"
    draft.date = "2026-12-01"
    let entry = try #require(draft.matches(ledger)?.first)
    #expect(draft.revalidated(entry, version: ledger.version, latest: ledger)?.id == "e0")
    for other in try [history(version: "v2"), history(ready: false), history(count: 2), history(count: 0)] {
        #expect(draft.revalidated(entry, version: ledger.version, latest: other) == nil)
    }
    draft.amount = "35,51"
    #expect(draft.revalidated(entry, version: ledger.version, latest: ledger) == nil)
    draft.date = "2026-12-03"
    #expect(draft.matches(ledger) == nil)
}

@Test func receiptReviewRequiresManualCorrectionForAmbiguity() throws {
    let ledger = try history()
    #expect(ReceiptReview(text: "TOTAL R$ 35,50").amount.isEmpty)
    var draft = ReceiptReview(text: "Recibo fictício\nTOTAL R$ 35,50\nTOTAL R$ 40,00")
    draft.accountID = "a"
    draft.date = "2026-12-01"
    #expect(draft.matches(ledger) == nil)
    draft.amount = "35,50"
    draft.currency = "USD"
    #expect(draft.matches(ledger) == nil)
    draft.currency = "BRL"
    #expect(draft.matches(ledger)?.count == 1)
}

@Test func receiptExampleUsesOnlyOneUnambiguousDate() throws {
    let text = "Recibo fictício\nTOTAL R$ 35,50\n"
    for date in ["01/02/2026", "31/02/2026", "13/12/2026\n14/12/2026"] {
        #expect(ReceiptReview(text: text + date).date.isEmpty)
    }
    var draft = ReceiptReview(text: text + "13/12/2026")
    #expect(draft.date == "2026-12-13")
    let example = try ReceiptReview.example()
    #expect(draft.matches(example) == nil)
    draft.accountID = "paper"
    #expect(draft.matches(example)?.map(\.id) == ["purchase"])
}
