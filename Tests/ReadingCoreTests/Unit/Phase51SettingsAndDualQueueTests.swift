import Foundation
import XCTest
@testable import ReadingCore

final class Phase51SettingsAndDualQueueTests: XCTestCase {

    // MARK: - #111 Preferences Persistence (Auto-Speak & FSRS Retention)

    func testAutoSpeakPreferencesDefaultFalseOnFreshAndLegacyDBAndPersistRoundTrip() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("phase51-prefs-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        // 1. Fresh DB defaults both auto-speak flags to false
        let db1 = try UserDatabase(path: tempURL.path)
        let service1 = ReadingService(userDB: db1)
        let freshPrefs = try service1.getPreferences()
        XCTAssertFalse(freshPrefs.autoSpeakOnLookup)
        XCTAssertFalse(freshPrefs.autoSpeakOnQuiz)
        XCTAssertEqual(freshPrefs.desiredRetention, 0.85, accuracy: 1e-6)

        // 2. Legacy DB row without autoSpeak keys still decodes as false
        let rawSQL = try SQLiteDatabase(path: tempURL.path, readOnly: false)
        try rawSQL.execute(
            "INSERT OR REPLACE INTO preferences (key, value, updated_at) VALUES ('theme', 'dark', 1000);"
        )
        let legacyPrefs = try db1.fetchPreferences()
        XCTAssertEqual(legacyPrefs.theme, .dark)
        XCTAssertFalse(legacyPrefs.autoSpeakOnLookup)
        XCTAssertFalse(legacyPrefs.autoSpeakOnQuiz)

        // 3. Updating and reopening persists both auto-speak flags and FSRS retention tiers
        var updated = legacyPrefs
        updated.autoSpeakOnLookup = true
        updated.autoSpeakOnQuiz = true
        updated.desiredRetention = 0.80
        try service1.savePreferences(updated)

        let reopenedService = try ReadingService(userDBPath: tempURL.path)
        let reloaded = try reopenedService.getPreferences()
        XCTAssertTrue(reloaded.autoSpeakOnLookup)
        XCTAssertTrue(reloaded.autoSpeakOnQuiz)
        XCTAssertEqual(reloaded.desiredRetention, 0.80, accuracy: 1e-6)

        // Verify 0.90 retention tier also persists cleanly
        var strict = reloaded
        strict.desiredRetention = 0.90
        strict.autoSpeakOnLookup = false
        try reopenedService.savePreferences(strict)
        let strictReloaded = try reopenedService.getPreferences()
        XCTAssertFalse(strictReloaded.autoSpeakOnLookup)
        XCTAssertTrue(strictReloaded.autoSpeakOnQuiz)
        XCTAssertEqual(strictReloaded.desiredRetention, 0.90, accuracy: 1e-6)
    }

    // MARK: - #109 Dual AI Model Queues, Legacy Migration & Strict No-Cross-Fallback

    func testLegacySingleQueueJSONMigratesToTextModelsAndNeverHardcodesDecisionForNewUsers() throws {
        // New default config has empty textModels and empty decisionModels (no hardcoded gemini-decision-1)
        let fresh = AISettingsConfig()
        XCTAssertTrue(fresh.textModels.isEmpty)
        XCTAssertTrue(fresh.decisionModels.isEmpty)

        // Legacy v1 JSON payload (only "queue", "properNounDetectionMode": "gemini-decision-1", "phraseDetectionEnabled": false)
        let legacyJSON = """
        {
          "queue": [
            {
              "id": "openai::gpt-4o-mini",
              "provider": "openai",
              "modelId": "gpt-4o-mini",
              "inputTokenLimit": 128000,
              "rpmLimit": 20,
              "isEnabled": true
            }
          ],
          "customOpenAIBaseURL": "http://localhost:11434/v1",
          "properNounDetectionMode": "gemini-decision-1",
          "phraseDetectionEnabled": false
        }
        """

        // Case A: Existing user WITHOUT Google API key -> textModels migrated, decisionModels stays empty
        let tempA = FileManager.default.temporaryDirectory
            .appendingPathComponent("phase51-mig-a-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tempA) }
        let dbA = try UserDatabase(path: tempA.path)
        let rawA = try SQLiteDatabase(path: tempA.path, readOnly: false)
        try rawA.execute(
            "INSERT OR REPLACE INTO preferences (key, value, updated_at) VALUES ('aiSettingsConfig', ?, 1000);",
            bindings: [.text(legacyJSON)]
        )
        let serviceA = ReadingService(userDB: dbA, apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.openai: "sk-test"]))
        let migratedA = try serviceA.getAISettingsConfig()
        XCTAssertEqual(migratedA.textModels.map(\.modelId), ["gpt-4o-mini"])
        XCTAssertTrue(migratedA.decisionModels.isEmpty)
        XCTAssertFalse(migratedA.phraseDetectionEnabled)
        XCTAssertTrue(migratedA.properNounDetectionEnabled)

