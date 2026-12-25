import AppKit
import Foundation
import ReadingCore
import SwiftUI
import XCTest
@testable import ReadingApp

/// Phase 7-3.3 (#170 / ADR-0016): 驗證「顯示方式」選單（⌘+／⌘-／⌘0）、
/// 「設定 → 外觀與閱讀」介面縮放雙向同步、持久化跨重啟保留，以及與閱讀文字大小獨立性。
@MainActor
final class Phase73InterfaceZoomFlowTests: XCTestCase {

    private final class StubSpeechSynthesizer: SpeechSynthesizing {
        var isSpeaking: Bool = false
        var currentText: String? = nil
        var speechRate: SpeechRate = .standard
        var onSpeakingStateChanged: (@MainActor (Bool) -> Void)? = nil
        func speak(_ text: String) {}
        func toggleSpeak(_ text: String) {}
        func stop() {}
    }

    private func makeHost(
        dbPath: String,
        onboardingPhase: OnboardingPhase = .enteredMainApp
    ) throws -> (OnboardingSandboxHost, AppState, AppMenuCommandRouter) {
        let userDB = try UserDatabase(path: dbPath)
        let service = ReadingService(userDB: userDB, referenceDictionary: nil)
        let speech = StubSpeechSynthesizer()
        let updateController = AppUpdateController(
            driver: NoOpUpdateDriver(),
            settingsStore: InMemoryUpdateSettingsStore(),
            periodicScheduler: { _, _ in {} }
        )
        let appState = AppState(
            service: service,
            speechService: speech,
            updateController: updateController
        )
        let onboarding = OnboardingController(speechService: speech, initialPhase: onboardingPhase)
        let host = OnboardingSandboxHost(
            sandboxDirectory: FileManager.default.temporaryDirectory,
            controller: onboarding,
            sandboxAppState: appState,
            cleanupDirectoryOnDeinit: false,
            persistOnboardingCompletion: false
        )
        let router = AppMenuCommandRouter(host: host, openExternalURL: { _ in })
        return (host, appState, router)
    }

