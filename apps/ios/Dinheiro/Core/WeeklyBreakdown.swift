import Foundation

struct WeeklyBreakdown {
    let change: ClosingChange
    let inflow: Decimal
    let earnings: Decimal
    let spending: Decimal
    let adjustment: Decimal
    let exchange: Decimal

    static func make(_ start: ClosingPoint, _ end: ClosingPoint, currency: String,
                     inflow: Decimal, earnings: Decimal, spending: Decimal) -> WeeklyBreakdown? {
        guard ["BRL", "USD"].contains(currency), start.usd == end.usd,
              validCents(inflow), inflow >= 0, validCents(earnings),
              validCents(spending), spending >= 0,
              let change = ClosingChange.compare(start, end, currency: currency) else { return nil }

        let brlChange = end.brl - start.brl
        let explainedBRL = inflow + earnings - spending
        guard brlChange.isFinite, explainedBRL.isFinite, brlChange == explainedBRL else { return nil }

        let displayed: (Decimal, Decimal, Decimal)
        if currency == "BRL" {
            displayed = (inflow, earnings, spending)
        } else {
            guard let rate = end.rate,
                  let convertedInflow = converted(inflow, rate: rate),
                  let convertedEarnings = converted(earnings, rate: rate),
                  let convertedSpending = converted(spending, rate: rate) else { return nil }
            displayed = (convertedInflow, convertedEarnings, convertedSpending)
        }

        let adjustment = change.change - displayed.0 - displayed.1 + displayed.2 - change.fx
        guard validCents(displayed.0), validCents(displayed.1), validCents(displayed.2),
              validCents(adjustment) else { return nil }
        return WeeklyBreakdown(change: change, inflow: displayed.0, earnings: displayed.1,
                               spending: displayed.2, adjustment: adjustment, exchange: 0)
    }

    private static func validCents(_ value: Decimal) -> Bool {
        guard value.isFinite, abs(value) < Decimal(1 << 46) else { return false }
        var input = value
        var rounded = Decimal.zero
        NSDecimalRound(&rounded, &input, 2, .plain)
        return rounded == value
    }

    private static func converted(_ amount: Decimal, rate: Decimal) -> Decimal? {
        guard rate.isFinite, rate > 0 else { return nil }
        var input = amount
        var divisor = rate
        var value = Decimal.zero
        guard NSDecimalDivide(&value, &input, &divisor, .plain) == .noError, value.isFinite else { return nil }
        var rounded = Decimal.zero
        NSDecimalRound(&rounded, &value, 2, .plain)
        guard rounded.isFinite else { return nil }
        return rounded
    }
}
