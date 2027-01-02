import AppKit
import Foundation
import Security
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

@MainActor
private final class FakePhase43SpeechSynthesizer: SpeechSynthesizing {
    private(set) var isSpeaking: Bool = false
    private(set) var currentText: String? = nil
    var speechRate: SpeechRate = .standard
    var onSpeakingStateChanged: (@MainActor (Bool) -> Void)? = nil

    func speak(_ text: String) {
        isSpeaking = true
        currentText = text
        onSpeakingStateChanged?(true)
    }

    func toggleSpeak(_ text: String) {
        if isSpeaking && currentText == text {
            stop()
        } else {
            speak(text)
        }
    }

    func stop() {
        isSpeaking = false
        currentText = nil
        onSpeakingStateChanged?(false)
    }
}

private enum FakePhase43VerifyError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

@MainActor
private final class FakePhase43AIVerifier: OnboardingAIVerifying {
    var nextResult: Result<OnboardingAIConnectionOutcome, Error> = .success(
        OnboardingAIConnectionOutcome(
            provider: .google,
            primaryModelId: "gemini-2.5-flash",
            discoveredCount: 3,
            primaryInputTokenLimit: 1_048_576
        )
    )
    private(set) var requests: [OnboardingAIConnectionRequest] = []

    func verifyAndConnect(_ request: OnboardingAIConnectionRequest) async throws -> OnboardingAIConnectionOutcome {
        requests.append(request)
        return try nextResult.get()
    }
}

/// Phase 4-3 導覽進階 AI 閱讀輔助（#103 專有名詞辨識、#104 指代釐清、#105 紙頁柔光轉場與獨立沙盒主程式、#106 真實零額度 AI 驗證與設定頁連動）單元測試。
@MainActor
final class Onboarding43Tests: XCTestCase {

    // MARK: - #103 第 5 句（專有名詞辨識）、從 4-3 開始起跳與右下角未接 AI 補接入口

    func testPhase43ArticleFixturesContainUnits11And12WithCleanProperNounAndCoreferenceSpecs() {
        XCTAssertEqual(OnboardingArticleFixture.phase43Units.count, 2)
        XCTAssertEqual(OnboardingArticleFixture.allUnits.count, 13)
        XCTAssertEqual(OnboardingArticleFixture.allUnits.map(\.id), Array(0...12))

        XCTAssertTrue(OnboardingReaderStageView.mountsContinuousReadmeFromStart, "開場起即應全程常駐完整導覽文章與 README 附錄")

        XCTAssertEqual(
            OnboardingArticleFixture.unit11.text,
            "That is where the Transformer architecture shines: it weighs the whole passage together instead of guessing word by word."
        )
        XCTAssertEqual(
            OnboardingArticleFixture.unit11.highlights,
            [OnboardingTextHighlight(term: "Transformer", kind: .properNoun)]
        )
        XCTAssertEqual(
            OnboardingArticleFixture.unit12.text,
            "It turns tangled long-form essays into clear, readable stories you can actually enjoy from start to finish."
        )

        let properSpec = OnboardingPhase43Fixtures.transformerProperNounSpec
        XCTAssertEqual(properSpec.headword, "Transformer")
        XCTAssertEqual(properSpec.ipa, "")
        XCTAssertEqual(properSpec.badgeLabel, "專有名詞")
        XCTAssertEqual(properSpec.counterpartEnglish, "transformer")
        XCTAssertTrue(properSpec.counterpartZhBrief.contains("變壓器"))
        XCTAssertFalse(properSpec.explanationZh.contains("字卡測驗"), "第 5 句專有名詞說明不可提及字卡測驗")
        XCTAssertFalse(OnboardingPhase43Fixtures.properNounCalloutDetail.contains("字卡測驗"))

        let corefSpec = OnboardingPhase43Fixtures.coreferenceSpec
        XCTAssertEqual(corefSpec.pronoun, "It")
        XCTAssertEqual(corefSpec.ipa, "/ɪt/")
        XCTAssertEqual(corefSpec.targetTerm, "Transformer architecture")
        XCTAssertEqual(corefSpec.targetSequence, ["Transformer", "architecture"])
        XCTAssertEqual(corefSpec.targetUnitId, 11)
        XCTAssertEqual(corefSpec.examples.count, 3)
        XCTAssertFalse(corefSpec.summaryZh.isEmpty)
    }

    func testJumpToPhase43StartPreservesExpandedStateAndStartsAtUnit11ProperNounDemo() {
        let speech = FakePhase43SpeechSynthesizer()
        let controller = OnboardingController(speechService: speech, initialPhase: .speechRateSelection)
        controller.selectTheme(.dark)
        controller.selectFontSize(.large)
        controller.selectSpeechRateAndAudition(.fast)
        XCTAssertTrue(controller.isSpeaking)

        controller.jumpToPhase43Start()

        XCTAssertFalse(controller.isSpeaking)
        XCTAssertEqual(controller.phase, .properNounDemo)
        XCTAssertTrue(controller.phase.isPhase43)
        XCTAssertEqual(controller.focusedUnitIndex, 11)
        XCTAssertEqual(controller.properNounDemoBeat, .focusArrived)
        XCTAssertTrue(controller.isTitleTranslationVisible)
        XCTAssertTrue(controller.isClosingTranslationVisible)
        XCTAssertTrue(controller.isUnit7TranslationVisible)
        XCTAssertTrue(controller.isUnit8TranslationVisible)
        XCTAssertTrue(controller.isUnit9TranslationVisible)
        XCTAssertNotNil(controller.unit10DisplayedTranslation)
        XCTAssertFalse(controller.isUnit11TranslationVisible)
        XCTAssertEqual(controller.selectedTheme, .dark)
        XCTAssertEqual(controller.selectedFontSize, .large)
        XCTAssertEqual(controller.selectedSpeechRate, .fast)
        XCTAssertTrue(controller.isCursorHidden, "模擬鼠標開頭點擊期間暫隱藏真實鼠標")
        XCTAssertFalse(controller.isLateAIConnectButtonVisible, "真實鼠標隱藏期間同步隱藏右下角可點按鈕")

        controller.applyProperNounDemoBeat(.properNounLookupOpened)
        XCTAssertFalse(controller.isCursorHidden)
        XCTAssertTrue(controller.isLateAIConnectButtonVisible, "查詞卡展開、真實鼠標恢復後，未接 AI 應顯示右下角補接小按鈕")
    }

    func testUnit11ProperNounDemoBeatsAndLateAIConnectHidesReminderInUnit11AndUnit12() async {
        let speech = FakePhase43SpeechSynthesizer()
        let verifier = FakePhase43AIVerifier()
        let controller = OnboardingController(
            speechService: speech,
            aiVerifier: verifier,
            initialPhase: .aiOutcomeShowcase
        )

        // 先從 4-2 結尾無縫銜接進入 4-3 第 5 句
        controller.advanceFromPhase42ToPhase43()
        XCTAssertEqual(controller.phase, .properNounDemo)
        XCTAssertEqual(controller.focusedUnitIndex, 11)
        XCTAssertTrue(controller.isCursorHidden)
        XCTAssertFalse(controller.isSkipAvailable)
        XCTAssertFalse(controller.isLateAIConnectButtonVisible)

        controller.applyProperNounDemoBeat(.translationExpanded)
        XCTAssertTrue(controller.isUnit11TranslationVisible)
        XCTAssertTrue(controller.isCursorHidden)

        controller.applyProperNounDemoBeat(.properNounLookupOpened)
        XCTAssertFalse(controller.isCursorHidden, "查詞卡開啟後恢復真實鼠標，方便點擊右下角補接按鈕或略過")
        XCTAssertTrue(controller.isSkipAvailable)
        XCTAssertTrue(controller.isLateAIConnectButtonVisible)

        controller.applyProperNounDemoBeat(.calloutRevealed)
        XCTAssertTrue(controller.isLateAIConnectButtonVisible)

        // 點擊右下角未接 AI 補接小按鈕：暫停運鏡並開啟同一個 AI 接入視窗
        let genBeforePause = controller.phase42Generation
        controller.presentLateAIConnectSheet()
        XCTAssertTrue(controller.isPausedForLateAIConnect)
        XCTAssertTrue(controller.isAIPitchSheetPresented)
        XCTAssertFalse(controller.isCursorHidden)
        XCTAssertFalse(controller.isLateAIConnectButtonVisible, "彈窗開啟期間隱藏右下角按鈕避免重複觸發")
        XCTAssertEqual(controller.phase42Generation, genBeforePause + 1)

        // 驗證失敗不離開第 5 句
        verifier.nextResult = .failure(FakePhase43VerifyError.message("金鑰錯誤，請再試一次"))
        controller.updateAIKeyDraft("bad-key")
        await controller.confirmAIConnection()
        XCTAssertEqual(controller.phase, .properNounDemo)
        XCTAssertTrue(controller.isAIPitchSheetPresented)
        XCTAssertEqual(controller.aiVerificationError, "金鑰錯誤，請再試一次")

        // 補接成功後留在本階段續播，且後續不再顯示補接小按鈕
        verifier.nextResult = .success(
            OnboardingAIConnectionOutcome(
                provider: .google,
                primaryModelId: "gemini-2.5-flash",
                discoveredCount: 4,
                primaryInputTokenLimit: 1_048_576
            )
        )
        controller.updateAIKeyDraft("AIza-valid-key")
        await controller.confirmAIConnection()

        XCTAssertEqual(controller.phase, .properNounDemo)
        XCTAssertTrue(controller.hasConnectedAI)
        XCTAssertEqual(controller.verifiedAIConnectionRequest?.apiKey, "AIza-valid-key")
        XCTAssertFalse(controller.isAIPitchSheetPresented)
        XCTAssertFalse(controller.isPausedForLateAIConnect)
        XCTAssertFalse(controller.isLateAIConnectButtonVisible, "補接成功後第 5 句不再顯示右下角提醒")

        // 推進至第 6 句後仍不顯示補接按鈕
        controller.advanceFromProperNounDemoToCoreferenceDemo()
        XCTAssertEqual(controller.phase, .coreferenceDemo)
        XCTAssertEqual(controller.focusedUnitIndex, 12)
        XCTAssertFalse(controller.isLateAIConnectButtonVisible, "已在第 5 句補接成功者，第 6 句不應重複顯示補接提醒")
    }

