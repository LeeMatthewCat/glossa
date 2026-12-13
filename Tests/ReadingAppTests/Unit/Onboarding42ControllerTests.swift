import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

@MainActor
private final class FakePhase42SpeechSynthesizer: SpeechSynthesizing {
    struct SpeakCall: Equatable {
        let text: String
        let rate: SpeechRate
    }

    private(set) var isSpeaking: Bool = false
    private(set) var currentText: String? = nil
    var speechRate: SpeechRate = .standard
    var onSpeakingStateChanged: (@MainActor (Bool) -> Void)? = nil

    private(set) var speakCalls: [SpeakCall] = []
    private(set) var stopCallCount: Int = 0

    func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if isSpeaking {
            stopCallCount += 1
        }
        isSpeaking = true
        currentText = trimmed
        speakCalls.append(SpeakCall(text: trimmed, rate: speechRate))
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
        isSpeaking = false
        currentText = nil
        onSpeakingStateChanged?(false)
    }
}

private enum FakeOnboardingAIVerificationError: LocalizedError {
    case invalidAPIKey(String)

    var errorDescription: String? {
        switch self {
        case let .invalidAPIKey(message):
            return message
        }
    }
}

@MainActor
private final class FakeOnboardingAIVerifier: OnboardingAIVerifying {
    var nextResult: Result<OnboardingAIConnectionOutcome, Error> = .success(
        OnboardingAIConnectionOutcome(
            provider: .google,
            primaryModelId: "gemini-2.5-flash",
            discoveredCount: 4
        )
    )
    var suspensionHook: (() async -> Void)? = nil
    private(set) var requests: [OnboardingAIConnectionRequest] = []

    func verifyAndConnect(_ request: OnboardingAIConnectionRequest) async throws -> OnboardingAIConnectionOutcome {
        requests.append(request)
        if let suspensionHook {
            await suspensionHook()
        }
        return try nextResult.get()
    }
}

/// Phase 4-2 導覽狀態機、記憶體展示資料集與模擬 AI 驗證接縫單元測試（覆蓋 #96、#97、#98、#99、#100）。
@MainActor
final class Onboarding42ControllerTests: XCTestCase {

    // MARK: - #96 固定文章句子、查詞詞族展示資料與四條安心條款核對

