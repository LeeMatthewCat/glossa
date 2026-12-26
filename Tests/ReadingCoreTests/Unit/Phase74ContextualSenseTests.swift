import Foundation
import XCTest
@testable import ReadingCore

/// Phase 7-4.1 (#175): Contextual word lookup 3-state structured matching,
/// backward-compatible SQLite v10 persistence, single-word fallback phrase hint,
/// and text-model circular polling retry (`1 -> 2 -> 3 -> ... -> 1`).
final class Phase74ContextualSenseTests: XCTestCase {

    // MARK: - Helper

    private final class AtomicCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0

        func increment() -> Int {
            lock.withLock {
                value += 1
                return value
            }
        }
    }

    private static func geminiOK(_ text: String, tokens: Int = 35) -> AIHTTPResponse {
        let payload: [String: Any] = [
            "candidates": [
                ["content": ["parts": [["text": text]]]]
            ],
            "usageMetadata": ["totalTokenCount": tokens]
        ]
        let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data()
        return AIHTTPResponse(statusCode: 200, data: data)
    }

    private static func openAIOK(_ text: String, tokens: Int = 35) -> AIHTTPResponse {
        let payload: [String: Any] = [
            "choices": [
                ["message": ["content": text]]
            ],
            "usage": ["total_tokens": tokens]
        ]
        let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data()
        return AIHTTPResponse(statusCode: 200, data: data)
    }

    private func extractPromptText(from request: URLRequest) -> String {
        guard let body = request.httpBody else { return "" }
        return String(data: body, encoding: .utf8) ?? ""
    }

    // MARK: - 1. Exact Match & Numbered Offline Definitions Prompt

    func testPromptIncludesExactZeroBasedChineseDefinitionsAndParsesExactMatch() async throws {
        let transport = MockAIHTTPTransport { _, _ in
            Self.geminiOK(#"{"match_type":"exact_match","matched_index":2}"#)
        }
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(textModels: [
            AIModelConfig(provider: .google, modelId: "gemma-4-31b-it")
        ]))
        let article = try service.importArticle(
            title: "Team Structure",
            rawBody: "Engineers quickly form a small working group to review the proposal."
        )

        // Index 1 intentionally has empty zh to verify exact 0-based indices [0] and [2] are preserved.
        let definitions = [
            DictionaryDefinition(pos: "名", zh: "表格；表單", en: "form document"),
            DictionaryDefinition(pos: "名", zh: "   ", en: "placeholder without zh"),
            DictionaryDefinition(pos: "v.", zh: "形成；建立；構成", en: "to form")
        ]

        let outcome = try await service.lookupContextualWordSenseWithAI(
            articleId: article.id,
            focusIndex: 1,
            surfaceForm: "form",
            lemma: "form",
            dictionaryDefinitions: definitions
        )

        XCTAssertEqual(outcome.sense.matchKind, .exactMatch)
        XCTAssertEqual(outcome.sense.matchedDefinitionIndex, 2)
        XCTAssertEqual(outcome.sense.pos, "動")
        XCTAssertEqual(outcome.sense.senseZh, "形成；建立；構成")
        XCTAssertNil(outcome.sense.fallbackPhrase)

        // Verify prompt carries numbered definitions using exact 0-based indices and maxOutputTokens == 1024
        XCTAssertEqual(transport.requests.count, 1)
        let body = extractPromptText(from: transport.requests[0])
        XCTAssertTrue(body.contains("[0] 名：表格；表單"), "Prompt must include [0] Chinese definition")
        XCTAssertFalse(body.contains("[1]"), "Prompt must omit definitions with empty Chinese gloss")
        XCTAssertTrue(body.contains("[2] 動：形成；建立；構成"), "Prompt must preserve exact 0-based index [2]")
        let jsonBody = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(transport.requests[0].httpBody)) as? [String: Any])
        let genCfg = try XCTUnwrap(jsonBody["generationConfig"] as? [String: Any])
        XCTAssertEqual(genCfg["maxOutputTokens"] as? Int, 1024)
    }

    func testLookupResolvesMergedOfflineAndFallbackDefinitionsWhenNilPassed() async throws {
        let transport = MockAIHTTPTransport { _, _ in
            Self.geminiOK(#"{"match_type":"exactMatch","matched_index":1}"#)
        }
        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(textModels: [
            AIModelConfig(provider: .google, modelId: "gemma-4-31b-it")
        ]))
        // `critical` in sample fixture has [0] 形: 關鍵的, [1] 名: "" (missing zh).
        // Seed fallback dictionary cache so merged entry fills [1] 名: 臨界值.
        _ = try service.saveFallbackLookup(
            lemma: "critical",
            displayForm: "critical",
            primaryPos: "形",
            zhBrief: "關鍵的",
            definitions: [
                DictionaryDefinition(pos: "名", zh: "臨界值", en: "critical value")
            ],
            examples: [],
            source: .aiBackfill
        )

        let article = try service.importArticle(
            title: "Physics Note",
            rawBody: "The temperature reached the critical during the experiment."
        )
        let outcome = try await service.lookupContextualWordSenseWithAI(
            articleId: article.id,
            focusIndex: 1,
            surfaceForm: "critical",
            lemma: "critical"
        )

        let body = extractPromptText(from: transport.requests[0])
        XCTAssertTrue(body.contains("[0] 形：關鍵的"))
        XCTAssertTrue(body.contains("[1] 名：臨界值"))
        XCTAssertEqual(outcome.sense.matchKind, .exactMatch)
        XCTAssertEqual(outcome.sense.matchedDefinitionIndex, 1)
        XCTAssertEqual(outcome.sense.pos, "名")
        XCTAssertEqual(outcome.sense.senseZh, "臨界值")
    }

    // MARK: - 2. Partial Nuance & Downgrade to Exact Match

    func testPartialNuanceConvertsTaiwanTraditionalAndDowngradesEmptyOrIdenticalToExactMatch() {
        let definitions = [
            DictionaryDefinition(pos: "名", zh: "表格；表單", en: "form"),
            DictionaryDefinition(pos: "動", zh: "形成；建立", en: "to form")
        ]

        // Normal partial_nuance with Simplified Chinese -> Taiwan Traditional
        let partial = ReadingService.parseContextualWordSense(
            #"{"match_type":"partial_nuance","matched_index":0,"sense":"软件在线申请表单"}"#,
            definitions: definitions,
            allowFallbackPhrase: false
        )
        XCTAssertEqual(partial.matchKind, .partialNuance)
        XCTAssertEqual(partial.matchedDefinitionIndex, 0)
        XCTAssertEqual(partial.pos, "名")
        XCTAssertTrue(partial.senseZh.contains("軟體"), "Should convert Simplified Chinese to Taiwan Traditional, got \(partial.senseZh)")
        XCTAssertTrue(partial.senseZh.contains("表單"))

        // Alternate match_type + key name (`partial` + `nuance_zh`)
        let altPartial = ReadingService.parseContextualWordSense(
            #"{"match_type":"partial","matched_index":1,"nuance_zh":"組成專案團隊"}"#,
            definitions: definitions
        )
        XCTAssertEqual(altPartial.matchKind, .partialNuance)
        XCTAssertEqual(altPartial.matchedDefinitionIndex, 1)
        XCTAssertEqual(altPartial.pos, "動")
        XCTAssertEqual(altPartial.senseZh, "組成專案團隊")

        // Empty nuance -> downgrades cleanly to .exactMatch
        let emptyNuance = ReadingService.parseContextualWordSense(
            #"{"match_type":"partial_nuance","matched_index":1,"sense":"   "}"#,
            definitions: definitions
        )
        XCTAssertEqual(emptyNuance.matchKind, .exactMatch)
        XCTAssertEqual(emptyNuance.matchedDefinitionIndex, 1)
        XCTAssertEqual(emptyNuance.pos, "動")
        XCTAssertEqual(emptyNuance.senseZh, "形成；建立")

        // Nuance identical to offline definition -> downgrades cleanly to .exactMatch
        let identicalNuance = ReadingService.parseContextualWordSense(
            #"{"match_type":"partialNuance","matched_index":0,"sense":"表格；表單"}"#,
            definitions: definitions
        )
        XCTAssertEqual(identicalNuance.matchKind, .exactMatch)
        XCTAssertEqual(identicalNuance.matchedDefinitionIndex, 0)
        XCTAssertEqual(identicalNuance.pos, "名")
        XCTAssertEqual(identicalNuance.senseZh, "表格；表單")
    }

    // MARK: - 3. New Sense & Legacy JSON Compatibility

    func testNewSenseAndLegacyJSONWithoutMatchTypeNormalizePOSAndSense() {
        let definitions = [
            DictionaryDefinition(pos: "名", zh: "表格；表單", en: "form")
        ]

        let explicitNew = ReadingService.parseContextualWordSense(
            #"{"match_type":"new_sense","pos":"verb","sense":"拟订架构方案"}"#,
            definitions: definitions
        )
        XCTAssertEqual(explicitNew.matchKind, .newSense)
        XCTAssertNil(explicitNew.matchedDefinitionIndex)
        XCTAssertEqual(explicitNew.pos, "動")
        XCTAssertEqual(explicitNew.senseZh, "擬訂架構方案")

        // Legacy payload omitting `match_type`
        let legacy = ReadingService.parseContextualWordSense(
            #"{"pos":"adj.","sense":"狀態良好的"}"#,
            definitions: definitions
        )
        XCTAssertEqual(legacy.matchKind, .newSense)
        XCTAssertNil(legacy.matchedDefinitionIndex)
        XCTAssertEqual(legacy.pos, "形")
        XCTAssertEqual(legacy.senseZh, "狀態良好的")
    }

    // MARK: - 4. Single-Word Fallback Phrase Hint & Phrase-Mode Suppression

    func testFallbackPhraseParsedOnlyInSingleWordModeAndRejectsInvalidOrSingleWordHints() async throws {
        let definitions = [
            DictionaryDefinition(pos: "動", zh: "拿；取", en: "take")
        ]

        // 4a. Single-word mode accepts continuous & discontinuous fallback_phrase (object and string)
        let continuous = ReadingService.parseContextualWordSense(
            #"{"match_type":"new_sense","pos":"動","sense":"吸收理解","fallback_phrase":{"display":"  took in  ","lemma":"Take In"}}"#,
            definitions: definitions,
            allowFallbackPhrase: true
        )
        XCTAssertEqual(continuous.fallbackPhrase, ContextualFallbackPhrase(displayForm: "took in", lemma: "take in"))
        XCTAssertEqual(continuous.fallbackPhrase?.displayForm, "took in")
        XCTAssertEqual(continuous.fallbackPhrase?.lemma, "take in")

        let discontinuous = ReadingService.parseContextualWordSense(
            #"{"match_type":"new_sense","pos":"動","sense":"視為理所當然","detected_phrase":{"display":"took it for granted","lemma":"take [something] for granted"}}"#,
            definitions: definitions,
            allowFallbackPhrase: true
        )
        XCTAssertEqual(discontinuous.fallbackPhrase?.displayForm, "took it for granted")
        XCTAssertEqual(discontinuous.fallbackPhrase?.lemma, "take ... for granted")

        let stringHint = ReadingService.parseContextualWordSense(
            #"{"match_type":"exact_match","matched_index":0,"phrase_hint":"give up"}"#,
            definitions: definitions,
            allowFallbackPhrase: true
        )
        XCTAssertEqual(stringHint.fallbackPhrase?.displayForm, "give up")
        XCTAssertEqual(stringHint.fallbackPhrase?.lemma, "give up")

        // 4b. Phrase mode suppresses fallback_phrase even if present in JSON
        let suppressed = ReadingService.parseContextualWordSense(
            #"{"match_type":"new_sense","pos":"片","sense":"吸收理解","fallback_phrase":{"display":"took in","lemma":"take in"}}"#,
            definitions: definitions,
            allowFallbackPhrase: false
        )
        XCTAssertNil(suppressed.fallbackPhrase)

        // 4c. Single-word or non-ASCII-letter fallback_phrase is ignored
        let singleWordHint = ReadingService.parseContextualWordSense(
            #"{"match_type":"exact_match","matched_index":0,"fallback_phrase":{"display":"take","lemma":"take"}}"#,
            definitions: definitions,
            allowFallbackPhrase: true
        )
        XCTAssertNil(singleWordHint.fallbackPhrase)

        let numericHint = ReadingService.parseContextualWordSense(
            #"{"match_type":"exact_match","matched_index":0,"fallback_phrase":{"display":"123 456","lemma":"123 456"}}"#,
            definitions: definitions,
            allowFallbackPhrase: true
        )
        XCTAssertNil(numericHint.fallbackPhrase)

        let nonASCIIHint = ReadingService.parseContextualWordSense(
            #"{"match_type":"exact_match","matched_index":0,"fallback_phrase":{"display":"固定 片語","lemma":"固定 片語"}}"#,
            definitions: definitions,
            allowFallbackPhrase: true
        )
        XCTAssertNil(nonASCIIHint.fallbackPhrase)

        // 4d. End-to-end service call: single-word mode enables fallback_phrase in prompt & output,
        // while phrase lookup (`take in` or `isPhraseLookup: true`) omits fallback_phrase from prompt & output.
        let transport = MockAIHTTPTransport { _, _ in
            Self.geminiOK(#"{"match_type":"new_sense","pos":"動","sense":"吸收並理解","fallback_phrase":{"display":"took in","lemma":"take in"}}"#)
        }
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(textModels: [
            AIModelConfig(provider: .google, modelId: "gemma-4-31b-it")
        ]))
        let article = try service.importArticle(
            title: "Comprehension",
            rawBody: "Readers slowly took in the subtle details of the report."
        )

        let singleOutcome = try await service.lookupContextualWordSenseWithAI(
            articleId: article.id,
            focusIndex: 1,
            surfaceForm: "took",
            lemma: "take",
            dictionaryDefinitions: definitions
        )
        XCTAssertTrue(extractPromptText(from: transport.requests[0]).contains("fallback_phrase"))
        XCTAssertEqual(singleOutcome.sense.fallbackPhrase, ContextualFallbackPhrase(displayForm: "took in", lemma: "take in"))

        let phraseOutcome = try await service.lookupContextualWordSenseWithAI(
            articleId: article.id,
            focusIndex: 1,
            surfaceForm: "took in",
            lemma: "take in",
            dictionaryDefinitions: [DictionaryDefinition(pos: "片", zh: "吸收；理解", en: "absorb")]
        )
        XCTAssertFalse(extractPromptText(from: transport.requests[1]).contains("fallback_phrase"))
        XCTAssertNil(phraseOutcome.sense.fallbackPhrase)
    }

    // MARK: - 5. Out-of-Bounds, Missing Fields & Plain-Text Resilient Degradation

    func testMalformedOutOfBoundsAndPlainTextResponsesDegradeSafelyWithoutCrashing() {
        let definitions = [
            DictionaryDefinition(pos: "名", zh: "", en: "empty zh"),
            DictionaryDefinition(pos: "動", zh: "形成；構成", en: "to form")
        ]

        // Out-of-bounds exact_match with no sense -> degrades to .exactMatch on first valid non-empty definition (no duplicate row)
        let oobExact = ReadingService.parseContextualWordSense(
            #"{"match_type":"exact_match","matched_index":99}"#,
            definitions: definitions
        )
        XCTAssertEqual(oobExact.matchKind, .exactMatch)
        XCTAssertEqual(oobExact.matchedDefinitionIndex, 1)
        XCTAssertEqual(oobExact.pos, "動")
        XCTAssertEqual(oobExact.senseZh, "形成；構成")

        // Negative matched_index -> same safe degradation
        let negativeIdx = ReadingService.parseContextualWordSense(
            #"{"match_type":"exact_match","matched_index":-2}"#,
            definitions: definitions
        )
        XCTAssertEqual(negativeIdx.matchKind, .exactMatch)
        XCTAssertEqual(negativeIdx.matchedDefinitionIndex, 1)
        XCTAssertEqual(negativeIdx.pos, "動")
        XCTAssertEqual(negativeIdx.senseZh, "形成；構成")

        // matched_index points to an entry whose Chinese definition is empty -> degrades safely to first valid row
        let emptyZhTarget = ReadingService.parseContextualWordSense(
            #"{"match_type":"exact_match","matched_index":0}"#,
            definitions: definitions
        )
        XCTAssertEqual(emptyZhTarget.matchKind, .exactMatch)
        XCTAssertEqual(emptyZhTarget.matchedDefinitionIndex, 1)
        XCTAssertEqual(emptyZhTarget.pos, "動")
        XCTAssertEqual(emptyZhTarget.senseZh, "形成；構成")

        // Boolean matched_index must NOT be coerced to 1 as an explicit match; falls back cleanly to first valid row
        let boolIdx = ReadingService.parseContextualWordSense(
            #"{"match_type":"exact_match","matched_index":true}"#,
            definitions: definitions
        )
        XCTAssertEqual(boolIdx.matchKind, .exactMatch)
        XCTAssertEqual(boolIdx.matchedDefinitionIndex, 1)

        // Out-of-bounds partial_nuance WITH sense -> degrades to .newSense preserving JSON sense & pos
        let oobPartialWithSense = ReadingService.parseContextualWordSense(
            #"{"match_type":"partial_nuance","matched_index":5,"pos":"形","sense":"具規模的"}"#,
            definitions: definitions
        )
        XCTAssertEqual(oobPartialWithSense.matchKind, .newSense)
        XCTAssertNil(oobPartialWithSense.matchedDefinitionIndex)
        XCTAssertEqual(oobPartialWithSense.pos, "形")
        XCTAssertEqual(oobPartialWithSense.senseZh, "具規模的")

        // Out-of-bounds with no sense and NO definitions -> degrades to raw cleaned text
        let rawMissing = #"{"match_type":"exact_match","matched_index":3}"#
        let noDefsDegrade = ReadingService.parseContextualWordSense(rawMissing, definitions: [])
        XCTAssertEqual(noDefsDegrade.matchKind, .newSense)
        XCTAssertNil(noDefsDegrade.matchedDefinitionIndex)
        XCTAssertEqual(noDefsDegrade.pos, "名")
        XCTAssertEqual(noDefsDegrade.senseZh, rawMissing)

        // Plain non-JSON response -> degrades to .newSense("名", cleanSingleLineAIOutput(raw))
        let plainText = ReadingService.parseContextualWordSense(
            "「組成並建立團隊」",
            definitions: definitions,
            allowFallbackPhrase: true
        )
        XCTAssertEqual(plainText.matchKind, .newSense)
        XCTAssertNil(plainText.matchedDefinitionIndex)
        XCTAssertEqual(plainText.pos, "名")
        XCTAssertEqual(plainText.senseZh, "組成並建立團隊")
        XCTAssertNil(plainText.fallbackPhrase)

        // Markdown fenced JSON parses cleanly
        let fenced = ReadingService.parseContextualWordSense(
            """
            ```json
            {"match_type":"exact_match","matched_index":1}
            ```
            """,
            definitions: definitions
        )
        XCTAssertEqual(fenced.matchKind, .exactMatch)
        XCTAssertEqual(fenced.matchedDefinitionIndex, 1)
        XCTAssertEqual(fenced.pos, "動")
        XCTAssertEqual(fenced.senseZh, "形成；構成")
    }

    // MARK: - 6. SQLite Round-Trip, Legacy v9 -> v10 Migration & Codable Compatibility

    func testSQLiteRoundTripPersistsAllThreeStatesAndFallbackPhraseAndMigratesLegacyV9Database() throws {
        // 6a. Fresh v10 database round-trip for all 3 states + upsert clearing nullable fields
        let db = try UserDatabase(path: ":memory:")
        let t0 = Date(timeIntervalSince1970: 1_765_000_000)

        let exact = ContextualWordSense(
            articleId: "art-1",
            focusIndex: 1,
            lemma: "form",
            pos: "動",
            senseZh: "形成；建立",
            provider: "google",
            modelId: "model-1",
            updatedAt: t0,
            matchKind: .exactMatch,
            matchedDefinitionIndex: 2,
            fallbackPhrase: nil
        )
        _ = try db.upsertContextualWordSense(exact)
        let fetchedExact = try XCTUnwrap(db.fetchContextualWordSense(articleId: "art-1", focusIndex: 1, lemma: "form"))
        XCTAssertEqual(fetchedExact.matchKind, .exactMatch)
        XCTAssertEqual(fetchedExact.matchedDefinitionIndex, 2)
        XCTAssertNil(fetchedExact.fallbackPhrase)

        let partial = ContextualWordSense(
            articleId: "art-1",
            focusIndex: 2,
            lemma: "take",
            pos: "動",
            senseZh: "吸收並領會",
            provider: "google",
            modelId: "model-2",
            updatedAt: t0.addingTimeInterval(10),
            matchKind: .partialNuance,
            matchedDefinitionIndex: 0,
            fallbackPhrase: ContextualFallbackPhrase(displayForm: "took in", lemma: "take in")
        )
        _ = try db.upsertContextualWordSense(partial)
        let fetchedPartial = try XCTUnwrap(db.fetchContextualWordSense(articleId: "art-1", focusIndex: 2, lemma: "take"))
        XCTAssertEqual(fetchedPartial.matchKind, .partialNuance)
        XCTAssertEqual(fetchedPartial.matchedDefinitionIndex, 0)
        XCTAssertEqual(fetchedPartial.fallbackPhrase, ContextualFallbackPhrase(displayForm: "took in", lemma: "take in"))

        // Overwrite same key (art-1, 2, take) with .newSense and verify matched_def_index + fallback_phrase clear cleanly
        let newSense = ContextualWordSense(
            articleId: "art-1",
            focusIndex: 2,
            lemma: "take",
            pos: "名",
            senseZh: "觀點；看法",
            provider: "openai",
            modelId: "model-3",
            updatedAt: t0.addingTimeInterval(20),
            matchKind: .newSense,
            matchedDefinitionIndex: nil,
            fallbackPhrase: nil
        )
        _ = try db.upsertContextualWordSense(newSense)
        let fetchedNew = try XCTUnwrap(db.fetchContextualWordSense(articleId: "art-1", focusIndex: 2, lemma: "take"))
        XCTAssertEqual(fetchedNew.matchKind, .newSense)
        XCTAssertNil(fetchedNew.matchedDefinitionIndex)
        XCTAssertNil(fetchedNew.fallbackPhrase)
        XCTAssertEqual(fetchedNew.modelId, "model-3")

        // 6b. Legacy v9 database migration -> v10 preserves pre-existing rows as .newSense
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("legacy-v9-sense-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbPath = dir.appendingPathComponent("user.sqlite").path

        do {
            let legacySQL = try SQLiteDatabase(path: dbPath, readOnly: false)
            try legacySQL.execute(
                """
                CREATE TABLE contextual_word_senses (
                    id TEXT PRIMARY KEY,
                    article_id TEXT NOT NULL,
                    focus_index INTEGER NOT NULL,
                    lemma TEXT NOT NULL,
                    pos TEXT NOT NULL,
                    sense_zh TEXT NOT NULL,
                    provider TEXT NOT NULL,
                    model_id TEXT NOT NULL,
                    updated_at REAL NOT NULL,
                    deleted_at REAL,
                    lang TEXT NOT NULL DEFAULT 'en',
                    UNIQUE(article_id, focus_index, lemma)
                );
                INSERT INTO contextual_word_senses (
                    id, article_id, focus_index, lemma, pos, sense_zh, provider, model_id, updated_at, deleted_at, lang
                ) VALUES (
                    'legacy-1', 'art-v9', 3, 'run', '動', '運行；執行', 'google', 'gemma-4-31b-it', 1765000000.0, NULL, 'en'
                );
                PRAGMA user_version = 9;
                """
            )
        }

        let migratedDB = try UserDatabase(path: dbPath)
        let inspector = try SQLiteDatabase(path: dbPath, readOnly: true)
        XCTAssertEqual(try inspector.query("PRAGMA user_version;").first?.int(0), 10)
        XCTAssertEqual(UserDatabase.currentSchemaVersion, 10)

        let legacyRow = try XCTUnwrap(migratedDB.fetchContextualWordSense(articleId: "art-v9", focusIndex: 3, lemma: "run"))
        XCTAssertEqual(legacyRow.id, "legacy-1")
        XCTAssertEqual(legacyRow.pos, "動")
        XCTAssertEqual(legacyRow.senseZh, "運行；執行")
        XCTAssertEqual(legacyRow.matchKind, .newSense)
        XCTAssertNil(legacyRow.matchedDefinitionIndex)
        XCTAssertNil(legacyRow.fallbackPhrase)

        // Newly upserted v10 row works cleanly on migrated database
        _ = try migratedDB.upsertContextualWordSense(partial)
        let postMigration = try XCTUnwrap(migratedDB.fetchContextualWordSense(articleId: "art-1", focusIndex: 2, lemma: "take"))
        XCTAssertEqual(postMigration.matchKind, .partialNuance)
        XCTAssertEqual(postMigration.matchedDefinitionIndex, 0)
        XCTAssertEqual(postMigration.fallbackPhrase?.lemma, "take in")

        // 6c. Codable backward compatibility with legacy JSON payloads missing the 3 new properties
        let legacyJSON = """
        {
          "id": "codable-1",
          "articleId": "art-c",
          "focusIndex": 1,
          "lemma": "adapt",
          "pos": "動",
          "senseZh": "適應；調整",
          "provider": "google",
          "modelId": "gemma-4-31b-it",
          "updatedAt": 0,
          "lang": "en"
        }
        """
        let decodedLegacy = try JSONDecoder().decode(ContextualWordSense.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decodedLegacy.matchKind, .newSense)
        XCTAssertNil(decodedLegacy.matchedDefinitionIndex)
        XCTAssertNil(decodedLegacy.fallbackPhrase)
    }

    // MARK: - 7. Circular Polling Retry (M1 -> M2 -> M3 -> M1) & Fault Skipping

    func testCircularPollingRetryCyclesAllTextModelsAndOverwritesCacheEachTime() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            let url = req.url?.absoluteString ?? ""
            if url.contains("model-m1") {
                return Self.geminiOK(#"{"match_type":"exact_match","matched_index":0}"#)
            }
            if url.contains("model-m2") {
                return Self.geminiOK(#"{"match_type":"partial_nuance","matched_index":0,"sense":"建立專案流程"}"#)
            }
            if url.contains("api.openai.com") {
                return Self.openAIOK(#"{"match_type":"new_sense","pos":"動","sense":"形成組織共識"}"#)
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid", .openai: "sk-valid"])
        )
        let m1 = AIModelConfig(provider: .google, modelId: "model-m1")
        let m2 = AIModelConfig(provider: .google, modelId: "model-m2")
        let m3 = AIModelConfig(provider: .openai, modelId: "model-m3")
        try service.saveAISettingsConfig(AISettingsConfig(textModels: [m1, m2, m3]))

        let article = try service.importArticle(
            title: "Workflow",
            rawBody: "The engineers form a clear agreement before shipping."
        )
        let definitions = [
            DictionaryDefinition(pos: "動", zh: "形成；建立", en: "to form")
        ]

        // Step 1: initial lookup -> M1
        let r1 = try await service.lookupContextualWordSenseWithAI(
            articleId: article.id, focusIndex: 1, surfaceForm: "form", lemma: "form",
            dictionaryDefinitions: definitions
        )
        XCTAssertEqual(r1.sense.modelId, "model-m1")
        XCTAssertEqual(r1.sense.matchKind, .exactMatch)
        XCTAssertEqual(try service.cachedContextualWordSense(articleId: article.id, focusIndex: 1, lemma: "form")?.modelId, "model-m1")

        // Step 2: retry skipping M1 (using provider::modelId form) -> M2
        let r2 = try await service.lookupContextualWordSenseWithAI(
            articleId: article.id, focusIndex: 1, surfaceForm: "form", lemma: "form",
            dictionaryDefinitions: definitions,
            skipModelId: m1.id,
            forceRefresh: true
        )
        XCTAssertEqual(r2.sense.modelId, "model-m2")
        XCTAssertEqual(r2.sense.matchKind, .partialNuance)
        XCTAssertEqual(r2.sense.senseZh, "建立專案流程")
        XCTAssertEqual(try service.cachedContextualWordSense(articleId: article.id, focusIndex: 1, lemma: "form")?.modelId, "model-m2")

        // Step 3: retry skipping M2 -> M3
        let r3 = try await service.lookupContextualWordSenseWithAI(
            articleId: article.id, focusIndex: 1, surfaceForm: "form", lemma: "form",
            dictionaryDefinitions: definitions,
            skipModelId: m2.modelId,
            forceRefresh: true
        )
        XCTAssertEqual(r3.sense.modelId, "model-m3")
        XCTAssertEqual(r3.sense.matchKind, .newSense)
        XCTAssertEqual(r3.sense.senseZh, "形成組織共識")
        XCTAssertEqual(try service.cachedContextualWordSense(articleId: article.id, focusIndex: 1, lemma: "form")?.modelId, "model-m3")

        // Step 4: retry skipping M3 -> wraps cleanly back to M1
        let r4 = try await service.lookupContextualWordSenseWithAI(
            articleId: article.id, focusIndex: 1, surfaceForm: "form", lemma: "form",
            dictionaryDefinitions: definitions,
            skipModelId: m3.modelId,
            forceRefresh: true
        )
        XCTAssertEqual(r4.sense.modelId, "model-m1")
        XCTAssertEqual(r4.sense.matchKind, .exactMatch)
        XCTAssertEqual(try service.cachedContextualWordSense(articleId: article.id, focusIndex: 1, lemma: "form")?.modelId, "model-m1")
    }

    func testCircularPollingRetrySkipsDisabledRateLimitedAndInvalidKeyModelsAndWrapsToHealthyCurrentModel() async throws {
        let m1Counter = AtomicCounter()
        let transport = MockAIHTTPTransport { req, _ in
            let url = req.url?.absoluteString ?? ""
            if url.contains("model-m1") {
                let count = m1Counter.increment()
                let text = count == 1
                    ? #"{"match_type":"exact_match","matched_index":0}"#
                    : #"{"match_type":"partial_nuance","matched_index":0,"sense":"再次確認語境義"}"#
                return Self.geminiOK(text)
            }
            if url.contains("model-m2-429") {
                return AIHTTPResponse(
                    statusCode: 429,
                    data: Data(#"{"error":{"message":"Quota exceeded"}}"#.utf8),
                    headers: ["Retry-After": "60"]
                )
            }
            if url.contains("api.openai.com") {
                return AIHTTPResponse(
                    statusCode: 401,
                    data: Data(#"{"error":{"message":"Incorrect API key provided"}}"#.utf8)
                )
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid", .openai: "sk-revoked"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(textModels: [
            AIModelConfig(provider: .google, modelId: "model-m1", isEnabled: true),
            AIModelConfig(provider: .google, modelId: "model-disabled", isEnabled: false),
            AIModelConfig(provider: .google, modelId: "model-m2-429", isEnabled: true),
            AIModelConfig(provider: .openai, modelId: "model-m3-bad-key", isEnabled: true)
        ]))

        let article = try service.importArticle(
            title: "Resilience",
            rawBody: "Teams adapt rapidly under tight deadlines."
        )
        let definitions = [
            DictionaryDefinition(pos: "動", zh: "適應；調整", en: "adapt")
        ]

        // Initial call -> model-m1
        let first = try await service.lookupContextualWordSenseWithAI(
            articleId: article.id, focusIndex: 1, surfaceForm: "adapt", lemma: "adapt",
            dictionaryDefinitions: definitions
        )
        XCTAssertEqual(first.sense.modelId, "model-m1")
        XCTAssertEqual(first.sense.matchKind, .exactMatch)

        // Retry skipping model-m1:
        // - model-disabled is ignored (disabled)
        // - model-m2-429 hits 429 cooldown
        // - model-m3-bad-key hits 401 invalid key
        // - wraps cleanly back around to healthy model-m1 instead of failing with noAvailableModel!
        let retried = try await service.lookupContextualWordSenseWithAI(
            articleId: article.id,
            focusIndex: 1,
            surfaceForm: "adapt",
            lemma: "adapt",
            dictionaryDefinitions: definitions,
            skipModelId: "model-m1",
            forceRefresh: true
        )
        XCTAssertEqual(retried.sense.modelId, "model-m1")
        XCTAssertEqual(retried.sense.matchKind, .partialNuance)
        XCTAssertEqual(retried.sense.senseZh, "再次確認語境義")
        XCTAssertEqual(retried.newlyInvalidProviders, [.openai])
        XCTAssertFalse(
            transport.requests.contains { ($0.url?.absoluteString ?? "").contains("model-disabled") },
            "Disabled model must never be called"
        )
        // SQLite cache updated to the retried sense
        let cached = try XCTUnwrap(service.cachedContextualWordSense(articleId: article.id, focusIndex: 1, lemma: "adapt"))
        XCTAssertEqual(cached.matchKind, .partialNuance)
        XCTAssertEqual(cached.senseZh, "再次確認語境義")
    }
}
