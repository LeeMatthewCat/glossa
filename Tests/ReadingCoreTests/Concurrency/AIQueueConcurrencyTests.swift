import Foundation
import XCTest
@testable import ReadingCore

// MARK: - Private Synchronization Helpers

private actor AsyncBarrier {
    private let targetCount: Int
    private var arrivedCount = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(count: Int) {
        self.targetCount = max(1, count)
    }

    func arriveAndWait() async {
        arrivedCount += 1
        if arrivedCount >= targetCount {
            let pending = waiters
            waiters.removeAll()
            for continuation in pending {
                continuation.resume()
            }
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }
}

private actor AsyncSignalGate {
    private var arrivalCount = 0
    private var arrivalWaiters: [(target: Int, continuation: CheckedContinuation<Void, Never>)] = []
    private var isOpen = false
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    func enterAndWaitUntilOpen() async {
        arrivalCount += 1
        let ready = arrivalWaiters.filter { arrivalCount >= $0.target }
        arrivalWaiters.removeAll { arrivalCount >= $0.target }
        for item in ready {
            item.continuation.resume()
        }
        if isOpen { return }
        await withCheckedContinuation { continuation in
            releaseWaiters.append(continuation)
        }
    }

    func waitForArrivals(_ count: Int) async {
        if arrivalCount >= count { return }
        await withCheckedContinuation { continuation in
            arrivalWaiters.append((count, continuation))
        }
    }

    func open() {
        isOpen = true
        let pending = releaseWaiters
        releaseWaiters.removeAll()
        for continuation in pending {
            continuation.resume()
        }
    }
}

private final class ConcurrentClock: @unchecked Sendable {
    private let lock = NSLock()
    private var _now: Date

    init(_ initial: Date) {
        self._now = initial
    }

    var now: Date {
        get { lock.withLock { _now } }
        set { lock.withLock { _now = newValue } }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock { _now = _now.addingTimeInterval(seconds) }
    }
}

private final class ConcurrentAITransport: AIHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _urls: [String] = []
    private let handler: @Sendable (URLRequest) async throws -> AIHTTPResponse

    init(handler: @escaping @Sendable (URLRequest) async throws -> AIHTTPResponse) {
        self.handler = handler
    }

    var requestedURLs: [String] {
        lock.withLock { _urls }
    }

    func requestCount(matching substring: String) -> Int {
        lock.withLock { _urls.filter { $0.contains(substring) }.count }
    }

    func send(_ request: URLRequest) async throws -> AIHTTPResponse {
        lock.withLock { _urls.append(request.url?.absoluteString ?? "") }
        return try await handler(request)
    }
}

// MARK: - AI Priority Queue Concurrency Tests (#76)

final class AIQueueConcurrencyTests: XCTestCase {