    func testPhase42ArticleUnitsFixturesAndReassuranceClausesMatchSpec() async throws {
        let allUnits = OnboardingArticleFixture.allUnits
        XCTAssertEqual(allUnits.count, 11)
        XCTAssertEqual(allUnits.map(\.id), Array(0...10))

        XCTAssertEqual(OnboardingArticleFixture.unit7.text, "Need a quick check on any sentence? Tap Translate or press T anytime.")
        XCTAssertEqual(OnboardingPhase42Fixtures.unit7Zh, "想快速確認任何一句的意思嗎？隨時點「翻譯」或按 T 鍵就能看懂。")

        XCTAssertEqual(OnboardingArticleFixture.unit8.text, "When a critical word slows you down, tap it right in place to look it up and save it.")
        XCTAssertEqual(OnboardingPhase42Fixtures.unit8Zh, "遇到關鍵生字卡住時，直接在文章裡輕點一下，就能查清楚並收進單字庫。")

        XCTAssertEqual(OnboardingArticleFixture.unit9.text, "Some ideas only click when you read words together, so you can quickly figure out natural phrases.")
        XCTAssertEqual(OnboardingPhase42Fixtures.unit9Zh, "有些意思要連著幾個字一起看才懂，多包一字就能輕鬆搞懂道地片語。")

        XCTAssertEqual(OnboardingArticleFixture.unit10.text, "Never judge a book by its cover—the real meaning often lives between the lines.")
        XCTAssertEqual(OnboardingPhase42Fixtures.unit10OfflineBlunderZh, "別用封面審判書本——真正的意義住在線條之間〔語境解析異常 ▓▒░〕")
        XCTAssertEqual(OnboardingPhase42Fixtures.unit10PitchPrompt, "內建離線翻譯有時抓不準上下文，要接入 AI 模型升級成語境翻譯嗎？")
        XCTAssertEqual(OnboardingPhase42Fixtures.unit10AIContextualZh, "別只看表面字義，真正的重點往往藏在字裡行間。")
        XCTAssertEqual(OnboardingPhase42Fixtures.unit10OfflineReassuranceZh, "別擔心，就算沒接 AI，內建離線翻譯在大部分情況下依然準確，只是偶爾語境會有偏差。")
        XCTAssertEqual(OnboardingPhase42Fixtures.vocabWordFamilyCallout, "收錄一個字時，系統會自動幫你把同字根的其他詞性與相近關聯字整理好，不用自己一個個查。")
        XCTAssertEqual(OnboardingPhase42Fixtures.manualPhraseHintBanner, "平常 Glossa 大多會自動幫你辨識片語，極少需要手動，這裡讓你看看手動微調有多方便。")

        // 查詞與詞族展示規格
        let critical = OnboardingPhase42Fixtures.criticalLookupSpec
        XCTAssertEqual(critical.headword, "critical")
        XCTAssertFalse(critical.isPhrase)
        XCTAssertGreaterThanOrEqual(critical.definitions.count, 2, "critical 應展示多義生字釋義")
        XCTAssertFalse(critical.inflections.isEmpty)
        XCTAssertFalse(critical.posFamily.isEmpty)
        XCTAssertFalse(critical.synonyms.isEmpty)

        let figureSingle = OnboardingPhase42Fixtures.figureSingleWordLookupSpec
        XCTAssertEqual(figureSingle.headword, "figure")
        XCTAssertFalse(figureSingle.isPhrase)
        XCTAssertTrue(figureSingle.showExpandButtons)
        XCTAssertEqual(figureSingle.topHintBanner, OnboardingPhase42Fixtures.manualPhraseHintBanner)

        let figureOutPhrase = OnboardingPhase42Fixtures.figureOutPhraseLookupSpec
        XCTAssertEqual(figureOutPhrase.headword, "figure out")
        XCTAssertTrue(figureOutPhrase.isPhrase)
        XCTAssertFalse(figureOutPhrase.showExpandButtons)

        let betweenTheLines = OnboardingPhase42Fixtures.betweenTheLinesContextualSpec
        XCTAssertEqual(betweenTheLines.headword, "between the lines")
        XCTAssertTrue(betweenTheLines.isPhrase)
        XCTAssertEqual(betweenTheLines.contextualSenseModel, "gemini-2.5-flash")
        XCTAssertEqual(betweenTheLines.contextualSensePos, "片語")
        XCTAssertEqual(betweenTheLines.contextualSenseZh, "言外之意；字裡行間隱含的真意")

        // 四條安心條款
        let clauses = OnboardingPhase42Fixtures.aiReassuranceClauses
        XCTAssertEqual(clauses.map(\.id), [1, 2, 3, 4])
        XCTAssertEqual(clauses.map(\.title), ["金鑰不外洩", "不刷爆每日額度", "不碰每分鐘限制", "驗證零消耗"])

        // 預設離線零消耗模擬驗證器支援全部 5 種 AIProviderKind（含空白金鑰一鍵體驗）
        let simulator = SimulatedOnboardingAIVerifier()
        let expectedModels: [AIProviderKind: String] = [
            .google: "gemini-2.5-flash",
            .openai: "gpt-4.1-mini",
            .anthropic: "claude-3-5-haiku",
            .openrouter: "google/gemini-2.5-flash",
            .openaiCompatible: "local-llm"
        ]
        for provider in AIProviderKind.allCases {
            let outcome = try await simulator.verifyAndConnect(
                OnboardingAIConnectionRequest(provider: provider, apiKey: "")
            )
            XCTAssertEqual(outcome.provider, provider)
            XCTAssertEqual(outcome.primaryModelId, expectedModels[provider])
            XCTAssertEqual(outcome.discoveredCount, 4)
        }
    }

    // MARK: - #97 4-1 接續 4-2 無縫過渡、「從 4-2 開始」快捷起跳與第 1 句翻譯／切句門檻

