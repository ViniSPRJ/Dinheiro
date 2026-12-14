import SwiftUI

@main
struct DinheiroApp: App {
    #if os(macOS)
    init() { LocalStatement.runReaderIfRequested() }
    #endif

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
