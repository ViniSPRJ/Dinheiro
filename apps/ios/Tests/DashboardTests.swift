import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

@Test func decodesSummaryWithNegativeAndZeroBalances() throws {
    let payload = #"{"summary":{"netWorth":100,"balance":-40.5,"expenses":10,"income":0},"period":{"start":"2026-01-01T00:00:00.000Z","end":"2026-01-14T00:00:00.000Z"}}"#
    let dto = try JSONDecoder().decode(DashboardDTO.self, from: Data(payload.utf8))
    #expect(dto.summary.netWorth.value == 100)
    #expect(dto.summary.balance.value == Decimal(-405) / 10)
    #expect(dto.summary.expenses.value == 10)
    #expect(dto.summary.income.value == 0)
    #expect(dto.period.start == "2026-01-01T00:00:00.000Z")
    #expect(dto.period.end == "2026-01-14T00:00:00.000Z")
    #expect(dto.summary.balance.formatted("BRL").contains("-"))
}

@Test func rejectsSummaryMissingRequiredMoneyField() throws {
    let payload = #"{"summary":{"netWorth":100,"balance":40,"expenses":10},"period":{"start":"2026-01-01T00:00:00.000Z","end":"2026-01-14T00:00:00.000Z"}}"#
    #expect(throws: (any Error).self) {
        try JSONDecoder().decode(DashboardDTO.self, from: Data(payload.utf8))
    }
}

@Test func sortsCashFlowAndKeepsSixMostRecentMonths() throws {
    let payload = #"{"cashFlow":[{"month":"2026-03","income":3,"expenses":1},{"month":"2026-07","income":7,"expenses":2},{"month":"2026-01","income":1,"expenses":0},{"month":"2026-02","income":2,"expenses":1},{"month":"2026-06","income":6,"expenses":2},{"month":"2026-04","income":4,"expenses":1},{"month":"2026-05","income":5,"expenses":2}]}"#
    let dto = try JSONDecoder().decode(CashFlowDTO.self, from: Data(payload.utf8))
    #expect(dto.cashFlow.map(\.month) == ["2026-02", "2026-03", "2026-04", "2026-05", "2026-06", "2026-07"])
    #expect(dto.cashFlow.allSatisfy { $0.id == $0.month })
    #expect(dto.cashFlow[1].income.value == 3)
    #expect(dto.cashFlow[1].expenses.value == 1)
}

@Test func keepsGapWithoutFillingWithZero() throws {
    let payload = #"{"cashFlow":[{"month":"2026-01","income":1,"expenses":0},{"month":"2026-03","income":3,"expenses":1}]}"#
    let dto = try JSONDecoder().decode(CashFlowDTO.self, from: Data(payload.utf8))
    #expect(dto.cashFlow.map(\.month) == ["2026-01", "2026-03"])
    #expect(dto.cashFlow.count == 2)
}

@Test func rejectsDuplicateMonthInCashFlow() throws {
    let payload = #"{"cashFlow":[{"month":"2026-01","income":1,"expenses":0},{"month":"2026-01","income":5,"expenses":1}]}"#
    #expect(throws: (any Error).self) {
        try JSONDecoder().decode(CashFlowDTO.self, from: Data(payload.utf8))
    }
}

@Test func rejectsInvalidMonthInCashFlow() throws {
    let payload = #"{"cashFlow":[{"month":"2026-13","income":1,"expenses":0}]}"#
    #expect(throws: (any Error).self) {
        try JSONDecoder().decode(CashFlowDTO.self, from: Data(payload.utf8))
    }
}

@Test(arguments: ["ontem", "2026-02-30T10:00:00Z", "2026-01-01T00:00:00Zlixo", "2027-01-01T00:00:00Z"])
func rejectsInvalidOrReversedPeriod(_ start: String) {
    let json = #"{"start":"\#(start)","end":"2026-03-01T00:00:00Z"}"#
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(DashboardDTO.Period.self, from: Data(json.utf8))
    }
}