    func testSeamlessTransitionFromPhase41ClosingNoteHoldIntoPhase42Unit7() {
        let speech = FakePhase42SpeechSynthesizer()
        let controller = OnboardingController(speechService: speech, initialPhase: .speechRateSelection)
        controller.selectTheme(.dark)
        controller.selectFontSize(.large)
        controller.finish()

        XCTAssertEqual(controller.phase, .closingNoteDemo)
        XCTAssertTrue(controller.isCursorHidden)
        XCTAssertFalse(controller.isSkipAvailable)

        // 4-1 結語句展開中文並原位交棒鼠標後，先進入停留階段（不會提前跳出 completed 底部摘要列）
        controller.completeClosingDemo()
        XCTAssertEqual(controller.phase, .phase41CompletedHold)
        XCTAssertNotEqual(controller.phase, .completed)
        XCTAssertEqual(controller.focusedUnitIndex, 6)
        XCTAssertTrue(controller.isTitleTranslationVisible)
        XCTAssertTrue(controller.isClosingTranslationVisible)
        XCTAssertFalse(controller.isCursorHidden)
        XCTAssertTrue(controller.isSkipAvailable)

        let genBefore = controller.phase42Generation
        controller.advanceFromPhase41HoldToPhase42()

        XCTAssertEqual(controller.phase, .interactiveTranslatePrompt)
        XCTAssertTrue(controller.phase.isPhase42)
        XCTAssertEqual(controller.focusedUnitIndex, 7)
        XCTAssertFalse(controller.isCursorHidden, "第 1 句需交由使用者親手點擊翻譯或按 T")
        XCTAssertTrue(controller.isSkipAvailable)
        XCTAssertFalse(controller.isUnit7TranslationVisible)
        XCTAssertEqual(controller.phase42Generation, genBefore + 1)
        XCTAssertEqual(controller.selectedTheme, .dark)
        XCTAssertEqual(controller.selectedFontSize, .large)
    }

    func testJumpToPhase42StartShortcutStopsSpeechPreservesPhase41TranslationsAndResetsPhase42State() {
        let speech = FakePhase42SpeechSynthesizer()
        let controller = OnboardingController(speechService: speech, initialPhase: .speechRateSelection)
        controller.selectSpeechRateAndAudition(.fast)
        XCTAssertTrue(controller.isSpeaking)

        let initialGen = controller.phase42Generation
        controller.jumpToPhase42Start()

        XCTAssertFalse(controller.isSpeaking)
        XCTAssertEqual(controller.phase, .interactiveTranslatePrompt)
        XCTAssertEqual(controller.focusedUnitIndex, 7)
        XCTAssertTrue(controller.isTitleTranslationVisible)
        XCTAssertTrue(controller.isClosingTranslationVisible)
        XCTAssertFalse(controller.isUnit7TranslationVisible)
        XCTAssertFalse(controller.isCursorHidden)
        XCTAssertTrue(controller.isSkipAvailable)
        XCTAssertFalse(controller.didSkip)
        XCTAssertEqual(controller.phase42Generation, initialGen + 1)

        // 推進到後半段後再按「從 4-2 重播」，所有 4-2 狀態必須乾淨歸零
        controller.triggerInteractiveUnit7Translation()
        controller.advanceFromInteractiveUnit7ToUnit8()
        controller.applyVocabDemoBeat(.familiaritySavedAsUnknown)
        controller.selectAIProvider(.anthropic)
        controller.updateAIKeyDraft("sk-ant-demo")

        controller.jumpToPhase42Start()
        XCTAssertEqual(controller.phase, .interactiveTranslatePrompt)
        XCTAssertFalse(controller.isUnit7TranslationVisible)
        XCTAssertFalse(controller.isUnit8TranslationVisible)
        XCTAssertNil(controller.criticalFamiliarity)
        XCTAssertNil(controller.savedOnboardingVocabLemma)
        XCTAssertEqual(controller.selectedAIProvider, .google)
        XCTAssertEqual(controller.aiKeyDraft, "")
        XCTAssertEqual(controller.aiChoiceResult, .none)
    }