    // MARK: - #104 第 6 句（指代釐清）運鏡推進與未接 AI 補接互動

    func testUnit12CoreferenceDemoBeatsDeclineLateConnectResumesAndBeginsTransition() {
        let speech = FakePhase43SpeechSynthesizer()
        let controller = OnboardingController(speechService: speech, initialPhase: .coreferenceDemo)

        XCTAssertEqual(controller.phase, .coreferenceDemo)
        XCTAssertEqual(controller.focusedUnitIndex, 12)
        XCTAssertEqual(controller.coreferenceDemoBeat, .focusArrived)
        XCTAssertFalse(controller.isUnit12TranslationVisible)
        XCTAssertTrue(controller.isCursorHidden)
        XCTAssertFalse(controller.isLateAIConnectButtonVisible)

        controller.applyCoreferenceDemoBeat(.translationExpanded)
        XCTAssertTrue(controller.isUnit12TranslationVisible)

        controller.applyCoreferenceDemoBeat(.coreferenceResolved)
        XCTAssertFalse(controller.isCursorHidden)
        XCTAssertTrue(controller.isSkipAvailable)
        XCTAssertTrue(controller.isLateAIConnectButtonVisible)

        controller.applyCoreferenceDemoBeat(.calloutRevealed)
        XCTAssertTrue(controller.isLateAIConnectButtonVisible)

        // 點開右下角補接視窗後選擇維持離線，仍留在本階段並恢復運鏡
        controller.presentLateAIConnectSheet()
        XCTAssertTrue(controller.isAIPitchSheetPresented)
        XCTAssertTrue(controller.isPausedForLateAIConnect)

        let genBeforeDecline = controller.phase42Generation
        controller.declineAIConnection()
        XCTAssertEqual(controller.phase, .coreferenceDemo)
        XCTAssertFalse(controller.isAIPitchSheetPresented)
        XCTAssertFalse(controller.isPausedForLateAIConnect)
        XCTAssertEqual(controller.aiChoiceResult, .declinedOffline)
        XCTAssertTrue(controller.isLateAIConnectButtonVisible)
        XCTAssertEqual(controller.phase42Generation, genBeforeDecline + 1)

        // 第 6 句結束後觸發方案 C 轉場進入主應用程式
        controller.beginTransitionToMainApp()
        XCTAssertEqual(controller.phase, .transitioningToMainApp)
        XCTAssertFalse(controller.didSkip)
        XCTAssertFalse(controller.isCursorHidden)
        XCTAssertFalse(controller.isSkipAvailable)
        XCTAssertFalse(controller.isLateAIConnectButtonVisible)

        controller.applyTransitionBeat(.paperLifting)
        XCTAssertEqual(controller.transitionBeat, .paperLifting)
        controller.applyTransitionBeat(.glowRevealingApp)
        XCTAssertEqual(controller.transitionBeat, .glowRevealingApp)
        controller.applyTransitionBeat(.settlingFocus)
        XCTAssertEqual(controller.transitionBeat, .settlingFocus)

        controller.completeTransitionToMainApp()
        XCTAssertEqual(controller.phase, .enteredMainApp)
        XCTAssertFalse(controller.isCursorHidden)
        XCTAssertFalse(controller.isSkipAvailable)
    }

    // MARK: - #105 方案 C 轉場（正常結束與中途略過）、隔離沙盒乾淨度、4-1 設定同步與設定頁重播入口

    func testSandboxHostCreatesIsolatedFreshDirectorySyncsPreferencesKeepsZeroDataAndReplays() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("onboarding43-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let speech = FakePhase43SpeechSynthesizer()
        let hostA = OnboardingSandboxHost.makePreviewHost(
            baseTempDirectory: tempRoot,
            aiTransport: FakeMockAITransport { _ in AIHTTPResponse(statusCode: 200, data: Data("{}".utf8)) },
            aiVerifier: FakePhase43AIVerifier(),
            speechService: speech,
            loadReferenceDictionary: false,
            cleanupDirectoryOnDeinit: false
        )
        let hostB = OnboardingSandboxHost.makePreviewHost(
            baseTempDirectory: tempRoot,
            aiTransport: FakeMockAITransport { _ in AIHTTPResponse(statusCode: 200, data: Data("{}".utf8)) },
            aiVerifier: FakePhase43AIVerifier(),
            speechService: FakePhase43SpeechSynthesizer(),
            loadReferenceDictionary: false,
            cleanupDirectoryOnDeinit: false
        )

        // 每次啟動皆從頭開始，且各自擁有獨立暫存沙盒（絕不觸碰正式 Application Support/Glossa）
        XCTAssertEqual(hostA.controller.phase, .iconReveal)
        XCTAssertEqual(hostB.controller.phase, .iconReveal)
        XCTAssertNotEqual(hostA.sandboxDirectory, hostB.sandboxDirectory)
        XCTAssertFalse(hostA.sandboxDirectory.path.contains("Application Support/Glossa"))
        XCTAssertEqual(hostA.sandboxAppState.articles.count, 0)
        XCTAssertEqual(hostA.sandboxAppState.vocabCounts.all, 0)

        // 模擬 4-1 選完外觀、字級、語速，並經歷 4-2 收錄示範單字 critical，最後從 4-3 依序略過步驟進入主程式
        hostA.controller.selectTheme(.dark)
        hostA.controller.selectFontSize(.xlarge)
        hostA.controller.selectSpeechRateAndAudition(.fast)
        hostA.controller.jumpToPhase43Start()
        XCTAssertEqual(hostA.controller.savedOnboardingVocabLemma, "critical")

        // 專有名詞按略過 -> 上浮柔光轉場 -> 指代釐清
        hostA.controller.applyProperNounDemoBeat(.properNounLookupOpened)
        XCTAssertTrue(hostA.controller.isSkipAvailable)
        hostA.controller.skip()
        XCTAssertEqual(hostA.controller.stepSkipBeat, .paperLifting)
        XCTAssertEqual(hostA.controller.pendingStepSkipTarget, .coreferenceDemo)
        hostA.controller.commitPendingStepSkip()
        XCTAssertEqual(hostA.controller.phase, .coreferenceDemo)
        XCTAssertEqual(hostA.controller.stepSkipBeat, .glowRevealingApp)
        hostA.controller.applyStepSkipBeat(.settlingFocus)
        hostA.controller.completeStepSkipTransition()
        XCTAssertEqual(hostA.controller.stepSkipBeat, .idle)

        // 指代釐清按略過 -> 上浮柔光轉場 -> 快速掠過 README 收尾
        hostA.controller.applyCoreferenceDemoBeat(.coreferenceResolved)
        XCTAssertTrue(hostA.controller.isSkipAvailable)
        hostA.controller.skip()
        XCTAssertEqual(hostA.controller.stepSkipBeat, .paperLifting)
        XCTAssertEqual(hostA.controller.pendingStepSkipTarget, .outroShowcase)
        hostA.controller.commitPendingStepSkip()
        XCTAssertEqual(hostA.controller.phase, .outroShowcase)
        XCTAssertEqual(hostA.controller.outroBeat, .glidingReadme)
        hostA.controller.completeStepSkipTransition()

        // 轉場同步至沙盒主應用程式
        hostA.controller.beginTransitionToMainApp()
        hostA.syncOnboardingChoicesToSandboxIfNeeded()
        hostA.controller.completeTransitionToMainApp()
        XCTAssertEqual(hostA.controller.phase, .enteredMainApp)

        // 驗證 4-1 設定無縫套用、文章庫與單字庫保持 0 筆（無殘留 critical）
        XCTAssertEqual(hostA.sandboxAppState.preferences.theme, .dark)
        XCTAssertEqual(hostA.sandboxAppState.preferences.fontSize, .xlarge)
        XCTAssertEqual(hostA.sandboxAppState.preferences.speechRate, .fast)
        XCTAssertEqual(hostA.sandboxAppState.destination, .articles)
        XCTAssertFalse(hostA.sandboxAppState.sidebarCollapsed)
        XCTAssertEqual(hostA.sandboxAppState.articles.count, 0, "沙盒文章庫必須是乾淨 0 篇")
        XCTAssertEqual(hostA.sandboxAppState.vocabCounts.all, 0, "4-2 導覽示範單字 critical 不得殘留進沙盒單字庫")

        // 設定頁「重播導覽」按鈕透過 AppState 接縫重新觸發完整導覽流程
        hostA.sandboxAppState.destination = .settings
        hostA.sandboxAppState.triggerReplayOnboarding()
        XCTAssertEqual(hostA.controller.phase, .iconReveal)
        XCTAssertFalse(hostA.controller.didSkip)
        XCTAssertFalse(hostA.didSyncToSandbox)

        // 若未掛載外層宿主（單獨使用 AppState），呼叫 triggerReplayOnboarding 安全回退並顯示導覽列小卡不崩潰
        hostA.sandboxAppState.onReplayOnboarding = nil
        hostA.sandboxAppState.triggerReplayOnboarding()
        XCTAssertFalse(hostA.sandboxAppState.sidebarNotices.items.isEmpty)
    }

