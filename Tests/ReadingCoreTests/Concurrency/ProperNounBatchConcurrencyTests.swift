import Foundation
import XCTest
@testable import ReadingCore

/// #87 專有名詞分批（80 詞／批）併發（最多 3 路）、部分失敗合併與金鑰／認證錯誤提前中止測試。
final class ProperNounBatchConcurrencyTests: XCTestCase {
    private final class AsyncConcurrencyTracker: @unchecked Sendable {
        private let lock = NSLock()
        private var currentInFlight = 0
        private var peakInFlight = 0
        private var prompts: [String] = []
        private var callCount = 0

        func enter(prompt: String) -> Int {
            lock.withLock {
                callCount += 1
                currentInFlight += 1
                if currentInFlight > peakInFlight {
                    peakInFlight = currentInFlight
                }
                prompts.append(prompt)
                return callCount
            }
        }

        func leave() {
            lock.withLock {
                currentInFlight = max(0, currentInFlight - 1)
            }
        }

        var snapshot: (peak: Int, count: Int, prompts: [String]) {
            lock.withLock { (peakInFlight, callCount, prompts) }
        }
    }

    private final class CountingFailingKeyStore: APIKeyStoring, @unchecked Sendable {
        struct KeychainDeniedError: Error {}
        private let lock = NSLock()
        private var _readCount = 0

        var readCount: Int { lock.withLock { _readCount } }

        func apiKey(for provider: AIProviderKind) throws -> String? {
            lock.withLock { _readCount += 1 }
            throw KeychainDeniedError()
        }

        func setAPIKey(_ key: String?, for provider: AIProviderKind) throws {}
    }

    private final class SlowMockTransport: AIHTTPTransport, @unchecked Sendable {
        private let handler: @Sendable (URLRequest) async throws -> AIHTTPResponse
        init(_ handler: @escaping @Sendable (URLRequest) async throws -> AIHTTPResponse) {
            self.handler = handler
        }
        func send(_ request: URLRequest) async throws -> AIHTTPResponse {
            try await handler(request)
        }
    }

    private static func makeDistinctCapitalizedTerms(count: Int) -> [String] {
        // 使用純英文字母編碼避免受數字規則影響，並確保每個詞皆為獨特的駝峰候選詞
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        var result: [String] = []
        result.reserveCapacity(count)
        for idx in 0..<count {
            let a = letters[(idx / 676) % 26]
            let b = letters[(idx / 26) % 26]
            let c = letters[idx % 26]
            result.append("Proto\(a)\(b)\(c)Net")
        }
        return result
    }

