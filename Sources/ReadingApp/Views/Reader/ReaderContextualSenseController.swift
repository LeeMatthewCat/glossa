import Foundation
import SwiftUI
import ReadingCore

/// Target descriptor for an inline contextual word/phrase sense request in the reader.
/// Unifies standard lookups (single word / detected phrase) and manually expanded multi-word spans ("多包一字").
struct ContextualSenseTarget: Equatable, Sendable {
    let articleId: String
    let focusIndex: Int
    let surfaceForm: String
    let lemma: String
    let cacheLemma: String
    let dictionaryDefinitions: [DictionaryDefinition]?
    let isPhraseLookup: Bool?
    /// Non-nil when targeting a manual multi-word expansion span ("多包一字"), so resolved senses
    /// also sync back into `AppState.readerSelection?.manualContextualSense` when the same span is still active.
    let manualSpanBounds: ClosedRange<Int>?

    var cacheKey: String {
        ReaderContextualSenseController.cacheKey(unitIndex: focusIndex, lemma: cacheLemma)
    }

    init(
        articleId: String,
        focusIndex: Int,
        surfaceForm: String,
        lemma: String,
        cacheLemma: String? = nil,
        dictionaryDefinitions: [DictionaryDefinition]? = nil,
        isPhraseLookup: Bool? = nil,
        manualSpanBounds: ClosedRange<Int>? = nil
    ) {
        self.articleId = articleId
        self.focusIndex = focusIndex
        self.surfaceForm = surfaceForm
        self.lemma = lemma
        self.cacheLemma = cacheLemma ?? lemma
        self.dictionaryDefinitions = dictionaryDefinitions
        self.isPhraseLookup = isPhraseLookup
        self.manualSpanBounds = manualSpanBounds
    }

    static func lookup(
        articleId: String,
        focusIndex: Int,
        result: WordLookupResult,
        isPhraseLookup: Bool?
    ) -> ContextualSenseTarget {
        ContextualSenseTarget(
            articleId: articleId,
            focusIndex: focusIndex,
            surfaceForm: result.surfaceForm,
            lemma: result.lemma,
            cacheLemma: result.lemma,
            dictionaryDefinitions: result.dictionaryEntry?.definitions,
            isPhraseLookup: isPhraseLookup,
            manualSpanBounds: nil
        )
    }

    static func manualSpan(
        articleId: String,
        focusIndex: Int,
        lookup: WordLookupResult,
        selection: ReaderSelectionState
    ) -> ContextualSenseTarget {
        ContextualSenseTarget(
            articleId: articleId,
            focusIndex: focusIndex,
            surfaceForm: selection.activeSpan.surfaceText,
            lemma: selection.activeSpan.matchedLemma,
            cacheLemma: lookup.lemma,
            dictionaryDefinitions: lookup.dictionaryEntry?.definitions,
            isPhraseLookup: true,
            manualSpanBounds: selection.activeSpan.startTokenId...selection.activeSpan.endTokenId
        )
    }
}

/// Consolidates contextual sense cache, in-flight request task, RPM/TPM/429 cooldown auto-retry timer,
/// and Variant A inline quota/failure notice state for `FocusedReaderView` (#188, #189).
@MainActor @Observable
final class ReaderContextualSenseController {
    static let defaultEstimatedTokens = 500

    private(set) var cache: [String: ContextualWordSense] = [:]
    private(set) var loadingKey: String? = nil
    private(set) var quotaNotice: LookupContextualQuotaNotice = .none

    @ObservationIgnored
    private var requestGeneration: UInt64 = 0
    @ObservationIgnored
    private var requestTask: Task<Void, Never>? = nil
    @ObservationIgnored
    private var cooldownRetryTask: Task<Void, Never>? = nil
    @ObservationIgnored
    private let now: @Sendable () -> Date
    @ObservationIgnored
    private let cooldownSleep: @Sendable (UInt64) async throws -> Void
    @ObservationIgnored
    private let cooldownBufferSeconds: TimeInterval
    @ObservationIgnored
    private let minCooldownDelaySeconds: TimeInterval

