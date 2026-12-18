import AppKit
import HikariCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var onTerminate: (() -> Void)?
    var onReopen: (() -> Void)?
    var onOpenURL: ((URL) -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        onReopen?()
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            onOpenURL?(url)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        onTerminate?()
    }
}

@main
struct HikariApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var manager: WallpaperManager
    @Environment(\.openWindow) private var openWindow

    init() {
        let mgr = WallpaperManager()
        _manager = StateObject(wrappedValue: mgr)
    }

    var body: some Scene {
        Window("Hikari", id: "main") {
            MainWindowView(manager: manager)
                .onOpenURL { url in
                    manager.handleIncomingURL(url)
                }
                .onAppear {
                    let mgr = manager
                    let open = openWindow
                    appDelegate.onTerminate = { [weak mgr] in
                        mgr?.handleAppTermination()
                    }
                    appDelegate.onReopen = {
                        open(id: "main")
                        NSApp.setActivationPolicy(.regular)
                        NSApp.activate(ignoringOtherApps: true)
                    }
                    appDelegate.onOpenURL = { [weak mgr] url in
                        mgr?.handleIncomingURL(url)
                    }
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                }
                .onDisappear {
                    NSApp.setActivationPolicy(.accessory)
                }
        }
        .defaultSize(width: 1040, height: 680)

        MenuBarExtra("Hikari", systemImage: "sparkles.tv") {
            MenuBarPopoverView(
                manager: manager,
                onOpenMain: {
                    openWindow(id: "main")
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                },
                onQuit: {
                    manager.handleAppTermination()
                    NSApp.terminate(nil)
                }
            )
        }
        .menuBarExtraStyle(.window)
    }
}
