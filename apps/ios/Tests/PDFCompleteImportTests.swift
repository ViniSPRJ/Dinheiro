import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

struct PDFCompleteImportTests {
    private let accountID = "checking-synthetic"

    private func ledger() throws -> WealthLedger {
        let entries = [WealthLedger.Entry(
            id: "ledger-match", date: "2026-05-02", description: "Compra vinculada",
            kind: "Saída", currency: "BRL", amount: Money(10), from: accountID,
            to: nil, interest: Money(0)
        )]
        let account = WealthLedger.Account(
            id: accountID, name: "Conta sintética", kind: "CHECKING", currency: "BRL",
            opening: Money(100), closing: Money(90), expected: Money(90), difference: Money(0)
        )
        let total = WealthLedger.Total(
            currency: "BRL", opening: Money(100), closing: Money(90), income: Money(0),
            expense: Money(10), internalTransfers: Money(0), cardPayments: Money(0),
            pendingCredits: Money(0), pendingDebits: Money(0), unsplitDebt: Money(0),
            purchases: Money(0), principal: Money(0), interest: Money(0), difference: Money(0)
        )
        return try WealthLedger(
            asOf: "2026-05-03", coverageReady: true, holdings: [], accounts: [account],
            totals: [total], entries: entries, issues: [], positions: [], availablePurchases: [],
            version: String(repeating: "a", count: 64)
        ).validated()
    }

    private func review(_ rows: [SantanderStatement.Row]) -> SantanderReview {
        SantanderReview(statement: SantanderStatement(
            start: "2026-05-01", end: "2026-05-03", opening: 100,
            closing: 85, credits: 0, debits: 15, rows: rows
        ))
    }

    private func setup() throws -> (SantanderReview, PDFDecisions, WealthLedger) {
        let reviewed = review([
            .init(page: 1, date: "2026-05-02", description: "Compra vinculada", amount: -10, balance: 90),
            .init(page: 1, date: "2026-05-03", description: "Compra nova", amount: -5, balance: 85)
        ])
        let ledger = try ledger()
        let lines = try PDFReconciliation.compare(review: reviewed, ledger: ledger, accountID: accountID)
        var decisions = try PDFDecisions(lines: lines)
        try decisions.set(.linked("ledger-match"), for: 0)
        return (reviewed, decisions, ledger)
    }

    private func decisions(for review: SantanderReview, ledger: WealthLedger) throws -> PDFDecisions {
        let lines = try PDFReconciliation.compare(review: review, ledger: ledger, accountID: accountID)
        var result = try PDFDecisions(lines: lines)
        try result.set(.linked("ledger-match"), for: 0)
        return result
    }

    @Test func completeModeRequiresEveryLineAndUsesManifestedRowsInPdfOrder() throws {
        let (review, decisions, ledger) = try setup()
        let draft = try PDFCompleteImport.make(
            review: review, decisions: decisions, ledger: ledger, accountID: accountID,
            manifest: "2;2026-05-03;-5.00;new-stable-id\r\n"
        )
        #expect(draft.rows.map(\.sourceId) == ["new-stable-id"])
        #expect(draft.rows.map(\.date) == ["2026-05-03"])
        #expect(draft.rows.map(\.amount) == ["-5.00"])
        #expect(draft.pdfVersion == ledger.version)
        #expect(decisions.choice(for: 0) == .linked("ledger-match"))
        #expect(decisions.choice(for: 1) == .pending)
    }

    @Test func explicitManifestCanResolvePendingOrDistinctNoMatchLines() throws {
        let (review, decisions, ledger) = try setup()
        _ = try PDFCompleteImport.make(review: review, decisions: decisions, ledger: ledger,
                                       accountID: accountID, manifest: "2;2026-05-03;-5.00;pending-new")

        var distinct = decisions
        try distinct.set(.distinct, for: 1)
        _ = try PDFCompleteImport.make(review: review, decisions: distinct, ledger: ledger,
                                       accountID: accountID, manifest: "2;2026-05-03;-5.00;distinct-new")
    }

    @Test func acceptsOutOfOrderCRLFManifestAndEmitsTwoNewRowsInPdfOrder() throws {
        let (_, _, ledger) = try setup()
        let reviewed = review([
            .init(page: 1, date: "2026-05-02", description: "Compra vinculada", amount: -10, balance: 90),
            .init(page: 1, date: "2026-05-03", description: "Nova um", amount: -5, balance: 85),
            .init(page: 2, date: "2026-05-03", description: "Nova dois", amount: -6, balance: 79)
        ])
        let choices = try self.decisions(for: reviewed, ledger: ledger)
        let draft = try PDFCompleteImport.make(
            review: reviewed, decisions: choices, ledger: ledger, accountID: accountID,
            manifest: "3;2026-05-03;-6.00;stable-two\r\n2;2026-05-03;-5.00;stable-one\r\n"
        )
        #expect(draft.rows.map(\.sourceId) == ["stable-one", "stable-two"])
        #expect(draft.rows.map(\.amount) == ["-5.00", "-6.00"])
    }

