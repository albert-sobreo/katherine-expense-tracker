import SwiftUI
import SwiftData

@main struct MyApp: App {
    /// Shared with Siri and Shortcuts (Intents/AppData.swift).
    let container: ModelContainer = AppData.container
    /// The whole app's phase: background only once every window is.
    @Environment(\.scenePhase) private var phase

    init() {
        FontRegistry.registerBundledFonts()
        // One-time feature tips (Tutorial/KuartaTips.swift).
        KuartaTips.configure()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(container)
        .onChange(of: phase) { _, now in
            if now == .background { AppLock.shared.lock() }
        }
    }
}
