import Foundation

/// Low-level HTTP encoder/decoder for multi-provider AI REST endpoints.
public struct AIProviderClient: Sendable {
    public static let googleModelsPageSize: Int = 1000
    public static let maxGoogleModelListPages: Int = 20

    public struct RawGenerationResult: Sendable, Equatable {
        public let text: String
        public let totalTokens: Int?
    }

    public struct RawDecisionEvaluationResult: Sendable, Equatable {
        public let probabilitiesByQuestionId: [String: Double]
        public let totalTokens: Int?
    }

    public init() {}

    // MARK: - Dynamic Model Discovery

    public func fetchModels(
        provider: AIProviderKind,
        apiKey: String?,
        customBaseURL: String?,
        transport: any AIHTTPTransport
    ) async throws -> [AIDiscoveredModel] {
        let cleanedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if provider.requiresAPIKey && cleanedKey.isEmpty {
            throw AIError.missingAPIKey(provider: provider)
        }

        if provider == .google {
            var allModels: [AIDiscoveredModel] = []
            var seenIds: Set<String> = []
            var seenPageTokens: Set<String> = []
            var pageToken: String? = nil

            for _ in 0..<Self.maxGoogleModelListPages {
                try Task.checkCancellation()
                let request = try buildListModelsRequest(
                    provider: provider,
                    apiKey: cleanedKey,
                    customBaseURL: customBaseURL,
                    pageToken: pageToken
                )
                let response = try await performTransport(request, transport: transport)
                try validateHTTPResponse(response, provider: provider, modelId: "models")
                let page = try decodeGoogleModelsPage(data: response.data)
                for model in page.models {
                    let key = model.id.lowercased()
                    if seenIds.insert(key).inserted {
                        allModels.append(model)
                    }
                }
                guard let next = page.nextPageToken, !next.isEmpty else {
                    break
                }
                guard seenPageTokens.insert(next).inserted else {
                    break
                }
                pageToken = next
            }
            return allModels
        }

        let request = try buildListModelsRequest(
            provider: provider,
            apiKey: cleanedKey,
            customBaseURL: customBaseURL
        )
        let response = try await performTransport(request, transport: transport)
        try validateHTTPResponse(response, provider: provider, modelId: "models")
        return try decodeModelsResponse(provider: provider, data: response.data)
    }

    // MARK: - Text Generation (Locked to Lowest Thinking Level)

    public func generateText(
        provider: AIProviderKind,
        modelId: String,
        apiKey: String?,
        customBaseURL: String?,
        systemPrompt: String,
        userPrompt: String,
        maxOutputTokens: Int = 512,
        expectJSON: Bool = false,
        transport: any AIHTTPTransport
    ) async throws -> RawGenerationResult {
        let cleanedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if provider.requiresAPIKey && cleanedKey.isEmpty {
            throw AIError.missingAPIKey(provider: provider)
        }

        let request = try buildGenerateRequest(
            provider: provider,
            modelId: modelId,
            apiKey: cleanedKey,
            customBaseURL: customBaseURL,
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            maxOutputTokens: maxOutputTokens,
            expectJSON: expectJSON
        )
        let response = try await performTransport(request, transport: transport)
        try validateHTTPResponse(response, provider: provider, modelId: modelId)
        return try decodeGenerationResponse(provider: provider, data: response.data)
    }

    // MARK: - Google Native Decisions API (0 Output Tokens)

    public func evaluateGoogleDecisions(
        modelId: String,
        apiKey: String?,
        input: String,
        questions: [GoogleDecisionNoulQuestion],
        transport: any AIHTTPTransport
    ) async throws -> RawDecisionEvaluationResult {
        let cleanedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if cleanedKey.isEmpty {
            throw AIError.missingAPIKey(provider: .google)
        }
        guard !questions.isEmpty else {
            return RawDecisionEvaluationResult(probabilitiesByQuestionId: [:], totalTokens: 0)
        }

        let request = try buildGoogleDecisionsRequest(
            modelId: modelId,
            apiKey: cleanedKey,
            input: input,
            questions: questions
        )
        let response = try await performTransport(request, transport: transport)
        try validateHTTPResponse(response, provider: .google, modelId: modelId)
        return try decodeGoogleDecisionsResponse(data: response.data)
    }

