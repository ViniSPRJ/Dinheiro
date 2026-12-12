#if os(macOS)
import SwiftUI
import Testing
@testable import Dinheiro

@MainActor
@Test func metricCardGrowsWithAccessibilityText() {
    func height(_ size: DynamicTypeSize) -> CGFloat {
        let card = MetricCard(title: "Saldo", value: "R$ 1.234.567,89")
            .frame(width: 215)
            .environment(\.dynamicTypeSize, size)
        return NSHostingView(rootView: card).fittingSize.height
    }
    let regular = height(.large)
    let larger = height(.accessibility1)
    #expect(larger > regular)
    #expect(height(.accessibility5) > larger)
}
#endif
