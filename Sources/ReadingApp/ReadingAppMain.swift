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

@MainActor
private enum AppLaunchMode {
    case main(AppState)
    case onboardingPreview(OnboardingSandboxHost)

    static func resolve() -> AppLaunchMode {
        if OnboardingPreviewLaunch.isRequested {
            return .onboardingPreview(OnboardingSandboxHost.makePreviewHost())
        }
        return .main(DevSandbox.isRequested ? DevSandbox.makeAppState() : AppState())
    }

    var windowTitle: String {
        switch self {
        case .main:
            return DevSandbox.isRequested ? DevSandbox.windowTitle : "Glossa"
        case .onboardingPreview:
            return OnboardingPreviewLaunch.windowTitle
        }
    }
    var defaultWindowSize: CGSize {
        switch self {
        case .main: return CGSize(width: 1220, height: 820)
        case .onboardingPreview: return CGSize(width: 1140, height: 740)
        }
    }
}

@main
struct ReadingApp: App {
    @NSApplicationDelegateAdaptor(ReadingAppDelegate.self) private var appDelegate
    @State private var launchMode = AppLaunchMode.resolve()

    var body: some Scene {
        WindowGroup(launchMode.windowTitle) {
            switch launchMode {
            case .main(let appState):
                RootShellView(appState: appState)
                    .frame(minWidth: 920, minHeight: 620)
            case .onboardingPreview(let host):
                OnboardingPreviewHostView(host: host)
                    .frame(minWidth: 920, minHeight: 620)
            }
        }
        .defaultSize(width: launchMode.defaultWindowSize.width, height: launchMode.defaultWindowSize.height)
        .commands {
            switch launchMode {
            case .main(let appState):
                CommandGroup(replacing: .sidebar) {
                    Button(appState.sidebarCollapsed ? "展開側邊欄" : "收合側邊欄") {
                        withAnimation(.easeOut(duration: 0.2)) {
                            appState.sidebarCollapsed.toggle()
                        }
                    }
                    .keyboardShortcut("\\", modifiers: .command)
                }
            case .onboardingPreview(let host):
                CommandGroup(replacing: .sidebar) {
                    Button(host.sandboxAppState.sidebarCollapsed ? "展開側邊欄" : "收合側邊欄") {
                        guard host.controller.phase == .enteredMainApp else { return }
                        withAnimation(.easeOut(duration: 0.2)) {
                            host.sandboxAppState.sidebarCollapsed.toggle()
                        }
                    }
                    .keyboardShortcut("\\", modifiers: .command)
                    .disabled(host.controller.phase != .enteredMainApp)
                }
            }
        }
    }
}