    // MARK: - #106 真實零生成額度 AI 驗證器（Mock HTTP 全 5 家供應商）與沙盒設定頁連動

    func testZeroQuotaAIVerifierValidatesAllFiveProvidersUsingOnlyGetEndpoints() async throws {
        var recordedRequests: [URLRequest] = []
        let transport = FakeMockAITransport { request in
            recordedRequests.append(request)
            let url = request.url?.absoluteString ?? ""
            XCTAssertEqual(request.httpMethod, "GET", "零額度驗證僅允許 GET 端點，嚴禁呼叫生成 POST 端點")

            if url.contains("generativelanguage.googleapis.com") {
                XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "AIza-test")
                let json = """
                {"models":[
                  {"name":"models/embedding-001","supportedGenerationMethods":["embedContent"]},
                  {"name":"models/gemini-2.5-pro","displayName":"Gemini 2.5 Pro","supportedGenerationMethods":["generateContent"],"inputTokenLimit":1048576},
                  {"name":"models/gemini-2.5-flash","displayName":"Gemini 2.5 Flash","supportedGenerationMethods":["generateContent"],"inputTokenLimit":1048576}
                ]}
                """
                return AIHTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if url.contains("api.openai.com") {
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-openai-test")
                let json = #"{"data":[{"id":"whisper-1"},{"id":"gpt-4.1-mini","context_window":1047576}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if url.contains("api.anthropic.com") {
                XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "sk-ant-test")
                XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")
                let json = #"{"data":[{"id":"claude-3-5-haiku-20241022","display_name":"Claude 3.5 Haiku"}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if url.contains("openrouter.ai/api/v1/key") {
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-or-test")
                return AIHTTPResponse(statusCode: 200, data: Data(#"{"data":{"label":"ok"}}"#.utf8))
            }
            if url.contains("openrouter.ai/api/v1/models") {
                let json = #"{"data":[{"id":"google/gemini-2.5-flash","context_length":1000000}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if url.contains("localhost:11434/v1/models") {
                let json = #"{"data":[{"id":"qwen2.5:7b","context_length":32768}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            return AIHTTPResponse(statusCode: 404, data: Data())
        }

        let verifier = ZeroQuotaOnboardingAIVerifier(transport: transport)

        let google = try await verifier.verifyAndConnect(.init(provider: .google, apiKey: "AIza-test"))
        XCTAssertEqual(google.primaryModelId, "gemini-2.5-flash")
        XCTAssertEqual(google.discoveredCount, 2)
        XCTAssertEqual(google.primaryInputTokenLimit, 1_048_576)

        let openai = try await verifier.verifyAndConnect(.init(provider: .openai, apiKey: "sk-openai-test"))
        XCTAssertEqual(openai.primaryModelId, "gpt-4.1-mini")
        XCTAssertEqual(openai.discoveredCount, 2)

        let anthropic = try await verifier.verifyAndConnect(.init(provider: .anthropic, apiKey: "sk-ant-test"))
        XCTAssertEqual(anthropic.primaryModelId, "claude-3-5-haiku-20241022")

        let openrouter = try await verifier.verifyAndConnect(.init(provider: .openrouter, apiKey: "sk-or-test"))
        XCTAssertEqual(openrouter.primaryModelId, "google/gemini-2.5-flash")

        let local = try await verifier.verifyAndConnect(
            .init(provider: .openaiCompatible, apiKey: "", customBaseURL: "http://localhost:11434/v1")
        )
        XCTAssertEqual(local.primaryModelId, "qwen2.5:7b")
        XCTAssertEqual(local.primaryInputTokenLimit, 32_768)

        XCTAssertEqual(recordedRequests.count, 6, "OpenRouter 額外走 /key + /models，其餘 4 家各走 /models，皆無生成呼叫")
    }

    func testZeroQuotaAIVerifierReturnsClearTraditionalChineseErrorsOnFailure() async {
        // 1. 空白金鑰（非本機供應商）
        do {
            let verifier = ZeroQuotaOnboardingAIVerifier(transport: FakeMockAITransport { _ in
                XCTFail("空白金鑰不得發起網路請求")
                return AIHTTPResponse(statusCode: 500, data: Data())
            })
            _ = try await verifier.verifyAndConnect(.init(provider: .google, apiKey: "   "))
            XCTFail("應丟出 missingAPIKey")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("API Key"))
        }

        // 2. 無效金鑰（HTTP 401）
        do {
            let verifier = ZeroQuotaOnboardingAIVerifier(transport: FakeMockAITransport { _ in
                AIHTTPResponse(statusCode: 401, data: Data(#"{"error":{"message":"API key not valid"}}"#.utf8))
            })
            _ = try await verifier.verifyAndConnect(.init(provider: .openai, apiKey: "sk-invalid"))
            XCTFail("應丟出 invalidAPIKey")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("無效"))
        }

        // 3. OpenRouter 失效金鑰於 /key 即刻攔截（不誤判 200 /models）
        do {
            let verifier = ZeroQuotaOnboardingAIVerifier(transport: FakeMockAITransport { req in
                if req.url?.path.hasSuffix("/key") == true {
                    return AIHTTPResponse(statusCode: 401, data: Data(#"{"error":{"message":"User not found"}}"#.utf8))
                }
                return AIHTTPResponse(statusCode: 200, data: Data(#"{"data":[{"id":"m1"}]}"#.utf8))
            })
            _ = try await verifier.verifyAndConnect(.init(provider: .openrouter, apiKey: "sk-or-bad"))
            XCTFail("OpenRouter 無效金鑰應被 /key 攔截")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("無效"))
        }

        // 4. 錯誤自訂端點網址
        do {
            let verifier = ZeroQuotaOnboardingAIVerifier(transport: FakeMockAITransport { _ in
                AIHTTPResponse(statusCode: 200, data: Data())
            })
            _ = try await verifier.verifyAndConnect(
                .init(provider: .openaiCompatible, apiKey: "", customBaseURL: "not-a-valid-url")
            )
            XCTFail("錯誤網址應拋出錯誤")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("端點網址"))
        }

        // 5. 網路錯誤
        do {
            let verifier = ZeroQuotaOnboardingAIVerifier(transport: FakeMockAITransport { _ in
                throw URLError(.notConnectedToInternet)
            })
            _ = try await verifier.verifyAndConnect(.init(provider: .anthropic, apiKey: "sk-ant-offline"))
            XCTFail("網路斷線應拋出錯誤")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("無法連線"))
        }

        // 6. 端點回傳空模型清單
        do {
            let verifier = ZeroQuotaOnboardingAIVerifier(transport: FakeMockAITransport { _ in
                AIHTTPResponse(statusCode: 200, data: Data(#"{"data":[]}"#.utf8))
            })
            _ = try await verifier.verifyAndConnect(
                .init(provider: .openaiCompatible, apiKey: "", customBaseURL: "http://localhost:11434/v1")
            )
            XCTFail("空模型清單應拋出錯誤")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("未回傳任何可用文字模型"))
        }
    }

    func testLateAIConnectInPhase43SyncsVerifiedSettingsToIsolatedSandboxWithoutTouchingKeychain() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("onboarding43-ai-sync-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let transport = FakeMockAITransport { request in
            XCTAssertEqual(request.httpMethod, "GET")
            let json = #"{"data":[{"id":"claude-3-5-haiku-20241022","display_name":"Claude 3.5 Haiku","max_input_tokens":200000}]}"#
            return AIHTTPResponse(statusCode: 200, data: Data(json.utf8))
        }

        let host = OnboardingSandboxHost.makePreviewHost(
            baseTempDirectory: tempRoot,
            aiTransport: transport,
            speechService: FakePhase43SpeechSynthesizer(),
            initialPhase: .properNounDemo,
            loadReferenceDictionary: false,
            cleanupDirectoryOnDeinit: false
        )

        // 在第 5 句透過右下角補接小按鈕填入 Anthropic 金鑰並通過零額度驗證
        host.controller.presentLateAIConnectSheet()
        host.controller.selectAIProvider(.anthropic)
        host.controller.updateAIKeyDraft("sk-ant-sandbox-only-key")
        await host.controller.confirmAIConnection()

        XCTAssertTrue(host.controller.hasConnectedAI)
        XCTAssertFalse(host.controller.isLateAIConnectButtonVisible)

        // 推進到第 6 句後轉場進入沙盒主應用程式
        host.controller.advanceFromProperNounDemoToCoreferenceDemo()
        host.controller.beginTransitionToMainApp()
        host.syncOnboardingChoicesToSandboxIfNeeded()
        host.controller.completeTransitionToMainApp()

        // 驗證沙盒主應用程式設定頁即時連動，且完全隔離於純記憶體金鑰庫
        XCTAssertEqual(host.sandboxAppState.apiKey(for: .anthropic), "sk-ant-sandbox-only-key")
        XCTAssertEqual(host.sandboxAppState.aiSettings.queue.first?.provider, .anthropic)
        XCTAssertEqual(host.sandboxAppState.aiSettings.queue.first?.modelId, "claude-3-5-haiku-20241022")
        XCTAssertEqual(host.sandboxAppState.aiSettings.queue.first?.inputTokenLimit, 200_000)
        XCTAssertEqual(host.sandboxAppState.articles.count, 0)
        XCTAssertEqual(host.sandboxAppState.vocabCounts.all, 0)
    }

    // MARK: - Phase 4-3 視覺狀態與三主題渲染驗證

    func testPhase43ProperNounCoreferenceAndPlanCTransitionRenderCleanlyAcrossThemes() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("onboarding43-render-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let hostView = NSHostingView(rootView: AnyView(EmptyView()))
        hostView.frame = NSRect(origin: .zero, size: CGSize(width: 1140, height: 740))
        defer {
            hostView.rootView = AnyView(EmptyView())
            hostView.layoutSubtreeIfNeeded()
        }

        for theme in [AppTheme.paper, .light, .dark] {
            let sandboxHost = OnboardingSandboxHost.makePreviewHost(
                baseTempDirectory: tempRoot,
                aiTransport: FakeMockAITransport { _ in AIHTTPResponse(statusCode: 200, data: Data("{}".utf8)) },
                aiVerifier: FakePhase43AIVerifier(),
                speechService: FakePhase43SpeechSynthesizer(),
                initialPhase: .properNounDemo,
                loadReferenceDictionary: false,
                cleanupDirectoryOnDeinit: false
            )
            sandboxHost.controller.selectTheme(theme)
            sandboxHost.controller.applyProperNounDemoBeat(.calloutRevealed)

            hostView.rootView = AnyView(OnboardingPreviewHostView(host: sandboxHost))
            hostView.layoutSubtreeIfNeeded()
            XCTAssertEqual(hostView.frame.width, 1140)

            sandboxHost.controller.advanceFromProperNounDemoToCoreferenceDemo()
            sandboxHost.controller.applyCoreferenceDemoBeat(.calloutRevealed)
            hostView.layoutSubtreeIfNeeded()

            sandboxHost.controller.beginOutroShowcase()
            sandboxHost.controller.applyReadmeGlideAnchorIndex(OnboardingPhase43Fixtures.readmeGlideWaypointIndices.last)
            for outroBeat in OnboardingOutroBeat.allCases where outroBeat != .idle {
                sandboxHost.controller.applyOutroBeat(outroBeat)
                hostView.layoutSubtreeIfNeeded()
            }

            sandboxHost.controller.beginTransitionToMainApp()
            XCTAssertTrue(sandboxHost.controller.isShowingOutroFarewell)
            for beat in OnboardingTransitionBeat.allCases {
                sandboxHost.controller.applyTransitionBeat(beat)
                hostView.layoutSubtreeIfNeeded()
            }

            sandboxHost.controller.completeTransitionToMainApp()
            hostView.layoutSubtreeIfNeeded()
            XCTAssertEqual(sandboxHost.sandboxAppState.preferences.theme, theme)
        }
    }

    func testPhase43OutroReadmeFixtureAndDualGlowTransitionStateMachine() {
        let blocks = OnboardingPhase43Fixtures.readmeAppendixBlocks
        XCTAssertFalse(blocks.isEmpty)
        XCTAssertEqual(OnboardingPhase43Fixtures.outroFarewellWordmark, "導覽結束！")

        // 確認英文 README 文字完整且不含圖片 / GIF / SVG / HTML 標籤
        let combined = blocks.map { [$0.leadBold ?? "", $0.text].joined(separator: " ") }.joined(separator: "\n")
        XCTAssertTrue(combined.contains("Glossa is a native macOS English reading"))
        XCTAssertTrue(combined.contains("Core Features"))
        XCTAssertTrue(combined.contains("Architecture & Design"))
        XCTAssertTrue(combined.contains("Getting Started"))
        XCTAssertTrue(combined.contains("GNU General Public License v3.0"))
        XCTAssertFalse(combined.contains("<img"))
        XCTAssertFalse(combined.contains(".gif"))
        XCTAssertFalse(combined.contains(".png"))
        XCTAssertFalse(combined.contains(".svg"))

        let waypoints = OnboardingPhase43Fixtures.readmeGlideWaypointIndices
        XCTAssertEqual(waypoints.first, 0)
        XCTAssertEqual(waypoints.last, blocks.count - 1)
        XCTAssertTrue(waypoints.allSatisfy { blocks.indices.contains($0) })
        XCTAssertLessThan(OnboardingPhase43Fixtures.readmeGlideTotalDurationMs, 1000, "快速掠過 README 全程必須在 1 秒內完成")

        // 驗證第 6 句 -> 收尾滑過 README -> 第一次柔光切至「導覽結束！」 -> 第二次柔光回主程式
        let controller = OnboardingController(speechService: FakePhase43SpeechSynthesizer(), initialPhase: .coreferenceDemo)
        controller.beginOutroShowcase()
        XCTAssertEqual(controller.phase, .outroShowcase)
        XCTAssertTrue(controller.phase.isAutomatedCinema)
        XCTAssertTrue(controller.isCursorHidden)
        XCTAssertFalse(controller.isSkipAvailable)
        XCTAssertFalse(controller.isLateAIConnectButtonVisible)
        XCTAssertNil(controller.focusedUnitIndex)
        XCTAssertEqual(controller.outroBeat, .glidingReadme)
        XCTAssertFalse(controller.isShowingOutroFarewell)

        controller.applyReadmeGlideAnchorIndex(waypoints.last)
        XCTAssertEqual(controller.readmeGlideAnchorIndex, blocks.count - 1)

        controller.applyOutroBeat(.liftingReaderToGlow)
        XCTAssertTrue(controller.isShowingOutroFarewell)
        controller.applyOutroBeat(.farewellWordmarkRevealed)
        XCTAssertTrue(controller.isShowingOutroFarewell)
        controller.applyOutroBeat(.farewellWordmarkRetracted)
        XCTAssertTrue(controller.isShowingOutroFarewell)

        // 進入第二次上浮柔光轉場時，仍維持顯示結尾品牌頁，不閃回文章閱讀區
        controller.beginTransitionToMainApp()
        XCTAssertEqual(controller.phase, .transitioningToMainApp)
        XCTAssertFalse(controller.didSkip)
        XCTAssertTrue(controller.isShowingOutroFarewell)

        controller.completeTransitionToMainApp()
        XCTAssertEqual(controller.phase, .enteredMainApp)
        XCTAssertFalse(controller.isShowingOutroFarewell)

        // 專有名詞與指代釐清按略過皆走上浮柔光跳步，不直接跳離導覽
        let skippedProper = OnboardingController(speechService: FakePhase43SpeechSynthesizer(), initialPhase: .properNounDemo)
        skippedProper.applyProperNounDemoBeat(.properNounLookupOpened)
        XCTAssertTrue(skippedProper.isSkipAvailable)
        skippedProper.skip()
        XCTAssertEqual(skippedProper.stepSkipBeat, .paperLifting)
        XCTAssertEqual(skippedProper.pendingStepSkipTarget, .coreferenceDemo)
        XCTAssertFalse(skippedProper.isSkipAvailable, "上浮柔光跳步期間不可重複點擊略過")
        skippedProper.commitPendingStepSkip()
        XCTAssertEqual(skippedProper.phase, .coreferenceDemo)
        XCTAssertEqual(skippedProper.stepSkipBeat, .glowRevealingApp)
        skippedProper.completeStepSkipTransition()
        XCTAssertEqual(skippedProper.stepSkipBeat, .idle)

        skippedProper.applyCoreferenceDemoBeat(.coreferenceResolved)
        XCTAssertTrue(skippedProper.isSkipAvailable)
        skippedProper.skip()
        XCTAssertEqual(skippedProper.stepSkipBeat, .paperLifting)
        XCTAssertEqual(skippedProper.pendingStepSkipTarget, .outroShowcase)
        skippedProper.commitPendingStepSkip()
        XCTAssertEqual(skippedProper.phase, .outroShowcase)
        XCTAssertEqual(skippedProper.outroBeat, .glidingReadme)
        skippedProper.completeStepSkipTransition()
        XCTAssertEqual(skippedProper.stepSkipBeat, .idle)
    }

    func testMainAppHostShowsOnboardingOnlyOnFirstLaunchAndSkipsForReturningOrExistingUsers() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("onboarding-main-host-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        // 1. 全新使用者首次開啟：應自動進入導覽；完成後寫入已導覽標記，第二次開啟直接進主畫面且保留設定
        let freshDBPath = tempRoot.appendingPathComponent("fresh.sqlite").path
        let freshService = try ReadingService(userDBPath: freshDBPath, apiKeyStore: InMemoryAPIKeyStore())
        let freshAppState = AppState(service: freshService, didUserDatabaseExistBeforeLaunch: false)
        let firstLaunchHost = OnboardingSandboxHost.makeMainAppHost(
            appState: freshAppState,
            aiVerifier: FakePhase43AIVerifier(),
            speechService: FakePhase43SpeechSynthesizer()
        )
        XCTAssertEqual(firstLaunchHost.controller.phase, .iconReveal, "首次開啟正式 App 應顯示導覽")
        XCTAssertEqual(try freshService.getOnboardingCompleted(), false)

        firstLaunchHost.controller.selectTheme(.dark)
        firstLaunchHost.controller.selectFontSize(.large)
        firstLaunchHost.controller.jumpToPhase43Start()
        firstLaunchHost.controller.advanceFromProperNounDemoToCoreferenceDemo()
        firstLaunchHost.controller.beginTransitionToMainApp()
        firstLaunchHost.syncOnboardingChoicesToSandboxIfNeeded()
        firstLaunchHost.controller.completeTransitionToMainApp()
        XCTAssertEqual(try freshService.getOnboardingCompleted(), true)

        let secondLaunchService = try ReadingService(userDBPath: freshDBPath, apiKeyStore: InMemoryAPIKeyStore())
        let secondLaunchState = AppState(service: secondLaunchService, didUserDatabaseExistBeforeLaunch: true)
        let secondLaunchHost = OnboardingSandboxHost.makeMainAppHost(
            appState: secondLaunchState,
            aiVerifier: FakePhase43AIVerifier(),
            speechService: FakePhase43SpeechSynthesizer()
        )
        XCTAssertEqual(secondLaunchHost.controller.phase, .enteredMainApp, "非首次開啟正式 App 不應再出現導覽")
        XCTAssertEqual(secondLaunchState.preferences.theme, .dark)
        XCTAssertEqual(secondLaunchState.preferences.fontSize, .large)

        // 2. 更新前已使用過的既有資料庫（尚未有 hasCompletedOnboarding 鍵）：視為非首次，不打擾且不覆寫原本設定
        let legacyDBPath = tempRoot.appendingPathComponent("legacy.sqlite").path
        let legacyInitService = try ReadingService(userDBPath: legacyDBPath, apiKeyStore: InMemoryAPIKeyStore())
        try legacyInitService.savePreferences(AppPreferences(theme: .light, fontSize: .xlarge, speechRate: .fast))
        XCTAssertNil(try legacyInitService.getOnboardingCompleted())

        let legacyReopenService = try ReadingService(userDBPath: legacyDBPath, apiKeyStore: InMemoryAPIKeyStore())
        let legacyState = AppState(service: legacyReopenService, didUserDatabaseExistBeforeLaunch: true)
        let legacyHost = OnboardingSandboxHost.makeMainAppHost(
            appState: legacyState,
            aiVerifier: FakePhase43AIVerifier(),
            speechService: FakePhase43SpeechSynthesizer()
        )
        XCTAssertEqual(legacyHost.controller.phase, .enteredMainApp)
        XCTAssertTrue(legacyHost.didSyncToSandbox, "略過首次導覽時不得以預設值覆寫老使用者偏好")
        XCTAssertEqual(legacyState.preferences.theme, .light)
        XCTAssertEqual(legacyState.preferences.fontSize, .xlarge)
        XCTAssertEqual(legacyState.preferences.speechRate, .fast)
        XCTAssertEqual(try legacyReopenService.getOnboardingCompleted(), true)

        // 3. 在設定頁主動點「重播導覽」仍可從頭重播，且保留既有主題起點
        legacyState.triggerReplayOnboarding()
        XCTAssertEqual(legacyHost.controller.phase, .iconReveal)
        XCTAssertEqual(legacyHost.controller.selectedTheme, .light)
    }

    // MARK: - Phase 7-6 (#213) Unit 10 雙金鑰儲存模式與重播略過表單

    func testUnit10DualStorageModeWriteForLocalEncryptedFileAndKeychainWithoutInteractivePrompts() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("onboarding-76-dual-storage-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        // A. 首次導覽選擇「本機加密檔」：僅寫入加密檔，對鑰匙圈 0 讀取、0 寫入、0 刪除
        let fileCaseBackend = CountingKeychainBackend()
        let fileCaseURL = tempRoot.appendingPathComponent("local-mode-keys.enc")
        let fileCaseLocalStore = LocalEncryptedAPIKeyStore(
            fileURL: fileCaseURL,
            deviceIdentity: StaticTestDeviceIdentity()
        )
        let fileCasePrefs = InMemoryAPIKeyStoragePreferencesStore(storageMode: .keychain)
        let fileCaseDualStore = DualModeAPIKeyStore(
            keychainStore: KeychainAPIKeyStore(serviceName: "local.glossa.test-file", backend: fileCaseBackend),
            localFileStore: fileCaseLocalStore,
            preferencesStore: fileCasePrefs,
            currentAppVersion: "1.0.0"
        )
        let fileCaseService = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: nil,
            systemDictionary: SystemDictionaryService(),
            webFetcher: URLSessionWebFetcher(),
            aiTransport: FakeMockAITransport { _ in AIHTTPResponse(statusCode: 200, data: Data("{}".utf8)) },
            apiKeyStore: fileCaseDualStore,
            imageCache: ArticleImageCache(rootDirectory: tempRoot.appendingPathComponent("img-a", isDirectory: true))
        )
        let fileCaseState = AppState(service: fileCaseService, apiKeyStorageStore: fileCaseDualStore)
        let fileCaseHost = OnboardingSandboxHost.makeMainAppHost(
            appState: fileCaseState,
            aiVerifier: FakePhase43AIVerifier(),
            speechService: FakePhase43SpeechSynthesizer(),
            forceShowOnboarding: true
        )

        fileCaseHost.controller.jumpToPhase42Start()
        fileCaseHost.controller.triggerInteractiveUnit7Translation()
        fileCaseHost.controller.advanceFromInteractiveUnit7ToUnit8()
        fileCaseHost.controller.applyVocabDemoBeat(.awaitingVocabNavClick)
        fileCaseHost.controller.openVocabLibraryFromSidebar()
        fileCaseHost.controller.applyVocabDemoBeat(.awaitingArticlesNavClick)
        fileCaseHost.controller.returnToReaderFromVocabLibrary()
        fileCaseHost.controller.advanceFromVocabDemoToPhraseDemo()
        fileCaseHost.controller.applyPhraseDemoBeat(.awaitingUserExpandRight)
        fileCaseHost.controller.triggerInteractivePhraseExpandRight()
        fileCaseHost.controller.advanceFromPhraseDemoToAIPitch()
        XCTAssertEqual(fileCaseHost.controller.phase, .aiTranslationPitchDemo)
        fileCaseHost.controller.applyAIPitchBeat(.presentingAISheet)
        XCTAssertEqual(fileCaseHost.controller.selectedAPIKeyStorageMode, .keychain)

        fileCaseHost.controller.selectAPIKeyStorageMode(.localEncryptedFile)
        fileCaseHost.controller.selectAIProvider(.google)
        fileCaseHost.controller.updateAIKeyDraft("AIza-test-local-file-key")
        await fileCaseHost.controller.confirmAIConnection()

        fileCaseHost.controller.advanceFromPhase42ToPhase43()
        fileCaseHost.controller.advanceFromProperNounDemoToCoreferenceDemo()
        fileCaseHost.controller.beginTransitionToMainApp()
        fileCaseHost.syncOnboardingChoicesToSandboxIfNeeded()

        XCTAssertEqual(fileCaseState.apiKeyStorageMode, .localEncryptedFile)
        XCTAssertEqual(fileCasePrefs.storageMode, .localEncryptedFile)
        XCTAssertEqual(try fileCaseLocalStore.apiKey(for: .google), "AIza-test-local-file-key")
        XCTAssertEqual(fileCaseBackend.readCallCount, 0, "選擇本機加密檔時不得讀取鑰匙圈")
        XCTAssertEqual(fileCaseBackend.writeCallCount, 0, "選擇本機加密檔時不得寫入鑰匙圈")
        XCTAssertEqual(fileCaseBackend.deleteCallCount, 0, "選擇本機加密檔時不得刪除鑰匙圈")

        // B. 首次導覽維持預設「macOS 鑰匙圈」：僅寫入鑰匙圈（0 讀取、0 授權密碼窗），不建立加密檔
        let keychainCaseBackend = CountingKeychainBackend()
        let keychainCaseURL = tempRoot.appendingPathComponent("keychain-mode-keys.enc")
        let keychainCaseLocalStore = LocalEncryptedAPIKeyStore(
            fileURL: keychainCaseURL,
            deviceIdentity: StaticTestDeviceIdentity()
        )
        let keychainCasePrefs = InMemoryAPIKeyStoragePreferencesStore(storageMode: .keychain)
        let keychainCaseDualStore = DualModeAPIKeyStore(
            keychainStore: KeychainAPIKeyStore(serviceName: "local.glossa.test-kc", backend: keychainCaseBackend),
            localFileStore: keychainCaseLocalStore,
            preferencesStore: keychainCasePrefs,
            currentAppVersion: "1.0.0"
        )
        let keychainCaseService = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: nil,
            systemDictionary: SystemDictionaryService(),
            webFetcher: URLSessionWebFetcher(),
            aiTransport: FakeMockAITransport { _ in AIHTTPResponse(statusCode: 200, data: Data("{}".utf8)) },
            apiKeyStore: keychainCaseDualStore,
            imageCache: ArticleImageCache(rootDirectory: tempRoot.appendingPathComponent("img-b", isDirectory: true))
        )
        let keychainCaseState = AppState(service: keychainCaseService, apiKeyStorageStore: keychainCaseDualStore)
        let keychainCaseHost = OnboardingSandboxHost.makeMainAppHost(
            appState: keychainCaseState,
            aiVerifier: FakePhase43AIVerifier(),
            speechService: FakePhase43SpeechSynthesizer(),
            forceShowOnboarding: true
        )

        keychainCaseHost.controller.jumpToPhase42Start()
        keychainCaseHost.controller.triggerInteractiveUnit7Translation()
        keychainCaseHost.controller.advanceFromInteractiveUnit7ToUnit8()
        keychainCaseHost.controller.applyVocabDemoBeat(.awaitingVocabNavClick)
        keychainCaseHost.controller.openVocabLibraryFromSidebar()
        keychainCaseHost.controller.applyVocabDemoBeat(.awaitingArticlesNavClick)
        keychainCaseHost.controller.returnToReaderFromVocabLibrary()
        keychainCaseHost.controller.advanceFromVocabDemoToPhraseDemo()
        keychainCaseHost.controller.applyPhraseDemoBeat(.awaitingUserExpandRight)
        keychainCaseHost.controller.triggerInteractivePhraseExpandRight()
        keychainCaseHost.controller.advanceFromPhraseDemoToAIPitch()
        XCTAssertEqual(keychainCaseHost.controller.phase, .aiTranslationPitchDemo)
        keychainCaseHost.controller.applyAIPitchBeat(.presentingAISheet)
        keychainCaseHost.controller.updateAIKeyDraft("AIza-test-keychain-key")
        await keychainCaseHost.controller.confirmAIConnection()

        keychainCaseHost.controller.advanceFromPhase42ToPhase43()
        keychainCaseHost.controller.advanceFromProperNounDemoToCoreferenceDemo()
        keychainCaseHost.controller.beginTransitionToMainApp()
        keychainCaseHost.syncOnboardingChoicesToSandboxIfNeeded()

        XCTAssertEqual(keychainCaseState.apiKeyStorageMode, .keychain)
        XCTAssertEqual(keychainCasePrefs.storageMode, .keychain)
        XCTAssertEqual(keychainCaseBackend.readCallCount, 0, "全新開局寫入鑰匙圈時不應觸發讀取或授權彈窗")
        XCTAssertEqual(keychainCaseBackend.writeCallCount, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: keychainCaseURL.path))
    }