    /// 同時派發多筆 AI 請求，第一批並發撞上 429 限流冷卻後自動遞補備用模型，
    /// 驗證冷卻狀態、後續跳過主模型與總每日額度計數完全一致。
    func testConcurrent429CooldownFailoverAndExactQuotaAccounting() async throws {
        let clock = ConcurrentClock(Date(timeIntervalSince1970: 1_760_100_000))
        let firstWaveCount = 12
        let barrier = AsyncBarrier(count: firstWaveCount)

        let transport = ConcurrentAITransport { req in
            let url = req.url?.absoluteString ?? ""
            if url.contains("primary-model") {
                // Hold the initial concurrent burst so all workers collide on primary-model simultaneously.
                await barrier.arriveAndWait()
                return AIHTTPResponse(
                    statusCode: 429,
                    data: Data(#"{"error":{"message":"Quota exceeded"}}"#.utf8),
                    headers: ["Retry-After": "60"]
                )
            }
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"backup-ok"}]}}],"usageMetadata":{"totalTokenCount":25}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        let orchestrator = AIQueueOrchestrator(
            transport: transport,
            keyStore: keyStore,
            now: { clock.now },
            retrySleep: { _ in }
        )
        let primary = AIModelConfig(provider: .google, modelId: "primary-model")
        let backup = AIModelConfig(provider: .google, modelId: "backup-model")
        let config = AISettingsConfig(queue: [primary, backup])

        let wave1Results = try await withThrowingTaskGroup(of: AITextGenerationResponse.self) { group in
            for i in 0..<firstWaveCount {
                group.addTask {
                    try await orchestrator.executeTextTask(config: config) { _ in
                        ("sys", "wave1-\(i)", 25)
                    }
                }
            }
            var collected: [AITextGenerationResponse] = []
            for try await res in group {
                collected.append(res)
            }
            return collected
        }

        XCTAssertEqual(wave1Results.count, firstWaveCount)
        XCTAssertTrue(wave1Results.allSatisfy { $0.modelId == "backup-model" && $0.text == "backup-ok" })
        XCTAssertTrue(orchestrator.runtimeStatus(for: primary).isInCooldown(at: clock.now))
        XCTAssertEqual(orchestrator.runtimeStatus(for: primary).usedToday, 0)
        XCTAssertEqual(orchestrator.runtimeStatus(for: backup).usedToday, firstWaveCount)

        // Second concurrent wave while primary is in cooldown must skip primary completely.
        clock.advance(by: 15)
        let primaryHitsBeforeWave2 = transport.requestCount(matching: "primary-model")
        let secondWaveCount = 8

        let wave2Results = try await withThrowingTaskGroup(of: AITextGenerationResponse.self) { group in
            for i in 0..<secondWaveCount {
                group.addTask {
                    try await orchestrator.executeTextTask(config: config) { _ in
                        ("sys", "wave2-\(i)", 25)
                    }
                }
            }
            var collected: [AITextGenerationResponse] = []
            for try await res in group {
                collected.append(res)
            }
            return collected
        }

        XCTAssertEqual(wave2Results.count, secondWaveCount)
        XCTAssertEqual(
            transport.requestCount(matching: "primary-model"),
            primaryHitsBeforeWave2,
            "Workers during cooldown window must skip primary model without hitting transport"
        )
        XCTAssertEqual(orchestrator.runtimeStatus(for: backup).usedToday, firstWaveCount + secondWaveCount)
    }

    /// 多筆並發請求同時收到同一供應商的 HTTP 403 無效金鑰回應時，
    /// 僅能回報一次 `newlyInvalidProviders`（單次 Toast 保證），且全部安全遞補至下一供應商。
    func testConcurrentInvalidAPIKeyReportsSingleToastAndFailsOverCleanly() async throws {
        let workerCount = 10
        let barrier = AsyncBarrier(count: workerCount)

        let transport = ConcurrentAITransport { req in
            let url = req.url?.absoluteString ?? ""
            if url.contains("generativelanguage.googleapis.com") {
                await barrier.arriveAndWait()
                return AIHTTPResponse(
                    statusCode: 403,
                    data: Data(#"{"error":{"message":"API_KEY_INVALID"}}"#.utf8)
                )
            }
            let ok = #"{"choices":[{"message":{"content":"openai-fallback"}}],"usage":{"total_tokens":30}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-revoked", .openai: "sk-valid"])
        let orchestrator = AIQueueOrchestrator(transport: transport, keyStore: keyStore, retrySleep: { _ in })
        let config = AISettingsConfig(queue: [
            AIModelConfig(provider: .google, modelId: "gemma-4-31b-it"),
            AIModelConfig(provider: .google, modelId: "gemini-2.5-flash"),
            AIModelConfig(provider: .openai, modelId: "gpt-4o-mini")
        ])

        let responses = try await withThrowingTaskGroup(of: AITextGenerationResponse.self) { group in
            for i in 0..<workerCount {
                group.addTask {
                    try await orchestrator.executeTextTask(config: config) { _ in
                        ("sys", "req-\(i)", 30)
                    }
                }
            }
            var collected: [AITextGenerationResponse] = []
            for try await res in group {
                collected.append(res)
            }
            return collected
        }

        XCTAssertEqual(responses.count, workerCount)
        XCTAssertTrue(responses.allSatisfy { $0.provider == .openai && $0.modelId == "gpt-4o-mini" })
        XCTAssertTrue(orchestrator.isProviderAuthInvalid(.google))

        let toastWinners = responses.filter { $0.newlyInvalidProviders.contains(.google) }
        XCTAssertEqual(toastWinners.count, 1, "Exactly one concurrent task may report Google as newly invalid")
        XCTAssertEqual(orchestrator.runtimeStatus(for: config.queue[2]).usedToday, workerCount)
    }

    /// 高併發請求與即時額度狀態查詢並行執行，驗證執行緒安全與跨太平洋午夜後每日額度正確歸零。
    func testConcurrentExecutionsAndRuntimeStatusReadsMaintainConsistentQuotaCounters() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        let beforeMidnight = utcCal.date(from: DateComponents(year: 2026, month: 7, day: 2, hour: 6, minute: 59, second: 30))!
        let clock = ConcurrentClock(beforeMidnight)

        let transport = ConcurrentAITransport { _ in
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"ok"}]}}],"usageMetadata":{"totalTokenCount":20}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        let orchestrator = AIQueueOrchestrator(transport: transport, keyStore: keyStore, now: { clock.now }, retrySleep: { _ in })
        let model = AIModelConfig(provider: .google, modelId: "gemini-2.5-flash")
        let config = AISettingsConfig(queue: [model])

        let totalWrites = 24
        try await withThrowingTaskGroup(of: Void.self) { group in
            for i in 0..<totalWrites {
                group.addTask {
                    let res = try await orchestrator.executeTextTask(config: config) { _ in
                        ("sys", "batch-\(i)", 20)
                    }
                    XCTAssertEqual(res.text, "ok")
                }
                if i % 2 == 0 {
                    group.addTask {
                        let status = orchestrator.runtimeStatus(for: model)
                        XCTAssertGreaterThanOrEqual(status.usedToday, 0)
                        XCTAssertLessThanOrEqual(status.usedToday, totalWrites)
                        _ = orchestrator.hasAnyEligibleModel(in: config)
                    }
                }
            }
            try await group.waitForAll()
        }

        XCTAssertEqual(orchestrator.runtimeStatus(for: model).usedToday, totalWrites)

        // Advance past Pacific Time midnight -> usedToday resets cleanly to 0.
        clock.advance(by: 60)
        XCTAssertEqual(orchestrator.runtimeStatus(for: model).usedToday, 0)
    }

    /// 驗證已知併發競態：當多筆請求同時進入尚未完成回傳的主模型時，
    /// 由於 `canUseModel` 與 `recordSuccessUsage` 之間未先預扣在途名額，併發請求會全數穿過本地 RPM/RPD 上限。
    func testConcurrentRequestsRespectLocalRPMAndRPDCapsWithoutOvershoot() async throws {
        let clock = ConcurrentClock(Date(timeIntervalSince1970: 1_760_200_000))
        let totalTasks = 6
        let cap = 2
        let allRequestsGate = AsyncSignalGate()

        let transport = ConcurrentAITransport { req in
            let url = req.url?.absoluteString ?? ""
            await allRequestsGate.enterAndWaitUntilOpen()
            if url.contains("capped-primary") {
                let ok = #"{"candidates":[{"content":{"parts":[{"text":"from-primary"}]}}],"usageMetadata":{"totalTokenCount":40}}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"from-backup"}]}}],"usageMetadata":{"totalTokenCount":40}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        let orchestrator = AIQueueOrchestrator(transport: transport, keyStore: keyStore, now: { clock.now }, retrySleep: { _ in })
        let cappedPrimary = AIModelConfig(provider: .google, modelId: "capped-primary", rpmLimit: cap, rpdLimit: cap)
        let backup = AIModelConfig(provider: .google, modelId: "unlimited-backup")
        let config = AISettingsConfig(queue: [cappedPrimary, backup])

        let driver = Task {
            try await withThrowingTaskGroup(of: AITextGenerationResponse.self) { group in
                for i in 0..<totalTasks {
                    group.addTask {
                        try await orchestrator.executeTextTask(config: config) { _ in
                            ("sys", "quota-race-\(i)", 40)
                        }
                    }
                }
                var out: [AITextGenerationResponse] = []
                for try await item in group { out.append(item) }
                return out
            }
        }

        // Wait until all concurrent requests have passed model selection and reached the transport.
        await allRequestsGate.waitForArrivals(totalTasks)
        await allRequestsGate.open()

        let results = try await driver.value
        XCTAssertEqual(results.count, totalTasks)
        XCTAssertEqual(
            orchestrator.runtimeStatus(for: cappedPrimary).usedToday + orchestrator.runtimeStatus(for: backup).usedToday,
            totalTasks,
            "Total accounted completions must match total tasks"
        )

        XCTExpectFailure("已知併發漏洞：AIQueueOrchestrator 在 await 網路請求前未預扣 RPM/RPD 在途額度，並發請求會突破本地上限（待修清單 #1）")
        XCTAssertLessThanOrEqual(
            orchestrator.runtimeStatus(for: cappedPrimary).usedToday,
            cap,
            "Primary model with rpmLimit=\(cap), rpdLimit=\(cap) should not exceed cap under concurrent dispatch"
        )
    }

    /// 驗證已知併發競態：任務 A 在太平洋時間午夜前進入佇列並於主模型等待 429，
    /// 期間跨過午夜且任務 B 已在新的一天累計備用模型額度；任務 A 接著用過期時間戳檢查備用模型時會誤將新日計數歸零。
    func testCrossPacificMidnightStaleTimestampFallbackDoesNotWipeNewDayRPDCount() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        // 2026-07-01 23:59:55 PDT == 2026-07-02 06:59:55 UTC
        let preMidnight = utcCal.date(from: DateComponents(year: 2026, month: 7, day: 2, hour: 6, minute: 59, second: 55))!
        let clock = ConcurrentClock(preMidnight)
        let task1PrimaryGate = AsyncSignalGate()

        let transport = ConcurrentAITransport { req in
            let url = req.url?.absoluteString ?? ""
            if url.contains("slow-primary") {
                await task1PrimaryGate.enterAndWaitUntilOpen()
                return AIHTTPResponse(
                    statusCode: 429,
                    data: Data(#"{"error":{"message":"Rate limited"}}"#.utf8),
                    headers: ["Retry-After": "60"]
                )
            }
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"backup-day2"}]}}],"usageMetadata":{"totalTokenCount":20}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        let orchestrator = AIQueueOrchestrator(transport: transport, keyStore: keyStore, now: { clock.now }, retrySleep: { _ in })
        let primary = AIModelConfig(provider: .google, modelId: "slow-primary")
        let backup = AIModelConfig(provider: .google, modelId: "shared-backup")
        let config = AISettingsConfig(queue: [primary, backup])

        // 1. Task 1 starts before PT midnight and blocks while calling slow-primary.
        let task1 = Task {
            try await orchestrator.executeTextTask(config: config) { _ in ("sys", "task1", 20) }
        }
        await task1PrimaryGate.waitForArrivals(1)

        // 2. Clock crosses PT midnight to 2026-07-02 00:00:05 PDT.
        clock.advance(by: 10)

        // 3. Task 2 runs on Day 2 (skipping primary) and increments backup's Day 2 usedToday to 1.
        let r2 = try await orchestrator.executeTextTask(config: config, skipModelId: primary.modelId) { _ in
            ("sys", "task2-day2", 20)
        }
        XCTAssertEqual(r2.modelId, backup.modelId)
        XCTAssertEqual(orchestrator.runtimeStatus(for: backup).usedToday, 1)

        // 4. Task 1 receives 429 from primary and falls back to backup on Day 2.
        await task1PrimaryGate.open()
        let r1 = try await task1.value
        XCTAssertEqual(r1.modelId, backup.modelId)

        // Both Task 2 and Task 1 completed on Day 2, so Day 2 usedToday for backup must be 2.
        XCTExpectFailure("已知併發漏洞：executeTextTask 在迴圈前快取時間戳 now 且 pruneAndReset 以 != 比對日期，跨太平洋午夜遞補時會用舊日期誤把新日 RPD 歸零（待修清單 #2）")
        XCTAssertEqual(
            orchestrator.runtimeStatus(for: backup).usedToday,
            2,
            "Stale pre-midnight timestamp from Task 1 must not wipe Task 2's Day 2 RPD count"
        )
    }
}
