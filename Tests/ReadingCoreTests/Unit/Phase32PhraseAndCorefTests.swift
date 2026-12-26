import Foundation
import XCTest
@testable import ReadingCore

final class Phase32PhraseAndCorefTests: XCTestCase {

    // MARK: - #66 Lazy Chunked Phrase Scanning, SQLite Cache, 429 Fallback, Toggle & Offline Degradation

    func testPhraseLazyChunkedScanningDynamicBatchSizeCacheHitAndRateLimitFallback() async throws {
        let transport = MockAIHTTPTransport { req, callIndex in
            let url = req.url?.absoluteString ?? ""
            let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""

            if callIndex == 0 {
                // First chunk scan on gemini-2.5-flash (locked to lowest thinking level)
                XCTAssertTrue(url.contains("gemini-2.5-flash"))
                XCTAssertTrue(body.contains("\"thinkingBudget\":0"), "Phrase scan must lock lowest thinking level")
                // Must only include chunk 0 (focus units 0..4), never sentence 10
                XCTAssertTrue(body.contains("In light of tight deadlines"))
                XCTAssertFalse(body.contains("Sentence ten far away"), "Lazy chunk scan must not send whole article")

                let payload = """
                {"phrases":[{"focus_index":2,"lemma":"in light of","word_positions":[0,1,2],"is_discontinuous":false}]}
                """
                let escaped = String(data: try JSONEncoder().encode(payload), encoding: .utf8)!
                return AIHTTPResponse(
                    statusCode: 200,
                    data: Data(#"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}],"usageMetadata":{"totalTokenCount":120}}"#.utf8)
                )
            }

            if callIndex == 1 {
                // Simulate 429 rate limit on primary model for second chunk -> must seamlessly fall back to secondary model
                XCTAssertTrue(url.contains("gemini-2.5-flash"))
                return AIHTTPResponse(statusCode: 429, data: Data(#"{"error":{"message":"RESOURCE_EXHAUSTED"}}"#.utf8))
            }

            if callIndex == 2 {
                XCTAssertTrue(url.contains("api.openai.com"))
                let payload = """
                {"phrases":[{"focus_index":5,"lemma":"carry out","word_positions":[2,3],"is_discontinuous":false}]}
                """
                let escaped = String(data: try JSONEncoder().encode(payload), encoding: .utf8)!
                return AIHTTPResponse(
                    statusCode: 200,
                    data: Data(#"{"choices":[{"message":{"content":\#(escaped)}}],"usage":{"total_tokens":110}}"#.utf8)
                )
            }

            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok", .openai: "sk-ok"])
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: keyStore
        )
        // Fixed 5-sentence chunk size (ADR-0017): chunk 0 is 0..4, chunk 1 is 5..9
        try service.saveAISettingsConfig(AISettingsConfig(
            queue: [
                AIModelConfig(provider: .google, modelId: "gemini-2.5-flash", inputTokenLimit: 2_048),
                AIModelConfig(provider: .openai, modelId: "gpt-4o-mini", inputTokenLimit: 2_048)
            ],
            phraseDetectionEnabled: true
        ))

        let sentences = [
            "First sentence introduces the topic.",
            "In light of tight deadlines, the team prepared carefully.",
            "Third sentence explains deployment plans.",
            "Fourth sentence adds review notes.",
            "Engineers quickly carry out the rollout plan.",
            "Sixth sentence checks metrics.",
            "Seventh sentence verifies logs.",
            "Eighth sentence tracks latency.",
            "Ninth sentence observes errors.",
            "Sentence ten far away should not be scanned yet."
        ]
        let article = try service.importArticle(title: "Migration Notes", rawBody: sentences.joined(separator: " "))

        // 1. Scan for focusIndex 2 (chunk 0..4) -> 1 HTTP request, no dictionary backfill requests
        let first = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 2)
        XCTAssertFalse(first.fromCache)
        XCTAssertFalse(first.wasDisabled)
        XCTAssertEqual(first.phrases.count, 1)
        XCTAssertEqual(first.phrases.first?.lemma, "in light of")
        XCTAssertEqual(first.phrases.first?.wordPositions, [0, 1, 2])
        XCTAssertEqual(transport.requests.count, 1)

        // 2. Revisiting focusIndex 1 or 2 inside same cached chunk -> cache hit, 0 extra requests
        let cachedHit = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertTrue(cachedHit.fromCache)
        XCTAssertEqual(transport.requests.count, 1)

        // 3. Moving to focusIndex 5 (chunk 5..9) -> hits 429 on primary, automatically falls back to OpenAI secondary
        let second = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 5)
        XCTAssertFalse(second.fromCache)
        XCTAssertEqual(second.phrases.first?.lemma, "carry out")
        XCTAssertEqual(second.phrases.first?.modelId, "gpt-4o-mini")
        XCTAssertEqual(transport.requests.count, 3)

        // 4. SQLite cache persists across queries
        let storedUnit2 = try service.cachedPhrases(articleId: article.id, focusIndex: 2)
        let storedUnit5 = try service.cachedPhrases(articleId: article.id, focusIndex: 5)
        XCTAssertEqual(storedUnit2.map(\.lemma), ["in light of"])
        XCTAssertEqual(storedUnit5.map(\.lemma), ["carry out"])
    }

    func testPhraseDetectionDisabledToggleAndOfflineDegradationMakeZeroRequests() async throws {
        let transport = MockAIHTTPTransport { _, _ in
            XCTFail("Must not send any network request when disabled")
            return AIHTTPResponse(statusCode: 500, data: Data())
        }
        let userDB = try UserDatabase(path: ":memory:")
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: keyStore
        )

        let article = try service.importArticle(
            title: "Test",
            rawBody: "In light of tight deadlines, engineers prepared."
        )
        // Seed a cached phrase in SQLite
        _ = try userDB.upsertPhraseScanChunk(ArticlePhraseScanChunk(
            articleId: article.id,
            chunkStartIndex: 0,
            chunkEndIndex: 1,
            phrases: [
                DetectedPhrase(
                    focusIndex: 1,
                    lemma: "in light of",
                    displayForm: "in light of",
                    isDiscontinuous: false,
                    wordPositions: [0, 1, 2],
                    provider: "google",
                    modelId: "gemini-2.5-flash"
                )
            ],
            provider: "google",
            modelId: "gemini-2.5-flash"
        ))

        // Disable phrase detection and persist in SQLite
        try service.saveAISettingsConfig(AISettingsConfig(
            queue: [AIModelConfig(provider: .google, modelId: "gemini-2.5-flash")],
            phraseDetectionEnabled: false
        ))
        XCTAssertFalse(try service.getAISettingsConfig().phraseDetectionEnabled)

        // Scan must return disabled with 0 network requests
        let scanOutcome = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertTrue(scanOutcome.wasDisabled)
        XCTAssertEqual(transport.requests.count, 0)

        // Tap arbitration must NOT expand cached phrase when disabled
        let unit = article.focusUnits[1]
        let tokens = service.tokenize(unit: unit)
        let lightToken = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "light" }))
        let tap = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: tokens, tappedTokenId: lightToken.id)
        XCTAssertEqual(tap.primaryMode, .word)
        XCTAssertNil(tap.matchedPhrase)

        // Offline degradation (no transport / no keys) must silently return empty without throwing
        let offlineService = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: nil,
            apiKeyStore: InMemoryAPIKeyStore()
        )
        let offlineArticle = try offlineService.importArticle(title: "Offline", rawBody: "Offline reading works normally.")
        let offlineScan = try await offlineService.scanPhrasesForProgressIfNeeded(articleId: offlineArticle.id, focusIndex: 1)
        XCTAssertTrue(offlineScan.phrases.isEmpty)
        XCTAssertFalse(offlineScan.wasDisabled)
    }

    // MARK: - #67 Discontinuous Phrase Normalization, Bridge Positions & Priority Arbitration

    func testDiscontinuousPhraseNormalizationBridgePositionsAndPriorityArbitration() async throws {
        // 1. Normalization of discontinuous variants into canonical `...` format
        XCTAssertEqual(PhraseNormalizer.normalize("Take [something] for granted"), "take ... for granted")
        XCTAssertEqual(PhraseNormalizer.normalize("take … for granted"), "take ... for granted")
        XCTAssertEqual(PhraseNormalizer.normalize("take sb/sth for granted"), "take ... for granted")
        XCTAssertEqual(PhraseNormalizer.normalize("take  ___  for   granted"), "take ... for granted")
        XCTAssertEqual(PhraseNormalizer.normalize("  In   Light  Of "), "in light of")

        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary()
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            textModels: [AIModelConfig(provider: .google, modelId: "gemini-2.5-flash")],
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")]
        ))
        let article = try service.importArticle(
            title: "Engineering Culture",
            rawBody: """
            Junior engineers often take his generous mentorship for granted until outage. Elena came up with a cleaner deployment checklist for Machine Learning pipelines.
            """
        )

        // Seed discontinuous phrase in sentence 1 & overlapping phrases + proper noun in sentence 2
        _ = try userDB.upsertPhraseScanChunk(ArticlePhraseScanChunk(
            articleId: article.id,
            chunkStartIndex: 0,
            chunkEndIndex: 2,
            phrases: [
                DetectedPhrase(
                    focusIndex: 1,
                    lemma: PhraseNormalizer.normalize("take [something] for granted"),
                    displayForm: "take ... for granted",
                    isDiscontinuous: true,
                    wordPositions: [3, 7, 8],
                    provider: "google",
                    modelId: "gemini-2.5-flash"
                ),
                DetectedPhrase(
                    focusIndex: 2,
                    lemma: "come up",
                    displayForm: "come up",
                    isDiscontinuous: false,
                    wordPositions: [1, 2],
                    provider: "google",
                    modelId: "gemini-2.5-flash"
                ),
                DetectedPhrase(
                    focusIndex: 2,
                    lemma: "come up with",
                    displayForm: "come up with",
                    isDiscontinuous: false,
                    wordPositions: [1, 2, 3],
                    provider: "google",
                    modelId: "gemini-2.5-flash"
                ),
                DetectedPhrase(
                    focusIndex: 2,
                    lemma: "for machine learning",
                    displayForm: "for machine learning",
                    isDiscontinuous: false,
                    wordPositions: [8, 9, 10],
                    provider: "google",
                    modelId: "gemini-2.5-flash"
                )
            ],
            provider: "google",
            modelId: "gemini-2.5-flash"
        ))
        _ = try userDB.upsertProperNounDetectionCache(ArticleProperNounDetectionCache(
            articleId: article.id,
            decisionModel: "gemini-decision-1",
            detected: [DetectedProperNoun(term: "Machine Learning", lemma: "machine learning", unitIndices: [2])]
        ))

        // 2. Discontinuous phrase: tapping "take" (pos 3), "for" (pos 7), or "granted" (pos 8) all resolve to the same phrase with bridgePositions [4, 5, 6]
        let unit1Tokens = service.tokenize(unit: article.focusUnits[1])
        for targetWord in ["take", "for", "granted"] {
            let tok = try XCTUnwrap(unit1Tokens.first(where: { $0.normalizedWord == targetWord }))
            let res = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: unit1Tokens, tappedTokenId: tok.id)
            XCTAssertEqual(res.primaryMode, .phrase, "Expected phrase when tapping \(targetWord)")
            XCTAssertEqual(res.matchedPhrase?.lemma, "take ... for granted")
            XCTAssertEqual(res.matchedPhrase?.isDiscontinuous, true)
            XCTAssertEqual(res.matchedPhrase?.wordPositions, [3, 7, 8])
            XCTAssertEqual(res.matchedPhrase?.bridgePositions, [4, 5, 6])
        }

        // Tapping a bridge word ("generous") should NOT falsely trigger the discontinuous phrase
        let bridgeTok = try XCTUnwrap(unit1Tokens.first(where: { $0.normalizedWord == "generous" }))
        let bridgeRes = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: unit1Tokens, tappedTokenId: bridgeTok.id)
        XCTAssertEqual(bridgeRes.primaryMode, .word)

        // 3. Longest overlapping phrase wins: tapping "came" or "up" picks "come up with" (3 words) over "come up" (2 words)
        let unit2Tokens = service.tokenize(unit: article.focusUnits[2])
        let upTok = try XCTUnwrap(unit2Tokens.first(where: { $0.normalizedWord == "up" }))
        let overlapRes = try service.resolveReadingTap(articleId: article.id, focusIndex: 2, tokens: unit2Tokens, tappedTokenId: upTok.id)
        XCTAssertEqual(overlapRes.primaryMode, .phrase)
        XCTAssertEqual(overlapRes.matchedPhrase?.lemma, "come up with")

        // 4. Proper noun beats overlapping phrase: tapping "Machine" picks proper noun "Machine Learning"
        let machineTok = try XCTUnwrap(unit2Tokens.first(where: { $0.normalizedWord == "machine" }))
        let properRes = try service.resolveReadingTap(articleId: article.id, focusIndex: 2, tokens: unit2Tokens, tappedTokenId: machineTok.id)
        XCTAssertEqual(properRes.primaryMode, .properNoun)
        XCTAssertEqual(properRes.selectedSpan.matchedLemma, "machine learning")
    }

    // MARK: - #68 Coreference Asymmetric Window, Whitelist, Exact Token-Index Cache & Offline Degradation

    func testCoreferenceAsymmetricContextWindowAndSmallModelAutoShrinking() {
        let units = (0...10).map { idx in
            FocusUnit(
                index: idx,
                text: idx == 0 ? "Resilient Migrations" : "Sentence \(idx) content.",
                isTitle: idx == 0,
                paragraphIndex: idx == 0 ? nil : 0
            )
        }

        // Standard window at focusIndex 7: up to 5 preceding (2,3,4,5,6), focus 7, 1 following (8)
        let standard = CoreferenceContextWindow.build(
            articleTitle: "Resilient Migrations",
            focusUnits: units,
            focusIndex: 7,
            inputTokenLimit: 128_000
        )
        XCTAssertEqual(standard.articleTitle, "Resilient Migrations")
        XCTAssertEqual(standard.precedingSentences.map(\.focusIndex), [2, 3, 4, 5, 6])
        XCTAssertEqual(standard.targetSentence.focusIndex, 7)
        XCTAssertEqual(standard.followingSentences.map(\.focusIndex), [8])

        // Medium-small model (4096): shrinks to 2 preceding + 1 following
        let medium = CoreferenceContextWindow.build(
            articleTitle: "Resilient Migrations",
            focusUnits: units,
            focusIndex: 7,
            inputTokenLimit: 4_096
        )
        XCTAssertEqual(medium.precedingSentences.map(\.focusIndex), [5, 6])
        XCTAssertEqual(medium.followingSentences.map(\.focusIndex), [8])

        // Very small model (1536): 0 preceding + 0 following, always preserves title & focus sentence
        let tiny = CoreferenceContextWindow.build(
            articleTitle: "Resilient Migrations",
            focusUnits: units,
            focusIndex: 7,
            inputTokenLimit: 1_536
        )
        XCTAssertEqual(tiny.articleTitle, "Resilient Migrations")
        XCTAssertEqual(tiny.targetSentence.focusIndex, 7)
        XCTAssertTrue(tiny.precedingSentences.isEmpty)
        XCTAssertTrue(tiny.followingSentences.isEmpty)
    }

    func testCoreferenceWhitelistExactTokenIndexCacheIsolationAndOfflineDegradation() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            // Verify asymmetric window for focus_index 7 includes up to 5 preceding sentences + 1 following, excluding sentence 1 (6 before) & sentence 9 (2 after)
            XCTAssertTrue(body.contains("Resilient Systems"))
            if body.contains("focus_index: 7") {
                XCTAssertFalse(body.contains("Far earlier sentence one"), "Must not include sentence 6 before")
                XCTAssertFalse(body.contains("Far later sentence nine"), "Must not include sentence 2 after")
            }

            if body.contains("word_index: 7") {
                let payload = """
                {"kind":"span","target_focus_index":7,"target_word_positions":[3,4,5],"target_text":"a race condition","summary_zh":"指前文提到的競態條件。"}
                """
                let escaped = String(data: try JSONEncoder().encode(payload), encoding: .utf8)!
                return AIHTTPResponse(statusCode: 200, data: Data(#"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}]}"#.utf8))
            }
            if body.contains("word_index: 12") {
                let payload = """
                {"kind":"span","target_focus_index":7,"target_word_positions":[9,10],"target_text":"the release","summary_zh":"指此次準備上線的發布版本。"}
                """
                let escaped = String(data: try JSONEncoder().encode(payload), encoding: .utf8)!
                return AIHTTPResponse(statusCode: 200, data: Data(#"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}]}"#.utf8))
            }
            if body.contains("which") {
                let payload = """
                {"kind":"clause","target_focus_index":8,"target_word_positions":[0,1,2,3],"target_text":"Automated alerts stayed muted","summary_zh":"指自動告警持續靜音這整個事件。"}
                """
                let escaped = String(data: try JSONEncoder().encode(payload), encoding: .utf8)!
                return AIHTTPResponse(statusCode: 200, data: Data(#"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}]}"#.utf8))
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: keyStore
        )
        try service.saveAISettingsConfig(AISettingsConfig(queue: [
            AIModelConfig(provider: .google, modelId: "gemini-2.5-flash", inputTokenLimit: 128_000)
        ]))

        let sentences = [
            "Far earlier sentence one should be excluded.",
            "Preceding sentence two.",
            "Preceding sentence three.",
            "Preceding sentence four.",
            "Preceding sentence five.",
            "Preceding sentence six.",
            "The compiler flagged a race condition, and it halted the release before it shipped.",
            "Automated alerts stayed muted, which delayed recovery.",
            "Far later sentence nine should be excluded."
        ]
        let article = try service.importArticle(title: "Resilient Systems", rawBody: sentences.joined(separator: " "))
        // focusIndex 7 = "The compiler flagged a race condition, and it halted the release before it shipped."
        // words: 0:The 1:compiler 2:flagged 3:a 4:race 5:condition 6:and 7:it 8:halted 9:the 10:release 11:before 12:it 13:shipped

        // 1. Non-whitelisted word ("compiler" at wordIndex 1) -> nil, 0 network requests
        let nonPronoun = try await service.resolveCoreferenceWithAI(articleId: article.id, focusIndex: 7, wordIndex: 1)
        XCTAssertNil(nonPronoun.resolution)
        XCTAssertEqual(transport.requests.count, 0)

        // 2. First "it" (wordIndex 7) -> 1 request, cached under (articleId, 7, 7)
        let firstIt = try await service.resolveCoreferenceWithAI(articleId: article.id, focusIndex: 7, wordIndex: 7)
        XCTAssertEqual(firstIt.resolution?.targetText, "a race condition")
        XCTAssertEqual(firstIt.resolution?.kind, .span)
        XCTAssertEqual(firstIt.resolution?.targetWordPositions, [3, 4, 5])
        XCTAssertFalse(firstIt.fromCache)
        XCTAssertEqual(transport.requests.count, 1)

        // 3. Repeat first "it" -> SQLite cache hit, 0 extra requests
        let firstItCached = try await service.resolveCoreferenceWithAI(articleId: article.id, focusIndex: 7, wordIndex: 7)
        XCTAssertTrue(firstItCached.fromCache)
        XCTAssertEqual(firstItCached.resolution?.targetText, "a race condition")
        XCTAssertEqual(transport.requests.count, 1)

        // 4. Second "it" in the SAME sentence (wordIndex 12) -> independent request & independent cache entry!
        let secondIt = try await service.resolveCoreferenceWithAI(articleId: article.id, focusIndex: 7, wordIndex: 12)
        XCTAssertFalse(secondIt.fromCache)
        XCTAssertEqual(secondIt.resolution?.targetText, "the release")
        XCTAssertEqual(secondIt.resolution?.targetWordPositions, [9, 10])
        XCTAssertEqual(transport.requests.count, 2)

        // Verify first "it" cache was NOT overwritten by second "it"
        let verifyFirst = try service.cachedCoreferenceResolution(articleId: article.id, focusIndex: 7, wordIndex: 7)
        let verifySecond = try service.cachedCoreferenceResolution(articleId: article.id, focusIndex: 7, wordIndex: 12)
        XCTAssertEqual(verifyFirst?.targetText, "a race condition")
        XCTAssertEqual(verifySecond?.targetText, "the release")

        // 5. Clause-level coreference ("which" in sentence 8)
        let whichRes = try await service.resolveCoreferenceWithAI(articleId: article.id, focusIndex: 8, wordIndex: 4)
        XCTAssertEqual(whichRes.resolution?.kind, .clause)
        XCTAssertEqual(whichRes.resolution?.targetText, "Automated alerts stayed muted")

        // 6. Offline degradation when no AI model configured
        let offlineService = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: nil,
            apiKeyStore: InMemoryAPIKeyStore()
        )
        let offlineArticle = try offlineService.importArticle(title: "Offline", rawBody: "The system failed and it restarted.")
        do {
            _ = try await offlineService.resolveCoreferenceWithAI(articleId: offlineArticle.id, focusIndex: 1, wordIndex: 4)
            XCTFail("Expected noAvailableModel")
        } catch let error as AIError {
            guard case .noAvailableModel = error else {
                return XCTFail("Expected noAvailableModel, got \(error)")
            }
        }
    }

    // MARK: - #69 Phrase Collection as Active Vocab, FSRS Daily Quiz & Vocab Form Filter

    func testPhraseCollectionAsActiveVocabFSRSDueAndVocabFormFilterCombination() throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary()
        )

        let article = try service.importArticle(
            title: "Resilient Migrations",
            rawBody: "In light of tight deadlines, junior engineers often take his generous mentorship for granted while building resilient Machine Learning systems.",
            now: now
        )

        // 1. Collect continuous phrase, discontinuous phrase, single word, and proper noun
        let contPhrase = try service.collectActiveWord(
            lemma: "in light of",
            displayForm: "in light of",
            origin: .article(articleId: article.id, focusIndex: 1),
            now: now
        )
        let discPhrase = try service.setFamiliarity(
            lemma: "take ... for granted",
            familiarity: .learning,
            displayForm: "take ... for granted",
            origin: .article(articleId: article.id, focusIndex: 1),
            now: now
        )
        let singleWord = try service.setFamiliarity(
            lemma: "resilient",
            familiarity: .learning,
            displayForm: "resilient",
            origin: .article(articleId: article.id, focusIndex: 1),
            now: now
        )
        let proper = try service.markAsProperNoun(
            lemma: "machine learning",
            displayForm: "Machine Learning",
            note: "機器學習",
            origin: .article(articleId: article.id, focusIndex: 1),
            now: now
        )

        XCTAssertEqual(contPhrase.entryKind, .active)
        XCTAssertEqual(contPhrase.entryForm, .phrase)
        XCTAssertEqual(discPhrase.entryKind, .active)
        XCTAssertEqual(discPhrase.entryForm, .phrase)
        XCTAssertEqual(discPhrase.familiarity, .learning)
        XCTAssertEqual(singleWord.entryForm, .word)
        XCTAssertEqual(proper.entryForm, .word)

        // Attach tag to discontinuous phrase and single word
        _ = try service.addTag("工程遷移", toLemma: discPhrase.lemma, now: now)
        _ = try service.addTag("工程遷移", toLemma: singleWord.lemma, now: now)

        // 2. Both collected phrases enter FSRS daily quiz queue alongside active words
        let immediateDueCount = try service.dueActiveQuizCount(now: now.addingTimeInterval(3600))
        XCTAssertEqual(immediateDueCount, 1, "Unknown phrase 'in light of' should be due immediately")
        let dueCountAt5Days = try service.dueActiveQuizCount(now: now.addingTimeInterval(86_400 * 5))
        XCTAssertEqual(dueCountAt5Days, 3, "Both phrases + active word should be due within 5 days (excluding proper noun)")
        let round = try service.buildQuizRound(now: now.addingTimeInterval(86_400 * 5))
        let roundLemmas = Set(round.map(\.lemma))
        XCTAssertTrue(roundLemmas.contains("in light of"))
        XCTAssertTrue(roundLemmas.contains("take ... for granted"))
        XCTAssertTrue(roundLemmas.contains("resilient"))
        XCTAssertFalse(roundLemmas.contains("machine learning"), "Proper nouns never enter flashcard quiz")

        // 3. Vocab form filter (all / word / phrase) intersects cleanly with familiarity, tag, origin, article & search
        let phraseOnly = try service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(formFilter: .phrase),
            now: now
        )
        XCTAssertEqual(Set(phraseOnly.items.map(\.lemma)), Set(["in light of", "take ... for granted"]))
        XCTAssertTrue(VocabListCriteria(formFilter: .phrase).isSecondaryFilterActive)

        let wordOnly = try service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(formFilter: .word),
            now: now
        )
        XCTAssertTrue(wordOnly.items.contains(where: { $0.lemma == "resilient" }))
        XCTAssertFalse(wordOnly.items.contains(where: { $0.lemma == "in light of" }))
        XCTAssertFalse(wordOnly.items.contains(where: { $0.lemma == "take ... for granted" }))

        let phraseLearningTaggedArticle = try service.queryVocab(
            filter: .learning,
            criteria: VocabListCriteria(
                searchQuery: "granted",
                originFilter: .article,
                articleFilter: .article(id: article.id),
                tagFilter: .tag(name: "工程遷移"),
                formFilter: .phrase
            ),
            now: now
        )
        XCTAssertEqual(phraseLearningTaggedArticle.items.map(\.lemma), ["take ... for granted"])

        // 4. Discontinuous phrase finds its source sentence in VocabDetail
        let detail = try service.vocabDetail(lemma: "take ... for granted", isProperNoun: false)
        XCTAssertEqual(detail.sourceSentences.count, 1)
        XCTAssertTrue(detail.sourceSentences[0].sentenceText.contains("take his generous mentorship for granted"))
    }

    func testPhraseScanUsesFixedFiveSentenceChunkAcross429FallbackToSmallerContextModel() async throws {
        let transport = MockAIHTTPTransport { req, callIndex in
            let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if callIndex == 0 {
                // Fixed 5-sentence chunk (ADR-0017): even 128K model only scans 0..4, never sentence 5 or sentence 8
                XCTAssertTrue(body.contains("Sentence four detail."))
                XCTAssertFalse(body.contains("Sentence five detail."), "Fixed 5-sentence chunk must stop at focusIndex 4")
                XCTAssertFalse(body.contains("Sentence eight detail."))
                return AIHTTPResponse(statusCode: 429, data: Data(#"{"error":{"message":"RATE_LIMIT"}}"#.utf8))
            }
            // Fallback model (2048 inputTokenLimit) also scans fixed 5-sentence chunk 0..4
            XCTAssertTrue(body.contains("Sentence four detail."))
            XCTAssertFalse(body.contains("Sentence five detail."))
            XCTAssertFalse(body.contains("Sentence eight detail."))
            let payload = #"{"phrases":[{"focus_index":1,"text":"In light of","lemma":"in light of"}]}"#
            let escaped = String(data: try JSONEncoder().encode(payload), encoding: .utf8)!
            return AIHTTPResponse(
                statusCode: 200,
                data: Data(#"{"choices":[{"message":{"content":\#(escaped)}}]}"#.utf8)
            )
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok", .openai: "sk-ok"])
        let service = ReadingService(userDB: try UserDatabase(path: ":memory:"), aiTransport: transport, apiKeyStore: keyStore)
        try service.saveAISettingsConfig(AISettingsConfig(queue: [
            AIModelConfig(provider: .google, modelId: "gemini-2.5-flash", inputTokenLimit: 128_000),
            AIModelConfig(provider: .openai, modelId: "small-local-model", inputTokenLimit: 2_048)
        ]))

        let body = [
            "In light of deadlines, teams planned carefully.",
            "Sentence two detail.", "Sentence three detail.", "Sentence four detail.",
            "Sentence five detail.", "Sentence six detail.", "Sentence seven detail.",
            "Sentence eight detail."
        ].joined(separator: " ")
        let article = try service.importArticle(title: "Scaling", rawBody: body)

        let outcome = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertEqual(outcome.phrases.map(\.lemma), ["in light of"])
        XCTAssertEqual(transport.requests.count, 2)
    }
}