    public func buildGoogleDecisionsRequest(
        modelId: String,
        apiKey: String,
        input: String,
        questions: [GoogleDecisionNoulQuestion]
    ) throws -> URLRequest {
        let base = try normalizedBaseURL(for: .google, customBaseURL: nil)
        let trimmedModel = modelId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: "\(base)/decisions") else {
            throw AIError.invalidEndpointURL("\(base)/decisions")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyAuthHeaders(to: &request, provider: .google, apiKey: apiKey)

        var questionsMap: [String: [String: Any]] = [:]
        questionsMap.reserveCapacity(questions.count)
        for question in questions {
            questionsMap[question.id] = [
                "type": "noul",
                "instructions": question.instructions
            ]
        }

        let payload: [String: Any] = [
            "model": trimmedModel,
            "input": input,
            "questions": questionsMap
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        return request
    }

    // MARK: - Request Builders

    public func buildListModelsRequest(
        provider: AIProviderKind,
        apiKey: String,
        customBaseURL: String?,
        pageToken: String? = nil
    ) throws -> URLRequest {
        let base = try normalizedBaseURL(for: provider, customBaseURL: customBaseURL)
        let url: URL
        if provider == .google {
            guard var components = URLComponents(string: "\(base)/models") else {
                throw AIError.invalidEndpointURL("\(base)/models")
            }
            var items = [URLQueryItem(name: "pageSize", value: "\(Self.googleModelsPageSize)")]
            if let token = pageToken?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
                items.append(URLQueryItem(name: "pageToken", value: token))
            }
            components.queryItems = items
            guard let built = components.url else {
                throw AIError.invalidEndpointURL("\(base)/models")
            }
            url = built
        } else {
            guard let built = URL(string: "\(base)/models") else {
                throw AIError.invalidEndpointURL("\(base)/models")
            }
            url = built
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        applyAuthHeaders(to: &request, provider: provider, apiKey: apiKey)
        return request
    }

    public func buildGenerateRequest(
        provider: AIProviderKind,
        modelId: String,
        apiKey: String,
        customBaseURL: String?,
        systemPrompt: String,
        userPrompt: String,
        maxOutputTokens: Int,
        expectJSON: Bool
    ) throws -> URLRequest {
        let base = try normalizedBaseURL(for: provider, customBaseURL: customBaseURL)
        let trimmedModel = modelId.trimmingCharacters(in: .whitespacesAndNewlines)

        switch provider {
        case .google:
            let encodedModel = trimmedModel.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trimmedModel
            guard let url = URL(string: "\(base)/models/\(encodedModel):generateContent") else {
                throw AIError.invalidEndpointURL("\(base)/models/\(encodedModel):generateContent")
            }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 30
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            applyAuthHeaders(to: &request, provider: provider, apiKey: apiKey)

            var genConfig: [String: Any] = [
                "temperature": 0.2,
                "maxOutputTokens": maxOutputTokens
            ]
            if expectJSON {
                genConfig["responseMimeType"] = "application/json"
            }
            if let thinkingConfig = Self.googleLowestThinkingConfig(for: trimmedModel) {
                genConfig["thinkingConfig"] = thinkingConfig
            }

            let payload: [String: Any] = [
                "systemInstruction": [
                    "parts": [["text": systemPrompt]]
                ],
                "contents": [
                    [
                        "role": "user",
                        "parts": [["text": userPrompt]]
                    ]
                ],
                "generationConfig": genConfig
            ]
            request.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            return request

        case .openai, .openrouter, .openaiCompatible:
            guard let url = URL(string: "\(base)/chat/completions") else {
                throw AIError.invalidEndpointURL("\(base)/chat/completions")
            }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 30
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            applyAuthHeaders(to: &request, provider: provider, apiKey: apiKey)

            var payload: [String: Any] = [
                "model": trimmedModel,
                "messages": [
                    ["role": "system", "content": systemPrompt],
                    ["role": "user", "content": userPrompt]
                ],
                "temperature": 0.2,
                "max_tokens": maxOutputTokens
            ]
            if expectJSON && provider != .openaiCompatible {
                payload["response_format"] = ["type": "json_object"]
            }
            if let effort = Self.openAILowestReasoningEffort(for: trimmedModel) {
                payload["reasoning_effort"] = effort
            }
            request.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            return request

        case .anthropic:
            guard let url = URL(string: "\(base)/messages") else {
                throw AIError.invalidEndpointURL("\(base)/messages")
            }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 30
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            applyAuthHeaders(to: &request, provider: provider, apiKey: apiKey)

            // Extended thinking is intentionally omitted (= lowest thinking level).
            let payload: [String: Any] = [
                "model": trimmedModel,
                "max_tokens": maxOutputTokens,
                "temperature": 0.2,
                "system": systemPrompt,
                "messages": [
                    ["role": "user", "content": userPrompt]
                ]
            ]
            request.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            return request
        }
    }

    /// Lowest supported thinking level per thinking-capable model family (ADR-0005).
    /// Returns `nil` for non-thinking models so providers do not reject the request with HTTP 400.
    public static func googleLowestThinkingConfig(for modelId: String) -> [String: Any]? {
        let lower = modelId.lowercased()
        if lower.contains("decision") {
            return nil
        }
        if lower.contains("gemini-2.5") {
            return ["thinkingBudget": 0]
        }
        if lower.contains("gemini-3") || lower.contains("gemini-4") || lower.contains("gemma-4") {
            return ["thinkingLevel": "minimal"]
        }
        if lower.contains("thinking") {
            return ["thinkingLevel": "low"]
        }
        return nil
    }

    public static func openAILowestReasoningEffort(for modelId: String) -> String? {
        let lower = modelId.lowercased()
        if lower.hasPrefix("o1") || lower.hasPrefix("o3") || lower.hasPrefix("o4") || lower.contains("gpt-5") {
            return "low"
        }
        return nil
    }

    private func normalizedBaseURL(for provider: AIProviderKind, customBaseURL: String?) throws -> String {
        let raw: String
        if provider.supportsCustomBaseURL {
            let trimmed = customBaseURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            raw = trimmed.isEmpty ? provider.defaultBaseURL : trimmed
        } else {
            raw = provider.defaultBaseURL
        }
        let cleaned = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
        guard let url = URL(string: cleaned), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", url.host != nil else {
            throw AIError.invalidEndpointURL(raw)
        }
        return cleaned
    }

