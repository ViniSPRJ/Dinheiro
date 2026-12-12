import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

@Test func taxSummaryKeepsReportedZeroSeparateFromExemption() throws {
    let data = Data("""
    {"totalGain":2.5,"totalTaxDue":0,"monthly":[
      {"month":"2026-03","assetClass":"ACOES","totalSaleValue":15,"totalGain":2.5,"taxDue":0,"exempt":true},
      {"month":"2026-02","assetClass":"FII","totalSaleValue":10,"totalGain":0,"taxDue":0}],
      "events":[{"taxDue":"250.15"}]}
    """.utf8)
    let dto = try JSONDecoder().decode(TaxDTO.self, from: data)
    #expect(dto.totalTaxDue.value == 0)
    #expect(dto.totalGain.value == Decimal(25) / 10)
    #expect(dto.monthly[0].exempt == true)
    #expect(dto.monthly[1].exempt == nil)
    #expect(dto.monthly[1].month == "2026-02")
}

@Test func taxEmptyAndInvalidResponsesAreDistinct() throws {
    let empty = Data(#"{"monthly":[],"totalTaxDue":0,"totalGain":0}"#.utf8)
    #expect(try JSONDecoder().decode(TaxDTO.self, from: empty).monthly.isEmpty)
    for json in [
        #"{"status":"error"}"#,
        #"{"monthly":[],"totalGain":0}"#,
        #"{"monthly":[{"month":"2026-13","assetClass":"FII","totalSaleValue":0,"totalGain":0,"taxDue":0}],"totalGain":0,"totalTaxDue":0}"#
    ] {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(TaxDTO.self, from: Data(json.utf8))
        }
    }
}
