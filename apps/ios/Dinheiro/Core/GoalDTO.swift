import Foundation

/// GET goals. A API limita percentComplete a 100 mesmo quando o valor já excede a meta.
struct GoalDTO: Decodable, Sendable {
    let goals: [Goal]

    struct Goal: Decodable, Identifiable, Sendable {
        let id: String
        let name: String
        let targetAmount: Money
        let currentAmount: Money
        let targetDate: String
        let percentComplete: Decimal

        var deadline: String? { CivilDate.display(targetDate) }
        var surpassed: Bool { currentAmount.value > targetAmount.value }
    }
}