    private static func geminiJSON(_ terms: [String]) -> Data {
        let inner = (try? JSONSerialization.data(withJSONObject: ["proper_nouns": terms]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? #"{"proper_nouns":[]}"#
        let envelope: [String: Any] = [
            "candidates": [["content": ["parts": [["text": inner]]]]]
        ]
        return (try? JSONSerialization.data(withJSONObject: envelope)) ?? Data()
    }

    private static func firstCandidateTerm(in request: URLRequest, among terms: [String]) -> String? {
        guard let body = request.httpBody,
              let root = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let questions = root["questions"] as? [String: [String: Any]] else {
            return nil
        }
        let instructionsJoined = questions.values.compactMap { $0["instructions"] as? String }.joined(separator: "\n")
        return terms.first { instructionsJoined.contains("\"\($0)\"") }
    }

    func testBatchesBy80WithMax3ConcurrentIncludesTitleAndCodeRules() async throws {
        let terms = Self.makeDistinctCapitalizedTerms(count: 250) // 4 batches: 80 + 80 + 80 + 10
        let tracker = AsyncConcurrencyTracker()

        let transport = SlowMockTransport { req in
            let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let callIdx = tracker.enter(prompt: body)
            defer { tracker.leave() }
            try await Task.sleep(nanoseconds: 40_000_000)

            // 回傳本批的第一個詞，確認全部 4 批都會被合併
            let picked: [String]
            if callIdx <= 4 {
                let firstTerm = Self.firstCandidateTerm(in: req, among: terms)
                picked = firstTerm.map { [$0] } ?? []
            } else {
                picked = []
            }
            return AIHTTPResponse(
                statusCode: 200,
                data: TestFixtureBuilder.googleDecisionsResponse(for: req, approvedTerms: picked)
            )
        }

        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(
            userDB: userDB,
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")]
        ))
        let article = try service.importArticle(
            title: "Distributed Systems Deep Dive",
            rawBody: terms.joined(separator: " and ") + "."
        )

        let outcome = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        let snap = tracker.snapshot

        XCTAssertEqual(snap.count, 4, "250 候選詞應切分為 4 批（80+80+80+10）")
        XCTAssertLessThanOrEqual(snap.peak, 3, "併發度上限必須 <= 3")
        XCTAssertGreaterThanOrEqual(snap.peak, 2, "4 批在有延遲時應實際併發執行")
        XCTAssertEqual(outcome.detected.count, 4, "4 個成功批次的結果都應合併保留")

        for prompt in snap.prompts {
            XCTAssertTrue(prompt.contains("Distributed Systems Deep Dive"), "每批請求都必須附帶文章標題")
            let lower = prompt.lowercased()
            XCTAssertTrue(lower.contains("regardless of") || lower.contains("lowercase") || lower.contains("capitalization"),
                          "提示詞必須說明技術品牌／框架不論大小寫皆判為專有名詞")
            XCTAssertTrue(lower.contains("variable") || lower.contains("function") || lower.contains("file path"),
                          "提示詞必須明確排除程式碼變數、函式與檔案路徑")
        }

        let cached = try XCTUnwrap(try userDB.fetchProperNounDetectionCache(articleId: article.id))
        XCTAssertEqual(cached.cacheVersion, "3-3")
        XCTAssertEqual(cached.detected.count, 4)
    }

    func testPartialBatchFailureStillMergesAndPersistsSuccessfulBatches() async throws {
        let terms = Self.makeDistinctCapitalizedTerms(count: 200) // 3 batches: 80 + 80 + 40
        let tracker = AsyncConcurrencyTracker()

        let transport = SlowMockTransport { req in
            let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let callIdx = tracker.enter(prompt: body)
            defer { tracker.leave() }

            if callIdx == 2 {
                // 第 2 批刻意失敗（500 伺服器錯誤）
                return AIHTTPResponse(statusCode: 500, data: Data("internal error".utf8))
            }
            let firstTerm = Self.firstCandidateTerm(in: req, among: terms)
            let picked = firstTerm.map { [$0] } ?? []
            return AIHTTPResponse(
                statusCode: 200,
                data: TestFixtureBuilder.googleDecisionsResponse(for: req, approvedTerms: picked)
            )
        }

        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(
            userDB: userDB,
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")]
        ))
        let article = try service.importArticle(
            title: "Partial Failure Resilience",
            rawBody: terms.joined(separator: " and ") + "."
        )

        let outcome = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertFalse(outcome.fromCache)
        XCTAssertEqual(outcome.detected.count, 2, "失敗的單批不應丟棄其餘成功批次的合併結果")

        let cached = try XCTUnwrap(try userDB.fetchProperNounDetectionCache(articleId: article.id))
        XCTAssertEqual(cached.cacheVersion, "3-3")
        XCTAssertEqual(cached.detected.count, 2)
    }

