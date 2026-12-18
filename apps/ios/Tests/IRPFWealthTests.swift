import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

@Suite("Patrimônio do IRPF fictício")
struct IRPFWealthTests {
    private func reviewed() throws -> IRPFPreview {
        var preview = try IRPFPreview()
        try preview.decide(index: 0, as: .linked(candidateID: "pos-horizonte"))
        try preview.decide(index: 1, as: .declaredNew)
        try preview.decide(index: 2, as: .declaredNew)
        try preview.setValuation(index: 1, enabled: true)
        preview.debtsCovered = true
        return preview
    }

    @Test func existingPositionIsCountedOnceBeforeAndAfterLinking() throws {
        var preview = try IRPFPreview()
        let initial = try IRPFWealth(preview: preview)
        #expect(initial.rows.map(\.cents) == [300_000, nil, nil])
        #expect(initial.rows.allSatisfy { $0.issue != nil })
        #expect(initial.rows.first?.id == "pos-horizonte")
        #expect(initial.subtotalCents == 300_000)
        #expect(initial.totalCents == nil)
        #expect(throws: IRPFMatching.Problem.candidate) {
            try preview.decide(index: 0, as: .linked(candidateID: "outra-posicao"))
        }
        try preview.decide(index: 0, as: .linked(candidateID: "pos-horizonte"))
        try preview.decide(index: 1, as: .declaredNew)
        try preview.decide(index: 2, as: .declaredNew)
        let unpriced = try IRPFWealth(preview: preview)
        #expect(unpriced.rows.map(\.cents) == [300_000, nil, -30_000])
        #expect(unpriced.rows.map(\.deltaCents) == [0, nil, 0])
        #expect(unpriced.rows[1].issue != nil)
        #expect(unpriced.subtotalCents == 270_000)
        #expect(unpriced.totalCents == nil)
    }

    @Test func removingCoverageOrLinkSuspendsOnlyTheCompleteTotal() throws {
        var preview = try reviewed()
        let ready = try IRPFWealth(preview: preview)
        #expect(ready.rows.map(\.cents) == [300_000, 100_000, -30_000])
        #expect(ready.rows.map(\.referenceCents) == [300_000, 100_000, -30_000])
        #expect(ready.rows.allSatisfy { $0.issue == nil && $0.deltaCents == 0 })
        #expect(ready.totalCents == 370_000)
        #expect(try preview.summary.completeTotalCents == 70_000)
        preview.debtsCovered = false
        let uncovered = try IRPFWealth(preview: preview)
        #expect(uncovered.rows == ready.rows)
        #expect(uncovered.subtotalCents == 370_000)
        #expect(uncovered.totalCents == nil)
        preview.debtsCovered = true
        try preview.decide(index: 0, as: .pending)
        let unlinked = try IRPFWealth(preview: preview)
        #expect(unlinked.subtotalCents == 370_000)
        #expect(unlinked.rows[0].issue != nil)
        #expect(unlinked.totalCents == nil)
    }

    @Test func unpricedSourceNeverFallsBackToHistoricalValues() throws {
        for (index, subtotal) in [Int64(70_000), 270_000, 400_000].enumerated() {
            var preview = try reviewed()
            try preview.setValuation(index: index, enabled: false)
            let partial = try IRPFWealth(preview: preview)
            #expect(partial.rows[index].cents == nil)
            #expect(partial.rows[index].deltaCents == nil)
            #expect(partial.rows[index].issue != nil)
            #expect(partial.subtotalCents == subtotal)
            #expect(partial.totalCents == nil)
            try preview.setValuation(index: index, enabled: true)
            #expect(try IRPFWealth(preview: preview).totalCents == 370_000)
        }
    }

    @Test func offsettingDifferencesBlockTheTotalUntilRestored() throws {
        let preview = try reviewed()
        let mismatch = try IRPFWealth(preview: preview, simulateMismatch: true)
        #expect(mismatch.rows.map(\.cents) == [301_000, 100_000, -31_000])
        #expect(mismatch.rows.map(\.deltaCents) == [1_000, 0, -1_000])
        #expect(mismatch.rows.map { $0.issue != nil } == [true, false, true])
        #expect(mismatch.subtotalCents == 370_000)
        #expect(mismatch.totalCents == nil)
        let restored = try IRPFWealth(preview: preview)
        #expect(restored.rows.map(\.deltaCents) == [0, 0, 0])
        #expect(restored.totalCents == 370_000)
        #expect(try preview.summary.completeTotalCents == 70_000)
    }

    @Test func reimportAndCorrectionDoNotChangeTheReviewedScope() throws {
        var preview = try reviewed()
        let before = try IRPFWealth(preview: preview)
        try preview.reimport()
        #expect(try preview.comparison().changes.count == 3)
        let after = try IRPFWealth(preview: preview)
        #expect(after.rows == before.rows)
        #expect(after.totalCents == before.totalCents)
        #expect(preview.versionCount == 1)
        #expect(try IRPFWealth(preview: IRPFPreview()).totalCents == nil)
    }

    @Test func fundPositionHasOneExplicitSourceIndependentOfHistoryAndReference() throws {
        let position = IRPFExamplePosition.horizonte
        #expect(position.id == "pos-horizonte")
        #expect(position.name == "Fundo Horizonte")
        #expect(position.currency == "BRL")
        #expect(position.date == "2026-12-17")
        #expect(position.source == "Corretora fictícia")
        #expect(position.cents == 300_000)
        var preview = try reviewed()
        let fund = try #require(preview.matches.first { $0.candidates.contains { $0.id == position.id } })
        #expect(fund.candidates.map(\.id) == [position.id])
        #expect(fund.candidates.map(\.name) == [position.name])
        #expect(fund.item.currentValuationCents == position.cents)
        #expect(fund.item.currentValuationSource == position.source)
        let wealth = try IRPFWealth(preview: preview)
        #expect(wealth.rows[0].id == position.id)
        #expect(wealth.rows[0].cents == position.cents)
        #expect(wealth.rows[0].source == position.source)
        #expect(wealth.rows[0].referenceCents == 300_000)
        try preview.reimport()
        #expect(try IRPFWealth(preview: preview).rows[0].cents == position.cents)
        try preview.setValuation(index: 0, enabled: false)
        #expect(try IRPFWealth(preview: preview).rows[0].cents == nil)
    }

    private func item(_ name: String, currency: String?, date: String?, cents: Int64? = 100_000) -> IRPFDeclaration.Item {
        .init(exercise: 2026, baseDate: "31/12/2025", maskedTaxpayer: "***.***.***-42",
              section: .assets, group: "02", code: "99", description: name, currency: currency,
              previousYearCents: 0, baseYearCents: 120_000, page: 1,
              currentValuationCents: cents, currentValuationSource: cents == nil ? nil : "Fonte sintética",
              currentValuationDate: date)
    }

    @Test func staleDateMissingCurrencyOrStalePositionSuspendOnlyThatRow() throws {
        #expect(IRPFWealth.asOf == "2026-12-17")
        let fund = IRPFExamplePosition.horizonte.candidate
        func row(_ item: IRPFDeclaration.Item, fund isFund: Bool = false,
                 position: IRPFExamplePosition = .horizonte) throws -> IRPFWealth.Row {
            let match = IRPFMatch(item: item, candidates: isFund ? [fund] : [],
                                  decision: isFund ? .linked(candidateID: fund.id) : .declaredNew)
            return try IRPFWealth.row(match, reference: 100_000, simulateMismatch: false, position: position)
        }
        let valid = try row(item("Bem", currency: "BRL", date: "2026-12-17"))
        #expect(valid.cents == 100_000 && valid.issue == nil)
        let stale = try row(item("Bem", currency: "BRL", date: "2026-12-16"))
        #expect(stale.cents == nil && stale.deltaCents == nil && stale.issue != nil)
        let noCurrency = try row(item("Bem", currency: nil, date: "2026-12-17"))
        #expect(noCurrency.cents == nil && noCurrency.issue != nil)
        let foreign = try row(item("Bem", currency: "USD", date: "2026-12-17"))
        #expect(foreign.cents == nil && foreign.issue != nil)
        let fundRow = try row(item("Fundo Horizonte", currency: "BRL", date: "2026-12-17"), fund: true)
        #expect(fundRow.cents == 300_000)
        #expect(fundRow.source == IRPFExamplePosition.horizonte.source)
        let old = IRPFExamplePosition(id: fund.id, name: fund.name, currency: "BRL",
                                      date: "2026-12-16", source: "Corretora fictícia", cents: 300_000)
        let stalePosition = try row(item("Fundo Horizonte", currency: "BRL", date: "2026-12-17"),
                                    fund: true, position: old)
        #expect(stalePosition.cents == nil && stalePosition.issue != nil)
        let usd = IRPFExamplePosition(id: fund.id, name: fund.name, currency: "USD",
                                      date: "2026-12-17", source: "Corretora fictícia", cents: 300_000)
        #expect(try row(item("Fundo Horizonte", currency: "BRL", date: "2026-12-17"),
                        fund: true, position: usd).cents == nil)
    }

    @Test func extremeReferenceFailsWithoutNegatingInt64Minimum() throws {
        let match = try reviewed().matches[0]
        #expect(throws: IRPFPortfolioSummary.Problem.overflow) {
            try IRPFWealth.row(match, reference: .min, simulateMismatch: false)
        }
    }
}
