#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import Dinheiro

@MainActor
struct ScopeValidityPanelTests {
    @Test func panelRendersWithValidLayout() {
        let host = NSHostingView(rootView: ScopeValidityPanel())
        host.frame = NSRect(x: 0, y: 0, width: 800, height: 680)
        host.layoutSubtreeIfNeeded()
        #expect(host.bounds.width == 800)
        #expect(host.fittingSize.width > 0)
        #expect(host.fittingSize.height > 0)
        #expect(host.fittingSize.width <= 800)
    }

    @Test func scriptedScenarioTransitions() throws {
        var example = ScopeValidityExample()
        // 1. padrão
        #expect(try example.build().status == .comparable)
        // 2. D+1
        example.closingDayOffset = 1
        let d1 = try example.build()
        #expect(d1.status == .comparable)
        #expect(d1.after.date == "2026-12-18")
        // 3. D+2
        example.closingDayOffset = 2
        let d2 = try example.build()
        #expect(d2.status == .blockedByCoverage)
        #expect(d2.after.validCount == 1 && d2.after.declaredCount == 5)
        example = ScopeValidityExample()
        // 4. sem critério do bem físico
        example.dropPhysicalAssetPolicy = true
        #expect(try example.build().status == .blockedByCoverage)
        example = ScopeValidityExample()
        // 5. referência fiscal
        example.includeTaxReferenceSource = true
        #expect(try example.build().status == .blockedByCoverage)
        example = ScopeValidityExample()
        // 6. perímetro
        example.includeOldAccountInAfter = true
        let perimeter = try example.build()
        #expect(perimeter.status == .blockedByPerimeterChange)
        #expect(perimeter.economicDeltaByCurrency == nil)
        #expect(perimeter.commonBase != nil)
        example = ScopeValidityExample()
        // 7. divergência que se anula
        example.simulateOffsettingMismatch = true
        let mismatch = try example.build()
        #expect(mismatch.status == .blockedByReconciliation)
        #expect(!mismatch.afterDiscrepancies.isEmpty)
        // 8. perímetro + divergência
        example.includeOldAccountInAfter = true
        let both = try example.build()
        #expect(both.status == .blockedByPerimeterChange)
        #expect(!both.afterDiscrepancies.isEmpty)
        // restauração
        example = ScopeValidityExample()
        #expect(try example.build().status == .comparable)
    }

    @Test func weeklyPanelStillInitializes() {
        let panel = WeeklyPanel(
            loadReserves: { throw CancellationError() },
            loadHistory: { throw CancellationError() })
        let host = NSHostingView(rootView: panel)
        host.frame = NSRect(x: 0, y: 0, width: 800, height: 700)
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.width > 0)
    }
}
#endif
