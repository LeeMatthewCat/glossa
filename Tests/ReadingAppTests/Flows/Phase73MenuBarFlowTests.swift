import Foundation
import ReadingCore
import XCTest
@testable import ReadingApp

/// Phase 7-3.2 (#168 / ADR-0016): 驗證 macOS 頂部選單列命令路由（Glossa／檔案／前往／輔助說明）、
/// 跨分頁匯入面板觸發、未完成測驗離開保護，以及首次導覽期間的停用防護。
@MainActor
final class Phase73MenuBarFlowTests: XCTestCase {

    private final class StubSpeechSynthesizer: SpeechSynthesizing {
        var isSpeaking: Bool = false
        var currentText: String? = nil
        var speechRate: SpeechRate = .standard
        var onSpeakingStateChanged: (@MainActor (Bool) -> Void)? = nil
        func speak(_ text: String) { isSpeaking = true; currentText = text }
        func toggleSpeak(_ text: String) { isSpeaking ? stop() : speak(text) }
        func stop() { isSpeaking = false; currentText = nil }
    }

    private final class SpyUpdateDriver: AppUpdateDriving {
        var onEvent: (@MainActor (AppUpdateDriverEvent) -> Void)?
        var supportsPauseResume: Bool { false }
        var manualCheckCount: Int = 0
        var backgroundCheckCount: Int = 0

        func checkForUpdates(isManual: Bool) {
            if isManual {
                manualCheckCount += 1
            } else {
                backgroundCheckCount += 1
            }
        }

        func startDownload() {}
        func pauseDownload() {}
        func resumeDownload() {}
        func cancelDownload() {}
        func retryDownload() {}
        func relaunchAndInstall() {}
    }

    private func makeFixture(
        initialPhase: OnboardingPhase = .enteredMainApp
    ) throws -> (
        host: OnboardingSandboxHost,
        appState: AppState,
        updateDriver: SpyUpdateDriver,
        openedURLs: () -> [URL],
        router: AppMenuCommandRouter
    ) {
        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(userDB: userDB, referenceDictionary: nil)
        let driver = SpyUpdateDriver()
        let updateController = AppUpdateController(
            driver: driver,
            settingsStore: InMemoryUpdateSettingsStore(),
            periodicScheduler: { _, _ in {} }
        )
        let speech = StubSpeechSynthesizer()
        let appState = AppState(
            service: service,
            speechService: speech,
            updateController: updateController
        )
        let onboardingController = OnboardingController(
            speechService: speech,
            initialPhase: initialPhase
        )
        let host = OnboardingSandboxHost(
            sandboxDirectory: FileManager.default.temporaryDirectory,
            controller: onboardingController,
            sandboxAppState: appState,
            cleanupDirectoryOnDeinit: false,
            persistOnboardingCompletion: false
        )

        var capturedURLs: [URL] = []
        let router = AppMenuCommandRouter(
            host: host,
            openExternalURL: { url in
                capturedURLs.append(url)
            }
        )
        return (host, appState, driver, { capturedURLs }, router)
    }

    func testGlossaMenuActionsJumpToAboutTriggerUpdateCheckAndOpenSettings() throws {
        let (_, appState, updateDriver, _, router) = try makeFixture(initialPhase: .enteredMainApp)
        appState.destination = .vocab
        appState.selectedSettingsTab = .ai

        // Glossa → 檢查更新… 直接觸發手動檢查且不強制跳離目前頁面
        router.checkForUpdates()
        XCTAssertEqual(updateDriver.manualCheckCount, 1)
        XCTAssertEqual(appState.destination, .vocab)

        // Glossa → 設定…（⌘,）可於任一頁面開啟設定並保留當前子分頁
        router.openSettings()
        XCTAssertEqual(appState.destination, .settings)
        XCTAssertEqual(appState.selectedSettingsTab, .ai)

        // Glossa → 關於 Glossa 直接跳轉「設定 → 關於」
        appState.destination = .rootLibrary
        router.openAboutGlossa()
        XCTAssertEqual(appState.destination, .settings)
        XCTAssertEqual(appState.selectedSettingsTab, .about)
    }

    func testFileImportArticleSwitchesToLibraryAndOpensSheetFromAnyTab() throws {
        let (_, appState, _, _, router) = try makeFixture(initialPhase: .enteredMainApp)
        let article = try appState.service.importArticle(
            title: "Sample",
            rawBody: "Deep reading builds lasting clarity."
        )
        appState.reloadAll()

        let startingDestinations: [MainDestination] = [
            .vocab,
            .rootLibrary,
            .settings,
            .reader(articleId: article.id)
        ]

        for start in startingDestinations {
            appState.isShowingImportArticleSheet = false
            appState.destination = start
            router.importArticle()
            XCTAssertEqual(appState.destination, .articles, "從 \(start) 觸發匯入文章應切回文章庫")
            XCTAssertTrue(appState.isShowingImportArticleSheet, "從 \(start) 觸發匯入文章應開啟匯入面板")
        }
    }

