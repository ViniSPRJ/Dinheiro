import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private func readGoal(current: String, percentage: Int, deadline: String) throws -> GoalDTO.Goal {
    let data = #"{"status":"success","data":{"goals":[{"id":"g","name":"Reserva","targetAmount":100,"currentAmount":\#(current),"percentComplete":\#(percentage)\#(deadline)}]}}"#
    let response = try JSONDecoder().decode(Envelope<GoalDTO>.self, from: Data(data.utf8))
    return try #require(response.data.goals.first)
}

@Test func partialGoalPreservesCivilDeadline() throws {
    let goal = try readGoal(current: "25", percentage: 25, deadline: #","targetDate":"2028-02-29T00:00:00.000Z""#)
    #expect(goal.deadline == "29/02/2028")
    #expect(goal.percentComplete == 25)
    #expect(!goal.surpassed)
}

@Test func surpassedGoalRetainsAmountBeyondProgressCap() throws {
    let goal = try readGoal(current: "100.05", percentage: 100, deadline: #","targetDate":"2027-01-01""#)
    #expect(goal.currentAmount.value == Decimal(10005) / 100)
    #expect(goal.percentComplete == 100)
    #expect(goal.surpassed)
}

@Test(arguments: ["", #","targetDate":null"#])
func goalRequiresDeadline(_ deadline: String) {
    #expect(throws: DecodingError.self) {
        try readGoal(current: "5", percentage: 5, deadline: deadline)
    }
}

@Test func emptyGoals() throws {
    let list = try JSONDecoder().decode(GoalDTO.self, from: Data(#"{"goals":[]}"#.utf8))
    #expect(list.goals.isEmpty)
}

// MARK: - Moeda de origem

/// Lista sintética com uma meta; `extra` insere campos após percentComplete.
private func goalJSON(extra: String = "", date: String = "2027-06-30", current: String = "10", percent: String = "10") -> Data {
    Data(#"{"goals":[{"id":"g","name":"Viagem","targetAmount":100,"currentAmount":\#(current),"targetDate":"\#(date)","percentComplete":\#(percent)\#(extra)}]}"#.utf8)
}

private func decodeFirstGoal(_ data: Data) throws -> GoalDTO.Goal {
    try #require(try JSONDecoder().decode(GoalDTO.self, from: data).goals.first)
}

@Test(arguments: ["BRL", "USD"])
func explicitSupportedCurrencyIsDecoded(_ code: String) throws {
    let goal = try decodeFirstGoal(goalJSON(extra: #","currency":"\#(code)""#))
    #expect(goal.currency?.rawValue == code)
}

@Test func missingCurrencyKeyIsLegacyNil() throws {
    #expect(try decodeFirstGoal(goalJSON()).currency == nil)
}

@Test(arguments: [#","currency":null"#, #","currency":"EUR""#, #","currency":"brl""#, ",\"currency\":\"\"", #","currency":1"#])
func unknownOrMalformedCurrencyIsNilWithoutBreakingGoal(_ extra: String) throws {
    let goal = try decodeFirstGoal(goalJSON(extra: extra))
    #expect(goal.currency == nil)
    #expect(goal.name == "Viagem")
    #expect(goal.targetAmount.value == 100)
}

@Test func oneUnknownCurrencyDoesNotDropTheWholeList() throws {
    let json = #"{"goals":[{"id":"a","name":"A","targetAmount":10,"currentAmount":1,"targetDate":"2027-01-01","percentComplete":10,"currency":"EUR"},{"id":"b","name":"B","targetAmount":20,"currentAmount":2,"targetDate":"2027-01-01","percentComplete":10},{"id":"c","name":"C","targetAmount":30,"currentAmount":3,"targetDate":"2027-01-01","percentComplete":10,"currency":"USD"}]}"#
    let list = try JSONDecoder().decode(GoalDTO.self, from: Data(json.utf8))
    #expect(list.goals.map(\.id) == ["a", "b", "c"])
    #expect(list.goals.map(\.currency) == [nil, nil, GoalDTO.Goal.Currency.usd])
}

// MARK: - Estado do prazo

@Test func deadlineStatesRelativeToInjectedReferenceDay() throws {
    let reference = try #require(CivilDay(year: 2026, month: 6, day: 15))
    let cases: [(date: String, expected: GoalDTO.Goal.DeadlineState)] = [
        ("2026-06-14", .overdue),
        ("2026-06-15", .dueToday),
        ("2026-06-16", .upcoming),
    ]
    for (date, expected) in cases {
        let goal = try decodeFirstGoal(goalJSON(date: date, current: "10"))
        #expect(goal.deadlineState(on: reference) == expected, "prazo \(date)")
    }
}

@Test(arguments: ["2027-02-29", "2026-02-30T00:00:00.000Z", "2026-6-15", "2026-06-15T12:00:00Z", ""])
func malformedOrImpossibleDeadlineIsInvalid(_ date: String) throws {
    let reference = try #require(CivilDay(year: 2026, month: 6, day: 15))
    let goal = try decodeFirstGoal(goalJSON(date: date, current: "10"))
    #expect(goal.deadlineState(on: reference) == .invalidDate)
}

@Test func leapDayDeadlineComparesCivilDays() throws {
    let leapDay = try #require(CivilDay(year: 2028, month: 2, day: 29))
    let nextDay = try #require(CivilDay(year: 2028, month: 3, day: 1))
    let goal = try decodeFirstGoal(goalJSON(date: "2028-02-29T00:00:00.000Z", current: "10"))
    #expect(goal.deadlineState(on: leapDay) == .dueToday)
    #expect(goal.deadlineState(on: nextDay) == .overdue)
}

@Test func reachedByBalanceWinsOverPastAndFutureDeadlines() throws {
    let reference = try #require(CivilDay(year: 2026, month: 6, day: 15))
    let past = try decodeFirstGoal(goalJSON(date: "2026-01-01", current: "100", percent: "100"))
    let future = try decodeFirstGoal(goalJSON(date: "2027-01-01", current: "100", percent: "100"))
    let surpassed = try decodeFirstGoal(goalJSON(date: "2026-01-01", current: "100.05", percent: "100"))
    #expect(past.deadlineState(on: reference) == .reachedByBalance)
    #expect(future.deadlineState(on: reference) == .reachedByBalance)
    #expect(surpassed.deadlineState(on: reference) == .reachedByBalance)
}

@Test func reachedByBalanceWinsEvenWithInvalidDate() throws {
    let reference = try #require(CivilDay(year: 2026, month: 6, day: 15))
    let goal = try decodeFirstGoal(goalJSON(date: "2027-02-29", current: "100", percent: "100"))
    #expect(goal.deadlineState(on: reference) == .reachedByBalance)
}

@Test func roundedPercentageNeverReachesTheGoal() throws {
    // O servidor arredondaria 99,99 para 100. A situação continua baseada no saldo.
    let beforeDeadline = try #require(CivilDay(year: 2026, month: 6, day: 14))
    let deadline = try #require(CivilDay(year: 2026, month: 6, day: 15))
    let afterDeadline = try #require(CivilDay(year: 2026, month: 6, day: 16))
    let goal = try decodeFirstGoal(goalJSON(date: "2026-06-15", current: "99.99", percent: "100"))
    #expect(goal.deadlineState(on: beforeDeadline) == .upcoming)
    #expect(goal.deadlineState(on: deadline) == .dueToday)
    #expect(goal.deadlineState(on: afterDeadline) == .overdue)
}

@Test func zeroTargetIsNeverReachedByBalance() throws {
    let reference = try #require(CivilDay(year: 2026, month: 6, day: 15))
    let json = #"{"goals":[{"id":"z","name":"Zero","targetAmount":0,"currentAmount":0,"targetDate":"2027-01-01","percentComplete":0}]}"#
    let goal = try #require(try JSONDecoder().decode(GoalDTO.self, from: Data(json.utf8)).goals.first)
    #expect(goal.deadlineState(on: reference) == .upcoming)
}

@Test func calendarInjectionDecidesTheReferenceDay() throws {
    // 2026-06-15 02:30 UTC é 2026-06-14 em São Paulo (UTC-3).
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = try #require(TimeZone(identifier: "UTC"))
    var saoPaulo = Calendar(identifier: .gregorian)
    saoPaulo.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
    let instant = try #require(DateComponents(calendar: utc, timeZone: utc.timeZone, year: 2026, month: 6, day: 15, hour: 2, minute: 30).date)

    let goal = try decodeFirstGoal(goalJSON(date: "2026-06-14", current: "10"))
    let localDay = try #require(CivilDay(date: instant, calendar: saoPaulo))
    let utcDay = try #require(CivilDay(date: instant, calendar: utc))
    #expect(localDay == CivilDay(year: 2026, month: 6, day: 14))
    #expect(goal.deadlineState(on: localDay) == .dueToday)
    #expect(goal.deadlineState(on: utcDay) == .overdue)
}

@Test func impossibleCivilDayIsRejected() {
    let impossible = [(2026, 2, 29), (2026, 13, 1), (2026, 0, 1), (2026, 4, 31)]
    for (year, month, day) in impossible {
        #expect(CivilDay(year: year, month: month, day: day) == nil, "\(year)-\(month)-\(day)")
    }
}

@Test func civilDayFromServerTextKeepsCivilComponents() throws {
    let day = try #require(CivilDay(serverDate: "2028-02-29T00:00:00.000Z"))
    #expect(day == CivilDay(year: 2028, month: 2, day: 29))
    #expect(CivilDay(serverDate: "2028-02-29T03:00:00.000Z") == nil)
}
