import Foundation

// MARK: - Thin External Seams (ADR-0005 / #60)

/// Raw HTTP response returned by `AIHTTPTransport`.
public struct AIHTTPResponse: Sendable, Equatable {
    public let statusCode: Int
    public let data: Data
    public let headers: [String: String]

    public init(statusCode: Int, data: Data, headers: [String: String] = [:]) {
        self.statusCode = statusCode
        self.data = data
        self.headers = headers
    }

    public func headerValue(forCaseInsensitiveName name: String) -> String? {
        let target = name.lowercased()
        return headers.first(where: { $0.key.lowercased() == target })?.value
    }
}

/// Thin network boundary for all AI provider HTTP calls (model discovery, text generation, decision model).
public protocol AIHTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> AIHTTPResponse
}

/// Thin credential storage boundary isolating API keys from SQLite backups (macOS Keychain or local encrypted file in production).
public protocol APIKeyStoring: Sendable {
    /// True when the store has persisted credentials that have not yet been unlocked for this app binary
    /// and reading them synchronously on the main thread should be deferred to an async unlock flow.
    var requiresDeferredInteractiveUnlock: Bool { get }
    func apiKey(for provider: AIProviderKind) throws -> String?
    func setAPIKey(_ key: String?, for provider: AIProviderKind) throws
}

public extension APIKeyStoring {
    var requiresDeferredInteractiveUnlock: Bool { false }
}

/// Thread-safe in-memory API key store used in tests and non-Keychain environments.
public final class InMemoryAPIKeyStore: APIKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [AIProviderKind: String]

    public init(initialKeys: [AIProviderKind: String] = [:]) {
        self.storage = initialKeys
    }

    public func apiKey(for provider: AIProviderKind) throws -> String? {
        lock.withLock { storage[provider] }
    }

    public func setAPIKey(_ key: String?, for provider: AIProviderKind) throws {
        lock.withLock {
            let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmed.isEmpty {
                storage.removeValue(forKey: provider)
            } else {
                storage[provider] = trimmed
            }
        }
    }
}

// MARK: - AI Providers & Queue Configuration

public enum AIProviderKind: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case google
    case openai
    case anthropic
    case openrouter
    case openaiCompatible = "openai_compatible"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .google: return "Google AI Studio"
        case .openai: return "OpenAI"
        case .anthropic: return "Anthropic Claude"
        case .openrouter: return "OpenRouter"
        case .openaiCompatible: return "相容 OpenAI 自訂端點"
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .google: return "https://generativelanguage.googleapis.com/v1beta"
        case .openai: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com/v1"
        case .openrouter: return "https://openrouter.ai/api/v1"
        case .openaiCompatible: return "http://localhost:11434/v1"
        }
    }

    public var supportsCustomBaseURL: Bool {
        self == .openaiCompatible
    }

    /// Local OpenAI-compatible servers (e.g. Ollama / LM Studio) may not require a key.
    public var requiresAPIKey: Bool {
        self != .openaiCompatible
    }
}

public enum AIModelQueueKind: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case text
    case decision

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .text: return "文字模型"
        case .decision: return "決策模型"
        }
    }

    public var subtitle: String {
        switch self {
        case .text: return "整句翻譯、查詞補全、片語偵測與指代釐清"
        case .decision: return "專有名詞批次掃描，不跨清單退回文字模型"
        }
    }
}

public enum AIFeatureKind: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case translation
    case lookupAndBackfill
    case phraseDetection
    case coreference
    case properNounDetection

    public var id: String { rawValue }

    public var requiredQueue: AIModelQueueKind {
        self == .properNounDetection ? .decision : .text
    }

    public var displayTitle: String {
        switch self {
        case .translation: return "AI 整句翻譯"
        case .lookupAndBackfill: return "AI 查詞與詞典補全"
        case .phraseDetection: return "自動偵測片語"
        case .coreference: return "指代釐清"
        case .properNounDetection: return "自動偵測專有名詞"
        }
    }

    public var descriptionText: String {
        switch self {
        case .translation:
            return "關閉時自動改用 macOS 內建離線機翻（Apple Translation）"
        case .lookupAndBackfill:
            return "關閉時僅使用離線詞典與系統字典／翻譯，不跑 AI 語境釋義"
        case .phraseDetection:
            return "關閉時不自動掃描文章片語，僅保留離線詞典匹配與手動多包一字"
        case .coreference:
            return "關閉時停用指代釐清先行詞對應與閱讀區連線提示"
        case .properNounDetection:
            return "由決策模型批次掃描文章；關閉時仍可手動標記，不動既有詞條"
        }
    }

    public var emptyQueueLockHint: String {
        switch requiredQueue {
        case .text: return "需先加入至少一個文字模型"
        case .decision: return "需先加入至少一個決策模型"
        }
    }
}

