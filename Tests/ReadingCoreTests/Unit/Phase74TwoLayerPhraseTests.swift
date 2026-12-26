import Foundation
import XCTest
@testable import ReadingCore

/// Phase 7-4.3 (#176): Two-layer phrase detection engine, 0ms Layer 1 offline/saved matching,
/// fixed 5-sentence Layer 2 background AI audit with programmatic alignment, permanent saved-phrase
/// protection, and cache version bump `"3-2"` -> `"7-4"`.
final class Phase74TwoLayerPhraseTests: XCTestCase {

    // MARK: - Helpers

    private func makePhraseTestReferenceDictionary() throws -> ReferenceDictionary {
        let db = try SQLiteDatabase(path: ":memory:", readOnly: false)
        try db.execute(
            """
            CREATE TABLE entries (
                lemma TEXT PRIMARY KEY,
                ipa TEXT NOT NULL DEFAULT '',
                primary_pos TEXT NOT NULL,
                zh_brief TEXT NOT NULL,
                definitions_json TEXT NOT NULL,
                examples_json TEXT NOT NULL,
                inflections_json TEXT NOT NULL,
                word_freq REAL NOT NULL DEFAULT 0.0
            );
            CREATE TABLE inflections (
                form TEXT NOT NULL,
                lemma TEXT NOT NULL,
                form_label TEXT NOT NULL,
                PRIMARY KEY (form, lemma)
            );
            CREATE TABLE relations (
                source_lemma TEXT NOT NULL,
                target_lemma TEXT NOT NULL,
                relation_type TEXT NOT NULL,
                rank INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (source_lemma, target_lemma, relation_type)
            );
            CREATE TABLE metadata (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );
            """
        )

        let entries: [(lemma: String, pos: String, zh: String)] = [
            // Single words
            ("take", "動", "拿；接受"),
            ("give", "動", "給"),
            ("get", "動", "得到"),
            ("keep", "動", "保持"),
            // Genuine multi-word phrases (2-word content & >=3-word idioms)
            ("take in", "片", "吸收；理解"),
            ("give up", "片", "放棄"),
            ("get over", "片", "克服"),
            ("keep up with", "片", "跟上"),
            ("and so on", "片", "等等"),
            ("in light of", "片", "鑑於"),
            // Noisy 2-word function-word bigrams (MUST be filtered out)
            ("to the", "片", "雜訊"),
            ("of a", "片", "雜訊"),
            ("on the", "片", "雜訊"),
            ("in it", "片", "雜訊"),
            ("for you", "片", "雜訊"),
            ("of his", "片", "雜訊"),
            ("at that", "片", "雜訊"),
            ("be to", "片", "雜訊"),
            ("in with", "片", "雜訊"),
            ("and that", "片", "雜訊"),
            // Placeholder dictionary lemmas (MUST be filtered out)
            ("keep one's word", "片", "守信"),
            ("on someone's side", "片", "站在某人這邊"),
            ("let someone down", "片", "讓某人失望"),
            ("take something for granted", "片", "視為理所當然"),
            ("tell somebody off", "片", "責罵某人"),
            ("by oneself", "片", "獨自")
        ]

        for entry in entries {
            let defs = #"[{"pos":"\#(entry.pos)","zh":"\#(entry.zh)","en":"\#(entry.lemma)"}]"#
            try db.execute(
                "INSERT INTO entries VALUES (?, '', ?, ?, ?, '[]', '[]', 5.0);",
                bindings: [.text(entry.lemma), .text(entry.pos), .text(entry.zh), .text(defs)]
            )
        }

        let inflections: [(String, String, String)] = [
            ("took", "take", "過去式"),
            ("taken", "take", "過去分詞"),
            ("taking", "take", "現在分詞"),
            ("takes", "take", "第三人稱"),
            ("gave", "give", "過去式"),
            ("given", "give", "過去分詞"),
            ("giving", "give", "現在分詞"),
            ("got", "get", "過去式"),
            ("kept", "keep", "過去式")
        ]
        for (form, lemma, label) in inflections {
            try db.execute(
                "INSERT INTO inflections VALUES (?, ?, ?);",
                bindings: [.text(form), .text(lemma), .text(label)]
            )
        }

        return ReferenceDictionary(database: db)
    }