    func testUnit7InteractiveTranslateGateSpeechToggleAndAdvanceToUnit8() {
        let speech = FakePhase42SpeechSynthesizer()
        let controller = OnboardingController(speechService: speech, initialPhase: .speechRateSelection)
        controller.selectSpeechRateAndAudition(.slightlyFast)
        controller.jumpToPhase42Start()

        // 尚未展開第 1 句翻譯前，按 ↓ 或點下一句不得推進至第 2 句
        controller.advanceFromInteractiveUnit7ToUnit8()
        XCTAssertEqual(controller.phase, .interactiveTranslatePrompt)
        XCTAssertEqual(controller.focusedUnitIndex, 7)

        // 點擊翻譯或按 T 展開第 1 句中文
        controller.triggerInteractiveUnit7Translation()
        XCTAssertTrue(controller.isUnit7TranslationVisible)

        // 按 R 切換第 1 句朗讀，沿用使用者選定的語速
        controller.toggleInteractiveUnit7Speech()
        XCTAssertTrue(controller.isSpeaking)
        XCTAssertEqual(speech.speakCalls.last?.text, OnboardingPhase42Fixtures.unit7English)
        XCTAssertEqual(speech.speakCalls.last?.rate, .slightlyFast)

        // 再按一次停止，接著再播並直接切往第 2 句時必須自動停音
        controller.toggleInteractiveUnit7Speech()
        XCTAssertFalse(controller.isSpeaking)
        controller.toggleInteractiveUnit7Speech()
        XCTAssertTrue(controller.isSpeaking)

        controller.advanceFromInteractiveUnit7ToUnit8()
        XCTAssertFalse(controller.isSpeaking, "離開第 1 句進入第 2 句自動運鏡時須立即停止朗讀")
        XCTAssertEqual(controller.phase, .vocabLookupAndLibraryDemo)
        XCTAssertEqual(controller.focusedUnitIndex, 8)
        XCTAssertTrue(controller.isCursorHidden)
        XCTAssertTrue(controller.isSkipAvailable)
    }

    // MARK: - #98 第 2 句查詞、1/2/3 三段熟悉度螢光筆與單字庫詞族連動

    func testUnit8VocabDemoCyclesFamiliaritySavesCriticalVisitsVocabLibraryAndReturnsToReader() {
        let speech = FakePhase42SpeechSynthesizer()
        let controller = OnboardingController(speechService: speech)
        controller.jumpToPhase42Start()
        controller.triggerInteractiveUnit7Translation()
        controller.advanceFromInteractiveUnit7ToUnit8()

        XCTAssertEqual(controller.phase, .vocabLookupAndLibraryDemo)
        XCTAssertEqual(controller.focusedUnitIndex, 8)
        XCTAssertEqual(controller.vocabDemoBeat, .focusArrived)
        XCTAssertFalse(controller.isUnit8TranslationVisible)
        XCTAssertNil(controller.criticalFamiliarity)
        XCTAssertNil(controller.savedOnboardingVocabLemma)
        XCTAssertFalse(controller.isMainNavSidebarVisible)
        XCTAssertEqual(controller.workspaceMode, .reader)
        XCTAssertTrue(controller.isCursorHidden)

        // 1. 模擬鼠標點開翻譯與單字查詞區
        controller.applyVocabDemoBeat(.translationExpanded)
        XCTAssertTrue(controller.isUnit8TranslationVisible)

        controller.applyVocabDemoBeat(.lookupOpened)
        XCTAssertNil(controller.criticalFamiliarity)

        // 2. 1 / 2 / 3 三段熟悉度切換並最後停在「不會」收進單字庫
        controller.applyVocabDemoBeat(.familiarityUnknown1)
        XCTAssertEqual(controller.criticalFamiliarity, .unknown)
        XCTAssertNil(controller.savedOnboardingVocabLemma)

        controller.applyVocabDemoBeat(.familiarityLearning2)
        XCTAssertEqual(controller.criticalFamiliarity, .learning)

        controller.applyVocabDemoBeat(.familiarityMastered3)
        XCTAssertEqual(controller.criticalFamiliarity, .mastered)

        controller.applyVocabDemoBeat(.familiaritySavedAsUnknown)
        XCTAssertEqual(controller.criticalFamiliarity, .unknown)
        XCTAssertEqual(controller.savedOnboardingVocabLemma, "critical")

        // 3. 左側主選單列滑出 -> 點進單字庫 -> 聚焦其他詞性與關聯字 -> 點回文章庫
        controller.applyVocabDemoBeat(.mainSidebarSlidingOut)
        XCTAssertTrue(controller.isMainNavSidebarVisible)
        XCTAssertEqual(controller.workspaceMode, .reader)

        controller.applyVocabDemoBeat(.showingVocabLibrary)
        XCTAssertTrue(controller.isMainNavSidebarVisible)
        XCTAssertEqual(controller.workspaceMode, .vocabLibrary)

        controller.applyVocabDemoBeat(.highlightingWordFamily)
        XCTAssertEqual(controller.workspaceMode, .vocabLibrary)
        XCTAssertEqual(controller.savedOnboardingVocabLemma, "critical")

        controller.applyVocabDemoBeat(.returnedToReader)
        XCTAssertEqual(controller.workspaceMode, .reader)

        // 4. 推進至第 3 句時收起左側選單，且保留 critical 的「不會」收錄標記
        controller.advanceFromVocabDemoToPhraseDemo()
        XCTAssertEqual(controller.phase, .manualPhraseExpandDemo)
        XCTAssertEqual(controller.focusedUnitIndex, 9)
        XCTAssertFalse(controller.isMainNavSidebarVisible)
        XCTAssertEqual(controller.workspaceMode, .reader)
        XCTAssertEqual(controller.criticalFamiliarity, .unknown)
        XCTAssertEqual(controller.savedOnboardingVocabLemma, "critical")
    }

