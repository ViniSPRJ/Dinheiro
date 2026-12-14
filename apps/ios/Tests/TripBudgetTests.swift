import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

struct TripBudgetTests {
    private func trip(_ deadline: String, currency: String = "BRL") throws -> GoalSimulation.Result {
        try GoalSimulation(goalID: "trip", currency: currency, target: 6400,
            reserve: .init(id: "fund", currency: currency, balance: 400, linkedGoals: ["trip"]),
            asOf: "2026-01-31", deadline: deadline, day: 31, monthly: 800).project()
    }

    @Test func shortfallIsIndependentOfMonthlyBudget() throws {
        let result = try trip("2026-07-31")
        let flow = try #require(TripBudget.forecast(result))
        #expect(result.shortfall == 1200)
        #expect(flow.planned == true)
        #expect(flow.firstRequiredGap == .init(date: "2026-02-28", amount: 1000))
    }

    @Test func finalPaymentFitsButEqualInstallmentDoesNot() throws {
        let result = try trip("2026-09-30")
        let flow = try #require(TripBudget.forecast(result))
        #expect(flow.planned == true)
        #expect(flow.months.last?.free == 400)
        #expect(flow.firstRequiredGap == .init(date: "2026-09-30", amount: 750))
        #expect(!flow.required)
    }

    @Test func budgetDoesNotExtendOrConvert() throws {
        let result = try trip("2026-10-31")
        #expect(result.points.count == 10)
        #expect(TripBudget.forecast(result) == nil)
        let dollars = try trip("2026-09-30", currency: "USD")
        #expect(TripBudget.forecast(dollars) == nil)
    }
}
