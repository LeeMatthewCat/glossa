import Foundation

/// Current availability of an AI model queue for UI feedback and automatic cooldown retry.
public enum AIQueueAvailabilityStatus: Equatable, Sendable {
    case available
    case coolingDown(retryAt: Date)
    case dailyExhausted
    case unavailable
}

/// Multi-provider priority queue orchestrator with local RPM/TPM/RPD tracking (PT midnight reset),
/// 429 cooldown fallback, and provider-level invalid API key suspension + single-toast tracking.
public final class AIQueueOrchestrator: @unchecked Sendable {
    public static let defaultRateLimitCooldownSeconds: TimeInterval = 60
    /// Cooldown before retrying a failed credential-store read (avoids password-prompt storms while still recovering after unlock).
    public static let keyReadFailureCooldownSeconds: TimeInterval = 30
    /// Short backoff schedule for transient server-overload (500/502/503/504/408) or transient network spikes.
    public static let transientRetryDelaysNs: [UInt64] = [600_000_000, 1_400_000_000]

    private struct QuotaSlot {
        let id: UUID
        var date: Date
        var tokens: Int
    }

    private struct QuotaReservation {
        let modelConfigId: String
        let slotId: UUID
        let dayKey: String
        let countedTowardsRPD: Bool
    }

    private enum QuotaBlockReason {
        case rpmLimit(Date)
        case cooldown(Date)
        case dailyLimit
        case permanent
    }

    private enum ReservationOutcome {
        case reserved(QuotaReservation)
        case blocked(QuotaBlockReason)
    }

    private struct ModelQuotaRecord {
        var rpmSlots: [QuotaSlot] = []
        var rpdDayKey: String = ""
        var rpdCount: Int = 0
        var cooldownUntil: Date? = nil
    }

    private let client: AIProviderClient
    private let lock = NSLock()
    private var _transport: (any AIHTTPTransport)?
    private var _keyStore: any APIKeyStoring
    private var _keyStoreUnlockHandler: (@Sendable () async throws -> Void)?
    private var _now: @Sendable () -> Date
    private let _retrySleep: (@Sendable (UInt64) async throws -> Void)?

    private enum CachedAPIKeyEntry {
        case loaded(String?)
        case failed(error: any Error, retryAfter: Date)
    }

    private var quotaByModelId: [String: ModelQuotaRecord] = [:]
    /// In-memory key cache. Successful reads (including "no key") stay cached until `updateAPIKey` /
    /// `setKeyStore`; failed reads (e.g. locked Keychain / denied prompt) back off for
    /// `keyReadFailureCooldownSeconds` so SwiftUI renders do not trigger prompt storms yet still recover after unlock.
    private var cachedKeys: [AIProviderKind: CachedAPIKeyEntry] = [:]
    private var invalidKeyProviders: Set<AIProviderKind> = []
    private var toastedInvalidKeyProviders: Set<AIProviderKind> = []
    private var lastFailureSummaryByQueue: [AIModelQueueKind: String] = [:]

    private static let pacificTimeZone: TimeZone = TimeZone(identifier: "America/Los_Angeles") ?? TimeZone(secondsFromGMT: -8 * 3600)!

    public init(
        transport: (any AIHTTPTransport)? = nil,
        keyStore: any APIKeyStoring = InMemoryAPIKeyStore(),
        now: @escaping @Sendable () -> Date = { Date() },
        retrySleep: (@Sendable (UInt64) async throws -> Void)? = nil
    ) {
        self.client = AIProviderClient()
        self._transport = transport
        self._keyStore = keyStore
        self._now = now
        self._retrySleep = retrySleep
    }

    private func sleepForRetry(_ nanoseconds: UInt64) async throws {
        if let customSleep = _retrySleep {
            try await customSleep(nanoseconds)
        } else {
            try await Task.sleep(nanoseconds: nanoseconds)
        }
    }

    public func setTransport(_ transport: (any AIHTTPTransport)?) {
        lock.withLock { _transport = transport }
    }

    public func setKeyStore(_ keyStore: any APIKeyStoring) {
        lock.withLock {
            _keyStore = keyStore
            cachedKeys.removeAll()
        }
    }