    // MARK: - #99 第 3 句手動「多包一字」補選完整片語

    func testUnit9PhraseDemoExpandsFigureToFigureOutAndAdvancesToAIPitch() {
        let speech = FakePhase42SpeechSynthesizer()
        let controller = OnboardingController(speechService: speech, initialPhase: .manualPhraseExpandDemo)

        XCTAssertEqual(controller.phase, .manualPhraseExpandDemo)
        XCTAssertEqual(controller.focusedUnitIndex, 9)
        XCTAssertTrue(controller.isCursorHidden)
        XCTAssertTrue(controller.isSkipAvailable)
        XCTAssertFalse(controller.isUnit9TranslationVisible)
        XCTAssertFalse(controller.isPhraseExpandedToFigureOut)

        controller.applyPhraseDemoBeat(.translationExpanded)
        XCTAssertTrue(controller.isUnit9TranslationVisible)
        XCTAssertFalse(controller.isPhraseExpandedToFigureOut)

        controller.applyPhraseDemoBeat(.singleWordLookupOpened)
        XCTAssertFalse(controller.isPhraseExpandedToFigureOut, "起點刻意僅選中單字 figure，尚未包成片語")

        controller.applyPhraseDemoBeat(.cursorClickingExpandRight)
        XCTAssertFalse(controller.isPhraseExpandedToFigureOut)

        controller.applyPhraseDemoBeat(.phraseExpanded)
        XCTAssertTrue(controller.isPhraseExpandedToFigureOut, "點擊多包一字後應展開為完整片語 figure out")

        controller.applyPhraseDemoBeat(.closingTray)
        XCTAssertTrue(controller.isPhraseExpandedToFigureOut)

        controller.advanceFromPhraseDemoToAIPitch()
        XCTAssertEqual(controller.phase, .aiTranslationPitchDemo)
        XCTAssertEqual(controller.focusedUnitIndex, 10)
        XCTAssertEqual(controller.aiPitchBeat, .focusArrived)
        XCTAssertTrue(controller.isCursorHidden, "第 4 句彈出 AI 接入畫面前仍由模擬鼠標點擊翻譯")
        XCTAssertFalse(controller.isAIPitchSheetPresented)
    }

    // MARK: - #100 第 4 句離線翻車、原位交棒 AI 接入畫面與雙分支結尾