    func testAuthErrorAbortsRemainingBatchesAndDoesNotPoisonCache() async throws {
        let terms = Self.makeDistinctCapitalizedTerms(count: 480) // 6 batches
        let tracker = AsyncConcurrencyTracker()

        let transport = SlowMockTransport { req in
            let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            _ = tracker.enter(prompt: body)
            defer { tracker.leave() }
            try await Task.sleep(nanoseconds: 30_000_000)
            let errBody = #"{"error":{"code":401,"message":"API key not valid"}}"#
            return AIHTTPResponse(statusCode: 401, data: Data(errBody.utf8))
        }

        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(
            userDB: userDB,
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-invalid"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")]
        ))
        let article = try service.importArticle(
            title: "Auth Abort Test",
            rawBody: terms.joined(separator: " and ") + "."
        )

        do {
            _ = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
            XCTFail("全部批次認證失敗時應拋出錯誤")
        } catch let error as AIError {
            if case .noAvailableModel(let invalid) = error {
                XCTAssertEqual(invalid, [.google])
            } else {
                XCTFail("預期 AIError.noAvailableModel，實際為 \(error)")
            }
        }

        XCTAssertLessThan(tracker.snapshot.count, 6, "遇認證錯誤後應立即中止剩餘尚未發出的批次（最多只發出首批併發 3 路）")
        XCTAssertNil(try userDB.fetchProperNounDetectionCache(articleId: article.id), "全失敗不可寫入空快取")
        XCTAssertTrue(service.isProviderAuthInvalid(.google))
    }

    func testForbidden403ErrorAlsoAbortsRemainingBatchesAndDoesNotPoisonCache() async throws {
        let terms = Self.makeDistinctCapitalizedTerms(count: 480) // 6 batches
        let tracker = AsyncConcurrencyTracker()

        let transport = SlowMockTransport { req in
            let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            _ = tracker.enter(prompt: body)
            defer { tracker.leave() }
            try await Task.sleep(nanoseconds: 30_000_000)
            let errBody = #"{"error":{"code":403,"message":"Permission denied"}}"#
            return AIHTTPResponse(statusCode: 403, data: Data(errBody.utf8))
        }

        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(
            userDB: userDB,
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-forbidden"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")]
        ))
        let article = try service.importArticle(
            title: "Forbidden 403 Abort Test",
            rawBody: terms.joined(separator: " and ") + "."
        )

        do {
            _ = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
            XCTFail("全部批次 403 失敗時應拋出錯誤")
        } catch let error as AIError {
            if case .noAvailableModel(let invalid) = error {
                XCTAssertEqual(invalid, [.google])
            } else {
                XCTFail("預期 AIError.noAvailableModel，實際為 \(error)")
            }
        }

        XCTAssertLessThan(tracker.snapshot.count, 6, "遇 403 認證錯誤後應立即中止剩餘批次")
        XCTAssertNil(try userDB.fetchProperNounDetectionCache(articleId: article.id))
        XCTAssertTrue(service.isProviderAuthInvalid(.google))
    }

    func testKeyStoreReadFailureAbortsBeforeSpawningConcurrentRequests() async throws {
        let terms = Self.makeDistinctCapitalizedTerms(count: 400) // 5 batches
        let keyStore = CountingFailingKeyStore()
        let tracker = AsyncConcurrencyTracker()

        let transport = SlowMockTransport { req in
            let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            _ = tracker.enter(prompt: body)
            defer { tracker.leave() }
            return AIHTTPResponse(statusCode: 200, data: Self.geminiJSON([]))
        }

        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(
            userDB: userDB,
            aiTransport: transport,
            apiKeyStore: keyStore
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")]
        ))
        let article = try service.importArticle(
            title: "Key Read Failure Abort",
            rawBody: terms.joined(separator: " and ") + "."
        )

        do {
            _ = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
            XCTFail("金鑰讀取失敗時應拋出錯誤")
        } catch is CountingFailingKeyStore.KeychainDeniedError {
            // expected
        }

        XCTAssertEqual(keyStore.readCount, 1, "金鑰讀取失敗時只能嘗試一次，不可在併發批次間重複觸發憑證讀取")
        XCTAssertEqual(tracker.snapshot.count, 0, "金鑰讀取失敗時不應發出任何 HTTP 請求")
        XCTAssertNil(try userDB.fetchProperNounDetectionCache(articleId: article.id), "金鑰讀取失敗時不可寫入空快取")
    }
}
