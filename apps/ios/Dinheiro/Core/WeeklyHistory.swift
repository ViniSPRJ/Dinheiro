import Foundation

/// The server checks independent references. Recheck scope, dates and arithmetic
/// on the wire before allowing the client to compare the two observations.
struct WeeklyHistory: Decodable, Sendable {
    struct Source: Decodable, Identifiable, Sendable {
        let id, kind, currency, version, asOf, validThrough: String
        private let value: Money
        var amount: Decimal { value.value }
        enum CodingKeys: String, CodingKey {
            case id, kind, currency, version, asOf, validThrough, value = "amount"
        }
    }

    struct Close: Decodable, Sendable {
        let date, version, referenceVersion: String
        let rateDate, rateVersion, rateCalendar: String?
        let sources: [Source]
        private let local, foreign: Money
        private let quote: Money?
        var brl: Decimal { local.value }
        var usd: Decimal { foreign.value }
        var rate: Decimal? { quote?.value }
        enum CodingKeys: String, CodingKey {
            case date, version, referenceVersion, rateDate, rateVersion, rateCalendar, sources
            case local = "brl", foreign = "usd", quote = "rate"
        }

        var expectedRateDate: String { PTAXCalendar.expected(date) }

        private var verifiedRate: Bool {
            guard let rate else { return rateDate == nil && rateVersion == nil && rateCalendar == nil }
            guard rateDate == expectedRateDate, rateVersion.map(key) == true,
                  exact(rate, digits: 8), rate > 0, rate < 1_000_000 else { return false }
            // Legacy responses can attest only to a publication on the closing date.
            if rateCalendar == nil { return rateDate == date }
            return date.hasPrefix("2026-") && rateCalendar == PTAXCalendar.version
        }

        fileprivate func validate() throws {
            guard validDay(date), key(version), key(referenceVersion), version != referenceVersion,
                  (1...10_000).contains(sources.count), Set(sources.map(\.id)).count == sources.count,
                  verifiedRate
            else { throw APIError.invalidResponse }
            var totals: [String: Decimal] = [:]
            for row in sources {
                guard key(row.id), key(row.version), ["BRL", "USD"].contains(row.currency),
                      ["asset", "debt", "portfolio"].contains(row.kind),
                      validDay(row.asOf), validDay(row.validThrough),
                      row.asOf <= date, date <= row.validThrough,
                      row.amount >= 0, row.amount < 10_000_000_000_000, exact(row.amount, digits: 2)
                else { throw APIError.invalidResponse }
                totals[row.currency, default: 0] += row.kind == "debt" ? -row.amount : row.amount
            }
            guard brl == totals["BRL", default: 0], usd == totals["USD", default: 0] else {
                throw APIError.invalidResponse
            }
        }

        private func validDay(_ day: String) -> Bool {
            day >= "1994-07-01" && CivilDay(serverDate: day)?.iso == day
        }
        private func key(_ value: String) -> Bool {
            value.wholeMatch(of: /[A-Za-z0-9_@.:-]{1,128}/) != nil
        }
        private func exact(_ value: Decimal, digits: Int) -> Bool {
            var input = value, result = Decimal.zero
            NSDecimalRound(&result, &input, digits, .plain)
            return value.isFinite && result == value
        }
        fileprivate var point: ClosingPoint { ClosingPoint(date: date, brl: brl, usd: usd, rate: rate) }
    }

    let before, after: Close
    let flows: [WeeklyFlow]?

    func validated() throws -> Self {
        try before.validate()
        try after.validate()
        if let publication = before.rateDate, publication == after.rateDate, before.rate != after.rate {
            throw APIError.invalidResponse
        }
        let start = Dictionary(uniqueKeysWithValues: before.sources.map { ($0.id, $0) })
        guard before.date < after.date, start.count == after.sources.count,
              after.sources.allSatisfy({ start[$0.id]?.kind == $0.kind && start[$0.id]?.currency == $0.currency })
        else { throw APIError.invalidResponse }
        if let flows {
            guard flows.count <= 10_000, Set(flows.map(\.id)).count == flows.count else {
                throw APIError.invalidResponse
            }
            let byID = Dictionary(uniqueKeysWithValues: flows.map { ($0.id, $0) })
            var claimedFees = Set<String>()
            var net: [String: Decimal] = [:]
            for flow in flows {
                guard flow.valid, start[flow.sourceId]?.currency == flow.currency,
                      before.date < flow.date, flow.date <= after.date else { throw APIError.invalidResponse }
                if let destination = flow.destinationId {
                    guard let target = start[destination], target.currency == (flow.destinationCurrency ?? flow.currency)
                    else { throw APIError.invalidResponse }
                    if flow.kind == "exchange" {
                        guard target.kind != "debt", start[flow.sourceId]?.kind != "debt" else { throw APIError.invalidResponse }
                        if let feeID = flow.feeId {
                            guard let fee = byID[feeID], fee.kind == "spending", fee.sourceId == flow.sourceId,
                                  fee.date == flow.date, claimedFees.insert(feeID).inserted else { throw APIError.invalidResponse }
                        }
                    }
                    net[destination, default: 0] += flow.destinationAmount ?? flow.amount
                    net[flow.sourceId, default: 0] -= flow.amount
                } else {
                    net[flow.sourceId, default: 0] += flow.kind == "spending" ? -flow.amount : flow.amount
                }
            }
            for row in after.sources {
                guard let first = start[row.id],
                      net[row.id, default: 0] == (row.kind == "debt" ? first.amount - row.amount : row.amount - first.amount)
                else { throw APIError.invalidResponse }
            }
        }
        return self
    }

    func change(currency: String) -> ClosingChange? {
        guard (try? validated()) != nil else { return nil }
        return ClosingChange.compare(before.point, after.point, currency: currency)
    }
}
