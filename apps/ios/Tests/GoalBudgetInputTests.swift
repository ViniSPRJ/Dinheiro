import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private func budgetProjection(currency: String = "BRL", deadline: String = "2026-03-31") throws -> GoalSimulation.Result {
    try GoalSimulation(goalID: "trip", currency: currency, target: 1200,
        reserve: .init(id: "fund", currency: currency, balance: 0, linkedGoals: ["trip"]),
        asOf: "2026-01-31", deadline: deadline, day: 31, monthly: 800).project()
}

private let forecast = """
data;moeda;renda;essenciais;discricionarias;compromissos;reservas;livre
2026-03-31;BRL;1400,00;300,00;200,00;400,00;100,00;400,00
2026-02-28;BRL;1800,00;300,00;200,00;400,00;100,00;800,00
"""

@Test func goalBudgetMatchesExactLastPaymentAndKeepsCapacityUnknown() throws {
    let result = try budgetProjection()
    let flow = try GoalBudgetInput.assess(forecast, result: result, confirmed: true)
    #expect(flow.months.map(\.free) == [800, 400])
    #expect(flow.planned == true)
    #expect(!flow.required)
    #expect(flow.firstRequiredGap?.date == "2026-03-31")
    #expect(result.affordable == nil)
}

@Test func goalBudgetAcceptsUSDFromSpreadsheet() throws {
    let text = forecast.replacing("BRL", with: "USD").replacing(";", with: "\t").replacing("\n", with: "\r\n")
    let flow = try GoalBudgetInput.assess(text + "\r\n", result: budgetProjection(currency: "USD"), confirmed: true)
    #expect(flow.planned == true)
    #expect(flow.months.map(\.currency) == ["USD", "USD"])
}

@Test func goalBudgetDeficitIsNotClamped() throws {
    let text = forecast.replacing("1400,00", with: "999,99").replacing(";400,00\n", with: ";-0,01\n")
    let flow = try GoalBudgetInput.assess(text, result: budgetProjection(), confirmed: true)
    #expect(flow.months.last?.free == Decimal(string: "-0.01"))
    #expect(flow.planned == false)
}

@Test func goalBudgetRequiresCompleteReviewedProjection() throws {
    let result = try budgetProjection()
    #expect(throws: GoalBudgetInput.Problem.self) {
        try GoalBudgetInput.assess(forecast, result: result, confirmed: false)
    }
    let noDates = try budgetProjection(deadline: "2026-01-31")
    #expect(throws: GoalBudgetInput.Problem.self) {
        try GoalBudgetInput.assess(GoalBudgetInput.header, result: noDates, confirmed: true)
    }
    for text in [
        forecast.replacing("2026-03-31", with: "2026-02-28"),
        forecast.replacing("2026-02-28", with: "2026-02-29"),
        forecast.replacing("2026-02-28", with: "2026-02-27"),
        forecast.replacing("BRL", with: "USD"),
        forecast.replacing("1400,00", with: "1400,01"),
        forecast.replacing("1400,00", with: "1.400,00"),
        forecast.replacing("1400,00", with: "1400,000"),
        forecast.replacing("1400,00", with: "1400.00"),
        forecast.replacing("1400,00;300,00", with: "800,00;-300,00"),
        forecast.replacing("renda", with: "Renda"),
        forecast.replacing(";200,00", with: ""),
        forecast.replacing("300,00", with: "=300,00"),
        forecast.components(separatedBy: "\n").dropLast().joined(separator: "\n"),
        forecast + "\n" + forecast,
        String(repeating: "x", count: 262_145)
    ] {
        #expect(throws: GoalBudgetInput.Problem.self) {
            try GoalBudgetInput.assess(text, result: result, confirmed: true)
        }
    }
}
