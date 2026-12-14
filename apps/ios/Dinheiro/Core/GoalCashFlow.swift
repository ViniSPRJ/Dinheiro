import Foundation

struct GoalCashFlow {
    struct Month {
        let date: String
        let currency: String
        let income: Decimal
        let essential: Decimal
        let discretionary: Decimal
        let commitments: Decimal
        let reserved: Decimal
        let complete: Bool
        let residual: Decimal

        var free: Decimal {
            income - essential - discretionary - commitments - reserved
        }
    }

    let planned: Bool?
    let firstRequiredGap: GoalSimulation.Payment?
    var required: Bool { firstRequiredGap == nil }
    let months: [Month]

    static func assess(_ result: GoalSimulation.Result, currency: String, months: [Month]) -> GoalCashFlow? {
        guard currency == result.currency, ["BRL", "USD"].contains(currency), !result.points.dropFirst().isEmpty else { return nil }

        let dates = result.points.dropFirst().map(\.date)
        guard dates.allSatisfy({ CivilDay(serverDate: $0)?.iso == $0 }),
              Set(dates).count == dates.count,
              months.count == dates.count,
              months.allSatisfy({ $0.currency == currency && $0.complete && $0.residual == 0 &&
                  CivilDay(serverDate: $0.date)?.iso == $0.date &&
                  [$0.income, $0.essential, $0.discretionary, $0.commitments, $0.reserved, $0.residual]
                    .allSatisfy(validMoney) }),
              Set(months.map(\.date)).count == months.count,
              Set(months.map(\.date)) == Set(dates),
              result.required.allSatisfy(validPayment),
              result.planned.allSatisfy(validPayment)
        else { return nil }

        let orderedMonths = months.sorted { $0.date < $1.date }
        let freeByDate = Dictionary(uniqueKeysWithValues: orderedMonths.map { ($0.date, $0.free) })
        guard paymentsAreCovered(result.required, by: freeByDate),
              paymentsAreCovered(result.planned, by: freeByDate) else { return nil }

        let firstGap = result.required.first { $0.amount > (freeByDate[$0.date] ?? 0) }
        let plannedAffordable = result.planned.isEmpty ? nil : affordable(result.planned, by: freeByDate)
        return GoalCashFlow(planned: plannedAffordable, firstRequiredGap: firstGap, months: orderedMonths)
    }

    private static func validMoney(_ value: Decimal) -> Bool {
        GoalSimulation.valid(value)
    }

    private static func validPayment(_ payment: GoalSimulation.Payment) -> Bool {
        CivilDay(serverDate: payment.date)?.iso == payment.date && validMoney(payment.amount) && payment.amount > 0
    }

    private static func paymentsAreCovered(_ payments: [GoalSimulation.Payment], by free: [String: Decimal]) -> Bool {
        let paymentDates = payments.map(\.date)
        return Set(paymentDates).count == paymentDates.count && paymentDates.allSatisfy { free[$0] != nil }
    }

    private static func affordable(_ payments: [GoalSimulation.Payment], by free: [String: Decimal]) -> Bool {
        payments.allSatisfy { payment in
            guard let available = free[payment.date] else { return false }
            return available >= payment.amount
        }
    }
}