    func testUnit10BlunderRevealsAISheetHandsBackCursorAndConnectBranchUpgradesTranslation() async {
        let speech = FakePhase42SpeechSynthesizer()
        let verifier = FakeOnboardingAIVerifier()
        verifier.nextResult = .success(
            OnboardingAIConnectionOutcome(
                provider: .openai,
                primaryModelId: "gpt-4.1-mini",
                discoveredCount: 5
            )
        )
        let controller = OnboardingController(
            speechService: speech,
            aiVerifier: verifier,
            initialPhase: .aiTranslationPitchDemo
        )

        XCTAssertEqual(controller.selectedAIProvider, .google, "預設應選中最易取得免費額度的 Google AI Studio")
        XCTAssertTrue(controller.isCursorHidden)
        XCTAssertNil(controller.unit10DisplayedTranslation)

        // 點擊翻譯先出現刻意好笑的離線翻車版
        controller.applyAIPitchBeat(.offlineBlunderRevealed)
        XCTAssertEqual(controller.unit10DisplayedTranslation, OnboardingPhase42Fixtures.unit10OfflineBlunderZh)
        XCTAssertTrue(controller.isUnit10BlunderStyle)
        XCTAssertTrue(controller.isCursorHidden)
        XCTAssertFalse(controller.isAIPitchSheetPresented)

        // 彈出 AI 接入畫面時同步原位交還真實鼠標
        controller.applyAIPitchBeat(.presentingAISheet)
        XCTAssertTrue(controller.isAIPitchSheetPresented)
        XCTAssertFalse(controller.isCursorHidden, "AI 接入畫面彈出時必須立即恢復真實鼠標供使用者選擇")
        XCTAssertTrue(controller.isSkipAvailable)

        // 切換服務商並填入金鑰後選擇「驗證並接入」
        controller.selectAIProvider(.openai)
        controller.updateAIKeyDraft("  sk-test-demo-key  ")
        await controller.confirmAIConnection()

        XCTAssertEqual(verifier.requests.count, 1)
        XCTAssertEqual(verifier.requests.first?.provider, .openai)
        XCTAssertEqual(verifier.requests.first?.apiKey, "sk-test-demo-key")
        XCTAssertFalse(controller.isVerifyingAI)
        XCTAssertNil(controller.aiVerificationError)
        XCTAssertFalse(controller.isAIPitchSheetPresented)
        XCTAssertFalse(controller.isUnit10BlunderStyle)
        XCTAssertEqual(controller.unit10DisplayedTranslation, OnboardingPhase42Fixtures.unit10AIContextualZh)
        XCTAssertEqual(
            controller.aiChoiceResult,
            .connected(OnboardingAIConnectionOutcome(provider: .openai, primaryModelId: "gpt-4.1-mini", discoveredCount: 5))
        )
        XCTAssertEqual(controller.phase, .aiOutcomeShowcase)
        XCTAssertEqual(controller.focusedUnitIndex, 10)
        XCTAssertFalse(controller.isCursorHidden)
        XCTAssertTrue(controller.isSkipAvailable)

        // 展示完成後進入最終 completed 摘要階段
        controller.completePhase42()
        XCTAssertEqual(controller.phase, .completed)
        XCTAssertEqual(controller.focusedUnitIndex, 10)
        XCTAssertFalse(controller.didSkip)
        XCTAssertFalse(controller.isSkipAvailable)
        XCTAssertEqual(controller.unit10DisplayedTranslation, OnboardingPhase42Fixtures.unit10AIContextualZh)
    }

