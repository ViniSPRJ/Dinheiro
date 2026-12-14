import Foundation

/// Read-only snapshot for one authenticated synthetic profile.
struct GoalReserveSnapshot: Decodable, Sendable {
    struct Item: Decodable, Identifiable, Sendable {
        let id, name, accountID, accountName, currency, deadline: String
        let day: Int
        let target, reserved, balance: Money
    }

    let version, asOf: String
    let goals: [Item]

    func validated() throws -> Self {
        guard version.wholeMatch(of: /[0-9a-f]{64}/) != nil,
              CivilDay(serverDate: asOf)?.iso == asOf,
              (1...100).contains(goals.count),
              Set(goals.map(\.id)).count == goals.count,
              Set(goals.map(\.accountID)).count == goals.count else { throw APIError.invalidResponse }
        for goal in goals {
            guard [goal.id, goal.name, goal.accountID, goal.accountName].allSatisfy({
                      !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  }),
                  ["BRL", "USD"].contains(goal.currency), (1...31).contains(goal.day),
                  CivilDay(serverDate: goal.deadline)?.iso == goal.deadline,
                  goal.target.value > 0, goal.reserved.value <= goal.balance.value,
                  [goal.target, goal.reserved, goal.balance].allSatisfy({ money in
                      var input = money.value, rounded = Decimal.zero
                      guard input.isFinite, input >= 0, input < 10_000_000_000_000 else { return false }
                      NSDecimalRound(&rounded, &input, 2, .plain)
                      return rounded == input
                  }) else { throw APIError.invalidResponse }
        }
        return self
    }

    func simulation(goalID: String, monthly: Decimal, alternative: String = "") throws -> GoalSimulation {
        let snapshot = try validated()
        guard let item = snapshot.goals.first(where: { $0.id == goalID }) else { throw APIError.invalidResponse }
        let deadline = alternative.isEmpty ? item.deadline : alternative
        guard alternative.isEmpty || (deadline > asOf && CivilDay(serverDate: deadline)?.iso == deadline)
        else { throw GoalSimulation.Problem.schedule }
        let reserve = GoalSimulation.Reserve(id: item.accountID, currency: item.currency,
                                              balance: item.reserved.value, linkedGoals: [item.id])
        return GoalSimulation(goalID: item.id, currency: item.currency, target: item.target.value,
            reserve: reserve, asOf: asOf, deadline: deadline, day: item.day, monthly: monthly)
    }
}
