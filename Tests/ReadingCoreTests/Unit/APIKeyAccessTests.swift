import Foundation
import XCTest
@testable import ReadingCore

/// Counts every real credential-store read. In production each read of the macOS Keychain
/// by an ad-hoc signed app can raise a "device password" prompt, so reads must stay rare.
private final class CountingAPIKeyStore: APIKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [AIProviderKind: String]
    private var _reads = 0

    init(initialKeys: [AIProviderKind: String]) { storage = initialKeys }

    var reads: Int { lock.withLock { _reads } }

    func apiKey(for provider: AIProviderKind) throws -> String? {
        lock.withLock {
            _reads += 1
            return storage[provider]
        }
    }

    func setAPIKey(_ key: String?, for provider: AIProviderKind) throws {
        lock.withLock { storage[provider] = key }
    }
}

final class APIKeyAccessTests: XCTestCase {
    private func makeOrchestrator(store: CountingAPIKeyStore) -> AIQueueOrchestrator {
        let transport = MockAIHTTPTransport { _, _ in AIHTTPResponse(statusCode: 200, data: Data()) }
        return AIQueueOrchestrator(transport: transport, keyStore: store)
    }

    private let config = AISettingsConfig(queue: [
        AIModelConfig(provider: .google, modelId: "gemma-4-31b-it"),
        AIModelConfig(provider: .google, modelId: "gemini-3.5-flash-lite"),
        AIModelConfig(provider: .openai, modelId: "gpt-test")
    ])

    /// Symptom: the reader screen re-evaluates "is any AI model available?" on every render,
    /// and each check used to hit the Keychain again → endless password prompts.
    func testRepeatedEligibilityChecksReadEachProviderKeyAtMostOnce() {
        let store = CountingAPIKeyStore(initialKeys: [.google: "AIza-key", .openai: "sk-key"])
        let orchestrator = makeOrchestrator(store: store)

        for _ in 0..<50 {
            XCTAssertTrue(orchestrator.hasAnyEligibleModel(in: config))
        }
        XCTAssertLessThanOrEqual(store.reads, 2, "Keychain must be read at most once per provider")
    }

    func testMissingKeyIsAlsoCachedAndUpdateAPIKeyRefreshesIt() throws {
        let store = CountingAPIKeyStore(initialKeys: [:])
        let orchestrator = makeOrchestrator(store: store)

        for _ in 0..<20 { XCTAssertFalse(orchestrator.hasAnyEligibleModel(in: config)) }
        XCTAssertLessThanOrEqual(store.reads, 2)

        try orchestrator.updateAPIKey("AIza-new", for: .google)
        XCTAssertTrue(orchestrator.hasAnyEligibleModel(in: config))
        XCTAssertEqual(try orchestrator.apiKey(for: .google), "AIza-new")
    }

    func testSwappingKeyStoreDropsCachedKeys() throws {
        let first = CountingAPIKeyStore(initialKeys: [.google: "old"])
        let orchestrator = makeOrchestrator(store: first)
        XCTAssertEqual(try orchestrator.apiKey(for: .google), "old")

        orchestrator.setKeyStore(CountingAPIKeyStore(initialKeys: [.google: "new"]))
        XCTAssertEqual(try orchestrator.apiKey(for: .google), "new")
    }

    func testAPIKeyReadPropagatesKeyStoreErrorsWhilePreservingReadProtection() async throws {
        final class FailingAPIKeyStore: APIKeyStoring, @unchecked Sendable {
            private let lock = NSLock()
            private var _reads = 0
            private var _lockedProviders: Set<AIProviderKind>
            private var _keys: [AIProviderKind: String]

            init(locked: Set<AIProviderKind>, keys: [AIProviderKind: String]) {
                self._lockedProviders = locked
                self._keys = keys
            }

            var reads: Int { lock.withLock { _reads } }

            func unlockAll() {
                lock.withLock { _lockedProviders.removeAll() }
            }

            func apiKey(for provider: AIProviderKind) throws -> String? {
                try lock.withLock {
                    _reads += 1
                    if _lockedProviders.contains(provider) {
                        throw ReadingCoreError.ioError("Keychain locked")
                    }
                    return _keys[provider]
                }
            }

            func setAPIKey(_ key: String?, for provider: AIProviderKind) throws {
                lock.withLock {
                    _lockedProviders.remove(provider)
                    _keys[provider] = key
                }
            }
        }

        let clock = MutableClock(Date(timeIntervalSince1970: 1_760_700_000))
        let failingStore = FailingAPIKeyStore(
            locked: [.google, .openai],
            keys: [.google: "AIza-unlocked", .openai: "sk-unlocked"]
        )
        let transport = MockAIHTTPTransport { _, _ in
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"unlocked-ok"}]}}]}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }
        let orchestrator = AIQueueOrchestrator(
            transport: transport,
            keyStore: failingStore,
            now: { clock.now },
            retrySleep: { _ in }
        )

        // 1. Repeated eligibility checks during cooldown avoid re-prompting the failing key store.
        for _ in 0..<20 {
            XCTAssertFalse(orchestrator.hasAnyEligibleModel(in: config))
        }
        XCTAssertLessThanOrEqual(failingStore.reads, 2, "金鑰庫讀取失敗時在冷卻期內不可每次渲染都重複觸發讀取")

        // 2. Direct apiKey(for:) and execution paths propagate the Keychain error instead of pretending no key is set.
        XCTAssertThrowsError(try orchestrator.apiKey(for: .google)) { error in
            guard case ReadingCoreError.ioError = error else {
                XCTFail("預期拋出 ReadingCoreError.ioError，實際得到 \(error)")
                return
            }
        }
        do {
            _ = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "hi", 10) }
            XCTFail("金鑰庫讀取失敗時，executeTextTask 應拋出讀取錯誤而非偽裝成未設定金鑰")
        } catch let error as ReadingCoreError {
            guard case .ioError = error else {
                return XCTFail("預期 ReadingCoreError.ioError，實際得到 \(error)")
            }
        }
        do {
            _ = try await orchestrator.executeDecisionModel(systemPrompt: "sys", userPrompt: "hi")
            XCTFail("金鑰庫讀取失敗時，executeDecisionModel 應拋出讀取錯誤")
        } catch let error as ReadingCoreError {
            guard case .ioError = error else {
                return XCTFail("預期 ReadingCoreError.ioError，實際得到 \(error)")
            }
        }
        XCTAssertLessThanOrEqual(failingStore.reads, 2, "冷卻期內的錯誤重拋不應額外增加金鑰庫讀取次數")

        // 3. Once Keychain unlocks and cooldown elapses, reads recover automatically without re-entering the key.
        failingStore.unlockAll()
        clock.advance(by: AIQueueOrchestrator.keyReadFailureCooldownSeconds + 1)
        XCTAssertTrue(orchestrator.hasAnyEligibleModel(in: config))
        XCTAssertEqual(try orchestrator.apiKey(for: .google), "AIza-unlocked")
        let recovered = try await orchestrator.executeTextTask(config: config) { _ in ("sys", "hi", 10) }
        XCTAssertEqual(recovered.text, "unlocked-ok")
    }
}
