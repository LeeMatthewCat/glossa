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

    func testNativeVectorScalerAndRootShellRenderAcrossAllDestinationsAndZoomLevels() throws {
        let (_, appState, _) = try makeHost(dbPath: ":memory:")
        let article = try appState.service.importArticle(
            title: "Vector Scaling Check",
            rawBody: "Native vector layout keeps typography sharp at every zoom level."
        )
        appState.reloadAll()

        // 1. InterfaceScaler 100% 等同原值，80% / 130% 等比例縮放且對齊 0.5pt Retina 格線
        let s100 = InterfaceScaler(1.0)
        XCTAssertEqual(s100.pt(216), 216, accuracy: 0.001)
        XCTAssertEqual(s100.pt(12.5), 12.5, accuracy: 0.001)
        XCTAssertEqual(s100.fontSize(14), 14, accuracy: 0.001)

        let s80 = InterfaceScaler(CGFloat(InterfaceZoom.p80.scaleFactor))
        XCTAssertEqual(s80.pt(216), 173, accuracy: 0.001)
        XCTAssertEqual(s80.fontSize(14), 11.2, accuracy: 0.001)

        let s130 = InterfaceScaler(CGFloat(InterfaceZoom.p130.scaleFactor))
        XCTAssertEqual(s130.pt(216), 281, accuracy: 0.001)
        XCTAssertEqual((s130.pt(12.5) * 2).rounded(), s130.pt(12.5) * 2, accuracy: 0.001)
        XCTAssertEqual(s130.fontSize(14), 18.2, accuracy: 0.001)

        // 2. 所有主分頁在最小視窗（920×620）與 80% / 100% / 130% 下皆可正常排版渲染
        let destinations: [MainDestination] = [
            .articles,
            .reader(articleId: article.id),
            .vocab,
            .rootLibrary,
            .quiz,
            .settings
        ]
        let minWindow = CGSize(width: 920, height: 620)
        for zoom in [InterfaceZoom.p80, .p100, .p130] {
            appState.setInterfaceZoom(zoom)
            for destination in destinations {
                appState.destination = destination
                let hosting = NSHostingView(rootView: RootShellView(appState: appState))
                hosting.frame = NSRect(origin: .zero, size: minWindow)
                hosting.layoutSubtreeIfNeeded()
                hosting.displayIfNeeded()
                XCTAssertGreaterThan(hosting.bounds.width, 0)
                XCTAssertGreaterThan(hosting.bounds.height, 0)
            }
        }
    }

    func testNoOuterScaleEffectViewportOrSheetStretchRemains() throws {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: dir.appendingPathComponent("Package.swift").path) {
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path {
                XCTFail("Could not locate Package.swift")
                return
            }
            dir = parent
        }

        let filesToCheck = [
            "Sources/ReadingApp/Views/RootShellView.swift",
            "Sources/ReadingApp/Onboarding/OnboardingSandboxHost.swift",
            "Sources/ReadingApp/Onboarding/OnboardingAIPitchSheetView.swift",
            "Sources/ReadingApp/Views/Library/AddArticleSheet.swift",
            "Sources/ReadingApp/Views/Vocab/BatchImportSheetView.swift",
            "Sources/ReadingApp/Views/Vocab/QuickPreviewSheetView.swift",
            "Sources/ReadingApp/Views/Settings/AISettingsSectionView.swift"
        ]
        for relPath in filesToCheck {
            let content = try String(contentsOf: dir.appendingPathComponent(relPath), encoding: .utf8)
            XCTAssertFalse(content.contains("InterfaceScaledViewport"), "\(relPath) 不得殘留外層圖層拉伸 InterfaceScaledViewport")
            XCTAssertFalse(content.contains("interfaceZoomedSheet"), "\(relPath) 不得殘留外層圖層拉伸 interfaceZoomedSheet")
            XCTAssertFalse(content.contains("InterfaceScaledSheetLayout"), "\(relPath) 不得殘留外層圖層拉伸 InterfaceScaledSheetLayout")
            XCTAssertFalse(content.contains("preferences.interfaceZoom.scaleFactor"), "\(relPath) 應統一由共用環境讀取縮放倍率")
        }

        let onboardingFiles = [
            "Sources/ReadingApp/Onboarding/OnboardingLookupAndVocabViews.swift",
            "Sources/ReadingApp/Onboarding/OnboardingPhase43Views.swift",
            "Sources/ReadingApp/Onboarding/OnboardingTokenizedSentenceView.swift",
            "Sources/ReadingApp/Onboarding/OnboardingOfflineBlunderView.swift",
            "Sources/ReadingApp/Onboarding/OnboardingReaderStageView.swift",
            "Sources/ReadingApp/Onboarding/OnboardingPreviewRootView.swift"
        ]
        for relPath in onboardingFiles {
            let content = try String(contentsOf: dir.appendingPathComponent(relPath), encoding: .utf8)
            XCTAssertFalse(content.contains("interfaceScale == 1.0"), "\(relPath) 不得殘留雙軌縮放退回判斷")
            XCTAssertFalse(content.contains("var interfaceScale: CGFloat"), "\(relPath) 導覽視圖不得保留外部傳入縮放參數")
        }

        let scaleHelperContent = try String(
            contentsOf: dir.appendingPathComponent("Sources/ReadingApp/Theme/InterfaceScale.swift"),
            encoding: .utf8
        )
        XCTAssertFalse(scaleHelperContent.contains("func insets("), "InterfaceScale.swift 不得殘留未使用的 insets 工具宣告")
    }

    func testOfflineWebRendererCacheKeysDifferentiatePageZoomIndependentlyOfFontSize() {
        let key80 = OfflineRichSnapshotCache.cacheKey(
            mode: .mathBlock,
            theme: .paper,
            fontSize: 20,
            pageZoom: CGFloat(InterfaceZoom.p80.scaleFactor),
            source: "E = mc^2"
        )
        let key100 = OfflineRichSnapshotCache.cacheKey(
            mode: .mathBlock,
            theme: .paper,
            fontSize: 20,
            pageZoom: CGFloat(InterfaceZoom.p100.scaleFactor),
            source: "E = mc^2"
        )
        let key130 = OfflineRichSnapshotCache.cacheKey(
            mode: .mathBlock,
            theme: .paper,
            fontSize: 20,
            pageZoom: CGFloat(InterfaceZoom.p130.scaleFactor),
            source: "E = mc^2"
        )
        let keyLargeFont100 = OfflineRichSnapshotCache.cacheKey(
            mode: .mathBlock,
            theme: .paper,
            fontSize: 26,
            pageZoom: CGFloat(InterfaceZoom.p100.scaleFactor),
            source: "E = mc^2"
        )

        XCTAssertNotEqual(key80, key100)
        XCTAssertNotEqual(key100, key130)
        XCTAssertNotEqual(key100, keyLargeFont100)
        XCTAssertNotEqual(key130, keyLargeFont100)
    }

    func testSheetBoundsCapHeightSafelyOnThirteenInchLaptopAt130Percent() {
        let laptop13Visible = CGSize(width: 1280, height: 720)
        let short13Window = CGSize(width: 920, height: 620)
        let maxExpectedHeight = laptop13Visible.height - 84 // 636pt
        let maxExpectedShortHeight = short13Window.height - 84 // 536pt

        // 1. 驗證 availableSheetArea 不會高估偏矮視窗，也不會超出螢幕可見區
        XCTAssertEqual(
            InterfaceScaleLayout.availableSheetArea(hostWindowSize: short13Window, screenVisibleSize: laptop13Visible),
            short13Window
        )
        XCTAssertEqual(
            InterfaceScaleLayout.availableSheetArea(hostWindowSize: CGSize(width: 1220, height: 820), screenVisibleSize: laptop13Visible),
            CGSize(width: 1220, height: 720)
        )
        XCTAssertEqual(
            InterfaceScaleLayout.availableSheetArea(hostWindowSize: nil, screenVisibleSize: nil),
            InterfaceScaleLayout.defaultFallbackAvailableSize
        )

        let specs: [(String, CGFloat, CGFloat?, CGFloat?, CGFloat?)] = [
            ("AddArticleSheet", 580, 430, 540, 620),
            ("BatchImportSheetView", 540, 400, 530, 620),
            ("QuickPreviewSheetView", 560, 500, 500, 500),
            ("AIProviderConfigSheet", 550, 450, nil, 650),
            ("OnboardingAIPitchSheetView", 520, nil, nil, 620)
        ]

        for (name, baseW, baseMinH, baseIdealH, baseMaxH) in specs {
            let b80 = InterfaceScaleLayout.sheetBounds(
                baseWidth: baseW,
                baseMinHeight: baseMinH,
                baseIdealHeight: baseIdealH,
                baseMaxHeight: baseMaxH,
                scale: CGFloat(InterfaceZoom.p80.scaleFactor),
                availableSize: laptop13Visible
            )
            let b100 = InterfaceScaleLayout.sheetBounds(
                baseWidth: baseW,
                baseMinHeight: baseMinH,
                baseIdealHeight: baseIdealH,
                baseMaxHeight: baseMaxH,
                scale: CGFloat(InterfaceZoom.p100.scaleFactor),
                availableSize: laptop13Visible
            )
            let b130 = InterfaceScaleLayout.sheetBounds(
                baseWidth: baseW,
                baseMinHeight: baseMinH,
                baseIdealHeight: baseIdealH,
                baseMaxHeight: baseMaxH,
                scale: CGFloat(InterfaceZoom.p130.scaleFactor),
                availableSize: laptop13Visible
            )
            let b130Short = InterfaceScaleLayout.sheetBounds(
                baseWidth: baseW,
                baseMinHeight: baseMinH,
                baseIdealHeight: baseIdealH,
                baseMaxHeight: baseMaxH,
                scale: CGFloat(InterfaceZoom.p130.scaleFactor),
                availableSize: short13Window
            )

            XCTAssertEqual(b80.width, (baseW * 0.8).rounded(), "\(name) 80% 寬度應等比例縮小")
            XCTAssertEqual(b100.width, baseW, "\(name) 100% 寬度應維持原值")
            XCTAssertEqual(b130.width, (baseW * 1.3).rounded(), "\(name) 130% 寬度應等比例放大")
            XCTAssertLessThanOrEqual(b130.width, laptop13Visible.width - 64, "\(name) 130% 寬度不得超出 13 吋螢幕")
            XCTAssertLessThanOrEqual(b130.maxHeight, maxExpectedHeight, "\(name) 130% 最大高度須受 13 吋可用高度上限保護")
            XCTAssertLessThanOrEqual(b130Short.width, short13Window.width - 64, "\(name) 130% 在偏矮視窗不得超出寬度上限")
            XCTAssertLessThanOrEqual(b130Short.maxHeight, maxExpectedShortHeight, "\(name) 130% 在偏矮視窗須受高度上限保護")
            if let minH = b130.minHeight {
                XCTAssertLessThanOrEqual(minH, b130.maxHeight, "\(name) 130% 最小高度不得超過最大高度")
            }
            if let minH = b130Short.minHeight {
                XCTAssertLessThanOrEqual(minH, b130Short.maxHeight, "\(name) 130% 偏矮視窗最小高度不得超過最大高度")
            }
        }
    }

    func testZoomMenuCommandsWorkDuringOnboardingWhileNavigationRemainsDisabled() throws {
        // 1. 導覽期間除步驟 ②（.interfaceZoomSelection）外，所有階段皆鎖住縮放快捷鍵且不改動偏好
        let lockedPhases: [OnboardingPhase] = [
            .iconReveal,
            .morphToReader,
            .focusTranslateDemo,
            .themeSelection,
            .fontSizeSelection,
            .voiceSelection,
            .closingNoteDemo,
            .phase41CompletedHold,
            .interactiveTranslatePrompt,
            .vocabLookupAndLibraryDemo,
            .manualPhraseExpandDemo,
            .aiTranslationPitchDemo,
            .aiOutcomeShowcase,
            .properNounDemo,
            .coreferenceDemo,
            .outroShowcase,
            .transitioningToMainApp
        ]
        for phase in lockedPhases {
            let (lockedHost, lockedState, lockedRouter) = try makeHost(dbPath: ":memory:", onboardingPhase: phase)
            lockedHost.controller.selectInterfaceZoom(.p110)
            XCTAssertFalse(lockedRouter.isInterfaceZoomShortcutEnabled, "\(phase) 應鎖定縮放快捷鍵")
            XCTAssertFalse(lockedRouter.canZoomInInterface, "\(phase) canZoomInInterface 應為 false")
            XCTAssertFalse(lockedRouter.canZoomOutInterface, "\(phase) canZoomOutInterface 應為 false")
            XCTAssertFalse(lockedRouter.canResetInterfaceZoom, "\(phase) canResetInterfaceZoom 應為 false")

            lockedRouter.zoomInInterface()
            lockedRouter.zoomOutInterface()
            lockedRouter.resetInterfaceZoom()
            XCTAssertTrue(
                lockedRouter.handleUnshiftedZoomInKeyEvent(charactersIgnoringModifiers: "=", modifiers: .command),
                "\(phase) 應攔截未按 Shift 的 ⌘= 不往下傳遞"
            )
            XCTAssertEqual(lockedHost.controller.selectedInterfaceZoom, .p110, "\(phase) 不應改動導覽縮放")
            XCTAssertEqual(lockedState.interfaceZoom, .p100, "\(phase) 不應寫入主程式偏好")
        }

        // 2. 僅步驟 ② 開放縮放快捷鍵，依導覽當前縮放值計算且不提早寫回主程式偏好／SQLite
        let (step2Host, step2State, step2Router) = try makeHost(dbPath: ":memory:", onboardingPhase: .interfaceZoomSelection)
        XCTAssertTrue(step2Router.isInterfaceZoomShortcutEnabled)
        XCTAssertTrue(step2Router.canZoomInInterface)
        XCTAssertTrue(step2Router.canZoomOutInterface)
        XCTAssertFalse(step2Router.canResetInterfaceZoom)

        step2Router.zoomInInterface()
        XCTAssertEqual(step2Host.controller.selectedInterfaceZoom, .p110)
        XCTAssertEqual(step2State.interfaceZoom, .p100, "步驟 ② 快捷鍵不可提前寫入主程式偏好")
        XCTAssertTrue(step2Router.canResetInterfaceZoom)

        step2Router.zoomOutInterface()
        step2Router.zoomOutInterface()
        XCTAssertEqual(step2Host.controller.selectedInterfaceZoom, .p90)
        XCTAssertEqual(step2State.interfaceZoom, .p100)

        // 先用 UI 選到 120% 再按未按 Shift 的 ⌘=，必須從 120% 升至 130%，而非被主程式 100% 拉回 110%
        step2Host.controller.selectInterfaceZoom(.p120)
        XCTAssertTrue(step2Router.handleUnshiftedZoomInKeyEvent(charactersIgnoringModifiers: "=", modifiers: .command))
        XCTAssertEqual(step2Host.controller.selectedInterfaceZoom, .p130)
        XCTAssertEqual(step2State.interfaceZoom, .p100)

        step2Router.resetInterfaceZoom()
        XCTAssertEqual(step2Host.controller.selectedInterfaceZoom, .p100)
        XCTAssertEqual(step2State.interfaceZoom, .p100)
        XCTAssertFalse(step2Router.canResetInterfaceZoom)

        // 同時維持導覽期間停用「匯入文章」與「前往四大主頁」防誤觸保護
        XCTAssertFalse(step2Router.isMainNavigationEnabled)
        step2Router.importArticle()
        step2Router.goToVocab()
        step2Router.goToMorphemeLibrary()
        step2Router.goToQuiz()
        XCTAssertFalse(step2State.isShowingImportArticleSheet)
        XCTAssertEqual(step2State.destination, .articles)

        // 驗證導覽主畫面在 80% / 100% / 130% 縮放層級下皆能正常排版渲染
        let container = CGSize(width: 1140, height: 740)
        for zoom in [InterfaceZoom.p80, .p100, .p130] {
            step2Host.controller.selectInterfaceZoom(zoom)
            let hosting = NSHostingView(rootView: OnboardingPreviewHostView(host: step2Host))
            hosting.frame = NSRect(origin: .zero, size: container)
            hosting.layoutSubtreeIfNeeded()
            hosting.displayIfNeeded()
            XCTAssertGreaterThan(hosting.bounds.width, 0)
            XCTAssertGreaterThan(hosting.bounds.height, 0)
        }

        // 3. 進入正式主畫面後恢復全 App 自由縮放與偏好持久化
        let (_, mainState, mainRouter) = try makeHost(dbPath: ":memory:", onboardingPhase: .enteredMainApp)
        XCTAssertTrue(mainRouter.isInterfaceZoomShortcutEnabled)
        mainRouter.zoomInInterface()
        XCTAssertEqual(mainState.interfaceZoom, .p110)
        XCTAssertTrue(mainRouter.handleUnshiftedZoomInKeyEvent(charactersIgnoringModifiers: "=", modifiers: .command))
        XCTAssertEqual(mainState.interfaceZoom, .p120)
        mainRouter.zoomOutInterface()
        XCTAssertEqual(mainState.interfaceZoom, .p110)
        mainRouter.resetInterfaceZoom()
        XCTAssertEqual(mainState.interfaceZoom, .p100)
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

        struct LiveZoomHost<Content: View>: View {
            @Bindable var appState: AppState
            let content: () -> Content

            var body: some View {
                content()
                    .interfaceZoomEnvironment(appState.interfaceZoom)
            }
        }

        let short13Window = CGSize(width: 920, height: 620)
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
            }),
            ("OnboardingAIPitchSheetView", 520, {
                AnyView(OnboardingAIPitchSheetView(
                    selectedProvider: .google,
                    apiKeyDraft: .constant(""),
                    customBaseURLDraft: .constant(""),
                    isVerifying: false,
                    errorMessage: nil,
                    palette: appState.palette,
                    availableSize: short13Window,
                    onSelectProvider: { _ in },
                    onVerifyAndConnect: {},
                    onDeclineOffline: {}
                ))
            })
        ]

        // 驗證已開啟狀態下即時切換縮放（100% -> 130% -> 80% -> 100%）會同步更新面板尺寸且遵守高度上限
        for (name, baseWidth, makeSheet) in sheetCases {
            appState.setInterfaceZoom(.p100)
            let hosting = NSHostingView(rootView: LiveZoomHost(appState: appState, content: makeSheet))
            hosting.layoutSubtreeIfNeeded()
            let size100 = hosting.fittingSize

            appState.setInterfaceZoom(.p130)
            hosting.layoutSubtreeIfNeeded()
            let size130 = hosting.fittingSize

            appState.setInterfaceZoom(.p80)
            hosting.layoutSubtreeIfNeeded()
            let size80 = hosting.fittingSize

            appState.setInterfaceZoom(.p100)
            hosting.layoutSubtreeIfNeeded()
            let sizeReset = hosting.fittingSize

            XCTAssertEqual(size100.width, baseWidth, accuracy: 2.0, "\(name) 100% 寬度不符")
            XCTAssertEqual(size80.width, (baseWidth * 0.8).rounded(), accuracy: 2.0, "\(name) 80% 寬度未即時縮小")
            XCTAssertEqual(size130.width, (baseWidth * 1.3).rounded(), accuracy: 2.0, "\(name) 130% 寬度未即時放大")
            XCTAssertEqual(sizeReset.width, baseWidth, accuracy: 2.0, "\(name) ⌘0 重設後寬度未還原")
            XCTAssertLessThan(size80.height, size130.height, "\(name) 80% 高度應小於 130%")
            if name == "OnboardingAIPitchSheetView" {
                XCTAssertLessThanOrEqual(size130.height, short13Window.height - 84 + 1, "\(name) 130% 在偏矮 13 吋視窗不得超出安全高度上限")
            } else {
                XCTAssertLessThan(size80.height, size100.height, "\(name) 80% 高度應小於 100%")
                XCTAssertGreaterThan(size130.height, size100.height, "\(name) 130% 高度應大於 100%")
            }
        }
    }

    func testOnboardingAIPitchSheetHugsContentHeightAndCapsOnShortWindow() throws {
        let (_, appState, _) = try makeHost(dbPath: ":memory:")
        let tallWindow = CGSize(width: 1140, height: 740)
        let shortWindow = CGSize(width: 920, height: 620)

        let tallHosting = NSHostingView(
            rootView: OnboardingAIPitchSheetView(
                selectedProvider: .google,
                apiKeyDraft: .constant(""),
                customBaseURLDraft: .constant(""),
                isVerifying: false,
                errorMessage: nil,
                palette: appState.palette,
                availableSize: tallWindow,
                onSelectProvider: { _ in },
                onVerifyAndConnect: {},
                onDeclineOffline: {}
            )
            .interfaceZoomEnvironment(.p100)
        )
        tallHosting.layoutSubtreeIfNeeded()
        XCTAssertLessThan(tallHosting.fittingSize.height, 520, "100% 縮放寬敞視窗下 AI 表單應緊貼內容，不應撐滿 620pt 留出上下大塊空白")
        XCTAssertGreaterThan(tallHosting.fittingSize.height, 260)

        let short130Hosting = NSHostingView(
            rootView: OnboardingAIPitchSheetView(
                selectedProvider: .openaiCompatible,
                apiKeyDraft: .constant(""),
                customBaseURLDraft: .constant("http://localhost:11434/v1"),
                isVerifying: false,
                errorMessage: nil,
                palette: appState.palette,
                availableSize: shortWindow,
                onSelectProvider: { _ in },
                onVerifyAndConnect: {},
                onDeclineOffline: {}
            )
            .interfaceZoomEnvironment(.p130)
        )
        short130Hosting.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(short130Hosting.fittingSize.height, shortWindow.height - 84 + 1)
    }

    func testOnboardingEquatableViewsFollowEnvironmentScaleAndSupportLocal100Lock() throws {
        let palette = ThemePalette.forTheme(.paper)
        let (_, appState, _) = try makeHost(dbPath: ":memory:")

        struct EquatableScaleProbeView: View {
            @Bindable var appState: AppState
            let palette: ThemePalette
            let lockLocal100: Bool

            var body: some View {
                VStack(alignment: .leading, spacing: 8) {
                    OnboardingKeycapBadge(label: "T", caption: "展開中文翻譯", isHighlighted: true, palette: palette)
                        .equatable()
                    OnboardingWarmCalloutCard(
                        systemImage: "sparkles",
                        title: "語境翻譯",
                        detail: "確認 Equatable 導覽元件只讀取共用環境倍率。",
                        palette: palette
                    )
                    .equatable()
                }
                .environment(\.interfaceScale, lockLocal100 ? 1.0 : CGFloat(appState.interfaceZoom.scaleFactor))
            }
        }

        appState.setInterfaceZoom(.p100)
        let dynamicHost = NSHostingView(rootView: EquatableScaleProbeView(appState: appState, palette: palette, lockLocal100: false))
        dynamicHost.layoutSubtreeIfNeeded()
        let dynamic100 = dynamicHost.fittingSize

        appState.setInterfaceZoom(.p130)
        dynamicHost.layoutSubtreeIfNeeded()
        let dynamic130 = dynamicHost.fittingSize

        appState.setInterfaceZoom(.p80)
        dynamicHost.layoutSubtreeIfNeeded()
        let dynamic80 = dynamicHost.fittingSize

        XCTAssertGreaterThan(dynamic130.width, dynamic100.width, "Equatable 導覽元件應即時隨環境縮放放大")
        XCTAssertLessThan(dynamic80.width, dynamic100.width, "Equatable 導覽元件應即時隨環境縮放縮小")

        // 刻意在 130% 外層下將局部鎖定為 100%，不得被誤改回外層倍率
        appState.setInterfaceZoom(.p130)
        let lockedHost = NSHostingView(
            rootView: EquatableScaleProbeView(appState: appState, palette: palette, lockLocal100: true)
                .interfaceZoomEnvironment(.p130)
        )
        lockedHost.layoutSubtreeIfNeeded()
        let lockedSize = lockedHost.fittingSize
        XCTAssertEqual(lockedSize.width, dynamic100.width, accuracy: 1.5, "局部鎖定 100% 應維持 100% 尺寸")
        XCTAssertEqual(lockedSize.height, dynamic100.height, accuracy: 1.5, "局部鎖定 100% 應維持 100% 高度")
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
