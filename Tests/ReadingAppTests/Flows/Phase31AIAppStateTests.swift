import Foundation
import XCTest
@testable import ReadingApp
@testable import ReadingCore

private final class StubAppAITransport: AIHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [URLRequest] = []
    private let handler: @Sendable (URLRequest) async throws -> AIHTTPResponse

    init(handler: @escaping @Sendable (URLRequest) async throws -> AIHTTPResponse) {
        self.handler = handler
    }

    var requestCount: Int {
        lock.withLock { _requests.count }
    }

    func send(_ request: URLRequest) async throws -> AIHTTPResponse {
        lock.withLock { _requests.append(request) }
        return try await handler(request)
    }
}

@MainActor
final class Phase31AIAppStateTests: XCTestCase {

    func testAppStateQueueManagementInvalidKeySingleToastAndAutoResume() async throws {
        let transport = StubAppAITransport { req in
            let url = req.url?.absoluteString ?? ""
            if url.contains("generativelanguage.googleapis.com") {
                if req.value(forHTTPHeaderField: "x-goog-api-key") == "AIza-invalid" {
                    return AIHTTPResponse(statusCode: 403, data: Data(#"{"error":{"message":"API_KEY_INVALID"}}"#.utf8))
                }
                let ok = #"{"candidates":[{"content":{"parts":[{"text":"AI 語境翻譯成功"}]}}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let keyStore = InMemoryAPIKeyStore()
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: transport,
            apiKeyStore: keyStore
        )
        let appState = AppState(service: service)
        let article = try service.importArticle(title: "AI Test", rawBody: "Transformers run at scale.")

        // 1. Add, reorder, and set limits via AppState
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemma-4-31b-it", inputTokenLimit: 131_072))
        appState.addModelToAIQueue(AIModelConfig(provider: .openai, modelId: "gpt-4o-mini", inputTokenLimit: 128_000))
        appState.moveAIModel(from: 1, by: -1)
        XCTAssertEqual(appState.aiSettings.queue.map(\.modelId), ["gpt-4o-mini", "gemma-4-31b-it"])
        appState.moveAIModel(from: 1, by: -1)
        XCTAssertEqual(appState.aiSettings.queue.map(\.modelId), ["gemma-4-31b-it", "gpt-4o-mini"])
        appState.updateAIModelLimits(modelConfigId: appState.aiSettings.queue[0].id, rpmLimit: 30, tpmLimit: nil, rpdLimit: 1500)
        XCTAssertEqual(appState.aiSettings.queue[0].rpmLimit, 30)
        XCTAssertNil(appState.aiSettings.queue[0].tpmLimit)
        XCTAssertEqual(appState.aiSettings.queue[0].rpdLimit, 1500)

        // 2. Invalid key during reading pauses provider, degrades quietly to offline, and shows ONE persistent sidebar notice with CTA
        appState.saveAPIKey("AIza-invalid", for: .google)
        let failedFirst = await appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 1)
        XCTAssertNil(failedFirst)
        XCTAssertTrue(service.isProviderAuthInvalid(.google))
        let invalidNotice = appState.sidebarNotices.items.first { $0.id == AppState.invalidAPIKeyNoticeId }
        XCTAssertNotNil(invalidNotice)
        XCTAssertEqual(invalidNotice?.showsCloseButton, true)
        XCTAssertEqual(invalidNotice?.isAutoDismissing, false)
        if case .toast(let badge, let title, let desc, let action, _) = invalidNotice?.payload {
            XCTAssertEqual(badge, .error)
            XCTAssertEqual(title, "API 金鑰無效")
            XCTAssertTrue(desc.contains("金鑰無效"))
            XCTAssertEqual(action?.title, "前往設定")
        } else {
            XCTFail("Expected persistent invalid API key sidebar notice")
        }

        // Second reading attempt must NOT re-emit the already-paused provider notice after user dismisses it
        appState.sidebarNotices.dismiss(id: AppState.invalidAPIKeyNoticeId)
        let failedSecond = await appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 1)
        XCTAssertNil(failedSecond)
        XCTAssertTrue(appState.sidebarNotices.items.isEmpty, "Already-paused invalid provider must not spam repeated notices")

        // 3. Updating API key automatically resumes queue participation
        appState.saveAPIKey("AIza-valid", for: .google)
        XCTAssertFalse(service.isProviderAuthInvalid(.google))
        let recovered = await appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 1)
        XCTAssertEqual(recovered?.translatedZh, "AI 語境翻譯成功")
        XCTAssertEqual(recovered?.modelId, "gemma-4-31b-it")
    }