    private static func geminiResponse(_ payload: String) throws -> AIHTTPResponse {
        let escaped = String(data: try JSONEncoder().encode(payload), encoding: .utf8)!
        return AIHTTPResponse(
            statusCode: 200,
            data: Data(#"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}],"usageMetadata":{"totalTokenCount":96}}"#.utf8)
        )
    }

    // MARK: - 1. Cache Version 7-4 Bumps Over Legacy 3-2

    func testCacheVersion74BumpsOverLegacy32AndReScansThenHitsCache() async throws {
        XCTAssertEqual(AICacheVersion.phraseTarget, "7-4")
        XCTAssertFalse(AICacheVersion.isUpToDate("3-2", target: AICacheVersion.phraseTarget))
        XCTAssertTrue(AICacheVersion.isUpToDate("7-4", target: AICacheVersion.phraseTarget))

        let transport = MockAIHTTPTransport { _, _ in
            let payload = #"{"phrases":[{"focus_index":1,"text":"in light of","lemma":"in light of"}]}"#
            return try Self.geminiResponse(payload)
        }

        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-test"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            queue: [AIModelConfig(provider: .google, modelId: "gemini-2.5-flash", inputTokenLimit: 32_768)],
            phraseDetectionEnabled: true
        ))

        let article = try service.importArticle(
            title: "Upgrade Test",
            rawBody: "In light of tight deadlines, engineers prepared carefully."
        )

        // Seed legacy "3-2" chunk
        _ = try userDB.upsertPhraseScanChunk(ArticlePhraseScanChunk(
            articleId: article.id,
            chunkStartIndex: 0,
            chunkEndIndex: 1,
            phrases: [
                DetectedPhrase(
                    focusIndex: 1,
                    lemma: "legacy stale phrase",
                    wordPositions: [0, 1],
                    provider: "google",
                    modelId: "old-model"
                )
            ],
            provider: "google",
            modelId: "old-model",
            cacheVersion: "3-2"
        ))

        // Legacy "3-2" must NOT count as up-to-date or masquerade as "7-4" cachedPhrases
        XCTAssertFalse(try service.hasUpToDatePhraseCache(articleId: article.id, focusIndex: 1))
        XCTAssertTrue(try service.cachedPhrases(articleId: article.id, focusIndex: 1).isEmpty)

        // Background scan re-scans legacy "3-2" chunk and persists "7-4"
        let first = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertFalse(first.fromCache)
        XCTAssertEqual(first.phrases.map(\.lemma), ["in light of"])
        XCTAssertEqual(first.phrases.first?.wordPositions, [0, 1, 2])
        XCTAssertEqual(transport.requests.count, 1)

        XCTAssertTrue(try service.hasUpToDatePhraseCache(articleId: article.id, focusIndex: 1))
        XCTAssertEqual(try userDB.fetchPhraseScanChunk(articleId: article.id, coveringFocusIndex: 1)?.cacheVersion, "7-4")
        XCTAssertEqual(try service.cachedPhrases(articleId: article.id, focusIndex: 1).map(\.lemma), ["in light of"])

        // Subsequent scan hits "7-4" cache with 0 extra AI requests
        let second = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertTrue(second.fromCache)
        XCTAssertEqual(second.phrases.map(\.lemma), ["in light of"])
        XCTAssertEqual(transport.requests.count, 1)

