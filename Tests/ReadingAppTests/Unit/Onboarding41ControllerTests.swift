import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

@MainActor
private final class FakeOnboardingSpeechSynthesizer: SpeechSynthesizing {
    struct SpeakCall: Equatable {
        let text: String
        let rate: SpeechRate
    }

    private(set) var isSpeaking: Bool = false
    private(set) var currentText: String? = nil
    var speechRate: SpeechRate = .standard
    var onSpeakingStateChanged: (@MainActor (Bool) -> Void)? = nil

    private(set) var events: [String] = []
    private(set) var speakCalls: [SpeakCall] = []
    private(set) var stopCallCount: Int = 0

    func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if isSpeaking {
            stopCallCount += 1
            events.append("stop")
        }
        isSpeaking = true
        currentText = trimmed
        speakCalls.append(SpeakCall(text: trimmed, rate: speechRate))
        events.append("speak:\(speechRate.rawValue)")
        onSpeakingStateChanged?(true)
    }

    func toggleSpeak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if isSpeaking && currentText == trimmed {
            stop()
        } else {
            speak(trimmed)
        }
    }

    func stop() {
        stopCallCount += 1
        events.append("stop")
        isSpeaking = false
        currentText = nil
        onSpeakingStateChanged?(false)
    }

    func simulatePlaybackFinished() {
        isSpeaking = false
        currentText = nil
        onSpeakingStateChanged?(false)
    }
}

/// Phase 4-1 導覽狀態機與朗讀接縫單元測試（覆蓋 #93、#94、#95）。
@MainActor
final class Onboarding41ControllerTests: XCTestCase {

    // MARK: - #93 骨架、固定文章順序與開場 6 拍防快轉

    func testOnboardingPreviewLaunchIdentityIsIsolatedFromProductionAndSandbox() {
        XCTAssertEqual(OnboardingPreviewLaunch.appDisplayName, "Glossa 導覽預覽")
        XCTAssertEqual(OnboardingPreviewLaunch.bundleIdentifier, "local.glossa.onboarding-preview")
        XCTAssertNotEqual(OnboardingPreviewLaunch.bundleIdentifier, "local.glossa.app")
        XCTAssertNotEqual(OnboardingPreviewLaunch.bundleIdentifier, DevSandbox.bundleIdentifier)
        XCTAssertEqual(OnboardingPreviewLaunch.environmentKey, "GLOSSA_ONBOARDING_PREVIEW")
    }

    func testArticleFixtureOrderAndContentMatchSpec() {
        let units = OnboardingArticleFixture.allUnits
        XCTAssertEqual(OnboardingArticleFixture.phase41Units.count, 7, "Phase 4-1 應為 1 句標題 + 1 句首句試聽 + 4 句作者的話 + 1 句設定結語")
        XCTAssertEqual(OnboardingArticleFixture.phase42Units.count, 4, "Phase 4-2 應接續 4 句文章內核心功能教學")
        XCTAssertEqual(OnboardingArticleFixture.phase43Units.count, 2, "Phase 4-3 應接續 2 句進階 AI 閱讀輔助導覽")
        XCTAssertEqual(units.count, 13, "完整導覽文章應為 4-1（7 句）+ 4-2（4 句）+ 4-3（2 句）共 13 句")
        XCTAssertTrue(units[0].isTitle)
        XCTAssertEqual(units[0].text, "Welcome to Glossa. Learn English naturally through reading.")
        XCTAssertEqual(OnboardingArticleFixture.titleTranslationZh, "歡迎使用 Glossa，從閱讀中自然學會英文！")

        XCTAssertFalse(units[1].isTitle)
        XCTAssertEqual(units[1].text, "Deep reading rewards patience, one clear sentence at a time.")
        XCTAssertEqual(OnboardingArticleFixture.speechAuditionSentence, units[1].text)

        XCTAssertTrue(units[2].text.contains("LeeMatthewCat"))
        XCTAssertTrue(units[3].text.contains("sparked"))
        XCTAssertTrue(units[4].text.contains("vibecoding"))
        XCTAssertTrue(units[5].text.contains("Glossa"))

        XCTAssertEqual(units[6].text, OnboardingArticleFixture.closingSentenceEnglish)
        XCTAssertEqual(OnboardingArticleFixture.closingSentenceTranslationZh, "後悔了嗎？之後還可以到設定裡改喔！")

        // 確認文章內含柔和螢光筆與專有名詞預覽標記
        let allHighlightKinds = Set(units.flatMap { $0.highlights.map(\.kind) })
        XCTAssertTrue(allHighlightKinds.contains(.unknown))
        XCTAssertTrue(allHighlightKinds.contains(.learning))
        XCTAssertTrue(allHighlightKinds.contains(.properNoun))
    }

