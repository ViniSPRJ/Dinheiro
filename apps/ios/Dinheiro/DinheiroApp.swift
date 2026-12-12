import SwiftUI

@main
struct DinheiroApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
        #if os(macOS)
        .commands { MacCommands() }
        #endif
    }
}