public enum ProperNounDetectionMode: String, Codable, CaseIterable, Hashable, Sendable {
    case geminiDecision1 = "gemini-decision-1"
    case disabled = "off"

    public var displayTitle: String {
        switch self {
        case .geminiDecision1: return "gemini-decision-1"
        case .disabled: return "停用"
        }
    }
}

public enum AIModelCapability: String, Codable, Hashable, Sendable {
    case textGeneration
    case decisionOnly

    public var displayLabel: String {
        switch self {
        case .textGeneration: return "文字生成"
        case .decisionOnly: return "Decisions API（0 輸出 Token）"
        }
    }
}

public struct AIDiscoveredModel: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let provider: AIProviderKind
    public let displayName: String
    public let inputTokenLimit: Int?
    public let capability: AIModelCapability

    public init(
        id: String,
        provider: AIProviderKind,
        displayName: String? = nil,
        inputTokenLimit: Int? = nil,
        capability: AIModelCapability = .textGeneration
    ) {
        self.id = id
        self.provider = provider
        self.displayName = displayName ?? id
        self.inputTokenLimit = inputTokenLimit
        self.capability = capability
    }

    private enum CodingKeys: String, CodingKey {
        case id, provider, displayName, inputTokenLimit, capability
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.provider = try container.decode(AIProviderKind.self, forKey: .provider)
        self.displayName = try container.decodeIfPresent(String.self, forKey: .displayName) ?? self.id
        self.inputTokenLimit = try container.decodeIfPresent(Int.self, forKey: .inputTokenLimit)
        self.capability = try container.decodeIfPresent(AIModelCapability.self, forKey: .capability) ?? .textGeneration
    }

    public var isDecisionOnly: Bool {
        capability == .decisionOnly
    }

    public func isEligible(for queue: AIModelQueueKind) -> Bool {
        switch queue {
        case .text: return capability == .textGeneration
        case .decision: return capability == .decisionOnly
        }
    }

    public var formattedContextWindow: String {
        Self.formatTokenLimit(inputTokenLimit)
    }

    public static func formatTokenLimit(_ limit: Int?) -> String {
        guard let limit, limit > 0 else { return "自動" }
        if limit >= 1_000_000 {
            let m = Double(limit) / 1_000_000.0
            if abs(m - m.rounded()) < 0.05 {
                return "\(Int(m.rounded()))M"
            }
            return String(format: "%.1fM", m)
        }
        if limit >= 1_000 {
            let k = Double(limit) / 1_000.0
            return "\(Int(k.rounded()))K"
        }
        return "\(limit)"
    }
}

public struct AIModelConfig: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public var provider: AIProviderKind
    public var modelId: String
    public var inputTokenLimit: Int?
    public var rpmLimit: Int?
    public var tpmLimit: Int?
    public var rpdLimit: Int?
    public var isEnabled: Bool
    public var capability: AIModelCapability?

    public init(
        id: String? = nil,
        provider: AIProviderKind,
        modelId: String,
        inputTokenLimit: Int? = nil,
        rpmLimit: Int? = nil,
        tpmLimit: Int? = nil,
        rpdLimit: Int? = nil,
        isEnabled: Bool = true,
        capability: AIModelCapability? = nil
    ) {
        let cleanedModel = modelId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = id ?? "\(provider.rawValue)::\(cleanedModel)"
        self.provider = provider
        self.modelId = cleanedModel
        self.inputTokenLimit = inputTokenLimit
        self.rpmLimit = rpmLimit.flatMap { $0 > 0 ? $0 : nil }
        self.tpmLimit = tpmLimit.flatMap { $0 > 0 ? $0 : nil }
        self.rpdLimit = rpdLimit.flatMap { $0 > 0 ? $0 : nil }
        self.isEnabled = isEnabled
        self.capability = capability
    }

    public var formattedContextWindow: String {
        AIDiscoveredModel.formatTokenLimit(inputTokenLimit)
    }

    /// Identifies Google native Decisions API models (`gemini-decision-1`, `gemini-decision-2`, etc.).
    public static func isGoogleDecisionModelId(_ modelId: String) -> Bool {
        let lower = modelId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.hasPrefix("gemini-decision")
    }

    /// True when this model uses Google's native `POST /v1beta/decisions` endpoint instead of text/JSON generation.
    public var isGoogleNativeDecisionModel: Bool {
        guard provider == .google else { return false }
        return capability == .decisionOnly || Self.isGoogleDecisionModelId(modelId)
    }

    /// Human-readable execution mode badge displayed in the decision-queue list.
    public var decisionExecutionModeLabel: String {
        isGoogleNativeDecisionModel ? "Decisions API" : "JSON 分類"
    }
}