    func testIntroSequenceProgressesInOrderAndBlocksFastForwardWhileHidingSidebarAndCursor() {
        let speech = FakeOnboardingSpeechSynthesizer()
        let controller = OnboardingController(speechService: speech)

        XCTAssertEqual(controller.phase, .iconReveal)
        XCTAssertTrue(controller.phase.isIntroSequence)
        XCTAssertFalse(controller.isLeftSidebarVisible)
        XCTAssertTrue(controller.isCursorHidden)
        XCTAssertFalse(controller.isSkipAvailable, "開場與外觀設定階段皆不可略過")

        // 開場階段點擊畫面或按 Space / Enter 不得快轉
        controller.handleIntroTapOrConfirmKey()
        XCTAssertEqual(controller.phase, .iconReveal)
        XCTAssertFalse(controller.isLeftSidebarVisible)

        // 禁止在開場階段直接跳入設定步驟
        controller.jumpToSettingsStep(.themeSelection)
        XCTAssertEqual(controller.phase, .iconReveal)

        // 時間軸推進：iconReveal -> morphToReader -> focusTranslateDemo -> themeSelection
        controller.advanceIntroPhase()
        XCTAssertEqual(controller.phase, .morphToReader)
        XCTAssertFalse(controller.isLeftSidebarVisible)
        XCTAssertTrue(controller.isCursorHidden)
        XCTAssertFalse(controller.isSkipAvailable)
        controller.handleIntroTapOrConfirmKey()
        XCTAssertEqual(controller.phase, .morphToReader)

        controller.advanceIntroPhase()
        XCTAssertEqual(controller.phase, .focusTranslateDemo)
        XCTAssertFalse(controller.isLeftSidebarVisible)
        XCTAssertTrue(controller.isCursorHidden)
        XCTAssertFalse(controller.isSkipAvailable)
        XCTAssertEqual(controller.focusedUnitIndex, 0)
        controller.handleIntroTapOrConfirmKey()
        XCTAssertEqual(controller.phase, .focusTranslateDemo)

        // 標題翻譯在點擊動畫拍後展開，並於進入主題設定時恢復鼠標（但仍不可略過）
        controller.applyIntroBeat(.titleTranslationExpanded)
        XCTAssertTrue(controller.isTitleTranslationVisible)

        controller.advanceIntroPhase()
        XCTAssertEqual(controller.phase, .themeSelection)
        XCTAssertTrue(controller.isLeftSidebarVisible)
        XCTAssertFalse(controller.isCursorHidden)
        XCTAssertFalse(controller.isSkipAvailable, "外觀與語速設定非教學階段，仍不顯示略過")
        XCTAssertTrue(controller.isTitleTranslationVisible)
    }

