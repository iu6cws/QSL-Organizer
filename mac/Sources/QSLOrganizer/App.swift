import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct QSLOrganizerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("QSL Organizer") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 1050, minHeight: 660)
        }
        .commands {
            CommandGroup(after: .appInfo) {
                Button("☕ Buy me a Coffee…") { NSWorkspace.shared.open(kofiURL) }
            }
        }
        Settings {
            SetupView(isSheet: false)
                .environmentObject(model)
                .frame(width: 660, height: 640)
        }
    }
}
