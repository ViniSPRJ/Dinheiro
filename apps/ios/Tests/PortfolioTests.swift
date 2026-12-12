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
    #expect(dto.totalInvested.value == Decimal(1350) / 100)
    // Valor aplicado formatado como dinheiro em pt-BR, não rotulado como cotação.
    #expect(position.totalInvested.formatted("BRL") == "R$\u{a0}13,50")
}

@Test func decodesTextualDecimalWithHighPrecision() throws {
    let payload = #"{"investments":[],"totalInvested":"12345678901234567890.12"}"#
    let dto = try JSONDecoder().decode(PortfolioDTO.self, from: Data(payload.utf8))
    #expect(dto.investments.isEmpty)
    #expect(dto.totalInvested.value == Decimal(string: "12345678901234567890.12", locale: Locale(identifier: "en_US_POSIX")))
}

@Test func decodesEmptyInvestmentsList() throws {
    let payload = #"{"investments":[],"totalInvested":"0"}"#
    let dto = try JSONDecoder().decode(PortfolioDTO.self, from: Data(payload.utf8))
    #expect(dto.investments.isEmpty)
    #expect(dto.totalInvested.value == 0)
}

@Test func missingTotalInvestedFailsDecoding() {
    let payload = #"{"investments":[{"id":"a","name":"Ativo","ticker":null,"totalInvested":"13.50"}]}"#
    #expect(throws: (any Error).self) {
        try JSONDecoder().decode(PortfolioDTO.self, from: Data(payload.utf8))
    }
}
