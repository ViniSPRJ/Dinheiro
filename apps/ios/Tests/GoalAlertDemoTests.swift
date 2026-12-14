import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

struct GoalAlertDemoTests {
    @Test func oneAlertAcrossClosings() {
        var demo = GoalAlertDemo()
        let key = demo.key
        #expect(demo.state == .uncertain)
        #expect(demo.evidence?.verdict == .uncertain)
        demo.advance()
        #expect(demo.state == .new)
        #expect(demo.evidence?.minimumGap == 600)
        demo.advance()
        #expect(demo.state == .ongoing)
        demo.advance()
        #expect(demo.state == .suspended)
        #expect(demo.lastValid == "2026-02-14")
        #expect(demo.evidence == nil)
        #expect(demo.plan(extended: true) == nil)
        demo.advance()
        #expect(demo.state == .reopened)
        #expect(demo.evidence?.minimumGap == 1500)
        demo.advance()
        #expect(demo.state == .resolved)
        #expect(demo.evidence?.result?.points.last?.low == 6400)
        #expect(demo.nextDate == nil)
        demo.advance()
        #expect(demo.key == key)
        #expect(demo.state == .resolved)
    }

    @Test func snoozeExpiresOnlyWithConfirmedEvidence() {
        var demo = GoalAlertDemo()
        demo.advance()
        demo.snooze()
        #expect(demo.state == .snoozed("2026-02-14"))
        demo.advance()
        #expect(demo.state == .reopened)
        demo.snooze()
        demo.advance()
        #expect(demo.state == .suspended)
        demo.advance()
        #expect(demo.state == .reopened)
    }

    @Test func dismissalRespectsMaterialChangeAndFreshSession() {
        var demo = GoalAlertDemo()
        demo.advance()
        demo.dismissAlert()
        demo.advance()
        #expect(demo.state == .dismissed)
        var fresh = GoalAlertDemo()
        fresh.advance()
        #expect(fresh.state == .new)
        demo.advance()
        #expect(demo.state == .suspended)
        demo.advance()
        #expect(demo.state == .reopened)
        demo.dismissAlert()
        demo.advance()
        #expect(demo.state == .resolved)
    }

    @Test func simulationCannotResolve() throws {
        var demo = GoalAlertDemo()
        demo.advance()
        let proposal = try #require(demo.plan(extended: true))
        let projected = try proposal.project()
        #expect(projected.shortfall == 0)
        #expect(demo.plan()?.deadline == "2026-07-31")
        #expect(demo.state == .new)
        #expect(demo.evidence?.minimumGap == 600)
    }
}
