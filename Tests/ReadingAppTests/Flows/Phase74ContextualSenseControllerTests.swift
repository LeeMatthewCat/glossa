import Foundation
import XCTest
@testable import ReadingApp
@testable import ReadingCore

private final class VirtualClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date) {
        self.current = start
    }

    var now: Date {
        lock.withLock { current }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock { current = current.addingTimeInterval(seconds) }
    }
}

private final class ScriptedContextualTransport: AIHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let handler: @Sendable (URLRequest, Int) async throws -> AIHTTPResponse
    private var _attempt: Int = 0
    private var _requestCount: Int = 0

    init(handler: @escaping @Sendable (URLRequest, Int) async throws -> AIHTTPResponse) {
        self.handler = handler
    }

    var requestCount: Int {
        lock.withLock { _requestCount }
    }

    func send(_ request: URLRequest) async throws -> AIHTTPResponse {
        let attempt = lock.withLock { () -> Int in
            let current = _attempt
            _attempt += 1
            _requestCount += 1
            return current
        }
        return try await handler(request, attempt)
    }

    static func geminiContextualJSON(pos: String, sense: String, totalTokens: Int = 60) -> AIHTTPResponse {
        let escapedSense = sense.replacingOccurrences(of: "\"", with: "\\\"")
        let payload = """
        {
          "candidates": [
            {
              "content": {
                "parts": [
                  { "text": "{\\"match_type\\":\\"new_sense\\",\\"pos\\":\\"\(pos)\\",\\"sense\\":\\"\(escapedSense)\\"}" }
                ]
              }
            }
          ],
          "usageMetadata": { "totalTokenCount": \(totalTokens) }
        }
        """
        return AIHTTPResponse(statusCode: 200, data: Data(payload.utf8))
    }

    static func rateLimited429(retryAfterSeconds: Int) -> AIHTTPResponse {
        AIHTTPResponse(
            statusCode: 429,
            data: Data(#"{"error":{"message":"Resource exhausted"}}"#.utf8),
            headers: ["Retry-After": "\(retryAfterSeconds)"]
        )
    }

    static func thoughtOnlyEmptyResponse() -> AIHTTPResponse {
        let payload = """
        {
          "candidates": [
            {
              "content": {
                "parts": [
                  { "thought": true, "text": "Thinking..." }
                ]
              }
            }
          ]
        }
        """
        return AIHTTPResponse(statusCode: 200, data: Data(payload.utf8))
    }
}

private actor AsyncTestGate {
    private var arrived = false
    private var opened = false
    private var arrivalWaiters: [CheckedContinuation<Void, Never>] = []
    private var openWaiters: [CheckedContinuation<Void, Never>] = []

    func arriveAndWait() async {
        arrived = true
        for waiter in arrivalWaiters { waiter.resume() }
        arrivalWaiters.removeAll()
        if !opened {
            await withCheckedContinuation { openWaiters.append($0) }
        }
    }

    func waitForArrival() async {
        if arrived { return }
        await withCheckedContinuation { arrivalWaiters.append($0) }
    }

    func open() {
        opened = true
        for waiter in openWaiters { waiter.resume() }
        openWaiters.removeAll()
    }
}

