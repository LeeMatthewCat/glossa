import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 5-1 端對端應用狀態與流程測試（#108 ~ #112）：
/// - #108：設定頁頂部 5 分頁切換與各分頁渲染
/// - #109：雙 AI 模型佇列操作與供應商 Sheet 合併「搜尋模型」篩選／一鍵加入
/// - #110：從設定跳轉文章 → 開啟右下角膠囊 → 切換字級 → 確認停留文章，以及空文章庫防護
/// - #111：查詞自動發音、測驗自動朗讀（假語音注入，零真實播放）與 FSRS 保留率卡片切換
/// - #112：五大 AI 閱讀輔助開關、空清單鎖定與加入模型後自動恢復
@MainActor
final class Phase51SettingsFlowsTests: XCTestCase {

    private final class FakeSpeechSynthesizer: SpeechSynthesizing {
        var isSpeaking: Bool = false
        var currentText: String? = nil
        var speechRate: SpeechRate = .standard
        var onSpeakingStateChanged: (@MainActor (Bool) -> Void)? = nil
        var spokenHistory: [String] = []
        var stopCount: Int = 0

        func speak(_ text: String) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            spokenHistory.append(trimmed)
            currentText = trimmed
            isSpeaking = true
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
            stopCount += 1
            isSpeaking = false
            currentText = nil
            onSpeakingStateChanged?(false)
        }
    }

    private static func makeService(
        aiTransport: (any AIHTTPTransport)? = nil,
        apiKeyStore: any APIKeyStoring = InMemoryAPIKeyStore()
    ) throws -> ReadingService {
        let userDB = try UserDatabase(path: ":memory:")
        return ReadingService(
            userDB: userDB,
            referenceDictionary: nil,
            aiTransport: aiTransport,
            apiKeyStore: apiKeyStore
        )
    }

    // MARK: - #110 In-Article Live Font Size Adjustment Flow & Empty Library Guard

    func testInArticleFontSizeAdjustFlowPrioritizesLastOpenedStaysInReaderAndGuardsEmptyLibrary() throws {
        let service = try Self.makeService()
        let speech = FakeSpeechSynthesizer()
        let appState = AppState(service: service, speechService: speech)

        // 1. Empty library guard
        XCTAssertFalse(appState.canAdjustFontSizeInArticle)
        appState.destination = .settings
        XCTAssertFalse(appState.openInArticleFontSizeAdjustment())
        XCTAssertEqual(appState.destination, .settings)
        XCTAssertFalse(appState.isInArticleFontSizeAdjusting)

        // 2. Import 2 articles, read article A so it becomes lastOpenedArticleId
        let articleA = try service.importArticle(
            title: "First Read Article",
            rawBody: "Resilient teams verify each boundary."
        )
        let articleB = try service.importArticle(
            title: "Second Imported Article",
            rawBody: "Clear habits compound over time."
        )
        appState.reloadAll()
        XCTAssertTrue(appState.canAdjustFontSizeInArticle)

        appState.openArticle(id: articleA.id)
        XCTAssertEqual(appState.lastOpenedArticleId, articleA.id)

        // Switch to Settings -> click「在文章中調整」-> jumps to article A (last opened) with capsule open
        appState.destination = .settings
        XCTAssertFalse(appState.isInArticleFontSizeAdjusting)
        XCTAssertTrue(appState.openInArticleFontSizeAdjustment())
        XCTAssertEqual(appState.destination, .reader(articleId: articleA.id))
        XCTAssertTrue(appState.isInArticleFontSizeAdjusting)

        // 3. Adjust font size live in article -> persists immediately
        appState.updatePreferences { $0.fontSize = .xlarge }
        XCTAssertEqual(appState.preferences.fontSize, .xlarge)
        XCTAssertEqual(try service.getPreferences().fontSize, .xlarge)

        // 4. Confirm -> closes capsule, stays in article A, and shows 3s amber-bell sidebar notice without × (#164, #165)
        appState.confirmInArticleFontSizeAdjustment()
        XCTAssertFalse(appState.isInArticleFontSizeAdjusting)
        XCTAssertEqual(appState.destination, .reader(articleId: articleA.id))
        XCTAssertEqual(appState.preferences.fontSize, .xlarge)
        if let notice = appState.sidebarNotices.items.first,
           case .toast(let badge, let title, _, nil, let seconds) = notice.payload {
            XCTAssertEqual(badge, .info)
            XCTAssertEqual(badge.symbolName, "bell.fill")
            XCTAssertEqual(title, "文字大小已套用")
            XCTAssertEqual(seconds, SidebarNoticeAutoDismissDuration.short.seconds)
            XCTAssertFalse(notice.showsCloseButton)
        } else {
            XCTFail("Expected 3s amber-bell sidebar notice after confirming in-article font size")
        }

        // 5. Returning to Settings reflects the latest font size and renders primary "在文章中調整" button across all 3 themes
        appState.destination = .settings
        XCTAssertEqual(appState.preferences.fontSize, .xlarge)
        for theme in AppTheme.allCases {
            appState.preferences.theme = theme
            let hosting = NSHostingView(rootView: SettingsView(appState: appState))
            hosting.frame = NSRect(x: 0, y: 0, width: 920, height: 720)
            hosting.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(hosting.fittingSize.width, 0)
        }

        // 6. If lastOpenedArticleId was deleted, falls back to remaining article B
        try service.deleteArticle(id: articleA.id)
        appState.reloadAll()
        XCTAssertTrue(appState.openInArticleFontSizeAdjustment())
        XCTAssertEqual(appState.destination, .reader(articleId: articleB.id))
        XCTAssertTrue(appState.isInArticleFontSizeAdjusting)
    }

    // MARK: - #111 Auto-Speak on Lookup, Auto-Speak on Quiz & FSRS Retention Cards

    func testAutoSpeakOnLookupAndQuizRespectPreferencesWithoutRealAudio() throws {
        let service = try Self.makeService()
        let speech = FakeSpeechSynthesizer()
        let appState = AppState(service: service, speechService: speech)
        let now = Date(timeIntervalSince1970: 1_765_500_000)

        let article = try service.importArticle(
            title: "Speech Test",
            rawBody: "Resilient engineers adapt quickly."
        )
        _ = try service.collectActiveWord(lemma: "resilient", displayForm: "resilient", now: now)
        _ = try service.collectActiveWord(lemma: "adapt", displayForm: "adapt", now: now)
        appState.reloadAll(now: now)

        let unit = article.focusUnits[1]
        let tokens = service.tokenize(unit: unit)
        let resilientTok = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "resilient" }))

        // 1. Default OFF: tapping word in reader does NOT auto-speak
        XCTAssertFalse(appState.preferences.autoSpeakOnLookup)
        _ = appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: tokens, tokenId: resilientTok.id)
        XCTAssertTrue(speech.spokenHistory.isEmpty)

        // 2. Turn autoSpeakOnLookup ON: tapping word automatically speaks it
        appState.updatePreferences { $0.autoSpeakOnLookup = true }
        _ = appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: tokens, tokenId: resilientTok.id)
        XCTAssertEqual(speech.spokenHistory, ["Resilient"])

        // 3. Default OFF: starting quiz & advancing card does NOT auto-speak
        speech.spokenHistory.removeAll()
        XCTAssertFalse(appState.preferences.autoSpeakOnQuiz)
        appState.startQuiz(now: now)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertTrue(speech.spokenHistory.isEmpty)
        _ = appState.rateCurrentQuizCard(.good, now: now)
        XCTAssertTrue(speech.spokenHistory.isEmpty)

        // 4. Turn autoSpeakOnQuiz ON: starting quiz speaks first card, rating advances and speaks next card
        appState.returnToQuizHome(now: now)
        appState.updatePreferences { $0.autoSpeakOnQuiz = true }
        appState.startEarlyPracticeQuiz(now: now)
        XCTAssertEqual(appState.quizStage, .card)
        let firstWord = try XCTUnwrap(appState.currentQuizCard?.displayWord)
        XCTAssertEqual(speech.spokenHistory, [firstWord])

        _ = appState.rateCurrentQuizCard(.good, now: now)
        if appState.quizStage == .card, let secondWord = appState.currentQuizCard?.displayWord {
            XCTAssertEqual(speech.spokenHistory, [firstWord, secondWord])
        }

        // 5. FSRS retention card selection persists cleanly
        for target in [0.80, 0.85, 0.90] {
            appState.updatePreferences { $0.desiredRetention = target }
            XCTAssertEqual(appState.preferences.desiredRetention, target, accuracy: 1e-6)
            XCTAssertEqual(try service.getPreferences().desiredRetention, target, accuracy: 1e-6)
        }
    }

    // MARK: - #109 Dual AI Model Queues & Provider Sheet Unified Search/Add

    func testDualQueueManagementAndProviderSheetUnifiedModelSearch() throws {
        let keyStore = InMemoryAPIKeyStore()
        let service = try Self.makeService(apiKeyStore: keyStore)
        let appState = AppState(service: service, speechService: FakeSpeechSynthesizer())

        // 1. Provider connection status transitions
        XCTAssertEqual(appState.providerConnectionStatus(for: .google), .unconfigured)
        appState.saveProviderConfiguration(provider: .google, apiKey: "AIza-test-key")
        XCTAssertEqual(appState.providerConnectionStatus(for: .google), .connected)

        XCTAssertEqual(appState.providerConnectionStatus(for: .openaiCompatible), .unconfigured)
        appState.saveProviderConfiguration(
            provider: .openaiCompatible,
            apiKey: "",
            customBaseURL: "http://localhost:11434/v1"
        )
        XCTAssertEqual(appState.providerConnectionStatus(for: .openaiCompatible), .connected)

        // 2. Unified "搜尋模型" filter & direct one-click add for unknown Model IDs
        let discovered = [
            AIDiscoveredModel(id: "gemini-2.5-flash", provider: .google, inputTokenLimit: 1_000_000),
            AIDiscoveredModel(id: "gemma-3-27b-it", provider: .google, inputTokenLimit: 128_000)
        ]
        let filterHit = AIProviderModelPickerHelper.evaluate(
            query: "flash",
            discoveredModels: discovered,
            existingModels: appState.aiSettings.textModels,
            provider: .google
        )
        XCTAssertEqual(filterHit.filteredModels.map(\.id), ["gemini-2.5-flash"])
        XCTAssertEqual(filterHit.directAddModelId, "flash")
        XCTAssertFalse(filterHit.directAddAlreadyInQueue)

        let exactMatch = AIProviderModelPickerHelper.evaluate(
            query: "gemini-2.5-flash",
            discoveredModels: discovered,
            existingModels: appState.aiSettings.textModels,
            provider: .google
        )
        XCTAssertNil(exactMatch.directAddModelId, "Exact match in discovered list does not duplicate as direct-add row")

        let customDecisionQuery = AIProviderModelPickerHelper.evaluate(
            query: "gemini-decision-2",
            discoveredModels: discovered,
            existingModels: appState.aiSettings.decisionModels,
            provider: .google,
            targetQueue: .decision
        )
        XCTAssertTrue(customDecisionQuery.filteredModels.isEmpty)
        XCTAssertEqual(customDecisionQuery.directAddModelId, "gemini-decision-2")

        // 3. Add models independently to textModels and decisionModels, reorder, edit quota, remove
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash"), queue: .text)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemma-3-27b-it"), queue: .text)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-decision-2"), queue: .decision)
        appState.addModelToAIQueue(AIModelConfig(provider: .openai, modelId: "gpt-4.1-nano"), queue: .decision)

        XCTAssertEqual(appState.aiSettings.textModels.map(\.modelId), ["gemini-2.5-flash", "gemma-3-27b-it"])
        XCTAssertEqual(appState.aiSettings.decisionModels.map(\.modelId), ["gemini-decision-2", "gpt-4.1-nano"])

        appState.moveAIModel(from: 1, by: -1, queue: .decision)
        XCTAssertEqual(appState.aiSettings.decisionModels.map(\.modelId), ["gpt-4.1-nano", "gemini-decision-2"])

        let decisionId = appState.aiSettings.decisionModels[0].id
        appState.updateAIModelLimits(modelConfigId: decisionId, queue: .decision, rpmLimit: 60, tpmLimit: 200_000, rpdLimit: 1500)
        XCTAssertEqual(appState.aiSettings.decisionModels[0].rpmLimit, 60)
        XCTAssertEqual(appState.aiSettings.decisionModels[0].tpmLimit, 200_000)
        XCTAssertEqual(appState.aiSettings.decisionModels[0].rpdLimit, 1500)

        appState.removeAIModel(at: 1, queue: .decision)
        XCTAssertEqual(appState.aiSettings.decisionModels.map(\.modelId), ["gpt-4.1-nano"])
    }

    // MARK: - #112 Five AI Feature Switches Lock & Auto-Restore in AppState

    func testAppStateFiveAIFeatureSwitchesLockWhenQueueEmptyAndRestorePreferenceWhenModelAdded() throws {
        let service = try Self.makeService()
        let appState = AppState(service: service, speechService: FakeSpeechSynthesizer())

        // Start with both queues populated
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash"), queue: .text)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-decision-1"), queue: .decision)

        // User turns lookupAndBackfill OFF, leaves others ON
        appState.setAIFeatureEnabled(false, for: .lookupAndBackfill)
        XCTAssertTrue(appState.aiSettings.isFeatureEffectiveEnabled(.translation))
        XCTAssertFalse(appState.aiSettings.isFeatureEffectiveEnabled(.lookupAndBackfill))
        XCTAssertTrue(appState.aiSettings.isFeatureEffectiveEnabled(.properNounDetection))

        // Remove last text model -> first 4 lock OFF, desired preferences untouched, properNoun still ON
        appState.removeAIModel(at: 0, queue: .text)
        XCTAssertTrue(appState.aiSettings.isFeatureLocked(.translation))
        XCTAssertFalse(appState.aiSettings.isFeatureEffectiveEnabled(.translation))
        XCTAssertTrue(appState.aiSettings.aiTranslationEnabled)
        XCTAssertTrue(appState.aiSettings.isFeatureEffectiveEnabled(.properNounDetection))

        // Remove last decision model -> properNoun locks OFF, desired preference untouched
        appState.removeAIModel(at: 0, queue: .decision)
        XCTAssertTrue(appState.aiSettings.isFeatureLocked(.properNounDetection))
        XCTAssertFalse(appState.aiSettings.isFeatureEffectiveEnabled(.properNounDetection))
        XCTAssertTrue(appState.aiSettings.properNounDetectionEnabled)

        // Add models back -> ON preferences auto-restore, explicitly OFF stays OFF
        appState.addModelToAIQueue(AIModelConfig(provider: .openai, modelId: "gpt-4o-mini"), queue: .text)
        appState.addModelToAIQueue(AIModelConfig(provider: .openai, modelId: "gpt-4.1-nano"), queue: .decision)
        XCTAssertTrue(appState.aiSettings.isFeatureEffectiveEnabled(.translation))
        XCTAssertFalse(appState.aiSettings.isFeatureEffectiveEnabled(.lookupAndBackfill))
        XCTAssertTrue(appState.aiSettings.isFeatureEffectiveEnabled(.phraseDetection))
        XCTAssertTrue(appState.aiSettings.isFeatureEffectiveEnabled(.coreference))
        XCTAssertTrue(appState.aiSettings.isFeatureEffectiveEnabled(.properNounDetection))
    }

    // MARK: - #108 Settings 5-Tab Switching & Rendering

    func testSettingsFiveTabsSwitchAndRenderAcrossAllThemes() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let service = try Self.makeService()
        let appState = AppState(service: service, speechService: FakeSpeechSynthesizer())
        _ = try service.importArticle(title: "Sample", rawBody: "Deep reading rewards patience.")
        appState.reloadAll()

        XCTAssertEqual(SettingsTab.allCases.map(\.displayTitle), [
            "外觀與閱讀", "朗讀與測驗", "AI 模型", "資料與備份", "說明與教學", "關於"
        ])

        // Verify updated quiz shortcut includes `1` and `2` (without old `3`)
        let quizShortcut = try XCTUnwrap(SettingsView.shortcuts.first(where: { $0.description.contains("字卡測驗") }))
        XCTAssertEqual(quizShortcut.keys, ["Space", "E", "T", "←", "1", "2"])

        for tab in SettingsTab.allCases {
            appState.selectedSettingsTab = tab
            for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
                appState.updatePreferences { $0.theme = theme }
                let hosting = NSHostingView(
                    rootView: SettingsView(appState: appState)
                        .preferredColorScheme(appState.palette.colorScheme)
                )
                hosting.frame = NSRect(origin: .zero, size: NSSize(width: 960, height: 780))
                hosting.layoutSubtreeIfNeeded()
                hosting.displayIfNeeded()
                XCTAssertGreaterThan(hosting.fittingSize.width, 0)
                XCTAssertGreaterThan(hosting.fittingSize.height, 0)
            }
        }

        // Also render AIProviderConfigSheet and FocusedReaderView with bottom-right font capsule across all 3 themes
        let sampleArticle = try XCTUnwrap(appState.articles.first)
        XCTAssertTrue(appState.openInArticleFontSizeAdjustment())
        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }
            let sheetHost = NSHostingView(
                rootView: AIProviderConfigSheet(
                    appState: appState,
                    palette: appState.palette,
                    provider: .openaiCompatible,
                    initialTargetQueue: .decision,
                    onDismiss: {}
                )
            )
            sheetHost.frame = NSRect(origin: .zero, size: NSSize(width: 550, height: 500))
            sheetHost.layoutSubtreeIfNeeded()
            sheetHost.displayIfNeeded()
            XCTAssertGreaterThan(sheetHost.fittingSize.height, 0)

            let readerHost = NSHostingView(
                rootView: FocusedReaderView(appState: appState, articleId: sampleArticle.id)
                    .preferredColorScheme(appState.palette.colorScheme)
            )
            readerHost.frame = NSRect(origin: .zero, size: NSSize(width: 1080, height: 760))
            readerHost.layoutSubtreeIfNeeded()
            readerHost.displayIfNeeded()
            XCTAssertGreaterThan(readerHost.fittingSize.height, 0)
        }
    }
}