    func testMenuZoomSteppingBoundaryDisablingBidirectionalSyncAndPersistence() throws {
        let dbURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("phase73-zoom-flow-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: dbURL) }

        let (_, appState, router) = try makeHost(dbPath: dbURL.path)

        // 1. 預設 100%：可放大、可縮小、「實際大小」停用
        XCTAssertEqual(appState.interfaceZoom, .p100)
        XCTAssertTrue(router.canZoomInInterface)
        XCTAssertTrue(router.canZoomOutInterface)
        XCTAssertFalse(router.canResetInterfaceZoom)

        // 2. 透過選單 ⌘+ 逐步放大至上限 130%，達上限停用放大且再按仍夾緊於 130%
        router.zoomInInterface()
        XCTAssertEqual(appState.interfaceZoom, .p110)
        XCTAssertTrue(router.canResetInterfaceZoom)
        router.zoomInInterface()
        XCTAssertEqual(appState.interfaceZoom, .p120)
        router.zoomInInterface()
        XCTAssertEqual(appState.interfaceZoom, .p130)
        XCTAssertFalse(router.canZoomInInterface)
        XCTAssertTrue(router.canZoomOutInterface)
        router.zoomInInterface()
        XCTAssertEqual(appState.interfaceZoom, .p130)

        // 3. 透過設定頁選擇 80%（雙向同步至選單停用狀態）
        appState.setInterfaceZoom(.p80)
        XCTAssertEqual(appState.interfaceZoom, .p80)
        XCTAssertTrue(router.canZoomInInterface)
        XCTAssertFalse(router.canZoomOutInterface)
        XCTAssertTrue(router.canResetInterfaceZoom)
        router.zoomOutInterface()
        XCTAssertEqual(appState.interfaceZoom, .p80)

        // 4. 獨立性：調整介面縮放完全不影響閱讀文字大小
        appState.updatePreferences { $0.fontSize = .large }
        router.zoomInInterface() // 90%
        XCTAssertEqual(appState.interfaceZoom, .p90)
        XCTAssertEqual(appState.preferences.fontSize, .large)

        // 5. 重啟 App 後保留 90% 與「大」閱讀文字大小
        let (_, relaunchedState, relaunchedRouter) = try makeHost(dbPath: dbURL.path)
        XCTAssertEqual(relaunchedState.interfaceZoom, .p90)
        XCTAssertEqual(relaunchedState.preferences.fontSize, .large)
        XCTAssertTrue(relaunchedRouter.canResetInterfaceZoom)

        // 6. ⌘0 重設回 100% 後「實際大小」再度停用，且閱讀文字大小仍維持「大」
        relaunchedRouter.resetInterfaceZoom()
        XCTAssertEqual(relaunchedState.interfaceZoom, .p100)
        XCTAssertFalse(relaunchedRouter.canResetInterfaceZoom)
        XCTAssertEqual(relaunchedState.preferences.fontSize, .large)
    }

    func testLogicalViewportScalingAndRootShellRenderAcrossZoomLevels() throws {
        let (_, appState, _) = try makeHost(dbPath: ":memory:")
        appState.destination = .settings
        appState.selectedSettingsTab = .appearance

        let container = CGSize(width: 920, height: 620)
        for zoom in [InterfaceZoom.p80, .p100, .p130] {
            let logical = RootShellView.logicalViewportSize(containerSize: container, zoom: zoom)
            XCTAssertEqual(logical.width * CGFloat(zoom.scaleFactor), container.width, accuracy: 0.01)
            XCTAssertEqual(logical.height * CGFloat(zoom.scaleFactor), container.height, accuracy: 0.01)

            appState.setInterfaceZoom(zoom)
            let hosting = NSHostingView(rootView: RootShellView(appState: appState))
            hosting.frame = NSRect(origin: .zero, size: container)
            hosting.layoutSubtreeIfNeeded()
            hosting.displayIfNeeded()
            XCTAssertGreaterThan(hosting.bounds.width, 0)
            XCTAssertGreaterThan(hosting.bounds.height, 0)
        }
    }

    func testZoomMenuCommandsWorkDuringOnboardingWhileNavigationRemainsDisabled() throws {
        let (host, appState, router) = try makeHost(dbPath: ":memory:", onboardingPhase: .iconReveal)

        // 首次導覽期間開放縮放介面（⌘+／⌘-／⌘0）
        XCTAssertTrue(router.canZoomInInterface)
        XCTAssertTrue(router.canZoomOutInterface)
        XCTAssertFalse(router.canResetInterfaceZoom)

        router.zoomInInterface()
        XCTAssertEqual(appState.interfaceZoom, .p110)
        XCTAssertTrue(router.canResetInterfaceZoom)

        router.zoomOutInterface()
        router.zoomOutInterface()
        XCTAssertEqual(appState.interfaceZoom, .p90)

        router.resetInterfaceZoom()
        XCTAssertEqual(appState.interfaceZoom, .p100)
        XCTAssertFalse(router.canResetInterfaceZoom)

        // 同時維持導覽期間停用「匯入文章」與「前往四大主頁」防誤觸保護
        XCTAssertFalse(router.isMainNavigationEnabled)
        router.importArticle()
        router.goToVocab()
        router.goToMorphemeLibrary()
        router.goToQuiz()
        XCTAssertFalse(appState.isShowingImportArticleSheet)
        XCTAssertEqual(appState.destination, .articles)

        // 驗證導覽主畫面在 80% / 100% / 130% 縮放層級下皆能正常排版渲染
        let container = CGSize(width: 1140, height: 740)
        for zoom in [InterfaceZoom.p80, .p100, .p130] {
            appState.setInterfaceZoom(zoom)
            let hosting = NSHostingView(rootView: OnboardingPreviewHostView(host: host))
            hosting.frame = NSRect(origin: .zero, size: container)
            hosting.layoutSubtreeIfNeeded()
            hosting.displayIfNeeded()
            XCTAssertGreaterThan(hosting.bounds.width, 0)
            XCTAssertGreaterThan(hosting.bounds.height, 0)
        }
    }

    func testAllSheetsScaleLayoutSizeAcrossInterfaceZoomLevels() throws {
        let (_, appState, _) = try makeHost(dbPath: ":memory:")
        let previewSession = QuickPreviewSession(
            tagName: "期中考",
            items: [
                QuickPreviewCardItem(
                    lemma: "resilient",
                    displayForm: "resilient",
                    primaryPos: "adj.",
                    zhBrief: "有韌性的"
                )
            ]
        )
        appState.quickPreviewSession = previewSession

        func measureFittingSize<V: View>(_ view: V) -> CGSize {
            let hosting = NSHostingView(rootView: view)
            hosting.layoutSubtreeIfNeeded()
            return hosting.fittingSize
        }

        let sheetCases: [(String, CGFloat, () -> AnyView)] = [
            ("AddArticleSheet", 580, { AnyView(AddArticleSheet(appState: appState)) }),
            ("BatchImportSheetView", 540, {
                AnyView(BatchImportSheetView(
                    appState: appState,
                    onOpenVocabWithTag: { _ in },
                    onStartQuickPreview: { _ in },
                    onDismiss: {}
                ))
            }),
            ("QuickPreviewSheetView", 560, {
                AnyView(QuickPreviewSheetView(
                    appState: appState,
                    onFinish: { _ in },
                    onStartTagCram: { _ in }
                ))
            }),
            ("AIProviderConfigSheet", 550, {
                AnyView(AIProviderConfigSheet(
                    appState: appState,
                    palette: appState.palette,
                    provider: .google,
                    initialTargetQueue: .text,
                    allowProviderSwitching: true,
                    onDismiss: {}
                ))
            })
        ]

        for (name, baseWidth, makeSheet) in sheetCases {
            appState.setInterfaceZoom(.p80)
            let size80 = measureFittingSize(makeSheet())
            appState.setInterfaceZoom(.p100)
            let size100 = measureFittingSize(makeSheet())
            appState.setInterfaceZoom(.p130)
            let size130 = measureFittingSize(makeSheet())

            XCTAssertEqual(size100.width, baseWidth, accuracy: 2.0, "\(name) 100% 寬度不符")
            XCTAssertEqual(size80.width, baseWidth * 0.8, accuracy: 2.0, "\(name) 80% 寬度未同步縮放")
            XCTAssertEqual(size130.width, baseWidth * 1.3, accuracy: 2.0, "\(name) 130% 寬度未同步縮放")
            XCTAssertLessThan(size80.height, size100.height, "\(name) 80% 高度應小於 100%")
            XCTAssertGreaterThan(size130.height, size100.height, "\(name) 130% 高度應大於 100%")
        }
    }

    func testUnshiftedCommandEqualsShortcutMatchesZoomInOnly() {
        XCTAssertTrue(
            AppMenuCommandRouter.isUnshiftedZoomInKeyEquivalent(
                charactersIgnoringModifiers: "=",
                modifiers: [.command]
            )
        )
        XCTAssertFalse(
            AppMenuCommandRouter.isUnshiftedZoomInKeyEquivalent(
                charactersIgnoringModifiers: "=",
                modifiers: [.command, .shift]
            )
        )
        XCTAssertFalse(
            AppMenuCommandRouter.isUnshiftedZoomInKeyEquivalent(
                charactersIgnoringModifiers: "=",
                modifiers: [.command, .option]
            )
        )
        XCTAssertFalse(
            AppMenuCommandRouter.isUnshiftedZoomInKeyEquivalent(
                charactersIgnoringModifiers: "=",
                modifiers: []
            )
        )
        XCTAssertFalse(
            AppMenuCommandRouter.isUnshiftedZoomInKeyEquivalent(
                charactersIgnoringModifiers: "-",
                modifiers: [.command]
            )
        )
    }
}
