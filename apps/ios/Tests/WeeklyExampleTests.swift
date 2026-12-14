import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

struct WeeklyExampleTests {
    @Test func restoresSelectedPeriodAndCurrency() throws {
        for fortnight in [false, true] {
            for currency in ["BRL", "USD"] {
                var demo = WeeklyExample(fortnight: fortnight, currency: currency)
                let original = try #require(demo.breakdown)
                #expect(demo.coverage == "3/3")
                #expect(demo.end.usd == demo.brokerageUSD)
                #expect(demo.start.usd == demo.brokerageUSD)
                #expect(demo.start.brl == demo.openingAccountBRL + demo.knownBrokerageBRL)
                #expect(demo.end.brl == demo.closingAccountBRL + demo.knownBrokerageBRL)
                #expect(original.change.change == original.inflow - original.spending + original.earnings + original.change.fx + original.adjustment)
                for issue in [WeeklyExample.Issue.missingRate, .missingPrices] {
                    demo.issue = issue
                    #expect(demo.coverage == "2/3")
                    #expect(demo.breakdown == nil)
                    #expect(demo.end.brl == 900)
                    #expect(demo.end.usd == 100)
                    #expect(demo.sources.first?.reason == nil)
                    demo.issue = .none
                    let restored = try #require(demo.breakdown)
                    #expect(restored.change == original.change)
                    #expect(restored.adjustment == original.adjustment)
                    #expect(restored.inflow == original.inflow)
                }
            }
        }
    }

    @Test func partialBrokerageKeepsOnlyKnownAmounts() {
        let demo = WeeklyExample(issue: .missingPrices)
        #expect(demo.missingPositions.count == 2)
        #expect(demo.knownBrokerageBRL == 120)
        #expect(demo.breakdown == nil)
    }

    @Test func matchesWeeklyAndFortnightlySources() throws {
        let week = try #require(WeeklyExample().breakdown)
        #expect(week.change.before == 1300)
        #expect(week.change.after == 1420)
        #expect(week.change.fx == 20)
        let two = try #require(WeeklyExample(fortnight: true).breakdown)
        #expect(two.change.before == 1250)
        #expect(two.change.change == 170)
        #expect(two.inflow == 190)
    }
}
