import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

struct PDFImportTests {
    private let accountID = "checking-test"
    private let version = String(repeating: "a", count: 64)

    private func ledger(ready: Bool = true, kind: String = "CHECKING", currency: String = "BRL",
                        asOf: String? = "2026-12-10", version: String? = nil) throws -> WealthLedger {
        let account = WealthLedger.Account(id: accountID, name: "Conta sintética", kind: kind,
            currency: currency, opening: Money(100), closing: Money(100), expected: Money(100), difference: Money(0))
        let total = WealthLedger.Total(currency: currency, opening: Money(100), closing: Money(100), income: Money(0),
            expense: Money(0), internalTransfers: Money(0), cardPayments: Money(0), pendingCredits: Money(0),
            pendingDebits: Money(0), unsplitDebt: Money(0), purchases: Money(0), principal: Money(0),
            interest: Money(0), difference: Money(0))
        return WealthLedger(asOf: asOf, coverageReady: ready, holdings: [], accounts: [account], totals: [total],
            entries: [], issues: [], positions: [], availablePurchases: [], version: version ?? self.version)
    }

    private func review(_ rows: [SantanderStatement.Row]) -> SantanderReview {
        SantanderReview(statement: SantanderStatement(start: "2026-12-01", end: "2026-12-10", opening: 100,
            closing: 100, credits: 0, debits: 0, rows: rows))
    }

    private func row(_ date: String = "2026-12-05", _ description: String = "Compra sintética",
                     _ amount: Decimal = Decimal(string: "-12.34")!) -> SantanderStatement.Row {
        .init(page: 1, date: date, description: description, amount: amount, balance: 100)
    }

    private func decisions(for review: SantanderReview, ledger: WealthLedger) throws -> PDFDecisions {
        try PDFDecisions(lines: PDFReconciliation.compare(review: review, ledger: ledger, accountID: accountID))
    }

    @Test func createsPartialDraftFromExplicitDistinctNoMatchChoicesInDocumentOrder() throws {
        let sourceReview = review([row("2026-12-05", "Primeira", -12.34), row("2026-12-04", "Ignorada", -4),
                                  row("2026-12-03", "Terceira", 7.10)])
        let sourceLedger = try ledger()
        var choices = try decisions(for: sourceReview, ledger: sourceLedger)
        try choices.set(.distinct, for: 0)
        try choices.set(.distinct, for: 2)

        let draft = try PDFImport.make(review: sourceReview, decisions: choices, ledger: sourceLedger,
                                       accountID: accountID, sourceIDs: [0: "pdf:line-1", 2: "pdf_line.3"])
        #expect(draft.source == "santander-pdf-test")
        #expect(draft.accountId == accountID)
        #expect(draft.currency == "BRL")
        #expect(draft.pdfVersion == version)
        #expect(draft.rows.map(\.sourceId) == ["pdf:line-1", "pdf_line.3"])
        #expect(draft.rows.map(\.date) == ["2026-12-05", "2026-12-03"])
        #expect(draft.rows.map(\.amount) == ["-12.34", "7.10"])
        #expect(draft.rows.map(\.description) == ["Primeira", "Terceira"])
    }

    @Test func ignoresPendingAndLinkedLinesAndRequiresExplicitSelection() throws {
        let sourceReview = review([row(), row("2026-12-04", "Pendente", -4)])
        let sourceLedger = try ledger()
        let choices = try decisions(for: sourceReview, ledger: sourceLedger)
        #expect(throws: APIError.invalidResponse) {
            try PDFImport.make(review: sourceReview, decisions: choices, ledger: sourceLedger,
                               accountID: accountID, sourceIDs: [0: "explicit"])
        }