    func testGoMenuSwitchesAllFourPrimaryTabs() throws {
        let (_, appState, _, _, router) = try makeFixture(initialPhase: .enteredMainApp)

        router.goToVocab()
        XCTAssertEqual(appState.destination, .vocab)

        router.goToMorphemeLibrary()
        XCTAssertEqual(appState.destination, .rootLibrary)

        router.goToQuiz()
        XCTAssertEqual(appState.destination, .quiz)

        router.goToArticles()
        XCTAssertEqual(appState.destination, .articles)
    }

    func testHelpMenuNavigatesToGuideReplaysOnboardingAndOpensGitHubLinks() throws {
        let (host, appState, _, openedURLs, router) = try makeFixture(initialPhase: .enteredMainApp)
        appState.destination = .articles
        appState.selectedSettingsTab = .appearance

        // 輔助說明 → 快捷鍵與使用說明
        router.openShortcutsAndGuide()
        XCTAssertEqual(appState.destination, .settings)
        XCTAssertEqual(appState.selectedSettingsTab, .helpAndGuide)

        // 輔助說明 → 前往 Glossa GitHub 專案頁 / 回報問題與建議
        router.openGitHubRepository()
        router.openGitHubIssues()
        XCTAssertEqual(openedURLs(), [
            URL(string: "https://github.com/LeeMatthewCat/glossa")!,
            URL(string: "https://github.com/LeeMatthewCat/glossa/issues")!
        ])

        // 輔助說明 → 重播導覽
        XCTAssertEqual(host.controller.phase, .enteredMainApp)
        router.replayOnboarding()
        XCTAssertNotEqual(host.controller.phase, .enteredMainApp)
        XCTAssertFalse(router.isMainNavigationEnabled)
    }

    func testOnboardingActiveDisablesImportAndNavigationCommands() throws {
        let (host, appState, updateDriver, openedURLs, router) = try makeFixture(initialPhase: .iconReveal)
        appState.destination = .articles
        appState.selectedSettingsTab = .appearance
        appState.isShowingImportArticleSheet = false

        XCTAssertFalse(router.isMainNavigationEnabled)
        XCTAssertFalse(router.isSidebarToggleEnabled)

        router.importArticle()
        router.goToVocab()
        router.goToMorphemeLibrary()
        router.goToQuiz()
        router.openAboutGlossa()
        router.openSettings()
        router.openShortcutsAndGuide()
        router.toggleSidebar()

        XCTAssertEqual(appState.destination, .articles)
        XCTAssertEqual(appState.selectedSettingsTab, .appearance)
        XCTAssertFalse(appState.isShowingImportArticleSheet)
        XCTAssertFalse(appState.sidebarCollapsed)

        // 外部連結與更新檢查於導覽期間仍可安全呼叫
        router.checkForUpdates()
        router.openGitHubRepository()
        XCTAssertEqual(updateDriver.manualCheckCount, 1)
        XCTAssertEqual(openedURLs(), [URL(string: "https://github.com/LeeMatthewCat/glossa")!])

        // 經正式轉場流程進入主畫面後立即解鎖
        host.controller.jumpToPhase43Start()
        host.controller.advanceFromProperNounDemoToCoreferenceDemo()
        host.controller.beginTransitionToMainApp()
        host.controller.completeTransitionToMainApp()
        XCTAssertTrue(router.isMainNavigationEnabled)
        router.goToVocab()
        XCTAssertEqual(appState.destination, .vocab)
    }

    func testImportArticleProtectsUnfinishedQuizBeforeNavigating() throws {
        let (_, appState, _, _, router) = try makeFixture(initialPhase: .enteredMainApp)
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        _ = try appState.service.collectActiveWord(lemma: "clarity", now: now)
        _ = try appState.service.collectActiveWord(lemma: "focus", now: now)
        appState.reloadAll()
        appState.destination = .quiz
        appState.startQuiz(now: now)
        guard appState.quizStage == .card else {
            return XCTFail("預期已進入每日字卡測驗作答階段")
        }
        // 作答第一題使其具備未完成進度
        _ = appState.rateCurrentQuizCard(.good, now: now)
        XCTAssertTrue(appState.hasUnfinishedActiveQuizProgress)

        // 按下 ⌘N 匯入文章應先觸發離開測驗確認彈窗，不直接丟棄進度
        router.importArticle()
        XCTAssertTrue(appState.showQuizExitConfirmModal)
        XCTAssertEqual(appState.destination, .quiz)
        XCTAssertFalse(appState.isShowingImportArticleSheet)

        // 取消離開應清除待開啟匯入面板狀態
        appState.cancelExitActiveQuiz()
        XCTAssertFalse(appState.showQuizExitConfirmModal)
        XCTAssertFalse(appState.isShowingImportArticleSheet)
        XCTAssertEqual(appState.destination, .quiz)

        // 再次觸發並確認離開 -> 切回文章庫且自動彈出匯入面板
        router.importArticle()
        XCTAssertTrue(appState.showQuizExitConfirmModal)
        _ = appState.confirmExitActiveQuizAndSaveProgress(now: now)
        XCTAssertEqual(appState.destination, .articles)
        XCTAssertTrue(appState.isShowingImportArticleSheet)
    }
}
