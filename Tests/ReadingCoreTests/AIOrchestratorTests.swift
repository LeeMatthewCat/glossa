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

final class MutableClock: @unchecked Sendable {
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
}
