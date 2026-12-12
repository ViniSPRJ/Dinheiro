import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private func readBudget(_ period: String = "MONTHLY", limit: Int = 100) throws -> BudgetDTO.Budget {
    let data = #"{"status":"success","data":{"budgets":[{"id":"b","category":{"name":"Mercado"},"period":"\#(period)","spent":125.25,"effectiveAmount":\#(limit),"percentUsed":\#(limit == 0 ? 0 : 125.25)}]}}"#
    let list = try JSONDecoder().decode(Envelope<BudgetDTO>.self, from: Data(data.utf8))
    return try #require(list.data.budgets.first)
}

@Test func zeroBudgetHasNoPercentage() throws {
    let budget = try readBudget(limit: 0)
    let usage = try #require(budget.usage(confirmedCurrency: "USD"))
    #expect(usage.percentage == nil)
    #expect(usage.excess.value == Decimal(12525) / 100)
}

@Test func effectiveBudgetExcessPreservesCents() throws {
    let budget = try readBudget()
    let usage = try #require(budget.usage(confirmedCurrency: "BRL"))
    #expect(usage.percentage == Decimal(12525) / 100)
    #expect(usage.excess.value == Decimal(2525) / 100)
    #expect(budget.usage(confirmedCurrency: nil) == nil)
    #expect(budget.usage(confirmedCurrency: "EUR") == nil)
}

@Test(arguments: ["WEEKLY", "YEARLY"])
func monthlySpendingDoesNotMeasureOtherPeriods(_ period: String) throws {
    let budget = try readBudget(period)
    #expect(budget.usage(confirmedCurrency: "BRL") == nil)
}

@Test func emptyBudgetPeriod() throws {
    let data = Data(#"{"budgets":[]}"#.utf8)
    let list = try JSONDecoder().decode(BudgetDTO.self, from: data)
    #expect(list.budgets.isEmpty)
}
