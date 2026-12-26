import Foundation
import XCTest
@testable import ReadingCore

/// #86 / #176 端對端流程：舊文章具 `"3-2"` 三項快取時，專有名詞升版至 `"3-3"`、
/// 片語升版至 `"7-4"`，而代詞維持命中 `"3-2"` 不重呼叫 AI，且保留使用者手動收藏與手動忽略的字彙。
final class CacheVersionUpgradeFlowTests: XCTestCase {
    func testSelectiveProperNounAndPhraseUpgradeSkipsCoreferenceAndPreservesManualVocab() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            let url = req.url?.absoluteString ?? ""
            if url.hasSuffix("/v1beta/decisions") {
                return AIHTTPResponse(
                    statusCode: 200,
                    data: TestFixtureBuilder.googleDecisionsResponse(
                        for: req,
                        approvedTerms: ["Transformer", "Kubernetes"]
                    )
                )
            }
            let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if body.contains("phrase and idiom detector") {
                let payload = #"{"phrases":[{"focus_index":2,"text":"In light of","lemma":"in light of"}]}"#
                let escaped = String(data: try JSONEncoder().encode(payload), encoding: .utf8)!
                return AIHTTPResponse(
                    statusCode: 200,
                    data: Data(#"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}],"usageMetadata":{"totalTokenCount":88}}"#.utf8)
                )
            }
            XCTFail("不應觸發代詞或其他非預期的文字模型請求：\(url)")
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-test"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            queue: [AIModelConfig(provider: .google, modelId: "gemma-4-31b-it")],
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")],
            properNounDetectionMode: .geminiDecision1,
            phraseDetectionEnabled: true
        ))

        let article = try service.importArticle(
            title: "Resilient Systems",
            rawBody: "Transformer models run on Kubernetes. In light of traffic spikes, it adapts quickly."
        )

        // 使用者先前手動收藏與手動忽略的詞條
        let savedActive = try service.collectActiveWord(lemma: "adapt", displayForm: "adapt")
        let savedIgnored = try service.markAsIgnored(lemma: "kubernetes")
        let savedManualProper = try service.markAsProperNoun(lemma: "transformer", displayForm: "Transformer", note: "我的自訂筆記")

        // 預埋三張皆為 "3-2" 版本的舊快取
        _ = try userDB.upsertProperNounDetectionCache(ArticleProperNounDetectionCache(
            articleId: article.id,
            decisionModel: "gemini-decision-1",
            detected: [DetectedProperNoun(term: "Transformer", unitIndices: [1])],
            cacheVersion: "3-2"
        ))
        _ = try userDB.upsertPhraseScanChunk(ArticlePhraseScanChunk(
            articleId: article.id,
            chunkStartIndex: 0,
            chunkEndIndex: 2,
            phrases: [DetectedPhrase(focusIndex: 2, lemma: "in light of", wordPositions: [0, 1, 2])],
            provider: "google",
            modelId: "gemma-4-31b-it",
            cacheVersion: "3-2"
        ))
        _ = try userDB.upsertCoreferenceResolution(CoreferenceResolution(
            articleId: article.id,
            focusIndex: 2,
            tokenIndex: 5,
            pronounWord: "it",
            kind: .span,
            targetFocusIndex: 1,
            targetWordPositions: [0, 1],
            targetText: "Transformer models",
            summaryZh: "指前句的 Transformer models",
            provider: "google",
            modelId: "gemma-4-31b-it",
            cacheVersion: "3-2"
        ))

        // 1. 專有名詞版本 "3-2" < "3-3" -> 觸發重新偵測並升級為 "3-3"
        let properOutcome = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertFalse(properOutcome.fromCache)
        XCTAssertEqual(Set(properOutcome.detected.map(\.lemma)), Set(["transformer", "kubernetes"]))
        XCTAssertEqual(try userDB.fetchProperNounDetectionCache(articleId: article.id)?.cacheVersion, "3-3")
        XCTAssertEqual(transport.requests.count, 1)

        // 2. 再次呼叫專有名詞偵測 -> 直接命中 "3-3" 快取，不再發請求
        let properAgain = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertTrue(properAgain.fromCache)
        XCTAssertEqual(transport.requests.count, 1)

        // 3. 片語版本 "3-2" < 目標 "7-4" -> 觸發重掃並升級至 "7-4"，再次呼叫直接命中 "7-4" 快取
        let phraseOutcome = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 2)
        XCTAssertFalse(phraseOutcome.fromCache)
        XCTAssertEqual(phraseOutcome.phrases.map(\.lemma), ["in light of"])
        XCTAssertEqual(try userDB.fetchPhraseScanChunk(articleId: article.id, coveringFocusIndex: 2)?.cacheVersion, "7-4")
        XCTAssertEqual(transport.requests.count, 2)

        let phraseAgain = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 2)
        XCTAssertTrue(phraseAgain.fromCache)
        XCTAssertEqual(phraseAgain.phrases.map(\.lemma), ["in light of"])
        XCTAssertEqual(transport.requests.count, 2)

        // 4. 代詞版本 "3-2" == 目標 "3-2" -> 直接命中快取，零 AI 呼叫
        let corefOutcome = try await service.resolveCoreferenceWithAI(articleId: article.id, focusIndex: 2, wordIndex: 5)
        XCTAssertTrue(corefOutcome.fromCache)
        XCTAssertEqual(corefOutcome.resolution?.targetText, "Transformer models")
        XCTAssertEqual(transport.requests.count, 2)

        // 5. 手動收藏、手動忽略與手動專有名詞筆記完全不受影響
        let activeAfter = try XCTUnwrap(try service.vocabEntry(lemma: "adapt", isProperNoun: false))
        XCTAssertEqual(activeAfter.id, savedActive.id)
        XCTAssertEqual(activeAfter.entryKind, .active)

        let ignoredAfter = try XCTUnwrap(try service.vocabEntry(lemma: "kubernetes", isProperNoun: false))
        XCTAssertEqual(ignoredAfter.id, savedIgnored.id)
        XCTAssertEqual(ignoredAfter.entryKind, .ignored)

        let properAfter = try XCTUnwrap(try service.vocabEntry(lemma: "transformer", isProperNoun: true))
        XCTAssertEqual(properAfter.id, savedManualProper.id)
        XCTAssertEqual(properAfter.properNote, "我的自訂筆記")
    }
}
