import Foundation
import XCTest
@testable import ReadingApp
@testable import ReadingCore

// MARK: - Private Deterministic Synchronization Helpers

private actor NamedAsyncGate {
    private var arrivedKeys: [String: Int] = [:]
    private var arrivalWaiters: [String: [(target: Int, continuation: CheckedContinuation<Void, Never>)]] = [:]
    private var openKeys: Set<String> = []
    private var releaseWaiters: [String: [CheckedContinuation<Void, Never>]] = [:]

    func arriveAndWait(key: String) async {
        arrivedKeys[key, default: 0] += 1
        let current = arrivedKeys[key, default: 0]
        if var waiters = arrivalWaiters[key] {
            let ready = waiters.filter { current >= $0.target }
            waiters.removeAll { current >= $0.target }
            arrivalWaiters[key] = waiters.isEmpty ? nil : waiters
            for item in ready {
                item.continuation.resume()
            }
        }
        if openKeys.contains(key) { return }
        await withCheckedContinuation { continuation in
            releaseWaiters[key, default: []].append(continuation)
        }
    }

    func waitForArrival(key: String, count: Int = 1) async {
        if arrivedKeys[key, default: 0] >= count { return }
        await withCheckedContinuation { continuation in
            arrivalWaiters[key, default: []].append((count, continuation))
        }
    }

    func open(key: String) {
        openKeys.insert(key)
        let pending = releaseWaiters.removeValue(forKey: key) ?? []
        for continuation in pending {
            continuation.resume()
        }
    }
}

private final class GatedRaceAITransport: AIHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _bodies: [String] = []
    private let handler: @Sendable (URLRequest, String) async throws -> AIHTTPResponse

    init(handler: @escaping @Sendable (URLRequest, String) async throws -> AIHTTPResponse) {
        self.handler = handler
    }

    var requestBodies: [String] {
        lock.withLock { _bodies }
    }

    func send(_ request: URLRequest) async throws -> AIHTTPResponse {
        let rawBody = request.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let decodedPrompt = Self.extractUserPromptText(from: request.httpBody) ?? rawBody
        lock.withLock { _bodies.append(decodedPrompt) }
        return try await handler(request, decodedPrompt)
    }

    private static func extractUserPromptText(from data: Data?) -> String? {
        guard let data,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let contents = obj["contents"] as? [[String: Any]] else {
            return nil
        }
        let texts: [String] = contents.flatMap { content in
            (content["parts"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }
        }
        return texts.isEmpty ? nil : texts.joined(separator: "\n")
    }

    static func geminiTextResponse(_ text: String) throws -> AIHTTPResponse {
        let escaped = String(data: try JSONEncoder().encode(text), encoding: .utf8)!
        let payload = #"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}]}"#
        return AIHTTPResponse(statusCode: 200, data: Data(payload.utf8))
    }
}

// MARK: - Rapid Focus Switch & Phase 3-2 Stale Response Race Tests (#76)

@MainActor
final class RapidFocusSwitchRaceTests: XCTestCase {