        // Case B: Existing user WITH Google API key and properNounDetectionMode == gemini-decision-1 -> decisionModels migrated once
        let tempB = FileManager.default.temporaryDirectory
            .appendingPathComponent("phase51-mig-b-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tempB) }
        let dbB = try UserDatabase(path: tempB.path)
        let rawB = try SQLiteDatabase(path: tempB.path, readOnly: false)
        try rawB.execute(
            "INSERT OR REPLACE INTO preferences (key, value, updated_at) VALUES ('aiSettingsConfig', ?, 1000);",
            bindings: [.text(legacyJSON)]
        )
        let serviceB = ReadingService(userDB: dbB, apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-legacy"]))
        let migratedB = try serviceB.getAISettingsConfig()
        XCTAssertEqual(migratedB.textModels.map(\.modelId), ["gpt-4o-mini"])
        XCTAssertEqual(migratedB.decisionModels.map(\.modelId), ["gemini-decision-1"])
        XCTAssertEqual(migratedB.decisionModels.first?.provider, .google)

        // Once user explicitly clears decisionModels, it stays empty forever and never re-seeds gemini-decision-1
        var cleared = migratedB
        cleared.decisionModels = []
        try serviceB.saveAISettingsConfig(cleared)
        let afterClear = try serviceB.getAISettingsConfig()
        XCTAssertTrue(afterClear.decisionModels.isEmpty)
    }

    func testDecisionQueueSupportsMultiProviderPriorityFallbackAndNeverFallsBackToTextModels() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            let urlStr = req.url?.absoluteString ?? ""
            let bodyStr = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""

            // First decision model (OpenAI gpt-4.1-nano) returns 429
            if urlStr.contains("api.openai.com") && bodyStr.contains("gpt-4.1-nano") {
                return AIHTTPResponse(
                    statusCode: 429,
                    data: Data(#"{"error":{"message":"rate limited"}}"#.utf8),
                    headers: ["Retry-After": "120"]
                )
            }
            // Second decision model (Google gemini-decision-1) succeeds via native /v1beta/decisions
            if urlStr.hasSuffix("/v1beta/decisions") {
                return AIHTTPResponse(
                    statusCode: 200,
                    data: TestFixtureBuilder.googleDecisionsResponse(
                        for: req,
                        approvedTerms: ["Kubernetes"],
                        totalTokens: 40
                    )
                )
            }
            XCTFail("Unexpected request to non-decision model: \(urlStr)")
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [
            .openai: "sk-openai",
            .google: "AIza-google",
            .anthropic: "sk-ant"
        ])
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: transport,
            apiKeyStore: keyStore
        )

        let textModel = AIModelConfig(provider: .anthropic, modelId: "claude-3-5-haiku-latest")
        let decision1 = AIModelConfig(provider: .openai, modelId: "gpt-4.1-nano")
        let decision2 = AIModelConfig(provider: .google, modelId: "gemini-decision-1")
        try service.saveAISettingsConfig(AISettingsConfig(
            textModels: [textModel],
            decisionModels: [decision1, decision2]
        ))

        let article = try service.importArticle(
            title: "Cloud Infrastructure",
            rawBody: "Teams deploy services on Kubernetes every day."
        )

        // 1. Decision queue tries decision1 (429) -> falls back to decision2 (succeeds) -> NEVER touches anthropic textModel
        let outcome = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertEqual(outcome.detected.map(\.term), ["Kubernetes"])
        let urlsRound1 = transport.requests.compactMap { $0.url?.absoluteString }
        XCTAssertFalse(urlsRound1.contains(where: { $0.contains("anthropic") }))
        XCTAssertEqual(service.aiModelRuntimeStatus(for: decision2).usedToday, 1)
        let countAfterRound1 = transport.requests.count

        // 2. When decisionModels is empty, proper noun detection MUST NOT fall back to textModels (0 requests)
        try service.saveAISettingsConfig(AISettingsConfig(
            textModels: [textModel],
            decisionModels: []
        ))
        let article2 = try service.importArticle(
            title: "Second Cloud Article",
            rawBody: "Teams also use Docker and Terraform."
        )
        let emptyDecisionOutcome = try await service.detectArticleProperNounsIfNeeded(articleId: article2.id)
        XCTAssertTrue(emptyDecisionOutcome.detected.isEmpty)
        XCTAssertEqual(transport.requests.count, countAfterRound1, "Decision queue empty must NEVER call textModels")

