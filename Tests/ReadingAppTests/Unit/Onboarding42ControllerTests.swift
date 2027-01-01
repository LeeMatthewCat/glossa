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
        XCTAssertEqual(allUnits.count, 13)
        XCTAssertEqual(allUnits.map(\.id), Array(0...12))

        XCTAssertEqual(OnboardingArticleFixture.unit7.text, "Reading real English articles gets much easier when you can check any sentence without losing your rhythm.")
        XCTAssertEqual(OnboardingPhase42Fixtures.unit7Zh, "當你能隨時查看任何一句的意思而不打斷閱讀節奏，讀真正的英文文章會輕鬆許多。")

        XCTAssertEqual(OnboardingArticleFixture.unit8.text, "Even a single critical word can stall a whole paragraph, unless you can unpack its meaning and roots right in place.")
        XCTAssertEqual(OnboardingPhase42Fixtures.unit8Zh, "哪怕只是一個關鍵字，也可能卡住整個段落——除非你能就地拆解它的語境釋義與字根。")

        XCTAssertEqual(OnboardingArticleFixture.unit9.text, "Of course, words rarely work alone—you often need to figure out everyday phrases that mean something beyond each word.")
        XCTAssertEqual(OnboardingPhase42Fixtures.unit9Zh, "當然，單字很少單獨運作——你經常需要弄懂那些意思超出字面的日常片語。")

        XCTAssertEqual(OnboardingArticleFixture.unit10.text, "When a writer hides the real point between the lines, a rigid word-for-word translation quickly falls apart.")
        XCTAssertEqual(OnboardingPhase42Fixtures.unit10OfflineBlunderZh, "當 一個 作家 隱藏 那個 真實 點 在 中間 那些 線條，一個 僵硬的 字對字 翻譯 很快 掉 分開 [CTX_LOST]")
        XCTAssertEqual(OnboardingPhase42Fixtures.unit10PitchPrompt, "內建離線翻譯無法理解弦外之音與上下文；接入 AI 即可解鎖精準語境翻譯！")
        XCTAssertEqual(OnboardingPhase42Fixtures.unit10AIContextualZh, "當作者把真正的重點藏在字裡行間，僵硬的逐字翻譯很快就會行不通。")
        XCTAssertEqual(OnboardingPhase42Fixtures.unit10OfflineReassuranceZh, "別擔心，就算沒接 AI，內建離線翻譯在大部分情況下依然準確，只是偶爾語境會有偏差。")
        XCTAssertEqual(OnboardingPhase42Fixtures.vocabWordFamilyCallout, "收錄一個字時，系統會自動幫你把同字根的其他詞性與相近關聯字整理好，不用自己一個個查。")
        XCTAssertEqual(OnboardingPhase42Fixtures.manualPhraseHintBanner, "平常 Glossa 大多會自動幫你辨識片語，極少需要手動，這裡讓你看看手動微調有多方便。")

        // 查詞與詞族展示規格（Phase 7-6 對齊 LookupTrayView）
        let critical = OnboardingPhase42Fixtures.criticalLookupSpec
        XCTAssertEqual(critical.headword, "critical")
        XCTAssertFalse(critical.isPhrase)
        XCTAssertTrue(critical.showTagPill)
        XCTAssertNotNil(critical.rootBreakdown)
        XCTAssertTrue(critical.rootBreakdown?.isExpandedByDefault == true)
        XCTAssertFalse(critical.definitions.isEmpty)
        XCTAssertNotNil(critical.contextualSenseZh)
        XCTAssertFalse(critical.posFamily.isEmpty)
        XCTAssertFalse(critical.synonyms.isEmpty)

        let figureSingle = OnboardingPhase42Fixtures.figureSingleWordLookupSpec
        XCTAssertEqual(figureSingle.headword, "figure")
        XCTAssertFalse(figureSingle.isPhrase)
        XCTAssertTrue(figureSingle.showExpandButtons)
        XCTAssertEqual(figureSingle.phraseCandidateDisplayForm, "figure out")
        XCTAssertEqual(figureSingle.singleWordDisplayForm, "figure")
        XCTAssertNotNil(figureSingle.contextualNuanceZh)
        XCTAssertEqual(figureSingle.examples.count, 2)

        let figureOutPhrase = OnboardingPhase42Fixtures.figureOutPhraseLookupSpec
        XCTAssertEqual(figureOutPhrase.headword, "figure out")
        XCTAssertTrue(figureOutPhrase.isPhrase)
        XCTAssertFalse(figureOutPhrase.showExpandButtons)
        XCTAssertEqual(figureOutPhrase.phraseCandidateDisplayForm, "figure out")
        XCTAssertEqual(figureOutPhrase.singleWordDisplayForm, "figure")
        XCTAssertNotNil(figureOutPhrase.contextualNuanceZh)
        XCTAssertEqual(figureOutPhrase.examples.count, 2)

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

        // 4-1 結語句展開中文並原位交棒鼠標後，先進入停留階段（不會提前跳往主應用程式）
        controller.completeClosingDemo()
        XCTAssertEqual(controller.phase, .phase41CompletedHold)
        XCTAssertNotEqual(controller.phase, .enteredMainApp)
        XCTAssertEqual(controller.focusedUnitIndex, 6)
        XCTAssertTrue(controller.isTitleTranslationVisible)
        XCTAssertTrue(controller.isClosingTranslationVisible)
        XCTAssertFalse(controller.isCursorHidden)
        XCTAssertFalse(controller.isSkipAvailable)

        let genBefore = controller.phase42Generation
        controller.advanceFromPhase41HoldToPhase42()

        XCTAssertEqual(controller.phase, .interactiveTranslatePrompt)
        XCTAssertTrue(controller.phase.isPhase42)
        XCTAssertEqual(controller.focusedUnitIndex, 7)
        XCTAssertFalse(controller.isCursorHidden, "第 1 句需交由使用者親手點擊翻譯或按 T")
        XCTAssertFalse(controller.isSkipAvailable)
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
        XCTAssertFalse(controller.isSkipAvailable)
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
        XCTAssertFalse(controller.isSkipAvailable, "真實鼠標隱藏期間，略過按鈕應同步隱藏")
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
        XCTAssertNil(controller.savedOnboardingVocabLemma, "剛展開查詞區時應先顯示「+ 加入單字庫」，尚未收錄也不顯示熟悉度分級")

        // 1.5 模擬鼠標滑向並點擊「+ 加入單字庫」
        controller.applyVocabDemoBeat(.cursorApproachingAddVocab)
        XCTAssertNil(controller.criticalFamiliarity)
        XCTAssertNil(controller.savedOnboardingVocabLemma)
        XCTAssertTrue(controller.isCursorHidden)

        controller.applyVocabDemoBeat(.cursorClickingAddVocab)
        XCTAssertNil(controller.criticalFamiliarity)
        XCTAssertNil(controller.savedOnboardingVocabLemma)
        XCTAssertTrue(controller.isCursorHidden)

        // 2. 點擊加入後收進單字庫並切為「不會」，再依序示範 1 / 2 / 3 三段熟悉度切換
        controller.applyVocabDemoBeat(.familiarityUnknown1)
        XCTAssertEqual(controller.criticalFamiliarity, .unknown)
        XCTAssertEqual(controller.savedOnboardingVocabLemma, "critical", "點擊「+ 加入單字庫」後應立即收錄 critical 並展開三段熟悉度分級")

        controller.applyVocabDemoBeat(.familiarityLearning2)
        XCTAssertEqual(controller.criticalFamiliarity, .learning)
        XCTAssertEqual(controller.savedOnboardingVocabLemma, "critical")

        controller.applyVocabDemoBeat(.familiarityMastered3)
        XCTAssertEqual(controller.criticalFamiliarity, .mastered)
        XCTAssertEqual(controller.savedOnboardingVocabLemma, "critical")

        controller.applyVocabDemoBeat(.familiaritySavedAsUnknown)
        XCTAssertEqual(controller.criticalFamiliarity, .unknown)
        XCTAssertEqual(controller.savedOnboardingVocabLemma, "critical")

        // 3. 左側主選單列滑出 -> 交棒給使用者點進單字庫 -> 閱讀整個單字庫頁面並點回文章庫
        controller.applyVocabDemoBeat(.mainSidebarSlidingOut)
        XCTAssertTrue(controller.isMainNavSidebarVisible)
        XCTAssertEqual(controller.workspaceMode, .reader)
        XCTAssertTrue(controller.isCursorHidden, "主選單滑出動畫尚未到位前仍隱藏真實鼠標")
        XCTAssertFalse(controller.isSkipAvailable)

        // 尚未點進單字庫並點回文章庫前，不可誤觸推進至第 3 句
        controller.openVocabLibraryFromSidebar()
        XCTAssertEqual(controller.workspaceMode, .reader)
        controller.advanceFromVocabDemoToPhraseDemo()
        XCTAssertEqual(controller.phase, .vocabLookupAndLibraryDemo)

        // 主選單到位後恢復真實鼠標，等待使用者親手點擊「單字庫」
        controller.applyVocabDemoBeat(.awaitingVocabNavClick)
        XCTAssertFalse(controller.isCursorHidden, "提示點擊「單字庫」時須恢復真實鼠標交給使用者操作")
        XCTAssertFalse(controller.isSkipAvailable)
        XCTAssertEqual(controller.workspaceMode, .reader)

        // 使用者親手點擊「單字庫」進入單字庫頁
        controller.openVocabLibraryFromSidebar()
        XCTAssertEqual(controller.vocabDemoBeat, .showingVocabLibrary)
        XCTAssertTrue(controller.isMainNavSidebarVisible)
        XCTAssertEqual(controller.workspaceMode, .vocabLibrary)
        XCTAssertFalse(controller.isCursorHidden)

        // 先點亮右側「其他詞性與關聯字」（步驟 ①），使用者再推進至「字根拆解」（步驟 ②）→「詞素庫主頁」（步驟 ③）→「字卡拆解」（步驟 ④）
        controller.applyVocabDemoBeat(.highlightingWordFamily)
        XCTAssertEqual(controller.workspaceMode, .vocabLibrary)
        XCTAssertEqual(controller.savedOnboardingVocabLemma, "critical")
        XCTAssertFalse(controller.isCursorHidden)

        controller.advanceVocabShowcaseToRootDrawer()
        XCTAssertEqual(controller.vocabDemoBeat, .focusingRootDrawer)
        XCTAssertEqual(controller.workspaceMode, .vocabLibrary)
        XCTAssertFalse(controller.isCursorHidden)

        controller.openMorphemeLibraryFromVocabRootDrawer()
        XCTAssertEqual(controller.vocabDemoBeat, .enteredMorphemeLibraryHome)
        XCTAssertEqual(controller.workspaceMode, .morphemeLibraryHome)
        XCTAssertFalse(controller.isCursorHidden)

        // 支援從詞素庫主頁返回單字庫，再重新進入
        controller.returnToVocabFromMorphemeHome()
        XCTAssertEqual(controller.vocabDemoBeat, .focusingRootDrawer)
        XCTAssertEqual(controller.workspaceMode, .vocabLibrary)
        controller.openMorphemeLibraryFromVocabRootDrawer()
        XCTAssertEqual(controller.workspaceMode, .morphemeLibraryHome)

        // 步驟 ③ → 步驟 ④：進入 #1 critical 互動詞素字卡拆解頁，支援切換 crit / -ical 方塊
        controller.openMorphemeCardBrowseFromHome()
        XCTAssertEqual(controller.vocabDemoBeat, .enteredMorphemeCardBrowse)
        XCTAssertEqual(controller.workspaceMode, .morphemeCardBrowse)
        XCTAssertEqual(controller.selectedMorphemeBrowseTile, .rootCrit)
        controller.selectMorphemeBrowseTile(.affixIcal)
        XCTAssertEqual(controller.selectedMorphemeBrowseTile, .affixIcal)

        // 支援從字卡返回詞素庫主頁，再點進字卡並直接返回閱讀區繼續 Unit 9（絕不進入測驗）
        controller.returnToMorphemeHomeFromCardBrowse()
        XCTAssertEqual(controller.workspaceMode, .morphemeLibraryHome)
        controller.openMorphemeCardBrowseFromHome()
        XCTAssertEqual(controller.selectedMorphemeBrowseTile, .rootCrit)

        controller.returnToReaderFromMorphemeTour()
        XCTAssertEqual(controller.phase, .manualPhraseExpandDemo)
        XCTAssertEqual(controller.workspaceMode, .reader)
        XCTAssertEqual(controller.focusedUnitIndex, 9)
        XCTAssertFalse(controller.isMainNavSidebarVisible)
        XCTAssertEqual(controller.criticalFamiliarity, .unknown)
        XCTAssertEqual(controller.savedOnboardingVocabLemma, "critical")

        // 保留舊呼叫相容驗證：在單字庫／詞素庫直接點返回文章庫同樣回到 Unit 9
        let compatController = OnboardingController(speechService: speech)
        compatController.jumpToPhase42Start()
        compatController.triggerInteractiveUnit7Translation()
        compatController.advanceFromInteractiveUnit7ToUnit8()
        compatController.applyVocabDemoBeat(.awaitingVocabNavClick)
        compatController.openVocabLibraryFromSidebar()
        compatController.applyVocabDemoBeat(.awaitingArticlesNavClick)
        compatController.returnToReaderFromVocabLibrary()
        XCTAssertEqual(compatController.vocabDemoBeat, .returnedToReader)
        XCTAssertEqual(compatController.workspaceMode, .reader)
        compatController.advanceFromVocabDemoToPhraseDemo()
        XCTAssertEqual(compatController.phase, .manualPhraseExpandDemo)
        XCTAssertEqual(compatController.focusedUnitIndex, 9)
    }

    func testOnboardingDirectoryStrictlyUsesMorphemeLibraryTerminology() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let onboardingDir = repoRoot.appendingPathComponent("Sources/ReadingApp/Onboarding", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: onboardingDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        for file in files {
            let content = try String(contentsOf: file, encoding: .utf8)
            XCTAssertFalse(content.contains("字根庫"), "\(file.lastPathComponent) 不得使用過時名詞「字根庫」，須統一為「詞素庫」")
        }
    }

    func testOnboardingUserFacingStringsDoNotLeakInternalUnitNumbers() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let onboardingDir = repoRoot.appendingPathComponent("Sources/ReadingApp/Onboarding", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: onboardingDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        let blockCommentRegex = try NSRegularExpression(pattern: #"/\*[\s\S]*?\*/"#)
        let lineCommentRegex = try NSRegularExpression(pattern: #"//.*"#)
        let stringLiteralRegex = try NSRegularExpression(pattern: #""(?:\\.|[^"\\])*""#)
        let unitNumberRegex = try NSRegularExpression(pattern: #"Unit\s+\d+"#, options: [.caseInsensitive])

        for file in files {
            let raw = try String(contentsOf: file, encoding: .utf8)
            let noBlock = blockCommentRegex.stringByReplacingMatches(
                in: raw,
                range: NSRange(raw.startIndex..., in: raw),
                withTemplate: ""
            )
            let codeOnly = lineCommentRegex.stringByReplacingMatches(
                in: noBlock,
                range: NSRange(noBlock.startIndex..., in: noBlock),
                withTemplate: ""
            )
            let matches = stringLiteralRegex.matches(
                in: codeOnly,
                range: NSRange(codeOnly.startIndex..., in: codeOnly)
            )
            for match in matches {
                if let range = Range(match.range, in: codeOnly) {
                    let literal = String(codeOnly[range])
                    let hasUnitNumber = unitNumberRegex.firstMatch(
                        in: literal,
                        range: NSRange(literal.startIndex..., in: literal)
                    ) != nil
                    XCTAssertFalse(hasUnitNumber, "\(file.lastPathComponent) 的介面字串不得包含內部編號：\(literal)")
                }
            }
        }
    }

    // MARK: - #99 第 3 句由使用者親手「多包一字」補選完整片語

    func testUnit9PhraseDemoExpandsFigureToFigureOutAndAdvancesToAIPitch() {
        let speech = FakePhase42SpeechSynthesizer()
        let controller = OnboardingController(speechService: speech, initialPhase: .manualPhraseExpandDemo)

        XCTAssertEqual(controller.phase, .manualPhraseExpandDemo)
        XCTAssertEqual(controller.focusedUnitIndex, 9)
        XCTAssertTrue(controller.isCursorHidden)
        XCTAssertFalse(controller.isSkipAvailable, "第 3 句前半自動點開查詞區期間，略過按鈕應同步隱藏")
        XCTAssertFalse(controller.isUnit9TranslationVisible)
        XCTAssertFalse(controller.isPhraseExpandedToFigureOut)

        controller.applyPhraseDemoBeat(.translationExpanded)
        XCTAssertTrue(controller.isUnit9TranslationVisible)
        XCTAssertFalse(controller.isPhraseExpandedToFigureOut)

        controller.applyPhraseDemoBeat(.singleWordLookupOpened)
        XCTAssertFalse(controller.isPhraseExpandedToFigureOut, "起點刻意僅選中單字 figure，尚未包成片語")
        XCTAssertTrue(controller.isCursorHidden)

        // 尚未交棒給使用者前，不可觸發多包一字或跳往第 4 句
        controller.triggerInteractivePhraseExpandRight()
        XCTAssertFalse(controller.isPhraseExpandedToFigureOut)
        controller.advanceFromPhraseDemoToAIPitch()
        XCTAssertEqual(controller.phase, .manualPhraseExpandDemo)

        // 原位交棒給使用者，恢復真實鼠標與鍵盤 → 操作
        controller.applyPhraseDemoBeat(.awaitingUserExpandRight)
        XCTAssertFalse(controller.isCursorHidden, "交由使用者操作「多包一字 →」時須恢復真實鼠標")
        XCTAssertFalse(controller.isSkipAvailable)
        XCTAssertFalse(controller.isPhraseExpandedToFigureOut)

        // 尚未親手多包一字展開片語前，按 ↓ 不得跳往第 4 句
        controller.advanceFromPhraseDemoToAIPitch()
        XCTAssertEqual(controller.phase, .manualPhraseExpandDemo)

        // 使用者親手點擊「多包一字 →」或按 → 展開為完整片語 figure out
        controller.triggerInteractivePhraseExpandRight()
        XCTAssertEqual(controller.phraseDemoBeat, .phraseExpanded)
        XCTAssertTrue(controller.isPhraseExpandedToFigureOut, "使用者操作多包一字後應展開為完整片語 figure out")
        XCTAssertFalse(controller.isCursorHidden, "展開片語後保留真實鼠標，讓使用者看完釋義再按 ↓ 或點下一句")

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
        XCTAssertFalse(controller.isSkipAvailable, "AI 接入畫面彈出前鼠標隱藏，略過按鈕同步隱藏")
        XCTAssertFalse(controller.isAIPitchSheetPresented)

        // 彈出 AI 接入畫面時同步原位交還真實鼠標
        controller.applyAIPitchBeat(.presentingAISheet)
        XCTAssertTrue(controller.isAIPitchSheetPresented)
        XCTAssertFalse(controller.isCursorHidden, "AI 接入畫面彈出時必須立即恢復真實鼠標供使用者選擇")
        XCTAssertFalse(controller.isSkipAvailable)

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
        XCTAssertFalse(controller.isSkipAvailable)

        // 展示完成後跨過分隔線銜接至 Phase 4-3 第 5 句（專有名詞辨識）
        controller.advanceFromPhase42ToPhase43()
        XCTAssertEqual(controller.phase, .properNounDemo)
        XCTAssertEqual(controller.focusedUnitIndex, 11)
        XCTAssertFalse(controller.didSkip)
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

        controller.advanceFromPhase42ToPhase43()
        XCTAssertEqual(controller.phase, .properNounDemo)
        XCTAssertEqual(controller.focusedUnitIndex, 11)
        XCTAssertFalse(controller.didSkip)
    }

    func testUnit10StorageModeDefaultsToKeychainClearsErrorOnSwitchAndKeepsDeclineAvailable() async {
        let speech = FakePhase42SpeechSynthesizer()
        let verifier = FakeOnboardingAIVerifier()
        verifier.nextResult = .failure(FakeOnboardingAIVerificationError.invalidAPIKey("金鑰驗證失敗"))

        let controller = OnboardingController(
            speechService: speech,
            aiVerifier: verifier,
            initialPhase: .aiTranslationPitchDemo
        )

        XCTAssertEqual(controller.selectedAPIKeyStorageMode, .keychain, "Unit 10 雙儲存模式預設須選中 macOS 鑰匙圈")
        controller.applyAIPitchBeat(.presentingAISheet)
        await controller.confirmAIConnection()
        XCTAssertEqual(controller.aiVerificationError, "金鑰驗證失敗")

        controller.selectAPIKeyStorageMode(.localEncryptedFile)
        XCTAssertEqual(controller.selectedAPIKeyStorageMode, .localEncryptedFile)
        XCTAssertNil(controller.aiVerificationError, "切換儲存方式時應清除舊錯誤提示")

        // 驗證失敗後仍可不阻塞地略過並維持離線翻譯
        controller.declineAIConnection()
        XCTAssertEqual(controller.phase, .aiOutcomeShowcase)
        XCTAssertEqual(controller.aiChoiceResult, .declinedOffline)
        XCTAssertFalse(controller.isAIPitchSheetPresented)
    }

    // MARK: - 4-2 鼠標隱藏與略過鈕同步規則、以及互動階段安全略過保證

    func testMidPhase42SkipIsDisabledAcrossAllPhase42Stages() {
        let speech = FakePhase42SpeechSynthesizer()
        let controller = OnboardingController(speechService: speech)
        controller.jumpToPhase42Start()
        XCTAssertFalse(controller.isCursorHidden)
        XCTAssertFalse(controller.isSkipAvailable, "Phase 4-2 不顯示略過按鈕")

        let genBefore = controller.phase42Generation
        controller.skip()
        XCTAssertEqual(controller.phase, .interactiveTranslatePrompt)
        XCTAssertEqual(controller.stepSkipBeat, .idle)
        XCTAssertEqual(controller.phase42Generation, genBefore)

        // 進入單字庫與片語擴充與 AI 接入彈窗時皆不顯示略過按鈕
        controller.triggerInteractiveUnit7Translation()
        controller.advanceFromInteractiveUnit7ToUnit8()
        controller.applyVocabDemoBeat(.awaitingVocabNavClick)
        controller.openVocabLibraryFromSidebar()
        XCTAssertFalse(controller.isSkipAvailable)
        controller.skip()
        XCTAssertEqual(controller.phase, .vocabLookupAndLibraryDemo)

        controller.returnToReaderFromVocabLibrary()
        controller.advanceFromVocabDemoToPhraseDemo()
        controller.applyPhraseDemoBeat(.awaitingUserExpandRight)
        XCTAssertFalse(controller.isSkipAvailable)
        controller.skip()
        XCTAssertEqual(controller.phase, .manualPhraseExpandDemo)

        controller.triggerInteractivePhraseExpandRight()
        controller.advanceFromPhraseDemoToAIPitch()
        controller.applyAIPitchBeat(.presentingAISheet)
        XCTAssertFalse(controller.isSkipAvailable)
        controller.skip()
        XCTAssertEqual(controller.phase, .aiTranslationPitchDemo)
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

        // 2. Unit 8 句下查詞（先顯示「+ 加入單字庫」並滑鼠點擊加入，再切為 1/2/3 熟悉度鍵帽）、左側欄提示點擊單字庫、單字庫詞族聚焦與提示點回文章庫
        let c8 = OnboardingController(speechService: FakePhase42SpeechSynthesizer(), initialPhase: .vocabLookupAndLibraryDemo)
        c8.selectTheme(.dark)
        c8.applyVocabDemoBeat(.lookupOpened)
        assertRenders(c8)
        c8.applyVocabDemoBeat(.cursorClickingAddVocab)
        assertRenders(c8)
        c8.applyVocabDemoBeat(.familiarityLearning2)
        assertRenders(c8)
        c8.applyVocabDemoBeat(.awaitingVocabNavClick)
        assertRenders(c8)
        c8.openVocabLibraryFromSidebar()
        c8.applyVocabDemoBeat(.highlightingWordFamily)
        assertRenders(c8)
        c8.applyVocabDemoBeat(.awaitingArticlesNavClick)
        assertRenders(c8)

        // 3. Unit 9 單字 figure 起點（含親手多包一字呼吸提示）與展開片語 figure out（含繼續下一句提示）
        let c9 = OnboardingController(speechService: FakePhase42SpeechSynthesizer(), initialPhase: .manualPhraseExpandDemo)
        c9.selectTheme(.light)
        c9.applyPhraseDemoBeat(.awaitingUserExpandRight)
        assertRenders(c9)
        c9.triggerInteractivePhraseExpandRight()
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
        c10Connect.advanceFromPhase42ToPhase43()
        assertRenders(c10Connect)

        let c10Decline = OnboardingController(
            speechService: FakePhase42SpeechSynthesizer(),
            initialPhase: .aiTranslationPitchDemo
        )
        c10Decline.applyAIPitchBeat(.presentingAISheet)
        c10Decline.declineAIConnection()
        assertRenders(c10Decline)
        c10Decline.advanceFromPhase42ToPhase43()
        assertRenders(c10Decline)
    }

    func testUnit10BlunderExclamationBurstSpreadsParticlesBeyondBlunderCard() async {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let speech = FakePhase42SpeechSynthesizer()
        let controller = OnboardingController(speechService: speech, initialPhase: .aiTranslationPitchDemo)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1140, height: 740),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let host = NSHostingView(rootView: OnboardingPreviewRootView(controller: controller))
        host.frame = NSRect(x: 0, y: 0, width: 1140, height: 740)
        win.contentView = host
        win.orderBack(nil)
        defer {
            host.rootView = OnboardingPreviewRootView(
                controller: OnboardingController(speechService: speech, initialPhase: .enteredMainApp)
            )
            win.orderOut(nil)
        }

        try? await Task.sleep(for: .milliseconds(200))
        controller.applyAIPitchBeat(.offlineBlunderRevealed)
        try? await Task.sleep(for: .milliseconds(650))
        host.layoutSubtreeIfNeeded()

        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            XCTFail("無法擷取 Unit 10 離線翻車視圖點陣圖")
            return
        }
        host.cacheDisplay(in: host.bounds, to: rep)

        var minY = Int.max
        var maxY = Int.min
        var maxX = Int.min
        var redPixelCount = 0
        // 翻車粒子採用 palette.hlUnknownDot (#D64545)，於 Display P3 視窗畫布下約為 (0.78, 0.31, 0.29)
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                if let c = rep.colorAt(x: x, y: y),
                   c.redComponent > 0.65 && c.greenComponent < 0.36 && c.blueComponent < 0.36 {
                    redPixelCount += 1
                    maxX = max(maxX, x)
                    minY = min(minY, y)
                    maxY = max(maxY, y)
                }
            }
        }

        // 若僅噴出第 1 顆驚嘆號（過去 `.equatable()` 吞掉 `@State` 的回歸缺陷），maxX 會停在 ~593 且垂直跨度僅 ~115pt。
        // 正常噴出整波 12 顆紅色驚嘆號時，右側與上下皆應有明顯粒子分布。
        XCTAssertGreaterThan(redPixelCount, 3800, "整波紅色驚嘆號應渲染大量紅色像素，避免只有單一粒子或卡片本體")
        XCTAssertGreaterThan(maxX, 750, "右側向外飛出的紅色驚嘆號應涵蓋卡片右半部")
        XCTAssertGreaterThan(maxY - minY, 180, "上下飛出的紅色驚嘆號應超出亂碼卡片本身高度")
    }
}