    func testUnit10ReplayModeSkipsAISheetAndLeavesExistingKeyAndStorageModeUntouched() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("onboarding-76-replay-skip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let backend = CountingKeychainBackend()
        let encURL = tempRoot.appendingPathComponent("existing-keys.enc")
        let localStore = LocalEncryptedAPIKeyStore(fileURL: encURL, deviceIdentity: StaticTestDeviceIdentity())
        try localStore.setAPIKey("existing-local-secret", for: .anthropic)
        let prefs = InMemoryAPIKeyStoragePreferencesStore(storageMode: .localEncryptedFile)
        let dualStore = DualModeAPIKeyStore(
            keychainStore: KeychainAPIKeyStore(serviceName: "local.glossa.test-replay", backend: backend),
            localFileStore: localStore,
            preferencesStore: prefs,
            currentAppVersion: "1.0.0"
        )
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: nil,
            systemDictionary: SystemDictionaryService(),
            webFetcher: URLSessionWebFetcher(),
            aiTransport: FakeMockAITransport { _ in AIHTTPResponse(statusCode: 200, data: Data("{}".utf8)) },
            apiKeyStore: dualStore,
            imageCache: ArticleImageCache(rootDirectory: tempRoot.appendingPathComponent("img-replay", isDirectory: true))
        )
        let appState = AppState(service: service, apiKeyStorageStore: dualStore)
        var initialAI = appState.aiSettings
        initialAI.queue = [AIModelConfig(provider: .anthropic, modelId: "claude-existing", inputTokenLimit: 200_000)]
        appState.saveAISettings(initialAI)