    /// 快速連切聚焦句（句 1 -> 句 2 -> 句 3），讓句 1 的 AI 指代釐清故意慢半拍、在句 3 完成後才回傳。
    /// 驗證：
    /// 1. 過期的句 1 指代回應不會蓋掉目前最新聚焦句（句 3）的 `readerSelection` 畫面狀態；
    /// 2. 兩者的 SQLite 快取鍵 `(article_id, focus_index, token_index)` 完全隔離不互相污染。
    func testRapidFocusSwitchDelayedCoreferenceDoesNotOverwriteLatestSelectionOrPolluteCache() async throws {
        let gate = NamedAsyncGate()
        let transport = GatedRaceAITransport { _, body in
            if body.contains("focus_index: 1,") {
                await gate.arriveAndWait(key: "coref-u1")
                let json = #"{"kind":"span","target_focus_index":1,"target_word_positions":[0,1,2],"target_text":"The legacy cache","summary_zh":"指句 1 提到的舊版快取。"}"#
                return try GatedRaceAITransport.geminiTextResponse(json)
            }
            if body.contains("focus_index: 3,") {
                await gate.arriveAndWait(key: "coref-u3")
                let json = #"{"kind":"span","target_focus_index":3,"target_word_positions":[0,1,2],"target_text":"The rollout checklist","summary_zh":"指句 3 提到的上線檢查表。"}"#
                return try GatedRaceAITransport.geminiTextResponse(json)
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
        )
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash", inputTokenLimit: 128_000))

        let article = try service.importArticle(
            title: "Concurrency Guide",
            rawBody: """
            The legacy cache stalled writes, and it triggered timeouts. Engineers audited logs carefully during triage. The rollout checklist prevented regressions, so this saved the launch.
            """
        )

        // Focus unit 1: tap pronoun "it" and kick off slow coreference resolution.
        let u1Tokens = service.tokenize(unit: article.focusUnits[1])
        let u1It = try XCTUnwrap(u1Tokens.first(where: { $0.normalizedWord == "it" }))
        let sel1 = try XCTUnwrap(appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: u1Tokens, tokenId: u1It.id))
        XCTAssertEqual(sel1.mode, .coreference)

        let slowTask1 = Task { @MainActor in
            await appState.resolveActiveCoreference(articleId: article.id, focusIndex: 1, wordIndex: sel1.tappedWordIndex)
        }
        await gate.waitForArrival(key: "coref-u1")

        // User rapidly switches to focus unit 2, then focus unit 3 and taps "this".
        let u2Tokens = service.tokenize(unit: article.focusUnits[2])
        let u2Word = try XCTUnwrap(u2Tokens.first(where: { $0.isWord }))
        _ = appState.selectReaderToken(articleId: article.id, focusIndex: 2, tokens: u2Tokens, tokenId: u2Word.id)

        let u3Tokens = service.tokenize(unit: article.focusUnits[3])
        let u3This = try XCTUnwrap(u3Tokens.first(where: { $0.normalizedWord == "this" }))
        let sel3 = try XCTUnwrap(appState.selectReaderToken(articleId: article.id, focusIndex: 3, tokens: u3Tokens, tokenId: u3This.id))
        XCTAssertEqual(sel3.mode, .coreference)

        let fastTask3 = Task { @MainActor in
            await appState.resolveActiveCoreference(articleId: article.id, focusIndex: 3, wordIndex: sel3.tappedWordIndex)
        }
        await gate.waitForArrival(key: "coref-u3")

        // Release focus unit 3 FIRST; verify UI state settles on unit 3.
        await gate.open(key: "coref-u3")
        let res3 = await fastTask3.value
        XCTAssertEqual(res3?.targetText, "The rollout checklist")
        XCTAssertEqual(appState.readerSelection?.focusIndex, 3)
        XCTAssertEqual(appState.readerSelection?.isCoreferenceLoading, false)
        XCTAssertEqual(appState.readerSelection?.coreferenceResolution?.targetText, "The rollout checklist")

        // Now release stale focus unit 1 AFTER unit 3 completed.
        await gate.open(key: "coref-u1")
        let res1 = await slowTask1.value
        XCTAssertEqual(res1?.targetText, "The legacy cache")

        // Latest UI state MUST remain bound to focus unit 3.
        XCTAssertEqual(appState.readerSelection?.focusIndex, 3)
        XCTAssertEqual(appState.readerSelection?.tappedWordIndex, sel3.tappedWordIndex)
        XCTAssertEqual(appState.readerSelection?.coreferenceResolution?.targetText, "The rollout checklist")

        // Cache keys remain strictly isolated per (article_id, focus_index, token_index).
        let cached1 = try service.cachedCoreferenceResolution(articleId: article.id, focusIndex: 1, wordIndex: sel1.tappedWordIndex)
        let cached3 = try service.cachedCoreferenceResolution(articleId: article.id, focusIndex: 3, wordIndex: sel3.tappedWordIndex)
        XCTAssertEqual(cached1?.targetText, "The legacy cache")
        XCTAssertEqual(cached3?.targetText, "The rollout checklist")
    }

