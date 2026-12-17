import Foundation
import XCTest
@testable import ReadingCore

final class Phase515GoogleDecisionsTests: XCTestCase {

    // MARK: - Slice 1: Google Models Pagination, Dedup, Page Cap & Capability Classification (#115)

    func testGoogleFetchModelsPaginatesWithPageSize1000DeduplicatesAndClassifiesCapabilities() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            let urlStr = req.url?.absoluteString ?? ""

            if !urlStr.contains("pageToken=") {
                let page1 = """
                {
                  "models": [
                    {
                      "name": "models/gemini-2.5-flash",
                      "displayName": "Gemini 2.5 Flash",
                      "inputTokenLimit": 1048576,
                      "supportedGenerationMethods": ["generateContent", "countTokens"]
                    },
                    {
                      "name": "models/text-embedding-004",
                      "displayName": "Text Embedding 004",
                      "inputTokenLimit": 2048,
                      "supportedGenerationMethods": ["embedContent"]
                    },
                    {
                      "name": "models/gemini-2.5-flash-preview-tts",
                      "displayName": "Gemini 2.5 Flash TTS",
                      "inputTokenLimit": 8192,
                      "supportedGenerationMethods": ["generateContent"]
                    },
                    {
                      "name": "models/gemini-2.5-flash-native-audio-preview-09-2025",
                      "displayName": "Gemini 2.5 Flash Native Audio",
                      "inputTokenLimit": 131072,
                      "supportedGenerationMethods": ["generateContent", "bidiGenerateContent"]
                    },
                    {
                      "name": "models/gemini-2.0-flash-live-001",
                      "displayName": "Gemini 2.0 Flash Live",
                      "inputTokenLimit": 131072,
                      "supportedGenerationMethods": ["bidiGenerateContent"]
                    },
                    {
                      "name": "models/gemini-2.5-flash-image-preview",
                      "displayName": "Gemini 2.5 Flash Image",
                      "inputTokenLimit": 32768,
                      "supportedGenerationMethods": ["generateContent"]
                    }
                  ],
                  "nextPageToken": "page-2-token"
                }
                """
                return AIHTTPResponse(statusCode: 200, data: Data(page1.utf8))
            }

            if urlStr.contains("pageToken=page-2-token") {
                let page2 = """
                {
                  "models": [
                    {
                      "name": "models/gemini-2.5-flash",
                      "displayName": "Gemini 2.5 Flash Duplicate",
                      "inputTokenLimit": 1048576,
                      "supportedGenerationMethods": ["generateContent"]
                    },
                    {
                      "name": "models/gemini-decision-1",
                      "displayName": "Gemini Decision 1",
                      "inputTokenLimit": 131072,
                      "supportedGenerationMethods": ["createDecision"]
                    },
                    {
                      "name": "models/gemini-decision-2",
                      "displayName": "Gemini Decision 2",
                      "inputTokenLimit": 262144,
                      "supportedGenerationMethods": ["decisions"]
                    }
                  ]
                }
                """
                return AIHTTPResponse(statusCode: 200, data: Data(page2.utf8))
            }

            XCTFail("Unexpected URL: \(urlStr)")
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let client = AIProviderClient()
        let models = try await client.fetchModels(
            provider: .google,
            apiKey: "AIza-test",
            customBaseURL: nil,
            transport: transport
        )

        let requestedURLs = transport.requests.compactMap { $0.url?.absoluteString }
        XCTAssertEqual(requestedURLs.count, 2)
        XCTAssertTrue(requestedURLs[0].contains("pageSize=1000"))
        XCTAssertTrue(requestedURLs[1].contains("pageSize=1000"))
        XCTAssertTrue(requestedURLs[1].contains("pageToken=page-2-token"))

        // Deduplicated & excludes embedding/TTS/Live/native-audio/image models, keeps text + both decision models
        XCTAssertEqual(models.map(\.id), ["gemini-2.5-flash", "gemini-decision-1", "gemini-decision-2"])

        let flash = try XCTUnwrap(models.first { $0.id == "gemini-2.5-flash" })
        let dec1 = try XCTUnwrap(models.first { $0.id == "gemini-decision-1" })
        let dec2 = try XCTUnwrap(models.first { $0.id == "gemini-decision-2" })

