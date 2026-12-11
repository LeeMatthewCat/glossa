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

    private final class TestClock: @unchecked Sendable {
        private let lock = NSLock()
        private var _now: Date
        init(_ initial: Date) { self._now = initial }
        var now: Date { lock.withLock { _now } }
        func advance(by seconds: TimeInterval) {
            lock.withLock { _now = _now.addingTimeInterval(seconds) }
        }
    }

    private func makeAIEnabledService(
        transport: EdgeCasePhase32AITransport,
        userDB: UserDatabase? = nil,
        models: [AIModelConfig] = [AIModelConfig(provider: .google, modelId: "gemini-2.5-flash", inputTokenLimit: 16_384)],
        clock: TestClock? = nil,
        phraseRetryCooldownSeconds: TimeInterval = 30
    ) throws -> (ReadingService, UserDatabase) {
        let db = try userDB ?? UserDatabase(path: ":memory:")
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-edge-test"])
        let nowProvider: @Sendable () -> Date = if let clock {
            { clock.now }
        } else {
            { Date() }
        }
        let service = ReadingService(
            userDB: db,
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: keyStore,
            now: nowProvider,
            phraseRetryCooldownSeconds: phraseRetryCooldownSeconds
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            queue: models,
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
        let clock = TestClock(Date(timeIntervalSince1970: 1_761_000_000))
        let transport = EdgeCasePhase32AITransport { _, callIndex in
            if callIndex < 2 {
                // 第 1 次與立即第 2 次重試皆回傳無法解析的畸形文字
                return try EdgeCasePhase32AITransport.geminiTextResponse("<html>502 Bad Gateway truncated")
            }
            // 冷卻過後第 3 次重試恢復正常，回傳有效片語
            let ok = #"{"phrases":[{"focus_index":1,"lemma":"in light of","word_positions":[0,1,2],"is_discontinuous":false}]}"#
            return try EdgeCasePhase32AITransport.geminiTextResponse(ok)
        }

        let (service, db) = try makeAIEnabledService(
            transport: transport,
            clock: clock,
            phraseRetryCooldownSeconds: 20
        )
        let article = try service.importArticle(
            title: "Cache Poison Check",
            rawBody: "In light of tight deadlines, engineers prepared carefully."
        )

        let first = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertTrue(first.phrases.isEmpty, "前兩次皆為畸形回應時應優雅降級不閃退")
        XCTAssertEqual(first.failureStage, .deferredRetryPending)
        XCTAssertNotNil(first.userNotice, "第 2 次仍失敗時應給出淺顯中文提示")
        XCTAssertEqual(transport.requests.count, 2, "第 1 次失敗後應立即自動重試 1 次")
        XCTAssertNil(
            try db.fetchPhraseScanChunk(articleId: article.id, coveringFocusIndex: 1),
            "非合法 JSON 絕不可寫入 SQLite 快取"
        )

        // 冷卻期間內再次觸發不應發送額外 AI 請求
        clock.advance(by: 5)
        let duringCooldown = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertEqual(duringCooldown.failureStage, .deferredRetryPending)
        XCTAssertEqual(transport.requests.count, 2)

        // 冷卻結束後進行第 3 次重試並成功寫入快取
        clock.advance(by: 20)
        let third = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertFalse(third.fromCache, "前次非合法 JSON 回應不應被快取")
        XCTAssertEqual(third.failureStage, .none)
        XCTAssertNil(third.userNotice)
        XCTAssertEqual(third.phrases.map(\.lemma), ["in light of"])
        XCTAssertEqual(transport.requests.count, 3)

        // 成功後再次查詢即命中快取
        let cached = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertTrue(cached.fromCache)
        XCTAssertEqual(cached.phrases.map(\.lemma), ["in light of"])
        XCTAssertEqual(transport.requests.count, 3)
    }

    func testPhraseScanImmediateRetryPrefersFallbackModelAndFallsBackToSameModelWhenSingle() async throws {
        // 1. 多模型隊列：第 1 次主模型給壞 JSON -> 立即切換遞補模型並成功
        let multiTransport = EdgeCasePhase32AITransport { req, _ in
            let url = req.url?.absoluteString ?? ""
            if url.contains("primary-phrase-model") {
                return try EdgeCasePhase32AITransport.geminiTextResponse("not valid json {{{")
            }
            let ok = #"{"phrases":[{"focus_index":1,"lemma":"in light of","word_positions":[0,1,2],"is_discontinuous":false}]}"#
            return try EdgeCasePhase32AITransport.geminiTextResponse(ok)
        }
        let (multiService, _) = try makeAIEnabledService(
            transport: multiTransport,
            models: [
                AIModelConfig(provider: .google, modelId: "primary-phrase-model", inputTokenLimit: 16_384),
                AIModelConfig(provider: .google, modelId: "fallback-phrase-model", inputTokenLimit: 16_384)
            ]
        )
        let article1 = try multiService.importArticle(
            title: "Fallback Retry",
            rawBody: "In light of tight deadlines, engineers prepared carefully."
        )
        let multiOutcome = try await multiService.scanPhrasesForProgressIfNeeded(articleId: article1.id, focusIndex: 1)
        XCTAssertEqual(multiOutcome.phrases.map(\.lemma), ["in light of"])
        XCTAssertNil(multiOutcome.userNotice)
        XCTAssertEqual(multiTransport.requests.count, 2)
        XCTAssertTrue(multiTransport.requests[0].url?.absoluteString.contains("primary-phrase-model") == true)
        XCTAssertTrue(multiTransport.requests[1].url?.absoluteString.contains("fallback-phrase-model") == true)

        // 2. 單一模型隊列：第 1 次壞 JSON -> 立即以原模型重試一次並成功
        let singleTransport = EdgeCasePhase32AITransport { _, callIndex in
            if callIndex == 0 {
                return try EdgeCasePhase32AITransport.geminiTextResponse("broken json")
            }
            let ok = #"{"phrases":[{"focus_index":1,"lemma":"in light of","word_positions":[0,1,2],"is_discontinuous":false}]}"#
            return try EdgeCasePhase32AITransport.geminiTextResponse(ok)
        }
        let (singleService, _) = try makeAIEnabledService(transport: singleTransport)
        let article2 = try singleService.importArticle(
            title: "Single Retry",
            rawBody: "In light of tight deadlines, engineers prepared carefully."
        )
        let singleOutcome = try await singleService.scanPhrasesForProgressIfNeeded(articleId: article2.id, focusIndex: 1)
        XCTAssertEqual(singleOutcome.phrases.map(\.lemma), ["in light of"])
        XCTAssertNil(singleOutcome.userNotice)
        XCTAssertEqual(singleTransport.requests.count, 2)
    }

    func testPhraseScanThreeFailuresAbandonForSessionWithoutPoisoningSQLiteAndNotifyUser() async throws {
        let clock = TestClock(Date(timeIntervalSince1970: 1_761_100_000))
        let transport = EdgeCasePhase32AITransport { _, _ in
            try EdgeCasePhase32AITransport.geminiTextResponse("<<<still broken json>>>")
        }
        let (service, db) = try makeAIEnabledService(
            transport: transport,
            clock: clock,
            phraseRetryCooldownSeconds: 15
        )
        let article = try service.importArticle(
            title: "Persistent Bad JSON",
            rawBody: "In light of tight deadlines, engineers prepared carefully."
        )

        // 階段 1 + 立即階段 2 皆失敗 -> 進入延後重試並提示使用者
        let stage2 = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertEqual(stage2.failureStage, .deferredRetryPending)
        XCTAssertTrue(stage2.userNotice?.contains("重試") == true)
        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertNil(try db.fetchPhraseScanChunk(articleId: article.id, coveringFocusIndex: 1))

        // 冷卻時間過後進行階段 3 重試仍失敗 -> 本次工作階段放棄並再次提示，仍不寫毒快取
        clock.advance(by: 16)
        let stage3 = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertEqual(stage3.failureStage, .abandoned)
        XCTAssertTrue(stage3.userNotice?.contains("略過") == true)
        XCTAssertEqual(transport.requests.count, 3)
        XCTAssertNil(try db.fetchPhraseScanChunk(articleId: article.id, coveringFocusIndex: 1))

        // 同工作階段後續再訪該段落不再自動重試
        clock.advance(by: 120)
        let afterAbandon = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertEqual(afterAbandon.failureStage, .abandoned)
        XCTAssertNil(afterAbandon.userNotice)
        XCTAssertEqual(transport.requests.count, 3)
    }

    func testPhraseScanValidEmptyJSONIsCachedWithoutRetrying() async throws {
        let transport = EdgeCasePhase32AITransport { _, _ in
            try EdgeCasePhase32AITransport.geminiTextResponse(#"{"phrases":[]}"#)
        }
        let (service, db) = try makeAIEnabledService(transport: transport)
        let article = try service.importArticle(
            title: "Valid Empty",
            rawBody: "Cats sleep quietly on warm rugs."
        )

        let first = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertTrue(first.phrases.isEmpty)
        XCTAssertFalse(first.fromCache)
        XCTAssertEqual(first.failureStage, .none)
        XCTAssertNil(first.userNotice)
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertNotNil(try db.fetchPhraseScanChunk(articleId: article.id, coveringFocusIndex: 1))

        let second = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertTrue(second.fromCache)
        XCTAssertEqual(transport.requests.count, 1)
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

        XCTAssertTrue(parsed.isEmpty, "純標點 lemma 與布林型別 word_positions 應一律被過濾，實際殘留：\(parsed)")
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
