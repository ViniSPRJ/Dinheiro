import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

struct PDFReconciliationTests {
    private let accountID = "checking-synthetic"

    private func entry(
        id: String,
        date: String,
        description: String,
        amount: Decimal,
        debit: Bool
    ) -> WealthLedger.Entry {
        WealthLedger.Entry(
            id: id,
            date: date,
            description: description,
            kind: debit ? "Saída" : "Entrada",
            currency: "BRL",
            amount: Money(amount),
            from: debit ? accountID : nil,
            to: debit ? nil : accountID,
            interest: Money(0)
        )
    }

    private func ledger(
        entries: [WealthLedger.Entry],
        version: String = String(repeating: "a", count: 64),
        asOf: String? = "2026-05-03",
        accountKind: String = "CHECKING",
        currency: String = "BRL"
    ) throws -> WealthLedger {
        let opening = Decimal(1_000)
        let debits = entries.filter { $0.from == accountID }.reduce(Decimal.zero) { $0 + $1.amount.value }
        let credits = entries.filter { $0.to == accountID }.reduce(Decimal.zero) { $0 + $1.amount.value }
        let closing = opening - debits + credits
        let account = WealthLedger.Account(
            id: accountID, name: "Conta sintética", kind: accountKind, currency: currency,
            opening: Money(opening), closing: Money(closing), expected: Money(closing), difference: Money(0)
        )
        let total = WealthLedger.Total(
            currency: currency, opening: Money(opening), closing: Money(closing),
            income: Money(credits), expense: Money(debits), internalTransfers: Money(0), cardPayments: Money(0),
            pendingCredits: Money(0), pendingDebits: Money(0), unsplitDebt: Money(0), purchases: Money(0),
            principal: Money(0), interest: Money(0), difference: Money(0)
        )
        return try WealthLedger(
            asOf: asOf, coverageReady: true, holdings: [], accounts: [account], totals: [total],
            entries: entries, issues: [], positions: [], availablePurchases: [], version: version
        ).validated()
    }

    private func internalTransferLedger() throws -> WealthLedger {
        let checking = WealthLedger.Account(
            id: accountID, name: "Conta sintética", kind: "CHECKING", currency: "BRL",
            opening: Money(1_000), closing: Money(983.50), expected: Money(983.50), difference: Money(0)
        )
        let reserve = WealthLedger.Account(
            id: "reserve-synthetic", name: "Reserva sintética", kind: "CHECKING", currency: "BRL",
            opening: Money(100), closing: Money(115.50), expected: Money(115.50), difference: Money(0)
        )
        let total = WealthLedger.Total(
            currency: "BRL", opening: Money(1_100), closing: Money(1_099),
            income: Money(0), expense: Money(1), internalTransfers: Money(16.50), cardPayments: Money(0),
            pendingCredits: Money(0), pendingDebits: Money(0), unsplitDebt: Money(0), purchases: Money(0),
            principal: Money(0), interest: Money(1), difference: Money(0)
        )
        let transferWithInterest = WealthLedger.Entry(
            id: "transfer-synthetic", date: "2026-05-03", description: "Transferência",
            kind: "Transferência", currency: "BRL", amount: Money(10.50),
            from: accountID, to: "reserve-synthetic", interest: Money(1)
        )
        let regularTransfer = WealthLedger.Entry(
            id: "regular-transfer-synthetic", date: "2026-05-03", description: "Transferência sem juros",
            kind: "Transferência", currency: "BRL", amount: Money(6),
            from: accountID, to: "reserve-synthetic", interest: Money(0)
        )
        return try WealthLedger(
            asOf: "2026-05-03", coverageReady: true, holdings: [], accounts: [checking, reserve], totals: [total],
            entries: [transferWithInterest, regularTransfer], issues: [], positions: [], availablePurchases: [],
            version: String(repeating: "c", count: 64)
        ).validated()
    }

    private func review(_ rows: [SantanderStatement.Row]) -> SantanderReview {
        SantanderReview(statement: SantanderStatement(
            start: "2026-05-01", end: "2026-05-03", opening: 1_000,
            closing: 1_000, credits: 0, debits: 0, rows: rows
        ))
    }