    func testSkipIsBlockedUntilClosingNoteTranslationFinishesAndCursorReappears() {
        let speech = FakeOnboardingSpeechSynthesizer()
        let controller = OnboardingController(speechService: speech)

        // 開場期間不可略過
        controller.skip()
        XCTAssertEqual(controller.phase, .iconReveal)
        XCTAssertFalse(controller.didSkip)

        // 主題／縮放／字級／語音設定期間同樣不可略過
        let settingsController = OnboardingController(speechService: speech, initialPhase: .themeSelection)
        XCTAssertFalse(settingsController.isSkipAvailable)
        settingsController.skip()
        XCTAssertEqual(settingsController.phase, .themeSelection)
        XCTAssertFalse(settingsController.didSkip)

        // 進入收尾翻譯運鏡期間：隱藏鼠標、略過同步隱藏
        settingsController.goToNextSettingsStep() // interfaceZoom
        XCTAssertEqual(settingsController.phase, .interfaceZoomSelection)
        settingsController.goToNextSettingsStep() // fontSize
        XCTAssertEqual(settingsController.phase, .fontSizeSelection)
        settingsController.goToNextSettingsStep() // voice
        XCTAssertEqual(settingsController.phase, .voiceSelection)
        settingsController.finish()
        XCTAssertEqual(settingsController.phase, .closingNoteDemo)
        XCTAssertTrue(settingsController.isCursorHidden)
        XCTAssertFalse(settingsController.isSkipAvailable)
        settingsController.skip()
        XCTAssertFalse(settingsController.didSkip)

        // 帶過作者 4 句 → 聚焦結語句 → 按下翻譯展開中文 → 完成後鼠標恢復且略過浮現
        settingsController.applyClosingBeat(.glidingUnit2)
        XCTAssertEqual(settingsController.focusedUnitIndex, 2)
        settingsController.applyClosingBeat(.glidingUnit3)
        XCTAssertEqual(settingsController.focusedUnitIndex, 3)
        settingsController.applyClosingBeat(.glidingUnit4)
        XCTAssertEqual(settingsController.focusedUnitIndex, 4)
        settingsController.applyClosingBeat(.glidingUnit5)
        XCTAssertEqual(settingsController.focusedUnitIndex, 5)
        settingsController.applyClosingBeat(.focusedClosingUnit)
        XCTAssertEqual(settingsController.focusedUnitIndex, 6)
        settingsController.applyClosingBeat(.translationExpanded)
        XCTAssertTrue(settingsController.isClosingTranslationVisible)

        settingsController.completeClosingDemo()
        XCTAssertEqual(settingsController.phase, .phase41CompletedHold)
        XCTAssertFalse(settingsController.isCursorHidden)
        XCTAssertFalse(settingsController.isSkipAvailable, "略過按鈕僅於專有名詞與指代釐清階段顯示")
        XCTAssertEqual(settingsController.focusedUnitIndex, 6)

        settingsController.skip()
        XCTAssertFalse(settingsController.didSkip)
        XCTAssertEqual(settingsController.phase, .phase41CompletedHold)
        XCTAssertFalse(settingsController.isSkipAvailable)
        XCTAssertEqual(settingsController.focusedUnitIndex, 6)
    }

    // MARK: - #94 左側滑出設定欄：步驟 ① 外觀主題與步驟 ② 閱讀字級