        let host = OnboardingSandboxHost.makeMainAppHost(
            appState: appState,
            aiVerifier: FakePhase43AIVerifier(),
            speechService: FakePhase43SpeechSynthesizer(),
            forceShowOnboarding: false
        )
        XCTAssertEqual(host.controller.phase, .enteredMainApp)

        appState.triggerReplayOnboarding()
        XCTAssertTrue(host.controller.isReplayMode)
        XCTAssertEqual(host.controller.selectedAPIKeyStorageMode, .localEncryptedFile)

        host.controller.jumpToPhase42Start()
        host.controller.triggerInteractiveUnit7Translation()
        host.controller.advanceFromInteractiveUnit7ToUnit8()
        host.controller.applyVocabDemoBeat(.awaitingVocabNavClick)
        host.controller.openVocabLibraryFromSidebar()
        host.controller.applyVocabDemoBeat(.awaitingArticlesNavClick)
        host.controller.returnToReaderFromVocabLibrary()
        host.controller.advanceFromVocabDemoToPhraseDemo()
        host.controller.applyPhraseDemoBeat(.awaitingUserExpandRight)
        host.controller.triggerInteractivePhraseExpandRight()
        host.controller.advanceFromPhraseDemoToAIPitch()
        XCTAssertEqual(host.controller.phase, .aiTranslationPitchDemo)

