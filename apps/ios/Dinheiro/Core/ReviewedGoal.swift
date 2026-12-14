import Foundation

extension GoalReserveSnapshot {
    func reviewedPlan(previous: GoalReserveSnapshot, goalID: String, monthly: Decimal,
                      low: Decimal?, high: Decimal?, alternative: String) throws -> GoalSimulation {
        let fresh = try validated()
        let old = try previous.validated()
        guard fresh.version == old.version, fresh.asOf == old.asOf,
              let currentGoal = fresh.goals.first(where: { $0.id == goalID }),
              let previousGoal = old.goals.first(where: { $0.id == goalID }),
              currentGoal.id == previousGoal.id,
              currentGoal.name == previousGoal.name,
              currentGoal.accountID == previousGoal.accountID,
              currentGoal.accountName == previousGoal.accountName,
              currentGoal.currency == previousGoal.currency,
              currentGoal.deadline == previousGoal.deadline,
              currentGoal.day == previousGoal.day,
              currentGoal.target.value == previousGoal.target.value,
              currentGoal.reserved.value == previousGoal.reserved.value,
              currentGoal.balance.value == previousGoal.balance.value
        else { throw APIError.invalidResponse }

        var plan = try fresh.simulation(goalID: goalID, monthly: monthly, alternative: alternative)
        plan.low = low
        plan.high = high
        _ = try plan.project()
        return plan
    }
}