        let linkedReview = review([row()])
        let withCandidate = try ledgerWithEntry(.init(id: "linked-entry", date: "2026-12-05",
            description: "Compra sintética", kind: "Saída", currency: "BRL", amount: Money(12.34),
            from: accountID, to: nil, interest: Money(0)))
        var linked = try decisions(for: linkedReview, ledger: withCandidate)
        try linked.set(.linked("linked-entry"), for: 0)
        #expect(throws: APIError.invalidResponse) {
            try PDFImport.make(review: linkedReview, decisions: linked, ledger: withCandidate,
                               accountID: accountID, sourceIDs: [0: "explicit"])
        }
    }

    @Test func rejectsCandidateEvenWhenUserMarksItDistinctAfterComparison() throws {
        let sourceReview = review([row()])
        let candidate = WealthLedger.Entry(id: "existing", date: "2026-12-05", description: "Compra sintética",
            kind: "Saída", currency: "BRL", amount: Money(12.34), from: accountID, to: nil, interest: Money(0))
        // Balance is intentionally changed to keep the fixture's ledger valid with the entry.
        let withCandidate = try ledgerWithEntry(candidate)
        var choices = try decisions(for: sourceReview, ledger: withCandidate)
        try choices.set(.distinct, for: 0)
        #expect(throws: APIError.invalidResponse) {
            try PDFImport.make(review: sourceReview, decisions: choices, ledger: withCandidate,
                               accountID: accountID, sourceIDs: [0: "explicit"])
        }
    }

    private func ledgerWithEntry(_ entry: WealthLedger.Entry) throws -> WealthLedger {
        let account = WealthLedger.Account(id: accountID, name: "Conta sintética", kind: "CHECKING", currency: "BRL",
            opening: Money(100), closing: Money(87.66), expected: Money(87.66), difference: Money(0))
        let total = WealthLedger.Total(currency: "BRL", opening: Money(100), closing: Money(87.66), income: Money(0),
            expense: Money(12.34), internalTransfers: Money(0), cardPayments: Money(0), pendingCredits: Money(0),
            pendingDebits: Money(0), unsplitDebt: Money(0), purchases: Money(0), principal: Money(0), interest: Money(0), difference: Money(0))
        return WealthLedger(asOf: "2026-12-10", coverageReady: true, holdings: [], accounts: [account], totals: [total],
            entries: [entry], issues: [], positions: [], availablePurchases: [], version: version)
    }

    @Test func rejectsInvalidHistoryAccountDateIDsAmountsAndDescriptions() throws {
        let sourceReview = review([row()])
        let sourceLedger = try ledger()
        var choices = try decisions(for: sourceReview, ledger: sourceLedger)
        try choices.set(.distinct, for: 0)
        func rejected(_ ledger: WealthLedger? = nil,
                      review: SantanderReview? = nil, ids: [Int: String] = [0: "valid"]) {
            #expect(throws: APIError.invalidResponse) {
                try PDFImport.make(review: review ?? sourceReview, decisions: choices, ledger: ledger ?? sourceLedger,
                                   accountID: accountID, sourceIDs: ids)
            }
        }
        rejected(try ledger(ready: false))
        rejected(try ledger(kind: "SAVINGS"))
        rejected(try ledger(currency: "USD"))
        rejected(try ledger(asOf: "2026-12-04"))
        rejected(ids: [:])
        rejected(ids: [0: "bad id"])
        rejected(ids: [0: String(repeating: "x", count: 101)])
        rejected(review: review([row("2026-12-11")]))
        rejected(review: review([row("2026-12-05", "=SUM(A1)")]))
        rejected(review: review([row("2026-12-05", "Válida", 0)]))
        rejected(review: review([row("2026-12-05", "Válida", Decimal(string: "-12.341")!)]))
        rejected(review: review([row("2026-12-05", "Válida", Decimal(string: "1234567890123.00")!)]))
    }

    @Test func rejectsRepeatedIDsAcrossTwoEligibleRows() throws {
        let sourceReview = review([row("2026-12-05", "Primeira", -12.34), row("2026-12-04", "Segunda", -4)])
        let sourceLedger = try ledger()
        var choices = try decisions(for: sourceReview, ledger: sourceLedger)
        try choices.set(.distinct, for: 0)
        try choices.set(.distinct, for: 1)
        #expect(throws: APIError.invalidResponse) {
            try PDFImport.make(review: sourceReview, decisions: choices, ledger: sourceLedger,
                               accountID: accountID, sourceIDs: [0: "same", 1: "same"])
        }
    }

    @Test func acceptsExactly200RowsAndRejects201() throws {
        let rows = (1...201).map { index in
            row("2026-12-05", "Linha \(index)", Decimal(index) * -1)
        }
        let sourceReview = review(rows)
        let sourceLedger = try ledger()
        var choices = try decisions(for: sourceReview, ledger: sourceLedger)
        for index in rows.indices { try choices.set(.distinct, for: index) }
        let ids = Dictionary(uniqueKeysWithValues: rows.indices.map { ($0, "row-\($0)") })
        let twoHundred = review(Array(rows.prefix(200)))
        let firstTwoHundredIDs = Dictionary(uniqueKeysWithValues: (0..<200).map { ($0, "row-\($0)") })
        let firstTwoHundredChoices = try decisions(for: twoHundred, ledger: sourceLedger)
        var selectedTwoHundred = firstTwoHundredChoices
        for index in 0..<200 { try selectedTwoHundred.set(.distinct, for: index) }

        let draft = try PDFImport.make(review: twoHundred, decisions: selectedTwoHundred, ledger: sourceLedger,
                                       accountID: accountID, sourceIDs: firstTwoHundredIDs)
        #expect(draft.rows.count == 200)
        #expect(throws: APIError.invalidResponse) {
            try PDFImport.make(review: sourceReview, decisions: choices, ledger: sourceLedger,
                               accountID: accountID, sourceIDs: ids)
        }
    }

    @Test func duplicatePdfRowsCannotBeImportedAsDistinct() throws {
        let sourceReview = review([row(), row()])
        #expect(sourceReview.possibleDuplicates == [0, 1])
        let sourceLedger = try ledger()
        var choices = try decisions(for: sourceReview, ledger: sourceLedger)
        try choices.set(.distinct, for: 0)
        try choices.set(.distinct, for: 1)
        #expect(throws: APIError.invalidResponse) {
            try PDFImport.make(review: sourceReview, decisions: choices, ledger: sourceLedger,
                               accountID: accountID, sourceIDs: [0: "first", 1: "second"])
        }
    }
}
