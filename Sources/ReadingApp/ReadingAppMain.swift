import AppKit
import SwiftUI

final class ReadingAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct ReadingApp: App {
    @NSApplicationDelegateAdaptor(ReadingAppDelegate.self) private var appDelegate
    @State private var appState = DevSandbox.isRequested ? DevSandbox.makeAppState() : AppState()

    var body: some Scene {
        WindowGroup(DevSandbox.isRequested ? DevSandbox.windowTitle : "英文閱讀") {
            RootShellView(appState: appState)
                .frame(minWidth: 920, minHeight: 620)
        }
        .defaultSize(width: 1220, height: 820)
        .commands {
            CommandGroup(replacing: .sidebar) {
                Button(appState.sidebarCollapsed ? "展開側邊欄" : "收合側邊欄") {
                    withAnimation(.easeOut(duration: 0.2)) {
                        appState.sidebarCollapsed.toggle()
                    }
                }
                .keyboardShortcut("\\", modifiers: .command)
            }
        }
    }
}