    /// Registers an async interactive unlock hook (e.g., synchronized post-update Keychain guide)
    /// invoked before credential reads when `keyStore.requiresDeferredInteractiveUnlock` is true.
    public func setKeyStoreUnlockHandler(_ handler: (@Sendable () async throws -> Void)?) {
        lock.withLock { _keyStoreUnlockHandler = handler }
    }

    public var keyStoreRequiresDeferredUnlock: Bool {
        lock.withLock { _keyStore.requiresDeferredInteractiveUnlock }
    }

    public func clearAPIKeyCache() {
        lock.withLock { cachedKeys.removeAll() }
    }

    public func clearKeyReadFailureCooldown() {
        lock.withLock {
            cachedKeys = cachedKeys.filter { _, entry in
                if case .failed = entry { return false }
                return true
            }
        }
    }

    public func recordKeyReadFailureCooldown(
        error: any Error,
        providers: [AIProviderKind] = AIProviderKind.allCases
    ) {
        let retryAfter = currentDate.addingTimeInterval(Self.keyReadFailureCooldownSeconds)
        lock.withLock {
            for provider in providers {
                cachedKeys[provider] = .failed(error: error, retryAfter: retryAfter)
            }
        }
    }

    public func isKeyReadFailureCoolingDown(for provider: AIProviderKind) -> Bool {
        let now = currentDate
        return lock.withLock {
            if case .failed(_, let retryAfter) = cachedKeys[provider] {
                return now < retryAfter
            }
            return false
        }
    }

    /// Runs the deferred interactive unlock handler (if required and not inside failure cooldown).
    public func prepareCredentialsIfNeeded(for providers: [AIProviderKind]) async throws {
        let keyProviders = providers.filter(\.requiresAPIKey)
        guard !keyProviders.isEmpty else { return }

        let (store, unlockHandler, cachedSnapshot) = lock.withLock {
            (_keyStore, _keyStoreUnlockHandler, cachedKeys)
        }
        let now = currentDate
        var allCoolingDown = true
        var lastCooldownError: (any Error)? = nil
        for provider in keyProviders {
            if case .failed(let error, let retryAfter) = cachedSnapshot[provider], now < retryAfter {
                lastCooldownError = error
            } else {
                allCoolingDown = false
                break
            }
        }
        if allCoolingDown, let lastCooldownError {
            throw lastCooldownError
        }

        guard store.requiresDeferredInteractiveUnlock, let unlockHandler else {
            return
        }

        do {
            try await unlockHandler()
            clearKeyReadFailureCooldown()
        } catch {
            recordKeyReadFailureCooldown(error: error, providers: AIProviderKind.allCases)
            throw error
        }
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
        return try loadCachedAPIKey(for: provider, store: store)
    }

    private func loadCachedAPIKey(for provider: AIProviderKind, store: any APIKeyStoring) throws -> String? {
        let now = currentDate
        if let entry = lock.withLock({ cachedKeys[provider] }) {
            switch entry {
            case .loaded(let key):
                return key
            case .failed(let error, let retryAfter):
                if now < retryAfter {
                    throw error
                }
            }
        }
        do {
            let loaded = try store.apiKey(for: provider)
            lock.withLock { cachedKeys[provider] = .loaded(loaded) }
            return loaded
        } catch {
            let retryAfter = now.addingTimeInterval(Self.keyReadFailureCooldownSeconds)
            lock.withLock { cachedKeys[provider] = .failed(error: error, retryAfter: retryAfter) }
            throw error
        }
    }

    /// Updates a provider's API key in `APIKeyStoring` and automatically resumes the provider
    /// if it was previously paused due to an invalid key.
    public func updateAPIKey(_ key: String?, for provider: AIProviderKind) throws {
        let store = lock.withLock { _keyStore }
        try store.setAPIKey(key, for: provider)
        lock.withLock {
            cachedKeys[provider] = nil
            invalidKeyProviders.remove(provider)
            toastedInvalidKeyProviders.remove(provider)
        }
    }

    public func isProviderAuthInvalid(_ provider: AIProviderKind) -> Bool {
        lock.withLock { invalidKeyProviders.contains(provider) }
    }

    public func lastFailureSummary(in queue: AIModelQueueKind = .text) -> String? {
        lock.withLock { lastFailureSummaryByQueue[queue] }
    }

