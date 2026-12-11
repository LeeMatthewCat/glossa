import Foundation
import XCTest
@testable import ReadingCore

private final class EdgeCasePhase32AITransport: AIHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [URLRequest] = []
    private let handler: @Sendable (URLRequest, Int) async throws -> AIHTTPResponse

    init(handler: @escaping @Sendable (URLRequest, Int) async throws -> AIHTTPResponse) {
        self.handler = handler
    }

    var requests: [URLRequest] {
        lock.withLock { _requests }
    }

    func send(_ request: URLRequest) async throws -> AIHTTPResponse {
        let index: Int = lock.withLock {
            let idx = _requests.count
            _requests.append(request)
            return idx
        }
        return try await handler(request, index)
    }

    static func geminiTextResponse(_ text: String) throws -> AIHTTPResponse {
        let escaped = String(data: try JSONEncoder().encode(text), encoding: .utf8)!
        let body = #"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}],"usageMetadata":{"totalTokenCount":42}}"#
        return AIHTTPResponse(statusCode: 200, data: Data(body.utf8))
    }
}

/// 第 3-2 階段（片語辨識與指代釐清）AI 髒回應防呆測試（#77 類別 4 — Core 層）。
final class Phase32DirtyAIResponseEdgeCaseTests: XCTestCase {