public struct AISettingsConfig: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var textModels: [AIModelConfig]
    public var decisionModels: [AIModelConfig]
    public var customOpenAIBaseURL: String
    public var customOpenAIEnabled: Bool
    public var aiTranslationEnabled: Bool
    public var aiLookupAndBackfillEnabled: Bool
    public var phraseDetectionEnabled: Bool
    public var coreferenceEnabled: Bool
    public var properNounDetectionEnabled: Bool

    /// Transient flag set only when decoding a pre-Phase-5-1 v1 config without `schemaVersion`.
    var needsLegacyDecisionMigration: Bool = false

    /// Backward-compatible alias for `textModels`.
    public var queue: [AIModelConfig] {
        get { textModels }
        set { textModels = newValue }
    }

    /// Backward-compatible bridge for legacy callers/tests.
    public var properNounDetectionMode: ProperNounDetectionMode {
        get { properNounDetectionEnabled ? .geminiDecision1 : .disabled }
        set { properNounDetectionEnabled = (newValue != .disabled) }
    }

    public init(
        textModels: [AIModelConfig] = [],
        decisionModels: [AIModelConfig] = [],
        customOpenAIBaseURL: String = AIProviderKind.openaiCompatible.defaultBaseURL,
        customOpenAIEnabled: Bool = false,
        aiTranslationEnabled: Bool = true,
        aiLookupAndBackfillEnabled: Bool = true,
        phraseDetectionEnabled: Bool = true,
        coreferenceEnabled: Bool = true,
        properNounDetectionEnabled: Bool = true,
        schemaVersion: Int = AISettingsConfig.currentSchemaVersion
    ) {
        self.schemaVersion = schemaVersion
        self.textModels = textModels
        self.decisionModels = decisionModels
        self.customOpenAIBaseURL = customOpenAIBaseURL
        self.customOpenAIEnabled = customOpenAIEnabled
        self.aiTranslationEnabled = aiTranslationEnabled
        self.aiLookupAndBackfillEnabled = aiLookupAndBackfillEnabled
        self.phraseDetectionEnabled = phraseDetectionEnabled
        self.coreferenceEnabled = coreferenceEnabled
        self.properNounDetectionEnabled = properNounDetectionEnabled
        self.needsLegacyDecisionMigration = false
    }

    /// Compatibility initializer for existing callers using `queue:`.
    public init(
        queue: [AIModelConfig],
        decisionModels: [AIModelConfig] = [],
        customOpenAIBaseURL: String = AIProviderKind.openaiCompatible.defaultBaseURL,
        properNounDetectionMode: ProperNounDetectionMode = .geminiDecision1,
        phraseDetectionEnabled: Bool = true
    ) {
        self.init(
            textModels: queue,
            decisionModels: decisionModels,
            customOpenAIBaseURL: customOpenAIBaseURL,
            aiTranslationEnabled: true,
            aiLookupAndBackfillEnabled: true,
            phraseDetectionEnabled: phraseDetectionEnabled,
            coreferenceEnabled: true,
            properNounDetectionEnabled: properNounDetectionMode != .disabled
        )
    }

    /// Compatibility initializer for callers passing only `properNounDetectionMode:`.
    public init(
        properNounDetectionMode: ProperNounDetectionMode,
        decisionModels: [AIModelConfig] = [],
        phraseDetectionEnabled: Bool = true
    ) {
        self.init(
            textModels: [],
            decisionModels: decisionModels,
            phraseDetectionEnabled: phraseDetectionEnabled,
            properNounDetectionEnabled: properNounDetectionMode != .disabled
        )
    }

    public func models(for queueKind: AIModelQueueKind) -> [AIModelConfig] {
        switch queueKind {
        case .text: return textModels
        case .decision: return decisionModels
        }
    }

    public mutating func setModels(_ models: [AIModelConfig], for queueKind: AIModelQueueKind) {
        switch queueKind {
        case .text: textModels = models
        case .decision: decisionModels = models
        }
    }

    public func isFeatureDesiredEnabled(_ feature: AIFeatureKind) -> Bool {
        switch feature {
        case .translation: return aiTranslationEnabled
        case .lookupAndBackfill: return aiLookupAndBackfillEnabled
        case .phraseDetection: return phraseDetectionEnabled
        case .coreference: return coreferenceEnabled
        case .properNounDetection: return properNounDetectionEnabled
        }
    }

    public mutating func setFeatureDesiredEnabled(_ enabled: Bool, for feature: AIFeatureKind) {
        switch feature {
        case .translation: aiTranslationEnabled = enabled
        case .lookupAndBackfill: aiLookupAndBackfillEnabled = enabled
        case .phraseDetection: phraseDetectionEnabled = enabled
        case .coreference: coreferenceEnabled = enabled
        case .properNounDetection: properNounDetectionEnabled = enabled
        }
    }

    public func isFeatureLocked(_ feature: AIFeatureKind) -> Bool {
        models(for: feature.requiredQueue).filter(\.isEnabled).isEmpty
    }

    public func isFeatureEffectiveEnabled(_ feature: AIFeatureKind) -> Bool {
        isFeatureDesiredEnabled(feature) && !isFeatureLocked(feature)
    }

    public var effectiveAITranslationEnabled: Bool { isFeatureEffectiveEnabled(.translation) }
    public var effectiveAILookupAndBackfillEnabled: Bool { isFeatureEffectiveEnabled(.lookupAndBackfill) }
    public var effectivePhraseDetectionEnabled: Bool { isFeatureEffectiveEnabled(.phraseDetection) }
    public var effectiveCoreferenceEnabled: Bool { isFeatureEffectiveEnabled(.coreference) }
    public var effectiveProperNounDetectionEnabled: Bool { isFeatureEffectiveEnabled(.properNounDetection) }

    public static func == (lhs: AISettingsConfig, rhs: AISettingsConfig) -> Bool {
        lhs.schemaVersion == rhs.schemaVersion
            && lhs.textModels == rhs.textModels
            && lhs.decisionModels == rhs.decisionModels
            && lhs.customOpenAIBaseURL == rhs.customOpenAIBaseURL
            && lhs.customOpenAIEnabled == rhs.customOpenAIEnabled
            && lhs.aiTranslationEnabled == rhs.aiTranslationEnabled
            && lhs.aiLookupAndBackfillEnabled == rhs.aiLookupAndBackfillEnabled
            && lhs.phraseDetectionEnabled == rhs.phraseDetectionEnabled
            && lhs.coreferenceEnabled == rhs.coreferenceEnabled
            && lhs.properNounDetectionEnabled == rhs.properNounDetectionEnabled
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(schemaVersion)
        hasher.combine(textModels)
        hasher.combine(decisionModels)
        hasher.combine(customOpenAIBaseURL)
        hasher.combine(customOpenAIEnabled)
        hasher.combine(aiTranslationEnabled)
        hasher.combine(aiLookupAndBackfillEnabled)
        hasher.combine(phraseDetectionEnabled)
        hasher.combine(coreferenceEnabled)
        hasher.combine(properNounDetectionEnabled)
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case textModels
        case decisionModels
        case queue
        case customOpenAIBaseURL
        case customOpenAIEnabled
        case properNounDetectionMode
        case aiTranslationEnabled
        case aiLookupAndBackfillEnabled
        case phraseDetectionEnabled
        case coreferenceEnabled
        case properNounDetectionEnabled
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion)
        self.schemaVersion = decodedVersion ?? Self.currentSchemaVersion

        if let explicitText = try container.decodeIfPresent([AIModelConfig].self, forKey: .textModels) {
            self.textModels = explicitText
        } else {
            self.textModels = try container.decodeIfPresent([AIModelConfig].self, forKey: .queue) ?? []
        }

        let explicitDecision = try container.decodeIfPresent([AIModelConfig].self, forKey: .decisionModels)
        self.decisionModels = explicitDecision ?? []

        self.customOpenAIBaseURL = try container.decodeIfPresent(String.self, forKey: .customOpenAIBaseURL)
            ?? AIProviderKind.openaiCompatible.defaultBaseURL
        self.customOpenAIEnabled = try container.decodeIfPresent(Bool.self, forKey: .customOpenAIEnabled)
            ?? (self.textModels.contains(where: { $0.provider == .openaiCompatible })
                || self.decisionModels.contains(where: { $0.provider == .openaiCompatible }))

        self.aiTranslationEnabled = try container.decodeIfPresent(Bool.self, forKey: .aiTranslationEnabled) ?? true
        self.aiLookupAndBackfillEnabled = try container.decodeIfPresent(Bool.self, forKey: .aiLookupAndBackfillEnabled) ?? true
        self.phraseDetectionEnabled = try container.decodeIfPresent(Bool.self, forKey: .phraseDetectionEnabled) ?? true
        self.coreferenceEnabled = try container.decodeIfPresent(Bool.self, forKey: .coreferenceEnabled) ?? true

        if let explicitProper = try container.decodeIfPresent(Bool.self, forKey: .properNounDetectionEnabled) {
            self.properNounDetectionEnabled = explicitProper
        } else if let legacyMode = try container.decodeIfPresent(ProperNounDetectionMode.self, forKey: .properNounDetectionMode) {
            self.properNounDetectionEnabled = (legacyMode != .disabled)
        } else {
            self.properNounDetectionEnabled = true
        }

        // Only trigger one-time legacy decision migration if this JSON came from pre-v2 (no schemaVersion & no decisionModels key)
        self.needsLegacyDecisionMigration = (decodedVersion == nil && explicitDecision == nil)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.currentSchemaVersion, forKey: .schemaVersion)
        try container.encode(textModels, forKey: .textModels)
        try container.encode(decisionModels, forKey: .decisionModels)
        try container.encode(customOpenAIBaseURL, forKey: .customOpenAIBaseURL)
        try container.encode(customOpenAIEnabled, forKey: .customOpenAIEnabled)
        try container.encode(aiTranslationEnabled, forKey: .aiTranslationEnabled)
        try container.encode(aiLookupAndBackfillEnabled, forKey: .aiLookupAndBackfillEnabled)
        try container.encode(phraseDetectionEnabled, forKey: .phraseDetectionEnabled)
        try container.encode(coreferenceEnabled, forKey: .coreferenceEnabled)
        try container.encode(properNounDetectionEnabled, forKey: .properNounDetectionEnabled)
    }
}