        XCTAssertEqual(flash.capability, .textGeneration)
        XCTAssertEqual(dec1.capability, .decisionOnly)
        XCTAssertEqual(dec2.capability, .decisionOnly)

        XCTAssertTrue(flash.isEligible(for: .text))
        XCTAssertFalse(flash.isEligible(for: .decision))
        XCTAssertFalse(dec1.isEligible(for: .text))
        XCTAssertTrue(dec1.isEligible(for: .decision))
        XCTAssertFalse(dec2.isEligible(for: .text))
        XCTAssertTrue(dec2.isEligible(for: .decision))
    }

    func testGoogleFetchModelsRespectsMaxPageLimitGuardAgainstInfinitePagination() async throws {
        let transport = MockAIHTTPTransport { _, idx in
            let pageNum = idx + 1
            let payload = """
            {
              "models": [
                {
                  "name": "models/gemini-page-\(pageNum)",
                  "displayName": "Gemini Page \(pageNum)",
                  "inputTokenLimit": 32768,
                  "supportedGenerationMethods": ["generateContent"]
                }
              ],
              "nextPageToken": "next-\(pageNum)"
            }
            """
            return AIHTTPResponse(statusCode: 200, data: Data(payload.utf8))
        }

        let client = AIProviderClient()
        let models = try await client.fetchModels(
            provider: .google,
            apiKey: "AIza-test",
            customBaseURL: nil,
            transport: transport
        )

        XCTAssertEqual(transport.requests.count, AIProviderClient.maxGoogleModelListPages)
        XCTAssertEqual(models.count, AIProviderClient.maxGoogleModelListPages)
    }

    func testGoogleFetchModelsStopsImmediatelyWhenNextPageTokenRepeats() async throws {
        let transport = MockAIHTTPTransport { _, _ in
            let payload = """
            {
              "models": [
                {
                  "name": "models/gemini-2.5-flash",
                  "supportedGenerationMethods": ["generateContent"]
                }
              ],
              "nextPageToken": "stuck-token"
            }
            """
            return AIHTTPResponse(statusCode: 200, data: Data(payload.utf8))
        }

        let client = AIProviderClient()
        let models = try await client.fetchModels(
            provider: .google,
            apiKey: "AIza-test",
            customBaseURL: nil,
            transport: transport
        )

        XCTAssertEqual(transport.requests.count, 2, "Should stop once a repeated nextPageToken is detected")
        XCTAssertEqual(models.map(\.id), ["gemini-2.5-flash"])
    }

    func testGoogleModelDiscoveryExcludesAllNonTextModalitiesWhilePreservingTextAndDecisionModels() async throws {
        let transport = MockAIHTTPTransport { _, _ in
            let payload = """
            {
              "models": [
                {
                  "name": "models/gemini-2.5-flash",
                  "displayName": "Gemini 2.5 Flash",
                  "inputTokenLimit": 1048576,
                  "supportedGenerationMethods": ["generateContent", "countTokens"]
                },
                {
                  "name": "models/gemma-4-26b-a4b-it",
                  "displayName": "Gemma 4 26B IT",
                  "inputTokenLimit": 131072,
                  "supportedGenerationMethods": ["generateContent"]
                },
                {
                  "name": "models/gemma-4-31b-it",
                  "displayName": "Gemma 4 31B IT",
                  "inputTokenLimit": 131072,
                  "supportedGenerationMethods": ["generateContent"]
                },
                {
                  "name": "models/gemini-flash-latest",
                  "displayName": "Gemini Flash Latest",
                  "inputTokenLimit": 1048576,
                  "supportedGenerationMethods": ["generateContent"]
                },
                {
                  "name": "models/gemini-olive-preview",
                  "displayName": "Gemini Olive Segment Boundary Control",
                  "inputTokenLimit": 65536,
                  "supportedGenerationMethods": ["generateContent"]
                },
                {
                  "name": "models/gemini-decision-1",
                  "displayName": "Gemini Decision 1",
                  "inputTokenLimit": 131072,
                  "supportedGenerationMethods": ["createDecision"]
                },
                {
                  "name": "models/gemini-decision-2",
                  "displayName": "Gemini Decision 2",
                  "inputTokenLimit": 262144,
                  "supportedGenerationMethods": ["decisions"]
                },
                {
                  "name": "models/gemini-classifier-preview",
                  "displayName": "Method Detected Decision Model",
                  "inputTokenLimit": 65536,
                  "supportedGenerationMethods": ["createDecision"]
                },
                {
                  "name": "models/gemini-2.5-flash-preview-tts",
                  "displayName": "Gemini 2.5 Flash TTS",
                  "supportedGenerationMethods": ["generateContent"]
                },
                {
                  "name": "models/gemini-2.5-pro-preview-tts",
                  "displayName": "Gemini 2.5 Pro TTS",
                  "supportedGenerationMethods": ["generateContent"]
                },
                {
                  "name": "models/gemini-2.5-flash-native-audio-preview-09-2025",
                  "displayName": "Gemini 2.5 Flash Native Audio",
                  "supportedGenerationMethods": ["generateContent", "bidiGenerateContent"]
                },
                {
                  "name": "models/gemini-2.0-flash-live-001",
                  "displayName": "Gemini 2.0 Flash Live",
                  "supportedGenerationMethods": ["bidiGenerateContent"]
                },
                {
                  "name": "models/gemini-2.0-flash-bidi-only",
                  "displayName": "Gemini 2.0 Flash Bidi Only",
                  "supportedGenerationMethods": ["bidiGenerateContent"]
                },
                {
                  "name": "models/gemini-2.0-flash-live-preview",
                  "displayName": "Gemini 2.0 Flash Live With GenerateContent",
                  "supportedGenerationMethods": ["generateContent", "bidiGenerateContent"]
                },
                {
                  "name": "models/gemini-2.5-flash-image-preview",
                  "displayName": "Gemini 2.5 Flash Image",
                  "supportedGenerationMethods": ["generateContent"]
                },
                {
                  "name": "models/imagen-3.0-generate-002",
                  "displayName": "Imagen 3",
                  "supportedGenerationMethods": ["generateContent"]
                },
                {
                  "name": "models/veo-2.0-generate-001",
                  "displayName": "Veo 2",
                  "supportedGenerationMethods": ["generateContent"]
                },
                {
                  "name": "models/gemini-embedding-001",
                  "displayName": "Gemini Embedding 001",
                  "supportedGenerationMethods": ["generateContent"]
                },
                {
                  "name": "models/text-embedding-004",
                  "displayName": "Text Embedding 004",
                  "supportedGenerationMethods": ["embedContent"]
                },
                {
                  "name": "models/lyria-realtime-exp",
                  "displayName": "Lyria Realtime",
                  "supportedGenerationMethods": ["generateContent"]
                },
                {
                  "name": "models/chirp-2.0",
                  "displayName": "Chirp 2.0",
                  "supportedGenerationMethods": ["generateContent"]
                },
                {
                  "name": "models/gemini_2.5_tts",
                  "displayName": "Underscore TTS Variant",
                  "supportedGenerationMethods": ["generateContent"]
                },
                {
                  "name": "models/gemini.audio.v1",
                  "displayName": "Dot Audio Variant",
                  "supportedGenerationMethods": ["generateContent"]
                }
              ]
            }
            """
            return AIHTTPResponse(statusCode: 200, data: Data(payload.utf8))
        }

        let client = AIProviderClient()
        let models = try await client.fetchModels(
            provider: .google,
            apiKey: "AIza-test",
            customBaseURL: nil,
            transport: transport
        )

        let textIds = models.filter { $0.isEligible(for: .text) }.map(\.id)
        let decisionIds = models.filter { $0.isEligible(for: .decision) }.map(\.id)

        XCTAssertEqual(textIds, [
            "gemini-2.5-flash",
            "gemma-4-26b-a4b-it",
            "gemma-4-31b-it",
            "gemini-flash-latest",
            "gemini-olive-preview"
        ])
        XCTAssertEqual(decisionIds, [
            "gemini-decision-1",
            "gemini-decision-2",
            "gemini-classifier-preview"
        ])
    }

    // MARK: - Slice 2: Google Native Decisions API & Proper Noun Queue Routing (#115)

    func testGoogleDecisionsAPIRequestAssemblyAndFullZeroToOneProbabilityBoundaryParsing() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            let urlStr = req.url?.absoluteString ?? ""
            XCTAssertEqual(req.httpMethod, "POST")
            XCTAssertTrue(urlStr.hasSuffix("/v1beta/decisions"), "Expected /v1beta/decisions, got \(urlStr)")
            XCTAssertEqual(req.value(forHTTPHeaderField: "x-goog-api-key"), "AIza-decision-key")

            let bodyObj = try XCTUnwrap(
                req.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            )
            XCTAssertEqual(bodyObj["model"] as? String, "gemini-decision-2")
            XCTAssertTrue((bodyObj["input"] as? String)?.contains("Kubernetes") == true)
            let questions = try XCTUnwrap(bodyObj["questions"] as? [String: [String: Any]])
            XCTAssertEqual(questions.count, 5)
            for (_, q) in questions {
                XCTAssertEqual(q["type"] as? String, "noul")
                XCTAssertFalse((q["instructions"] as? String ?? "").isEmpty)
            }

            let responseJSON = """
            {
              "answers": {
                "q0": { "type": "noul", "noul": 0.0, "confidence": 1.0 },
                "q1": { "type": "noul", "noul": 0.49, "confidence": 0.51 },
                "q2": { "type": "noul", "noul": 0.5, "confidence": 0.5 },
                "q3": { "type": "noul", "noul": 0.99, "confidence": 0.99 },
                "q4": { "type": "noul", "noul": 1.0, "confidence": 1.0 }
              },
              "usage": {
                "total_input_tokens": 180,
                "total_output_tokens": 0,
                "total_tokens": 180
              }
            }
            """
            return AIHTTPResponse(statusCode: 200, data: Data(responseJSON.utf8))
        }

        let client = AIProviderClient()
        let result = try await client.evaluateGoogleDecisions(
            modelId: "gemini-decision-2",
            apiKey: "AIza-decision-key",
            input: "Article Title: Infra\nTeams run Kubernetes and PyTorch.",
            questions: [
                GoogleDecisionNoulQuestion(id: "q0", instructions: "Is 'Teams' a domain proper noun?"),
                GoogleDecisionNoulQuestion(id: "q1", instructions: "Is 'Infra' a domain proper noun?"),
                GoogleDecisionNoulQuestion(id: "q2", instructions: "Is 'Docker' a domain proper noun?"),
                GoogleDecisionNoulQuestion(id: "q3", instructions: "Is 'PyTorch' a domain proper noun?"),
                GoogleDecisionNoulQuestion(id: "q4", instructions: "Is 'Kubernetes' a domain proper noun?")
            ],
            transport: transport
        )

        XCTAssertEqual(result.totalTokens, 180)
        XCTAssertEqual(result.probabilitiesByQuestionId["q0"] ?? -1, 0.0, accuracy: 1e-6)
        XCTAssertEqual(result.probabilitiesByQuestionId["q1"] ?? -1, 0.49, accuracy: 1e-6)
        XCTAssertEqual(result.probabilitiesByQuestionId["q2"] ?? -1, 0.5, accuracy: 1e-6)
        XCTAssertEqual(result.probabilitiesByQuestionId["q3"] ?? -1, 0.99, accuracy: 1e-6)
        XCTAssertEqual(result.probabilitiesByQuestionId["q4"] ?? -1, 1.0, accuracy: 1e-6)
    }

    func testProperNounBatchRoutesGoogleDecisionModelToNativeDecisionsAPIAndSupportsFallbackWithinDecisionQueueOnly() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            let urlStr = req.url?.absoluteString ?? ""
            let bodyObj = req.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }

            // 1. Google gemini-decision-2 hits native POST /v1beta/decisions
            if urlStr.hasSuffix("/v1beta/decisions"),
               let model = bodyObj?["model"] as? String {
                if model == "gemini-decision-2" {
                    let questions = bodyObj?["questions"] as? [String: [String: Any]] ?? [:]
                    var answers: [String: [String: Any]] = [:]
                    for (qId, qBody) in questions {
                        let instr = (qBody["instructions"] as? String ?? "").lowercased()
                        let prob: Double = (instr.contains("kubernetes") || instr.contains("pytorch")) ? 1.0 : 0.0
                        answers[qId] = ["type": "noul", "noul": prob, "confidence": 1.0]
                    }
                    let resp: [String: Any] = [
                        "answers": answers,
                        "usage": ["total_input_tokens": 90, "total_output_tokens": 0, "total_tokens": 90]
                    ]
                    let data = try! JSONSerialization.data(withJSONObject: resp)
                    return AIHTTPResponse(statusCode: 200, data: data)
                }
                if model == "gemini-decision-1" {
                    // Simulate 429 rate limit on gemini-decision-1 to verify fallback to JSON text model in decision queue
                    return AIHTTPResponse(
                        statusCode: 429,
                        data: Data(#"{"error":{"message":"RESOURCE_EXHAUSTED"}}"#.utf8),
                        headers: ["Retry-After": "120"]
                    )
                }
            }

            // 2. General text model in decision queue (OpenAI gpt-4.1-nano) stays on JSON chat/completions path
            if urlStr.contains("api.openai.com/v1/chat/completions"),
               let model = bodyObj?["model"] as? String,
               model == "gpt-4.1-nano" {
                let ok = #"{"choices":[{"message":{"content":"{\"proper_nouns\":[\"Docker\"]}"}}],"usage":{"total_tokens":55}}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }

            XCTFail("Unexpected request (must never hit textModels): \(urlStr)")
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [
            .google: "AIza-valid",
            .openai: "sk-openai",
            .anthropic: "sk-anthropic"
        ])
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: transport,
            apiKeyStore: keyStore
        )

        let textModel = AIModelConfig(provider: .anthropic, modelId: "claude-3-5-haiku-latest")
        let decision2 = AIModelConfig(provider: .google, modelId: "gemini-decision-2")
        let decision1 = AIModelConfig(provider: .google, modelId: "gemini-decision-1")
        let decisionJSON = AIModelConfig(provider: .openai, modelId: "gpt-4.1-nano")

        XCTAssertEqual(decision2.decisionExecutionModeLabel, "Decisions API")
        XCTAssertEqual(decision1.decisionExecutionModeLabel, "Decisions API")
        XCTAssertEqual(decisionJSON.decisionExecutionModeLabel, "JSON 分類")
        XCTAssertEqual(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash").decisionExecutionModeLabel, "JSON 分類")

        // Case A: Google gemini-decision-2 uses native /v1beta/decisions and accepts 1.0 / rejects 0.0
        try service.saveAISettingsConfig(AISettingsConfig(
            textModels: [textModel],
            decisionModels: [decision2]
        ))
        let articleA = try service.importArticle(
            title: "ML Systems",
            rawBody: "Teams train models with PyTorch on Kubernetes clusters."
        )
        let outcomeA = try await service.detectArticleProperNounsIfNeeded(articleId: articleA.id)
        XCTAssertEqual(Set(outcomeA.detected.map(\.lemma)), Set(["pytorch", "kubernetes"]))
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertTrue(transport.requests[0].url?.absoluteString.hasSuffix("/v1beta/decisions") == true)

        // Case B: gemini-decision-1 gets 429 -> falls back within decisionModels to OpenAI JSON model (NEVER textModels)
        try service.saveAISettingsConfig(AISettingsConfig(
            textModels: [textModel],
            decisionModels: [decision1, decisionJSON]
        ))
        let articleB = try service.importArticle(
            title: "Containers",
            rawBody: "Developers package services with Docker every week."
        )
        let outcomeB = try await service.detectArticleProperNounsIfNeeded(articleId: articleB.id)
        XCTAssertEqual(outcomeB.detected.map(\.term), ["Docker"])
        XCTAssertFalse(transport.requests.contains(where: { $0.url?.absoluteString.contains("anthropic") == true }))

        // Case C: Only cooled-down gemini-decision-1 in decisionModels -> throws noAvailableModel, never touches textModels
        let countBeforeC = transport.requests.count
        try service.saveAISettingsConfig(AISettingsConfig(
            textModels: [textModel],
            decisionModels: [decision1]
        ))
        let articleC = try service.importArticle(
            title: "Cooled Down",
            rawBody: "Redis handles caching."
        )
        do {
            _ = try await service.detectArticleProperNounsIfNeeded(articleId: articleC.id)
            XCTFail("Expected noAvailableModel when all decision models are cooled down")
        } catch let err as AIError {
            if case .noAvailableModel = err { } else { XCTFail("Unexpected AIError: \(err)") }
        }
        XCTAssertEqual(transport.requests.count, countBeforeC, "Must never fall back to textModels")
    }
}
