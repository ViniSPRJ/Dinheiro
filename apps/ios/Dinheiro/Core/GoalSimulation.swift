import Foundation

struct GoalPathPoint: Equatable, Sendable, Identifiable {
    var id: Int { index }
    let index: Int
    let date: String
    let base: Decimal
    let low, high: Decimal?
}

/// Nominal projection in one confirmed currency. No writes or implicit exchange rates.
struct GoalSimulation {
    struct Reserve {
        let id, currency: String
        let balance: Decimal
        let linkedGoals: Set<String>
    }

    struct Payment: Equatable {
        let date: String
        let amount: Decimal
    }

    enum Status { case reached, noDates, baseOnly, shortfall, uncertain, covered }
    enum Problem: Error { case currency, reserve, amount, schedule, range }

    struct Result {
        let currency: String
        let status: Status
        let points: [GoalPathPoint]
        let gap, shortfall: Decimal
        let required: [Payment]
        let planned: [Payment]
        let affordable: Bool?
    }

    let goalID: String
    let currency: String?
    let target: Decimal
    let reserve: Reserve
    let asOf, deadline: String
    let day: Int
    var paid: Set<String> = []
    var monthly: Decimal
    var low: Decimal?
    var high: Decimal?
    /// Verified monthly free cash after obligations, in the same currency.
    var capacity: Decimal?

    func project() throws -> Result {
        guard let currency, ["BRL", "USD"].contains(currency), currency == reserve.currency
        else { throw Problem.currency }
        guard !goalID.isEmpty, !reserve.id.isEmpty, reserve.linkedGoals == [goalID]
        else { throw Problem.reserve }
        guard target > 0, [target, reserve.balance, monthly, capacity, low, high]
            .compactMap({ $0 }).allSatisfy(Self.valid) else { throw Problem.amount }
        if let low, let high {
            guard low <= monthly, monthly <= high else { throw Problem.range }
        } else if low != nil || high != nil { throw Problem.range }
        guard let dates = GoalSchedule.dates(asOf: asOf, deadline: deadline, day: day, paid: paid)
        else { throw Problem.schedule }

        let gap = max(0, target - reserve.balance)
        let active = gap == 0 ? [] : dates
        let points = ([asOf] + active).enumerated().map { index, date in
            func value(_ contribution: Decimal) -> Decimal {
                reserve.balance + Decimal(index) * contribution
            }
            return GoalPathPoint(index: index, date: date, base: value(monthly),
                                 low: low.map(value), high: high.map(value))
        }
        let final = points[active.count]
        let status: Status
        if gap == 0 { status = .reached }
        else if active.isEmpty { status = .noDates }
        else if let minimum = final.low, let maximum = final.high {
            status = maximum < target ? .shortfall : minimum >= target ? .covered : .uncertain
        } else { status = .baseOnly }

        func payments(_ amount: Decimal) -> [Payment] {
            var remaining = gap
            var result: [Payment] = []
            for date in active {
                let installment = min(amount, remaining)
                if installment <= 0 { break }
                result.append(Payment(date: date, amount: installment))
                remaining -= installment
            }
            return result
        }
        var average = active.isEmpty ? 0 : gap / Decimal(active.count)
        var required = Decimal.zero
        NSDecimalRound(&required, &average, 2, .up)
        return Result(currency: currency, status: status, points: points, gap: gap,
                      shortfall: max(0, target - final.base), required: payments(required),
                      planned: payments(monthly),
                      affordable: active.isEmpty ? nil : capacity.map { $0 >= required })
    }

    static func valid(_ amount: Decimal) -> Bool {
        guard amount.isFinite, amount >= 0, amount < 10_000_000_000_000 else { return false }
        var input = amount, rounded = Decimal.zero
        NSDecimalRound(&rounded, &input, 2, .plain)
        return rounded == amount
    }
}