    @Test func matchesCivilDateExactDecimalAndCashDirectionInOriginalOrder() throws {
        let ledger = try ledger(entries: [
            entry(id: "debit-match", date: "2026-05-03T00:00:00.000Z", description: "  Mercado  ", amount: 25, debit: true),
            entry(id: "credit-match", date: "2026-05-02", description: "Reembolso", amount: 7.25, debit: false),
            entry(id: "wrong-cents", date: "2026-05-01", description: "Ajuste", amount: Decimal(string: "10.01")!, debit: true)
        ])
        let draft = review([
            .init(page: 2, date: "2026-05-03", description: " mercado ", amount: -25, balance: 975),
            .init(page: 1, date: "2026-05-02", description: "REEMBOLSO", amount: 7.25, balance: 982.25),
            .init(page: 1, date: "2026-05-01", description: "Ajuste", amount: -10, balance: 972.25),
            .init(page: 1, date: "2026-05-01", description: "Zero", amount: 0, balance: 972.25)
        ])

        let lines = try PDFReconciliation.compare(review: draft, ledger: ledger, accountID: accountID)
        #expect(lines.map(\.index) == [0, 1, 2, 3])
        #expect(lines.map(\.status) == [.candidate, .candidate, .noMatch, .noMatch])
        #expect(lines.map { $0.candidates.map(\.id) } == [["debit-match"], ["credit-match"], [], []])
    }

    @Test func changedDescriptionAndManuallyCorrectedReviewAreKeptAsReviewOnlyResults() throws {
        let ledger = try ledger(entries: [
            entry(id: "original-match", date: "2026-05-03", description: "Compra", amount: 30, debit: true),
            entry(id: "corrected-match", date: "2026-05-02", description: "Feira", amount: 12, debit: true)
        ])
        var draft = review([
            .init(page: 2, date: "2026-05-03", description: "Compra diferente", amount: -30, balance: 970),
            .init(page: 1, date: "2026-05-02", description: "Nome extraído", amount: -12, balance: 958)
        ])
        try draft.correct(index: 1, date: "2026-05-02", description: "  FEIRA  ")

        let lines = try PDFReconciliation.compare(review: draft, ledger: ledger, accountID: accountID)
        #expect(lines.map(\.status) == [.differentDescription, .candidate])
        #expect(lines.map { $0.candidates.map(\.id) } == [["original-match"], ["corrected-match"]])
    }

    @Test func marksLedgerDuplicatesAndCrossPagePdfDisputesAmbiguous() throws {
        let ledger = try ledger(entries: [
            entry(id: "ledger-a", date: "2026-05-03", description: "Compra", amount: 40, debit: true),
            entry(id: "ledger-b", date: "2026-05-03T00:00:00.000Z", description: "Compra", amount: 40, debit: true),
            entry(id: "page-credit", date: "2026-05-02", description: "Crédito", amount: 5, debit: false)
        ])
        let draft = review([
            .init(page: 1, date: "2026-05-03", description: "Compra", amount: -40, balance: 960),
            .init(page: 2, date: "2026-05-03", description: "Compra repetida", amount: -40, balance: 920),
            .init(page: 2, date: "2026-05-02", description: "Crédito", amount: 5, balance: 925)
        ])

        let lines = try PDFReconciliation.compare(review: draft, ledger: ledger, accountID: accountID)
        #expect(lines.map(\.status) == [.ambiguous, .ambiguous, .candidate])
        #expect(lines[0].candidates.map(\.id) == ["ledger-a", "ledger-b"])
        #expect(lines[1].candidates.map(\.id) == ["ledger-a", "ledger-b"])
        #expect(lines[2].candidates.map(\.id) == ["page-credit"])
    }

    @Test func twoPdfPagesDisputingOneLedgerEntryAreBothAmbiguous() throws {
        let ledger = try ledger(entries: [
            entry(id: "single-ledger-match", date: "2026-05-03", description: "Compra", amount: 18, debit: true)
        ])
        let draft = review([
            .init(page: 1, date: "2026-05-03", description: "Compra página um", amount: -18, balance: 982),
            .init(page: 2, date: "2026-05-03", description: "Compra página dois", amount: -18, balance: 964)
        ])

        let lines = try PDFReconciliation.compare(review: draft, ledger: ledger, accountID: accountID)
        #expect(lines.map(\.status) == [.ambiguous, .ambiguous])
        #expect(lines.map { $0.candidates.map(\.id) } == [["single-ledger-match"], ["single-ledger-match"]])
    }

