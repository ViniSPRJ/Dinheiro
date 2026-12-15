import Foundation

struct WeeklyFlow: Decodable, Identifiable, Sendable {
    let id, sourceId, date, currency, kind, version, referenceVersion: String
    let destinationId: String?
    private let value: Money
    var amount: Decimal { value.value }

    enum CodingKeys: String, CodingKey {
        case id, sourceId, destinationId, date, currency, kind, version, referenceVersion, value = "amount"
    }

    var valid: Bool {
        guard [id, sourceId, version, referenceVersion].allSatisfy({ $0.wholeMatch(of: /[A-Za-z0-9_@.:-]{1,128}/) != nil }),
              version != referenceVersion, CivilDay(serverDate: date)?.iso == date,
              ["inflow", "earnings", "spending", "transfer"].contains(kind),
              (kind == "transfer") == (destinationId != nil), destinationId != sourceId,
              amount.isFinite, abs(amount) < 10_000_000_000_000,
              amount != 0, kind == "earnings" || amount > 0 else { return false }
        var input = amount, rounded = Decimal.zero
        NSDecimalRound(&rounded, &input, 2, .plain)
        return amount == rounded
    }
}

extension WeeklyHistory {
    func breakdown(currency: String) -> WeeklyBreakdown? {
        guard let flows, let change = change(currency: currency), let rate = after.rate else { return nil }
        // Sum each component in its source currency before converting and rounding once.
        func total(_ kind: String) -> Decimal {
            var brl = Decimal.zero, usd = Decimal.zero
            for flow in flows where flow.kind == kind {
                if flow.currency == "BRL" { brl += flow.amount } else { usd += flow.amount }
            }
            var value = currency == "BRL" ? brl + usd * rate : usd + brl / rate
            var rounded = Decimal.zero
            NSDecimalRound(&rounded, &value, 2, .plain)
            return rounded
        }
        let inflow = total("inflow"), earnings = total("earnings"), spending = total("spending")
        let adjustment = change.change - inflow - earnings + spending - change.fx
        guard [inflow, earnings, spending].allSatisfy({ $0.isFinite && abs($0) < Decimal(1 << 46) }),
              abs(adjustment) <= Decimal(3) / 100 else { return nil }
        return WeeklyBreakdown(change: change, inflow: inflow, earnings: earnings,
                               spending: spending, adjustment: adjustment)
    }
}