    /// 舊聚焦句的指代釐清若慢半拍並回傳失敗／無先行詞（nil），不可把目前最新聚焦句的載入中指代狀態誤降級為 `.word`。
    func testStaleCoreferenceFailureDoesNotDowngradeLatestFocusCoreferenceSelection() async throws {
        let gate = NamedAsyncGate()
        let transport = GatedRaceAITransport { _, body in
            if body.contains("focus_index: 1,") {
                await gate.arriveAndWait(key: "stale-fail")
                return try GatedRaceAITransport.geminiTextResponse(#"{"kind":"none"}"#)
            }
            if body.contains("focus_index: 2,") {
                await gate.arriveAndWait(key: "fresh-ok")
                let json = #"{"kind":"span","target_focus_index":2,"target_word_positions":[0,1],"target_text":"The parser","summary_zh":"指前文的解析器。"}"#
                return try GatedRaceAITransport.geminiTextResponse(json)
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
        )
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash"))

        let article = try service.importArticle(
            title: "Parser Notes",
            rawBody: "It is clear that tests matter. The parser failed once, and it recovered cleanly."
        )

        let u1Tokens = service.tokenize(unit: article.focusUnits[1])
        let u1It = try XCTUnwrap(u1Tokens.first(where: { $0.normalizedWord == "it" }))
        let sel1 = try XCTUnwrap(appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: u1Tokens, tokenId: u1It.id))

        let staleTask = Task { @MainActor in
            await appState.resolveActiveCoreference(articleId: article.id, focusIndex: 1, wordIndex: sel1.tappedWordIndex)
        }
        await gate.waitForArrival(key: "stale-fail")

        // Switch to unit 2 and start resolving unit 2's pronoun.
        let u2Tokens = service.tokenize(unit: article.focusUnits[2])
        let u2It = try XCTUnwrap(u2Tokens.first(where: { $0.normalizedWord == "it" }))
        let sel2 = try XCTUnwrap(appState.selectReaderToken(articleId: article.id, focusIndex: 2, tokens: u2Tokens, tokenId: u2It.id))
        let freshTask = Task { @MainActor in
            await appState.resolveActiveCoreference(articleId: article.id, focusIndex: 2, wordIndex: sel2.tappedWordIndex)
        }
        await gate.waitForArrival(key: "fresh-ok")

        // Release stale unit 1 failure WHILE unit 2 is still loading.
        await gate.open(key: "stale-fail")
        let staleResult = await staleTask.value
        XCTAssertNil(staleResult)

        // Unit 2 MUST remain in .coreference + loading state!
        XCTAssertEqual(appState.readerSelection?.focusIndex, 2)
        XCTAssertEqual(appState.readerSelection?.mode, .coreference)
        XCTAssertEqual(appState.readerSelection?.isCoreferenceLoading, true)

        // Now complete unit 2.
        await gate.open(key: "fresh-ok")
        let freshResult = await freshTask.value
        XCTAssertEqual(freshResult?.targetText, "The parser")
        XCTAssertEqual(appState.readerSelection?.mode, .coreference)
        XCTAssertEqual(appState.readerSelection?.isCoreferenceLoading, false)
        XCTAssertEqual(appState.readerSelection?.coreferenceResolution?.targetText, "The parser")
    }

    /// 同一聚焦句內有兩個不同代名詞（不同 `wordIndex`）快速連續點選，
    /// 驗證第一個代名詞慢回傳時不會蓋掉第二個代名詞的畫面狀態，且兩個快取鍵獨立保存。
    func testSameSentenceTwoPronounsRapidSwitchIsolatesSelectionAndCacheKeys() async throws {
        let gate = NamedAsyncGate()
        let transport = GatedRaceAITransport { _, body in
            if body.contains("Target Pronoun: \"it\"") {
                await gate.arriveAndWait(key: "pronoun-1")
                let json = #"{"kind":"span","target_focus_index":1,"target_word_positions":[0,1],"target_text":"The queue","summary_zh":"指前文的佇列。"}"#
                return try GatedRaceAITransport.geminiTextResponse(json)
            }
            if body.contains("Target Pronoun: \"this\"") {
                await gate.arriveAndWait(key: "pronoun-2")
                let json = #"{"kind":"clause","target_focus_index":1,"target_word_positions":[2,3,4],"target_text":"dropped stale jobs","summary_zh":"指丟棄過期任務這件事。"}"#
                return try GatedRaceAITransport.geminiTextResponse(json)
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
        )
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash"))

        let article = try service.importArticle(
            title: "Queue Isolation",
            rawBody: "The queue dropped stale jobs before it flushed metrics, and this kept latency flat."
        )
        let tokens = service.tokenize(unit: article.focusUnits[1])
        let itTok = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "it" }))
        let thisTok = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "this" }))

        let selIt = try XCTUnwrap(appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: tokens, tokenId: itTok.id))
        let taskIt = Task { @MainActor in
            await appState.resolveActiveCoreference(articleId: article.id, focusIndex: 1, wordIndex: selIt.tappedWordIndex)
        }
        await gate.waitForArrival(key: "pronoun-1")

        let selThis = try XCTUnwrap(appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: tokens, tokenId: thisTok.id))
        let taskThis = Task { @MainActor in
            await appState.resolveActiveCoreference(articleId: article.id, focusIndex: 1, wordIndex: selThis.tappedWordIndex)
        }
        await gate.waitForArrival(key: "pronoun-2")

        // Complete second pronoun first, then late first pronoun.
        await gate.open(key: "pronoun-2")
        _ = await taskThis.value
        await gate.open(key: "pronoun-1")
        _ = await taskIt.value

        XCTAssertEqual(appState.readerSelection?.tappedWordIndex, selThis.tappedWordIndex)
        XCTAssertEqual(appState.readerSelection?.coreferenceResolution?.targetText, "dropped stale jobs")

        let cachedIt = try service.cachedCoreferenceResolution(articleId: article.id, focusIndex: 1, wordIndex: selIt.tappedWordIndex)
        let cachedThis = try service.cachedCoreferenceResolution(articleId: article.id, focusIndex: 1, wordIndex: selThis.tappedWordIndex)
        XCTAssertEqual(cachedIt?.targetText, "The queue")
        XCTAssertEqual(cachedThis?.targetText, "dropped stale jobs")
    }

    /// 快速連切多個聚焦句（橫跨不同片語掃描分塊），讓前一句的 AI 整句翻譯與惰性片語掃描慢半拍回傳，
    /// 驗證兩者的快取鍵完全獨立、無互相污染，且最新聚焦句的片語點選畫面不受舊回應干擾。
    func testRapidFocusSwitchDelayedTranslationAndLazyPhraseScanIsolateStateAndCacheKeys() async throws {
        let gate = NamedAsyncGate()
        let transport = GatedRaceAITransport { _, body in
            if body.contains("Sentences (focus_index in brackets):") {
                // Lazy phrase scan chunk A (0...3) vs chunk B (4...7) for inputTokenLimit=2048 (chunkSize=4).
                if body.contains("[1]") {
                    await gate.arriveAndWait(key: "phrase-chunk-a")
                    let json = #"{"phrases":[{"focus_index":1,"lemma":"take ... for granted","word_positions":[1,3,4],"is_discontinuous":true}]}"#
                    return try GatedRaceAITransport.geminiTextResponse(json)
                }
                if body.contains("[5]") {
                    await gate.arriveAndWait(key: "phrase-chunk-b")
                    let json = #"{"phrases":[{"focus_index":5,"lemma":"come up with","word_positions":[1,2,3],"is_discontinuous":false}]}"#
                    return try GatedRaceAITransport.geminiTextResponse(json)
                }
            }
            if body.contains("Target Sentence: Engineers take silence for granted.") {
                await gate.arriveAndWait(key: "trans-u1")
                return try GatedRaceAITransport.geminiTextResponse("句一翻譯：工程師把安靜視為理所當然。")
            }
            if body.contains("Target Sentence: Teams come up with clear plans.") {
                await gate.arriveAndWait(key: "trans-u5")
                return try GatedRaceAITransport.geminiTextResponse("句五翻譯：團隊想出清楚的計畫。")
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
        )
        let appState = AppState(service: service)
        // inputTokenLimit: 2048 -> phraseScanChunkSize == 4 -> chunk A is 0...3, chunk B is 4...7.
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "small-ctx-model", inputTokenLimit: 2_048))

        let article = try service.importArticle(
            title: "Chunked Reading",
            rawBody: """
            Engineers take silence for granted. Metrics stay calm during low traffic. Alerts fire only on real spikes. Dashboards summarize each region quickly. Teams come up with clear plans. Reviews keep deploys predictable.
            """
        )
        XCTAssertGreaterThanOrEqual(article.focusUnits.count, 6)

        // Start slow translation + slow lazy phrase scan for focus unit 1 (chunk 0...3).
        let slowTrans1 = Task { @MainActor in
            await appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 1)
        }
        let slowPhrase1 = Task { @MainActor in
            await appState.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        }
        await gate.waitForArrival(key: "trans-u1")
        await gate.waitForArrival(key: "phrase-chunk-a")

        // User rapidly skips to focus unit 5 (chunk 4...7) and triggers translation + phrase scan.
        let fastTrans5 = Task { @MainActor in
            await appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 5)
        }
        let fastPhrase5 = Task { @MainActor in
            await appState.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 5)
        }
        await gate.waitForArrival(key: "trans-u5")
        await gate.waitForArrival(key: "phrase-chunk-b")

        // Release focus unit 5 FIRST.
        await gate.open(key: "trans-u5")
        await gate.open(key: "phrase-chunk-b")
        let trans5 = await fastTrans5.value
        let phrases5 = await fastPhrase5.value
        XCTAssertEqual(trans5?.translatedZh, "句五翻譯：團隊想出清楚的計畫。")
        XCTAssertEqual(phrases5.map(\.lemma), ["come up with"])

        // User taps a phrase word in focus unit 5.
        let u5Tokens = service.tokenize(unit: article.focusUnits[5])
        let upTok = try XCTUnwrap(u5Tokens.first(where: { $0.normalizedWord == "up" }))
        let sel5 = try XCTUnwrap(appState.selectReaderToken(articleId: article.id, focusIndex: 5, tokens: u5Tokens, tokenId: upTok.id))
        XCTAssertEqual(sel5.mode, .phrase)
        XCTAssertEqual(sel5.matchedPhrase?.lemma, "come up with")

        // Now release slow unit 1 translation & chunk A phrase scan AFTER unit 5 is active.
        await gate.open(key: "trans-u1")
        await gate.open(key: "phrase-chunk-a")
        let trans1 = await slowTrans1.value
        let phrases1 = await slowPhrase1.value
        XCTAssertEqual(trans1?.translatedZh, "句一翻譯：工程師把安靜視為理所當然。")
        XCTAssertEqual(phrases1.map(\.lemma), ["take ... for granted"])

        // Current UI selection on unit 5 must be completely untouched.
        XCTAssertEqual(appState.readerSelection?.focusIndex, 5)
        XCTAssertEqual(appState.readerSelection?.mode, .phrase)
        XCTAssertEqual(appState.readerSelection?.matchedPhrase?.lemma, "come up with")

        // Both sentence translation cache keys and phrase chunk cache keys remain strictly isolated.
        XCTAssertEqual(try service.cachedTranslation(articleId: article.id, focusIndex: 1)?.translatedZh, "句一翻譯：工程師把安靜視為理所當然。")
        XCTAssertEqual(try service.cachedTranslation(articleId: article.id, focusIndex: 5)?.translatedZh, "句五翻譯：團隊想出清楚的計畫。")
        XCTAssertEqual(try service.cachedPhrases(articleId: article.id, focusIndex: 1).map(\.lemma), ["take ... for granted"])
        XCTAssertEqual(try service.cachedPhrases(articleId: article.id, focusIndex: 5).map(\.lemma), ["come up with"])
    }

    /// 手動擴選片語觸發在途 AI 語境查詞期間，使用者立刻切換到下一聚焦句點字；
    /// 驗證前次手動擴選任務被取消，慢回傳絕不會把舊句的 `manualContextualSense` 塞進新句選取狀態。
    func testManualExpandInFlightDoesNotOverwriteSelectionAfterRapidFocusSwitch() async throws {
        let gate = NamedAsyncGate()
        let transport = GatedRaceAITransport { _, body in
            if body.contains("Target Word: tight release") {
                await gate.arriveAndWait(key: "expand-u1")
                return try GatedRaceAITransport.geminiTextResponse(#"{"pos":"片","sense":"緊迫發布"}"#)
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
        )
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash"))

        let article = try service.importArticle(
            title: "Manual Expand Race",
            rawBody: "Teams handle tight release schedules daily. Fresh metrics confirm smooth deploys."
        )

        let u1Tokens = service.tokenize(unit: article.focusUnits[1])
        let tightTok = try XCTUnwrap(u1Tokens.first(where: { $0.normalizedWord == "tight" }))
        _ = appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: u1Tokens, tokenId: tightTok.id)

        var staleCallbackInvoked = false
        appState.expandReaderManualSelection(
            articleId: article.id,
            focusIndex: 1,
            tokens: u1Tokens,
            direction: .right,
            debounceNanoseconds: 0
        ) { _ in
            staleCallbackInvoked = true
        }
        await gate.waitForArrival(key: "expand-u1")

        // Rapidly switch to focus unit 2 while unit 1's expanded AI lookup is in-flight.
        let u2Tokens = service.tokenize(unit: article.focusUnits[2])
        let metricsTok = try XCTUnwrap(u2Tokens.first(where: { $0.normalizedWord == "metrics" }))
        let sel2 = try XCTUnwrap(appState.selectReaderToken(articleId: article.id, focusIndex: 2, tokens: u2Tokens, tokenId: metricsTok.id))
        XCTAssertEqual(sel2.focusIndex, 2)
        XCTAssertEqual(sel2.activeSpan.surfaceText, "metrics")

        // Release unit 1's slow response and yield so its task finishes winding down.
        await gate.open(key: "expand-u1")
        await appState.manualExpandDebounceTask?.value
        await Task.yield()

        XCTAssertEqual(appState.readerSelection?.focusIndex, 2)
        XCTAssertEqual(appState.readerSelection?.activeSpan.surfaceText, "metrics")
        XCTAssertNil(appState.readerSelection?.manualContextualSense)
        XCTAssertFalse(staleCallbackInvoked, "Cancelled manual expand task must not fire stale callback")
    }

    /// 驗證已知併發競態（3-2 惰性片語掃描）：
    /// 當句 1 的掃描以大視窗模型（chunk 0...7）在途等待期間，使用者快切至句 5 觸發 429 遞補到小視窗模型（chunk 4...7）先行寫入快取；
    /// 隨後句 1 的大視窗（0...7）慢回傳寫入時，因資料庫唯一鍵為 `(article_id, chunk_start_index, chunk_end_index)`，
    /// 導致 `article_phrase_cache` 同時存在重疊分塊 `(0, 7)` 與 `(4, 7)`，使 `cachedPhrases(focusIndex: 5)` 回傳重複片語。
    func testConcurrentPhraseScanWithFallbackModelRescalingDoesNotCreateDuplicateOverlappingChunks() async throws {
        let gate = NamedAsyncGate()

        final class OverlapPhraseTransport: AIHTTPTransport, @unchecked Sendable {
            private let lock = NSLock()
            private var largeHits = 0
            private let gate: NamedAsyncGate

            init(gate: NamedAsyncGate) {
                self.gate = gate
            }

            func send(_ request: URLRequest) async throws -> AIHTTPResponse {
                let url = request.url?.absoluteString ?? ""
                if url.contains("large-ctx-model") {
                    let hitNumber = lock.withLock {
                        largeHits += 1
                        return largeHits
                    }
                    if hitNumber == 1 {
                        // Task 1 (focusIndex 1) scans chunk 0...6 on large-ctx-model and pauses in-flight.
                        await gate.arriveAndWait(key: "large-chunk")
                        let json = #"{"phrases":[{"focus_index":1,"lemma":"take ... for granted","word_positions":[1,3,4],"is_discontinuous":true},{"focus_index":5,"lemma":"come up with","word_positions":[1,2,3],"is_discontinuous":false}]}"#
                        return try GatedRaceAITransport.geminiTextResponse(json)
                    } else {
                        // Task 2 (focusIndex 5) hits 429 on large-ctx-model and falls back to small-ctx-model (chunk 4...6).
                        return AIHTTPResponse(
                            statusCode: 429,
                            data: Data(#"{"error":{"message":"Quota exceeded"}}"#.utf8),
                            headers: ["Retry-After": "60"]
                        )
                    }
                }
                if url.contains("small-ctx-model") {
                    let json = #"{"phrases":[{"focus_index":5,"lemma":"come up with","word_positions":[1,2,3],"is_discontinuous":false}]}"#
                    return try GatedRaceAITransport.geminiTextResponse(json)
                }
                return AIHTTPResponse(statusCode: 500, data: Data())
            }
        }

        let overlapTransport = OverlapPhraseTransport(gate: gate)
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: overlapTransport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
        )
        let appState = AppState(service: service)
        // large-ctx-model: inputTokenLimit=4096 -> chunkSize=8 (covers 0...6)
        // small-ctx-model: inputTokenLimit=2048 -> chunkSize=4 (covers 4...6 for focusIndex=5)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "large-ctx-model", inputTokenLimit: 4_096))
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "small-ctx-model", inputTokenLimit: 2_048))

        let article = try service.importArticle(
            title: "Overlap Chunk Race",
            rawBody: """
            Engineers take silence for granted. Metrics stay calm during low traffic. Alerts fire only on real spikes. Dashboards summarize each region quickly. Teams come up with clear plans. Reviews keep deploys predictable.
            """
        )

        // 1. Focus unit 1 starts lazy phrase scan on large-ctx-model (0...6) and waits in-flight.
        let slowScan1 = Task { @MainActor in
            await appState.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        }
        await gate.waitForArrival(key: "large-chunk")

        // 2. User rapidly jumps to focus unit 5 -> large-ctx-model returns 429 -> falls back to small-ctx-model (4...6) and persists chunk (4, 6).
        let fastScan5 = await appState.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 5)
        XCTAssertEqual(fastScan5.map(\.lemma), ["come up with"])

        // 3. Slow scan 1 finishes on large-ctx-model and persists overlapping chunk (0, 6).
        await gate.open(key: "large-chunk")
        _ = await slowScan1.value

        let unit5CachedPhrases = try service.cachedPhrases(articleId: article.id, focusIndex: 5)
        let unit1CachedPhrases = try service.cachedPhrases(articleId: article.id, focusIndex: 1)

        XCTAssertEqual(
            unit5CachedPhrases.count,
            1,
            "Overlapping phrase scan chunks must not cause duplicate DetectedPhrase entries for focusIndex 5"
        )
        XCTAssertEqual(unit5CachedPhrases.first?.lemma, "come up with")
        XCTAssertEqual(unit1CachedPhrases.map(\.lemma), ["take ... for granted"])
    }
}
