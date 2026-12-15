import Foundation

/// One fixed hypothesis, scoped to the authenticated loader and lifetime of one sheet.
struct GoalWatch {
    enum State: Equatable {
        case covered, uncertain, active, snoozed(String), dismissed, suspended, reopened, resolved
    }

    private let original: GoalSimulation
    private var version: String
    private var item: GoalReserveSnapshot.Item
    private var lastGap: Decimal?
    private var muted: State?
    private var resolved = false

    private(set) var asOf: String
    private(set) var state = State.suspended
    private(set) var plan: GoalSimulation?
    private(set) var evidence: GoalAlertEvidence?

    init?(plan: GoalSimulation, snapshot: GoalReserveSnapshot) {
        guard let checked = try? snapshot.validated(),
              let goal = checked.goals.first(where: { $0.id == plan.goalID }),
              plan.asOf == checked.asOf, plan.deadline == goal.deadline, plan.day == goal.day,
              plan.currency == goal.currency, plan.target == goal.target.value,
              plan.reserve.id == goal.accountID, plan.reserve.balance == goal.reserved.value,
              plan.low != nil, plan.high != nil, plan.paid.isEmpty, plan.capacity == nil,
              (try? plan.project()) != nil else { return nil }
        original = plan
        version = checked.version
        item = goal
        asOf = checked.asOf
        update(checked)
    }

    var canMute: Bool { state == .active || state == .reopened }

    func canSnooze(until date: String) -> Bool {
        canMute && date > asOf && CivilDay(serverDate: date)?.iso == date
    }

    mutating func snooze(until date: String) {
        guard canSnooze(until: date) else { return }
        state = .snoozed(date)
        muted = state
    }

    mutating func dismissAlert() {
        guard canMute else { return }
        state = .dismissed
        muted = state
    }

    mutating func suspend() {
        plan = nil
        evidence = nil
        state = .suspended
    }

    mutating func update(_ snapshot: GoalReserveSnapshot) {
        suspend()
        guard let fresh = try? snapshot.validated(), fresh.asOf >= asOf,
              let goal = fresh.goals.first(where: { $0.id == original.goalID }),
              goal.accountID == item.accountID, goal.currency == item.currency,
              goal.target.value == item.target.value, goal.deadline == item.deadline,
              goal.day == item.day else { return }

        // The sheet delivers only the current request. A content hash may recur
        // after a same-day correction, but the civil date must never go back.
        if fresh.version == version {
            guard fresh.asOf == asOf, goal.reserved.value == item.reserved.value,
                  goal.balance.value == item.balance.value, goal.name == item.name,
                  goal.accountName == item.accountName else { return }
        } else {
            version = fresh.version
        }
        item = goal
        asOf = fresh.asOf
        guard var next = try? fresh.simulation(goalID: original.goalID, monthly: original.monthly) else { return }
        next.low = original.low
        next.high = original.high
        let assessment = GoalAlertEvidence(plan: next, complete: true)
        switch assessment.verdict {
        case .incomplete: return
        case .uncertain:
            state = .uncertain
            resolved = false
        case .covered:
            resolved = resolved || lastGap != nil
            state = resolved ? .resolved : .covered
            lastGap = nil
            muted = nil
        case .shortfall:
            guard let gap = assessment.minimumGap else { return }
            let expired: Bool
            if case .snoozed(let end) = muted { expired = asOf >= end } else { expired = false }
            if expired || (lastGap != nil && lastGap != gap) {
                muted = nil
                state = .reopened
            } else {
                state = muted ?? .active
            }
            lastGap = gap
            resolved = false
        }
        plan = next
        evidence = assessment
    }
}
