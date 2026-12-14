import Foundation

struct ClosingPoint: Codable, Equatable {
    let date: String
    let brl: Decimal
    let usd: Decimal
    let rate: Decimal?
}

struct ClosingChange: Equatable {
    let before: Decimal
    let after: Decimal
    let change: Decimal
    let balance: Decimal
    let fx: Decimal
    let adjustment: Decimal

    static func compare(_ before: ClosingPoint, _ after: ClosingPoint, currency: String) -> ClosingChange? {
        guard ["BRL", "USD"].contains(currency),
              let beforeDay = CivilDay(serverDate: before.date), beforeDay.iso == before.date,
              let afterDay = CivilDay(serverDate: after.date), afterDay.iso == after.date,
              before.date >= "1994-07-01", before.date < after.date,
              validAmount(before.brl), validAmount(before.usd),
              validAmount(after.brl), validAmount(after.usd),
              let beforeRate = before.rate, validRate(beforeRate),
              let afterRate = after.rate, validRate(afterRate)
        else { return nil }

        let oldValue: Decimal
        let newValue: Decimal
        let balanceValue: Decimal
        let fxValue: Decimal
        if currency == "BRL" {
            oldValue = before.brl + before.usd * beforeRate
            newValue = after.brl + after.usd * afterRate
            balanceValue = (after.brl - before.brl) + (after.usd - before.usd) * afterRate
            fxValue = before.usd * (afterRate - beforeRate)
        } else {
            oldValue = before.usd + before.brl / beforeRate
            newValue = after.usd + after.brl / afterRate
            balanceValue = (after.usd - before.usd) + (after.brl - before.brl) / afterRate
            fxValue = before.brl * (1 / afterRate - 1 / beforeRate)
        }

        guard let old = roundedAmount(oldValue), let new = roundedAmount(newValue),
              let balance = roundedAmount(balanceValue), let fx = roundedAmount(fxValue) else { return nil }
        let change = new - old
        let adjustment = change - balance - fx
        guard validAmount(old), validAmount(new), validAmount(change), validAmount(balance),
              validAmount(fx), validAmount(adjustment) else { return nil }
        return ClosingChange(before: old, after: new, change: change, balance: balance,
                            fx: fx, adjustment: adjustment)
    }

    private static func validAmount(_ value: Decimal) -> Bool {
        guard value.isFinite, value > -Decimal(1 << 46), value < Decimal(1 << 46) else { return false }
        var input = value
        var rounded = Decimal.zero
        NSDecimalRound(&rounded, &input, 2, .plain)
        return rounded == value
    }

    private static func validRate(_ value: Decimal) -> Bool {
        guard value.isFinite, value > 0, value < 1_000_000 else { return false }
        var input = value
        var rounded = Decimal.zero
        NSDecimalRound(&rounded, &input, 8, .plain)
        return rounded == value
    }

    private static func roundedAmount(_ value: Decimal) -> Decimal? {
        guard value.isFinite else { return nil }
        var input = value
        var result = Decimal.zero
        NSDecimalRound(&result, &input, 2, .plain)
        return result.isFinite ? result : nil
    }
}
