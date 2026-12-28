import SwiftUI
import AppKit
import Combine

@main
struct WinBridgeApp: App {
    @StateObject private var store = BridgeStore()

    var body: some Scene {
        WindowGroup("WinBridge") {
            BridgeRootView()
                .environmentObject(store)
                .frame(minWidth: 820, minHeight: 560)
                .onAppear { store.handleLaunchArguments() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    store.checkForInstalledChanges()
                }
                .onOpenURL { url in store.queueImports([url]) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1050, height: 720)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Add Windows App…") { store.chooseFiles() }
                    .keyboardShortcut("o", modifiers: .command)
            }
        }
    }
}