    @Test func internalTransferUsesFullDebitFromSelectedAccount() throws {
        let ledger = try internalTransferLedger()
        let draft = review([
            .init(page: 1, date: "2026-05-03", description: "Transferência", amount: -10.50, balance: 989.50)
        ])
        let lines = try PDFReconciliation.compare(review: draft, ledger: ledger, accountID: accountID)
        #expect(lines.map(\.status) == [.candidate])
        #expect(lines.first?.candidates.map(\.id) == ["transfer-synthetic"])

        let creditDraft = review([
            .init(page: 1, date: "2026-05-03", description: "Transferência", amount: 9.50, balance: 109.50)
        ])
        let creditLines = try PDFReconciliation.compare(review: creditDraft, ledger: ledger, accountID: "reserve-synthetic")
        #expect(creditLines.map(\.status) == [.candidate])
        #expect(creditLines.first?.candidates.map(\.id) == ["transfer-synthetic"])

        let normalDebit = review([
            .init(page: 1, date: "2026-05-03", description: "Transferência sem juros", amount: -6, balance: 983.50)
        ])
        let normalDebitLines = try PDFReconciliation.compare(review: normalDebit, ledger: ledger, accountID: accountID)
        #expect(normalDebitLines.map(\.status) == [.candidate])
        #expect(normalDebitLines.first?.candidates.map(\.id) == ["regular-transfer-synthetic"])

        let normalCredit = review([
            .init(page: 1, date: "2026-05-03", description: "Transferência sem juros", amount: 6, balance: 115.50)
        ])
        let normalCreditLines = try PDFReconciliation.compare(review: normalCredit, ledger: ledger, accountID: "reserve-synthetic")
        #expect(normalCreditLines.map(\.status) == [.candidate])
        #expect(normalCreditLines.first?.candidates.map(\.id) == ["regular-transfer-synthetic"])
    }

    @Test func rejectsMalformedLedgerEntryCivilDate() throws {
        let invalidDateLedger = try ledger(entries: [
            entry(id: "invalid-date-synthetic", date: "2026-02-30", description: "Compra", amount: 8, debit: true)
        ])
        let draft = review([
            .init(page: 1, date: "2026-05-03", description: "Compra", amount: -8, balance: 992)
        ])
        #expect(throws: APIError.invalidResponse) {
            _ = try PDFReconciliation.compare(review: draft, ledger: invalidDateLedger, accountID: accountID)
        }
    }

    @Test func validatesLedgerVersionAndRequestedCheckingAccount() throws {
        let valid = try ledger(entries: [])
        #expect(throws: APIError.invalidResponse) {
            _ = try PDFReconciliation.compare(review: review([]), ledger: valid, accountID: "")
        }
        #expect(throws: APIError.invalidResponse) {
            _ = try PDFReconciliation.compare(review: review([]), ledger: valid, accountID: "missing")
        }
        #expect(throws: APIError.invalidResponse) {
            let nonChecking = try ledger(entries: [], accountKind: "SAVINGS")
            _ = try PDFReconciliation.compare(review: review([]), ledger: nonChecking, accountID: accountID)
        }
        #expect(throws: APIError.invalidResponse) {
            let nonBRL = try ledger(entries: [], currency: "USD")
            _ = try PDFReconciliation.compare(review: review([]), ledger: nonBRL, accountID: accountID)
        }
    }

    @Test func compareRejectsMalformedHistoryMetadata() throws {
        let invalidMetadata: [(version: String, asOf: String)] = [
            ("", "2026-05-03"),
            (String(repeating: "a", count: 63), "2026-05-03"),
            (String(repeating: "a", count: 65), "2026-05-03"),
            (String(repeating: "A", count: 64), "2026-05-03"),
            (String(repeating: "g", count: 64), "2026-05-03"),
            (String(repeating: "a", count: 64), "2026-02-30"),
            (String(repeating: "a", count: 64), "05/03/2026"),
            (String(repeating: "a", count: 64), "2026-05-03T00:00:00.000Z")
        ]
        for (version, asOf) in invalidMetadata {
            let malformed = try ledger(entries: [], version: version, asOf: asOf)
            #expect(throws: APIError.invalidResponse) {
                _ = try PDFReconciliation.compare(review: review([]), ledger: malformed, accountID: accountID)
            }
        }
        let missingAsOf = try ledger(entries: [], asOf: nil)
        #expect(throws: APIError.invalidResponse) {
            _ = try PDFReconciliation.compare(review: review([]), ledger: missingAsOf, accountID: accountID)
        }
    }
}