        // 3. When ALL decisionModels are in cooldown, proper noun detection MUST NOT fall back to textModels
        try service.saveAISettingsConfig(AISettingsConfig(
            textModels: [textModel],
            decisionModels: [decision1] // still in 120s cooldown from 429 above
        ))
        do {
            _ = try await service.detectArticleProperNounsIfNeeded(articleId: article2.id)
            XCTFail("Expected noAvailableModel when all decision models are in cooldown")
        } catch let err as AIError {
            if case .noAvailableModel = err {
                // Expected
            } else {
                XCTFail("Unexpected AIError: \(err)")
            }
        }
        XCTAssertEqual(transport.requests.count, countAfterRound1, "Cooled-down decision queue must NEVER fall back to textModels")
    }

    // MARK: - #112 Five Independent AI Switches, Empty-Queue Locking & Degradation

    func testEmptyQueueLocksDependentFeaturesWithoutOverwritingDesiredPreferencesAndRestoresOnModelAdd() {
        var config = AISettingsConfig(
            textModels: [AIModelConfig(provider: .google, modelId: "gemini-2.5-flash")],
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")],
            aiTranslationEnabled: true,
            aiLookupAndBackfillEnabled: false,
            phraseDetectionEnabled: true,
            coreferenceEnabled: true,
            properNounDetectionEnabled: true
        )

        XCTAssertTrue(config.isFeatureEffectiveEnabled(.translation))
        XCTAssertFalse(config.isFeatureEffectiveEnabled(.lookupAndBackfill))
        XCTAssertTrue(config.isFeatureEffectiveEnabled(.phraseDetection))
        XCTAssertTrue(config.isFeatureEffectiveEnabled(.coreference))
        XCTAssertTrue(config.isFeatureEffectiveEnabled(.properNounDetection))

        // Clear textModels -> first 4 lock OFF, desiredEnabled preserved, properNoun stays ON
        config.textModels = []
        for f: AIFeatureKind in [.translation, .lookupAndBackfill, .phraseDetection, .coreference] {
            XCTAssertTrue(config.isFeatureLocked(f))
            XCTAssertFalse(config.isFeatureEffectiveEnabled(f))
        }
        XCTAssertTrue(config.aiTranslationEnabled, "Desired preference must not be overwritten on lock")
        XCTAssertFalse(config.aiLookupAndBackfillEnabled)
        XCTAssertTrue(config.phraseDetectionEnabled)
        XCTAssertTrue(config.coreferenceEnabled)
        XCTAssertFalse(config.isFeatureLocked(.properNounDetection))
        XCTAssertTrue(config.isFeatureEffectiveEnabled(.properNounDetection))

        // Clear decisionModels -> properNoun locks OFF, desiredEnabled preserved
        config.decisionModels = []
        XCTAssertTrue(config.isFeatureLocked(.properNounDetection))
        XCTAssertFalse(config.isFeatureEffectiveEnabled(.properNounDetection))
        XCTAssertTrue(config.properNounDetectionEnabled)

        // Re-add models -> previously ON features auto-restore, previously OFF stays OFF
        config.textModels = [AIModelConfig(provider: .openai, modelId: "gpt-4o-mini")]
        config.decisionModels = [AIModelConfig(provider: .openai, modelId: "gpt-4.1-nano")]
        XCTAssertTrue(config.isFeatureEffectiveEnabled(.translation))
        XCTAssertFalse(config.isFeatureEffectiveEnabled(.lookupAndBackfill), "User had explicitly turned lookup off")
        XCTAssertTrue(config.isFeatureEffectiveEnabled(.phraseDetection))
        XCTAssertTrue(config.isFeatureEffectiveEnabled(.coreference))
        XCTAssertTrue(config.isFeatureEffectiveEnabled(.properNounDetection))
    }

    func testDisablingEachOfFiveAIFeaturesDegradesToOfflineWithZeroNetworkRequests() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            XCTFail("Disabled AI feature must not issue network request: \(req.url?.absoluteString ?? "")")
            return AIHTTPResponse(statusCode: 500, data: Data())
        }
        let offlineTranslator = StubOfflineTranslator()
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            translator: offlineTranslator,
            aiTransport: transport,
            apiKeyStore: keyStore
        )

        let article = try service.importArticle(
            title: "Degradation Check",
            rawBody: "Teams rely on Kubernetes because it keeps services resilient."
        )
        // Save a manual proper noun before disabling auto proper-noun detection
        _ = try service.markAsProperNoun(
            lemma: "kubernetes",
            displayForm: "Kubernetes",
            note: "容器編排系統",
            origin: .article(articleId: article.id, focusIndex: 1)
        )

        // Turn ALL 5 AI features OFF while both queues have valid models
        try service.saveAISettingsConfig(AISettingsConfig(
            textModels: [AIModelConfig(provider: .google, modelId: "gemini-2.5-flash")],
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")],
            aiTranslationEnabled: false,
            aiLookupAndBackfillEnabled: false,
            phraseDetectionEnabled: false,
            coreferenceEnabled: false,
            properNounDetectionEnabled: false
        ))

        // 1. AI Translation OFF -> AI call refused (0 HTTP), offline translation still works
        XCTAssertFalse(service.hasEligibleAIModel(for: .translation))
        do {
            _ = try await service.translateFocusUnitWithAI(articleId: article.id, focusIndex: 1)
            XCTFail("Expected AI translation to refuse when feature is disabled")
        } catch let err as AIError {
            if case .noAvailableModel = err { } else { XCTFail("Unexpected error: \(err)") }
        }
        let offlineTrans = try await service.translateFocusUnit(articleId: article.id, focusIndex: 1)
        XCTAssertEqual(offlineTrans.provider, "apple_offline")
        XCTAssertEqual(offlineTrans.translatedZh, "離線翻譯結果")

        // 2. AI Lookup & Backfill OFF -> 0 HTTP, offline lookup still works
        XCTAssertFalse(service.hasEligibleAIModel(for: .lookupAndBackfill))
        do {
            _ = try await service.lookupContextualWordSenseWithAI(
                articleId: article.id, focusIndex: 1, surfaceForm: "resilient", lemma: "resilient"
            )
            XCTFail("Expected contextual word sense to refuse when disabled")
        } catch let err as AIError {
            if case .noAvailableModel = err { } else { XCTFail("Unexpected error: \(err)") }
        }
        do {
            _ = try await service.backfillDictionaryEntryWithAI(lemma: "unseenwordxyz")
            XCTFail("Expected dictionary backfill to refuse when disabled")
        } catch let err as AIError {
            if case .noAvailableModel = err { } else { XCTFail("Unexpected error: \(err)") }
        }
        let offlineLookup = try service.lookupWord(surfaceForm: "adapt")
        XCTAssertEqual(offlineLookup.lemma, "adapt")

        // 3. Phrase Detection OFF -> scan returns disabled, manual expand still works
        XCTAssertFalse(service.hasEligibleAIModel(for: .phraseDetection))
        let phraseScan = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertTrue(phraseScan.wasDisabled)
        let tokens = service.tokenize(unit: article.focusUnits[1])
        let relyTok = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "rely" }))
        let tapRely = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: tokens, tappedTokenId: relyTok.id)
        XCTAssertEqual(tapRely.primaryMode, .word)
        XCTAssertTrue(tapRely.canExpandRight)
        let expanded = service.expandSpan(tokens: tokens, currentSpan: tapRely.selectedSpan, direction: .right)
        XCTAssertEqual(expanded?.span.wordTokenIds.count, 2)

        // 4. Coreference OFF -> tapping "it" resolves as .word (not .coreference), AI coref returns nil (0 HTTP)
        XCTAssertFalse(service.hasEligibleAIModel(for: .coreference))
        let itTok = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "it" }))
        let tapIt = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: tokens, tappedTokenId: itTok.id)
        XCTAssertEqual(tapIt.primaryMode, .word)
        XCTAssertFalse(tapIt.isCoreferenceCandidate)
        let corefOutcome = try await service.resolveCoreferenceWithAI(articleId: article.id, focusIndex: 1, wordIndex: tapIt.tappedWordIndex)
        XCTAssertNil(corefOutcome.resolution)

        // 5. Proper Noun Detection OFF -> batch scan disabled, existing saved proper noun & manual marking unaffected
        XCTAssertFalse(service.hasEligibleAIModel(for: .properNounDetection))
        let properOutcome = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertTrue(properOutcome.wasDisabled)
        let highlights = try service.highlightStylesByUnit(articleId: article.id, forTokenGroups: [1: tokens])
        let k8sTok = try XCTUnwrap(tokens.first(where: { $0.text == "Kubernetes" }))
        XCTAssertEqual(highlights[1]?[k8sTok.id], .properNoun, "Existing saved proper noun must remain highlighted")
        let manualEntry = try service.markAsProperNoun(lemma: "docker", displayForm: "Docker", note: "容器工具")
        XCTAssertTrue(manualEntry.isProperNoun)

        XCTAssertTrue(transport.requests.isEmpty, "Zero AI HTTP requests may be issued when all 5 features are disabled")
    }
}

private final class StubOfflineTranslator: SentenceTranslating, @unchecked Sendable {
    func translateToTraditionalChinese(_ text: String) async throws -> String {
        "離線翻譯結果"
    }
}
