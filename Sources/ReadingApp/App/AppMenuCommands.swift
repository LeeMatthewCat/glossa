import AppKit
import ReadingCore
import SwiftUI

/// Phase 7-3.2 (#168 / ADR-0016): macOS 頂部選單列命令的公開可測路由接縫。
/// 集中處理 `Glossa`、`檔案`、`前往`、`顯示方式`、`輔助說明` 的狀態路由與導覽期間保護。
@MainActor
public struct AppMenuCommandRouter {
    public static let githubRepositoryURL = URL(string: "https://github.com/LeeMatthewCat/glossa")!
    public static let githubIssuesURL = URL(string: "https://github.com/LeeMatthewCat/glossa/issues")!

    private let host: OnboardingSandboxHost
    private let openExternalURL: @MainActor (URL) -> Void

    public init(
        host: OnboardingSandboxHost,
        openExternalURL: @escaping @MainActor (URL) -> Void = { url in
            NSWorkspace.shared.open(url)
        }
    ) {
        self.host = host
        self.openExternalURL = openExternalURL
    }

    private var appState: AppState { host.sandboxAppState }

    public var isMainNavigationEnabled: Bool {
        host.controller.phase == .enteredMainApp
    }

    public var isSidebarToggleEnabled: Bool {
        isMainNavigationEnabled
    }

    // MARK: - Glossa

    public func openAboutGlossa() {
        guard isMainNavigationEnabled else { return }
        appState.openAboutUpdateSettings()
    }

    public func checkForUpdates() {
        appState.updateController.checkForUpdatesManually()
    }

    public func openSettings() {
        guard isMainNavigationEnabled else { return }
        appState.requestNavigateFromSidebar(to: .settings)
    }

    // MARK: - 檔案

    public func importArticle() {
        guard isMainNavigationEnabled else { return }
        appState.requestOpenImportArticleSheet()
    }

    // MARK: - 前往

    public func goToArticles() {
        guard isMainNavigationEnabled else { return }
        appState.requestNavigateFromSidebar(to: .articles)
    }

    public func goToVocab() {
        guard isMainNavigationEnabled else { return }
        appState.requestNavigateFromSidebar(to: .vocab)
    }

    public func goToMorphemeLibrary() {
        guard isMainNavigationEnabled else { return }
        appState.requestNavigateFromSidebar(to: .rootLibrary)
    }

    public func goToQuiz() {
        guard isMainNavigationEnabled else { return }
        appState.requestNavigateFromSidebar(to: .quiz)
    }

    // MARK: - 顯示方式

    public var isInterfaceZoomShortcutEnabled: Bool {
        host.controller.phase == .enteredMainApp
            || host.controller.phase == .interfaceZoomSelection
    }

    private var activeInterfaceZoom: InterfaceZoom {
        host.controller.phase == .enteredMainApp ? appState.interfaceZoom : host.controller.selectedInterfaceZoom
    }

    public var canZoomInInterface: Bool {
        isInterfaceZoomShortcutEnabled && activeInterfaceZoom.canZoomIn
    }

    public var canZoomOutInterface: Bool {
        isInterfaceZoomShortcutEnabled && activeInterfaceZoom.canZoomOut
    }

    public var canResetInterfaceZoom: Bool {
        isInterfaceZoomShortcutEnabled && !activeInterfaceZoom.isDefault
    }

    public static func isUnshiftedZoomInKeyEquivalent(
        charactersIgnoringModifiers: String?,
        modifiers: NSEvent.ModifierFlags
    ) -> Bool {
        let relevant: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
        return modifiers.intersection(relevant) == .command
            && charactersIgnoringModifiers == "="
    }

    @discardableResult
    public func handleUnshiftedZoomInKeyEvent(
        charactersIgnoringModifiers: String?,
        modifiers: NSEvent.ModifierFlags
    ) -> Bool {
        guard Self.isUnshiftedZoomInKeyEquivalent(
            charactersIgnoringModifiers: charactersIgnoringModifiers,
            modifiers: modifiers
        ) else {
            return false
        }
        if canZoomInInterface {
            zoomInInterface()
        }
        return true
    }

