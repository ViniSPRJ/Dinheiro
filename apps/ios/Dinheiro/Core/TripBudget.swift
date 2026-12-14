import Foundation

/// Fictitious month-end budgets. The starting travel reserve is already in the goal.
enum TripBudget {
    static func forecast(_ result: GoalSimulation.Result) -> GoalCashFlow? {
        guard result.points.first?.date == "2026-01-31",
              let dates = GoalSchedule.dates(asOf: "2026-01-31", deadline: "2026-09-30",
                                             day: 31, paid: []) else { return nil }
        let months = dates.prefix(result.points.dropFirst().count).map { date in
            GoalCashFlow.Month(date: date, currency: "BRL", income: 5000,
                essential: 2800, discretionary: 500,
                commitments: date == "2026-09-30" ? 1100 : 700,
                reserved: 200, complete: true, residual: 0)
        }
        return GoalCashFlow.assess(result, currency: "BRL", months: months)
    }
}
