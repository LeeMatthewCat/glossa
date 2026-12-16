import Foundation
import XCTest
@testable import ReadingCore

final class AIFeaturesTests: XCTestCase {

    // MARK: - #61 Contextual Sentence Translation (Context Window, Cache, Retranslate, Offline Degradation)

    func testContextualSentenceTranslationBoundsContextCachesAndRetranslatesWithNextModel() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            let url = req.url?.absoluteString ?? ""
            if url.contains("gemma-4-31b-it") {
                let ok = #"{"candidates":[{"content":{"parts":[{"text":"現代 Transformer 模型運行於分散式叢集之上。"}]}}],"usageMetadata":{"totalTokenCount":90}}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            if url.contains("gemini-3.5-flash-lite") {
                let ok = #"{"candidates":[{"content":{"parts":[{"text":"當代 Transformer 架構部署在分散式運算叢集上。"}]}}],"usageMetadata":{"totalTokenCount":85}}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            translator: MockTranslator { "系統離線：\($0)" },
            aiTransport: transport,
            apiKeyStore: keyStore
        )
        try service.saveAISettingsConfig(AISettingsConfig(queue: [
            AIModelConfig(provider: .google, modelId: "gemma-4-31b-it", inputTokenLimit: 131_072),
            AIModelConfig(provider: .google, modelId: "gemini-3.5-flash-lite", inputTokenLimit: 1_048_576)
        ]))

        let article = try service.importArticle(
            title: "How Transformer Models Run at Scale",
            rawBody: """
            Sentence one far before should be excluded from context. Sentence two immediately before two. Sentence three immediately before one. Modern Transformer models run on distributed clusters. Sentence five immediately after one. Sentence six immediately after two. Sentence seven far after should be excluded from context.
            """
        )
        // focusIndex 0 = title, 1 = s1, 2 = s2, 3 = s3, 4 = target, 5 = s5, 6 = s6, 7 = s7
        let targetIndex = 4

        // 0. Offline translation works independently and saves apple_offline cache
        let offline = try await service.translateFocusUnit(articleId: article.id, focusIndex: targetIndex)
        XCTAssertEqual(offline.provider, "apple_offline")
        XCTAssertFalse(offline.isAITranslation)

        // 1. AI contextual translation upgrades offline cache & sends strictly ±2 surrounding sentences
        let aiOutcome = try await service.translateFocusUnitWithAI(articleId: article.id, focusIndex: targetIndex)
        XCTAssertEqual(aiOutcome.translation.modelId, "gemma-4-31b-it")
        XCTAssertTrue(aiOutcome.translation.isAITranslation)
        XCTAssertEqual(aiOutcome.translation.translatedZh, "現代 Transformer 模型運行於分散式叢集之上。")
        XCTAssertEqual(transport.requests.count, 1)

        // Inspect sent prompt payload: includes title + ±2 sentences, excludes s1 and s7
        let bodyStr = String(data: try XCTUnwrap(transport.requests[0].httpBody), encoding: .utf8) ?? ""
        XCTAssertTrue(bodyStr.contains("How Transformer Models Run at Scale"))
        XCTAssertTrue(bodyStr.contains("Sentence two immediately before two."))
        XCTAssertTrue(bodyStr.contains("Sentence three immediately before one."))
        XCTAssertTrue(bodyStr.contains("Modern Transformer models run on distributed clusters."))
        XCTAssertTrue(bodyStr.contains("Sentence five immediately after one."))
        XCTAssertTrue(bodyStr.contains("Sentence six immediately after two."))
        XCTAssertFalse(bodyStr.contains("Sentence one far before should be excluded"), "Must not send sentences outside ±2 window")
        XCTAssertFalse(bodyStr.contains("Sentence seven far after should be excluded"), "Must not send whole article")

        // 2. Cache hit: calling again does NOT trigger another HTTP request
        let cachedOutcome = try await service.translateFocusUnitWithAI(articleId: article.id, focusIndex: targetIndex)
        XCTAssertEqual(cachedOutcome.translation.translatedZh, aiOutcome.translation.translatedZh)
        XCTAssertEqual(transport.requests.count, 1)