public struct AIModelRuntimeStatus: Equatable, Sendable {
    public let modelConfigId: String
    public let usedToday: Int
    public let cooldownUntil: Date?
    public let isProviderAuthInvalid: Bool

    public init(
        modelConfigId: String,
        usedToday: Int = 0,
        cooldownUntil: Date? = nil,
        isProviderAuthInvalid: Bool = false
    ) {
        self.modelConfigId = modelConfigId
        self.usedToday = usedToday
        self.cooldownUntil = cooldownUntil
        self.isProviderAuthInvalid = isProviderAuthInvalid
    }

    public func isInCooldown(at now: Date) -> Bool {
        guard let cooldownUntil else { return false }
        return now < cooldownUntil
    }
}

// MARK: - AI Errors & Execution Results

public enum AIError: Error, LocalizedError, Sendable, Equatable {
    case missingAPIKey(provider: AIProviderKind)
    case invalidAPIKey(provider: AIProviderKind, detail: String?)
    case rateLimited(provider: AIProviderKind, modelId: String, retryAfterSeconds: TimeInterval?)
    case invalidEndpointURL(String)
    case noAvailableModel(newlyInvalidProviders: [AIProviderKind])
    case httpError(statusCode: Int, message: String)
    case networkError(String)
    case decodingError(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey(let provider):
            return "請先輸入 \(provider.displayName) 的 API Key。"
        case .invalidAPIKey(let provider, let detail):
            if let detail, !detail.isEmpty {
                return "\(provider.displayName) 的 API Key 無效或權限不足（\(detail)），請檢查金鑰是否正確。"
            }
            return "\(provider.displayName) 的 API Key 無效或權限不足，請檢查金鑰是否正確。"
        case .rateLimited(_, let modelId, _):
            return "模型 \(modelId) 觸發頻率限制（429），已暫時冷卻並切換至下一順位。"
        case .invalidEndpointURL(let url):
            return "自訂端點網址格式無效：\(url)"
        case .noAvailableModel:
            return "目前沒有可用的 AI 模型，已切換回離線模式。"
        case .httpError(let statusCode, let message):
            return message.isEmpty ? "AI 服務回應錯誤（HTTP \(statusCode)）。" : "AI 服務錯誤（HTTP \(statusCode)）：\(message)"
        case .networkError(let message):
            return "無法連線至 AI 服務：\(message)"
        case .decodingError(let message):
            return "無法解析 AI 回應：\(message)"
        }
    }
}

