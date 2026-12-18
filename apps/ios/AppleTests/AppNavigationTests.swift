#if os(macOS)
import SwiftUI
import Testing
@testable import Dinheiro

@MainActor
@Test func sidebarFitsMinimumWindowWhenCurrencyNoticeWraps() {
    let navigation = AppNavigation(onLogout: {}) { _ in
        VStack(spacing: 0) {
            Text("Sem PTAX, os totais que exigem conversão ficam indisponíveis.")
                .fixedSize(horizontal: false, vertical: true)
            ScrollView { Text("Sem dados") }
        }
    }
    let host = NSHostingView(rootView: navigation)
    host.frame = NSRect(x: 0, y: 0, width: 780, height: 540)
    host.layoutSubtreeIfNeeded()
    #expect(host.fittingSize.height <= host.bounds.height)
}
#endif