    func testUnit10VerificationFailureKeepsSheetOpenShowsErrorAndClearsOnEdit() async {
        let speech = FakePhase42SpeechSynthesizer()
        let verifier = FakeOnboardingAIVerifier()
        verifier.nextResult = .failure(FakeOnboardingAIVerificationError.invalidAPIKey("金鑰格式無效，請重新確認"))

        let controller = OnboardingController(
            speechService: speech,
            aiVerifier: verifier,
            initialPhase: .aiTranslationPitchDemo
        )
        controller.applyAIPitchBeat(.presentingAISheet)

        await controller.confirmAIConnection()

        XCTAssertEqual(controller.phase, .aiTranslationPitchDemo)
        XCTAssertTrue(controller.isAIPitchSheetPresented)
        XCTAssertFalse(controller.isVerifyingAI)
        XCTAssertEqual(controller.aiVerificationError, "金鑰格式無效，請重新確認")
        XCTAssertEqual(controller.aiChoiceResult, .none)
        XCTAssertTrue(controller.isUnit10BlunderStyle)

        // 修改草稿或切換服務商時自動清除舊錯誤並允許重試
        controller.selectAIProvider(.openaiCompatible)
        XCTAssertNil(controller.aiVerificationError)
        controller.updateAICustomBaseURLDraft("http://localhost:11434/v1")

        verifier.nextResult = .success(
            OnboardingAIConnectionOutcome(provider: .openaiCompatible, primaryModelId: "local-llm", discoveredCount: 2)
        )
        await controller.confirmAIConnection()

        XCTAssertEqual(verifier.requests.last?.customBaseURL, "http://localhost:11434/v1")
        XCTAssertEqual(controller.phase, .aiOutcomeShowcase)
        XCTAssertFalse(controller.isAIPitchSheetPresented)
        XCTAssertEqual(controller.unit10DisplayedTranslation, OnboardingPhase42Fixtures.unit10AIContextualZh)
    }

    func testUnit10DeclineOfflineBranchShowsWarmReassuranceAndCompletesCleanly() {
        let speech = FakePhase42SpeechSynthesizer()
        let controller = OnboardingController(speechService: speech, initialPhase: .aiTranslationPitchDemo)
        controller.applyAIPitchBeat(.presentingAISheet)

        controller.declineAIConnection()

        XCTAssertEqual(controller.phase, .aiOutcomeShowcase)
        XCTAssertEqual(controller.aiChoiceResult, .declinedOffline)
        XCTAssertFalse(controller.isAIPitchSheetPresented)
        XCTAssertFalse(controller.isUnit10BlunderStyle)
        XCTAssertEqual(controller.unit10DisplayedTranslation, OnboardingPhase42Fixtures.unit10OfflineReassuranceZh)
        XCTAssertFalse(controller.isCursorHidden)

        controller.completePhase42()
        XCTAssertEqual(controller.phase, .completed)
        XCTAssertEqual(controller.focusedUnitIndex, 10)
        XCTAssertFalse(controller.isSkipAvailable)
        XCTAssertFalse(controller.didSkip)
    }

    // MARK: - 4-2 全程安全「略過」中斷與鼠標恢復保證

    func testMidPhase42SkipSafelyRestoresCursorDismissesOverlaysAndIgnoresInFlightVerification() async {
        // 1. 在第 2 句單字庫自動運鏡途中略過：立即收回主選單、切回閱讀頁並恢復真實鼠標
        do {
            let speech = FakePhase42SpeechSynthesizer()
            let controller = OnboardingController(speechService: speech, initialPhase: .vocabLookupAndLibraryDemo)
            controller.applyVocabDemoBeat(.highlightingWordFamily)
            XCTAssertTrue(controller.isCursorHidden)
            XCTAssertTrue(controller.isMainNavSidebarVisible)
            XCTAssertEqual(controller.workspaceMode, .vocabLibrary)
            XCTAssertTrue(controller.isSkipAvailable)

            let genBefore = controller.phase42Generation
            controller.skip()

            XCTAssertEqual(controller.phase, .completed)
            XCTAssertTrue(controller.didSkip)
            XCTAssertFalse(controller.isCursorHidden)
            XCTAssertFalse(controller.isSkipAvailable)
            XCTAssertFalse(controller.isMainNavSidebarVisible)
            XCTAssertEqual(controller.workspaceMode, .reader)
            XCTAssertEqual(controller.focusedUnitIndex, 10)
            XCTAssertEqual(controller.phase42Generation, genBefore + 1)
        }

        // 2. 在 AI 驗證等待途中略過：立即關閉彈窗進入 completed，且後續非同步回呼不得覆寫狀態
        do {
            let speech = FakePhase42SpeechSynthesizer()
            let verifier = FakeOnboardingAIVerifier()
            var resumeVerification: CheckedContinuation<Void, Never>?
            verifier.suspensionHook = {
                await withCheckedContinuation { continuation in
                    resumeVerification = continuation
                }
            }

            let controller = OnboardingController(
                speechService: speech,
                aiVerifier: verifier,
                initialPhase: .aiTranslationPitchDemo
            )
            controller.applyAIPitchBeat(.presentingAISheet)

            let verifyTask = Task {
                await controller.confirmAIConnection()
            }
            await Task.yield()
            XCTAssertTrue(controller.isVerifyingAI)

            controller.skip()
            XCTAssertEqual(controller.phase, .completed)
            XCTAssertTrue(controller.didSkip)
            XCTAssertFalse(controller.isAIPitchSheetPresented)
            XCTAssertFalse(controller.isVerifyingAI)

            resumeVerification?.resume()
            await verifyTask.value

            XCTAssertEqual(controller.phase, .completed)
            XCTAssertEqual(controller.aiChoiceResult, .none)
        }
    }