public struct AITextGenerationResponse: Equatable, Sendable {
    public let text: String
    public let provider: AIProviderKind
    public let modelId: String
    public let totalTokens: Int
    public let newlyInvalidProviders: [AIProviderKind]

    public init(
        text: String,
        provider: AIProviderKind,
        modelId: String,
        totalTokens: Int,
        newlyInvalidProviders: [AIProviderKind] = []
    ) {
        self.text = text
        self.provider = provider
        self.modelId = modelId
        self.totalTokens = totalTokens
        self.newlyInvalidProviders = newlyInvalidProviders
    }
}

public struct GoogleDecisionNoulQuestion: Equatable, Sendable {
    public let id: String
    public let instructions: String

    public init(id: String, instructions: String) {
        self.id = id
        self.instructions = instructions
    }
}

public struct AIDecisionClassificationResponse: Equatable, Sendable {
    public let selectedTerms: [String]
    public let provider: AIProviderKind
    public let modelId: String
    public let usedNativeDecisionsAPI: Bool
    public let totalTokens: Int
    public let newlyInvalidProviders: [AIProviderKind]

    public init(
        selectedTerms: [String],
        provider: AIProviderKind,
        modelId: String,
        usedNativeDecisionsAPI: Bool,
        totalTokens: Int,
        newlyInvalidProviders: [AIProviderKind] = []
    ) {
        self.selectedTerms = selectedTerms
        self.provider = provider
        self.modelId = modelId
        self.usedNativeDecisionsAPI = usedNativeDecisionsAPI
        self.totalTokens = totalTokens
        self.newlyInvalidProviders = newlyInvalidProviders
    }
}

