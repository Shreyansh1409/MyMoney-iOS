import Combine
import SwiftUI

@main
struct PocketbookApp: App {
    @StateObject private var store = Store.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(store.backup)
                .tint(Theme.accent)
        }
    }
}