    public static func effectiveRPMLimit(for configuredLimit: Int?) -> Int? {
        guard let limit = configuredLimit, limit > 0 else { return nil }
        return limit > 1 ? (limit - 1) : 1
    }

    public func runtimeStatus(for model: AIModelConfig) -> AIModelRuntimeStatus {
        let now = currentDate
        let dayKey = Self.pacificDayKey(for: now)
        return lock.withLock {
            let record = quotaByModelId[model.id]
            let usedToday: Int
            if let record, !record.rpdDayKey.isEmpty {
                usedToday = (dayKey > record.rpdDayKey) ? 0 : record.rpdCount
            } else {
                usedToday = 0
            }
            let cooldown = record?.cooldownUntil.flatMap { now < $0 ? $0 : nil }
            return AIModelRuntimeStatus(
                modelConfigId: model.id,
                usedToday: usedToday,
                cooldownUntil: cooldown,
                isProviderAuthInvalid: invalidKeyProviders.contains(model.provider)
            )
        }
    }

    public func hasAnyEligibleModel(in config: AISettingsConfig, queue: AIModelQueueKind = .text) -> Bool {
        firstEligibleModel(in: config, queue: queue) != nil
    }

    public func availabilityStatus(
        in config: AISettingsConfig,
        queue: AIModelQueueKind = .text,
        estimatedTokens: Int = 0
    ) -> AIQueueAvailabilityStatus {
        let (transport, store) = lock.withLock { (_transport, _keyStore) }
        guard transport != nil else { return .unavailable }
        let now = currentDate
        let dayKey = Self.pacificDayKey(for: now)
        let candidates = orderedCandidateModels(in: config, queue: queue, skipModelId: nil)

        var earliestRetryAt: Date? = nil
        var sawDailyExhausted = false

        for model in candidates {
            guard (try? precheckProviderCredentials(model, keyStore: store)) == true else { continue }
            let block: QuotaBlockReason? = lock.withLock {
                var record = quotaByModelId[model.id] ?? ModelQuotaRecord()
                let result = Self.evaluateQuotaLocked(
                    model: model,
                    record: &record,
                    estimatedTokens: estimatedTokens,
                    now: now,
                    dayKey: dayKey
                )
                quotaByModelId[model.id] = record
                return result
            }
            switch block {
            case nil:
                return .available
            case .rpmLimit(let retryAt), .cooldown(let retryAt):
                if let existing = earliestRetryAt {
                    if retryAt < existing { earliestRetryAt = retryAt }
                } else {
                    earliestRetryAt = retryAt
                }
            case .dailyLimit:
                sawDailyExhausted = true
            case .permanent:
                break
            }
        }

        if let retryAt = earliestRetryAt {
            return .coolingDown(retryAt: retryAt)
        }
        if sawDailyExhausted {
            return .dailyExhausted
        }
        return .unavailable
    }

    public func firstEligibleModel(in config: AISettingsConfig, queue: AIModelQueueKind = .text) -> AIModelConfig? {
        let (transport, store) = lock.withLock { (_transport, _keyStore) }
        guard transport != nil else { return nil }
        let now = currentDate
        let candidates = orderedCandidateModels(in: config, queue: queue, skipModelId: nil)
        if let immediate = candidates.first(where: {
            canUseModel($0, estimatedTokens: 0, now: now, keyStore: store, allowRPMWait: false)
        }) {
            return immediate
        }
        return candidates.first(where: {
            canUseModel($0, estimatedTokens: 0, now: now, keyStore: store, allowRPMWait: true)
        })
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
        try await executeTask(
            in: .text,
            config: config,
            skipModelId: skipModelId,
            maxOutputTokens: maxOutputTokens,
            expectJSON: expectJSON,
            promptBuilder: promptBuilder
        )
    }

    /// Executes a batch classification task strictly against `config.decisionModels`.
    /// Never falls back to `config.textModels` when empty or cooled down (ADR-0010).
    public func executeDecisionTask(
        config: AISettingsConfig,
        skipModelId: String? = nil,
        maxOutputTokens: Int = 1024,
        expectJSON: Bool = true,
        promptBuilder: (AIModelConfig) -> (systemPrompt: String, userPrompt: String, estimatedTokens: Int)
    ) async throws -> AITextGenerationResponse {
        try await executeTask(
            in: .decision,
            config: config,
            skipModelId: skipModelId,
            maxOutputTokens: maxOutputTokens,
            expectJSON: expectJSON,
            promptBuilder: promptBuilder
        )
    }

