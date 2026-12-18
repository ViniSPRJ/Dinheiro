import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

@Suite("Prévia do IRPF fictício")
struct IRPFPreviewTests {
    private func reviewed() throws -> IRPFPreview {
        var preview = try IRPFPreview()
        let candidate = try #require(preview.matches[0].candidates.first)
        try preview.decide(index: 0, as: .linked(candidateID: candidate.id))
        try preview.decide(index: 1, as: .declaredNew)
        try preview.decide(index: 2, as: .declaredNew)
        return preview
    }

    @Test func startsPendingWithoutChangingDeclaredValues() throws {
        let preview = try IRPFPreview()
        #expect(preview.versionCount == 1)
        #expect(preview.matches.map(\.decision) == [.pending, .pending, .pending])
        #expect(preview.matches.map { $0.candidates.count } == [1, 0, 0])
        #expect(preview.matches.map { $0.item.currentValuationCents } == [300_000, nil, 30_000])
        #expect(preview.declaration.items.allSatisfy { $0.currentValuationCents == nil })
        #expect(preview.declaration.items.map(\.baseYearCents) == [250_000, 120_000, 50_000])
        let summary = try preview.summary
        #expect(summary.knownSubtotalCents == 0)
        #expect(summary.completeTotalCents == nil)
        #expect(summary.pendingItemIdentities.count == 4)
    }

    @Test func countsOnlyNewPricedItemsAndRequiresDebtCoverage() throws {
        var preview = try reviewed()
        let pending = try preview.summary
        #expect(pending.knownSubtotalCents == -30_000)
        #expect(pending.completeTotalCents == nil)
        #expect(pending.pendingItemIdentities == [preview.matches[1].item.identity, "cobertura-de-dividas"])
        try preview.setValuation(index: 1, enabled: true)
        let bike = preview.matches[1].item
        #expect(bike.currentValuationCents == 100_000)
        #expect(bike.currentValuationDate == "2026-12-17")
        #expect(bike.currentValuationSource == "Estimativa fictícia de revenda")
        #expect(bike.baseYearCents == 120_000)
        #expect(try preview.summary.knownSubtotalCents == 70_000)
        #expect(try preview.summary.completeTotalCents == nil)
        preview.debtsCovered = true
        #expect(try preview.summary.completeTotalCents == 70_000)
        try preview.setValuation(index: 2, enabled: false)
        #expect(try preview.summary.knownSubtotalCents == 100_000)
        #expect(try preview.summary.completeTotalCents == nil)
        try preview.setValuation(index: 2, enabled: true)
        try preview.decide(index: 0, as: .pending)
        #expect(try preview.summary.completeTotalCents == nil)
    }

    @Test func reimportAndCorrectionKeepOriginalSessionIntact() throws {
        var preview = try reviewed()
        preview.debtsCovered = true
        try preview.setValuation(index: 1, enabled: true)
        let originals = preview.declaration.items
        let decisions = preview.matches.map(\.decision)
        let corrected = try preview.correction()
        let changes = try preview.comparison().changes
        #expect(changes.count == 3)
        #expect(changes.contains(.included(corrected.items[1].identity)))
        #expect(changes.contains(.removed(originals[1].identity)))
        #expect(changes.contains(.valueChanged(originals[0].identity, oldPreviousCents: 200_000,
                                               newPreviousCents: 200_000, oldBaseCents: 250_000,
                                               newBaseCents: 265_000)))
        try preview.reimport()
        try preview.reimport()
        #expect(preview.versionCount == 1)
        #expect(preview.declaration.items == originals)
        #expect(preview.matches.map(\.decision) == decisions)
        #expect(try preview.summary.completeTotalCents == 70_000)
        #expect(try preview.comparison().changes == changes)
    }

    @Test func reopeningStartsAnIndependentSession() throws {
        var first = try reviewed()
        first.debtsCovered = true
        try first.setValuation(index: 1, enabled: true)
        let reopened = try IRPFPreview()
        #expect(reopened.matches.allSatisfy { $0.decision == .pending })
        #expect(reopened.matches[1].item.currentValuationCents == nil)
        #expect(!reopened.debtsCovered)
        #expect(try reopened.summary.completeTotalCents == nil)
        #expect(try first.summary.completeTotalCents == 70_000)
    }

    @Test func invalidActionsDoNotReplaceExistingChoices() throws {
        var preview = try reviewed()
        let before = preview.matches
        #expect(throws: IRPFMatching.Problem.index) { try preview.setValuation(index: -1, enabled: false) }
        #expect(throws: IRPFMatching.Problem.index) { try preview.setValuation(index: 3, enabled: true) }
        #expect(throws: IRPFMatching.Problem.index) { try preview.decide(index: 3, as: .pending) }
        #expect(throws: IRPFMatching.Problem.candidate) {
            try preview.decide(index: 0, as: .declaredNew)
        }
        #expect(throws: IRPFMatching.Problem.candidate) {
            try preview.decide(index: 1, as: .linked(candidateID: "pos-horizonte"))
        }
        #expect(preview.matches.map(\.decision) == before.map(\.decision))
        #expect(preview.matches.map(\.item) == before.map(\.item))
    }
}