// MARK: - Context Window Builder (ADR-0005)

/// Strictly bounded prompt context: article title + current focus sentence + up to 2 preceding and 2 following sentences.
public struct AIContextWindow: Equatable, Sendable {
    public let articleTitle: String
    public let targetSentence: String
    public let precedingSentences: [String]
    public let followingSentences: [String]

    public init(
        articleTitle: String,
        targetSentence: String,
        precedingSentences: [String],
        followingSentences: [String]
    ) {
        self.articleTitle = articleTitle
        self.targetSentence = targetSentence
        self.precedingSentences = precedingSentences
        self.followingSentences = followingSentences
    }

    /// Builds a bounded context window that auto-shrinks for models with small `inputTokenLimit`,
    /// and never includes the full article.
    public static func build(
        articleTitle: String,
        focusUnits: [FocusUnit],
        focusIndex: Int,
        inputTokenLimit: Int?
    ) -> AIContextWindow {
        guard focusIndex >= 0 && focusIndex < focusUnits.count else {
            return AIContextWindow(
                articleTitle: articleTitle,
                targetSentence: "",
                precedingSentences: [],
                followingSentences: []
            )
        }

        let target = focusUnits[focusIndex].text
        let radius: Int
        if let limit = inputTokenLimit {
            if limit <= 1_536 {
                radius = 0
            } else if limit <= 4_096 {
                radius = 1
            } else {
                radius = 2
            }
        } else {
            radius = 2
        }

        var preceding: [String] = []
        var following: [String] = []
        if radius > 0 {
            let start = max(0, focusIndex - radius)
            if start < focusIndex {
                for idx in start..<focusIndex {
                    let unit = focusUnits[idx]
                    if !unit.isTitle {
                        preceding.append(unit.text)
                    }
                }
            }
            let end = min(focusUnits.count - 1, focusIndex + radius)
            if focusIndex < end {
                for idx in (focusIndex + 1)...end {
                    following.append(focusUnits[idx].text)
                }
            }
        }

        return AIContextWindow(
            articleTitle: articleTitle,
            targetSentence: target,
            precedingSentences: preceding,
            followingSentences: following
        )
    }

    public var estimatedTokens: Int {
        let chars = articleTitle.count
            + targetSentence.count
            + precedingSentences.reduce(0) { $0 + $1.count }
            + followingSentences.reduce(0) { $0 + $1.count }
        return max(32, chars / 3 + 120)
    }