    /// Executes a candidate classification batch strictly against `config.decisionModels` (ADR-0010).
    /// - Google `gemini-decision-*` models route natively to `POST /v1beta/decisions` (`noul` yes/no questions, 0 output tokens).
    /// - Any general text model in `config.decisionModels` routes through JSON generation (`expectJSON: true`).
    /// - Never falls back to `config.textModels` when empty, cooled down, or failing.
    public func executeDecisionClassificationTask(
        config: AISettingsConfig,
        skipModelId: String? = nil,
        candidateTerms: [String],
        probabilityThreshold: Double = 0.5,
        invalidFormatMessage: String = "決策模型回傳格式無效。",
        nativeDecisionBuilder: (AIModelConfig) -> (input: String, questions: [GoogleDecisionNoulQuestion], estimatedTokens: Int),
        jsonPromptBuilder: (AIModelConfig) -> (systemPrompt: String, userPrompt: String, estimatedTokens: Int),
        jsonParser: (String) -> [String]?
    ) async throws -> AIDecisionClassificationResponse {
        let result = try await executeQueuedOperation(
            in: .decision,
            config: config,
            skipModelId: skipModelId,
            estimateTokens: { model in
                if model.isGoogleNativeDecisionModel {
                    return nativeDecisionBuilder(model).estimatedTokens
                }
                return jsonPromptBuilder(model).estimatedTokens
            },
            runModel: { model, key, transport in
                if model.isGoogleNativeDecisionModel {
                    let spec = nativeDecisionBuilder(model)
                    let raw = try await client.evaluateGoogleDecisions(
                        modelId: model.modelId,
                        apiKey: key,
                        input: spec.input,
                        questions: spec.questions,
                        transport: transport
                    )
                    var selected: [String] = []
                    for (idx, q) in spec.questions.enumerated() where idx < candidateTerms.count {
                        if let prob = raw.probabilitiesByQuestionId[q.id], prob >= probabilityThreshold {
                            selected.append(candidateTerms[idx])
                        }
                    }
                    return (
                        value: (selected: selected, usedNative: true),
                        totalTokens: raw.totalTokens ?? spec.estimatedTokens
                    )
                } else {
                    let promptSpec = jsonPromptBuilder(model)
                    let raw = try await client.generateText(
                        provider: model.provider,
                        modelId: model.modelId,
                        apiKey: key,
                        customBaseURL: model.provider.supportsCustomBaseURL ? config.customOpenAIBaseURL : nil,
                        systemPrompt: promptSpec.systemPrompt,
                        userPrompt: promptSpec.userPrompt,
                        maxOutputTokens: 1024,
                        expectJSON: true,
                        transport: transport
                    )
                    guard let parsed = jsonParser(raw.text) else {
                        throw AIError.decodingError(invalidFormatMessage)
                    }
                    return (
                        value: (selected: parsed, usedNative: false),
                        totalTokens: raw.totalTokens ?? promptSpec.estimatedTokens
                    )
                }
            }
        )

        return AIDecisionClassificationResponse(
            selectedTerms: result.value.selected,
            provider: result.provider,
            modelId: result.modelId,
            usedNativeDecisionsAPI: result.value.usedNative,
            totalTokens: result.totalTokens,
            newlyInvalidProviders: result.newlyInvalidProviders
        )
    }

    public func executeTask(
        in queueKind: AIModelQueueKind,
        config: AISettingsConfig,
        skipModelId: String? = nil,
        maxOutputTokens: Int = 512,
        expectJSON: Bool = false,
        promptBuilder: (AIModelConfig) -> (systemPrompt: String, userPrompt: String, estimatedTokens: Int)
    ) async throws -> AITextGenerationResponse {
        let result = try await executeQueuedOperation(
            in: queueKind,
            config: config,
            skipModelId: skipModelId,
            estimateTokens: { model in
                promptBuilder(model).estimatedTokens
            },
            runModel: { model, key, transport in
                let promptSpec = promptBuilder(model)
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
                return (
                    value: raw.text,
                    totalTokens: raw.totalTokens ?? promptSpec.estimatedTokens
                )
            }
        )
        return AITextGenerationResponse(
            text: result.value,
            provider: result.provider,
            modelId: result.modelId,
            totalTokens: result.totalTokens,
            newlyInvalidProviders: result.newlyInvalidProviders
        )
    }