    public func toggleSidebar() {
        guard isSidebarToggleEnabled else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            appState.sidebarCollapsed.toggle()
        }
    }

    public func zoomInInterface() {
        guard isInterfaceZoomShortcutEnabled else { return }
        if host.controller.phase == .enteredMainApp {
            appState.zoomInInterface()
        } else {
            host.controller.zoomInInterface()
        }
    }

    public func zoomOutInterface() {
        guard isInterfaceZoomShortcutEnabled else { return }
        if host.controller.phase == .enteredMainApp {
            appState.zoomOutInterface()
        } else {
            host.controller.zoomOutInterface()
        }
    }

    public func resetInterfaceZoom() {
        guard isInterfaceZoomShortcutEnabled else { return }
        if host.controller.phase == .enteredMainApp {
            appState.resetInterfaceZoom()
        } else {
            host.controller.resetInterfaceZoom()
        }
    }

    // MARK: - 輔助說明

    public func openShortcutsAndGuide() {
        guard isMainNavigationEnabled else { return }
        appState.openHelpAndGuideSettings()
    }

    public func replayOnboarding() {
        guard isMainNavigationEnabled else { return }
        appState.triggerReplayOnboarding()
    }

    public func openGitHubRepository() {
        openExternalURL(Self.githubRepositoryURL)
    }

    public func openGitHubIssues() {
        openExternalURL(Self.githubIssuesURL)
    }
}

/// Phase 7-3.2 (#168 / ADR-0016): Glossa macOS 頂部選單列定義。
/// 刻意保留系統原生「編輯」、「視窗」、「隱藏 Glossa／隱藏其他／全部顯示」、「結束 Glossa」與「進入全螢幕」，
/// 搭配套件 `zh-Hant.lproj` 與 `Info.plist` 語系宣告全面呈現繁體中文。
struct ReadingAppCommands: Commands {
    let host: OnboardingSandboxHost

    var body: some Commands {
        let router = AppMenuCommandRouter(host: host)
        let isMainNavigationEnabled = router.isMainNavigationEnabled
        let sidebarCollapsed = host.sandboxAppState.sidebarCollapsed

        CommandGroup(replacing: .appInfo) {
            Button("關於 Glossa") {
                router.openAboutGlossa()
            }
            .disabled(!isMainNavigationEnabled)

            Button("檢查更新…") {
                router.checkForUpdates()
            }
        }

        CommandGroup(replacing: .appSettings) {
            Button("設定…") {
                router.openSettings()
            }
            .keyboardShortcut(",", modifiers: .command)
            .disabled(!isMainNavigationEnabled)
        }

        CommandGroup(replacing: .newItem) {
            Button("匯入文章…") {
                router.importArticle()
            }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(!isMainNavigationEnabled)
        }

        CommandGroup(replacing: .sidebar) {
            Button(sidebarCollapsed ? "展開側邊欄" : "收合側邊欄") {
                router.toggleSidebar()
            }
            .keyboardShortcut("\\", modifiers: .command)
            .disabled(!isMainNavigationEnabled)
        }

        CommandGroup(after: .sidebar) {
            Button("放大介面") {
                router.zoomInInterface()
            }
            .keyboardShortcut("+", modifiers: .command)
            .disabled(!router.canZoomInInterface)

            Button("縮小介面") {
                router.zoomOutInterface()
            }
            .keyboardShortcut("-", modifiers: .command)
            .disabled(!router.canZoomOutInterface)

            Button("實際大小") {
                router.resetInterfaceZoom()
            }
            .keyboardShortcut("0", modifiers: .command)
            .disabled(!router.canResetInterfaceZoom)
        }

        CommandMenu("前往") {
            Button("文章庫") {
                router.goToArticles()
            }
            .keyboardShortcut("1", modifiers: .command)
            .disabled(!isMainNavigationEnabled)

            Button("單字庫") {
                router.goToVocab()
            }
            .keyboardShortcut("2", modifiers: .command)
            .disabled(!isMainNavigationEnabled)

            Button("詞素庫") {
                router.goToMorphemeLibrary()
            }
            .keyboardShortcut("3", modifiers: .command)
            .disabled(!isMainNavigationEnabled)

            Button("測驗") {
                router.goToQuiz()
            }
            .keyboardShortcut("4", modifiers: .command)
            .disabled(!isMainNavigationEnabled)
        }

        CommandGroup(replacing: .help) {
            Button("快捷鍵與使用說明") {
                router.openShortcutsAndGuide()
            }
            .disabled(!isMainNavigationEnabled)

            Button("重播導覽") {
                router.replayOnboarding()
            }
            .disabled(!isMainNavigationEnabled)

            Divider()

            Button("前往 Glossa GitHub 專案頁") {
                router.openGitHubRepository()
            }

            Button("回報問題與建議") {
                router.openGitHubIssues()
            }
        }
    }
}
