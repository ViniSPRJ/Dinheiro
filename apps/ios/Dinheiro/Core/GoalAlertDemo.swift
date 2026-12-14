import Foundation

/// One deterministic, in-memory timeline per presentation, with a single alert slot.
struct GoalAlertDemo {
    struct Key: Hashable {
        let server, owner, goal, rule: String
    }
    enum State: Equatable {
        case uncertain, new, ongoing, snoozed(String), dismissed, suspended, reopened, resolved
    }

    private struct Closing {
        let date: String
        let reserve: Decimal?
        let high: Decimal
    }
    private static let weeks = [
        Closing(date: "2026-01-31", reserve: 400, high: 1000),
        Closing(date: "2026-02-07", reserve: 400, high: 900),
        Closing(date: "2026-02-14", reserve: 400, high: 900),
        Closing(date: "2026-02-21", reserve: nil, high: 900),
        Closing(date: "2026-02-28", reserve: 400, high: 900),
        Closing(date: "2026-03-07", reserve: 2900, high: 900)
    ]

    let key = Key(server: "fixture", owner: "demo", goal: "trip", rule: "shortfall")
    private(set) var index = 0
    private(set) var state = State.uncertain
    private(set) var lastValid = weeks[0].date
    private var priorGap: Decimal?
    private var mutedUntil: String?
    private var dismissed = false

    var date: String { Self.weeks[index].date }
    var nextDate: String? { Self.weeks.dropFirst(index + 1).first?.date }
    var canMute: Bool { [.new, .ongoing, .reopened].contains(state) }

    func plan(extended: Bool = false) -> GoalSimulation? {
        let week = Self.weeks[index]
        guard let balance = week.reserve else { return nil }
        return GoalSimulation(goalID: key.goal, currency: "BRL", target: 6400,
            reserve: .init(id: "trip-fund", currency: "BRL", balance: balance, linkedGoals: [key.goal]),
            asOf: date, deadline: extended ? "2026-09-30" : "2026-07-31",
            day: 31, monthly: 800, low: 700, high: week.high)
    }

    var evidence: GoalAlertEvidence? {
        plan().map { GoalAlertEvidence(plan: $0, complete: true) }
    }

    mutating func snooze() {
        guard canMute, let nextDate else { return }
        mutedUntil = nextDate
        state = .snoozed(nextDate)
    }

    mutating func dismissAlert() {
        guard canMute else { return }
        dismissed = true
        state = .dismissed
    }

    mutating func advance() {
        guard nextDate != nil else { return }
        index += 1
        guard let evidence, evidence.verdict != .incomplete else {
            state = .suspended
            return
        }
        lastValid = date
        switch evidence.verdict {
        case .shortfall:
            // For this fixture, a change in the best-case gap is material.
            let changed = priorGap != nil && priorGap != evidence.minimumGap
            let expired = mutedUntil.map { date >= $0 } ?? false
            if changed || expired {
                state = .reopened
                dismissed = false
                mutedUntil = nil
            } else if dismissed {
                state = .dismissed
            } else if let mutedUntil {
                state = .snoozed(mutedUntil)
            } else {
                state = priorGap == nil ? .new : .ongoing
            }
            priorGap = evidence.minimumGap
        case .covered:
            state = .resolved
            priorGap = nil
            dismissed = false
            mutedUntil = nil
        case .uncertain: state = .uncertain
        case .incomplete: state = .suspended
        }
    }
}
