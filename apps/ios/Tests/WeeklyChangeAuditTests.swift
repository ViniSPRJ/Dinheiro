import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private func auditHistory(start: String? = "5.00", end: String? = "5.20",
                          cents: Bool = false, flows: String = "null",
                          finalBRL: String = "900", finalUSD: String = "100") throws -> WeeklyHistory {
    func close(_ date: String, _ brl: String, _ rate: String?, usd: String) -> String {
        let quote = rate.map { #""rate":"\#($0)","rateDate":"\#(date)","rateVersion":"q","# } ?? ""
        return """
        {"date":"\(date)","version":"v","referenceVersion":"r",\(quote)"brl":"\(brl)","usd":"\(usd)",
         "sources":[
          {"id":"a","kind":"asset","currency":"BRL","amount":"\(brl)","version":"a","asOf":"\(date)","validThrough":"\(date)"},
          {"id":"b","kind":"asset","currency":"USD","amount":"\(usd)","version":"b","asOf":"\(date)","validThrough":"\(date)"}
         ]}
        """
    }
    let before = close("2026-06-30", cents ? "0" : "800", start, usd: cents ? "0.01" : "100")
    let after = close("2026-07-31", cents ? "0" : finalBRL, end, usd: cents ? "0.01" : finalUSD)
    let json = #"{"before":\#(before),"after":\#(after),"flows":\#(flows)}"#
    return try JSONDecoder().decode(WeeklyHistory.self, from: Data(json.utf8))
}

private let brlAudit = WeeklyChangeAudit.Reference(start: "2026-06-30", end: "2026-07-31",
    currency: "BRL", balance: "100,00", fx: "20,00", adjustment: "0,00", change: "120,00")

@Test func weeklyAuditRequiresAllFourMatches() throws {
    let history = try auditHistory()
    let exact = try WeeklyChangeAudit(history: history, currency: "BRL", reference: brlAudit, confirmed: true)
    #expect(exact.matches)
    #expect(exact.rows.count == 4)
    var shifted = brlAudit
    shifted.balance = "90,00"
    shifted.fx = "30,00"
    let mismatch = try WeeklyChangeAudit(history: history, currency: "BRL", reference: shifted, confirmed: true)
    #expect(!mismatch.matches)
    #expect(mismatch.rows.map(\.delta) == [10, -10, 0, 0])
    shifted.change = "120,01"
    #expect(throws: WeeklyChangeAudit.Problem.inconsistent) {
        try WeeklyChangeAudit(history: history, currency: "BRL", reference: shifted, confirmed: true)
    }
}

@Test func weeklyAuditUSDAndRoundingAdjustment() throws {
    let reference = WeeklyChangeAudit.Reference(start: brlAudit.start, end: brlAudit.end,
        currency: "USD", balance: "19,23", fx: "-6,15", adjustment: "0,00", change: "13,08")
    let usd = try WeeklyChangeAudit(history: auditHistory(), currency: "USD", reference: reference, confirmed: true)
    #expect(usd.matches)

    let cents = try auditHistory(start: "5.40", end: "5.50", cents: true)
    var adjusted = WeeklyChangeAudit.Reference(start: brlAudit.start, end: brlAudit.end,
        currency: "BRL", balance: "0,00", fx: "0,00", adjustment: "0,01", change: "0,01")
    let exact = try WeeklyChangeAudit(history: cents, currency: "BRL", reference: adjusted, confirmed: true)
    #expect(exact.matches)
    adjusted.fx = "0,01"
    adjusted.adjustment = "0,00"
    let mismatch = try WeeklyChangeAudit(history: cents, currency: "BRL", reference: adjusted, confirmed: true)
    #expect(!mismatch.matches)
    #expect(mismatch.rows.last?.delta == 0)
}

@Test func weeklyAuditRejectsUnverifiedScopeOrRate() throws {
    let history = try auditHistory()
    #expect(throws: WeeklyChangeAudit.Problem.confirmation) {
        try WeeklyChangeAudit(history: history, currency: "BRL", reference: brlAudit, confirmed: false)
    }
    let fields: [WritableKeyPath<WeeklyChangeAudit.Reference, String>] = [\.start, \.end, \.currency]
    for field in fields {
        var input = brlAudit
        input[keyPath: field] = field == \WeeklyChangeAudit.Reference.currency ? "USD" : "2026-06-29"
        #expect(throws: WeeklyChangeAudit.Problem.scope) {
            try WeeklyChangeAudit(history: history, currency: "BRL", reference: input, confirmed: true)
        }
    }
    let missing = try auditHistory(end: nil)
    #expect(throws: WeeklyChangeAudit.Problem.unavailable) {
        try WeeklyChangeAudit(history: missing, currency: "BRL", reference: brlAudit, confirmed: true)
    }
}