    private func makeAIEnabledService(
        transport: EdgeCasePhase32AITransport,
        userDB: UserDatabase? = nil
    ) throws -> (ReadingService, UserDatabase) {
        let db = try userDB ?? UserDatabase(path: ":memory:")
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-edge-test"])
        let service = ReadingService(
            userDB: db,
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: keyStore
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            queue: [AIModelConfig(provider: .google, modelId: "gemini-2.5-flash", inputTokenLimit: 16_384)],
            phraseDetectionEnabled: true
        ))
        return (service, db)
    }

    // MARK: - 片語掃描髒回應防呆

    func testPhraseScanDegradesSafelyOnMalformedJSONAndEmptyArrays() async throws {
        let dirtyPayloads = [
            "not json at all {{{ [[[",
            #"{"phrases":[{"focus_index":1,"lemma":"in light"#, // 截斷 JSON
            "12345",
            "\"plain string\"",
            "{}",
            #"{"phrases":"should-be-array"}"#,
            #"{"phrases":[null, 42, "stray-string", []]}"#,
            #"```json\n{broken json}\n```"#,
            #"{"phrases":[]}"#
        ]

        let sampleSentence = "In light of tight deadlines, engineers prepared carefully."
        let sampleWords = WordTokenizer.tokenize(sampleSentence).filter(\.isWord)

        // 1. 直接驗證解析器面對每種髒格式皆安全回傳空陣列不閃退
        for payload in dirtyPayloads {
            let parsed = ReadingService.parseDetectedPhrases(
                raw: payload,
                validFocusRange: 0...2,
                wordTokensByUnit: [1: sampleWords],
                provider: "google",
                modelId: "gemini-2.5-flash"
            )
            XCTAssertTrue(parsed.isEmpty, "髒回應應安全降級為空陣列：\(payload)")
        }

        // 2. 端對端透過 scanPhrasesForProgressIfNeeded 驗證空片語陣列與畸形 JSON 皆不拋錯
        for payload in [#"{"phrases":[]}"#, "<<<TRUNCATED GARBAGE>>>"] {
            let transport = EdgeCasePhase32AITransport { _, _ in
                try EdgeCasePhase32AITransport.geminiTextResponse(payload)
            }
            let (service, _) = try makeAIEnabledService(transport: transport)
            let article = try service.importArticle(title: "Dirty Scan", rawBody: sampleSentence)
            let outcome = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
            XCTAssertTrue(outcome.phrases.isEmpty)
            XCTAssertFalse(outcome.wasDisabled)
        }
    }

    func testPhraseScanMalformedJSONShouldNotPoisonSQLiteCache() async throws {
        let transport = EdgeCasePhase32AITransport { _, callIndex in
            if callIndex == 0 {
                // 第一次 AI 回傳完全無法解析的畸形文字
                return try EdgeCasePhase32AITransport.geminiTextResponse("<html>502 Bad Gateway truncated")
            }
            // 第二次 AI 恢復正常，回傳有效片語
            let ok = #"{"phrases":[{"focus_index":1,"lemma":"in light of","word_positions":[0,1,2],"is_discontinuous":false}]}"#
            return try EdgeCasePhase32AITransport.geminiTextResponse(ok)
        }

        let (service, _) = try makeAIEnabledService(transport: transport)
        let article = try service.importArticle(
            title: "Cache Poison Check",
            rawBody: "In light of tight deadlines, engineers prepared carefully."
        )

        let first = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertTrue(first.phrases.isEmpty, "第一次遇到畸形回應時應優雅降級不閃退")

        let second = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)

        // 真實產品防呆缺口 #5：
        // `scanPhrasesForProgressIfNeeded` 無法區分「合法空結果 {"phrases":[]}」與「畸形非 JSON 髒回應」，
        // 解析失敗後仍會把空陣列寫入 `article_phrase_cache`，導致後續重訪該區塊永久命中空快取、不再重試。
        XCTExpectFailure("待修缺口：片語掃描遇到畸形非 JSON 回應時不應把空結果寫入 SQLite 快取鎖死該區塊") {
            XCTAssertFalse(second.fromCache, "前次非合法 JSON 回應不應被快取")
            XCTAssertEqual(second.phrases.map(\.lemma), ["in light of"])
        }
    }

    func testPhraseScanDeduplicatesAndFiltersBlankPlaceholderAndOutOfRangeItems() async throws {
        let dirtyJSON = """
        {
          "phrases": [
            {"focus_index": 1, "lemma": "Take [something] for granted", "word_positions": [3, 7, 8], "is_discontinuous": true},
            {"focus_index": 1, "lemma": "  take   …  for   granted ", "word_positions": [8, 3, 7, 3], "is_discontinuous": true},
            {"focus_index": 1, "lemma": "   ", "word_positions": [0, 1], "is_discontinuous": false},
            {"focus_index": 1, "lemma": "...", "word_positions": [0, 1], "is_discontinuous": true},
            {"focus_index": 1, "lemma": "[something]", "word_positions": [0, 1], "is_discontinuous": true},
            {"focus_index": 1, "lemma": "___", "word_positions": [0, 1], "is_discontinuous": true},
            {"focus_index": -1, "lemma": "negative sentence", "word_positions": [0, 1]},
            {"focus_index": 999, "lemma": "future sentence", "word_positions": [0, 1]},
            {"focus_index": 1, "lemma": "all out of range", "word_positions": [-5, 99, 100]},
            {"focus_index": 1, "lemma": "only one valid index", "word_positions": [0, 99]},
            {"focus_index": 1, "lemma": "mixed valid and invalid", "word_positions": [-2, 0, 1, 99]},
            {"focus_index": 1, "lemma": "bad types", "word_positions": ["0", "1"]}
          ]
        }
        """

        let transport = EdgeCasePhase32AITransport { _, _ in
            try EdgeCasePhase32AITransport.geminiTextResponse(dirtyJSON)
        }
        let (service, _) = try makeAIEnabledService(transport: transport)
        let article = try service.importArticle(
            title: "Mentorship",
            rawBody: "Junior engineers often take his generous mentorship for granted."
        )
        let wordsCount = service.tokenize(unit: article.focusUnits[1]).filter(\.isWord).count

        let outcome = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)

        // 重複的 "take ... for granted" 必須去重成 1 筆
        let takeEntries = outcome.phrases.filter { $0.lemma == "take ... for granted" }
        XCTAssertEqual(takeEntries.count, 1, "不同佔位符與重複位置順序的同片語應正規化後去重")
        XCTAssertEqual(takeEntries.first?.wordPositions, [3, 7, 8])

        // 僅含佔位符 ("...", "[something]", "___") 與越界 focus_index / 越界 word_positions 必須全部濾掉
        XCTAssertFalse(outcome.phrases.contains { $0.lemma.isEmpty })
        XCTAssertFalse(outcome.phrases.contains { $0.lemma == "negative sentence" })
        XCTAssertFalse(outcome.phrases.contains { $0.lemma == "future sentence" })
        XCTAssertFalse(outcome.phrases.contains { $0.lemma == "all out of range" })
        XCTAssertFalse(outcome.phrases.contains { $0.lemma == "only one valid index" })
        XCTAssertFalse(outcome.phrases.contains { $0.lemma == "bad types" })

        // 混雜越界索引 [-2, 0, 1, 99] 應只留下合法範圍 [0, 1]
        let mixed = outcome.phrases.first { $0.lemma == "mixed valid and invalid" }
        XCTAssertEqual(mixed?.wordPositions, [0, 1])

        // 所有留下的片語索引皆必須在合法句子與合法單字範圍內
        for phrase in outcome.phrases {
            XCTAssertEqual(phrase.focusIndex, 1)
            XCTAssertGreaterThanOrEqual(phrase.wordPositions.count, 2)
            XCTAssertTrue(phrase.wordPositions.allSatisfy { $0 >= 0 && $0 < wordsCount })
        }
    }

    func testPhraseScanShouldRejectPunctuationOnlyLemmaAndBooleanWordPositions() {
        let sampleWords = WordTokenizer.tokenize("In light of tight deadlines, engineers prepared.").filter(\.isWord)
        let weirdJSON = """
        {
          "phrases": [
            {"focus_index": 1, "lemma": "!!! ---", "word_positions": [0, 1], "is_discontinuous": false},
            {"focus_index": 1, "lemma": "in light", "word_positions": [false, true], "is_discontinuous": false}
          ]
        }
        """

        let parsed = ReadingService.parseDetectedPhrases(
            raw: weirdJSON,
            validFocusRange: 0...1,
            wordTokensByUnit: [1: sampleWords],
            provider: "google",
            modelId: "gemini-2.5-flash"
        )

        // 真實產品防呆缺口 #6：
        // (1) `PhraseNormalizer.normalize("!!! ---")` 不會清掉純標點雜訊，導致無意義純標點片語通過驗證；
        // (2) `jsonIntArray` 以 `as? [NSNumber]` 轉型，會把 JSON 布林陣列 `[false, true]` 誤當成詞彙索引 `[0, 1]`。
        XCTExpectFailure("待修缺口：parseDetectedPhrases 未過濾純標點 lemma，且會把 JSON 布林 [false, true] 誤轉成索引 [0, 1]") {
            XCTAssertTrue(parsed.isEmpty, "純標點 lemma 與布林型別 word_positions 應一律被過濾，實際殘留：\(parsed)")
        }
    }

    // MARK: - 指代釐清髒回應防呆

    func testCoreferenceRejectsMalformedJSONOutOfRangeWordIndicesAndNonexistentTargetSentence() async throws {
        let dirtyResponses: [(label: String, payload: String)] = [
            ("完全非 JSON", "sorry I cannot parse this response"),
            ("截斷 JSON", #"{"kind":"span","target_focus_index":1,"target_word_positions":[0,1"#),
            ("頂層為陣列", #"[1, 2, 3]"#),
            ("明確無指代", #"{"kind":"none"}"#),
            ("負數詞彙索引", #"{"kind":"span","target_focus_index":1,"target_word_positions":[-3,-1],"target_text":"nonexistent ghost","summary_zh":"負數索引"}"#),
            ("超出句長的第 99 個字", #"{"kind":"span","target_focus_index":1,"target_word_positions":[99,100],"target_text":"missing antecedent","summary_zh":"超出句長"}"#),
            ("不存在的負數目標句", #"{"kind":"span","target_focus_index":-1,"target_word_positions":[0,1],"target_text":"the compiler","summary_zh":"負數句子"}"#),
            ("不存在的目標句第 99 句", #"{"kind":"span","target_focus_index":99,"target_word_positions":[0,1],"target_text":"the compiler","summary_zh":"不存在的句子"}"#),
            ("空 summary_zh", #"{"kind":"span","target_focus_index":1,"target_word_positions":[0,1],"target_text":"the compiler","summary_zh":"   "}"#),
            ("詞彙索引型別錯誤且找不到文字", #"{"kind":"span","target_focus_index":1,"target_word_positions":["zero","one"],"target_text":"no match here","summary_zh":"型別錯誤"}"#)
        ]

        for entry in dirtyResponses {
            let transport = EdgeCasePhase32AITransport { _, _ in
                try EdgeCasePhase32AITransport.geminiTextResponse(entry.payload)
            }
            let (service, _) = try makeAIEnabledService(transport: transport)
            let article = try service.importArticle(
                title: "Compiler Story",
                rawBody: "The compiler flagged a race condition, and it halted the release."
            )
            let words = service.tokenize(unit: article.focusUnits[1]).filter(\.isWord)
            let itWordIndex = try XCTUnwrap(words.firstIndex { $0.normalizedWord == "it" })

            let outcome = try await service.resolveCoreferenceWithAI(
                articleId: article.id,
                focusIndex: 1,
                wordIndex: itWordIndex
            )
            XCTAssertNil(outcome.resolution, "髒回應（\(entry.label)）必須被安全略過並回傳 nil")
            XCTAssertNil(
                try service.cachedCoreferenceResolution(articleId: article.id, focusIndex: 1, wordIndex: itWordIndex),
                "髒回應（\(entry.label)）絕不可寫入指代快取"
            )
        }

        // 混雜合法與越界索引 [-1, 3, 4, 5, 99]：應自動裁掉 -1 與 99，只保留合法區間 [3, 4, 5]
        let mixedTransport = EdgeCasePhase32AITransport { _, _ in
            let payload = #"{"kind":"span","target_focus_index":1,"target_word_positions":[-1,3,4,5,99],"target_text":"a race condition","summary_zh":"指前文提到的競態條件。"}"#
            return try EdgeCasePhase32AITransport.geminiTextResponse(payload)
        }
        let (mixedService, _) = try makeAIEnabledService(transport: mixedTransport)
        let mixedArticle = try mixedService.importArticle(
            title: "Compiler Story",
            rawBody: "The compiler flagged a race condition, and it halted the release."
        )
        let mixedWords = mixedService.tokenize(unit: mixedArticle.focusUnits[1]).filter(\.isWord)
        let itIdx = try XCTUnwrap(mixedWords.firstIndex { $0.normalizedWord == "it" })

        let mixedOutcome = try await mixedService.resolveCoreferenceWithAI(
            articleId: mixedArticle.id,
            focusIndex: 1,
            wordIndex: itIdx
        )
        let resolved = try XCTUnwrap(mixedOutcome.resolution)
        XCTAssertEqual(resolved.targetWordPositions, [3, 4, 5])
        XCTAssertTrue(resolved.targetWordPositions.allSatisfy { $0 >= 0 && $0 < mixedWords.count })

        // 呼叫端傳入越界 wordIndex / focusIndex 的防呆
        let negWordOutcome = try await mixedService.resolveCoreferenceWithAI(articleId: mixedArticle.id, focusIndex: 1, wordIndex: -1)
        XCTAssertNil(negWordOutcome.resolution)
        let hugeWordOutcome = try await mixedService.resolveCoreferenceWithAI(articleId: mixedArticle.id, focusIndex: 1, wordIndex: 99)
        XCTAssertNil(hugeWordOutcome.resolution)
        do {
            _ = try await mixedService.resolveCoreferenceWithAI(articleId: mixedArticle.id, focusIndex: 99, wordIndex: 0)
            XCTFail("超出文章句數的 focusIndex 應拋出 invalidFocusIndex")
        } catch ReadingCoreError.invalidFocusIndex(99) {
            // expected
        }
    }

    func testTapArbitrationSafelyBoundsChecksCorruptedCachedPhrasePositions() throws {
        let db = try UserDatabase(path: ":memory:")
        let service = ReadingService(userDB: db, referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary())
        try service.saveAISettingsConfig(AISettingsConfig(phraseDetectionEnabled: true))

        let article = try service.importArticle(
            title: "Corrupt Cache",
            rawBody: "Engineers carry out the plan."
        )
        // 模擬資料庫中已遭污染的越界片語快取（含負數與第 99 個字）
        _ = try db.upsertPhraseScanChunk(ArticlePhraseScanChunk(
            articleId: article.id,
            chunkStartIndex: 0,
            chunkEndIndex: 1,
            phrases: [
                DetectedPhrase(
                    focusIndex: 1,
                    lemma: "carry ... out",
                    displayForm: "carry ... out",
                    isDiscontinuous: true,
                    wordPositions: [-3, 1, 2, 99],
                    bridgePositions: [-1, 50],
                    provider: "google",
                    modelId: "gemini-2.5-flash"
                )
            ],
            provider: "google",
            modelId: "gemini-2.5-flash"
        ))

        let tokens = service.tokenize(unit: article.focusUnits[1])
        let validTokenIds = Set(tokens.map(\.id))
        let carryTok = try XCTUnwrap(tokens.first { $0.normalizedWord == "carry" })

        let arbitration = try service.resolveReadingTap(
            articleId: article.id,
            focusIndex: 1,
            tokens: tokens,
            tappedTokenId: carryTok.id
        )
        XCTAssertEqual(arbitration.primaryMode, .phrase)
        XCTAssertTrue(Set(arbitration.matchedPhraseTokenIds).isSubset(of: validTokenIds))
        XCTAssertTrue(Set(arbitration.matchedPhraseBridgeTokenIds).isSubset(of: validTokenIds))
        XCTAssertEqual(arbitration.matchedPhraseTokenIds.count, 2)
    }
}