        // 重播模式下即便推進到 presentingAISheet 節拍也不得彈出表單
        host.controller.applyAIPitchBeat(.offlineBlunderRevealed)
        host.controller.applyAIPitchBeat(.presentingAISheet)
        XCTAssertFalse(host.controller.isAIPitchSheetPresented, "重播導覽於 Unit 10 不得彈出 API Key 輸入表單")

        host.controller.advanceUnit10ReplaySkipToProperNoun()
        XCTAssertEqual(host.controller.phase, .properNounDemo)
        XCTAssertEqual(host.controller.focusedUnitIndex, 11)
        XCTAssertEqual(host.controller.aiChoiceResult, .none)

        // 完成重播並同步偏好後，既有金鑰、儲存模式與 AI 佇列須完全不變
        host.controller.advanceFromProperNounDemoToCoreferenceDemo()
        host.controller.beginTransitionToMainApp()
        host.syncOnboardingChoicesToSandboxIfNeeded()

        XCTAssertEqual(appState.apiKeyStorageMode, .localEncryptedFile)
        XCTAssertEqual(prefs.storageMode, .localEncryptedFile)
        XCTAssertEqual(try localStore.apiKey(for: .anthropic), "existing-local-secret")
        XCTAssertEqual(appState.aiSettings.queue.first?.modelId, "claude-existing")
        XCTAssertEqual(backend.readCallCount, 0)
        XCTAssertEqual(backend.writeCallCount, 0)
        XCTAssertEqual(backend.deleteCallCount, 0)
    }

    func testUnit11AndUnit12PostAnimationHoldDurationsAreHalved() {
        // 原本有效停留為 Unit 11 = 4200 + 1100 = 5300ms、Unit 12 = 4400 + 1100 = 5500ms，#215 砍半至 2.5~3.0 秒
        XCTAssertTrue((2500...3000).contains(OnboardingPhase43Fixtures.unit11CalloutHoldMs))
        XCTAssertTrue((2500...3000).contains(OnboardingPhase43Fixtures.unit12CalloutHoldMs))
        XCTAssertEqual(OnboardingPhase43Fixtures.lateAIResumeCalloutBufferMs, 1100)
    }

    func testCoreferenceTargetGeometryGroupingAndPlanEndpoints() {
        let columnRect = CGRect(x: 68, y: 0, width: 820, height: 600)
        let pronounRect = CGRect(x: 92, y: 310, width: 24, height: 28)

        // 1. 單行先行詞（Transformer architecture 同在一行）
        let t1Single = CGRect(x: 210, y: 120, width: 120, height: 26)
        let t2Single = CGRect(x: 336, y: 120, width: 118, height: 26)
        let singleAnchors: [OnboardingCorefGeomAnchor: CGRect] = [
            .columnFrame: columnRect,
            .pronounWord: pronounRect,
            .antecedentToken(4): t1Single,
            .antecedentToken(5): t2Single
        ]
        let singleGeom = OnboardingCoreferenceConnectorOverlay.resolveTargetGeometry(anchors: singleAnchors, lineTolerance: 12)
        XCTAssertEqual(singleGeom?.isSingleLine, true)
        XCTAssertEqual(singleGeom?.firstLineRect, t1Single.union(t2Single))
        XCTAssertEqual(singleGeom?.boundingRect, t1Single.union(t2Single))

        let singlePlan = OnboardingCoreferenceConnectorOverlay.resolvePlan(anchors: singleAnchors, stageHeight: 740, uiScale: 1.0)
        XCTAssertEqual(singlePlan?.visibility, .bothVisible)
        XCTAssertEqual(singlePlan?.connectorStyle, .crossSentenceLeftGutter)
        XCTAssertEqual(singlePlan?.showsArrowhead, true)
        if let pts = singlePlan?.points {
            XCTAssertEqual(pts.first?.x ?? 0, pronounRect.midX, accuracy: 0.01)
            XCTAssertEqual(pts.first?.y ?? 0, pronounRect.minY - 1, accuracy: 0.01)
            XCTAssertEqual(pts.last?.x ?? 0, t1Single.union(t2Single).midX, accuracy: 0.01)
            XCTAssertEqual(pts.last?.y ?? 0, t1Single.minY - 3, accuracy: 0.01)
        } else {
            XCTFail("單行指代應產出有效折線座標")
        }

        // 2. 跨行折行先行詞（Transformer 在第 1 行、architecture 折到第 2 行）
        let t1Wrapped = CGRect(x: 680, y: 120, width: 120, height: 26)
        let t2Wrapped = CGRect(x: 86, y: 158, width: 118, height: 26)
        let wrappedAnchors: [OnboardingCorefGeomAnchor: CGRect] = [
            .columnFrame: columnRect,
            .pronounWord: pronounRect,
            .antecedentToken(4): t1Wrapped,
            .antecedentToken(5): t2Wrapped
        ]
        let wrappedGeom = OnboardingCoreferenceConnectorOverlay.resolveTargetGeometry(anchors: wrappedAnchors, lineTolerance: 12)
        XCTAssertEqual(wrappedGeom?.isSingleLine, false)
        XCTAssertEqual(wrappedGeom?.firstLineRect, t1Wrapped)
        XCTAssertEqual(wrappedGeom?.boundingRect, t1Wrapped.union(t2Wrapped))

        let wrappedPlan = OnboardingCoreferenceConnectorOverlay.resolvePlan(anchors: wrappedAnchors, stageHeight: 740, uiScale: 1.0)
        XCTAssertEqual(wrappedPlan?.visibility, .bothVisible)
        XCTAssertEqual(wrappedPlan?.showsArrowhead, true)
        if let pts = wrappedPlan?.points {
            let expectedTargetX = (t1Wrapped.minX + min(t1Wrapped.maxX, t1Wrapped.minX + 120)) / 2
            XCTAssertEqual(pts.first?.x ?? 0, pronounRect.midX, accuracy: 0.01)
            XCTAssertEqual(pts.last?.x ?? 0, expectedTargetX, accuracy: 0.01)
            XCTAssertEqual(pts.last?.y ?? 0, t1Wrapped.minY - 3, accuracy: 0.01)
        } else {
            XCTFail("跨行指代應產出有效折線座標")
        }

        // 3. 先行詞滾出視口上方：切換為漸隱虛線與頂端跳轉鈕
        let offscreenAnchors: [OnboardingCorefGeomAnchor: CGRect] = [
            .columnFrame: columnRect,
            .pronounWord: pronounRect,
            .antecedentToken(4): CGRect(x: 210, y: -60, width: 120, height: 26),
            .antecedentToken(5): CGRect(x: 336, y: -60, width: 118, height: 26)
        ]
        let offscreenPlan = OnboardingCoreferenceConnectorOverlay.resolvePlan(anchors: offscreenAnchors, stageHeight: 740, uiScale: 1.0)
        XCTAssertEqual(offscreenPlan?.visibility, .pronounOnlyVisible)
        XCTAssertEqual(offscreenPlan?.connectorStyle, .fadingDashedToEdge)
        XCTAssertEqual(offscreenPlan?.isDashed, true)
        XCTAssertEqual(offscreenPlan?.showsArrowhead, false)
    }

    func testSentenceAnchorCoordinatesStayStableWhenCursorMountsAndUnmounts() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let palette = ThemePalette.forTheme(.paper)
        let tracker = SimulatedCursorPositionTracker()
        let spaceName = "testCorefAnchorStability"

        final class AnchorBox: @unchecked Sendable {
            var anchors: [OnboardingCorefGeomAnchor: CGRect] = [:]
        }

        func capture(unit: OnboardingUnit, anchorReport: OnboardingAnchorReportSpec, cursorSpec: OnboardingWordCursorSpec?) -> [OnboardingCorefGeomAnchor: CGRect] {
            let box = AnchorBox()
            let view = OnboardingTokenizedSentenceView(
                unit: unit,
                fontSize: 23,
                fontWeight: .regular,
                theme: .paper,
                palette: palette,
                corefHighlightedTerms: unit.id == 12 ? ["It"] : [],
                corefHighlightedSequence: unit.id == 11 ? ["Transformer", "architecture"] : [],
                cursorSpec: cursorSpec,
                cursorTracker: tracker,
                anchorReport: anchorReport
            )
            .frame(width: 680, alignment: .leading)
            .coordinateSpace(name: spaceName)
            .onPreferenceChange(OnboardingCorefGeomPreferenceKey.self) { updated in
                box.anchors = updated
            }
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(x: 0, y: 0, width: 680, height: 220)
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            return box.anchors
        }

        let pronounReport = OnboardingAnchorReportSpec(term: "It", key: .pronounWord, coordinateSpaceName: spaceName)
        let cursorMounted = OnboardingWordCursorSpec(
            term: "It",
            isMounted: true,
            hasArrived: true,
            isClicking: false,
            hasClicked: true,
            opacity: 0.0,
            approachOffset: CGSize(width: 48, height: 30),
            anchorTarget: .unit12PronounWord
        )
        let pronWithCursor = capture(unit: OnboardingArticleFixture.unit12, anchorReport: pronounReport, cursorSpec: cursorMounted)[.pronounWord]
        let pronWithoutCursor = capture(unit: OnboardingArticleFixture.unit12, anchorReport: pronounReport, cursorSpec: nil)[.pronounWord]
        XCTAssertNotNil(pronWithCursor)
        XCTAssertNotNil(pronWithoutCursor)
        if let a = pronWithCursor, let b = pronWithoutCursor {
            XCTAssertEqual(a.minX, b.minX, accuracy: 0.01)
            XCTAssertEqual(a.minY, b.minY, accuracy: 0.01)
            XCTAssertEqual(a.width, b.width, accuracy: 0.01)
            XCTAssertEqual(a.height, b.height, accuracy: 0.01)
        }

        let antecedentReport = OnboardingAnchorReportSpec(
            term: "Transformer",
            sequence: ["Transformer", "architecture"],
            key: .antecedentWord,
            coordinateSpaceName: spaceName
        )
        let antAnchors = capture(unit: OnboardingArticleFixture.unit11, anchorReport: antecedentReport, cursorSpec: nil)
        let antTokens = antAnchors.compactMap { anchor, rect -> CGRect? in
            if case .antecedentToken = anchor { return rect }
            return nil
        }
        XCTAssertEqual(antTokens.count, 2, "Transformer architecture 應回報兩個獨立單字錨點")
        XCTAssertTrue(antTokens.allSatisfy { $0.width > 10 && $0.height > 10 })
    }

    func testUnit12ExpandedLayoutHasZeroVerticalOverlapAt23ptAnd26pt() {
        NSApplication.shared.setActivationPolicy(.prohibited)

        final class LayoutCapture: @unchecked Sendable {
            var sections: [OnboardingUnit12LayoutSection: CGRect] = [:]
            var anchors: [OnboardingCorefGeomAnchor: CGRect] = [:]
        }

        for fontSize in [ReaderFontSize.large, .xlarge] {
            let controller = OnboardingController(
                speechService: FakePhase43SpeechSynthesizer(),
                initialPhase: .coreferenceDemo
            )
            controller.selectFontSize(fontSize)
            controller.applyCoreferenceDemoBeat(.calloutRevealed)

            let capture = LayoutCapture()
            let root = OnboardingPreviewRootView(controller: controller)
                .onPreferenceChange(OnboardingUnit12SectionFramesPreferenceKey.self) { updated in
                    capture.sections = updated
                }
                .onPreferenceChange(OnboardingCorefGeomPreferenceKey.self) { updated in
                    capture.anchors = updated
                }
            let host = NSHostingView(rootView: root)
            host.frame = NSRect(x: 0, y: 0, width: 1140, height: 900)
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()

            let label = "\(Int(fontSize.bodyFontSize))pt"
            guard let sentenceRect = capture.sections[.sentence],
                  let translationRect = capture.sections[.translation],
                  let trayRect = capture.sections[.tray] else {
                XCTFail("Unit 12 (\(label)) 應完整回報 sentence / translation / tray 版面框")
                continue
            }

            XCTAssertGreaterThan(sentenceRect.height, 0, "\(label) 句子區高度應大於 0")
            XCTAssertGreaterThan(translationRect.height, 0, "\(label) 翻譯區高度應大於 0")
            XCTAssertGreaterThan(trayRect.height, 0, "\(label) 抽屜區高度應大於 0")
            XCTAssertLessThanOrEqual(sentenceRect.maxY, translationRect.minY + 0.5, "\(label) 聚焦句與中文譯文不得重疊")
            XCTAssertLessThanOrEqual(translationRect.maxY, trayRect.minY + 0.5, "\(label) 中文譯文與指代抽屜不得重疊")

            let pronRect = capture.anchors[.pronounWord]
            let targetGeom = OnboardingCoreferenceConnectorOverlay.resolveTargetGeometry(anchors: capture.anchors, lineTolerance: 12)
            XCTAssertNotNil(pronRect, "Unit 12 (\(label)) 缺少 pronounWord 錨點，anchors=\(capture.anchors)")
            XCTAssertNotNil(targetGeom, "Unit 12 (\(label)) 缺少 antecedentToken 錨點，anchors=\(capture.anchors)")

            if let pronRect, let targetGeom {
                // 模擬 ScrollView 將 Unit 11 與 Unit 12 捲入 740pt 可視視口後的外層舞台座標
                let scrollShiftY = targetGeom.firstLineRect.minY - 60
                let scrolledAnchors = capture.anchors.mapValues { $0.offsetBy(dx: 0, dy: -scrollShiftY) }
                let scrolledPron = pronRect.offsetBy(dx: 0, dy: -scrollShiftY)
                let scrolledTarget = targetGeom.firstLineRect.offsetBy(dx: 0, dy: -scrollShiftY)
                let scrolledBounds = targetGeom.boundingRect.offsetBy(dx: 0, dy: -scrollShiftY)
                let visibleStageH = max(740, scrolledPron.maxY + 120)

                let plan = OnboardingCoreferenceConnectorOverlay.resolvePlan(
                    anchors: scrolledAnchors,
                    stageHeight: visibleStageH,
                    uiScale: 1.0
                )
                XCTAssertEqual(plan?.visibility, .bothVisible, "\(label) 視口內應為 bothVisible")
                XCTAssertEqual(plan?.connectorStyle, .crossSentenceLeftGutter, "\(label) 應走左側留白正交折線")
                XCTAssertEqual(plan?.showsArrowhead, true, "\(label) 應顯示箭頭")
                guard let pts = plan?.points, let start = pts.first, let end = pts.last, pts.count >= 2 else {
                    XCTFail("Unit 12 (\(label)) 應成功產出非空折線座標")
                    continue
                }
                XCTAssertEqual(start.x, scrolledPron.midX, accuracy: 0.5, "\(label) 折線起點 X 應對準 It 頂端中點")
                XCTAssertEqual(start.y, scrolledPron.minY - 1, accuracy: 0.5, "\(label) 折線起點 Y 應貼合 It 頂端")
                let expectedTargetX = targetGeom.isSingleLine
                    ? scrolledBounds.midX
                    : (scrolledTarget.minX + min(scrolledTarget.maxX, scrolledTarget.minX + 120)) / 2
                XCTAssertEqual(end.x, expectedTargetX, accuracy: 0.5, "\(label) 箭頭終點 X 應對準 Transformer architecture 首行頂端中點")
                XCTAssertEqual(end.y, scrolledTarget.minY - 3, accuracy: 0.5, "\(label) 箭頭終點 Y 應對準 Transformer architecture 首行頂端")
            }
        }
    }
}

