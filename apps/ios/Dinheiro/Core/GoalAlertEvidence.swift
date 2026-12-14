import Foundation

struct GoalAlertEvidence {
    enum Verdict: Equatable {
        case incomplete
        case uncertain
        case shortfall
        case covered
    }

    let verdict: Verdict
    let minimumGap: Decimal?
    let result: GoalSimulation.Result?

    init(plan: GoalSimulation, complete: Bool) {
        guard complete, let projected = try? plan.project() else {
            self.init(verdict: .incomplete, minimumGap: nil, result: nil)
            return
        }

        if projected.status == .reached {
            self.init(verdict: .covered, minimumGap: nil, result: projected)
            return
        }

        guard !projected.points.dropFirst().isEmpty,
              plan.low != nil, plan.high != nil else {
            self.init(verdict: .incomplete, minimumGap: nil, result: nil)
            return
        }

        switch projected.status {
        case .uncertain:
            self.init(verdict: .uncertain, minimumGap: nil, result: projected)
        case .covered:
            self.init(verdict: .covered, minimumGap: nil, result: projected)
        case .shortfall:
            let gap = projected.points.last.flatMap { point in
                point.high.map { plan.target - $0 }
            }
            guard let gap else {
                self.init(verdict: .incomplete, minimumGap: nil, result: nil)
                return
            }
            self.init(verdict: .shortfall, minimumGap: gap, result: projected)
        case .reached:
            self.init(verdict: .covered, minimumGap: nil, result: projected)
        case .noDates, .baseOnly:
            self.init(verdict: .incomplete, minimumGap: nil, result: nil)
        }
    }

    private init(verdict: Verdict, minimumGap: Decimal?, result: GoalSimulation.Result?) {
        self.verdict = verdict
        self.minimumGap = minimumGap
        self.result = result
    }
}
