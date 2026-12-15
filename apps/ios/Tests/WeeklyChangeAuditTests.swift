import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private func auditHistory(start: String? = "5.00", end: String? = "5.20",
                          cents: Bool = false) throws -> WeeklyHistory {
    func close(_ date: String, _ brl: String, _ rate: String?) -> String {
        let usd = cents ? "0.01" : "100"
        let quote = rate.map { #""rate":"\#($0)","rateDate":"\#(date)","rateVersion":"q","# } ?? ""
        return """
        {"date":"\(date)","version":"v","referenceVersion":"r",\(quote)"brl":"\(brl)","usd":"\(usd)",
         "sources":[
          {"id":"a","kind":"asset","currency":"BRL","amount":"\(brl)","version":"a","asOf":"\(date)","validThrough":"\(date)"},
          {"id":"b","kind":"asset","currency":"USD","amount":"\(usd)","version":"b","asOf":"\(date)","validThrough":"\(date)"}
         ]}
        """
    }
    let before = close("2026-06-30", cents ? "0" : "800", start)
    let after = close("2026-07-31", cents ? "0" : "900", end)
    let json = #"{"before":\#(before),"after":\#(after)}"#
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