private struct StaticTestDeviceIdentity: DeviceIdentityProviding {
    func hardwareUUID() -> String { "test-device-uuid" }
    func accountUsername() -> String { "test-user" }
}

private final class CountingKeychainBackend: KeychainBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    private(set) var readCallCount = 0
    private(set) var writeCallCount = 0
    private(set) var deleteCallCount = 0

    private func key(service: String, account: String) -> String { "\(service)::\(account)" }

    func itemExists(service: String, account: String) -> Bool {
        lock.withLock { items[key(service: service, account: account)] != nil }
    }

    func readItem(service: String, account: String, allowUserInteraction: Bool) -> KeychainReadOutcome {
        lock.withLock {
            readCallCount += 1
            guard let data = items[key(service: service, account: account)] else {
                return KeychainReadOutcome(result: .notFound, requiredUserInteraction: false)
            }
            return KeychainReadOutcome(result: .found(data), requiredUserInteraction: false)
        }
    }

    func writeItem(service: String, account: String, label: String, data: Data) -> OSStatus {
        lock.withLock {
            writeCallCount += 1
            items[key(service: service, account: account)] = data
            return errSecSuccess
        }
    }

    func deleteItem(service: String, account: String) -> OSStatus {
        lock.withLock {
            deleteCallCount += 1
            items.removeValue(forKey: key(service: service, account: account))
            return errSecSuccess
        }
    }
}

private final class FakeMockAITransport: AIHTTPTransport, @unchecked Sendable {
    private let handler: (URLRequest) throws -> AIHTTPResponse

    init(handler: @escaping (URLRequest) throws -> AIHTTPResponse) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> AIHTTPResponse {
        try handler(request)
    }
}