@MainActor
final class Phase74ContextualSenseControllerTests: XCTestCase {
    private func makeFixture(
        clock: VirtualClock,
        transport: any AIHTTPTransport,
        model: AIModelConfig = AIModelConfig(provider: .google, modelId: "gemini-2.5-flash")
    ) throws -> (AppState, ReadingService, Article) {
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"]),
            now: { clock.now }
        )
        let appState = AppState(service: service)
        appState.addModelToAIQueue(model)
        let article = try service.importArticle(
            title: "Quota Test",
            rawBody: "Teams face tight release schedules daily. Fresh metrics confirm smooth deploys."
        )
        return (appState, service, article)
    }

    // MARK: - #188 Unified Contextual Sense Lifecycle & Cancellation

    func testCancelActiveRequestClearsCooldownTimerAndNoticeOnWordOrFocusSwitch() async throws {
        let clock = VirtualClock(Date(timeIntervalSince1970: 1_760_800_000))
        let cooldownGate = AsyncTestGate()
        let transport = ScriptedContextualTransport { _, attempt in
            if attempt == 0 {
                return ScriptedContextualTransport.rateLimited429(retryAfterSeconds: 20)
            }
            return ScriptedContextualTransport.geminiContextualJSON(pos: "名", sense: "不該寫入的舊詞義")
        }
        let (appState, service, article) = try makeFixture(clock: clock, transport: transport)

        let controller = ReaderContextualSenseController(
            now: { clock.now },
            cooldownSleep: { _ in
                await cooldownGate.arriveAndWait()
                try Task.checkCancellation()
            },
            cooldownBufferSeconds: 0.1,
            minCooldownDelaySeconds: 0.01
        )

        let lookup1 = try service.lookupWord(surfaceForm: "schedules", preferProperNoun: false)
        let target1 = ContextualSenseTarget.lookup(
            articleId: article.id,
            focusIndex: 1,
            result: lookup1,
            isPhraseLookup: nil
        )

        controller.schedule(target: target1, appState: appState, skipModelId: nil, forceRefresh: false)
        await cooldownGate.waitForArrival()

        // Controller is now showing cooldown countdown and has an active cooldown retry task.
        guard case .coolingDown = controller.quotaNotice else {
            return XCTFail("Expected .coolingDown notice after 429, got \(controller.quotaNotice)")
        }
        XCTAssertTrue(controller.hasActiveTaskOrCooldown)

        // Rapidly switch to another word / focus unit -> cancelActiveRequest() must clear everything immediately.
        controller.cancelActiveRequest()
        XCTAssertEqual(controller.quotaNotice, .none)
        XCTAssertNil(controller.loadingKey)
        XCTAssertFalse(controller.hasActiveTaskOrCooldown)

        // Even after clock advances and the old cooldown sleep unblocks, the cancelled timer must NOT fire.
        clock.advance(by: 30)
        await cooldownGate.open()
        await Task.yield()

        XCTAssertEqual(transport.requestCount, 1, "Cancelled cooldown timer must not fire stale retry")
        XCTAssertEqual(controller.quotaNotice, .none)
        XCTAssertNil(controller.cache[target1.cacheKey])
    }

    func testRapidSwitchDuringInFlightRequestPreventsStaleSenseOrNoticeLeak() async throws {
        let clock = VirtualClock(Date(timeIntervalSince1970: 1_760_800_000))
        let inFlightGate = AsyncTestGate()
        let transport = ScriptedContextualTransport { request, _ in
            let body = request.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if body.contains("Target Word: schedules") {
                await inFlightGate.arriveAndWait()
                return ScriptedContextualTransport.geminiContextualJSON(pos: "名", sense: "舊詞排程")
            }
            return ScriptedContextualTransport.geminiContextualJSON(pos: "名", sense: "新詞指標")
        }
        let (appState, service, article) = try makeFixture(clock: clock, transport: transport)
        let controller = ReaderContextualSenseController(now: { clock.now })

        let lookup1 = try service.lookupWord(surfaceForm: "schedules", preferProperNoun: false)
        let target1 = ContextualSenseTarget.lookup(
            articleId: article.id,
            focusIndex: 1,
            result: lookup1,
            isPhraseLookup: nil
        )
        var currentFocus = 1
        var currentLemma = lookup1.lemma

        controller.schedule(
            target: target1,
            appState: appState,
            skipModelId: nil,
            forceRefresh: false,
            stillActive: { currentFocus == 1 && currentLemma == lookup1.lemma }
        )
        await inFlightGate.waitForArrival()
        XCTAssertEqual(controller.loadingKey, target1.cacheKey)

        // Switch focus unit & word while target1 is still in flight.
        let lookup2 = try service.lookupWord(surfaceForm: "metrics", preferProperNoun: false)
        let target2 = ContextualSenseTarget.lookup(
            articleId: article.id,
            focusIndex: 2,
            result: lookup2,
            isPhraseLookup: nil
        )
        currentFocus = 2
        currentLemma = lookup2.lemma

        controller.schedule(
            target: target2,
            appState: appState,
            skipModelId: nil,
            forceRefresh: false,
            stillActive: { currentFocus == 2 && currentLemma == lookup2.lemma }
        )
        await controller.awaitPendingTasks()

        // Release target1's slow response afterwards.
        await inFlightGate.open()
        await Task.yield()

        XCTAssertNil(controller.loadingKey)
        XCTAssertEqual(controller.quotaNotice, .none)
        XCTAssertEqual(controller.cache[target2.cacheKey]?.senseZh, "新詞指標")
        XCTAssertNil(controller.cache[target1.cacheKey], "Cancelled in-flight request must not leak into cache")
    }

    // MARK: - #189 Unified Manual Multi-Word Span ("多包一字") Quota & Retry Flow

    func testManualMultiWordSpanRetryShowsCooldownNoticeAndAutoRetriesAfterCooldown() async throws {
        let clock = VirtualClock(Date(timeIntervalSince1970: 1_760_800_000))
        let cooldownGate = AsyncTestGate()
        let transport = ScriptedContextualTransport { _, attempt in
            if attempt == 0 {
                return ScriptedContextualTransport.rateLimited429(retryAfterSeconds: 15)
            }
            return ScriptedContextualTransport.geminiContextualJSON(pos: "片", sense: "緊迫的發布")
        }
        let (appState, service, article) = try makeFixture(clock: clock, transport: transport)

        let controller = ReaderContextualSenseController(
            now: { clock.now },
            cooldownSleep: { _ in
                await cooldownGate.arriveAndWait()
                try Task.checkCancellation()
                clock.advance(by: 16)
            },
            cooldownBufferSeconds: 0.1,
            minCooldownDelaySeconds: 0.01
        )

        // Select "tight" and manually expand right ("多包一字") to "tight release".
        let tokens = service.tokenize(unit: article.focusUnits[1])
        let tightTok = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "tight" }))
        _ = appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: tokens, tokenId: tightTok.id)
        appState.expandReaderManualSelection(
            articleId: article.id,
            focusIndex: 1,
            tokens: tokens,
            direction: .right,
            debounceNanoseconds: 0
        )
        // Wait for initial debounced expand (attempt 0 -> 429 rate limited).
        await appState.manualExpandDebounceTask?.value

        let selection = try XCTUnwrap(appState.readerSelection)
        XCTAssertTrue(selection.isManualMultiWordSpan)
        XCTAssertEqual(selection.activeSpan.surfaceText, "tight release")
        XCTAssertNil(selection.manualContextualSense)

        let lookup = try service.lookupWord(surfaceForm: selection.activeSpan.surfaceText, preferProperNoun: false)

        // Now user clicks Retry on the manual multi-word span while model is in 429 cooldown!
        controller.retry(
            appState: appState,
            articleId: article.id,
            focusIndex: 1,
            lookup: lookup,
            selection: selection
        )
        await cooldownGate.waitForArrival()

        // Must immediately show Variant A cooldown notice instead of silently disappearing spinner.
        guard case .coolingDown(let retryAt) = controller.quotaNotice else {
            return XCTFail("Expected .coolingDown notice for manual multi-word span retry, got \(controller.quotaNotice)")
        }
        XCTAssertGreaterThan(retryAt, clock.now)
        XCTAssertEqual(transport.requestCount, 1, "Pre-check should avoid wasted network call during active cooldown")

        // Cooldown expires -> auto-retry fetches the sense and updates both cache & manualContextualSense!
        await cooldownGate.open()
        await controller.awaitPendingTasks()

        XCTAssertEqual(transport.requestCount, 2)
        XCTAssertEqual(controller.quotaNotice, .none)
        XCTAssertEqual(appState.readerSelection?.manualContextualSense?.senseZh, "緊迫的發布")
        XCTAssertEqual(
            controller.resolvedSense(
                for: 1,
                lookup: lookup,
                selection: appState.readerSelection,
                lookupHistoryDepth: 1,
                aiEnabled: true
            )?.senseZh,
            "緊迫的發布"
        )
    }

    func testManualMultiWordSpanRetryShowsDailyExhaustedNoticeWithoutExtraNetworkCall() async throws {
        let clock = VirtualClock(Date(timeIntervalSince1970: 1_760_800_000))
        let transport = ScriptedContextualTransport { _, _ in
            ScriptedContextualTransport.geminiContextualJSON(pos: "名", sense: "團隊")
        }
        let limitedModel = AIModelConfig(
            provider: .google,
            modelId: "gemini-2.5-flash",
            rpmLimit: 30,
            rpdLimit: 1
        )
        let (appState, service, article) = try makeFixture(clock: clock, transport: transport, model: limitedModel)

        // Consume the single daily quota slot (rpdLimit = 1).
        let firstSense = await appState.lookupContextualWordSenseWithAI(
            articleId: article.id,
            focusIndex: 1,
            surfaceForm: "Teams",
            lemma: "team"
        )
        XCTAssertNotNil(firstSense)
        XCTAssertEqual(transport.requestCount, 1)

        // Now tap "tight" and manually expand ("多包一字") to "tight release".
        let tokens = service.tokenize(unit: article.focusUnits[1])
        let tightTok = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "tight" }))
        _ = appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: tokens, tokenId: tightTok.id)
        appState.expandReaderManualSelection(
            articleId: article.id,
            focusIndex: 1,
            tokens: tokens,
            direction: .right,
            debounceNanoseconds: 0
        )

        let selection = try XCTUnwrap(appState.readerSelection)
        XCTAssertTrue(selection.isManualMultiWordSpan)
        XCTAssertFalse(selection.isManualExpandPending, "Daily exhausted expansion must not hang in pending spinner")

        let lookup = try service.lookupWord(surfaceForm: selection.activeSpan.surfaceText, preferProperNoun: false)
        let controller = ReaderContextualSenseController(now: { clock.now })

        // 1. Initial precheck notice when manual expand is blocked by daily exhaustion
        let target = ContextualSenseTarget.manualSpan(
            articleId: article.id,
            focusIndex: 1,
            lookup: lookup,
            selection: selection
        )
        controller.handlePrecheckNoticeIfBlocked(for: target, appState: appState)
        XCTAssertEqual(controller.quotaNotice, .dailyExhausted)
        XCTAssertEqual(transport.requestCount, 1)

        // 2. Clicking Retry on the manual multi-word span also surfaces .dailyExhausted without wasting calls
        controller.retry(
            appState: appState,
            articleId: article.id,
            focusIndex: 1,
            lookup: lookup,
            selection: selection
        )
        await controller.awaitPendingTasks()
        XCTAssertEqual(controller.quotaNotice, .dailyExhausted)
        XCTAssertEqual(transport.requestCount, 1)
    }

    func testManualMultiWordSpanInitialExpandDuringRPMLimitShowsCooldownAndAutoRetries() async throws {
        let clock = VirtualClock(Date(timeIntervalSince1970: 1_760_800_000))
        let cooldownGate = AsyncTestGate()
        let transport = ScriptedContextualTransport { _, attempt in
            if attempt == 0 {
                return ScriptedContextualTransport.geminiContextualJSON(pos: "名", sense: "團隊", totalTokens: 4000)
            }
            return ScriptedContextualTransport.geminiContextualJSON(pos: "片", sense: "緊迫發布", totalTokens: 60)
        }
        // TPM = 4200: 1st request uses 4000 tokens, so a subsequent 500-token estimate triggers TPM sliding-window cooldown.
        let tpmLimitedModel = AIModelConfig(
            provider: .google,
            modelId: "gemini-2.5-flash",
            rpmLimit: 30,
            tpmLimit: 4200,
            rpdLimit: 100
        )
        let (appState, service, article) = try makeFixture(clock: clock, transport: transport, model: tpmLimitedModel)

        // Saturate TPM window with 1st request.
        let first = await appState.lookupContextualWordSenseWithAI(
            articleId: article.id,
            focusIndex: 1,
            surfaceForm: "Teams",
            lemma: "team"
        )
        XCTAssertNotNil(first)
        XCTAssertEqual(transport.requestCount, 1)

        let controller = ReaderContextualSenseController(
            now: { clock.now },
            cooldownSleep: { _ in
                await cooldownGate.arriveAndWait()
                try Task.checkCancellation()
                clock.advance(by: 61)
            },
            cooldownBufferSeconds: 0.1,
            minCooldownDelaySeconds: 0.01
        )

        // Tap "tight" and manually expand ("多包一字") to "tight release" while TPM window is saturated.
        let tokens = service.tokenize(unit: article.focusUnits[1])
        let tightTok = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "tight" }))
        _ = appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: tokens, tokenId: tightTok.id)
        appState.expandReaderManualSelection(
            articleId: article.id,
            focusIndex: 1,
            tokens: tokens,
            direction: .right,
            debounceNanoseconds: 0
        )

        let selection = try XCTUnwrap(appState.readerSelection)
        XCTAssertTrue(selection.isManualMultiWordSpan)
        XCTAssertFalse(selection.isManualExpandPending, "TPM cooldown should surface notice rather than spinning blindly")

        let lookup = try service.lookupWord(surfaceForm: selection.activeSpan.surfaceText, preferProperNoun: false)
        let target = ContextualSenseTarget.manualSpan(
            articleId: article.id,
            focusIndex: 1,
            lookup: lookup,
            selection: selection
        )
        controller.handlePrecheckNoticeIfBlocked(for: target, appState: appState)
        await cooldownGate.waitForArrival()

        guard case .coolingDown = controller.quotaNotice else {
            return XCTFail("Expected .coolingDown notice during TPM saturation, got \(controller.quotaNotice)")
        }

        // Release cooldown timer -> auto-retry fetches manual span sense and clears notice.
        await cooldownGate.open()
        await controller.awaitPendingTasks()

        XCTAssertEqual(transport.requestCount, 2)
        XCTAssertEqual(controller.quotaNotice, .none)
        XCTAssertEqual(appState.readerSelection?.manualContextualSense?.senseZh, "緊迫發布")
    }

    func testManualMultiWordSpanRetryShowsFailureNoticeOnNonQuotaError() async throws {
        let clock = VirtualClock(Date(timeIntervalSince1970: 1_760_800_000))
        let transport = ScriptedContextualTransport { _, _ in
            ScriptedContextualTransport.thoughtOnlyEmptyResponse()
        }
        let (appState, service, article) = try makeFixture(clock: clock, transport: transport)

        let tokens = service.tokenize(unit: article.focusUnits[1])
        let tightTok = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "tight" }))
        _ = appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: tokens, tokenId: tightTok.id)
        appState.expandReaderManualSelection(
            articleId: article.id,
            focusIndex: 1,
            tokens: tokens,
            direction: .right,
            debounceNanoseconds: 0
        )
        await appState.manualExpandDebounceTask?.value

        let selection = try XCTUnwrap(appState.readerSelection)
        let lookup = try service.lookupWord(surfaceForm: selection.activeSpan.surfaceText, preferProperNoun: false)
        let controller = ReaderContextualSenseController(now: { clock.now })

        controller.retry(
            appState: appState,
            articleId: article.id,
            focusIndex: 1,
            lookup: lookup,
            selection: selection
        )
        await controller.awaitPendingTasks()

        XCTAssertEqual(controller.quotaNotice, .failed(reason: "模型回傳內容為空"))
    }

    func testResolvedSenseReturnsNilForManualContextualSenseWhenLookupHistoryDepthExceedsOne() throws {
        let clock = VirtualClock(Date(timeIntervalSince1970: 1_760_800_000))
        let transport = ScriptedContextualTransport { _, _ in
            ScriptedContextualTransport.geminiContextualJSON(pos: "名", sense: "緊迫發布")
        }
        let (appState, service, article) = try makeFixture(clock: clock, transport: transport)
        let tokens = service.tokenize(unit: article.focusUnits[1])
        let tightTok = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "tight" }))
        _ = appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: tokens, tokenId: tightTok.id)
        appState.expandReaderManualSelection(
            articleId: article.id,
            focusIndex: 1,
            tokens: tokens,
            direction: .right,
            debounceNanoseconds: 0
        )

        var selection = try XCTUnwrap(appState.readerSelection)
        selection.manualContextualSense = ContextualWordSense(
            id: "manual-1",
            articleId: article.id,
            focusIndex: 1,
            lemma: selection.activeSpan.matchedLemma,
            pos: "片",
            senseZh: "緊迫發布",
            provider: "google",
            modelId: "gemini-2.5-flash",
            matchKind: .newSense,
            matchedDefinitionIndex: nil,
            fallbackPhrase: nil
        )
        let lookup = try service.lookupWord(surfaceForm: "release", preferProperNoun: false)
        let controller = ReaderContextualSenseController(now: { clock.now })

        // At root depth (<= 1), manualContextualSense is shown.
        XCTAssertEqual(
            controller.resolvedSense(
                for: 1,
                lookup: lookup,
                selection: selection,
                lookupHistoryDepth: 1,
                aiEnabled: true
            )?.senseZh,
            "緊迫發布"
        )

        // During chained lookup (depth > 1), manualContextualSense must NOT leak into the chained entry.
        XCTAssertNil(
            controller.resolvedSense(
                for: 1,
                lookup: lookup,
                selection: selection,
                lookupHistoryDepth: 2,
                aiEnabled: true
            )
        )
    }
}