    private func executeQueuedOperation<Value>(
        in queueKind: AIModelQueueKind,
        config: AISettingsConfig,
        skipModelId: String?,
        estimateTokens: (AIModelConfig) -> Int,
        runModel: (AIModelConfig, String?, any AIHTTPTransport) async throws -> (value: Value, totalTokens: Int)
    ) async throws -> (value: Value, provider: AIProviderKind, modelId: String, totalTokens: Int, newlyInvalidProviders: [AIProviderKind]) {
        let (transport, store) = lock.withLock { (_transport, _keyStore) }
        guard let transport else {
            throw AIError.noAvailableModel(newlyInvalidProviders: [])
        }

        let candidates = orderedCandidateModels(in: config, queue: queueKind, skipModelId: skipModelId)
        if !candidates.isEmpty {
            try await prepareCredentialsIfNeeded(for: candidates.map(\.provider))
        }
        var newlyInvalidToToast: [AIProviderKind] = []
        var lastKeyReadError: (any Error)? = nil
        var lastDecodingError: AIError? = nil
        var lastExecutionError: AIError? = nil
        var roundCandidates = candidates
        var transientAttemptRound = 0
        var exhaustedTransientIds: Set<String> = []
        var decodingRetriedIds: Set<String> = []
        var pendingRPMRelease: Date? = nil
        var rpmWaitCount = 0
        let maxRPMWaitAttempts = 5

        let allowTransientRetry = (queueKind == .text)
        while true {
            try Task.checkCancellation()
            var nextTransientRetry: [AIModelConfig] = []
            var earliestRPMRelease: Date? = nil

            for model in roundCandidates {
                try Task.checkCancellation()
                let estimatedTokens = estimateTokens(model)
                let reservationResult: ReservationOutcome
                do {
                    reservationResult = try tryReserveModel(
                        model,
                        estimatedTokens: estimatedTokens,
                        keyStore: store
                    )
                } catch {
                    lastKeyReadError = error
                    continue
                }
                let reservation: QuotaReservation
                switch reservationResult {
                case .reserved(let res):
                    reservation = res
                case .blocked(.rpmLimit(let releaseDate)):
                    if let existing = earliestRPMRelease {
                        if releaseDate < existing { earliestRPMRelease = releaseDate }
                    } else {
                        earliestRPMRelease = releaseDate
                    }
                    if let pending = pendingRPMRelease {
                        if releaseDate < pending { pendingRPMRelease = releaseDate }
                    } else {
                        pendingRPMRelease = releaseDate
                    }
                    continue
                case .blocked(.cooldown), .blocked(.dailyLimit), .blocked(.permanent):
                    continue
                }

                let key: String?
                if model.provider.requiresAPIKey {
                    do {
                        key = try loadCachedAPIKey(for: model.provider, store: store)
                    } catch {
                        releaseReservation(reservation)
                        lastKeyReadError = error
                        continue
                    }
                } else {
                    key = try? loadCachedAPIKey(for: model.provider, store: store)
                }
                do {
                    let output = try await runModel(model, key, transport)
                    commitReservation(reservation, actualTokens: output.totalTokens, now: currentDate)
                    lock.withLock { lastFailureSummaryByQueue[queueKind] = nil }
                    return (
                        value: output.value,
                        provider: model.provider,
                        modelId: model.modelId,
                        totalTokens: output.totalTokens,
                        newlyInvalidProviders: newlyInvalidToToast
                    )
                } catch is CancellationError {
                    releaseReservation(reservation)
                    throw CancellationError()
                } catch let error as AIError {
                    releaseReservation(reservation)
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
                    case .decodingError:
                        lastDecodingError = error
                        if allowTransientRetry && decodingRetriedIds.insert(model.id).inserted {
                            nextTransientRetry.append(model)
                        }
                        continue
                    default:
                        lastExecutionError = error
                        if allowTransientRetry && Self.isTransientError(error) {
                            nextTransientRetry.append(model)
                        }
                        continue
                    }
                } catch {
                    releaseReservation(reservation)
                    continue
                }
            }

            if !nextTransientRetry.isEmpty {
                if transientAttemptRound < Self.transientRetryDelaysNs.count {
                    let delay = Self.transientRetryDelaysNs[transientAttemptRound]
                    transientAttemptRound += 1
                    try Task.checkCancellation()
                    try await sleepForRetry(delay)
                    try Task.checkCancellation()
                    roundCandidates = nextTransientRetry
                    continue
                }
                exhaustedTransientIds.formUnion(nextTransientRetry.map(\.id))
            }

            if let releaseDate = earliestRPMRelease ?? pendingRPMRelease, rpmWaitCount < maxRPMWaitAttempts {
                pendingRPMRelease = nil
                rpmWaitCount += 1
                let beforeWait = currentDate
                if beforeWait <= releaseDate {
                    let waitSeconds = max(0.001, releaseDate.timeIntervalSince(beforeWait) + 0.001)
                    let waitNs = UInt64(ceil(waitSeconds * 1_000_000_000))
                    try Task.checkCancellation()
                    try await sleepForRetry(waitNs)
                    try Task.checkCancellation()
                    if currentDate <= beforeWait {
                        break
                    }
                }
                roundCandidates = candidates.filter { !exhaustedTransientIds.contains($0.id) }
                guard !roundCandidates.isEmpty else { break }
                continue
            }

            break
        }