    private func applyAuthHeaders(to request: inout URLRequest, provider: AIProviderKind, apiKey: String) {
        switch provider {
        case .google:
            if !apiKey.isEmpty {
                request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            }
        case .openai, .openaiCompatible:
            if !apiKey.isEmpty {
                request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }
        case .openrouter:
            if !apiKey.isEmpty {
                request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }
            request.setValue("Glossa", forHTTPHeaderField: "X-Title")
        case .anthropic:
            if !apiKey.isEmpty {
                request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            }
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        }
    }

    private func performTransport(_ request: URLRequest, transport: any AIHTTPTransport) async throws -> AIHTTPResponse {
        do {
            return try await transport.send(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch let error as AIError {
            throw error
        } catch {
            throw AIError.networkError(error.localizedDescription)
        }
    }

    // MARK: - Response Validation & Decoding

    private func validateHTTPResponse(_ response: AIHTTPResponse, provider: AIProviderKind, modelId: String) throws {
        if (200...299).contains(response.statusCode) {
            return
        }

        let bodyText = String(data: response.data, encoding: .utf8) ?? ""
        let lowerBody = bodyText.lowercased()
        let extractedMessage = extractErrorMessage(from: response.data) ?? bodyText.prefix(200).trimmingCharacters(in: .whitespacesAndNewlines)

        let isAuthError = response.statusCode == 401
            || response.statusCode == 403
            || lowerBody.contains("api_key_invalid")
            || lowerBody.contains("invalid_api_key")
            || lowerBody.contains("api key not valid")
            || lowerBody.contains("authentication_error")
            || lowerBody.contains("incorrect api key")

        if isAuthError {
            throw AIError.invalidAPIKey(provider: provider, detail: extractedMessage.isEmpty ? nil : String(extractedMessage))
        }

        if response.statusCode == 429 || lowerBody.contains("resource_exhausted") || lowerBody.contains("rate_limit") {
            let retryAfter = response.headerValue(forCaseInsensitiveName: "Retry-After").flatMap(Double.init)
            throw AIError.rateLimited(provider: provider, modelId: modelId, retryAfterSeconds: retryAfter)
        }

        throw AIError.httpError(statusCode: response.statusCode, message: String(extractedMessage))
    }

    private func extractErrorMessage(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let err = json["error"] as? [String: Any], let msg = err["message"] as? String {
            return msg
        }
        if let msg = json["message"] as? String {
            return msg
        }
        return nil
    }

    private static let excludedGoogleNonTextTokens: Set<String> = [
        "live", "tts", "audio", "image", "imagen", "veo", "embedding", "lyria", "chirp"
    ]

    /// Filters out Google Live/native-audio, TTS, image, video, and embedding models that are unsuitable for text generation.
    private static func isExcludedGoogleNonTextModelId(_ id: String) -> Bool {
        let tokens = id
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .components(separatedBy: CharacterSet(charactersIn: "-_."))
        return tokens.contains { excludedGoogleNonTextTokens.contains($0) }
    }

    private func decodeGoogleModelsPage(data: Data) throws -> (models: [AIDiscoveredModel], nextPageToken: String?) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIError.decodingError("模型清單回應不是有效的 JSON。")
        }
        let rawModels = root["models"] as? [[String: Any]] ?? []
        let parsed = rawModels.compactMap { item -> AIDiscoveredModel? in
            guard let rawName = item["name"] as? String else { return nil }
            let id = rawName.hasPrefix("models/") ? String(rawName.dropFirst("models/".count)) : rawName
            guard !id.isEmpty else { return nil }

            let methods = (item["supportedGenerationMethods"] as? [String]) ?? []
            let lowerMethods = Set(methods.map { $0.lowercased() })
            let supportsGenerateContent = lowerMethods.contains("generatecontent")
            let supportsDecisionMethod = lowerMethods.contains { $0.contains("decision") }
            let isDecisionNamed = AIModelConfig.isGoogleDecisionModelId(id)

            let capability: AIModelCapability
            if isDecisionNamed || (supportsDecisionMethod && !supportsGenerateContent) {
                capability = .decisionOnly
            } else if !lowerMethods.isEmpty && !supportsGenerateContent {
                return nil
            } else if Self.isExcludedGoogleNonTextModelId(id) {
                return nil
            } else {
                capability = .textGeneration
            }

            let displayName = (item["displayName"] as? String) ?? id
            let inputLimit = item["inputTokenLimit"] as? Int
            return AIDiscoveredModel(
                id: id,
                provider: .google,
                displayName: displayName,
                inputTokenLimit: inputLimit,
                capability: capability
            )
        }
        let nextToken = (root["nextPageToken"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (parsed, (nextToken?.isEmpty == false) ? nextToken : nil)
    }

    private func decodeModelsResponse(provider: AIProviderKind, data: Data) throws -> [AIDiscoveredModel] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIError.decodingError("模型清單回應不是有效的 JSON。")
        }

        switch provider {
        case .google:
            return try decodeGoogleModelsPage(data: data).models

        case .openai, .openrouter, .openaiCompatible, .anthropic:
            let list = (root["data"] as? [[String: Any]]) ?? (root["models"] as? [[String: Any]]) ?? []
            return list.compactMap { item -> AIDiscoveredModel? in
                guard let id = item["id"] as? String, !id.isEmpty else { return nil }
                let displayName = (item["display_name"] as? String)
                    ?? (item["name"] as? String)
                    ?? id
                let contextLimit = (item["context_length"] as? Int)
                    ?? (item["max_input_tokens"] as? Int)
                    ?? (item["context_window"] as? Int)
                    ?? (item["input_token_limit"] as? Int)
                return AIDiscoveredModel(
                    id: id,
                    provider: provider,
                    displayName: displayName,
                    inputTokenLimit: contextLimit,
                    capability: .textGeneration
                )
            }
        }
    }