    func testAppStateContextualWordSenseProperNounArrivalAndOnDemandBackfill() async throws {
        let transport = StubAppAITransport { req in
            let url = req.url?.absoluteString ?? ""
            let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if url.hasSuffix("/v1beta/decisions") {
                let root = req.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                let questions = root?["questions"] as? [String: [String: Any]] ?? [:]
                var answers: [String: [String: Any]] = [:]
                for (qId, qBody) in questions {
                    let instr = (qBody["instructions"] as? String ?? "").lowercased()
                    let prob: Double = (instr.contains("\"transformer\"") || instr.contains("\"kubernetes\"")) ? 0.99 : 0.01
                    answers[qId] = ["type": "noul", "noul": prob, "confidence": 0.99]
                }
                let payload: [String: Any] = [
                    "answers": answers,
                    "usage": ["total_input_tokens": 50, "total_output_tokens": 0, "total_tokens": 50]
                ]
                let data = try JSONSerialization.data(withJSONObject: payload)
                return AIHTTPResponse(statusCode: 200, data: data)
            }
            if body.contains("Target Word:") {
                let ok = #"{"candidates":[{"content":{"parts":[{"text":"{\"pos\":\"動\",\"sense\":\"運行；執行\"}"}]}}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            if body.contains("Proper Noun:") {
                let ok = #"{"candidates":[{"content":{"parts":[{"text":"以自注意力機制為核心的深度學習模型架構。"}]}}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            if body.contains("Term: quantization") {
                let payload = #"{"primary_pos":"名","definitions":[{"pos":"名","zh":"模型量化","en":"weight quantization"}],"examples":[{"en":"4-bit quantization saves VRAM.","zh":"4 位元量化可節省顯存。"}]}"#
                let escaped = String(data: try JSONEncoder().encode(payload), encoding: .utf8)!
                let ok = #"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: transport,
            apiKeyStore: keyStore
        )
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemma-4-31b-it"))
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-decision-1"), queue: .decision)

        // reloadAll() must NEVER trigger background AI backfill
        _ = try service.collectActiveWord(lemma: "quantization", displayForm: "quantization")
        appState.reloadAll()
        XCTAssertEqual(transport.requestCount, 0)

        let article = try service.importArticle(
            title: "How Transformer Models Run",
            rawBody: "Modern Transformer models run fast. Teams deploy on Kubernetes later."
        )

        // 1. Contextual word sense via AppState
        let sense = await appState.lookupContextualWordSenseWithAI(
            articleId: article.id, focusIndex: 1, surfaceForm: "run", lemma: "run"
        )
        XCTAssertEqual(sense?.pos, "動")
        XCTAssertEqual(sense?.senseZh, "運行；執行")

        // 2. Proper noun detection + focus arrival on sentence 1 ONLY (Kubernetes in sentence 2 stays uncollected)
        let detected = await appState.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertEqual(Set(detected.map(\.term)), Set(["Transformer", "Kubernetes"]))

        let dueBefore = appState.dueActiveQuizCount
        let collected = await appState.handleFocusArrivalProperNouns(articleId: article.id, focusIndex: 1)
        XCTAssertEqual(collected.map(\.displayForm), ["Transformer"])
        XCTAssertEqual(collected.first?.properNote, "以自注意力機制為核心的深度學習模型架構。")
        XCTAssertEqual(appState.vocabCounts.properNoun, 1)
        XCTAssertEqual(appState.dueActiveQuizCount, dueBefore, "Auto-collected proper nouns must never increase quiz due count")

        // 3. On-demand dictionary AI backfill via AppState
        let backfilled = await appState.backfillDictionaryEntryWithAI(
            lemma: "quantization",
            displayForm: "quantization",
            contextSentence: "Engineers apply quantization."
        )
        XCTAssertTrue(backfilled)
        let detail = try service.vocabDetail(lemma: "quantization", isProperNoun: false)
        XCTAssertEqual(detail.dictionaryEntry?.definitions.first?.zh, "模型量化")
    }

    func testAppStateOfflineDegradationReturnsNilCleanlyWithoutErrors() async throws {
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: nil,
            apiKeyStore: InMemoryAPIKeyStore()
        )
        let appState = AppState(service: service)
        let article = try service.importArticle(title: "Offline", rawBody: "Offline mode works.")

        let trans = await appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 1)
        XCTAssertNil(trans)
        let sense = await appState.lookupContextualWordSenseWithAI(articleId: article.id, focusIndex: 1, surfaceForm: "Offline", lemma: "offline")
        XCTAssertNil(sense)
        let detected = await appState.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertTrue(detected.isEmpty)
        let backfilled = await appState.backfillDictionaryEntryWithAI(lemma: "quantization")
        XCTAssertFalse(backfilled)
        XCTAssertTrue(appState.sidebarNotices.items.isEmpty)
    }

    func testSentenceTranslationAutoRecoversFromTransient503WithoutReopening() async throws {
        final class Transient503Transport: AIHTTPTransport, @unchecked Sendable {
            private let lock = NSLock()
            private var attempts = 0
            var totalAttempts: Int { lock.withLock { attempts } }

            func send(_ request: URLRequest) async throws -> AIHTTPResponse {
                let count = lock.withLock {
                    attempts += 1
                    return attempts
                }
                if count == 1 {
                    let busy = #"{"error":{"code":503,"message":"This model is currently experiencing high demand. Spikes in demand are usually temporary. Please try again later."}}"#
                    return AIHTTPResponse(statusCode: 503, data: Data(busy.utf8))
                }
                let ok = #"{"candidates":[{"content":{"parts":[{"text":"因為多數人改變生活的方式完全錯了。"}]}}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
        }

        let transport = Transient503Transport()
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: transport,
            apiKeyStore: keyStore
        )
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemma-4-26b-a4b-it"))

        let article = try service.importArticle(
            title: "Transient 503 Test",
            rawBody: "Because most people go about changing their lives in the completely wrong way."
        )
        // Pre-existing offline translation in DB (exact user scenario)
        _ = try service.saveTranslation(
            articleId: article.id,
            focusIndex: 1,
            translatedZh: "因為大多數人以完全錯誤的方式改變他們的生活。",
            provider: "apple_offline",
            modelId: ""
        )

        let upgraded = await appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 1)
        XCTAssertEqual(upgraded?.provider, "google")
        XCTAssertEqual(upgraded?.modelId, "gemma-4-26b-a4b-it")
        XCTAssertEqual(upgraded?.translatedZh, "因為多數人改變生活的方式完全錯了。")
        XCTAssertEqual(transport.totalAttempts, 2, "Must automatically retry past transient 503 and upgrade offline cache")
        XCTAssertTrue(appState.sidebarNotices.items.isEmpty, "Transient 503 recovery must not falsely show invalid key notice")
    }
}
