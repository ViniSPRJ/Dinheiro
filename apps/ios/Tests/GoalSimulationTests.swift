import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private func trip(target: Decimal = 6400, currency: String? = "BRL", linked: Set<String> = ["trip"],
                  deadline: String = "2026-07-31") -> GoalSimulation {
    GoalSimulation(goalID: "trip", currency: currency, target: target,
        reserve: .init(id: "fund", currency: "BRL", balance: 400, linkedGoals: linked),
        asOf: "2026-01-31", deadline: deadline, day: 31, monthly: 800, low: 700, high: 1000)
}

@Test func goalTripSeparatesFeasibilityFromCoverage() throws {
    let result = try trip().project()
    #expect(result.gap == 6000)
    #expect(result.shortfall == 1200)
    #expect(result.points.count == 7)
    #expect(result.points.last?.base == 5200)
    #expect(result.points.last?.low == 4600)
    #expect(result.points.last?.high == 6400)
    #expect(result.required.map(\.amount) == Array(repeating: Decimal(1000), count: 6))
    #expect(result.affordable == nil)
    #expect(result.status == .uncertain)
}

@Test func goalExtensionAdjustsLastPaymentAndPreservesOriginal() throws {
    let original = trip()
    let extended = try trip(deadline: "2026-09-30").project()
    #expect(extended.planned.map(\.amount) == [800,800,800,800,800,800,800,400])
    #expect(extended.planned.last?.date == "2026-09-30")
    #expect(extended.required.first?.amount == 750)
    #expect(extended.shortfall == 0)
    #expect(try original.project().shortfall == 1200)
}

@Test func goalInvalidReserveOrCurrency() {
    for plan in [trip(currency: nil), trip(currency: "USD"), trip(currency: "EUR"),
                 trip(linked: []), trip(linked: ["other"]), trip(linked: ["trip", "other"])] {
        #expect(throws: GoalSimulation.Problem.self) { try plan.project() }
    }
}

@Test func goalNoRemainingDatesOrAlreadyReached() throws {
    for deadline in ["2026-01-01", "2026-01-31", "2026-02-27"] {
        let result = try trip(deadline: deadline).project()
        #expect(result.status == .noDates)
        #expect(result.required.isEmpty && result.planned.isEmpty)
        #expect(result.shortfall == 6000)
    }
    let met = try trip(target: 399).project()
    #expect(met.status == .reached && met.shortfall == 0)
    #expect(met.required.isEmpty && met.planned.isEmpty)
    #expect(met.points.last?.base == 400)
}

@Test func goalRoundsUpAndNeverOverfunds() throws {
    let payments = try trip(target: 401).project().required
    #expect(payments.first?.amount == Decimal(string: "0.17"))
    #expect(payments.last?.amount == Decimal(string: "0.15"))
    #expect(payments.reduce(Decimal.zero) { $0 + $1.amount } == 1)
    let tiny = try trip(target: Decimal(string: "400.01")!).project().required
    #expect(tiny.count == 1 && tiny.first?.amount == Decimal(string: "0.01"))
}

@Test func goalCapacityAndRangeRemainIndependent() throws {
    var plan = trip()
    plan.paid = ["2026-02-28"]
    plan.capacity = 1199
    let result = try plan.project()
    #expect(result.required.count == 5 && result.required.first?.amount == 1200)
    #expect(result.status == .shortfall && result.affordable == false)
    plan.capacity = 1200
    plan.low = nil
    #expect(throws: GoalSimulation.Problem.self) { try plan.project() }
    plan.high = nil
    let base = try plan.project()
    #expect(base.status == .baseOnly && base.affordable == true)
    #expect(base.points.last?.low == nil && base.points.last?.high == nil)
    plan.monthly = -1
    #expect(throws: GoalSimulation.Problem.self) { try plan.project() }
}