        if let summary = Self.userFacingFailureSummary(decodingError: lastDecodingError, executionError: lastExecutionError) {
            lock.withLock { lastFailureSummaryByQueue[queueKind] = summary }
        }
        if newlyInvalidToToast.isEmpty, let lastKeyReadError {
            throw lastKeyReadError
        }
        if newlyInvalidToToast.isEmpty, queueKind == .decision {
            if let lastDecodingError {
                throw lastDecodingError
            }
            if let lastExecutionError {
                throw lastExecutionError
            }
        }
        throw AIError.noAvailableModel(newlyInvalidProviders: newlyInvalidToToast)
    }

    private static func userFacingFailureSummary(decodingError: AIError?, executionError: AIError?) -> String? {
        if let err = executionError ?? decodingError {
            switch err {
            case .decodingError:
                return "模型回傳內容為空"
            case .httpError(let code, _):
                if code == 408 || code == 500 || code == 502 || code == 503 || code == 504 {
                    return "服務暫時繁忙（HTTP \(code)）"
                }
                return "請求失敗（HTTP \(code)）"
            case .networkError:
                return "網路連線逾時或中斷"
            default:
                return nil
            }
        }
        return nil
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

    private func resolveDecisionModelContext() throws -> (transport: any AIHTTPTransport, apiKey: String) {
        let (transport, store) = lock.withLock { (_transport, _keyStore) }
        guard let transport else {
            throw AIError.noAvailableModel(newlyInvalidProviders: [])
        }
        if isProviderAuthInvalid(.google) {
            throw AIError.noAvailableModel(newlyInvalidProviders: [])
        }
        let key = try loadCachedAPIKey(for: .google, store: store)
        guard let key, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AIError.noAvailableModel(newlyInvalidProviders: [])
        }
        return (transport, key)
    }

    /// Verifies transport, provider auth state, and credentials across `config.decisionModels` once
    /// before spawning concurrent batches. Never inspects `config.textModels` (ADR-0010).
    public func ensureDecisionQueueCredentialsReady(in config: AISettingsConfig) throws {
        let (transport, store) = lock.withLock { (_transport, _keyStore) }
        guard transport != nil else {
            throw AIError.noAvailableModel(newlyInvalidProviders: [])
        }
        let enabled = config.decisionModels.filter(\.isEnabled)
        guard !enabled.isEmpty else {
            throw AIError.noAvailableModel(newlyInvalidProviders: [])
        }
        var lastKeyReadError: (any Error)? = nil
        for model in enabled {
            do {
                if try precheckProviderCredentials(model, keyStore: store) {
                    return
                }
            } catch {
                lastKeyReadError = error
            }
        }
        if let lastKeyReadError {
            throw lastKeyReadError
        }
        throw AIError.noAvailableModel(newlyInvalidProviders: [])
    }

    /// Async counterpart to `ensureDecisionQueueCredentialsReady(in:)` that invokes any deferred
    /// interactive unlock handler before inspecting decision-queue credentials.
    public func ensureDecisionQueueCredentialsReadyAsync(in config: AISettingsConfig) async throws {
        let enabled = config.decisionModels.filter(\.isEnabled)
        if !enabled.isEmpty {
            try await prepareCredentialsIfNeeded(for: enabled.map(\.provider))
        }
        try ensureDecisionQueueCredentialsReady(in: config)
    }

    /// Verifies transport, provider auth state, and Google AI Studio API key once before spawning concurrent batches.
    public func ensureDecisionModelCredentialsReady() throws {
        _ = try resolveDecisionModelContext()
    }

    /// Direct call for the Gemini Decision 1 proper-noun detection model (respects Google AI Studio invalid-key pause).
    public func executeDecisionModel(
        modelId: String = ProperNounDetectionMode.geminiDecision1.rawValue,
        systemPrompt: String,
        userPrompt: String,
        maxOutputTokens: Int = 1024
    ) async throws -> AITextGenerationResponse {
        try Task.checkCancellation()
        try await prepareCredentialsIfNeeded(for: [.google])
        let (transport, key) = try resolveDecisionModelContext()
        try Task.checkCancellation()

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
        } catch is CancellationError {
            throw CancellationError()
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

    func orderedCandidateModels(
        in config: AISettingsConfig,
        queue: AIModelQueueKind,
        skipModelId: String?
    ) -> [AIModelConfig] {
        let enabled = config.models(for: queue).filter(\.isEnabled)
        guard let skipModelId, !skipModelId.isEmpty else { return enabled }
        let idx = enabled.firstIndex(where: { $0.id == skipModelId })
            ?? enabled.firstIndex(where: { $0.modelId == skipModelId })
        guard let idx else { return enabled }
        // Circular polling order (1 -> 2 -> 3 -> ... -> 1):
        // try models after the skipped one first, then wrap around before it, and keep the skipped model
        // as last-resort fallback if every alternative is unavailable, in cooldown, or invalid.
        let after = Array(enabled[(idx + 1)...])
        let before = Array(enabled[..<idx])
        return after + before + [enabled[idx]]
    }

    private func precheckProviderCredentials(_ model: AIModelConfig, keyStore: any APIKeyStoring) throws -> Bool {
        guard model.isEnabled else { return false }
        if lock.withLock({ invalidKeyProviders.contains(model.provider) }) { return false }
        if model.provider.requiresAPIKey {
            if keyStore.requiresDeferredInteractiveUnlock {
                return !isKeyReadFailureCoolingDown(for: model.provider)
            }
            let key = try loadCachedAPIKey(for: model.provider, store: keyStore)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if key.isEmpty { return false }
        }
        return true
    }

    private static func evaluateQuotaLocked(
        model: AIModelConfig,
        record: inout ModelQuotaRecord,
        estimatedTokens: Int,
        now: Date,
        dayKey: String
    ) -> QuotaBlockReason? {
        pruneAndReset(&record, now: now, dayKey: dayKey)

        if let rpd = model.rpdLimit, record.rpdCount >= rpd {
            return .dailyLimit
        }
        if let until = record.cooldownUntil, now < until {
            return .cooldown(until)
        }
        if let effectiveRPM = effectiveRPMLimit(for: model.rpmLimit),
           record.rpmSlots.count >= effectiveRPM {
            let earliest = record.rpmSlots.map(\.date).min() ?? now
            return .rpmLimit(earliest.addingTimeInterval(60))
        }
        if let tpm = model.tpmLimit {
            let usedWindowTokens = record.rpmSlots.reduce(0) { $0 + $1.tokens }
            let needed = max(0, estimatedTokens)
            if usedWindowTokens + needed > tpm {
                guard needed <= tpm, !record.rpmSlots.isEmpty else {
                    return .permanent
                }
                let sortedSlots = record.rpmSlots.sorted { $0.date < $1.date }
                var remaining = usedWindowTokens
                var releaseDate = sortedSlots[0].date.addingTimeInterval(60)
                for slot in sortedSlots {
                    remaining -= slot.tokens
                    releaseDate = slot.date.addingTimeInterval(60)
                    if remaining + needed <= tpm {
                        break
                    }
                }
                return .rpmLimit(releaseDate)
            }
        }
        return nil
    }

    private func canUseModel(
        _ model: AIModelConfig,
        estimatedTokens: Int,
        now: Date,
        keyStore: any APIKeyStoring,
        allowRPMWait: Bool = false
    ) -> Bool {
        guard (try? precheckProviderCredentials(model, keyStore: keyStore)) == true else { return false }
        let dayKey = Self.pacificDayKey(for: now)
        return lock.withLock {
            var record = quotaByModelId[model.id] ?? ModelQuotaRecord()
            let block = Self.evaluateQuotaLocked(
                model: model,
                record: &record,
                estimatedTokens: estimatedTokens,
                now: now,
                dayKey: dayKey
            )
            quotaByModelId[model.id] = record
            switch block {
            case nil:
                return true
            case .rpmLimit:
                return allowRPMWait
            case .cooldown, .dailyLimit, .permanent:
                return false
            }
        }
    }

    private func tryReserveModel(
        _ model: AIModelConfig,
        estimatedTokens: Int,
        keyStore: any APIKeyStoring
    ) throws -> ReservationOutcome {
        guard try precheckProviderCredentials(model, keyStore: keyStore) else { return .blocked(.permanent) }

        let now = currentDate
        let dayKey = Self.pacificDayKey(for: now)
        let reservedTokens = max(0, estimatedTokens)

        return lock.withLock {
            var record = quotaByModelId[model.id] ?? ModelQuotaRecord()
            if let block = Self.evaluateQuotaLocked(
                model: model,
                record: &record,
                estimatedTokens: reservedTokens,
                now: now,
                dayKey: dayKey
            ) {
                quotaByModelId[model.id] = record
                return .blocked(block)
            }

            let slotId = UUID()
            record.rpmSlots.append(QuotaSlot(id: slotId, date: now, tokens: reservedTokens))
            let countedTowardsRPD: Bool
            if record.rpdDayKey.isEmpty || dayKey >= record.rpdDayKey {
                record.rpdDayKey = dayKey
                record.rpdCount += 1
                countedTowardsRPD = true
            } else {
                countedTowardsRPD = false
            }
            quotaByModelId[model.id] = record
            return .reserved(QuotaReservation(
                modelConfigId: model.id,
                slotId: slotId,
                dayKey: dayKey,
                countedTowardsRPD: countedTowardsRPD
            ))
        }
    }

    private func commitReservation(_ reservation: QuotaReservation, actualTokens: Int, now: Date) {
        let dayKey = Self.pacificDayKey(for: now)
        let clampedTokens = max(0, actualTokens)
        lock.withLock {
            var record = quotaByModelId[reservation.modelConfigId] ?? ModelQuotaRecord()
            Self.pruneAndReset(&record, now: now, dayKey: dayKey)
            if let idx = record.rpmSlots.firstIndex(where: { $0.id == reservation.slotId }) {
                record.rpmSlots[idx].date = now
                record.rpmSlots[idx].tokens = clampedTokens
            } else {
                record.rpmSlots.append(QuotaSlot(id: reservation.slotId, date: now, tokens: clampedTokens))
            }
            if !reservation.countedTowardsRPD {
                if dayKey >= record.rpdDayKey {
                    record.rpdDayKey = dayKey
                    record.rpdCount += 1
                }
            }
            quotaByModelId[reservation.modelConfigId] = record
        }
    }

    private func releaseReservation(_ reservation: QuotaReservation) {
        lock.withLock {
            guard var record = quotaByModelId[reservation.modelConfigId] else { return }
            record.rpmSlots.removeAll { $0.id == reservation.slotId }
            if reservation.countedTowardsRPD, record.rpdDayKey == reservation.dayKey, record.rpdCount > 0 {
                record.rpdCount -= 1
            }
            quotaByModelId[reservation.modelConfigId] = record
        }
    }

    private static func pruneAndReset(_ record: inout ModelQuotaRecord, now: Date, dayKey: String) {
        let cutoff = now.addingTimeInterval(-60)
        record.rpmSlots.removeAll { $0.date <= cutoff }
        if record.rpdDayKey.isEmpty {
            record.rpdDayKey = dayKey
        } else if dayKey > record.rpdDayKey {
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
