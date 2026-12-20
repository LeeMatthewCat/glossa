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
    case main(OnboardingSandboxHost)
    case onboardingPreview(OnboardingSandboxHost)

    static func resolve() -> AppLaunchMode {
        if OnboardingPreviewLaunch.isRequested {
            return .onboardingPreview(OnboardingSandboxHost.makePreviewHost())
        }
        let appState = DevSandbox.isRequested ? DevSandbox.makeAppState() : AppState()
        let host = OnboardingSandboxHost.makeMainAppHost(
            appState: appState,
            speechService: appState.speechService,
            forceShowOnboarding: DevSandbox.isRequested ? false : nil
        )
        return .main(host)
    }

    var host: OnboardingSandboxHost {
        switch self {
        case .main(let host), .onboardingPreview(let host): return host
        }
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
            OnboardingPreviewHostView(host: launchMode.host)
                .frame(minWidth: 920, minHeight: 620)
        }
        .defaultSize(width: launchMode.defaultWindowSize.width, height: launchMode.defaultWindowSize.height)
        .commands {
            let host = launchMode.host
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
