import Foundation
import XCTest
@testable import ReadingCore

final class MockAIHTTPTransport: AIHTTPTransport, @unchecked Sendable {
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
        let index = lock.withLock {
            _requests.append(request)
            return _requests.count - 1
        }
        return try await handler(request, index)
    }
}

final class AIOrchestratorTests: XCTestCase {

    // MARK: - #60 Dynamic Model Discovery & Error Handling

    func testDynamicModelDiscoveryParsesGoogleAndOpenAIAndSurfacesInvalidKeyChineseError() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            let url = req.url?.absoluteString ?? ""
            if url.contains("generativelanguage.googleapis.com") {
                if req.value(forHTTPHeaderField: "x-goog-api-key") == "BAD_KEY" {
                    let body = #"{"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT","details":[{"reason":"API_KEY_INVALID"}]}}"#
                    return AIHTTPResponse(statusCode: 400, data: Data(body.utf8))
                }
                let body = """
                {
                  "models": [
                    { "name": "models/gemma-4-31b-it", "displayName": "Gemma 4 31B", "inputTokenLimit": 131072, "supportedGenerationMethods": ["generateContent"] },
                    { "name": "models/gemini-3.5-flash-lite", "displayName": "Gemini 3.5 Flash-Lite", "inputTokenLimit": 1048576, "supportedGenerationMethods": ["generateContent"] },
                    { "name": "models/text-embedding-004", "displayName": "Embedding", "inputTokenLimit": 2048, "supportedGenerationMethods": ["embedContent"] }
                  ]
                }
                """
                return AIHTTPResponse(statusCode: 200, data: Data(body.utf8))
            }
            if url.contains("api.openai.com") {
                let body = """
                {
                  "data": [
                    { "id": "gpt-4o-mini", "context_window": 128000 }
                  ]
                }
                """
                return AIHTTPResponse(statusCode: 200, data: Data(body.utf8))
            }
            return AIHTTPResponse(statusCode: 404, data: Data())
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-good", .openai: "sk-good"])
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: keyStore
        )

        // 1. Google discovery filters to generateContent models & parses inputTokenLimit
        let googleModels = try await service.discoverAIModels(provider: .google)
        XCTAssertEqual(googleModels.map(\.id), ["gemma-4-31b-it", "gemini-3.5-flash-lite"])
        XCTAssertEqual(googleModels[0].inputTokenLimit, 131_072)
        XCTAssertEqual(googleModels[0].formattedContextWindow, "131K")
        XCTAssertEqual(googleModels[1].formattedContextWindow, "1M")

        // 2. OpenAI discovery
        let openAIModels = try await service.discoverAIModels(provider: .openai)
        XCTAssertEqual(openAIModels.map(\.id), ["gpt-4o-mini"])
        XCTAssertEqual(openAIModels[0].inputTokenLimit, 128_000)

        // 3. Invalid key produces clear Chinese error
        do {
            _ = try await service.discoverAIModels(provider: .google, apiKeyOverride: "BAD_KEY")
            XCTFail("Expected invalidAPIKey error")
        } catch let error as AIError {
            guard case .invalidAPIKey(let provider, _) = error else {
                return XCTFail("Expected .invalidAPIKey, got \(error)")
            }
            XCTAssertEqual(provider, .google)
            XCTAssertTrue(error.localizedDescription.contains("API Key 無效"))
        }
    }

    // MARK: - #60 Backup Isolation (API Keys Never Enter SQLite Backup)

    func testSQLiteBackupNeverContainsAPIKeys() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ai-backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbPath = dir.appendingPathComponent("user.sqlite").path
        let backupURL = dir.appendingPathComponent("backup.sqlite")
        let secretGoogleKey = "AIzaSy-SUPER-SECRET-DO-NOT-LEAK-9988"
        let secretOpenAIKey = "sk-proj-SUPER-SECRET-OPENAI-7766"

        let keyStore = InMemoryAPIKeyStore()
        let service = try ReadingService(userDBPath: dbPath, apiKeyStore: keyStore)
        try service.setAPIKey(secretGoogleKey, for: .google)
        try service.setAPIKey(secretOpenAIKey, for: .openai)
        try service.saveAISettingsConfig(
            AISettingsConfig(
                queue: [
                    AIModelConfig(provider: .google, modelId: "gemma-4-31b-it", inputTokenLimit: 131_072, rpmLimit: 30, rpdLimit: 1500),
                    AIModelConfig(provider: .openai, modelId: "gpt-4o-mini", inputTokenLimit: 128_000)
                ],
                properNounDetectionMode: .geminiDecision1
            )
        )

        try service.exportBackup(to: backupURL)
        let rawBytes = try Data(contentsOf: backupURL)
        XCTAssertNil(rawBytes.range(of: Data(secretGoogleKey.utf8)), "Google API key must never appear in SQLite backup")
        XCTAssertNil(rawBytes.range(of: Data(secretOpenAIKey.utf8)), "OpenAI API key must never appear in SQLite backup")

        // Model queue config itself IS preserved in backup
        let restoredPath = dir.appendingPathComponent("restored.sqlite").path
        let restoredService = try ReadingService(userDBPath: restoredPath, apiKeyStore: InMemoryAPIKeyStore())
        try restoredService.importBackup(from: backupURL)
        let restoredConfig = try restoredService.getAISettingsConfig()
        XCTAssertEqual(restoredConfig.queue.map(\.modelId), ["gemma-4-31b-it", "gpt-4o-mini"])
        XCTAssertNil(try restoredService.apiKey(for: .google))
    }

    // MARK: - #60 Rate Limit (429) Cooldown & Automatic Fallback + Clock Expiry

    func testRateLimit429TriggersCooldownFallbackAndRecoversAfterClockAdvances() async throws {
        let clock = MutableClock(Date(timeIntervalSince1970: 1_760_000_000))
        let transport = MockAIHTTPTransport { req, _ in
            let url = req.url?.absoluteString ?? ""
            if url.contains("gemma-4-31b-it") {
                if clock.now.timeIntervalSince1970 < 1_760_000_050 {
                    return AIHTTPResponse(
                        statusCode: 429,
                        data: Data(#"{"error":{"message":"Quota exceeded"}}"#.utf8),
                        headers: ["Retry-After": "45"]
                    )
                }
                let ok = #"{"candidates":[{"content":{"parts":[{"text":"recovered-from-gemma"}]}}],"usageMetadata":{"totalTokenCount":40}}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"fallback-from-flash"}]}}],"usageMetadata":{"totalTokenCount":35}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-key"])
        let orchestrator = AIQueueOrchestrator(transport: transport, keyStore: keyStore, now: { clock.now })
        let config = AISettingsConfig(queue: [
            AIModelConfig(provider: .google, modelId: "gemma-4-31b-it"),
            AIModelConfig(provider: .google, modelId: "gemini-3.5-flash-lite")
        ])

        // 1st call: gemma hits 429 -> seamlessly falls back to gemini-3.5-flash-lite
        let r1 = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "user", 50) }
        XCTAssertEqual(r1.modelId, "gemini-3.5-flash-lite")
        XCTAssertEqual(r1.text, "fallback-from-flash")
        XCTAssertTrue(orchestrator.runtimeStatus(for: config.queue[0]).isInCooldown(at: clock.now))

        // 2nd call while still in cooldown (t+10s): skips gemma completely without sending HTTP request to it
        clock.advance(by: 10)
        let reqCountBefore = transport.requests.count
        let r2 = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "user", 50) }
        XCTAssertEqual(r2.modelId, "gemini-3.5-flash-lite")
        XCTAssertEqual(transport.requests.count - reqCountBefore, 1)

        // 3rd call after Retry-After expires (t+55s): gemma recovers and is selected first again
        clock.advance(by: 45)
        let r3 = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "user", 50) }
        XCTAssertEqual(r3.modelId, "gemma-4-31b-it")
        XCTAssertEqual(r3.text, "recovered-from-gemma")
    }

    // MARK: - #60 Invalid Key Suspends Same Provider, Falls Back to Next Provider, Single Toast, Auto-Resumes on Key Update

    func testInvalidKeySuspendsAllSameProviderModelsFallsBackToNextProviderAndResumesAfterKeyUpdate() async throws {
        let clock = MutableClock(Date(timeIntervalSince1970: 1_760_000_000))
        let transport = MockAIHTTPTransport { req, _ in
            let url = req.url?.absoluteString ?? ""
            if url.contains("generativelanguage.googleapis.com") {
                if req.value(forHTTPHeaderField: "x-goog-api-key") == "AIza-revoked" {
                    return AIHTTPResponse(statusCode: 403, data: Data(#"{"error":{"message":"API_KEY_INVALID"}}"#.utf8))
                }
                let ok = #"{"candidates":[{"content":{"parts":[{"text":"google-restored"}]}}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            if url.contains("api.openai.com") {
                let ok = #"{"choices":[{"message":{"content":"openai-fallback"}}],"usage":{"total_tokens":30}}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-revoked", .openai: "sk-valid"])
        let orchestrator = AIQueueOrchestrator(transport: transport, keyStore: keyStore, now: { clock.now })
        let config = AISettingsConfig(queue: [
            AIModelConfig(provider: .google, modelId: "gemma-4-31b-it"),
            AIModelConfig(provider: .google, modelId: "gemini-3.5-flash-lite"),
            AIModelConfig(provider: .openai, modelId: "gpt-4o-mini")
        ])

        // 1. First call: gemma returns 403 -> pauses Google provider -> skips gemini-3.5-flash-lite -> uses OpenAI
        let r1 = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "user", 40) }
        XCTAssertEqual(r1.provider, .openai)
        XCTAssertEqual(r1.modelId, "gpt-4o-mini")
        XCTAssertEqual(r1.newlyInvalidProviders, [.google])
        XCTAssertTrue(orchestrator.isProviderAuthInvalid(.google))
        // Verified: only 2 requests sent (gemma + openai), gemini-3.5-flash-lite was skipped!
        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertFalse(transport.requests.contains { ($0.url?.absoluteString ?? "").contains("gemini-3.5-flash-lite") })

        // 2. Second call: Google stays paused, NO repeated toast notification for Google
        let r2 = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "user", 40) }
        XCTAssertEqual(r2.provider, .openai)
        XCTAssertTrue(r2.newlyInvalidProviders.isEmpty)

        // 3. When all providers fail (OpenAI also invalid): single toast for OpenAI, then silent degradation
        try orchestrator.updateAPIKey(nil, for: .openai)
        do {
            _ = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "user", 40) }
            XCTFail("Expected noAvailableModel")
        } catch let error as AIError {
            guard case .noAvailableModel(let newlyInvalid) = error else {
                return XCTFail("Expected noAvailableModel, got \(error)")
            }
            XCTAssertTrue(newlyInvalid.isEmpty, "Google was already toasted earlier; no duplicate toast")
        }

        // 4. Updating Google API key automatically clears pause & resumes queue participation
        try orchestrator.updateAPIKey("AIza-new-valid", for: .google)
        XCTAssertFalse(orchestrator.isProviderAuthInvalid(.google))
        let r3 = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "user", 40) }
        XCTAssertEqual(r3.provider, .google)
        XCTAssertEqual(r3.modelId, "gemma-4-31b-it")
        XCTAssertEqual(r3.text, "google-restored")
    }

    // MARK: - #60 Local RPM / TPM / RPD Limits & Pacific Time Midnight RPD Reset

    func testLocalRPMAndTPMCapsAndPacificTimeMidnightRPDReset() async throws {
        // 2026-07-01 23:59:30 PDT (America/Los_Angeles is UTC-7 in July -> 2026-07-02 06:59:30 UTC)
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        let beforePTMidnight = utcCal.date(from: DateComponents(year: 2026, month: 7, day: 2, hour: 6, minute: 59, second: 30))!
        let clock = MutableClock(beforePTMidnight)

        let transport = MockAIHTTPTransport { req, _ in
            let url = req.url?.absoluteString ?? ""
            let label = url.contains("gemma") ? "model-A" : "model-B"
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"\#(label)"}]}}],"usageMetadata":{"totalTokenCount":100}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-key"])
        let orchestrator = AIQueueOrchestrator(transport: transport, keyStore: keyStore, now: { clock.now })
        let config = AISettingsConfig(queue: [
            AIModelConfig(provider: .google, modelId: "gemma-4-31b-it", rpmLimit: 1, tpmLimit: 150, rpdLimit: 1),
            AIModelConfig(provider: .google, modelId: "gemini-3.5-flash-lite") // unlimited
        ])

        // 1st call at 23:59:30 PT uses model-A (usedToday = 1 == RPD cap 1)
        let r1 = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "user", 60) }
        XCTAssertEqual(r1.text, "model-A")
        XCTAssertEqual(orchestrator.runtimeStatus(for: config.queue[0]).usedToday, 1)

        // 2nd call 5s later (23:59:35 PT): model-A hit RPM/RPD -> routes to model-B
        clock.advance(by: 5)
        let r2 = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "user", 60) }
        XCTAssertEqual(r2.text, "model-B")

        // Advance 65s -> now 00:00:40 PT next day (both 60s RPM window AND PT midnight RPD reset!)
        clock.advance(by: 65)
        XCTAssertEqual(orchestrator.runtimeStatus(for: config.queue[0]).usedToday, 0)
        let r3 = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "user", 60) }
        XCTAssertEqual(r3.text, "model-A")
        XCTAssertEqual(orchestrator.runtimeStatus(for: config.queue[0]).usedToday, 1)
    }

    // MARK: - #60 Lowest Thinking Level Enforcement

    func testGenerateRequestLocksLowestThinkingLevel() throws {
        let client = AIProviderClient()

        let geminiReq = try client.buildGenerateRequest(
            provider: .google, modelId: "gemma-4-31b-it", apiKey: "k", customBaseURL: nil,
            systemPrompt: "sys", userPrompt: "hi", maxOutputTokens: 256, expectJSON: false
        )
        let geminiBody = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(geminiReq.httpBody)) as? [String: Any])
        let genCfg = try XCTUnwrap(geminiBody["generationConfig"] as? [String: Any])
        let thinkingCfg = try XCTUnwrap(genCfg["thinkingConfig"] as? [String: Any])
        XCTAssertEqual(thinkingCfg["thinkingLevel"] as? String, "minimal")

        let gemini25Req = try client.buildGenerateRequest(
            provider: .google, modelId: "gemini-2.5-flash", apiKey: "k", customBaseURL: nil,
            systemPrompt: "sys", userPrompt: "hi", maxOutputTokens: 256, expectJSON: false
        )
        let gemini25Body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(gemini25Req.httpBody)) as? [String: Any])
        let genCfg25 = try XCTUnwrap(gemini25Body["generationConfig"] as? [String: Any])
        let thinkingCfg25 = try XCTUnwrap(genCfg25["thinkingConfig"] as? [String: Any])
        XCTAssertEqual(thinkingCfg25["thinkingBudget"] as? Int, 0)

        // Non-thinking Google models must omit thinkingConfig so API does not reject with HTTP 400
        let nonThinkingReq = try client.buildGenerateRequest(
            provider: .google, modelId: "gemini-2.0-flash", apiKey: "k", customBaseURL: nil,
            systemPrompt: "sys", userPrompt: "hi", maxOutputTokens: 256, expectJSON: false
        )
        let nonThinkingBody = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(nonThinkingReq.httpBody)) as? [String: Any])
        let nonThinkingGenCfg = try XCTUnwrap(nonThinkingBody["generationConfig"] as? [String: Any])
        XCTAssertNil(nonThinkingGenCfg["thinkingConfig"])
    }

    // MARK: - Transient 503 / 5xx High-Demand Auto-Retry & Multi-Model Failover

    func testTransient503HighDemandRetriesAutomaticallyAndPrefersHealthyBackupFirst() async throws {
        // 1. Single-model queue hitting transient HTTP 503 high-demand spike -> auto-retries and succeeds
        let singleModelTransport = MockAIHTTPTransport { _, attempt in
            if attempt == 0 {
                let busy = #"{"error":{"code":503,"message":"This model is currently experiencing high demand. Spikes in demand are usually temporary. Please try again later.","status":"UNAVAILABLE"}}"#
                return AIHTTPResponse(statusCode: 503, data: Data(busy.utf8))
            }
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"AI 語境翻譯成功"}]}}],"usageMetadata":{"totalTokenCount":42}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-key"])
        let singleOrchestrator = AIQueueOrchestrator(
            transport: singleModelTransport,
            keyStore: keyStore,
            retrySleep: { _ in }
        )
        let singleConfig = AISettingsConfig(queue: [
            AIModelConfig(provider: .google, modelId: "gemma-4-26b-a4b-it")
        ])

        let recovered = try await singleOrchestrator.executeTextTask(config: singleConfig) { _ in ("sys", "user", 40) }
        XCTAssertEqual(recovered.text, "AI 語境翻譯成功")
        XCTAssertEqual(recovered.modelId, "gemma-4-26b-a4b-it")
        XCTAssertEqual(singleModelTransport.requests.count, 2, "Should retry once after transient 503 and succeed")

        // 2. Multi-model queue: Model A returns 503 -> immediately fails over to healthy Model B before retrying Model A
        let multiTransport = MockAIHTTPTransport { req, _ in
            let url = req.url?.absoluteString ?? ""
            if url.contains("gemma-4-26b-a4b-it") {
                return AIHTTPResponse(statusCode: 503, data: Data(#"{"error":{"message":"high demand"}}"#.utf8))
            }
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"backup-model-ok"}]}}]}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }
        let multiOrchestrator = AIQueueOrchestrator(
            transport: multiTransport,
            keyStore: keyStore,
            retrySleep: { _ in }
        )
        let multiConfig = AISettingsConfig(queue: [
            AIModelConfig(provider: .google, modelId: "gemma-4-26b-a4b-it"),
            AIModelConfig(provider: .google, modelId: "gemini-2.5-flash")
        ])
        let backupResult = try await multiOrchestrator.executeTextTask(config: multiConfig) { _ in ("sys", "user", 40) }
        XCTAssertEqual(backupResult.modelId, "gemini-2.5-flash")
        XCTAssertEqual(backupResult.text, "backup-model-ok")
        XCTAssertEqual(multiTransport.requests.count, 2, "Must try next model in queue before sleeping/retrying")

        // 3. Permanent HTTP 400 error must NOT be retried
        let badRequestTransport = MockAIHTTPTransport { _, _ in
            AIHTTPResponse(statusCode: 400, data: Data(#"{"error":{"message":"Invalid argument"}}"#.utf8))
        }
        let badReqOrchestrator = AIQueueOrchestrator(
            transport: badRequestTransport,
            keyStore: keyStore,
            retrySleep: { _ in }
        )
        do {
            _ = try await badReqOrchestrator.executeTextTask(config: singleConfig) { _ in ("sys", "user", 40) }
            XCTFail("Expected noAvailableModel for permanent 400")
        } catch let error as AIError {
            guard case .noAvailableModel = error else {
                return XCTFail("Expected noAvailableModel, got \(error)")
            }
        }
        XCTAssertEqual(badRequestTransport.requests.count, 1, "Permanent 400 errors must not waste retries")
    }

    // MARK: - #82 RPM Safety Buffer, RPD Full Use, Auto-Wait Retry & Primary Recovery

    func testRPMSafetyBufferReservesOneSlotAboveOneAndAllowsFullRPD() async throws {
        let clock = MutableClock(Date(timeIntervalSince1970: 1_760_300_000))
        let transport = MockAIHTTPTransport { req, _ in
            let url = req.url?.absoluteString ?? ""
            let label = url.contains("primary-model") ? "primary" : "backup"
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"\#(label)"}]}}],"usageMetadata":{"totalTokenCount":10}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-key"])
        let orchestrator = AIQueueOrchestrator(transport: transport, keyStore: keyStore, now: { clock.now }, retrySleep: { _ in })

        // 1. rpmLimit = 20 -> effective 19 calls on primary, 20th routes to backup
        let primary20 = AIModelConfig(provider: .google, modelId: "primary-model", rpmLimit: 20)
        let backup = AIModelConfig(provider: .google, modelId: "backup-model")
        let config20 = AISettingsConfig(queue: [primary20, backup])

        for i in 1...19 {
            let res = try await orchestrator.executeTextTask(config: config20) { _ in ("sys", "call-\(i)", 10) }
            XCTAssertEqual(res.modelId, "primary-model", "第 \(i) 次呼叫應留在主模型（有效 RPM 上限 19）")
        }
        let twentieth = try await orchestrator.executeTextTask(config: config20) { _ in ("sys", "call-20", 10) }
        XCTAssertEqual(twentieth.modelId, "backup-model", "第 20 次呼叫達安全緩衝上限 19，應自動遞補至備用模型")

        // 2. Primary recovers after 60s window expires -> subsequent call returns to primary first
        clock.advance(by: 61)
        let recovered = try await orchestrator.executeTextTask(config: config20) { _ in ("sys", "call-21", 10) }
        XCTAssertEqual(recovered.modelId, "primary-model", "主模型分鐘視窗釋出後，後續請求應自動優先回到主模型")

        // 3. rpmLimit = 1 stays at 1 (not 0), and rpdLimit = 4 uses all 4 without buffer
        let rpdOrchestrator = AIQueueOrchestrator(transport: transport, keyStore: keyStore, now: { clock.now }, retrySleep: { _ in })
        let rpdPrimary = AIModelConfig(provider: .google, modelId: "primary-model", rpmLimit: 1, rpdLimit: 4)
        let rpdConfig = AISettingsConfig(queue: [rpdPrimary, backup])

        for dayCall in 1...4 {
            let res = try await rpdOrchestrator.executeTextTask(config: rpdConfig) { _ in ("sys", "rpd-\(dayCall)", 10) }
            XCTAssertEqual(res.modelId, "primary-model", "RPD 設為 4 且每次跨分鐘時，第 \(dayCall) 次都應可用主模型")
            clock.advance(by: 61)
        }
        XCTAssertEqual(rpdOrchestrator.runtimeStatus(for: rpdPrimary).usedToday, 4)
        let fifth = try await rpdOrchestrator.executeTextTask(config: rpdConfig) { _ in ("sys", "rpd-5", 10) }
        XCTAssertEqual(fifth.modelId, "backup-model", "RPD 4/4 用滿後第 5 次應遞補備用模型")
    }

    func testSingleModelRPMCapWaitsForNextMinuteWindowAndRespectsCancellation() async throws {
        let clock = MutableClock(Date(timeIntervalSince1970: 1_760_400_000))
        let transport = MockAIHTTPTransport { _, _ in
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"rpm-ok"}]}}],"usageMetadata":{"totalTokenCount":10}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }
        let recordedSleepNs = LockedBox<[UInt64]>([])

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-key"])
        let orchestrator = AIQueueOrchestrator(
            transport: transport,
            keyStore: keyStore,
            now: { clock.now },
            retrySleep: { ns in
                recordedSleepNs.withLock { $0.append(ns) }
                try Task.checkCancellation()
                clock.advance(by: Double(ns) / 1_000_000_000.0)
            }
        )
        let singleModel = AIModelConfig(provider: .google, modelId: "single-rpm-model", rpmLimit: 2)
        let config = AISettingsConfig(queue: [singleModel])

        // 1st call consumes effective RPM 1 immediately without sleeping.
        let r1 = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "u1", 10) }
        XCTAssertEqual(r1.text, "rpm-ok")
        XCTAssertTrue(recordedSleepNs.value.isEmpty)

        // 2nd call hits RPM cap -> waits for next minute window -> auto-retries and succeeds.
        clock.advance(by: 15)
        let r2 = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "u2", 10) }
        XCTAssertEqual(r2.text, "rpm-ok")
        let sleeps = recordedSleepNs.value
        XCTAssertEqual(sleeps.count, 1)
        XCTAssertGreaterThanOrEqual(Double(sleeps[0]) / 1_000_000_000.0, 45.0)
        XCTAssertEqual(orchestrator.runtimeStatus(for: singleModel).usedToday, 2)

        // 3rd call while RPM is capped respects cancellation during wait.
        let cancelOrchestrator = AIQueueOrchestrator(
            transport: transport,
            keyStore: keyStore,
            now: { clock.now },
            retrySleep: { _ in
                try await Task.sleep(nanoseconds: 10_000_000_000)
            }
        )
        _ = try await cancelOrchestrator.executeTextTask(config: config) { _ in ("sys", "pre-cancel", 10) }
        let waitTask = Task {
            try await cancelOrchestrator.executeTextTask(config: config) { _ in ("sys", "cancelled-wait", 10) }
        }
        try await Task.sleep(nanoseconds: 30_000_000)
        waitTask.cancel()
        do {
            _ = try await waitTask.value
            XCTFail("Expected CancellationError while waiting for RPM window")
        } catch is CancellationError {
            // Expected
        }
        XCTAssertEqual(cancelOrchestrator.runtimeStatus(for: singleModel).usedToday, 1, "取消的補呼叫不應增加當日額度")
    }

    func testAllModelsRPDExhaustedExitsWithoutWaitingAndRecoversNextPacificDay() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        // 2026-07-01 23:55:00 PDT == 2026-07-02 06:55:00 UTC
        let clock = MutableClock(utcCal.date(from: DateComponents(year: 2026, month: 7, day: 2, hour: 6, minute: 55, second: 0))!)
        let sleepCount = LockedBox(0)

        let transport = MockAIHTTPTransport { _, _ in
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"rpd-ok"}]}}],"usageMetadata":{"totalTokenCount":15}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-key"])
        let orchestrator = AIQueueOrchestrator(
            transport: transport,
            keyStore: keyStore,
            now: { clock.now },
            retrySleep: { _ in
                sleepCount.withLock { $0 += 1 }
            }
        )
        let model = AIModelConfig(provider: .google, modelId: "daily-capped-model", rpdLimit: 2)
        let config = AISettingsConfig(queue: [model])

        _ = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "d1", 15) }
        _ = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "d2", 15) }
        XCTAssertEqual(orchestrator.runtimeStatus(for: model).usedToday, 2)
        XCTAssertFalse(orchestrator.hasAnyEligibleModel(in: config))

        // 3rd call on same Pacific day exits immediately without waiting.
        do {
            _ = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "d3", 15) }
            XCTFail("Expected noAvailableModel when all models exhausted RPD")
        } catch let error as AIError {
            guard case .noAvailableModel = error else {
                return XCTFail("Expected noAvailableModel, got \(error)")
            }
        }
        XCTAssertEqual(sleepCount.value, 0, "RPD 用完不可原地空等")

        // Advance past Pacific midnight -> next user-triggered call automatically succeeds.
        clock.advance(by: 6 * 60)
        XCTAssertTrue(orchestrator.hasAnyEligibleModel(in: config))
        let nextDayRes = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "next-day", 15) }
        XCTAssertEqual(nextDayRes.text, "rpd-ok")
        XCTAssertEqual(orchestrator.runtimeStatus(for: model).usedToday, 1)
    }

    func testReservationRefundsOnNetworkFailureAndInvalidKey() async throws {
        let clock = MutableClock(Date(timeIntervalSince1970: 1_760_500_000))
        let attempts = LockedBox(0)
        let transport = MockAIHTTPTransport { _, _ in
            let n = attempts.withLock { count -> Int in
                count += 1
                return count
            }
            if n == 1 {
                return AIHTTPResponse(statusCode: 400, data: Data(#"{"error":{"message":"Bad Request"}}"#.utf8))
            }
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"recovered"}]}}],"usageMetadata":{"totalTokenCount":20}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-key"])
        let orchestrator = AIQueueOrchestrator(transport: transport, keyStore: keyStore, now: { clock.now }, retrySleep: { _ in })
        let model = AIModelConfig(provider: .google, modelId: "refund-model", rpmLimit: 1, rpdLimit: 1)
        let config = AISettingsConfig(queue: [model])

        // 1st call fails with 400 -> reservation must be refunded so both RPM and RPD remain available.
        do {
            _ = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "fail", 20) }
            XCTFail("Expected noAvailableModel")
        } catch {
            // Expected
        }
        XCTAssertEqual(orchestrator.runtimeStatus(for: model).usedToday, 0)

        // 2nd call within the same second succeeds because failed reservation was refunded.
        let ok = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "ok", 20) }
        XCTAssertEqual(ok.text, "recovered")
        XCTAssertEqual(orchestrator.runtimeStatus(for: model).usedToday, 1)
    }

    func testPermanentPrimaryUnavailableDoesNotSendExtraBackupRetryAfter503Exhaustion() async throws {
        let clock = MutableClock(Date(timeIntervalSince1970: 1_760_600_000))
        let backupHits = LockedBox(0)
        let transport = MockAIHTTPTransport { req, _ in
            let url = req.url?.absoluteString ?? ""
            if url.contains("backup-503-model") {
                backupHits.withLock { $0 += 1 }
                return AIHTTPResponse(statusCode: 503, data: Data(#"{"error":{"message":"overloaded"}}"#.utf8))
            }
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"primary-ok"}]}}],"usageMetadata":{"totalTokenCount":10}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-key"])
        let orchestrator = AIQueueOrchestrator(
            transport: transport,
            keyStore: keyStore,
            now: { clock.now },
            retrySleep: { ns in
                clock.advance(by: Double(ns) / 1_000_000_000.0)
            }
        )
        let primary = AIModelConfig(provider: .google, modelId: "primary-rpd1", rpdLimit: 1)
        let backup = AIModelConfig(provider: .google, modelId: "backup-503-model")
        let config = AISettingsConfig(queue: [primary, backup])

        // Exhaust primary's RPD (1/1) so primary is permanently unavailable for the rest of the day.
        let first = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "consume-rpd", 10) }
        XCTAssertEqual(first.modelId, "primary-rpd1")

        // Next call: primary is permanently unavailable, backup returns 503 on every attempt.
        // Backup should be attempted 1 initial + transientRetryDelaysNs.count retries, with NO extra reset attempt.
        do {
            _ = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "trigger-503", 10) }
            XCTFail("Expected noAvailableModel when primary RPD is full and backup keeps returning 503")
        } catch let error as AIError {
            guard case .noAvailableModel = error else {
                return XCTFail("Expected noAvailableModel, got \(error)")
            }
        }
        let expectedAttempts = 1 + AIQueueOrchestrator.transientRetryDelaysNs.count
        XCTAssertEqual(
            backupHits.value,
            expectedAttempts,
            "備用模型在 503 重試次數用盡後，不可因重置候選清單而多送額外無意義請求"
        )
    }

    func testSingleRequestSpanningPacificMidnightIsNotDoubleCountedAcrossBothDays() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        // 2026-07-01 23:59:58 PDT == 2026-07-02 06:59:58 UTC
        let beforeMidnight = utcCal.date(from: DateComponents(year: 2026, month: 7, day: 2, hour: 6, minute: 59, second: 58))!
        let clock = MutableClock(beforeMidnight)
        let transport = MockAIHTTPTransport { _, attempt in
            if attempt == 0 {
                // Simulate in-flight request crossing Pacific midnight (+5s -> 2026-07-02 00:00:03 PDT).
                clock.advance(by: 5)
            }
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"midnight-ok"}]}}],"usageMetadata":{"totalTokenCount":12}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-key"])
        let orchestrator = AIQueueOrchestrator(
            transport: transport,
            keyStore: keyStore,
            now: { clock.now },
            retrySleep: { _ in }
        )
        let model = AIModelConfig(provider: .google, modelId: "midnight-model", rpdLimit: 1)
        let config = AISettingsConfig(queue: [model])

        // 1. Request reserved on Day 1 (23:59:58 PDT), completed on Day 2 (00:00:03 PDT).
        let res = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "spanning", 12) }
        XCTAssertEqual(res.text, "midnight-ok")

        // 2. Day 2's quota must NOT have been charged for the Day-1-reserved request.
        XCTAssertEqual(
            orchestrator.runtimeStatus(for: model).usedToday,
            0,
            "跨太平洋午夜完成的單筆請求不應同時計入隔日額度"
        )

        // 3. Day 2 still has its full rpdLimit = 1 available.
        let day2Res = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "day2", 12) }
        XCTAssertEqual(day2Res.text, "midnight-ok")
        XCTAssertEqual(orchestrator.runtimeStatus(for: model).usedToday, 1)
    }

    // MARK: - Google Thought Part Filtering, TPM Sliding-Window Wait & Queue Availability Status

    func testGoogleResponseDecodingFiltersOutThoughtPartsAndRejectsThoughtOnlyPayload() async throws {
        let client = AIProviderClient()
        let mixedTransport = MockAIHTTPTransport { _, _ in
            let body = """
            {
              "candidates": [
                {
                  "content": {
                    "parts": [
                      { "thought": true, "text": "Thinking Process:\\n1. Analyze word..." },
                      { "text": "{\\"match_type\\":\\"exact_match\\",\\"matched_index\\":0}" }
                    ]
                  }
                }
              ],
              "usageMetadata": { "totalTokenCount": 95 }
            }
            """
            return AIHTTPResponse(statusCode: 200, data: Data(body.utf8))
        }

        let mixedResult = try await client.generateText(
            provider: .google,
            modelId: "gemma-4-26b-a4b-it",
            apiKey: "AIza-key",
            customBaseURL: nil,
            systemPrompt: "sys",
            userPrompt: "user",
            maxOutputTokens: 1024,
            expectJSON: true,
            transport: mixedTransport
        )
        XCTAssertEqual(mixedResult.text, #"{"match_type":"exact_match","matched_index":0}"#)
        XCTAssertEqual(mixedResult.totalTokens, 95)

        let thoughtOnlyTransport = MockAIHTTPTransport { _, _ in
            let body = """
            {
              "candidates": [
                {
                  "content": {
                    "parts": [
                      { "thought": true, "text": "Thinking Process truncated..." }
                    ]
                  }
                }
              ]
            }
            """
            return AIHTTPResponse(statusCode: 200, data: Data(body.utf8))
        }
        do {
            _ = try await client.generateText(
                provider: .google,
                modelId: "gemma-4-26b-a4b-it",
                apiKey: "AIza-key",
                customBaseURL: nil,
                systemPrompt: "sys",
                userPrompt: "user",
                maxOutputTokens: 1024,
                expectJSON: true,
                transport: thoughtOnlyTransport
            )
            XCTFail("Expected decodingError when Google returns only thought parts")
        } catch let error as AIError {
            guard case .decodingError = error else {
                return XCTFail("Expected decodingError, got \(error)")
            }
        }
    }

    func testTPMSaturationWaitsInSlidingWindowAndReportsAvailabilityStatusAccurately() async throws {
        let baseDate = Date(timeIntervalSince1970: 1_760_700_000)
        let clock = MutableClock(baseDate)
        let recordedSleeps = LockedBox<[UInt64]>([])
        let transport = MockAIHTTPTransport { _, _ in
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"tpm-ok"}]}}],"usageMetadata":{"totalTokenCount":12000}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-key"])
        let orchestrator = AIQueueOrchestrator(
            transport: transport,
            keyStore: keyStore,
            now: { clock.now },
            retrySleep: { ns in
                recordedSleeps.withLock { $0.append(ns) }
                clock.advance(by: Double(ns) / 1_000_000_000.0)
            }
        )

        let model = AIModelConfig(provider: .google, modelId: "gemma-4-26b-a4b-it", rpmLimit: 30, tpmLimit: 16_000, rpdLimit: 2)
        let config = AISettingsConfig(queue: [model])

        XCTAssertEqual(orchestrator.availabilityStatus(in: config, estimatedTokens: 5000), .available)

        // 1st call consumes 12,000 tokens in the 60s window
        let r1 = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "u1", 5000) }
        XCTAssertEqual(r1.text, "tpm-ok")

        // 10s later, 12,000 + 5,000 > 16,000 TPM -> reports coolingDown(retryAt: baseDate + 60s)
        clock.advance(by: 10)
        let status = orchestrator.availabilityStatus(in: config, estimatedTokens: 5000)
        guard case .coolingDown(let retryAt) = status else {
            return XCTFail("Expected .coolingDown when TPM window is saturated, got \(status)")
        }
        XCTAssertEqual(retryAt.timeIntervalSince(baseDate), 60, accuracy: 0.5)

        // 2nd call automatically waits for the sliding window to clear instead of failing permanently
        let r2 = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "u2", 5000) }
        XCTAssertEqual(r2.text, "tpm-ok")
        XCTAssertEqual(recordedSleeps.value.count, 1)

        // After 2 calls (rpdLimit = 2), availabilityStatus reports .dailyExhausted
        XCTAssertEqual(orchestrator.availabilityStatus(in: config, estimatedTokens: 250), .dailyExhausted)
    }

    func testDecodingErrorRetriesOnceAndRecordsFailureSummaryWhenExhausted() async throws {
        // 1. Thought-only / empty response on 1st attempt -> auto-retries once and succeeds on 2nd attempt
        let recoveryTransport = MockAIHTTPTransport { _, attempt in
            if attempt == 0 {
                let thoughtOnly = #"{"candidates":[{"content":{"parts":[{"thought":true,"text":"Thinking..."}]}}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(thoughtOnly.utf8))
            }
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"recovered-after-empty"}]}}],"usageMetadata":{"totalTokenCount":40}}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-key"])
        let recoveryOrchestrator = AIQueueOrchestrator(
            transport: recoveryTransport,
            keyStore: keyStore,
            retrySleep: { _ in }
        )
        let config = AISettingsConfig(queue: [
            AIModelConfig(provider: .google, modelId: "gemma-4-26b-a4b-it")
        ])

        let recovered = try await recoveryOrchestrator.executeTextTask(config: config) { _ in ("sys", "u", 40) }
        XCTAssertEqual(recovered.text, "recovered-after-empty")
        XCTAssertEqual(recoveryTransport.requests.count, 2, "Thought-only decodingError should retry once automatically")
        XCTAssertNil(recoveryOrchestrator.lastFailureSummary(in: .text))

        // 2. Persistent thought-only response fails after 1 retry (2 total attempts) and records user-facing summary
        let persistentEmptyTransport = MockAIHTTPTransport { _, _ in
            let thoughtOnly = #"{"candidates":[{"content":{"parts":[{"thought":true,"text":"Thinking..."}]}}]}"#
            return AIHTTPResponse(statusCode: 200, data: Data(thoughtOnly.utf8))
        }
        let failOrchestrator = AIQueueOrchestrator(
            transport: persistentEmptyTransport,
            keyStore: keyStore,
            retrySleep: { _ in }
        )
        do {
            _ = try await failOrchestrator.executeTextTask(config: config) { _ in ("sys", "u", 40) }
            XCTFail("Expected noAvailableModel after decodingError retry exhaustion")
        } catch let error as AIError {
            guard case .noAvailableModel = error else {
                return XCTFail("Expected noAvailableModel, got \(error)")
            }
        }
        XCTAssertEqual(persistentEmptyTransport.requests.count, 2)
        XCTAssertEqual(failOrchestrator.lastFailureSummary(in: .text), "模型回傳內容為空")

        // 3. URLError(.cancelled) propagates as CancellationError without polluting lastFailureSummary
        let cancelTransport = MockAIHTTPTransport { _, _ in
            throw URLError(.cancelled)
        }
        let cancelOrchestrator = AIQueueOrchestrator(
            transport: cancelTransport,
            keyStore: keyStore,
            retrySleep: { _ in }
        )
        do {
            _ = try await cancelOrchestrator.executeTextTask(config: config) { _ in ("sys", "u", 40) }
            XCTFail("Expected CancellationError for URLError.cancelled")
        } catch is CancellationError {
            // Expected
        }
        XCTAssertEqual(cancelTransport.requests.count, 1)
        XCTAssertNil(cancelOrchestrator.lastFailureSummary(in: .text))
    }
}
