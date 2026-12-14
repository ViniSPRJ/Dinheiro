import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

@Test func decodesFixedIncomeWithoutTicker() throws {
    let payload = #"{"investments":[{"id":"a","name":"CDB Banco","ticker":null,"accountId":"c1","totalInvested":"13.50"}],"totalInvested":13.50}"#
    let dto = try JSONDecoder().decode(PortfolioDTO.self, from: Data(payload.utf8))
    let position = try #require(dto.investments.first)
    #expect(position.id == "a")
    #expect(position.name == "CDB Banco")
    #expect(position.ticker == nil)
    #expect(position.accountId == "c1")
    #expect(position.totalInvested.value == Decimal(1350) / 100)
    #expect(dto.cost(in: DisplayFX(code: "BRL", rate: 5)) == nil)
    // Valor aplicado formatado como dinheiro em pt-BR, não rotulado como cotação.
    #expect(position.totalInvested.formatted("BRL") == "R$\u{a0}13,50")
}

@Test func decodesTextualDecimalWithHighPrecision() throws {
    let payload = #"{"investments":[{"id":"a","name":"A","totalInvested":"12345678901234567890.12","acquisitionCurrency":"BRL"}],"totalInvested":80000000000000}"#
    let dto = try JSONDecoder().decode(PortfolioDTO.self, from: Data(payload.utf8))
    #expect(dto.cost(in: DisplayFX(code: "BRL", rate: nil)) == Decimal(string: "12345678901234567890.12", locale: Locale(identifier: "en_US_POSIX")))
}

@Test func decodesEmptyInvestmentsList() throws {
    let payload = #"{"investments":[],"totalInvested":"0"}"#
    let dto = try JSONDecoder().decode(PortfolioDTO.self, from: Data(payload.utf8))
    #expect(dto.investments.isEmpty)
    #expect(dto.cost(in: DisplayFX(code: "USD", rate: nil)) == 0)
}

@Test func missingPositionCostFailsDecoding() {
    let payload = #"{"investments":[{"id":"a","name":"Ativo","ticker":null}]}"#
    #expect(throws: (any Error).self) {
        try JSONDecoder().decode(PortfolioDTO.self, from: Data(payload.utf8))
    }
}