@Test func weeklyAuditRejectsMalformedAmounts() throws {
    let history = try auditHistory()
    for value in ["", "BRL 100,00", "100.00", "100", "100,0", "100,000", "1.000,00", "70368744177664,00"] {
        var input = brlAudit
        input.balance = value
        #expect(throws: WeeklyChangeAudit.Problem.format) {
            try WeeklyChangeAudit(history: history, currency: "BRL", reference: input, confirmed: true)
        }
    }
}

private func auditFlows(inflow: String = "150.00", spending: String = "50.00") -> String {
    """
    [
      {"id":"deposit","sourceId":"a","date":"2026-07-01","currency":"BRL","kind":"inflow","amount":"\(inflow)","version":"d","referenceVersion":"r1"},
      {"id":"expense","sourceId":"a","date":"2026-07-31","currency":"BRL","kind":"spending","amount":"\(spending)","version":"e","referenceVersion":"r2"}
    ]
    """
}

@Test func weeklyAuditRejectsOffsettingFlowDifferences() throws {
    let history = try auditHistory(flows: auditFlows())
    var input = brlAudit
    input.inflow = "150,00"
    input.earnings = "0,00"
    input.spending = "50,00"
    let exact = try WeeklyChangeAudit(history: history, currency: "BRL", reference: input, confirmed: true)
    #expect(exact.matches)
    #expect(exact.rows.count == 6)
    input.inflow = "160,00"
    input.spending = "60,00"
    let mismatch = try WeeklyChangeAudit(history: history, currency: "BRL", reference: input, confirmed: true)
    #expect(!mismatch.matches)
    #expect(mismatch.rows.map(\.delta) == [-10, 0, -10, 0, 0, 0])
    input.spending = "-60,00"
    #expect(throws: WeeklyChangeAudit.Problem.format) {
        try WeeklyChangeAudit(history: history, currency: "BRL", reference: input, confirmed: true)
    }
}

@Test func weeklyAuditUsesDetailedUSDRounding() throws {
    let history = try auditHistory(flows: auditFlows(inflow: "150.10", spending: "50.10"))
    let input = WeeklyChangeAudit.Reference(start: brlAudit.start, end: brlAudit.end, currency: "USD",
        inflow: "28,87", earnings: "0,00", spending: "9,63", fx: "-6,15", adjustment: "-0,01", change: "13,08")
    let report = try WeeklyChangeAudit(history: history, currency: "USD", reference: input, confirmed: true)
    #expect(report.matches)
    #expect(history.change(currency: "USD")?.adjustment == 0)
}

@Test func weeklyAuditNeverFallsBackToAggregateWhenDetailsFail() throws {
    let invalid = try auditHistory(flows: auditFlows(spending: "49.99"))
    #expect(throws: WeeklyChangeAudit.Problem.unavailable) {
        try WeeklyChangeAudit(history: invalid, currency: "BRL", reference: brlAudit, confirmed: true)
    }
    let history = try auditHistory(flows: auditFlows())
    #expect(throws: WeeklyChangeAudit.Problem.format) {
        try WeeklyChangeAudit(history: history, currency: "BRL", reference: brlAudit, confirmed: true)
    }
}

@Test func weeklyAuditSeparatesConversionFromOpeningFX() throws {
    let flows = """
    [{"id":"exchange1","sourceId":"a","destinationId":"b","date":"2026-07-20","currency":"BRL",
      "kind":"exchange","amount":"530.00","destinationAmount":"100.00","version":"d","referenceVersion":"r1"}]
    """
    let history = try auditHistory(flows: flows, finalBRL: "270", finalUSD: "200")
    var input = WeeklyChangeAudit.Reference(start: brlAudit.start, end: brlAudit.end, currency: "BRL",
        inflow: "0,00", earnings: "0,00", spending: "0,00", exchange: "-10,00", fx: "20,00",
        adjustment: "0,00", change: "10,00")
    let exact = try WeeklyChangeAudit(history: history, currency: "BRL", reference: input, confirmed: true)
    #expect(exact.matches)
    #expect(exact.rows.count == 7)
    input.exchange = "0,00"
    input.fx = "10,00"
    let mismatch = try WeeklyChangeAudit(history: history, currency: "BRL", reference: input, confirmed: true)
    #expect(!mismatch.matches)
    #expect(mismatch.rows.map(\.delta) == [0, 0, 0, -10, 10, 0, 0])
    input.exchange = ""
    #expect(throws: WeeklyChangeAudit.Problem.format) {
        try WeeklyChangeAudit(history: history, currency: "BRL", reference: input, confirmed: true)
    }
}