    init(
        now: @escaping @Sendable () -> Date = { Date() },
        cooldownSleep: @escaping @Sendable (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) },
        cooldownBufferSeconds: TimeInterval = 0.15,
        minCooldownDelaySeconds: TimeInterval = 0.5
    ) {
        self.now = now
        self.cooldownSleep = cooldownSleep
        self.cooldownBufferSeconds = cooldownBufferSeconds
        self.minCooldownDelaySeconds = minCooldownDelaySeconds
    }

    nonisolated static func cacheKey(unitIndex: Int, lemma: String) -> String {
        "\(unitIndex)::\(lemma.lowercased())"
    }

    // MARK: - Read Queries

    func resolvedSense(
        for unitIndex: Int,
        lookup: WordLookupResult?,
        selection: ReaderSelectionState?,
        lookupHistoryDepth: Int,
        aiEnabled: Bool
    ) -> ContextualWordSense? {
        guard aiEnabled else { return nil }
        if let manualSense = selection?.manualContextualSense,
           selection?.isManualMultiWordSpan == true {
            return manualSense
        }
        guard lookupHistoryDepth <= 1,
              let lookup,
              !lookup.showingProperNoun else { return nil }
        return cache[Self.cacheKey(unitIndex: unitIndex, lemma: lookup.lemma)]
    }

    func isLoading(
        for unitIndex: Int,
        lookup: WordLookupResult?,
        lookupHistoryDepth: Int,
        aiEnabled: Bool
    ) -> Bool {
        guard aiEnabled,
              lookupHistoryDepth <= 1,
              let lookup,
              !lookup.showingProperNoun else { return false }
        return loadingKey == Self.cacheKey(unitIndex: unitIndex, lemma: lookup.lemma)
    }

    func activeQuotaNotice(lookupHistoryDepth: Int, isFocused: Bool) -> LookupContextualQuotaNotice {
        guard isFocused, lookupHistoryDepth <= 1 else { return .none }
        return quotaNotice
    }

    // MARK: - Unified Lifecycle & Cancellation

    /// Cancels any in-flight contextual sense lookup and pending cooldown auto-retry timer,
    /// and clears loading/notice state while preserving previously cached senses for this article.
    func cancelActiveRequest() {
        guard requestTask != nil || cooldownRetryTask != nil || loadingKey != nil || quotaNotice != .none else {
            return
        }
        requestGeneration &+= 1
        requestTask?.cancel()
        requestTask = nil
        cooldownRetryTask?.cancel()
        cooldownRetryTask = nil
        if loadingKey != nil {
            loadingKey = nil
        }
        if quotaNotice != .none {
            quotaNotice = .none
        }
    }

    func resetAll() {
        cancelActiveRequest()
        if !cache.isEmpty {
            cache.removeAll()
        }
    }

    func storeCachedSense(_ sense: ContextualWordSense, unitIndex: Int) {
        cache[Self.cacheKey(unitIndex: unitIndex, lemma: sense.lemma)] = sense
    }

    // MARK: - Unified Schedule & Retry Entry Points

    func schedule(
        target: ContextualSenseTarget,
        appState: AppState,
        skipModelId: String?,
        forceRefresh: Bool,
        stillActive: @escaping @MainActor () -> Bool = { true }
    ) {
        cancelActiveRequest()
        guard appState.aiSettings.effectiveAILookupAndBackfillEnabled,
              !target.lemma.isEmpty else {
            return
        }

        let key = target.cacheKey
        if !forceRefresh && skipModelId == nil {
            if let existing = cache[key] {
                syncManualSelectionIfNeeded(existing, for: target, appState: appState)
                return
            }
            if let dbCached = try? appState.service.cachedContextualWordSense(
                articleId: target.articleId,
                focusIndex: target.focusIndex,
                lemma: target.lemma
            ) {
                applyResolvedSense(dbCached, for: target, appState: appState, animated: false)
                return
            }
        }

        let availability = appState.service.aiAvailabilityStatus(
            for: .lookupAndBackfill,
            estimatedTokens: Self.defaultEstimatedTokens
        )
        switch availability {
        case .unavailable:
            return
        case .dailyExhausted:
            quotaNotice = .dailyExhausted
            return
        case .coolingDown(let retryAt):
            scheduleCooldownAutoRetry(
                target: target,
                appState: appState,
                skipModelId: skipModelId,
                forceRefresh: forceRefresh,
                retryAt: retryAt,
                stillActive: stillActive
            )
            return
        case .available:
            break
        }

        let generation = requestGeneration
        loadingKey = key
        requestTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.requestGeneration == generation {
                    if self.loadingKey == key {
                        self.loadingKey = nil
                    }
                    self.requestTask = nil
                }
            }
            let sense = await appState.lookupContextualWordSenseWithAI(
                articleId: target.articleId,
                focusIndex: target.focusIndex,
                surfaceForm: target.surfaceForm,
                lemma: target.lemma,
                dictionaryDefinitions: target.dictionaryDefinitions,
                isPhraseLookup: target.isPhraseLookup,
                skipModelId: skipModelId,
                forceRefresh: forceRefresh
            )
            guard !Task.isCancelled, self.requestGeneration == generation, stillActive() else {
                return
            }
            if let sense {
                self.applyResolvedSense(sense, for: target, appState: appState, animated: true)
            } else {
                self.handlePostFailureAvailability(
                    for: target,
                    appState: appState,
                    skipModelId: skipModelId,
                    forceRefresh: forceRefresh,
                    stillActive: stillActive
                )
            }
        }
    }

    /// Unified retry entry point for both standard word/phrase lookups and manually expanded multi-word spans ("多包一字").
    func retry(
        appState: AppState,
        articleId: String,
        focusIndex: Int,
        lookup: WordLookupResult,
        selection: ReaderSelectionState?,
        stillActive: @escaping @MainActor () -> Bool = { true }
    ) {
        guard !lookup.showingProperNoun else { return }

        if let sel = selection, sel.isManualMultiWordSpan {
            let target = ContextualSenseTarget.manualSpan(
                articleId: articleId,
                focusIndex: focusIndex,
                lookup: lookup,
                selection: sel
            )
            let skipId = sel.manualContextualSense?.modelConfigKey ?? cache[target.cacheKey]?.modelConfigKey
            schedule(
                target: target,
                appState: appState,
                skipModelId: skipId,
                forceRefresh: true,
                stillActive: stillActive
            )
            return
        }

        let target = ContextualSenseTarget.lookup(
            articleId: articleId,
            focusIndex: focusIndex,
            result: lookup,
            isPhraseLookup: selection?.mode == .phrase ? true : nil
        )
        let skipId = cache[target.cacheKey]?.modelConfigKey
        schedule(
            target: target,
            appState: appState,
            skipModelId: skipId,
            forceRefresh: true,
            stillActive: stillActive
        )
    }

    /// Handles the outcome of an externally debounced manual expansion (`AppState.expandReaderManualSelection`),
    /// reusing the exact same cache update, cooldown auto-retry, daily-exhausted notice, and failure notice logic.
    func handleExternalResolution(
        sense: ContextualWordSense?,
        for target: ContextualSenseTarget,
        appState: AppState,
        stillActive: @escaping @MainActor () -> Bool = { true }
    ) {
        guard stillActive() else {
            if let sense {
                storeCachedSense(sense, unitIndex: target.focusIndex)
            }
            return
        }
        if let sense {
            applyResolvedSense(sense, for: target, appState: appState, animated: true)
        } else {
            handlePostFailureAvailability(
                for: target,
                appState: appState,
                skipModelId: nil,
                forceRefresh: false,
                stillActive: stillActive
            )
        }
    }

    /// Surfaces quota notices and schedules cooldown auto-retry immediately when an external manual expansion
    /// skipped AI execution because all models were already cooling down or daily exhausted.
    func handlePrecheckNoticeIfBlocked(
        for target: ContextualSenseTarget,
        appState: AppState,
        stillActive: @escaping @MainActor () -> Bool = { true }
    ) {
        guard appState.aiSettings.effectiveAILookupAndBackfillEnabled,
              !target.lemma.isEmpty,
              stillActive() else {
            return
        }
        let availability = appState.service.aiAvailabilityStatus(
            for: .lookupAndBackfill,
            estimatedTokens: Self.defaultEstimatedTokens
        )
        switch availability {
        case .dailyExhausted:
            quotaNotice = .dailyExhausted
        case .coolingDown(let retryAt):
            scheduleCooldownAutoRetry(
                target: target,
                appState: appState,
                skipModelId: nil,
                forceRefresh: false,
                retryAt: retryAt,
                stillActive: stillActive
            )
        case .available, .unavailable:
            break
        }
    }

    // MARK: - Testing Support

    func awaitPendingTasks() async {
        while true {
            let currentRequest = requestTask
            let currentCooldown = cooldownRetryTask
            if currentRequest == nil && currentCooldown == nil {
                return
            }
            await currentRequest?.value
            await currentCooldown?.value
            if requestTask == nil && cooldownRetryTask == nil {
                return
            }
            await Task.yield()
        }
    }

    var hasActiveTaskOrCooldown: Bool {
        requestTask != nil || cooldownRetryTask != nil
    }

    // MARK: - Private Helpers

    private func applyResolvedSense(
        _ sense: ContextualWordSense,
        for target: ContextualSenseTarget,
        appState: AppState,
        animated: Bool
    ) {
        let update = {
            self.quotaNotice = .none
            self.cache[target.cacheKey] = sense
            self.syncManualSelectionIfNeeded(sense, for: target, appState: appState)
        }
        if animated {
            withAnimation(.easeInOut(duration: 0.2)) {
                update()
            }
        } else {
            update()
        }
    }

    private func syncManualSelectionIfNeeded(
        _ sense: ContextualWordSense,
        for target: ContextualSenseTarget,
        appState: AppState
    ) {
        guard let bounds = target.manualSpanBounds,
              var currentSel = appState.readerSelection,
              currentSel.articleId == target.articleId,
              currentSel.focusIndex == target.focusIndex,
              currentSel.mode == .word,
              currentSel.activeSpan.startTokenId == bounds.lowerBound,
              currentSel.activeSpan.endTokenId == bounds.upperBound else {
            return
        }
        currentSel.manualContextualSense = sense
        appState.readerSelection = currentSel
    }

    private func handlePostFailureAvailability(
        for target: ContextualSenseTarget,
        appState: AppState,
        skipModelId: String?,
        forceRefresh: Bool,
        stillActive: @escaping @MainActor () -> Bool
    ) {
        let postStatus = appState.service.aiAvailabilityStatus(
            for: .lookupAndBackfill,
            estimatedTokens: Self.defaultEstimatedTokens
        )
        switch postStatus {
        case .coolingDown(let retryAt):
            scheduleCooldownAutoRetry(
                target: target,
                appState: appState,
                skipModelId: skipModelId,
                forceRefresh: forceRefresh,
                retryAt: retryAt,
                stillActive: stillActive
            )
        case .dailyExhausted:
            quotaNotice = .dailyExhausted
        case .available:
            let reason = appState.service.lastAIFailureSummary(for: .lookupAndBackfill) ?? ""
            quotaNotice = .failed(reason: reason)
        case .unavailable:
            break
        }
    }

    private func scheduleCooldownAutoRetry(
        target: ContextualSenseTarget,
        appState: AppState,
        skipModelId: String?,
        forceRefresh: Bool,
        retryAt: Date,
        stillActive: @escaping @MainActor () -> Bool
    ) {
        cooldownRetryTask?.cancel()
        quotaNotice = .coolingDown(retryAt: retryAt)
        let generation = requestGeneration
        let delay = max(minCooldownDelaySeconds, retryAt.timeIntervalSince(now()) + cooldownBufferSeconds)
        let delayNs = UInt64(max(0, delay) * 1_000_000_000)

        cooldownRetryTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.requestGeneration == generation {
                    self.cooldownRetryTask = nil
                }
            }
            try? await self.cooldownSleep(delayNs)
            guard !Task.isCancelled, self.requestGeneration == generation, stillActive() else {
                return
            }
            self.schedule(
                target: target,
                appState: appState,
                skipModelId: skipModelId,
                forceRefresh: forceRefresh,
                stillActive: stillActive
            )
        }
    }
}