    @Test func acceptsManifestWithOneFinalLF() throws {
        let (reviewed, choices, ledger) = try setup()
        let draft = try PDFCompleteImport.make(
            review: reviewed, decisions: choices, ledger: ledger, accountID: accountID,
            manifest: "2;2026-05-03;-5.00;stable-id\n"
        )
        #expect(draft.rows.map(\.sourceId) == ["stable-id"])
    }

    @Test func rejectsOmissionsExtrasWrongFieldsAndMalformedManifest() throws {
        let (review, decisions, ledger) = try setup()
        let invalid = [
            "", // omissão
            "1;2026-05-02;-10.00;linked", // linha vinculada declarada nova
            "3;2026-05-03;-5.00;extra", // índice fora da revisão
            "2;2026-05-02;-5.00;wrong-date",
            "2;2026-05-03;5.00;wrong-sign",
            "2;2026-05-03;-5.0;noncanonical-value",
            "02;2026-05-03;-5.00;leading-zero-index",
            "2;2026-02-30;-5.00;invalid-date",
            "2;2026-05-03;-5.00;generated/id",
            "2;2026-05-03;-5.00;id with spaces",
            "2;2026-05-03;-5.00;id\n2;2026-05-03;-5.00;id2",
            "2;2026-05-03;-5.00;id;extra",
            " 2;2026-05-03;-5.00;leading-space",
            "2;2026-05-03;+5.00;explicit-plus",
            "-9223372036854775808;2026-05-03;-5.00;minimum-index",
            "2;2026-05-03;-5.00;isolated-cr\r",
            "2;2026-05-03;-5.00;id\n\n",
            "2;2026-05-03;-5.00;id\r\n\r\n"
        ]
        for manifest in invalid {
            #expect(throws: APIError.invalidResponse) {
                try PDFCompleteImport.make(review: review, decisions: decisions, ledger: ledger,
                                           accountID: accountID, manifest: manifest)
            }
        }
    }

    @Test func rejectsDuplicateNewRowsAndDuplicateStableIDs() throws {
        let (_, _, ledger) = try setup()
        let review = self.review([
            .init(page: 1, date: "2026-05-02", description: "Compra vinculada", amount: -10, balance: 90),
            .init(page: 1, date: "2026-05-03", description: "Nova A", amount: -5, balance: 85),
            .init(page: 2, date: "2026-05-03", description: "Nova B", amount: -5, balance: 80)
        ])
        let choices = try self.decisions(for: review, ledger: ledger)
        #expect(throws: APIError.invalidResponse) {
            _ = try PDFCompleteImport.make(
                review: review, decisions: choices, ledger: ledger, accountID: accountID,
                manifest: "2;2026-05-03;-5.00;new-a\n3;2026-05-03;-5.00;new-b"
            )
        }
        #expect(throws: APIError.invalidResponse) {
            let otherReview = self.review([
                    .init(page: 1, date: "2026-05-02", description: "Compra vinculada", amount: -10, balance: 90),
                    .init(page: 1, date: "2026-05-03", description: "Nova A", amount: -5, balance: 85),
                    .init(page: 2, date: "2026-05-03", description: "Nova B diferente", amount: -6, balance: 79)
                ])
            let otherDecisions = try self.decisions(for: otherReview, ledger: ledger)
            _ = try PDFCompleteImport.make(
                review: otherReview, decisions: otherDecisions, ledger: ledger, accountID: accountID,
                manifest: "2;2026-05-03;-5.00;same-id\n3;2026-05-03;-6.00;same-id"
            )
        }
    }

    @Test func rejectsUnlinkedOrDisputedCandidateAndInvalidAccount() throws {
        let (review, decisions, ledger) = try setup()
        #expect(throws: APIError.invalidResponse) {
            try PDFCompleteImport.make(review: review, decisions: decisions, ledger: ledger,
                                       accountID: "missing", manifest: "2;2026-05-03;-5.00;new-id")
        }
        var unlinked = try PDFDecisions(lines: PDFReconciliation.compare(review: review, ledger: ledger,
                                                                         accountID: accountID))
        try unlinked.set(.distinct, for: 0)
        #expect(throws: APIError.invalidResponse) {
            try PDFCompleteImport.make(review: review, decisions: unlinked, ledger: ledger,
                                       accountID: accountID, manifest: "2;2026-05-03;-5.00;new-id")
        }

        let disputedReview = self.review([
            .init(page: 1, date: "2026-05-02", description: "Compra A", amount: -10, balance: 90),
            .init(page: 2, date: "2026-05-02", description: "Compra B", amount: -10, balance: 80),
            .init(page: 2, date: "2026-05-03", description: "Nova", amount: -5, balance: 75)
        ])
        let disputedLines = try PDFReconciliation.compare(review: disputedReview, ledger: ledger,
                                                          accountID: accountID)
        var disputed = try PDFDecisions(lines: disputedLines)
        try disputed.set(.linked("ledger-match"), for: 0)
        #expect(disputed.choice(for: 0) == .linked("ledger-match"))
        #expect(throws: APIError.invalidResponse) { try disputed.set(.linked("ledger-match"), for: 1) }
        #expect(disputed.choice(for: 0) == .linked("ledger-match"))
        #expect(disputed.choice(for: 1) == .pending)
        #expect(throws: APIError.invalidResponse) {
            try PDFCompleteImport.make(review: disputedReview, decisions: disputed, ledger: ledger,
                                       accountID: accountID, manifest: "3;2026-05-03;-5.00;new-id")
        }
    }

    @Test func rejectsLinkThatNoLongerMatchesReviewWithSameLineCount() throws {
        let (originalReview, choices, ledger) = try setup()
        let changedReview = review([
            .init(page: 1, date: "2026-05-02", description: "Compra vinculada", amount: -11, balance: 89),
            .init(page: 1, date: "2026-05-03", description: "Compra nova", amount: -5, balance: 84)
        ])
        #expect(originalReview.rows.count == changedReview.rows.count)
        #expect(choices.choice(for: 0) == .linked("ledger-match"))
        #expect(throws: APIError.invalidResponse) {
            try PDFCompleteImport.make(review: changedReview, decisions: choices, ledger: ledger,
                                       accountID: accountID, manifest: "2;2026-05-03;-5.00;new-id")
        }
    }

    @Test func rejectsZeroOrMoreThanTwoHundredNewRowsAndOversizedManifest() throws {
        let (reviewed, decisions, ledger) = try setup()
        let allLinked = review([
            .init(page: 1, date: "2026-05-02", description: "Compra vinculada", amount: -10, balance: 90)
        ])
        let linkedChoices = try self.decisions(for: allLinked, ledger: ledger)
        #expect(throws: APIError.invalidResponse) {
            try PDFCompleteImport.make(review: allLinked, decisions: linkedChoices, ledger: ledger,
                                       accountID: accountID, manifest: "")
        }
        #expect(throws: APIError.invalidResponse) {
            try PDFCompleteImport.make(review: reviewed, decisions: decisions, ledger: ledger,
                                       accountID: accountID,
                                       manifest: String(repeating: "x", count: 32_769))
        }
        let rows = (0..<201).map { index in
            SantanderStatement.Row(page: index / 20 + 1, date: "2026-05-03",
                                   description: "Nova \(index)", amount: -Decimal(index + 1),
                                   balance: 100 - Decimal((index + 1) * (index + 2) / 2))
        }
        let manyReview = review(rows)
        let lines = try PDFReconciliation.compare(review: manyReview, ledger: ledger, accountID: accountID)
        let manyDecisions = try PDFDecisions(lines: lines)
        let manifest = rows.enumerated().map {
            "\($0.offset + 1);2026-05-03;-\($0.offset + 1).00;new-\($0.offset)"
        }.joined(separator: "\n")
        #expect(throws: APIError.invalidResponse) {
            try PDFCompleteImport.make(review: manyReview, decisions: manyDecisions, ledger: ledger,
                                       accountID: accountID, manifest: manifest)
        }
    }

    @Test func acceptsExactlyTwoHundredNewRows() throws {
        let ledger = try ledger()
        let rows = [SantanderStatement.Row(
            page: 1, date: "2026-05-02", description: "Compra vinculada", amount: -10, balance: 90
        )] + (0..<200).map { index in
            SantanderStatement.Row(page: index / 20 + 1, date: "2026-05-03",
                                   description: "Nova \(index)", amount: -Decimal(index + 1),
                                   balance: 90 - Decimal((index + 1) * (index + 2) / 2))
        }
        let reviewed = review(rows)
        let choices = try self.decisions(for: reviewed, ledger: ledger)
        let manifest = rows.dropFirst().enumerated().map {
            "\($0.offset + 2);2026-05-03;-\($0.offset + 1).00;stable-\($0.offset)"
        }.joined(separator: "\n")
        let draft = try PDFCompleteImport.make(review: reviewed, decisions: choices, ledger: ledger,
                                               accountID: accountID, manifest: manifest)
        #expect(draft.rows.count == 200)
        #expect(draft.rows.first?.sourceId == "stable-0")
        #expect(draft.rows.last?.sourceId == "stable-199")
    }
}