        // Tap hits "7-4" authoritative cache at 0ms
        let tokens = service.tokenize(unit: article.focusUnits[1])
        let lightTok = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "light" }))
        let tap = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: tokens, tappedTokenId: lightTok.id)
        XCTAssertEqual(tap.primaryMode, .phrase)
        XCTAssertEqual(tap.matchedPhrase?.lemma, "in light of")
        XCTAssertEqual(transport.requests.count, 1)
    }

    // MARK: - 2. Layer 1 0ms Offline Dictionary Matching & Noise Filtering

    func testLayer1OfflineDictionaryMatchingFiltersNoiseAndWorksOfflineOrWhenAIDisabled() throws {
        let refDict = try makePhraseTestReferenceDictionary()
        let candidates = refDict.candidatePhraseSet()

        // Genuine content-word phrases and >=3-word idioms are kept
        for expected in ["take in", "give up", "get over", "keep up with", "and so on", "in light of"] {
            XCTAssertTrue(candidates.contains(expected), "Expected genuine phrase '\(expected)' in candidatePhraseSet")
        }
        // Pure 2-word function-word bigrams are excluded
        for noisy in ["to the", "of a", "on the", "in it", "for you", "of his", "at that", "be to", "in with", "and that"] {
            XCTAssertFalse(candidates.contains(noisy), "Noisy function bigram '\(noisy)' must be filtered out")
        }
        // Placeholder dictionary lemmas are excluded
        for placeholder in [
            "keep one's word", "on someone's side", "let someone down",
            "take something for granted", "tell somebody off", "by oneself"
        ] {
            XCTAssertFalse(candidates.contains(placeholder), "Placeholder lemma '\(placeholder)' must be filtered out")
        }
        XCTAssertEqual(refDict.maxPhraseWordCount, 3)

        // trimCaches clears and allows clean reload
        refDict.trimCaches()
        XCTAssertEqual(refDict.candidatePhraseSet(), candidates)

        // Offline service (no AI transport, no keys) AND phrase detection toggle OFF
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: refDict,
            aiTransport: nil,
            apiKeyStore: InMemoryAPIKeyStore()
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            queue: [AIModelConfig(provider: .google, modelId: "gemini-2.5-flash")],
            phraseDetectionEnabled: false
        ))

        let article = try service.importArticle(
            title: "Offline Layer 1",
            rawBody: """
            She can take in different views quickly. Yesterday she took in fresh ideas and never gave up on them. Walk to the park of a friend on the hill.
            """
        )

        // 1. Exact continuous phrase "take in" -> merged selection, singleWordSpan preserved
        let u1Tokens = service.tokenize(unit: article.focusUnits[1])
        let takeTok = try XCTUnwrap(u1Tokens.first(where: { $0.normalizedWord == "take" }))
        let tapTake = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: u1Tokens, tappedTokenId: takeTok.id)
        XCTAssertEqual(tapTake.primaryMode, .phrase)
        XCTAssertEqual(tapTake.matchedPhrase?.lemma, "take in")
        XCTAssertEqual(tapTake.matchedPhrase?.wordPositions, [2, 3])
        XCTAssertEqual(tapTake.matchedPhrase?.isOfflineOrSaved, true)
        XCTAssertEqual(tapTake.matchedPhrase?.provider, "offline")
        XCTAssertEqual(tapTake.matchedPhrase?.modelId, "layer1-dict")
        XCTAssertEqual(tapTake.selectedSpan.wordTokenIds.count, 2)
        XCTAssertEqual(tapTake.singleWordSpan.surfaceText, "take")
        XCTAssertEqual(tapTake.singleWordSpan.wordTokenIds, [takeTok.id])

        // 2. Inflected forms "took in" & "gave up" match at 0ms
        let u2Tokens = service.tokenize(unit: article.focusUnits[2])
        let tookTok = try XCTUnwrap(u2Tokens.first(where: { $0.normalizedWord == "took" }))
        let tapTook = try service.resolveReadingTap(articleId: article.id, focusIndex: 2, tokens: u2Tokens, tappedTokenId: tookTok.id)
        XCTAssertEqual(tapTook.primaryMode, .phrase)
        XCTAssertEqual(tapTook.matchedPhrase?.lemma, "take in")
        XCTAssertEqual(tapTook.matchedPhrase?.wordPositions, [2, 3])
        XCTAssertEqual(tapTook.singleWordSpan.surfaceText, "took")

        let gaveTok = try XCTUnwrap(u2Tokens.first(where: { $0.normalizedWord == "gave" }))
        let tapGave = try service.resolveReadingTap(articleId: article.id, focusIndex: 2, tokens: u2Tokens, tappedTokenId: gaveTok.id)
        XCTAssertEqual(tapGave.primaryMode, .phrase)
        XCTAssertEqual(tapGave.matchedPhrase?.lemma, "give up")
        XCTAssertEqual(tapGave.matchedPhrase?.wordPositions, [8, 9])

        // 3. Noisy 2-word function bigrams ("to the", "of a", "on the") are NOT falsely matched
        let u3Tokens = service.tokenize(unit: article.focusUnits[3])
        for word in ["to", "the", "of", "a", "on"] {
            let tok = try XCTUnwrap(u3Tokens.first(where: { $0.normalizedWord == word }))
            let tap = try service.resolveReadingTap(articleId: article.id, focusIndex: 3, tokens: u3Tokens, tappedTokenId: tok.id)
            XCTAssertEqual(tap.primaryMode, .word, "Function bigram word '\(word)' must not match as phrase")
            XCTAssertNil(tap.matchedPhrase)
        }
    }

    // MARK: - 3. Layer 1 0ms User-Saved Phrases (Continuous & Discontinuous)

    func testLayer1UserSavedPhrasesContinuousAndDiscontinuousMatchAtZeroMs() throws {
        let userDB = try UserDatabase(path: ":memory:")
        let refDict = try makePhraseTestReferenceDictionary()
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: refDict,
            aiTransport: nil,
            apiKeyStore: InMemoryAPIKeyStore()
        )

        // Save continuous phrase, discontinuous phrase, ignored phrase, and proper noun
        _ = try service.collectActiveWord(lemma: "drill down", displayForm: "drill down")
        _ = try service.collectActiveWord(lemma: "take ... for granted", displayForm: "take ... for granted")
        _ = try service.markAsIgnored(lemma: "skip me")
        _ = try service.markAsProperNoun(lemma: "new york", displayForm: "New York", note: "紐約")

        let savedSet = try userDB.fetchSavedPhraseLemmas()
        XCTAssertTrue(savedSet.contains("drill down"))
        XCTAssertTrue(savedSet.contains("take ... for granted"))
        XCTAssertFalse(savedSet.contains("skip me"), "Ignored entries must be excluded from saved phrases")
        XCTAssertFalse(savedSet.contains("new york"), "Proper nouns must be excluded from saved phrases")

        let article = try service.importArticle(
            title: "Saved Phrases",
            rawBody: "Let us drill down into metrics. Engineers took his generous mentorship for granted."
        )

        // Continuous saved phrase not in offline dict matches at 0ms
        let u1Tokens = service.tokenize(unit: article.focusUnits[1])
        let drillTok = try XCTUnwrap(u1Tokens.first(where: { $0.normalizedWord == "drill" }))
        let tapDrill = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: u1Tokens, tappedTokenId: drillTok.id)
        XCTAssertEqual(tapDrill.primaryMode, .phrase)
        XCTAssertEqual(tapDrill.matchedPhrase?.lemma, "drill down")
        XCTAssertEqual(tapDrill.matchedPhrase?.wordPositions, [2, 3])
        XCTAssertEqual(tapDrill.matchedPhrase?.modelId, "layer1-saved")
        XCTAssertEqual(tapDrill.matchedPhrase?.isOfflineOrSaved, true)

        // Discontinuous saved phrase (with inflected "took") matches at 0ms with exact bridgePositions
        let u2Tokens = service.tokenize(unit: article.focusUnits[2])
        let grantedTok = try XCTUnwrap(u2Tokens.first(where: { $0.normalizedWord == "granted" }))
        let tapGranted = try service.resolveReadingTap(articleId: article.id, focusIndex: 2, tokens: u2Tokens, tappedTokenId: grantedTok.id)
        XCTAssertEqual(tapGranted.primaryMode, .phrase)
        XCTAssertEqual(tapGranted.matchedPhrase?.lemma, "take ... for granted")
        XCTAssertEqual(tapGranted.matchedPhrase?.isDiscontinuous, true)
        XCTAssertEqual(tapGranted.matchedPhrase?.wordPositions, [1, 5, 6])
        XCTAssertEqual(tapGranted.matchedPhrase?.bridgePositions, [2, 3, 4])
        XCTAssertEqual(tapGranted.matchedPhrase?.modelId, "layer1-saved")

        // Bridge word does NOT trigger discontinuous phrase
        let bridgeTok = try XCTUnwrap(u2Tokens.first(where: { $0.normalizedWord == "generous" }))
        let tapBridge = try service.resolveReadingTap(articleId: article.id, focusIndex: 2, tokens: u2Tokens, tappedTokenId: bridgeTok.id)
        XCTAssertEqual(tapBridge.primaryMode, .word)

        // Phrase saved AFTER an empty "7-4" AI cache still works immediately at 0ms!
        try service.saveAISettingsConfig(AISettingsConfig(
            queue: [AIModelConfig(provider: .google, modelId: "gemini-2.5-flash")],
            phraseDetectionEnabled: true
        ))
        _ = try userDB.upsertPhraseScanChunk(ArticlePhraseScanChunk(
            articleId: article.id,
            chunkStartIndex: 0,
            chunkEndIndex: 2,
            phrases: [],
            provider: "google",
            modelId: "gemini-2.5-flash",
            cacheVersion: AICacheVersion.phraseTarget
        ))
        let tapAfterEmptyCache = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: u1Tokens, tappedTokenId: drillTok.id)
        XCTAssertEqual(tapAfterEmptyCache.primaryMode, .phrase)
        XCTAssertEqual(tapAfterEmptyCache.matchedPhrase?.lemma, "drill down")
    }

    // MARK: - 4. Layer 2 Fixed 5-Sentence Chunking & Offline Candidates Attached in Prompt

    func testLayer2FixedFiveSentenceChunksAndPromptIncludesOfflineCandidates() async throws {
        XCTAssertEqual(ReadingService.fixedPhraseScanChunkSize, 5)
        XCTAssertEqual(ReadingService.phraseScanChunkSize(for: nil), 5)
        XCTAssertEqual(ReadingService.phraseScanChunkSize(for: 2_048), 5)
        XCTAssertEqual(ReadingService.phraseScanChunkSize(for: 32_768), 5)
        XCTAssertEqual(ReadingService.phraseScanChunkSize(for: 128_000), 5)

        let sentences = [
            "Readers take in different views quickly.",     // focusIndex 1 (chunk 0: 0...4)
            "Second sentence explains context.",            // focusIndex 2
            "Third sentence stays concise.",                // focusIndex 3
            "Fourth sentence finishes chunk zero.",         // focusIndex 4
            "Fifth sentence begins chunk one.",             // focusIndex 5 (chunk 1: 5...9)
            "Sixth sentence checks give up behavior.",      // focusIndex 6
            "Seventh sentence verifies results.",           // focusIndex 7
            "Eighth sentence logs metrics.",                // focusIndex 8
            "Ninth sentence finishes chunk one.",           // focusIndex 9
            "Tenth sentence sits in chunk two."             // focusIndex 10 (chunk 2: 10...10)
        ]

        for tokenLimit in [2_048, 32_768] {
            let transport = MockAIHTTPTransport { req, _ in
                let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                if body.contains("[1]") {
                    return try Self.geminiResponse(#"{"phrases":[{"focus_index":1,"text":"take in","lemma":"take in"}]}"#)
                }
                if body.contains("[6]") {
                    return try Self.geminiResponse(#"{"phrases":[{"focus_index":6,"text":"give up","lemma":"give up"}]}"#)
                }
                return try Self.geminiResponse(#"{"phrases":[]}"#)
            }

            let userDB = try UserDatabase(path: ":memory:")
            let service = ReadingService(
                userDB: userDB,
                referenceDictionary: try makePhraseTestReferenceDictionary(),
                aiTransport: transport,
                apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
            )
            try service.saveAISettingsConfig(AISettingsConfig(
                queue: [AIModelConfig(provider: .google, modelId: "gemini-2.5-flash", inputTokenLimit: tokenLimit)],
                phraseDetectionEnabled: true
            ))
            let article = try service.importArticle(title: "Chunking Test", rawBody: sentences.joined(separator: " "))

            // Chunk 0 (0...4)
            let chunk0 = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 2)
            XCTAssertEqual(chunk0.phrases.map(\.lemma), ["take in"])
            let body0 = try XCTUnwrap(transport.requests.first?.httpBody.flatMap { String(data: $0, encoding: .utf8) })
            XCTAssertTrue(body0.contains("Fourth sentence finishes chunk zero."))
            XCTAssertFalse(body0.contains("Fifth sentence begins chunk one."), "Chunk 0 must stop at focusIndex 4 (limit=\(tokenLimit))")
            XCTAssertTrue(body0.contains("Offline candidates:"), "Prompt must attach Layer 1 offline candidates")
            XCTAssertTrue(body0.contains("take in"), "Prompt must include detected offline candidate 'take in'")
            XCTAssertFalse(body0.contains("Words: 0:"), "Layer 2 prompt must NOT ask LLM to count 0-based indices")

            let dbChunk0 = try XCTUnwrap(try userDB.fetchPhraseScanChunk(articleId: article.id, coveringFocusIndex: 2))
            XCTAssertEqual(dbChunk0.chunkStartIndex, 0)
            XCTAssertEqual(dbChunk0.chunkEndIndex, 4)

            // Chunk 1 (5...9)
            let chunk1 = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 6)
            XCTAssertEqual(chunk1.phrases.map(\.lemma), ["give up"])
            let body1 = try XCTUnwrap(transport.requests[1].httpBody.flatMap { String(data: $0, encoding: .utf8) })
            XCTAssertTrue(body1.contains("Fifth sentence begins chunk one."))
            XCTAssertTrue(body1.contains("Ninth sentence finishes chunk one."))
            XCTAssertFalse(body1.contains("Tenth sentence sits in chunk two."), "Chunk 1 must stop at focusIndex 9")
            XCTAssertTrue(body1.contains("give up"))

            let dbChunk1 = try XCTUnwrap(try userDB.fetchPhraseScanChunk(articleId: article.id, coveringFocusIndex: 6))
            XCTAssertEqual(dbChunk1.chunkStartIndex, 5)
            XCTAssertEqual(dbChunk1.chunkEndIndex, 9)
        }
    }

    // MARK: - 5. Swift Programmatic Span-to-Token-Index Alignment

    func testSwiftProgrammaticAlignmentHandlesContinuousDiscontinuousInflectedDuplicatesAndSkipsHallucinations() async throws {
        let aiJSON = """
        {
          "phrases": [
            {"focus_index": 1, "text": "take in", "lemma": "take in"},
            {"focus_index": 1, "text": "break a leg", "lemma": "break a leg"},
            {"focus_index": 2, "text": "took in", "lemma": "take in"},
            {"focus_index": 2, "text": "give up", "lemma": "give up"},
            {"focus_index": 3, "segments": ["took", "for granted"], "lemma": "take ... for granted"},
            {"focus_index": 4, "text": "take in", "lemma": "take in"},
            {"focus_index": 4, "text": "take in", "lemma": "take in"}
          ]
        }
        """

        let transport = MockAIHTTPTransport { _, _ in
            try Self.geminiResponse(aiJSON)
        }
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try makePhraseTestReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            queue: [AIModelConfig(provider: .google, modelId: "gemini-2.5-flash")],
            phraseDetectionEnabled: true
        ))

        let article = try service.importArticle(
            title: "Alignment Test",
            rawBody: """
            Readers take in fresh perspectives daily. She gave up quickly and took in the air. Junior engineers often took his generous mentorship for granted. They take in ideas and take in feedback.
            """
        )

        let outcome = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)

        // Sentence 1: "take in" aligned, hallucinated "break a leg" skipped
        let s1 = outcome.phrases.filter { $0.focusIndex == 1 }
        XCTAssertEqual(s1.count, 1)
        XCTAssertEqual(s1.first?.lemma, "take in")
        XCTAssertEqual(s1.first?.wordPositions, [1, 2])
        XCTAssertEqual(s1.first?.isDiscontinuous, false)

        // Sentence 2: exact inflected "took in" ([5, 6]) AND base-form lemma-tolerant "give up" -> "gave up" ([1, 2])
        let s2 = outcome.phrases.filter { $0.focusIndex == 2 }
        let s2TakeIn = try XCTUnwrap(s2.first(where: { $0.lemma == "take in" }))
        XCTAssertEqual(s2TakeIn.wordPositions, [5, 6])
        let s2GiveUp = try XCTUnwrap(s2.first(where: { $0.lemma == "give up" }))
        XCTAssertEqual(s2GiveUp.wordPositions, [1, 2])

        // Sentence 3: discontinuous ["took", "for granted"] -> wordPositions [3, 7, 8], bridgePositions [4, 5, 6]
        let s3 = outcome.phrases.filter { $0.focusIndex == 3 }
        XCTAssertEqual(s3.count, 1)
        XCTAssertEqual(s3.first?.lemma, "take ... for granted")
        XCTAssertEqual(s3.first?.isDiscontinuous, true)
        XCTAssertEqual(s3.first?.wordPositions, [3, 7, 8])
        XCTAssertEqual(s3.first?.bridgePositions, [4, 5, 6])

        // Sentence 4: duplicate "take in" occurrences both align to [1, 2] and [5, 6]
        let s4 = outcome.phrases.filter { $0.focusIndex == 4 }.sorted { ($0.wordPositions.first ?? 0) < ($1.wordPositions.first ?? 0) }
        XCTAssertEqual(s4.map(\.wordPositions), [[1, 2], [5, 6]])

        // Public alignment API can be used directly (e.g. for fallbackPhrase in #177/#178)
        let s3Tokens = service.tokenize(unit: article.focusUnits[3])
        XCTAssertEqual(
            service.alignPhraseTextToWordPositions(text: nil, segments: ["took", "for granted"], lemma: "take ... for granted", in: s3Tokens),
            [3, 7, 8]
        )
        XCTAssertNil(
            service.alignPhraseTextToWordPositions(text: "not in sentence", segments: nil, lemma: "not in sentence", in: s3Tokens)
        )

        // Discontinuous bridge exceeding 10 intervening words must be rejected
        let longGapTokens = WordTokenizer.tokenize(
            "They take one two three four five six seven eight nine ten eleven for granted."
        )
        XCTAssertNil(
            service.alignPhraseTextToWordPositions(
                text: nil,
                segments: ["take", "for granted"],
                lemma: "take ... for granted",
                in: longGapTokens
            ),
            "Bridge with 11 intervening words exceeds the 10-word limit"
        )
    }

    func testLayer1PrefersSavedOverOfflineDictOnSameWordPositions() throws {
        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: try makePhraseTestReferenceDictionary(),
            aiTransport: nil,
            apiKeyStore: InMemoryAPIKeyStore()
        )
        // "take in" exists in BOTH offline reference dictionary AND user saved vocab
        _ = try service.collectActiveWord(lemma: "take in", displayForm: "take in")

        let tokens = WordTokenizer.tokenize("Readers take in ideas quickly.")
        let (all, saved) = try service.detectLayer1Phrases(focusIndex: 1, tokens: tokens)
        let takeInMatches = all.filter { $0.wordPositions == [1, 2] }
        XCTAssertEqual(takeInMatches.count, 1, "Must not duplicate dict and saved match at identical wordPositions")
        XCTAssertEqual(takeInMatches.first?.modelId, DetectedPhrase.layer1SavedModelId)
        XCTAssertEqual(saved.map(\.lemma), ["take in"])
    }

    // MARK: - 6. Permanent Protection of User-Saved Phrases Against AI Omission

    func testLayer2PermanentlyProtectsUserSavedPhrasesWhenAIAuditOmitsThem() async throws {
        // AI audit returns empty array -> discards non-saved dict candidate "give up",
        // but MUST NOT delete user-saved continuous ("carry out") or discontinuous ("take ... for granted") phrases!
        let transport = MockAIHTTPTransport { _, _ in
            try Self.geminiResponse(#"{"phrases":[]}"#)
        }

        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: try makePhraseTestReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            queue: [AIModelConfig(provider: .google, modelId: "gemini-2.5-flash")],
            phraseDetectionEnabled: true
        ))

        _ = try service.collectActiveWord(lemma: "carry out", displayForm: "carry out")
        _ = try service.collectActiveWord(lemma: "take ... for granted", displayForm: "take ... for granted")

        let article = try service.importArticle(
            title: "Saved Protection",
            rawBody: "Teams carry out reviews, take his help for granted, and never give up."
        )

        let outcome = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        let persisted = try service.cachedPhrases(articleId: article.id, focusIndex: 1)
        let persistedLemmas = Set(persisted.map(\.lemma))

        XCTAssertEqual(Set(outcome.phrases.map(\.lemma)), persistedLemmas)
        XCTAssertTrue(persistedLemmas.contains("carry out"), "User-saved continuous phrase must survive empty AI audit")
        XCTAssertTrue(persistedLemmas.contains("take ... for granted"), "User-saved discontinuous phrase must survive empty AI audit")
        XCTAssertFalse(persistedLemmas.contains("give up"), "Non-saved offline dict phrase discarded by AI audit must not be persisted")

        let tokens = service.tokenize(unit: article.focusUnits[1])

        // Discarded dict candidate ("give up") now taps as .word under authoritative "7-4" cache
        let giveTok = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "give" }))
        let giveTap = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: tokens, tappedTokenId: giveTok.id)
        XCTAssertEqual(giveTap.primaryMode, .word)
        XCTAssertNil(giveTap.matchedPhrase)

        // Protected user-saved phrases still resolve as .phrase
        let carryTok = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "carry" }))
        let carryTap = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: tokens, tappedTokenId: carryTok.id)
        XCTAssertEqual(carryTap.primaryMode, .phrase)
        XCTAssertEqual(carryTap.matchedPhrase?.lemma, "carry out")

        let grantedTok = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "granted" }))
        let grantedTap = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: tokens, tappedTokenId: grantedTok.id)
        XCTAssertEqual(grantedTap.primaryMode, .phrase)
        XCTAssertEqual(grantedTap.matchedPhrase?.lemma, "take ... for granted")
        XCTAssertEqual(grantedTap.matchedPhrase?.isDiscontinuous, true)

        // Duplicate occurrences of a saved phrase in the same sentence must BOTH survive merge
        let dupBase = [
            DetectedPhrase(focusIndex: 2, lemma: "carry out", displayForm: "carry out", wordPositions: [0, 1], provider: "google", modelId: "gemini-2.5-flash")
        ]
        let dupSaved = [
            DetectedPhrase(focusIndex: 2, lemma: "carry out", displayForm: "carry out", wordPositions: [0, 1], provider: DetectedPhrase.offlineProvider, modelId: DetectedPhrase.layer1SavedModelId),
            DetectedPhrase(focusIndex: 2, lemma: "carry out", displayForm: "carry out", wordPositions: [5, 6], provider: DetectedPhrase.offlineProvider, modelId: DetectedPhrase.layer1SavedModelId)
        ]
        let mergedDup = ReadingService.mergeSavedProtectedPhrases(dupSaved, into: dupBase)
        XCTAssertEqual(mergedDup.count, 2, "Second occurrence of saved phrase in same sentence must not be dropped")
        XCTAssertEqual(Set(mergedDup.map(\.wordPositions)), Set([[0, 1], [5, 6]]))
    }
}
