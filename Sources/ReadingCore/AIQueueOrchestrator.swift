import Foundation

/// Multi-provider priority queue orchestrator with local RPM/TPM/RPD tracking (PT midnight reset),
/// 429 cooldown fallback, and provider-level invalid API key suspension + single-toast tracking.
public final class AIQueueOrchestrator: @unchecked Sendable {
    public static let defaultRateLimitCooldownSeconds: TimeInterval = 60
    /// Short backoff schedule for transient server-overload (500/502/503/504/408) or transient network spikes.
    public static let transientRetryDelaysNs: [UInt64] = [600_000_000, 1_400_000_000]

    private struct ModelQuotaRecord {
        var rpmTimestamps: [Date] = []
        var tpmEntries: [(date: Date, tokens: Int)] = []
        var rpdDayKey: String = ""
        var rpdCount: Int = 0
        var cooldownUntil: Date? = nil
    }

    private let client: AIProviderClient
    private let lock = NSLock()
    private var _transport: (any AIHTTPTransport)?
    private var _keyStore: any APIKeyStoring
    private var _now: @Sendable () -> Date
    private var _retrySleep: @Sendable (UInt64) async throws -> Void

    private var quotaByModelId: [String: ModelQuotaRecord] = [:]
    private var invalidKeyProviders: Set<AIProviderKind> = []
    private var toastedInvalidKeyProviders: Set<AIProviderKind> = []

    private static let pacificTimeZone: TimeZone = TimeZone(identifier: "America/Los_Angeles") ?? TimeZone(secondsFromGMT: -8 * 3600)!