        // 3. Re-translate with next model overwrites cache
        let retranslated = try await service.translateFocusUnitWithAI(
            articleId: article.id,
            focusIndex: targetIndex,
            skipModelId: "gemma-4-31b-it",
            forceRefresh: true
        )
        XCTAssertEqual(retranslated.translation.modelId, "gemini-3.5-flash-lite")
        XCTAssertEqual(retranslated.translation.translatedZh, "當代 Transformer 架構部署在分散式運算叢集上。")
        XCTAssertEqual(try service.cachedTranslation(articleId: article.id, focusIndex: targetIndex)?.modelId, "gemini-3.5-flash-lite")
    }

    func testContextWindowAutoShrinksForSmallContextModels() {
        let units = (0...6).map { idx in
            FocusUnit(index: idx, text: idx == 0 ? "Title" : "Sentence \(idx).", isTitle: idx == 0, paragraphIndex: idx == 0 ? nil : 0)
        }
        let standard = AIContextWindow.build(articleTitle: "Title", focusUnits: units, focusIndex: 3, inputTokenLimit: 128_000)
        XCTAssertEqual(standard.precedingSentences, ["Sentence 1.", "Sentence 2."])
        XCTAssertEqual(standard.followingSentences, ["Sentence 4.", "Sentence 5."])

        let mediumSmall = AIContextWindow.build(articleTitle: "Title", focusUnits: units, focusIndex: 3, inputTokenLimit: 4_096)
        XCTAssertEqual(mediumSmall.precedingSentences, ["Sentence 2."])
        XCTAssertEqual(mediumSmall.followingSentences, ["Sentence 4."])

        let tiny = AIContextWindow.build(articleTitle: "Title", focusUnits: units, focusIndex: 3, inputTokenLimit: 1_024)
        XCTAssertTrue(tiny.precedingSentences.isEmpty)
        XCTAssertTrue(tiny.followingSentences.isEmpty)
        XCTAssertEqual(tiny.targetSentence, "Sentence 3.")
    }

    func testContextualTranslationDegradesCleanlyToOfflineWhenNoAIKeyConfigured() async throws {
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            translator: MockTranslator { "離線：\($0)" },
            aiTransport: nil,
            apiKeyStore: InMemoryAPIKeyStore()
        )
        let article = try service.importArticle(title: "Test", rawBody: "Offline reading works smoothly.")
        let offline = try await service.translateFocusUnit(articleId: article.id, focusIndex: 1)
        XCTAssertEqual(offline.translatedZh, "離線：Offline reading works smoothly.")

        do {
            _ = try await service.translateFocusUnitWithAI(articleId: article.id, focusIndex: 1)
            XCTFail("Expected noAvailableModel")
        } catch let error as AIError {
            guard case .noAvailableModel = error else {
                return XCTFail("Expected noAvailableModel, got \(error)")
            }
        }
        // Offline cache remains intact
        XCTAssertEqual(try service.cachedTranslation(articleId: article.id, focusIndex: 1)?.translatedZh, "離線：Offline reading works smoothly.")
    }

    // MARK: - #62 Contextual Word Lookup Sense (Single-Char POS, Cache Key, Retranslate)

    func testContextualWordSenseNormalizesPOSToSingleCharCachesByUnitAndRetranslates() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            let url = req.url?.absoluteString ?? ""
            if url.contains("gemma-4-31b-it") {
                // Intentionally return English "verb" to verify normalization to single-char "動"
                let ok = #"{"candidates":[{"content":{"parts":[{"text":"{\"pos\":\"verb\",\"sense\":\"運行；執行（模型於叢集上運作）\"}"}]}}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            if url.contains("api.openai.com") {
                let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                XCTAssertTrue(body.contains("gpt-4o-mini"))
                let ok = #"{"choices":[{"message":{"content":"{\"pos\":\"動詞\",\"sense\":\"執行；運轉\"}"}}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid", .openai: "sk-valid"])
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: keyStore
        )
        try service.saveAISettingsConfig(AISettingsConfig(queue: [
            AIModelConfig(provider: .google, modelId: "gemma-4-31b-it"),
            AIModelConfig(provider: .openai, modelId: "gpt-4o-mini")
        ]))

        let article = try service.importArticle(
            title: "How Transformer Models Run at Scale",
            rawBody: "Modern Transformer models run on distributed clusters. Athletes run five kilometers every morning."
        )

        // 1. Lookup in sentence 1 -> normalized single-char POS "動"
        let first = try await service.lookupContextualWordSenseWithAI(
            articleId: article.id, focusIndex: 1, surfaceForm: "run", lemma: "run"
        )
        XCTAssertEqual(first.sense.pos, "動")
        XCTAssertEqual(first.sense.senseZh, "運行；執行（模型於叢集上運作）")
        XCTAssertEqual(first.sense.modelId, "gemma-4-31b-it")
        XCTAssertEqual(transport.requests.count, 1)

        // 2. Cache hit for same (article_id, focus_index, lemma) -> zero extra network calls
        let hit = try await service.lookupContextualWordSenseWithAI(
            articleId: article.id, focusIndex: 1, surfaceForm: "run", lemma: "run"
        )
        XCTAssertEqual(hit.sense.senseZh, first.sense.senseZh)
        XCTAssertEqual(transport.requests.count, 1)

        // 3. Different focus_index (sentence 2) has independent cache key
        let sentence2 = try await service.lookupContextualWordSenseWithAI(
            articleId: article.id, focusIndex: 2, surfaceForm: "run", lemma: "run"
        )
        XCTAssertEqual(sentence2.sense.focusIndex, 2)
        XCTAssertEqual(transport.requests.count, 2)

        // 4. Retranslate with next model overwrites cache for sentence 1
        let retried = try await service.lookupContextualWordSenseWithAI(
            articleId: article.id,
            focusIndex: 1,
            surfaceForm: "run",
            lemma: "run",
            skipModelId: "gemma-4-31b-it",
            forceRefresh: true
        )
        XCTAssertEqual(retried.sense.modelId, "gpt-4o-mini")
        XCTAssertEqual(retried.sense.pos, "動")
        XCTAssertEqual(retried.sense.senseZh, "執行；運轉")
        XCTAssertEqual(try service.cachedContextualWordSense(articleId: article.id, focusIndex: 1, lemma: "run")?.modelId, "gpt-4o-mini")
    }

    // MARK: - #63 Proper Noun Detection, Reach-Sentence Auto-Collection, Bidirectional Display & Quiz Exclusion

    func testProperNounDetectionCapsAt1000CachesCollectsOnlyOnFocusArrivalAndExcludesFromQuiz() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            let url = req.url?.absoluteString ?? ""
            if url.hasSuffix("/v1beta/decisions") {
                return AIHTTPResponse(
                    statusCode: 200,
                    data: TestFixtureBuilder.googleDecisionsResponse(
                        for: req,
                        approvedTerms: ["Transformer", "Kubernetes", "Federal Reserve"]
                    )
                )
            }
            if url.contains("gemma-4-31b-it") {
                let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                let note: String
                if body.contains("Transformer") {
                    note = "由 Google 提出、以自注意力機制為核心的深度學習模型架構。"
                } else {
                    note = "開源容器編排平台，自動化部署與管理分散式叢集。"
                }
                let ok = #"{"candidates":[{"content":{"parts":[{"text":"\#(note)"}]}}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: keyStore
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            queue: [AIModelConfig(provider: .google, modelId: "gemma-4-31b-it")],
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")],
            properNounDetectionMode: .geminiDecision1
        ))

        let article = try service.importArticle(
            title: "How Transformer Models Run at Scale",
            rawBody: """
            Modern Transformer models run on distributed clusters. Unlike an electrical transformer, neural networks scale with attention. When teams deploy on Kubernetes, autoscalers launch GPUs. Analysts at the Federal Reserve also track AI spending.
            """
        )

        // 1. First article open runs ONE batched Gemini Decision 1 call and caches results
        let firstDetect = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertFalse(firstDetect.fromCache)
        XCTAssertEqual(Set(firstDetect.detected.map(\.term)), Set(["Transformer", "Kubernetes", "Federal Reserve"]))
        XCTAssertEqual(transport.requests.count, 1)

        // 2. Subsequent call hits SQLite cache with ZERO additional network requests
        let secondDetect = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertTrue(secondDetect.fromCache)
        XCTAssertEqual(transport.requests.count, 1)

        // 3. Article highlights mark detected proper nouns with `.properNoun` even BEFORE collection
        var tokenGroups: [Int: [TextToken]] = [:]
        for unit in article.focusUnits {
            tokenGroups[unit.index] = service.tokenize(unit: unit)
        }
        let highlights = try service.highlightStylesByUnit(articleId: article.id, forTokenGroups: tokenGroups)
        let k8sToken = try XCTUnwrap(tokenGroups[3]?.first(where: { $0.text == "Kubernetes" }))
        XCTAssertEqual(highlights[3]?[k8sToken.id], .properNoun)
        // Lowercase "transformer" in sentence 2 ("Unlike an electrical transformer...") must NOT be highlighted as .properNoun
        let lowerTransformerTok = try XCTUnwrap(tokenGroups[2]?.first(where: { $0.text == "transformer" }))
        XCTAssertNil(highlights[2]?[lowerTransformerTok.id], "Detected proper noun must not mis-highlight lowercase general words")

        // Tapping "Federal" in uncollected detected multi-word proper noun "Federal Reserve" frames the full phrase
        let fedTok = try XCTUnwrap(tokenGroups[4]?.first(where: { $0.text == "Federal" }))
        let extraProperPhrases = service.activeDetectedMultiWordProperNouns(articleId: article.id, focusIndex: 4)
        let tapRes = try service.resolveTapInSentence(tokens: tokenGroups[4]!, tappedTokenId: fedTok.id, extraMultiWordLemmas: extraProperPhrases)
        XCTAssertEqual(tapRes.selectedSpan.surfaceText, "Federal Reserve")
        XCTAssertEqual(tapRes.selectedSpan.matchedLemma, "federal reserve")

        // Disabling detection suppresses cached AI-detected highlights and focus-arrival auto-collection
        try service.saveAISettingsConfig(AISettingsConfig(
            queue: [AIModelConfig(provider: .google, modelId: "gemma-4-31b-it")],
            properNounDetectionMode: .disabled
        ))
        let disabledHighlights = try service.highlightStylesByUnit(articleId: article.id, forTokenGroups: tokenGroups)
        XCTAssertNil(disabledHighlights[3]?[k8sToken.id], "Disabling detection must suppress cached AI-detected highlights")
        let disabledArrival = try service.collectProperNounsOnFocusArrival(articleId: article.id, focusIndex: 3)
        XCTAssertTrue(disabledArrival.isEmpty, "Disabling detection must suppress focus-arrival auto-collection")

        // Re-enable for remaining assertions
        try service.saveAISettingsConfig(AISettingsConfig(
            queue: [AIModelConfig(provider: .google, modelId: "gemma-4-31b-it")],
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")],
            properNounDetectionMode: .geminiDecision1
        ))

        // 4. Focus reaches sentence 1 ("Modern Transformer models..."): ONLY Transformer is auto-collected; Kubernetes & Federal Reserve remain uncollected!
        let collectedAt1 = try service.collectProperNounsOnFocusArrival(articleId: article.id, focusIndex: 1)
        XCTAssertEqual(collectedAt1.map(\.displayForm), ["Transformer"])
        XCTAssertNotNil(try service.vocabEntry(lemma: "transformer", isProperNoun: true))
        XCTAssertNil(try service.vocabEntry(lemma: "kubernetes", isProperNoun: true), "Unread sentence must NOT be pre-collected")
        XCTAssertNil(try service.vocabEntry(lemma: "federal reserve", isProperNoun: true), "Unread sentence must NOT be pre-collected")

        // 5. Generate AI explanation for collected proper noun
        let explained = try await service.generateProperNounExplanationWithAI(
            articleId: article.id, focusIndex: 1, lemma: "transformer", displayForm: "Transformer"
        )
        XCTAssertEqual(explained.entry.properNote, "由 Google 提出、以自注意力機制為核心的深度學習模型架構。")

        // 6. Order-independent bidirectional display:
        // Case A: Proper noun ("Transformer") was collected FIRST, now collect general ("transformer")
        _ = try service.collectActiveWord(lemma: "transformer", displayForm: "transformer", origin: .article(articleId: article.id, focusIndex: 2))
        let generalDetailAfter = try service.vocabDetail(lemma: "transformer", isProperNoun: false)
        XCTAssertEqual(generalDetailAfter.linkedProperNoun?.displayForm, "Transformer")
        XCTAssertEqual(generalDetailAfter.linkedProperNoun?.properNote, "由 Google 提出、以自注意力機制為核心的深度學習模型架構。")
        XCTAssertTrue(generalDetailAfter.relatedGroups.properCounterparts.contains(where: { $0.isProperNoun && $0.english == "Transformer" }))

        // Case B: General word ("adapt") collected FIRST, then proper noun ("Adapt") collected SECOND
        _ = try service.collectActiveWord(lemma: "adapt", displayForm: "adapt")
        _ = try service.markAsProperNoun(lemma: "adapt", displayForm: "Adapt", note: "某框架名稱")
        let adaptDetail = try service.vocabDetail(lemma: "adapt", isProperNoun: false)
        XCTAssertEqual(adaptDetail.linkedProperNoun?.displayForm, "Adapt")
        XCTAssertEqual(adaptDetail.linkedProperNoun?.properNote, "某框架名稱")

        // 7. Data-layer quiz exclusion: proper nouns NEVER enter daily quiz, early practice, or tag cram!
        _ = try service.addTag("AI 論文", toLemma: "transformer", isProperNoun: true)
        let dailyCards = try service.buildQuizRound()
        XCTAssertFalse(dailyCards.contains(where: { $0.entry.isProperNoun }))
        let earlyCards = try service.buildEarlyPracticeRound()
        XCTAssertFalse(earlyCards.contains(where: { $0.entry.isProperNoun }))
        let cramCards = try service.buildTagCramRound(tagName: "AI 論文")
        XCTAssertFalse(cramCards.contains(where: { $0.entry.isProperNoun }))

        // 8. Local pre-filter enforces hard cap of 2,000 candidates
        let hugeTerms = (1...2200).map { "TermAlpha\($0)X" }.joined(separator: " and ")
        let hugeArticle = try service.importArticle(title: "Huge", rawBody: hugeTerms + ".")
        let candidates = service.extractProperNounCandidates(for: hugeArticle)
        XCTAssertLessThanOrEqual(candidates.count, 2_000)
    }

    func testProperNounDetectionRespectsDisabledSetting() async throws {
        let transport = MockAIHTTPTransport { _, _ in
            XCTFail("Must not call Gemini Decision 1 when detection is disabled")
            return AIHTTPResponse(statusCode: 500, data: Data())
        }
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(properNounDetectionMode: .disabled))
        let article = try service.importArticle(title: "Kubernetes Guide", rawBody: "Kubernetes runs containers.")

        let outcome = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertTrue(outcome.wasDisabled)
        XCTAssertTrue(outcome.detected.isEmpty)
        XCTAssertTrue(transport.requests.isEmpty)
    }

    // MARK: - #64 On-Demand Dictionary AI Backfill (Missing Entry, Missing Chinese POS, Cache Hit, Zero Background Scan)

    func testOnDemandDictionaryBackfillCachesInFallbackTableAndNeverRunsOnListVocab() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if body.contains("quantization") {
                let payload = """
                {
                  "primary_pos": "noun",
                  "definitions": [
                    {"pos": "noun", "zh": "量化（壓縮模型權重精度以降低記憶體佔用）", "en": "compression of weights to lower precision"}
                  ],
                  "examples": [
                    {"en": "4-bit quantization reduces GPU memory usage.", "zh": "4 位元量化可降低 GPU 記憶體用量。"}
                  ]
                }
                """
                let escaped = String(data: try JSONEncoder().encode(payload), encoding: .utf8)!
                let ok = #"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            if body.contains("quiddity") {
                let payload = """
                {
                  "primary_pos": "名",
                  "definitions": [
                    {"pos": "名", "zh": "本質；真髓", "en": "the inherent nature or essence"}
                  ],
                  "examples": []
                }
                """
                let escaped = String(data: try JSONEncoder().encode(payload), encoding: .utf8)!
                let ok = #"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: keyStore
        )
        try service.saveAISettingsConfig(AISettingsConfig(queue: [
            AIModelConfig(provider: .google, modelId: "gemma-4-31b-it")
        ]))

        // Collect two missing/incomplete words into vocab library
        _ = try service.collectActiveWord(lemma: "quantization", displayForm: "quantization")
        _ = try service.collectActiveWord(lemma: "quiddity", displayForm: "quiddity")

        // 1. Listing vocab library NEVER triggers background AI backfill
        let list = try service.listVocab(filter: .all)
        XCTAssertEqual(list.count, 2)
        XCTAssertTrue(transport.requests.isEmpty, "Browsing vocab list must never trigger background AI backfill")

        // 2. Actively opening missing word "quantization" triggers on-demand backfill and writes to fallback_dictionary_cache
        XCTAssertTrue(try service.needsOnDemandAIDictionaryBackfill(lemma: "quantization"))
        let first = try await service.backfillDictionaryEntryWithAI(
            lemma: "quantization",
            displayForm: "quantization",
            contextSentence: "Engineers apply quantization to cut memory usage."
        )
        XCTAssertFalse(first.fromCache)
        XCTAssertEqual(first.record.source, .aiBackfill)
        XCTAssertEqual(first.record.primaryPos, "名")
        XCTAssertEqual(first.record.definitions.first?.pos, "名")
        XCTAssertEqual(first.record.definitions.first?.zh, "量化（壓縮模型權重精度以降低記憶體佔用）")
        XCTAssertEqual(first.record.examples.count, 1)
        XCTAssertEqual(transport.requests.count, 1)

        // 3. Lookup & VocabDetail now read directly from fallback_dictionary_cache
        let detail = try service.vocabDetail(lemma: "quantization", isProperNoun: false)
        XCTAssertEqual(detail.dictionaryEntry?.source, .aiBackfill)
        XCTAssertEqual(detail.dictionaryEntry?.definitions.first?.zh, "量化（壓縮模型權重精度以降低記憶體佔用）")
        XCTAssertFalse(try service.needsOnDemandAIDictionaryBackfill(lemma: "quantization"))

        // 4. Subsequent open hits cache with ZERO additional AI calls
        let second = try await service.backfillDictionaryEntryWithAI(lemma: "quantization")
        XCTAssertTrue(second.fromCache)
        XCTAssertEqual(transport.requests.count, 1)

        // 5. Word present in reference dict but missing Traditional Chinese ("quiddity") also backfills on demand
        XCTAssertTrue(try service.needsOnDemandAIDictionaryBackfill(lemma: "quiddity"))
        let quiddityBackfill = try await service.backfillDictionaryEntryWithAI(lemma: "quiddity")
        XCTAssertFalse(quiddityBackfill.fromCache)
        XCTAssertEqual(quiddityBackfill.record.definitions.first?.zh, "本質；真髓")
        let quiddityLookup = try service.lookupWord(surfaceForm: "quiddity")
        XCTAssertEqual(quiddityLookup.dictionaryEntry?.definitions.first?.zh, "本質；真髓")
        XCTAssertEqual(quiddityLookup.dictionaryEntry?.ipa, "/ˈkwɪd.ɪ.ti/", "Reference IPA is preserved when merging AI backfill")
    }
}