    public func formattedPromptBlock() -> String {
        var lines: [String] = []
        if !articleTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("Article Title: \(articleTitle)")
        }
        if !precedingSentences.isEmpty {
            lines.append("Preceding Context:")
            for s in precedingSentences { lines.append("- \(s)") }
        }
        lines.append("Target Sentence: \(targetSentence)")
        if !followingSentences.isEmpty {
            lines.append("Following Context:")
            for s in followingSentences { lines.append("- \(s)") }
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - AI Feature Domain Models (#62, #63)

public enum ContextualSenseMatchKind: String, Codable, Hashable, Sendable {
    case exactMatch = "exact_match"
    case partialNuance = "partial_nuance"
    case newSense = "new_sense"
}

public struct ContextualFallbackPhrase: Codable, Hashable, Sendable {
    public let displayForm: String
    public let lemma: String

    public init(displayForm: String, lemma: String) {
        let trimmedDisplay = displayForm.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLemma = lemma.trimmingCharacters(in: .whitespacesAndNewlines)
        self.displayForm = trimmedDisplay
        self.lemma = PhraseNormalizer.normalize(trimmedLemma.isEmpty ? trimmedDisplay : trimmedLemma)
    }
}

public struct ContextualWordSense: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let articleId: String
    public let focusIndex: Int
    public let lemma: String
    public let pos: String
    public let senseZh: String
    public let provider: String
    public let modelId: String
    public let updatedAt: Date
    public let lang: String
    public let matchKind: ContextualSenseMatchKind
    public let matchedDefinitionIndex: Int?
    public let fallbackPhrase: ContextualFallbackPhrase?

    /// Key compatible with `AIModelConfig.id` (`provider::modelId`) for circular model retry.
    public var modelConfigKey: String {
        provider.isEmpty ? modelId : "\(provider)::\(modelId)"
    }

    public init(
        id: String = UUID().uuidString,
        articleId: String,
        focusIndex: Int,
        lemma: String,
        pos: String,
        senseZh: String,
        provider: String,
        modelId: String,
        updatedAt: Date = Date(),
        lang: String = "en",
        matchKind: ContextualSenseMatchKind = .newSense,
        matchedDefinitionIndex: Int? = nil,
        fallbackPhrase: ContextualFallbackPhrase? = nil
    ) {
        self.id = id
        self.articleId = articleId
        self.focusIndex = focusIndex
        self.lemma = lemma.lowercased()
        self.pos = pos
        self.senseZh = senseZh
        self.provider = provider
        self.modelId = modelId
        self.updatedAt = updatedAt
        self.lang = lang
        self.matchKind = matchKind
        self.matchedDefinitionIndex = matchedDefinitionIndex
        self.fallbackPhrase = fallbackPhrase
    }

    private enum CodingKeys: String, CodingKey {
        case id, articleId, focusIndex, lemma, pos, senseZh, provider, modelId, updatedAt, lang
        case matchKind, matchedDefinitionIndex, fallbackPhrase
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.articleId = try container.decode(String.self, forKey: .articleId)
        self.focusIndex = try container.decode(Int.self, forKey: .focusIndex)
        self.lemma = try container.decode(String.self, forKey: .lemma).lowercased()
        self.pos = try container.decode(String.self, forKey: .pos)
        self.senseZh = try container.decode(String.self, forKey: .senseZh)
        self.provider = try container.decode(String.self, forKey: .provider)
        self.modelId = try container.decode(String.self, forKey: .modelId)
        self.updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        self.lang = try container.decodeIfPresent(String.self, forKey: .lang) ?? "en"
        self.matchKind = try container.decodeIfPresent(ContextualSenseMatchKind.self, forKey: .matchKind) ?? .newSense
        self.matchedDefinitionIndex = try container.decodeIfPresent(Int.self, forKey: .matchedDefinitionIndex)
        self.fallbackPhrase = try container.decodeIfPresent(ContextualFallbackPhrase.self, forKey: .fallbackPhrase)
    }
}

public struct DetectedProperNoun: Codable, Hashable, Sendable, Identifiable {
    public var id: String { lemma }
    public let term: String
    public let lemma: String
    public let unitIndices: [Int]

    public init(term: String, lemma: String? = nil, unitIndices: [Int]) {
        self.term = term
        self.lemma = (lemma ?? term).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.unitIndices = Array(Set(unitIndices)).sorted()
    }
}

public enum AICacheVersion {
    public static let legacyBaseline = "3-2"
    public static let properNounTarget = "3-3"
    public static let phraseTarget = "7-4"
    public static let coreferenceTarget = "3-2"

    /// Returns `true` when `cached` meets or exceeds `target` within the same versioning scheme
    /// (phase `"X-Y"` or semver `"X.Y.Z"`). Switching schemes (e.g. `"3-3"` -> `"1.0.8"`)
    /// returns `false` so caches upgrade cleanly.
    public static func isUpToDate(_ cached: String, target: String) -> Bool {
        let lhs = cached.trimmingCharacters(in: .whitespacesAndNewlines)
        let rhs = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lhs.isEmpty, !rhs.isEmpty else { return false }
        if lhs == rhs { return true }
        if let lParts = parseNumericParts(lhs, separator: "-"),
           let rParts = parseNumericParts(rhs, separator: "-") {
            return compareParts(lParts, rParts) >= 0
        }
        if let lParts = parseNumericParts(lhs, separator: "."),
           let rParts = parseNumericParts(rhs, separator: ".") {
            return compareParts(lParts, rParts) >= 0
        }
        return false
    }

    private static func parseNumericParts(_ version: String, separator: Character) -> [Int]? {
        guard version.contains(separator) else { return nil }
        let raw = version.split(separator: separator, omittingEmptySubsequences: false)
        guard raw.count >= 2 else { return nil }
        var parts: [Int] = []
        parts.reserveCapacity(raw.count)
        for token in raw {
            guard let value = Int(token) else { return nil }
            parts.append(value)
        }
        return parts
    }

    private static func compareParts(_ lhs: [Int], _ rhs: [Int]) -> Int {
        let count = max(lhs.count, rhs.count)
        for i in 0..<count {
            let a = i < lhs.count ? lhs[i] : 0
            let b = i < rhs.count ? rhs[i] : 0
            if a != b { return a < b ? -1 : 1 }
        }
        return 0
    }
}

public struct ArticleProperNounDetectionCache: Hashable, Sendable {
    public let id: String
    public let articleId: String
    public let decisionModel: String
    public let detected: [DetectedProperNoun]
    public let cacheVersion: String
    public let updatedAt: Date
    public let lang: String

    public init(
        id: String = UUID().uuidString,
        articleId: String,
        decisionModel: String,
        detected: [DetectedProperNoun],
        cacheVersion: String = AICacheVersion.properNounTarget,
        updatedAt: Date = Date(),
        lang: String = "en"
    ) {
        self.id = id
        self.articleId = articleId
        self.decisionModel = decisionModel
        self.detected = detected
        self.cacheVersion = cacheVersion
        self.updatedAt = updatedAt
        self.lang = lang
    }
}

public enum SingleCharPOSNormalizer {
    private static let allowedSingleChars: Set<String> = [
        "名", "動", "形", "副", "代", "介", "連", "嘆", "冠", "助", "數", "片", "縮", "專"
    ]

    public static func normalize(_ raw: String, fallback: String = "名") -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return fallback }
        if allowedSingleChars.contains(trimmed) { return trimmed }

        let lower = trimmed.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".。()（）[]"))
        if lower.hasPrefix("n") || lower.contains("名詞") || lower == "noun" { return "名" }
        if lower.hasPrefix("v") || lower.contains("動詞") || lower == "verb" { return "動" }
        if lower.hasPrefix("adj") || lower.hasPrefix("a.") || lower == "a" || lower.contains("形容") { return "形" }
        if lower.hasPrefix("adv") || lower.contains("副詞") { return "副" }
        if lower.hasPrefix("pron") || lower.contains("代名") { return "代" }
        if lower.hasPrefix("prep") || lower.contains("介") { return "介" }
        if lower.hasPrefix("conj") || lower.contains("連") { return "連" }
        if lower.hasPrefix("interj") || lower.hasPrefix("int") || lower.contains("嘆") { return "嘆" }
        if lower.hasPrefix("phr") || lower.contains("片語") || lower.contains("短語") { return "片" }
        if lower.hasPrefix("prop") || lower.contains("專有") { return "專" }

        if let first = trimmed.first.map(String.init), allowedSingleChars.contains(first) {
            return first
        }
        return fallback
    }
}