    private func decodeGenerationResponse(provider: AIProviderKind, data: Data) throws -> RawGenerationResult {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIError.decodingError("生成回應不是有效的 JSON。")
        }

        switch provider {
        case .google:
            guard let candidates = root["candidates"] as? [[String: Any]],
                  let first = candidates.first,
                  let content = first["content"] as? [String: Any],
                  let parts = content["parts"] as? [[String: Any]] else {
                throw AIError.decodingError("Google AI Studio 回應缺少候選內容。")
            }
            let text = parts
                .filter { ($0["thought"] as? Bool) != true }
                .compactMap { $0["text"] as? String }
                .joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                throw AIError.decodingError("Google AI Studio 回傳空內容。")
            }
            let usage = root["usageMetadata"] as? [String: Any]
            let totalTokens = usage?["totalTokenCount"] as? Int
            return RawGenerationResult(text: text, totalTokens: totalTokens)

        case .openai, .openrouter, .openaiCompatible:
            guard let choices = root["choices"] as? [[String: Any]],
                  let first = choices.first,
                  let message = first["message"] as? [String: Any],
                  let content = message["content"] as? String else {
                throw AIError.decodingError("OpenAI 相容回應缺少訊息內容。")
            }
            let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                throw AIError.decodingError("OpenAI 相容模型回傳空內容。")
            }
            let usage = root["usage"] as? [String: Any]
            let totalTokens = usage?["total_tokens"] as? Int
            return RawGenerationResult(text: text, totalTokens: totalTokens)

        case .anthropic:
            guard let blocks = root["content"] as? [[String: Any]] else {
                throw AIError.decodingError("Anthropic 回應缺少內容區塊。")
            }
            let text = blocks
                .filter { ($0["type"] as? String) == "text" }
                .compactMap { $0["text"] as? String }
                .joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                throw AIError.decodingError("Anthropic 模型回傳空內容。")
            }
            let usage = root["usage"] as? [String: Any]
            let inTok = usage?["input_tokens"] as? Int ?? 0
            let outTok = usage?["output_tokens"] as? Int ?? 0
            let total = (inTok + outTok) > 0 ? (inTok + outTok) : nil
            return RawGenerationResult(text: text, totalTokens: total)
        }
    }

    private func decodeGoogleDecisionsResponse(data: Data) throws -> RawDecisionEvaluationResult {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIError.decodingError("Google Decisions API 回應不是有效的 JSON。")
        }
        guard let answers = root["answers"] as? [String: Any], !answers.isEmpty else {
            throw AIError.decodingError("Google Decisions API 回應缺少 answers 欄位。")
        }

        var probabilities: [String: Double] = [:]
        probabilities.reserveCapacity(answers.count)
        for (questionId, rawEntry) in answers {
            guard let entry = rawEntry as? [String: Any],
                  let rawProb = entry["noul"] as? NSNumber,
                  CFGetTypeID(rawProb) != CFBooleanGetTypeID() else {
                throw AIError.decodingError("Google Decisions API 回應題目 \(questionId) 缺少有效 noul 機率。")
            }
            let prob = rawProb.doubleValue
            guard prob.isFinite, prob >= 0.0, prob <= 1.0 else {
                throw AIError.decodingError("Google Decisions API 回應機率超出 [0, 1] 範圍：\(prob)")
            }
            probabilities[questionId] = prob
        }

        let usage = root["usage"] as? [String: Any]
        let usageMeta = root["usageMetadata"] as? [String: Any]
        let totalTokens: Int? = (usage?["total_tokens"] as? Int)
            ?? (usage?["totalTokens"] as? Int)
            ?? (usage?["total_input_tokens"] as? Int)
            ?? (usage?["totalInputTokens"] as? Int)
            ?? (usageMeta?["totalTokenCount"] as? Int)
            ?? (usageMeta?["promptTokenCount"] as? Int)

        return RawDecisionEvaluationResult(
            probabilitiesByQuestionId: probabilities,
            totalTokens: totalTokens
        )
    }
}
