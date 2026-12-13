import Foundation
import ReadingCore

public enum OnboardingAIVerificationError: Error, LocalizedError, Equatable, Sendable {
    case noAvailableModels(provider: AIProviderKind)

    public var errorDescription: String? {
        switch self {
        case .noAvailableModels(let provider):
            return "\(provider.displayName) 連線成功，但未回傳任何可用文字模型，請確認端點或帳號權限。"
        }
    }
}

/// Phase 4-3 真實零生成額度 AI 驗證器（#106）：
/// 支援 Google AI Studio、OpenAI、Anthropic Claude、OpenRouter 與相容 OpenAI 本機端點，
/// 僅透過 `GET /models`（以及 OpenRouter 零額度 `/key` 驗證）確認金鑰／端點有效並取得可用模型，絕不消耗生成額度。
@MainActor
public final class ZeroQuotaOnboardingAIVerifier: OnboardingAIVerifying {
    private let transport: any AIHTTPTransport
    private let client: AIProviderClient

    public init(
        transport: any AIHTTPTransport = URLSessionAITransport(),
        client: AIProviderClient = AIProviderClient()
    ) {
        self.transport = transport
        self.client = client
    }

    public func verifyAndConnect(_ request: OnboardingAIConnectionRequest) async throws -> OnboardingAIConnectionOutcome {
        let trimmedKey = request.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBase = request.customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)

        if request.provider.requiresAPIKey && trimmedKey.isEmpty {
            throw AIError.missingAPIKey(provider: request.provider)
        }

        // OpenRouter 的 `/models` 屬公開目錄；先呼叫零額度 `GET /key` 確認金鑰確實有效。
        if request.provider == .openrouter {
            try await verifyOpenRouterKey(apiKey: trimmedKey)
        }

        let discovered = try await client.fetchModels(
            provider: request.provider,
            apiKey: trimmedKey,
            customBaseURL: trimmedBase.isEmpty ? nil : trimmedBase,
            transport: transport
        )

        guard let primary = Self.pickPrimaryModel(for: request.provider, from: discovered) else {
            throw OnboardingAIVerificationError.noAvailableModels(provider: request.provider)
        }

        return OnboardingAIConnectionOutcome(
            provider: request.provider,
            primaryModelId: primary.id,
            discoveredCount: discovered.count,
            primaryInputTokenLimit: primary.inputTokenLimit
        )
    }

    private func verifyOpenRouterKey(apiKey: String) async throws {
        guard let url = URL(string: "\(AIProviderKind.openrouter.defaultBaseURL)/key") else {
            return
        }
        var keyRequest = URLRequest(url: url)
        keyRequest.httpMethod = "GET"
        keyRequest.timeoutInterval = 15
        keyRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        keyRequest.setValue("Glossa", forHTTPHeaderField: "X-Title")

        let response: AIHTTPResponse
        do {
            response = try await transport.send(keyRequest)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as AIError {
            throw error
        } catch {
            throw AIError.networkError(error.localizedDescription)
        }

        if response.statusCode == 401 || response.statusCode == 403 {
            throw AIError.invalidAPIKey(provider: .openrouter, detail: nil)
        }
    }

    public static func pickPrimaryModel(
        for provider: AIProviderKind,
        from models: [AIDiscoveredModel]
    ) -> AIDiscoveredModel? {
        guard !models.isEmpty else { return nil }

        let textModels = models.filter { model in
            let lower = model.id.lowercased()
            let nonTextMarkers = ["embedding", "imagen", "veo", "whisper", "tts", "dall-e", "moderation", "audio", "realtime"]
            return !nonTextMarkers.contains { lower.contains($0) }
        }
        let candidates = textModels.isEmpty ? models : textModels

        let preferredMatchers: [(AIDiscoveredModel) -> Bool]
        switch provider {
        case .google:
            preferredMatchers = [
                { $0.id.lowercased() == "gemini-2.5-flash" },
                { $0.id.lowercased() == "gemini-2.5-flash-lite" },
                { $0.id.lowercased().contains("gemini-2.5-flash") },
                { $0.id.lowercased().contains("flash") },
                { $0.id.lowercased().contains("gemini") }
            ]
        case .openai:
            preferredMatchers = [
                { $0.id.lowercased() == "gpt-4.1-mini" },
                { $0.id.lowercased() == "gpt-4o-mini" },
                { $0.id.lowercased().contains("mini") },
                { $0.id.lowercased().contains("gpt") }
            ]
        case .anthropic:
            preferredMatchers = [
                { $0.id.lowercased().contains("haiku") },
                { $0.id.lowercased().contains("sonnet") },
                { $0.id.lowercased().contains("claude") }
            ]
        case .openrouter:
            preferredMatchers = [
                { $0.id.lowercased().contains("gemini-2.5-flash") },
                { $0.id.lowercased().contains(":free") },
                { $0.id.lowercased().contains("mini") }
            ]
        case .openaiCompatible:
            preferredMatchers = []
        }

        for match in preferredMatchers {
            if let hit = candidates.first(where: match) {
                return hit
            }
        }
        return candidates.first
    }
}