    func testSidebarVisibilityAndThemeAndFontSizeSelectionPersistAcrossNavigation() {
        let speech = FakeOnboardingSpeechSynthesizer()
        let controller = OnboardingController(speechService: speech, initialPhase: .themeSelection)

        XCTAssertTrue(controller.isLeftSidebarVisible)
        XCTAssertEqual(controller.selectedTheme, .paper)
        XCTAssertEqual(controller.selectedFontSize, .standard)

        // 步驟 ① 切換外觀主題即時生效
        controller.selectTheme(.dark)
        XCTAssertEqual(controller.selectedTheme, .dark)
        XCTAssertEqual(controller.palette.colorScheme, .dark)

        controller.selectTheme(.light)
        XCTAssertEqual(controller.selectedTheme, .light)
        XCTAssertEqual(controller.palette.colorScheme, .light)

        // 前進到步驟 ② 整體介面縮放 → 步驟 ③ 閱讀字級
        controller.goToNextSettingsStep()
        XCTAssertEqual(controller.phase, .interfaceZoomSelection)
        XCTAssertEqual(controller.phase.settingsStepIndex, 2)
        XCTAssertTrue(controller.isLeftSidebarVisible)
        controller.selectInterfaceZoom(.p120)
        XCTAssertEqual(controller.selectedInterfaceZoom, .p120)

        controller.goToNextSettingsStep()
        XCTAssertEqual(controller.phase, .fontSizeSelection)
        XCTAssertEqual(controller.phase.settingsStepIndex, 3)
        XCTAssertTrue(controller.isLeftSidebarVisible)

        controller.selectFontSize(.xlarge)
        XCTAssertEqual(controller.selectedFontSize, .xlarge)
        XCTAssertEqual(controller.selectedFontSize.bodyFontSize, 26)

        // 回頭到步驟 ② → 步驟 ① 再透過進度條跳到步驟 ③，先前選擇必須保留
        controller.goToPreviousSettingsStep()
        XCTAssertEqual(controller.phase, .interfaceZoomSelection)
        XCTAssertEqual(controller.selectedInterfaceZoom, .p120)
        controller.goToPreviousSettingsStep()
        XCTAssertEqual(controller.phase, .themeSelection)
        XCTAssertEqual(controller.selectedTheme, .light)
        XCTAssertEqual(controller.selectedInterfaceZoom, .p120)
        XCTAssertEqual(controller.selectedFontSize, .xlarge)

        controller.jumpToSettingsStep(.fontSizeSelection)
        XCTAssertEqual(controller.phase, .fontSizeSelection)
        XCTAssertEqual(controller.selectedTheme, .light)
        XCTAssertEqual(controller.selectedInterfaceZoom, .p120)
        XCTAssertEqual(controller.selectedFontSize, .xlarge)
    }

    // MARK: - #95 步驟 ③ 朗讀語速設定、語音生命週期與完成摘要

    func testSpeechRateStepFocusesFirstBodySentenceAndAuditionsAtSelectedRate() {
        let speech = FakeOnboardingSpeechSynthesizer()
        let controller = OnboardingController(speechService: speech, initialPhase: .fontSizeSelection)

        controller.goToNextSettingsStep()
        XCTAssertEqual(controller.phase, .speechRateSelection)
        XCTAssertTrue(controller.isLeftSidebarVisible)
        XCTAssertEqual(controller.focusedUnitIndex, 1, "進入步驟 ③ 應自動聚焦正文第 1 句")

        // 點選「快速」立即以 .fast 朗讀正文第 1 句
        controller.selectSpeechRateAndAudition(.fast)
        XCTAssertEqual(controller.selectedSpeechRate, .fast)
        XCTAssertTrue(controller.isSpeaking)
        XCTAssertEqual(speech.speakCalls.count, 1)
        XCTAssertEqual(speech.speakCalls[0].text, OnboardingArticleFixture.speechAuditionSentence)
        XCTAssertEqual(speech.speakCalls[0].rate, .fast)

        // 重複點選另一語速檔位，須先停再播並切換倍率
        controller.selectSpeechRateAndAudition(.slow)
        XCTAssertEqual(controller.selectedSpeechRate, .slow)
        XCTAssertTrue(controller.isSpeaking)
        XCTAssertEqual(speech.speakCalls.count, 2)
        XCTAssertEqual(speech.speakCalls[1].rate, .slow)
        XCTAssertEqual(speech.events, ["stop", "speak:fast", "stop", "speak:slow"])

        // 切換「停止／試聽」按鈕可中斷與重播
        controller.toggleSpeechAudition()
        XCTAssertFalse(controller.isSpeaking)
        controller.toggleSpeechAudition()
        XCTAssertTrue(controller.isSpeaking)
        XCTAssertEqual(speech.speakCalls.last?.rate, .slow)

        // 模擬朗讀自然結束時同步狀態
        speech.simulatePlaybackFinished()
        XCTAssertFalse(controller.isSpeaking)

        // 切回步驟 ② 時焦點卡片回到標題（0），再切回步驟 ③ 再次移至正文第 1 句（1）
        controller.goToPreviousSettingsStep()
        XCTAssertEqual(controller.focusedUnitIndex, 0)
        controller.goToNextSettingsStep()
        XCTAssertEqual(controller.focusedUnitIndex, 1)
    }

