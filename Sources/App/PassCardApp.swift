import SwiftUI

@main
struct PassCardApp: App {
    @StateObject private var store = PassStore.shared

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(store)
        }
    }
}
