import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

struct GoalWatchTests {
    private func snapshot(_ version: String = "a", date: String = "2026-01-31",
                          reserved: Decimal = 400, target: Decimal = 6400, day: Int = 31,
                          deadline: String = "2026-07-31", currency: String = "BRL",
                          account: String = "cash", goal: String = "trip") -> GoalReserveSnapshot {
        .init(version: String(repeating: version, count: 64), asOf: date, goals: [
            .init(id: goal, name: "Viagem", accountID: account, accountName: "Reserva",
                  currency: currency, deadline: deadline, day: day,
                  target: Money(target), reserved: Money(reserved), balance: Money(7000))
        ])
    }

    private func plan(_ source: GoalReserveSnapshot) throws -> GoalSimulation {
        try source.reviewedPlan(previous: source, goalID: "trip", monthly: 800, low: 700, high: 900, alternative: "")
    }

    private func initial() throws -> GoalWatch {
        let source = snapshot()
        let proposal = try plan(source)
        return try #require(GoalWatch(plan: proposal, snapshot: source))
    }

    @Test func acceptsOnlyOriginalTermAndConfirmedRange() throws {
        let source = snapshot()
        var proposal = try plan(source)
        proposal.high = nil
        #expect(GoalWatch(plan: proposal, snapshot: source) == nil)
        proposal.low = nil
        #expect(GoalWatch(plan: proposal, snapshot: source) == nil)
        proposal = try plan(source)
        proposal.high = 799
        #expect(GoalWatch(plan: proposal, snapshot: source) == nil)
        let longer = try source.reviewedPlan(previous: source, goalID: "trip", monthly: 800,
                                             low: 700, high: 900, alternative: "2026-09-30")
        #expect(GoalWatch(plan: longer, snapshot: source) == nil)
        let original = try plan(source)
        #expect(GoalWatch(plan: original, snapshot: snapshot(reserved: 500)) == nil)
    }

    @Test func snoozeRequiresFutureCivilDayAndConfirmedData() throws {
        var watch = try initial()
        #expect(watch.state == .active)
        #expect(watch.evidence?.minimumGap == 600)
        for invalid in ["2026-01-31", "2026-02-29", "2026-02-07T00:00:00.000Z"] {
            watch.snooze(until: invalid)
            #expect(watch.state == .active)
        }
        watch.snooze(until: "2026-02-14")
        watch.update(snapshot("b", date: "2026-02-07"))
        #expect(watch.state == .snoozed("2026-02-14"))
        watch.suspend()
        #expect(watch.state == .suspended)
        #expect(watch.evidence == nil)
        #expect(watch.plan == nil)
        watch.update(snapshot("b", date: "2026-02-07"))
        #expect(watch.state == .snoozed("2026-02-14"))
        watch.update(snapshot("c", date: "2026-02-14"))
        #expect(watch.state == .reopened)
    }

    @Test func dismissalSurvivesFailureUntilMaterialChange() throws {
        var watch = try initial()
        watch.dismissAlert()
        watch.update(snapshot("b", date: "2026-02-07"))
        #expect(watch.state == .dismissed)
        watch.update(snapshot("c", date: "2026-02-14", reserved: 8000))
        #expect(watch.state == .suspended)
        watch.update(snapshot("d", date: "2026-02-21"))
        #expect(watch.state == .dismissed)
        watch.update(snapshot("e", date: "2026-02-28"))
        #expect(watch.state == .reopened)
        #expect(watch.evidence?.minimumGap == 1500)
        #expect(watch.plan?.monthly == 800)
        #expect(watch.plan?.low == 700)
        #expect(watch.plan?.high == 900)
        let fresh = try initial()
        #expect(fresh.state == .active)
    }

    @Test func resolutionRequiresNewEvidenceAndKeepsOriginalAssumptions() throws {
        var watch = try initial()
        watch.update(snapshot(reserved: 6400))
        #expect(watch.state == .suspended)
        watch.update(snapshot("b", date: "2026-02-07", reserved: 1000))
        #expect(watch.state == .uncertain)
        watch.update(snapshot("c", date: "2026-02-14", reserved: 2200))
        #expect(watch.state == .resolved)
        watch.update(snapshot("c", date: "2026-02-14", reserved: 2200))
        #expect(watch.state == .resolved)
        let covered = snapshot(reserved: 6400)
        let proposal = try plan(covered)
        #expect(GoalWatch(plan: proposal, snapshot: covered)?.state == .covered)
    }

    @Test func changedScopeOrInvalidEvidenceSuspends() throws {
        for invalid in [
            snapshot("b", target: 6000), snapshot("b", day: 1),
            snapshot("b", deadline: "2026-09-30"), snapshot("b", currency: "USD"),
            snapshot("b", account: "other"), snapshot("b", goal: "other"),
            snapshot("g"), snapshot("b", date: "2026-01-30"),
            snapshot(date: "2026-02-01"), snapshot("b", date: "2026-07-31")
        ] {
            var watch = try initial()
            watch.update(invalid)
            #expect(watch.state == .suspended)
            #expect(watch.plan == nil)
            #expect(watch.evidence == nil)
            #expect(!watch.canMute)
        }
    }

    @Test func sameDayCorrectionCanRestorePreviousContentHash() throws {
        var watch = try initial()
        watch.update(snapshot("b", reserved: 6400))
        #expect(watch.state == .resolved)
        watch.update(snapshot())
        #expect(watch.state == .active)
        #expect(watch.evidence?.minimumGap == 600)
        watch.update(snapshot("b", reserved: 6400))
        #expect(watch.state == .resolved)
    }

    @Test func olderDayCannotReplaceNewerEvidenceEvenWithKnownHash() throws {
        var watch = try initial()
        let latest = snapshot("b", date: "2026-02-07", reserved: 6400)
        watch.update(latest)
        #expect(watch.state == .resolved)
        for stale in [snapshot(), snapshot("c", date: "2026-02-06")] {
            watch.update(stale)
            #expect(watch.state == .suspended)
            #expect(watch.asOf == "2026-02-07")
            #expect(watch.plan == nil)
            #expect(watch.evidence == nil)
        }
        watch.update(latest)
        #expect(watch.state == .resolved)
    }
}