    public init(
        transport: (any AIHTTPTransport)? = nil,
        keyStore: any APIKeyStoring = InMemoryAPIKeyStore(),
        now: @escaping @Sendable () -> Date = { Date() },
        retrySleep: @escaping @Sendable (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) }
    ) {
        self.client = AIProviderClient()
        self._transport = transport
        self._keyStore = keyStore
        self._now = now
        self._retrySleep = retrySleep
    }

    public func setTransport(_ transport: (any AIHTTPTransport)?) {
        lock.withLock { _transport = transport }
    }

    public func setKeyStore(_ keyStore: any APIKeyStoring) {
        lock.withLock { _keyStore = keyStore }
    }

    public func setClock(_ now: @escaping @Sendable () -> Date) {
        lock.withLock { _now = now }
    }

    public var currentDate: Date {
        let clock = lock.withLock { _now }
        return clock()
    }

    // MARK: - Key Store & Auth State Management

    public func apiKey(for provider: AIProviderKind) throws -> String? {
        let store = lock.withLock { _keyStore }
        return try store.apiKey(for: provider)
    }

    /// Updates a provider's API key in `APIKeyStoring` and automatically resumes the provider
    /// if it was previously paused due to an invalid key.
    public func updateAPIKey(_ key: String?, for provider: AIProviderKind) throws {
        let store = lock.withLock { _keyStore }
        try store.setAPIKey(key, for: provider)
        lock.withLock {
            invalidKeyProviders.remove(provider)
            toastedInvalidKeyProviders.remove(provider)
        }
    }

    public func isProviderAuthInvalid(_ provider: AIProviderKind) -> Bool {
        lock.withLock { invalidKeyProviders.contains(provider) }
    }

    public func runtimeStatus(for model: AIModelConfig) -> AIModelRuntimeStatus {
        let now = currentDate
        let dayKey = Self.pacificDayKey(for: now)
        return lock.withLock {
            let record = quotaByModelId[model.id]
            let usedToday = (record?.rpdDayKey == dayKey) ? (record?.rpdCount ?? 0) : 0
            let cooldown = record?.cooldownUntil.flatMap { now < $0 ? $0 : nil }
            return AIModelRuntimeStatus(
                modelConfigId: model.id,
                usedToday: usedToday,
                cooldownUntil: cooldown,
                isProviderAuthInvalid: invalidKeyProviders.contains(model.provider)
            )
        }
    }

    public func hasAnyEligibleModel(in config: AISettingsConfig) -> Bool {
        firstEligibleModel(in: config) != nil
    }

    public func firstEligibleModel(in config: AISettingsConfig) -> AIModelConfig? {
        let (transport, store) = lock.withLock { (_transport, _keyStore) }
        guard transport != nil else { return nil }
        let now = currentDate
        return eligibleModels(in: config, skipModelId: nil, estimatedTokens: 0, now: now, keyStore: store).first
    }

    // MARK: - Dynamic Model Discovery

    public func discoverModels(
        provider: AIProviderKind,
        apiKey: String?,
        customBaseURL: String?
    ) async throws -> [AIDiscoveredModel] {
        let transport = lock.withLock { _transport }
        guard let transport else {
            throw AIError.networkError("尚未設定網路傳輸層。")
        }
        return try await client.fetchModels(
            provider: provider,
            apiKey: apiKey,
            customBaseURL: customBaseURL,
            transport: transport
        )
    }

    // MARK: - Priority Queue Execution

    public func executeTextTask(
        config: AISettingsConfig,
        skipModelId: String? = nil,
        maxOutputTokens: Int = 512,
        expectJSON: Bool = false,
        promptBuilder: (AIModelConfig) -> (systemPrompt: String, userPrompt: String, estimatedTokens: Int)
    ) async throws -> AITextGenerationResponse {
        let (transport, store, sleepFn) = lock.withLock { (_transport, _keyStore, _retrySleep) }
        guard let transport else {
            throw AIError.noAvailableModel(newlyInvalidProviders: [])
        }

        let candidates = orderedCandidateModels(in: config, skipModelId: skipModelId)
        var newlyInvalidToToast: [AIProviderKind] = []
        var roundCandidates = candidates

        for attemptRound in 0...Self.transientRetryDelaysNs.count {
            if attemptRound > 0 {
                try Task.checkCancellation()
                try await sleepFn(Self.transientRetryDelaysNs[attemptRound - 1])
                try Task.checkCancellation()
            }

            let now = currentDate
            var nextTransientRetry: [AIModelConfig] = []

            for model in roundCandidates {
                try Task.checkCancellation()
                let promptSpec = promptBuilder(model)
                guard canUseModel(model, estimatedTokens: promptSpec.estimatedTokens, now: now, keyStore: store) else {
                    continue
                }

                let key = (try? store.apiKey(for: model.provider)) ?? nil
                do {
                    let raw = try await client.generateText(
                        provider: model.provider,
                        modelId: model.modelId,
                        apiKey: key,
                        customBaseURL: model.provider.supportsCustomBaseURL ? config.customOpenAIBaseURL : nil,
                        systemPrompt: promptSpec.systemPrompt,
                        userPrompt: promptSpec.userPrompt,
                        maxOutputTokens: maxOutputTokens,
                        expectJSON: expectJSON,
                        transport: transport
                    )
                    let usedTokens = raw.totalTokens ?? promptSpec.estimatedTokens
                    recordSuccessUsage(for: model.id, tokens: usedTokens, now: currentDate)
                    return AITextGenerationResponse(
                        text: raw.text,
                        provider: model.provider,
                        modelId: model.modelId,
                        totalTokens: usedTokens,
                        newlyInvalidProviders: newlyInvalidToToast
                    )
                } catch is CancellationError {
                    throw CancellationError()
                } catch let error as AIError {
                    switch error {
                    case .rateLimited(_, _, let retryAfter):
                        let duration = retryAfter ?? Self.defaultRateLimitCooldownSeconds
                        markRateLimited(modelConfigId: model.id, cooldownSeconds: duration, now: currentDate)
                        continue
                    case .invalidAPIKey(let failedProvider, _):
                        if markProviderAuthInvalid(failedProvider) {
                            newlyInvalidToToast.append(failedProvider)
                        }
                        continue
                    default:
                        if Self.isTransientError(error) {
                            nextTransientRetry.append(model)
                        }
                        continue
                    }
                } catch {
                    continue
                }
            }

            if nextTransientRetry.isEmpty {
                break
            }
            roundCandidates = nextTransientRetry
        }

        throw AIError.noAvailableModel(newlyInvalidProviders: newlyInvalidToToast)
    }

    private static func isTransientError(_ error: AIError) -> Bool {
        switch error {
        case .httpError(let statusCode, _):
            return statusCode == 408 || statusCode == 500 || statusCode == 502 || statusCode == 503 || statusCode == 504
        case .networkError:
            return true
        case .missingAPIKey, .invalidAPIKey, .rateLimited, .invalidEndpointURL, .decodingError, .noAvailableModel:
            return false
        }
    }

    /// Direct call for the Gemini Decision 1 proper-noun detection model (respects Google AI Studio invalid-key pause).
    public func executeDecisionModel(
        modelId: String = ProperNounDetectionMode.geminiDecision1.rawValue,
        systemPrompt: String,
        userPrompt: String,
        maxOutputTokens: Int = 1024
    ) async throws -> AITextGenerationResponse {
        let (transport, store) = lock.withLock { (_transport, _keyStore) }
        guard let transport else {
            throw AIError.noAvailableModel(newlyInvalidProviders: [])
        }
        if isProviderAuthInvalid(.google) {
            throw AIError.noAvailableModel(newlyInvalidProviders: [])
        }
        let key = (try? store.apiKey(for: .google)) ?? nil
        guard let key, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AIError.noAvailableModel(newlyInvalidProviders: [])
        }

        do {
            let raw = try await client.generateText(
                provider: .google,
                modelId: modelId,
                apiKey: key,
                customBaseURL: nil,
                systemPrompt: systemPrompt,
                userPrompt: userPrompt,
                maxOutputTokens: maxOutputTokens,
                expectJSON: true,
                transport: transport
            )
            return AITextGenerationResponse(
                text: raw.text,
                provider: .google,
                modelId: modelId,
                totalTokens: raw.totalTokens ?? max(32, userPrompt.count / 3),
                newlyInvalidProviders: []
            )
        } catch let error as AIError {
            if case .invalidAPIKey(let failedProvider, _) = error {
                let shouldToast = markProviderAuthInvalid(failedProvider)
                throw AIError.noAvailableModel(newlyInvalidProviders: shouldToast ? [failedProvider] : [])
            }
            throw error
        }
    }

    // MARK: - Internal Scheduling & Quota Accounting

    public static func pacificDayKey(for date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = pacificTimeZone
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    private func orderedCandidateModels(in config: AISettingsConfig, skipModelId: String?) -> [AIModelConfig] {
        let enabled = config.queue.filter(\.isEnabled)
        guard let skipModelId, !skipModelId.isEmpty else { return enabled }
        guard let idx = enabled.firstIndex(where: { $0.modelId == skipModelId || $0.id == skipModelId }) else {
            return enabled
        }
        // Try models after the skipped one first, then wrap around before it; exclude the skipped model itself
        // whenever any alternative model exists in the queue.
        let after = Array(enabled[(idx + 1)...])
        let before = Array(enabled[..<idx])
        let alternatives = after + before
        return alternatives.isEmpty ? [enabled[idx]] : alternatives
    }

    private func eligibleModels(
        in config: AISettingsConfig,
        skipModelId: String?,
        estimatedTokens: Int,
        now: Date,
        keyStore: any APIKeyStoring
    ) -> [AIModelConfig] {
        orderedCandidateModels(in: config, skipModelId: skipModelId).filter {
            canUseModel($0, estimatedTokens: estimatedTokens, now: now, keyStore: keyStore)
        }
    }

    private func canUseModel(
        _ model: AIModelConfig,
        estimatedTokens: Int,
        now: Date,
        keyStore: any APIKeyStoring
    ) -> Bool {
        guard model.isEnabled else { return false }
        let isInvalid = lock.withLock { invalidKeyProviders.contains(model.provider) }
        if isInvalid { return false }

        if model.provider.requiresAPIKey {
            let key = (try? keyStore.apiKey(for: model.provider))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if key.isEmpty { return false }
        }

        let dayKey = Self.pacificDayKey(for: now)

        return lock.withLock {
            var record = quotaByModelId[model.id] ?? ModelQuotaRecord()
            Self.pruneAndReset(&record, now: now, dayKey: dayKey)
            quotaByModelId[model.id] = record

            if let until = record.cooldownUntil, now < until {
                return false
            }
            if let rpm = model.rpmLimit, record.rpmTimestamps.count >= rpm {
                return false
            }
            if let tpm = model.tpmLimit {
                let usedWindowTokens = record.tpmEntries.reduce(0) { $0 + $1.tokens }
                if usedWindowTokens + estimatedTokens > tpm {
                    return false
                }
            }
            if let rpd = model.rpdLimit, record.rpdCount >= rpd {
                return false
            }
            return true
        }
    }

    private func recordSuccessUsage(for modelConfigId: String, tokens: Int, now: Date) {
        let dayKey = Self.pacificDayKey(for: now)
        lock.withLock {
            var record = quotaByModelId[modelConfigId] ?? ModelQuotaRecord()
            Self.pruneAndReset(&record, now: now, dayKey: dayKey)
            record.rpmTimestamps.append(now)
            record.tpmEntries.append((date: now, tokens: max(0, tokens)))
            record.rpdCount += 1
            quotaByModelId[modelConfigId] = record
        }
    }

    private static func pruneAndReset(_ record: inout ModelQuotaRecord, now: Date, dayKey: String) {
        let cutoff = now.addingTimeInterval(-60)
        record.rpmTimestamps.removeAll { $0 <= cutoff }
        record.tpmEntries.removeAll { $0.date <= cutoff }
        if record.rpdDayKey != dayKey {
            record.rpdDayKey = dayKey
            record.rpdCount = 0
        }
        if let until = record.cooldownUntil, now >= until {
            record.cooldownUntil = nil
        }
    }

    private func markRateLimited(modelConfigId: String, cooldownSeconds: TimeInterval, now: Date) {
        lock.withLock {
            var record = quotaByModelId[modelConfigId] ?? ModelQuotaRecord()
            record.cooldownUntil = now.addingTimeInterval(max(1, cooldownSeconds))
            quotaByModelId[modelConfigId] = record
        }
    }

    /// Marks provider invalid and returns `true` only the first time (for single-toast notification).
    private func markProviderAuthInvalid(_ provider: AIProviderKind) -> Bool {
        lock.withLock {
            invalidKeyProviders.insert(provider)
            return toastedInvalidKeyProviders.insert(provider).inserted
        }
    }
}
