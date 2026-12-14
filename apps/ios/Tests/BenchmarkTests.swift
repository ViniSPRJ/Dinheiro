import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

@Test func benchmarkUnavailableOrMissingIndex() throws {
    let empty = Data(#"{"available":false,"message":"Histórico insuficiente"}"#.utf8)
    guard case .unavailable = try JSONDecoder().decode(BenchmarkDTO.self, from: empty) else {
        Issue.record("Histórico insuficiente não tem retorno zero")
        return
    }
    let data = Data(#"{"available":true,"periodDays":90,"portfolio":{"cumulativeReturnPercent":12.4},"benchmarks":[]}"#.utf8)
    guard case .available(let days, _, let indices) = try JSONDecoder().decode(BenchmarkDTO.self, from: data) else {
        Issue.record("Falta a carteira")
        return
    }
    #expect(days == 90)
    #expect(indices.isEmpty)
}

@Test func benchmarkRequiresMatchingObservedPeriodsAndCurrency() throws {
    let data = Data("""
    {"available":true,"periodDays":90,"portfolio":{"cumulativeReturnPercent":12.4},"benchmarks":[
        {"name":"CDI","cumulativeReturnPercent":10.2,"dataPoints":63},
        {"name":"IBOV","cumulativeReturnPercent":0,"dataPoints":0}]}
    """.utf8)
    guard case .available(_, let portfolio, let indices) = try JSONDecoder().decode(BenchmarkDTO.self, from: data) else {
        Issue.record("Falta a carteira")
        return
    }
    #expect(indices[1].observedPercent == nil)
    let basis = BenchmarkDTO.Basis(start: "2026-01-01", end: "2026-04-01", currency: "BRL")
    let shorter = BenchmarkDTO.Basis(start: "2026-01-02", end: "2026-04-01", currency: "BRL")
    let usd = BenchmarkDTO.Basis(start: basis.start, end: basis.end, currency: "USD")
    func difference(_ other: BenchmarkDTO.Basis?, _ i: Int = 0) -> Decimal? {
        BenchmarkDTO.differenceInPoints(portfolio: portfolio, index: indices[i], portfolioBasis: basis, indexBasis: other)
    }
    #expect(difference(nil) == nil)
    #expect(difference(shorter) == nil)
    #expect(difference(usd) == nil)
    #expect(difference(basis, 1) == nil)
    #expect(difference(basis) == Decimal(22) / 10)
}