    func testLeavingSpeechStepFinishSkipOrWindowCloseImmediatelyStopsSpeech() {
        // 1. 回到上一步時立刻停止朗讀
        do {
            let speech = FakeOnboardingSpeechSynthesizer()
            let controller = OnboardingController(speechService: speech, initialPhase: .speechRateSelection)
            controller.selectSpeechRateAndAudition(.slightlyFast)
            XCTAssertTrue(controller.isSpeaking)

            controller.goToPreviousSettingsStep()
            XCTAssertEqual(controller.phase, .fontSizeSelection)
            XCTAssertFalse(controller.isSpeaking)
            XCTAssertEqual(speech.events.last, "stop")
        }

        // 2. 透過進度點跳到主題步驟時立刻停止朗讀
        do {
            let speech = FakeOnboardingSpeechSynthesizer()
            let controller = OnboardingController(speechService: speech, initialPhase: .speechRateSelection)
            controller.selectSpeechRateAndAudition(.standard)

            controller.jumpToSettingsStep(.themeSelection)
            XCTAssertEqual(controller.phase, .themeSelection)
            XCTAssertFalse(controller.isSpeaking)
            XCTAssertEqual(speech.events.last, "stop")
        }

        // 3. 完成設定時停止朗讀、收起側邊欄並進入收尾翻譯運鏡，完成後保留設定
        do {
            let speech = FakeOnboardingSpeechSynthesizer()
            let controller = OnboardingController(speechService: speech, initialPhase: .speechRateSelection)
            controller.selectTheme(.dark)
            controller.selectFontSize(.large)
            controller.selectSpeechRateAndAudition(.slightlySlow)

            controller.finish()
            XCTAssertEqual(controller.phase, .closingNoteDemo)
            XCTAssertFalse(controller.didSkip)
            XCTAssertFalse(controller.isLeftSidebarVisible)
            XCTAssertFalse(controller.isSpeaking)
            XCTAssertTrue(controller.isCursorHidden)

            controller.completeClosingDemo()
            XCTAssertEqual(controller.phase, .phase41CompletedHold)
            XCTAssertFalse(controller.isCursorHidden)
            XCTAssertFalse(controller.isSkipAvailable)
            XCTAssertEqual(controller.selectedTheme, .dark)
            XCTAssertEqual(controller.selectedFontSize, .large)
            XCTAssertEqual(controller.selectedSpeechRate, .slightlySlow)
        }

        // 4. 關閉視窗時停止朗讀
        do {
            let speech = FakeOnboardingSpeechSynthesizer()
            let controller = OnboardingController(speechService: speech, initialPhase: .speechRateSelection)
            controller.selectSpeechRateAndAudition(.fast)

            controller.handleWindowCloseOrDisappear()
            XCTAssertFalse(controller.isSpeaking)
            XCTAssertEqual(speech.events.last, "stop")
        }
    }

