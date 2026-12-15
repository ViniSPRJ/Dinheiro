import Foundation

struct WeeklyFlow: Decodable, Identifiable, Sendable {
    let id, sourceId, date, currency, kind, version, referenceVersion: String
    let destinationId, feeId: String?
    private let received: Money?
    var destinationAmount: Decimal? { received?.value }
    var destinationCurrency: String? {
        guard kind == "exchange" else { return nil }
        return currency == "BRL" ? "USD" : "BRL"
    }
    var effectiveRate: Decimal? {
        guard kind == "exchange", let destinationAmount, destinationAmount > 0, amount > 0 else { return nil }
        return currency == "BRL" ? amount / destinationAmount : destinationAmount / amount
    }
    private let value: Money
    var amount: Decimal { value.value }

    enum CodingKeys: String, CodingKey {
        case received = "destinationAmount", feeId
        case id, sourceId, destinationId, date, currency, kind, version, referenceVersion, value = "amount"
    }

    var valid: Bool {
        guard [id, sourceId, version, referenceVersion].allSatisfy({ $0.wholeMatch(of: /[A-Za-z0-9_@.:-]{1,128}/) != nil }),
              version != referenceVersion, CivilDay(serverDate: date)?.iso == date,
              ["inflow", "earnings", "spending", "transfer", "exchange"].contains(kind),
              (kind == "transfer" || kind == "exchange") == (destinationId != nil), destinationId != sourceId,
              kind == "exchange" || feeId == nil,
              (kind == "exchange") == (destinationAmount != nil),
              Self.validCents(amount), kind == "earnings" || amount > 0 else { return false }
        if let destinationAmount { return destinationAmount > 0 && Self.validCents(destinationAmount) }
        return true
    }

    private static func validCents(_ amount: Decimal) -> Bool {
        guard amount.isFinite, amount != 0, abs(amount) < 10_000_000_000_000 else { return false }
        var input = amount, rounded = Decimal.zero
        NSDecimalRound(&rounded, &input, 2, .plain)
        return amount == rounded
    }
}

extension WeeklyHistory {
    var hasExchange: Bool { flows?.contains { $0.kind == "exchange" } == true }

    func breakdown(currency: String) -> WeeklyBreakdown? {
        guard let flows, let change = change(currency: currency), let rate = after.rate else { return nil }
        // Sum each component in its source currency before converting and rounding once.
        func total(_ kind: String) -> Decimal {
            var brl = Decimal.zero, usd = Decimal.zero
            for flow in flows where flow.kind == kind {
                if let received = flow.destinationAmount {
                    // Both legs at the closing rate. The fee is already a separate spending row.
                    if flow.currency == "BRL" { brl -= flow.amount; usd += received }
                    else { usd -= flow.amount; brl += received }
                } else if flow.currency == "BRL" { brl += flow.amount } else { usd += flow.amount }
            }
            var value = currency == "BRL" ? brl + usd * rate : usd + brl / rate
            var rounded = Decimal.zero
            NSDecimalRound(&rounded, &value, 2, .plain)
            return rounded
        }
        let inflow = total("inflow"), earnings = total("earnings"), spending = total("spending")
        let exchange = total("exchange")
        let adjustment = change.change - inflow - earnings + spending - change.fx - exchange
        guard [inflow, earnings, spending, exchange].allSatisfy({ $0.isFinite && abs($0) < Decimal(1 << 46) }),
              abs(adjustment) <= Decimal(3) / 100 else { return nil }
        return WeeklyBreakdown(change: change, inflow: inflow, earnings: earnings,
                               spending: spending, adjustment: adjustment, exchange: exchange)
    }
}
