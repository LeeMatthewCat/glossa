import Foundation
import XCTest
@testable import ReadingCore

/// #87 專有名詞全批次失敗快取防毒（網路錯誤／429 限流／格式損毀）與 0 候選詞正常寫入測試。
final class ProperNounCachePoisoningEdgeCaseTests: XCTestCase {
    func testAllBatchesFailWithNetworkRateLimitOrCorruptedFormatPreservesPriorCacheAndAllowsRetry() async throws {
        final class ScriptedFailureTransport: AIHTTPTransport, @unchecked Sendable {
            private let lock = NSLock()
            private var step = 0
            func send(_ request: URLRequest) async throws -> AIHTTPResponse {
                let current = lock.withLock {
                    step += 1
                    return step
                }
                switch current {
                case 1:
                    throw AIError.networkError("offline")
                case 2:
                    return AIHTTPResponse(statusCode: 429, data: Data("rate limited".utf8))
                case 3:
                    // HTTP 200 但回傳損毀的 Decisions API 回應格式
                    let bad = #"{"answers":{"c0":{"type":"noul","noul":"not-a-number"}}}"#
                    return AIHTTPResponse(statusCode: 200, data: Data(bad.utf8))
                default:
                    return AIHTTPResponse(
                        statusCode: 200,
                        data: TestFixtureBuilder.googleDecisionsResponse(for: request, approvedTerms: ["Kubernetes"])
                    )
                }
            }
        }

        final class ClockBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = Date(timeIntervalSince1970: 1_765_000_000)
            func now() -> Date { lock.withLock { value } }
            func advance(by seconds: TimeInterval) { lock.withLock { value = value.addingTimeInterval(seconds) } }
        }
        let clock = ClockBox()
        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(
            userDB: userDB,
            aiTransport: ScriptedFailureTransport(),
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"]),
            now: { clock.now() }
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")]
        ))
        let article = try service.importArticle(
            title: "Cache Poisoning Guard",
            rawBody: "Teams deploy Kubernetes clusters reliably."
        )

        // 先放一筆舊版 "3-2" 快取，驗證全批次失敗時不可被洗掉或覆寫成空的 "3-3"
        let legacyDetected = [DetectedProperNoun(term: "LegacyTerm", unitIndices: [1])]
        _ = try userDB.upsertProperNounDetectionCache(ArticleProperNounDetectionCache(
            articleId: article.id,
            decisionModel: "gemini-decision-1",
            detected: legacyDetected,
            cacheVersion: "3-2"
        ))

        // 1. 網路錯誤 -> 拋錯、保留 "3-2" 舊快取
        do {
            _ = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
            XCTFail("網路錯誤應拋出錯誤")
        } catch {}
        var cacheAfter = try XCTUnwrap(try userDB.fetchProperNounDetectionCache(articleId: article.id))
        XCTAssertEqual(cacheAfter.cacheVersion, "3-2")
        XCTAssertEqual(cacheAfter.detected, legacyDetected)

        // 2. 429 限流 -> 拋錯、保留 "3-2" 舊快取
        do {
            _ = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
            XCTFail("429 限流應拋出錯誤")
        } catch {}
        cacheAfter = try XCTUnwrap(try userDB.fetchProperNounDetectionCache(articleId: article.id))
        XCTAssertEqual(cacheAfter.cacheVersion, "3-2")
        XCTAssertEqual(cacheAfter.detected, legacyDetected)

        // 推進時鐘越過 429 冷卻期（60s）後再測格式損毀與恢復
        clock.advance(by: 65)

        // 3. 格式損毀 -> 拋錯、保留 "3-2" 舊快取
        do {
            _ = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
            XCTFail("格式損毀應拋出錯誤")
        } catch {}
        cacheAfter = try XCTUnwrap(try userDB.fetchProperNounDetectionCache(articleId: article.id))
        XCTAssertEqual(cacheAfter.cacheVersion, "3-2")
        XCTAssertEqual(cacheAfter.detected, legacyDetected)

        // 4. 恢復連線再次重試 -> 成功升級至 "3-3"
        let recovered = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertFalse(recovered.fromCache)
        XCTAssertEqual(recovered.detected.map(\.term), ["Kubernetes"])
        cacheAfter = try XCTUnwrap(try userDB.fetchProperNounDetectionCache(articleId: article.id))
        XCTAssertEqual(cacheAfter.cacheVersion, "3-3")
        XCTAssertEqual(cacheAfter.detected.map(\.term), ["Kubernetes"])
    }

    func testZeroCandidateArticleLegitimatelyWritesEmptyVersion33CacheWithoutNetworkCall() async throws {
        let transport = MockAIHTTPTransport { _, _ in
            XCTFail("0 個候選詞不應發起網路請求")
            return AIHTTPResponse(statusCode: 500, data: Data())
        }
        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")]
        ))
        let article = try service.importArticle(
            title: "the",
            rawBody: "the and to for in on."
        )

        let outcome = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertFalse(outcome.fromCache)
        XCTAssertTrue(outcome.detected.isEmpty)
        XCTAssertTrue(transport.requests.isEmpty)

        let cached = try XCTUnwrap(try userDB.fetchProperNounDetectionCache(articleId: article.id))
        XCTAssertEqual(cached.cacheVersion, "3-3")
        XCTAssertTrue(cached.detected.isEmpty)
    }
}
