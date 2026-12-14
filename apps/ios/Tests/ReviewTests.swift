import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

/// 2026-01-02T12:00:00Z em segundos desde 1970.
private let asOfEpoch: TimeInterval = 1_767_355_200

private func decode(_ json: String) throws -> ReviewDTO {
    try JSONDecoder().decode(ReviewDTO.self, from: Data(json.utf8))
}

private func label(_ state: ReviewDTO.State) -> String {
    switch state {
    case .disabled: return "disabled"
    case .noRun: return "noRun"
    case .pending: return "pending"
    case .running: return "running"
    case .failed: return "failed"
    case .unavailable: return "unavailable"
    case .complete: return "complete"
    case .incomplete: return "incomplete"
    }
}

private func report(state: String, valuation: String, asOf: String = "2026-01-02T12:00:00.000Z") -> String {
    #"{"enabled":true,"result":{"state":"\#(state)","report":{"asOf":"\#(asOf)","valuation":\#(valuation)}}}"#
}

private let validIncomplete = #"{"status":"incomplete","currency":"BRL","knownSubtotal":"15.00","missingCount":1}"#

// MARK: - Estados do resultado

@Test func disabledHidesBlockEvenWhenResultExists() throws {
    let dto = try decode(#"{"enabled":false,"result":{"state":"complete","report":null}}"#)
    #expect(label(dto.state) == "disabled")
}

@Test func disabledWithNullResultIsDisabled() throws {
    let dto = try decode(#"{"enabled":false,"result":null}"#)
    #expect(label(dto.state) == "disabled")
}

@Test func enabledWithoutRunIsNoRunAndDoesNotExecute() throws {
    let dto = try decode(#"{"enabled":true,"result":null}"#)
    #expect(label(dto.state) == "noRun")
}

@Test(arguments: [
    ("pending", "pending"),
    ("running", "running"),
    ("failed", "failed"),
])
func runStatesMapWithoutReport(_ pair: (String, String)) throws {
    let dto = try decode(#"{"enabled":true,"result":{"state":"\#(pair.0)","report":null}}"#)
    #expect(label(dto.state) == pair.1)
}

@Test func pendingIgnoresGarbageReport() throws {
    let dto = try decode(#"{"enabled":true,"result":{"state":"pending","report":{"lixo":[1,2,3]}}}"#)
    #expect(label(dto.state) == "pending")
}

// MARK: - Completo e incompleto

@Test func completeMapsAsOfCurrencyAndTotal() throws {
    let dto = try decode(report(state: "complete", valuation:
        #"{"status":"complete","currency":"BRL","total":"1000.00","maxWeight":"40.00","allocation":[{"kind":"STOCK","pct":"60.00"}]}"#))
    guard case let .complete(asOf, currency, total) = dto.state else {
        Issue.record("esperado complete, veio \(label(dto.state))")
        return
    }
    #expect(asOf.timeIntervalSince1970 == asOfEpoch)
    #expect(currency == "BRL")
    #expect(total.value == Decimal(1000))
}

@Test func incompleteFromExampleMapsSubtotalAndMissingCount() throws {
    let dto = try decode(report(state: "complete", valuation: validIncomplete))
    guard case let .incomplete(asOf, currency, subtotal, missing) = dto.state else {
        Issue.record("esperado incomplete, veio \(label(dto.state))")
        return
    }
    #expect(asOf.timeIntervalSince1970 == asOfEpoch)
    #expect(currency == "BRL")
    #expect(subtotal.value == Decimal(15))
    #expect(missing == 1)
}

@Test func incompleteWithTwoMissingExposesOnlySubtotalAndCount() throws {
    // Campos de total, peso e proposta presentes no JSON não podem vazar para o estado.
    let dto = try decode(report(state: "complete", valuation:
        #"{"status":"incomplete","currency":"BRL","knownSubtotal":"120.00","missingCount":2,"total":"999.99","maxWeight":"80.00","proposal":{"status":"draft","kind":"review_concentration"}}"#))
    guard case let .incomplete(_, _, subtotal, missing) = dto.state else {
        Issue.record("esperado incomplete, veio \(label(dto.state))")
        return
    }
    #expect(subtotal.value == Decimal(120))
    #expect(missing == 2)

    // O caso incompleto tem exatamente quatro campos: sem total, peso ou proposta.
    guard let payload = Mirror(reflecting: dto.state).children.first?.value else {
        Issue.record("caso incompleto sem payload")
        return
    }
    let fields = Mirror(reflecting: payload).children.compactMap(\.label)
    #expect(fields == ["asOf", "currency", "knownSubtotal", "missingCount"])
}

@Test func incompleteIgnoresInvalidTotalAndOtherForeignFields() throws {
    // Total inválido pertence ao estado completo. Num incompleto ele não é lido.
    let dto = try decode(report(state: "complete", valuation:
        #"{"status":"incomplete","currency":"BRL","knownSubtotal":"120.00","missingCount":2,"total":"12,00","maxWeight":"abc","proposal":7}"#))
    guard case let .incomplete(_, _, subtotal, missing) = dto.state else {
        Issue.record("esperado incomplete, veio \(label(dto.state))")
        return
    }
    #expect(subtotal.value == Decimal(120))
    #expect(missing == 2)
}

@Test func unknownValuationStatusIgnoresAllFields() throws {
    let dto = try decode(report(state: "complete", valuation:
        #"{"status":"partial","currency":"","total":"abc","knownSubtotal":"x","missingCount":-9}"#))
    #expect(label(dto.state) == "unavailable")
}

@Test(arguments: [
    #"{"state":"queued","report":{}}"#,
    #"{"state":"queued","report":"x"}"#,
    #"{"state":"queued","report":{"asOf":"ontem","valuation":{"status":"x"}}}"#,
    #"{"state":7,"report":{}}"#,
    #"{"state":null,"report":{}}"#,
    #"{"report":{}}"#,
])
func unknownRunStateIgnoresReportEntirely(_ result: String) throws {
    let dto = try decode(#"{"enabled":true,"result":\#(result)}"#)
    #expect(label(dto.state) == "unavailable")
}

@Test(arguments: [
    #"{"status":7,"currency":"BRL"}"#,
    #"{"status":null,"currency":"BRL"}"#,
    #"{"currency":"BRL"}"#,
])
func nonTextOrMissingValuationStatusIsUnavailable(_ valuation: String) throws {
    let dto = try decode(report(state: "complete", valuation: valuation))
    #expect(label(dto.state) == "unavailable")
}

@Test func completeRunWithoutReportIsUnavailable() throws {
    let dto = try decode(#"{"enabled":true,"result":{"state":"complete","report":null}}"#)
    #expect(label(dto.state) == "unavailable")
}

// MARK: - Datas

@Test(arguments: [
    ("2026-01-02T12:00:00Z", 1_767_355_200.0),
    ("2026-01-02T12:00:00.000Z", 1_767_355_200.0),
    ("2024-02-29T23:59:59Z", 1_709_251_199.0),
])
func acceptsBackendUtcWithAndWithoutMilliseconds(_ pair: (String, Double)) throws {
    let dto = try decode(report(state: "complete", valuation: validIncomplete, asOf: pair.0))
    guard case let .incomplete(asOf, _, _, _) = dto.state else {
        Issue.record("esperado incomplete para \(pair.0)")
        return
    }
    #expect(asOf.timeIntervalSince1970 == pair.1)
}

@Test func keepsMillisecondsAndSecondsExactly() throws {
    let dto = try decode(report(state: "complete", valuation: validIncomplete, asOf: "2026-01-02T12:00:00.123Z"))
    guard case let .incomplete(asOf, _, _, _) = dto.state else {
        Issue.record("esperado incomplete")
        return
    }
    #expect(abs(asOf.timeIntervalSince1970 - (asOfEpoch + 0.123)) < 0.0005)
}

@Test(arguments: [
    "ontem",
    "2026-01-02",
    "2026-01-02 12:00:00Z",
    "2026-01-02T12:00:00",
    "2026-01-02T12:00:00+00:00",
    "2026-01-02T12:00:00Zlixo",
    "2026-01-02T12:00:00.12Z",
    "2026-01-02T12:00:00.1234Z",
    "2026-01-02T24:00:00Z",
    "2026-01-02T12:60:00Z",
    "2026-01-02T12:00:60Z",
    "2026-13-40T12:00:00Z",
    "2026-02-30T12:00:00Z",
    "2025-02-29T12:00:00Z",
    "2026-00-10T12:00:00Z",
])
func rejectsInvalidAsOfInCompleteAndIncomplete(_ text: String) {
    let incomplete = report(state: "complete", valuation: validIncomplete, asOf: text)
    let complete = report(state: "complete", valuation:
        #"{"status":"complete","currency":"BRL","total":"1000.00"}"#, asOf: text)
    #expect(throws: DecodingError.self) { try decode(incomplete) }
    #expect(throws: DecodingError.self) { try decode(complete) }
}

@Test func rejectsCompleteReportWithoutAsOf() {
    let json = #"{"enabled":true,"result":{"state":"complete","report":{"valuation":{"status":"incomplete","currency":"BRL","knownSubtotal":"15.00","missingCount":1}}}}"#
    #expect(throws: DecodingError.self) { try decode(json) }
}

// MARK: - Rejeições

@Test(arguments: ["", "   "])
func rejectsEmptyCurrencyInCompleteAndIncomplete(_ currency: String) {
    let complete = report(state: "complete", valuation:
        #"{"status":"complete","currency":"\#(currency)","total":"1000.00"}"#)
    let incomplete = report(state: "complete", valuation:
        #"{"status":"incomplete","currency":"\#(currency)","knownSubtotal":"15.00","missingCount":1}"#)
    #expect(throws: DecodingError.self) { try decode(complete) }
    #expect(throws: DecodingError.self) { try decode(incomplete) }
}

@Test func rejectsMissingCurrency() {
    let json = report(state: "complete", valuation:
        #"{"status":"complete","total":"1000.00"}"#)
    #expect(throws: DecodingError.self) { try decode(json) }
}

@Test(arguments: [-1, -2])
func rejectsNegativeMissingCount(_ count: Int) {
    let json = report(state: "complete", valuation:
        #"{"status":"incomplete","currency":"BRL","knownSubtotal":"15.00","missingCount":\#(count)}"#)
    #expect(throws: DecodingError.self) { try decode(json) }
}

@Test func rejectsMissingSubtotalOrCountInIncomplete() {
    let noSubtotal = report(state: "complete", valuation:
        #"{"status":"incomplete","currency":"BRL","missingCount":1}"#)
    let noCount = report(state: "complete", valuation:
        #"{"status":"incomplete","currency":"BRL","knownSubtotal":"15.00"}"#)
    #expect(throws: DecodingError.self) { try decode(noSubtotal) }
    #expect(throws: DecodingError.self) { try decode(noCount) }
}

@Test func rejectsInvalidSubtotalInIncomplete() {
    let json = report(state: "complete", valuation:
        #"{"status":"incomplete","currency":"BRL","knownSubtotal":"12,00","missingCount":1}"#)
    #expect(throws: DecodingError.self) { try decode(json) }
}

@Test func rejectsMissingTotalInComplete() {
    let json = report(state: "complete", valuation:
        #"{"status":"complete","currency":"BRL"}"#)
    #expect(throws: DecodingError.self) { try decode(json) }
}

@Test func rejectsInvalidTotalInComplete() {
    let json = report(state: "complete", valuation:
        #"{"status":"complete","currency":"BRL","total":"12,00"}"#)
    #expect(throws: DecodingError.self) { try decode(json) }
}

@Test func unknownValuationDoesNotRequireTimestamp() throws {
    let dto = try decode(#"{"enabled":true,"result":{"state":"complete","report":{"valuation":{"status":"partial"}}}}"#)
    guard case .unavailable = dto.state else {
        Issue.record("Avaliação desconhecida deveria ficar indisponível")
        return
    }
}
