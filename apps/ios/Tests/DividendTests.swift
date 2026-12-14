import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

@Test func emptyDividendSummaryHasNoCurrency() throws {
    let data = Data(#"{"totalReceived":0,"byType":{},"byInvestment":[]}"#.utf8)
    let dto = try JSONDecoder().decode(DividendDTO.self, from: data)
    #expect(dto.byInvestment.isEmpty)
    #expect(dto.totalsByCurrency(confirmedPayments: [:]) == [:])
}

@Test func dividendTotalsRequireConfirmedPaymentCurrencies() throws {
    let data = Data("""
    {"totalReceived":11.125,"byType":{"DIVIDEND":11.125},"byInvestment":[
      {"investmentId":"a","name":"Ativo A","ticker":"AAA","totalReceived":0.125},
      {"investmentId":"b","name":"Ativo B","ticker":null,"totalReceived":10.25},
      {"investmentId":"c","name":"Ativo C","totalReceived":0.75}]}
    """.utf8)
    let dto = try JSONDecoder().decode(DividendDTO.self, from: data)
    #expect(dto.byInvestment.count == 3)
    #expect(dto.byInvestment[1].ticker == nil)
    #expect(dto.totalsByCurrency(confirmedPayments: [:]) == nil)
    #expect(dto.totalsByCurrency(confirmedPayments: ["a": "USD", "b": "BRL"]) == nil)
    let totals = try #require(dto.totalsByCurrency(confirmedPayments: ["a": "USD", "b": "BRL", "c": "BRL"]))
    #expect(totals == ["USD": Decimal(125) / 1000, "BRL": 11])
}