    func testReplayFromCompletedResetsToIntroStartAndStopsSpeech() {
        let speech = FakeOnboardingSpeechSynthesizer()
        let controller = OnboardingController(speechService: speech, initialPhase: .speechRateSelection)
        controller.selectTheme(.dark)
        controller.finish()
        controller.completeClosingDemo()
        XCTAssertEqual(controller.phase, .phase41CompletedHold)

        let initialGeneration = controller.replayGeneration
        controller.replayFromBeginning()

        XCTAssertEqual(controller.phase, .iconReveal)
        XCTAssertEqual(controller.introBeat, .iconCentered)
        XCTAssertEqual(controller.closingBeat, .idle)
        XCTAssertFalse(controller.isLeftSidebarVisible)
        XCTAssertFalse(controller.isTitleTranslationVisible)
        XCTAssertFalse(controller.isClosingTranslationVisible)
        XCTAssertFalse(controller.didSkip)
        XCTAssertEqual(controller.replayGeneration, initialGeneration + 1)
    }

    func testFlatIconLayersLoadFromSingleSourceAndAllPhasesRenderCleanly() {
        for layerName in OnboardingFlatIconAssetLoader.requiredLayerNames {
            let image = OnboardingFlatIconAssetLoader.image(named: layerName)
            XCTAssertNotNil(image, "應能載入平面分層向量圖標：\(layerName)")
            XCTAssertGreaterThan(image?.size.width ?? 0, 0)
        }

        NSApplication.shared.setActivationPolicy(.prohibited)
        let host = NSHostingView(rootView: AnyView(EmptyView()))
        host.frame = NSRect(x: 0, y: 0, width: 1140, height: 740)
        for phase in OnboardingPhase.allCases {
            let speech = FakeOnboardingSpeechSynthesizer()
            let controller = OnboardingController(speechService: speech, initialPhase: phase)
            host.rootView = AnyView(OnboardingPreviewRootView(controller: controller))
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(host.frame.width, 1140)
        }
        host.rootView = AnyView(EmptyView())
        host.layoutSubtreeIfNeeded()
    }

    func testPackagingScriptsMatchGlossaBrandingAndOnboardingPreviewBundle() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Unit
            .deletingLastPathComponent() // ReadingAppTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root

        let mainScript = try String(contentsOf: repoRoot.appendingPathComponent("scripts/package-mac-app.sh"), encoding: .utf8)
        XCTAssertTrue(mainScript.contains("Glossa.app"))
        XCTAssertTrue(mainScript.contains("local.glossa.app"))
        XCTAssertTrue(mainScript.contains("<string>Glossa</string>"))
        XCTAssertTrue(mainScript.contains("OnboardingIcons"), "正式版 App 打包應包含導覽平面圖標資源")
        XCTAssertFalse(mainScript.contains("英文閱讀"))

        let sandboxScript = try String(contentsOf: repoRoot.appendingPathComponent("scripts/run-dev-sandbox.sh"), encoding: .utf8)
        XCTAssertTrue(sandboxScript.contains("Glossa 開發沙盒"))
        XCTAssertTrue(sandboxScript.contains("local.glossa.sandbox"))
        XCTAssertFalse(sandboxScript.contains("英文閱讀"))

