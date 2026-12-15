import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

struct BankCorrectionTests {
    let accounts = ["A": "BRL", "C": "USD"]
    let header = "origem;conta;data;descricao;moeda;valor"
    let valid = "a1;A;2026-01-31;Livro;BRL;-5,00"
    let invalid = "a2;A;2026-02-29;Livros;USD;-12,50"

    @Test func cancelDoesNotChangeRejectedInputAndApplyRevalidatesDraft() throws {
        let text = ["\u{FEFF}" + header, valid, invalid, ""].joined(separator: "\r\n")
        let prior = try StatementCSV.preview(text, accounts: accounts)
        var edit = try #require(BankCorrection(row: prior.rows[1], text: text))
        edit.date = "2026-02-28"
        #expect(throws: Error.self) { try edit.applying(to: text, accounts: accounts) }
        edit.currency = "BRL"
        edit.amount = "-10,50"
        edit.description = "Revista"
        #expect(try StatementCSV.preview(text, accounts: accounts).rows[1].status == .rejected)
        #expect(prior.rows[1].original == invalid)
        let updated = try edit.applying(to: text, accounts: accounts)
        let after = try BankReview(updated, accounts: accounts)
        #expect(after.statement.rows[0].original == valid)
        #expect(after.statement.rows[1].original == "a2;A;2026-02-28;Revista;BRL;-10,50")
        #expect(after.statement.debits["BRL"] == Decimal(string: "15.50"))
        let draft = try BankImportDraft.make(report: after.statement, accountId: "bank", source: "example")
        #expect(draft.rows.map(\.sourceId) == ["a1", "a2"])
        #expect(draft.rows.last?.amount == "-10.50")
    }

    @Test func staleOrInjectedCorrectionIsRejected() throws {
        let text = header + "\n" + valid
        let report = try StatementCSV.preview(text, accounts: accounts)
        var edit = try #require(BankCorrection(row: report.rows[0], text: text))
        edit.amount = "-15,50"
        #expect(throws: Error.self) { try edit.applying(to: text + "\n" + invalid, accounts: accounts) }
        for value in ["x;y", "x\n" + valid, "x\r\n" + valid, "=1", "\"x\"", ""] {
            edit.description = value
            #expect(throws: Error.self) { try edit.applying(to: text, accounts: accounts) }
        }
    }

    @Test func correctionDoesNotBypassDuplicateOrConflictChecks() throws {
        let text = [header, valid, valid].joined(separator: "\n")
        let original = try StatementCSV.preview(text, accounts: accounts)
        var edit = try #require(BankCorrection(row: original.rows[1], text: text))
        edit.amount = "-10,00"
        let revised = try edit.applying(to: text, accounts: accounts)
        let bank = try BankReview(revised, accounts: accounts)
        #expect(bank.currency == nil)
        #expect(bank.statement.rows.map(\.status) == [.conflict, .conflict])
        #expect(throws: Error.self) {
            try BankImportDraft.make(report: bank.statement, accountId: "bank", source: "example")
        }
        edit.amount = "-5,00"
        let restored = try edit.applying(to: text, accounts: accounts)
        #expect(try StatementCSV.preview(restored, accounts: accounts).rows[1].status == .duplicate)
    }

    @Test func correctedUSDStillRequiresReviewAgainstReference() throws {
        let reference = header + "\nu;C;2026-03-01;Curso;USD;20,00"
        let original = try StatementCSV.preview(reference, accounts: accounts)
        var edit = try #require(BankCorrection(row: original.rows[0], text: reference))
        edit.amount = "20,01"
        let revised = try edit.applying(to: reference, accounts: accounts)
        #expect(throws: Error.self) {
            try BankReview(revised, accounts: accounts, reference: reference)
        }
        let check = try BankReview(revised, accounts: accounts, reference: reference, sameSourceConfirmed: true)
        #expect(check.additions.rows.first?.status == .conflict)
        #expect(check.additions.credits.isEmpty)
    }

    #if os(macOS) && !SWIFT_PACKAGE
    @Test func invalidDateSuspendsComparisonAndKeepsSecondStatementEditable() throws {
        let first = header + "\n" + valid
        let second = first + "\na2;A;2026-02-29;Livros;BRL;-12,50"
        let suspended = try StatementCSVPreview.reviewStatement(second, accounts: accounts, confirmedReference: first)
        #expect(!suspended.comparing)
        #expect(suspended.additions.rows.map(\.status) == [.accepted, .rejected])
        var draft = try #require(BankCorrection(row: suspended.additions.rows[1], text: second))
        draft.date = "2026-02-28"
        let updated = try draft.applying(to: second, accounts: accounts)
        let local = try StatementCSVPreview.reviewStatement(updated, accounts: accounts, confirmedReference: nil)
        #expect(!local.comparing)
        #expect(local.additions.rows.map(\.status) == [.accepted, .accepted])
        let checked = try StatementCSVPreview.reviewStatement(updated, accounts: accounts, confirmedReference: first)
        #expect(checked.comparing)
        #expect(checked.additions.rows.map(\.status) == [.duplicate, .accepted])
    }
    #endif
}
