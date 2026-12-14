import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Dados sintéticos em pt-BR.
private let brl = EntryDraft.Account(id: "conta-brl", currency: "BRL")
private let brlSecond = EntryDraft.Account(id: "conta-brl-2", currency: "BRL")
private let usd = EntryDraft.Account(id: "conta-usd", currency: "USD")
private let unsupported = EntryDraft.Account(id: "conta-eur", currency: "EUR")

private func draft(kind: EntryDraft.Kind = .expense, date: String = "2026-01-15",
                   amount: String = "10,00", description: String = "Mercado sintético",
                   account: EntryDraft.Account = brl, destination: EntryDraft.Account? = nil) -> EntryDraft {
    EntryDraft(kind: kind, date: date, amountText: amount, description: description,
               account: account, destination: destination)
}

private func problems(_ draft: EntryDraft) -> [EntryDraft.Problem] {
    switch draft.validated() {
    case .success: return []
    case .failure(let error): return error.problems
    }
}

@Test func validExpenseKeepsParsedAmountAndFields() throws {
    let valid = try draft(amount: "1.234,56").validated().get()
    let expected = try #require(Decimal(string: "1234.56"))
    #expect(valid.amount == expected)
    #expect(valid.kind == .expense)
    #expect(valid.description == "Mercado sintético")
    #expect(valid.destination == nil)
}

@Test(arguments: ["0,01", "0,1", "1,5", "1234", "1.234,56", "99.999.999.999,99"])
func acceptsPositiveAmountsWithAtMostTwoDecimals(_ text: String) {
    #expect(problems(draft(amount: text)).isEmpty)
}

@Test(arguments: ["0", "0,00", "-1", "-0,01", "1234.56", "1,234", "12,345", "1.2345",
                  "1.23,45", "1234567890123,00", "", " 10,00", "10,00 ", "abc"])
func rejectsZeroNegativeAndMalformedAmounts(_ text: String) {
    #expect(problems(draft(amount: text)).contains(.amount))
}

@Test(arguments: [1, 500])
func acceptsDescriptionWithOneToFiveHundredUTF16Units(_ length: Int) {
    #expect(problems(draft(description: String(repeating: "a", count: length))).isEmpty)
}

@Test(arguments: [0, 501])
func rejectsDescriptionOutsideOneToFiveHundredUTF16Units(_ length: Int) {
    #expect(problems(draft(description: String(repeating: "a", count: length))).contains(.description))
}

@Test func countsDescriptionInUTF16Units() {
    // Cada emoji ocupa duas unidades UTF-16: 250 emojis = 500, 251 = 502.
    #expect(problems(draft(description: String(repeating: "😀", count: 250))).isEmpty)
    #expect(problems(draft(description: String(repeating: "😀", count: 251))).contains(.description))
}

@Test(arguments: [" Mercado", "Mercado ", "\nMercado", "Mercado\t"])
func rejectsDescriptionWithOuterWhitespace(_ text: String) {
    #expect(problems(draft(description: text)).contains(.description))
}

@Test func acceptsInnerWhitespaceInDescription() {
    #expect(problems(draft(description: "Mercado da esquina")).isEmpty)
}

@Test(arguments: ["2026-02-28", "2024-02-29"])
func acceptsValidCivilDates(_ text: String) {
    #expect(!problems(draft(date: text)).contains(.date))
}

@Test(arguments: ["2026-02-30", "2025-02-29", "2026-13-01", "2026-1-01",
                  "2026-01-01T00:00:00.000Z", "26-01-01", ""])
func rejectsInvalidOrNonCivilDates(_ text: String) {
    #expect(problems(draft(date: text)).contains(.date))
}

@Test(arguments: [brl, usd])
func acceptsBRLAndUSDAccounts(_ account: EntryDraft.Account) {
    #expect(problems(draft(account: account)).isEmpty)
}

@Test func rejectsAccountOutsideBRLAndUSD() {
    #expect(problems(draft(account: unsupported)).contains(.account))
}

@Test func transferBetweenDistinctSameCurrencyAccountsIsValid() throws {
    let valid = try draft(kind: .transfer, account: brl, destination: brlSecond).validated().get()
    #expect(valid.destination == brlSecond)
    #expect(valid.kind == .transfer)
}

@Test func transferToSameAccountIsRejected() {
    #expect(problems(draft(kind: .transfer, account: brl, destination: brl)) == [.sameAccount])
}

@Test func transferAcrossCurrenciesIsRejectedWithoutConversion() {
    #expect(problems(draft(kind: .transfer, account: brl, destination: usd)) == [.currencyMismatch])
}

@Test func transferWithoutDestinationIsRejected() {
    #expect(problems(draft(kind: .transfer, account: brl, destination: nil)) == [.destination])
}

@Test(arguments: [EntryDraft.Kind.income, .expense])
func incomeAndExpenseWithDestinationAreRejected(_ kind: EntryDraft.Kind) {
    #expect(problems(draft(kind: kind, account: brl, destination: brlSecond)) == [.destination])
}

@Test func reportsEveryProblemInOrder() {
    let broken = draft(kind: .transfer, date: "2026-02-30", amount: "0",
                       description: "", account: unsupported, destination: nil)
    #expect(problems(broken) == [.date, .amount, .description, .account, .destination])
}
