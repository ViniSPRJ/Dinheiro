import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private func readGoal(current: String, percentage: Int, deadline: String) throws -> GoalDTO.Goal {
    let data = #"{"status":"success","data":{"goals":[{"id":"g","name":"Reserva","targetAmount":100,"currentAmount":\#(current),"percentComplete":\#(percentage)\#(deadline)}]}}"#
    let response = try JSONDecoder().decode(Envelope<GoalDTO>.self, from: Data(data.utf8))
    return try #require(response.data.goals.first)
}

@Test func partialGoalPreservesCivilDeadline() throws {
    let goal = try readGoal(current: "25", percentage: 25, deadline: #","targetDate":"2028-02-29T00:00:00.000Z""#)
    #expect(goal.deadline == "29/02/2028")
    #expect(goal.percentComplete == 25)
    #expect(!goal.surpassed)
}

@Test func surpassedGoalRetainsAmountBeyondProgressCap() throws {
    let goal = try readGoal(current: "100.05", percentage: 100, deadline: #","targetDate":"2027-01-01""#)
    #expect(goal.currentAmount.value == Decimal(10005) / 100)
    #expect(goal.percentComplete == 100)
    #expect(goal.surpassed)
}

@Test(arguments: ["", #","targetDate":null"#])
func goalRequiresDeadline(_ deadline: String) {
    #expect(throws: DecodingError.self) {
        try readGoal(current: "5", percentage: 5, deadline: deadline)
    }
}

@Test func emptyGoals() throws {
    let list = try JSONDecoder().decode(GoalDTO.self, from: Data(#"{"goals":[]}"#.utf8))
    #expect(list.goals.isEmpty)
}