    // MARK: - Phase 4-2 全關鍵視覺狀態與三主題渲染驗證

    func testPhase42KeyVisualStatesRenderCleanlyAcrossThemes() async {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let host = NSHostingView(rootView: AnyView(EmptyView()))
        func assertRenders(_ controller: OnboardingController, size: CGSize = CGSize(width: 1140, height: 740)) {
            host.frame = NSRect(origin: .zero, size: size)
            host.rootView = AnyView(OnboardingPreviewRootView(controller: controller))
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(host.frame.width, size.width)
            XCTAssertEqual(host.frame.height, size.height)
        }
        defer {
            host.rootView = AnyView(EmptyView())
            host.layoutSubtreeIfNeeded()
        }

        // 1. Unit 7 未翻譯（呼吸光圈＋T 鍵帽）與已翻譯（R 與 ↓ 引導）
        let c7 = OnboardingController(speechService: FakePhase42SpeechSynthesizer())
        c7.jumpToPhase42Start()
        assertRenders(c7)
        c7.triggerInteractiveUnit7Translation()
        assertRenders(c7)

        // 2. Unit 8 句下查詞（1/2/3 熟悉度鍵帽）與單字庫詞族聚焦（含左側主導覽列）
        let c8 = OnboardingController(speechService: FakePhase42SpeechSynthesizer(), initialPhase: .vocabLookupAndLibraryDemo)
        c8.selectTheme(.dark)
        c8.applyVocabDemoBeat(.familiarityLearning2)
        assertRenders(c8)
        c8.applyVocabDemoBeat(.highlightingWordFamily)
        assertRenders(c8)

        // 3. Unit 9 單字 figure 起點（含多包一字提示橫幅）與展開片語 figure out
        let c9 = OnboardingController(speechService: FakePhase42SpeechSynthesizer(), initialPhase: .manualPhraseExpandDemo)
        c9.selectTheme(.light)
        c9.applyPhraseDemoBeat(.cursorApproachingExpandRight)
        assertRenders(c9)
        c9.applyPhraseDemoBeat(.phraseExpanded)
        assertRenders(c9)

        // 4. Unit 10 離線翻車、AI 接入彈窗（含本機自訂端點）、接入成功當句語境預覽與離線安心提示
        let c10Connect = OnboardingController(
            speechService: FakePhase42SpeechSynthesizer(),
            aiVerifier: FakeOnboardingAIVerifier(),
            initialPhase: .aiTranslationPitchDemo
        )
        c10Connect.applyAIPitchBeat(.pitchPromptVisible)
        assertRenders(c10Connect)
        c10Connect.applyAIPitchBeat(.presentingAISheet)
        c10Connect.selectAIProvider(.openaiCompatible)
        assertRenders(c10Connect, size: CGSize(width: 920, height: 620))
        await c10Connect.confirmAIConnection()
        assertRenders(c10Connect)
        c10Connect.completePhase42()
        assertRenders(c10Connect)

        let c10Decline = OnboardingController(
            speechService: FakePhase42SpeechSynthesizer(),
            initialPhase: .aiTranslationPitchDemo
        )
        c10Decline.applyAIPitchBeat(.presentingAISheet)
        c10Decline.declineAIConnection()
        assertRenders(c10Decline)
        c10Decline.completePhase42()
        assertRenders(c10Decline)
    }
}