        let previewScriptURL = repoRoot.appendingPathComponent("scripts/run-onboarding-preview.sh")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: previewScriptURL.path), "run-onboarding-preview.sh 應具備可執行權限")
        let previewScript = try String(contentsOf: previewScriptURL, encoding: .utf8)
        XCTAssertTrue(previewScript.contains("Glossa 導覽預覽"))
        XCTAssertTrue(previewScript.contains("local.glossa.onboarding-preview"))
        XCTAssertTrue(previewScript.contains("GLOSSA_ONBOARDING_PREVIEW"))
        XCTAssertTrue(previewScript.contains("OnboardingIcons"))
    }

    // MARK: - Phase 7-6 (#209) 四步驟縮放夾限、路徑 A 系統聲線、Intel 降級與回寫主程式

    func testInterfaceZoomClampsWithin80To130AndSystemVoiceSelectionAuditions() {
        @MainActor
        final class FakeVoiceProviderSpeech: SpeechSynthesizing, OnboardingSystemVoiceProviding {
            var isSpeaking: Bool = false
            var currentText: String? = nil
            var speechRate: SpeechRate = .standard
            var onSpeakingStateChanged: (@MainActor (Bool) -> Void)? = nil
            var selectedSystemVoiceId: String? = nil
            private(set) var events: [String] = []
            private(set) var spokenVoiceIds: [String?] = []

            func availableOnboardingSystemVoices() -> [SystemVoiceDescriptor] {
                [
                    SystemVoiceDescriptor(id: "voice.samantha", name: "Samantha", language: "en-US", qualityRank: 2),
                    SystemVoiceDescriptor(id: "voice.alex", name: "Alex", language: "en-US", qualityRank: 2),
                    SystemVoiceDescriptor(id: "voice.daniel", name: "Daniel", language: "en-GB", qualityRank: 2),
                    SystemVoiceDescriptor(id: "voice.ava", name: "Ava", language: "en-US", qualityRank: 3)
                ]
            }

            func speakWithSystemVoice(_ text: String, voiceIdentifier: String?) {
                if isSpeaking { events.append("stop") }
                isSpeaking = true
                currentText = text
                selectedSystemVoiceId = voiceIdentifier
                spokenVoiceIds.append(voiceIdentifier)
                events.append("speak:\(voiceIdentifier ?? "nil"):\(speechRate.rawValue)")
                onSpeakingStateChanged?(true)
            }

            func speak(_ text: String) {
                speakWithSystemVoice(text, voiceIdentifier: selectedSystemVoiceId)
            }

            func toggleSpeak(_ text: String) {
                if isSpeaking && currentText == text { stop() } else { speak(text) }
            }

            func stop() {
                events.append("stop")
                isSpeaking = false
                currentText = nil
                onSpeakingStateChanged?(false)
            }
        }

        let speech = FakeVoiceProviderSpeech()
        let controller = OnboardingController(
            speechService: speech,
            initialPhase: .interfaceZoomSelection,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )

        // 縮放邊界夾限：80%–130%
        XCTAssertEqual(controller.selectedInterfaceZoom, .p100)
        controller.selectInterfaceZoom(.p80)
        controller.zoomOutInterface()
        XCTAssertEqual(controller.selectedInterfaceZoom, .p80)
        controller.selectInterfaceZoom(.p130)
        controller.zoomInInterface()
        XCTAssertEqual(controller.selectedInterfaceZoom, .p130)
        controller.resetInterfaceZoom()
        XCTAssertEqual(controller.selectedInterfaceZoom, .p100)

        // 前進至步驟 ④ 語音，確認 4 組系統聲線與先停再播
        controller.goToNextSettingsStep()
        XCTAssertEqual(controller.phase, .fontSizeSelection)
        controller.goToNextSettingsStep()
        XCTAssertEqual(controller.phase, .voiceSelection)
        XCTAssertEqual(controller.phase.settingsStepIndex, 4)

        let options = controller.onboardingSystemVoiceOptions
        XCTAssertEqual(options.map(\.displayName), ["Samantha", "Alex", "Daniel", "Ava (進階)"])
        XCTAssertEqual(options[0].id, "voice.samantha")
        XCTAssertEqual(options[2].id, "voice.daniel")
        XCTAssertEqual(options[3].id, "voice.ava")

        controller.selectSystemVoiceAndAudition("voice.daniel")
        XCTAssertEqual(controller.selectedSystemVoiceId, "voice.daniel")
        XCTAssertEqual(controller.selectedSpeechEngine, .system)
        XCTAssertTrue(controller.isSpeaking)

        controller.selectSystemVoiceAndAudition("voice.ava")
        XCTAssertEqual(speech.events, ["stop", "speak:voice.daniel:standard", "stop", "speak:voice.ava:standard"])

        controller.goToPreviousSettingsStep()
        XCTAssertEqual(controller.phase, .fontSizeSelection)
        XCTAssertFalse(controller.isSpeaking)

        // 全新導覽控制器（尚未手動點過聲線）呼叫語速試聽、試聽鈕與 Unit 7 R 鍵皆應明確帶入預設 Samantha ID
        let freshSpeech = FakeVoiceProviderSpeech()
        let freshController = OnboardingController(
            speechService: freshSpeech,
            initialPhase: .voiceSelection,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )
        XCTAssertNil(freshController.selectedSystemVoiceId)
        let expectedDefaultId = freshController.resolvedOnboardingSystemVoiceId
        XCTAssertEqual(expectedDefaultId, "voice.samantha")

        freshController.selectSpeechRateAndAudition(.fast)
        freshController.stopSpeech()
        freshController.toggleSpeechAudition()
        freshController.finish()
        freshController.completeClosingDemo()
        freshController.advanceFromPhase41HoldToPhase42()
        freshController.toggleInteractiveUnit7Speech()

        XCTAssertEqual(freshSpeech.spokenVoiceIds, ["voice.samantha", "voice.samantha", "voice.samantha"])
        XCTAssertFalse(freshSpeech.spokenVoiceIds.contains(nil))
    }

    func testIntelFallbackHidesNeuralOptionAndSyncsPreferencesToSandboxHost() {
        let speech = FakeOnboardingSpeechSynthesizer()
        let host = OnboardingSandboxHost.makePreviewHost(
            speechService: speech,
            initialPhase: .themeSelection,
            loadReferenceDictionary: false
        )
        let intelController = OnboardingController(
            speechService: speech,
            initialPhase: .voiceSelection,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: false)
        )
        XCTAssertFalse(intelController.supportsLocalNeuralTTS)
        intelController.applyInitialPreferences(
            AppPreferences(
                theme: .light,
                interfaceZoom: .p120,
                fontSize: .large,
                speechRate: .fast,
                speechEngine: .localNeural,
                systemSpeechVoiceId: "voice.daniel"
            )
        )
        XCTAssertEqual(intelController.selectedSpeechEngine, .system, "Intel 平台應強制降級使用系統朗讀")
        XCTAssertEqual(intelController.selectedInterfaceZoom, .p120)
        XCTAssertEqual(intelController.selectedSystemVoiceId, "voice.daniel")

        // 驗證宿主同步寫入主題、整體介面縮放、閱讀字級、系統聲線與語速，且保持 0 篇文章 0 單字
        host.controller.selectTheme(.dark)
        host.controller.selectInterfaceZoom(.p110)
        host.controller.selectFontSize(.xlarge)
        host.controller.selectSystemVoiceAndAudition("com.apple.voice.onboarding.daniel")
        host.controller.selectSpeechRateAndAudition(.slightlyFast)
        host.syncOnboardingChoicesToSandboxIfNeeded()

        XCTAssertEqual(host.sandboxAppState.preferences.theme, .dark)
        XCTAssertEqual(host.sandboxAppState.preferences.interfaceZoom, .p110)
        XCTAssertEqual(host.sandboxAppState.preferences.fontSize, .xlarge)
        XCTAssertEqual(host.sandboxAppState.preferences.speechEngine, .system)
        XCTAssertEqual(host.sandboxAppState.preferences.systemSpeechVoiceId, "com.apple.voice.onboarding.daniel")
        XCTAssertEqual(host.sandboxAppState.preferences.speechRate, .slightlyFast)
        XCTAssertEqual(host.sandboxAppState.articles.count, 0)
        XCTAssertEqual(host.sandboxAppState.vocabCounts.all, 0)
    }

    func testGlossaDefaultPathsAndKeychainServiceMatchRename() {
        XCTAssertEqual(KeychainAPIKeyStore.defaultServiceName, "com.glossa.apikeys")
        let cachePath = ArticleImageCache.defaultRootDirectory().path
        XCTAssertTrue(cachePath.contains("/Glossa/article-images"), "圖片快取預設路徑應統一為 Glossa：\(cachePath)")
        XCTAssertFalse(cachePath.contains("EnglishReadingApp"))
    }
}
