import Foundation
import ReadingCore

// MARK: - Phase 3-2 Reader Selection, Phrase Scan, Debounced Manual Expand & Coreference (#66 ~ #70)

public struct ReaderSelectionState: Equatable, Sendable {
    public let articleId: String
    public let focusIndex: Int
    public let tappedTokenId: Int
    public let tappedWordIndex: Int
    public var mode: ReadingTapMode
    public var activeSpan: TokenSpan
    public let singleWordSpan: TokenSpan
    public let matchedProperNounSpan: TokenSpan?
    public let matchedPhrase: DetectedPhrase?
    public let matchedPhraseTokenIds: [Int]
    public let matchedPhraseBridgeTokenIds: [Int]
    public var canExpandLeft: Bool
    public var canExpandRight: Bool
    public var isManualExpandPending: Bool
    public var manualContextualSense: ContextualWordSense?
    public var coreferenceResolution: CoreferenceResolution?
    public var isCoreferenceLoading: Bool

    public var selectedTokenIds: Set<Int> {
        switch mode {
        case .phrase:
            return Set(matchedPhraseTokenIds.isEmpty ? activeSpan.wordTokenIds : matchedPhraseTokenIds)
        case .properNoun:
            return Set(matchedProperNounSpan?.wordTokenIds ?? activeSpan.wordTokenIds)
        case .coreference:
            return [tappedTokenId]
        case .word:
            return Set(activeSpan.wordTokenIds)
        }
    }

    public var activeBridgeTokenIds: Set<Int> {
        guard mode == .phrase, matchedPhrase?.isDiscontinuous == true else { return [] }
        return Set(matchedPhraseBridgeTokenIds)
    }

    public var isManualMultiWordSpan: Bool {
        mode == .word && activeSpan.wordTokenIds.count > 1
    }

    public init(
        articleId: String,
        focusIndex: Int,
        tappedTokenId: Int,
        tappedWordIndex: Int,
        mode: ReadingTapMode,
        activeSpan: TokenSpan,
        singleWordSpan: TokenSpan,
        matchedProperNounSpan: TokenSpan? = nil,
        matchedPhrase: DetectedPhrase? = nil,
        matchedPhraseTokenIds: [Int] = [],
        matchedPhraseBridgeTokenIds: [Int] = [],
        canExpandLeft: Bool = false,
        canExpandRight: Bool = false,
        isManualExpandPending: Bool = false,
        manualContextualSense: ContextualWordSense? = nil,
        coreferenceResolution: CoreferenceResolution? = nil,
        isCoreferenceLoading: Bool = false
    ) {
        self.articleId = articleId
        self.focusIndex = focusIndex
        self.tappedTokenId = tappedTokenId
        self.tappedWordIndex = tappedWordIndex
        self.mode = mode
        self.activeSpan = activeSpan
        self.singleWordSpan = singleWordSpan
        self.matchedProperNounSpan = matchedProperNounSpan
        self.matchedPhrase = matchedPhrase
        self.matchedPhraseTokenIds = matchedPhraseTokenIds
        self.matchedPhraseBridgeTokenIds = matchedPhraseBridgeTokenIds
        self.canExpandLeft = canExpandLeft
        self.canExpandRight = canExpandRight
        self.isManualExpandPending = isManualExpandPending
        self.manualContextualSense = manualContextualSense
        self.coreferenceResolution = coreferenceResolution
        self.isCoreferenceLoading = isCoreferenceLoading
    }
}

extension AppState {
    public static let manualExpandDebounceNanoseconds: UInt64 = 500_000_000

    public func setPhraseDetectionEnabled(_ enabled: Bool) {
        setAIFeatureEnabled(enabled, for: .phraseDetection)
    }

    @discardableResult
    public func scanPhrasesForProgressIfNeeded(
        articleId: String,
        focusIndex: Int
    ) async -> [DetectedPhrase] {
        guard aiSettings.effectivePhraseDetectionEnabled else { return [] }
        let outcome = await runAITask(fallback: nil, invalidProviders: { $0?.newlyInvalidProviders ?? [] }) {
            try await service.scanPhrasesForProgressIfNeeded(articleId: articleId, focusIndex: focusIndex)
        }
        if let notice = outcome?.userNotice, !notice.isEmpty {
            showSidebarToast(
                badge: .warning,
                title: "片語掃描提醒",
                description: notice,
                duration: .long
            )
        }
        return outcome?.phrases ?? []
    }

    @discardableResult
    public func selectReaderToken(
        articleId: String,
        focusIndex: Int,
        tokens: [TextToken],
        tokenId: Int
    ) -> ReaderSelectionState? {
        manualExpandDebounceTask?.cancel()

        guard let arbitration = try? service.resolveReadingTap(
            articleId: articleId,
            focusIndex: focusIndex,
            tokens: tokens,
            tappedTokenId: tokenId
        ) else {
            return nil
        }

        let cachedCoref: CoreferenceResolution? = arbitration.primaryMode == .coreference
            ? (try? service.cachedCoreferenceResolution(
                articleId: articleId,
                focusIndex: focusIndex,
                wordIndex: arbitration.tappedWordIndex
            ))
            : nil

        let selection = ReaderSelectionState(
            articleId: articleId,
            focusIndex: focusIndex,
            tappedTokenId: tokenId,
            tappedWordIndex: arbitration.tappedWordIndex,
            mode: arbitration.primaryMode,
            activeSpan: arbitration.selectedSpan,
            singleWordSpan: arbitration.singleWordSpan,
            matchedProperNounSpan: arbitration.matchedProperNounSpan,
            matchedPhrase: arbitration.matchedPhrase,
            matchedPhraseTokenIds: arbitration.matchedPhraseTokenIds,
            matchedPhraseBridgeTokenIds: arbitration.matchedPhraseBridgeTokenIds,
            canExpandLeft: arbitration.canExpandLeft,
            canExpandRight: arbitration.canExpandRight,
            isManualExpandPending: false,
            manualContextualSense: nil,
            coreferenceResolution: cachedCoref,
            isCoreferenceLoading: arbitration.primaryMode == .coreference && cachedCoref == nil && service.hasEligibleAIModel(for: .coreference)
        )
        readerSelection = selection
        speakLookupWordIfAutoEnabled(selection.activeSpan.surfaceText)
        return selection
    }

    public func switchReaderSelectionMode(to newMode: ReadingTapMode) {
        guard var sel = readerSelection else { return }
        manualExpandDebounceTask?.cancel()
        sel.isManualExpandPending = false
        switch newMode {
        case .phrase:
            guard let phrase = sel.matchedPhrase, aiSettings.effectivePhraseDetectionEnabled, !sel.matchedPhraseTokenIds.isEmpty else {
                return
            }
            sel.mode = .phrase
            sel.activeSpan = TokenSpan(
                startTokenId: sel.matchedPhraseTokenIds.first!,
                endTokenId: sel.matchedPhraseTokenIds.last!,
                wordTokenIds: sel.matchedPhraseTokenIds,
                surfaceText: phrase.displayForm,
                matchedLemma: phrase.lemma
            )
        case .word:
            sel.mode = .word
            sel.activeSpan = sel.singleWordSpan
        case .properNoun:
            guard let proper = sel.matchedProperNounSpan else { return }
            sel.mode = .properNoun
            sel.activeSpan = proper
        case .coreference:
            guard aiSettings.effectiveCoreferenceEnabled else { return }
            sel.mode = .coreference
            sel.activeSpan = sel.singleWordSpan
        }
        readerSelection = sel
    }

    /// Immediately expands the manual selection span (0ms UI update), cancels any prior pending AI lookup,
    /// and schedules a debounced AI contextual translation request (default 500ms).
    public func expandReaderManualSelection(
        articleId: String,
        focusIndex: Int,
        tokens: [TextToken],
        direction: SpanExpansionDirection,
        debounceNanoseconds: UInt64 = AppState.manualExpandDebounceNanoseconds,
        onSenseResolved: (@MainActor (ContextualWordSense?) -> Void)? = nil
    ) {
        guard var sel = readerSelection,
              sel.articleId == articleId,
              sel.focusIndex == focusIndex else {
            return
        }

        let baseSpan = sel.mode == .word ? sel.activeSpan : sel.singleWordSpan
        guard let expanded = service.expandSpan(tokens: tokens, currentSpan: baseSpan, direction: direction) else {
            return
        }

        // 0ms immediate UI state update
        manualExpandDebounceTask?.cancel()
        sel.mode = .word
        sel.activeSpan = expanded.span
        sel.canExpandLeft = expanded.canExpandLeft
        sel.canExpandRight = expanded.canExpandRight
        sel.manualContextualSense = nil
        let shouldQueryAI = service.hasEligibleAIModel(for: .lookupAndBackfill)
        sel.isManualExpandPending = shouldQueryAI
        readerSelection = sel

        guard shouldQueryAI else { return }

        let targetSurface = expanded.span.surfaceText
        let targetLemma = expanded.span.matchedLemma
        let targetStart = expanded.span.startTokenId
        let targetEnd = expanded.span.endTokenId

        manualExpandDebounceTask = Task { @MainActor [weak self] in
            if debounceNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: debounceNanoseconds)
            }
            guard !Task.isCancelled, let self else { return }
            let sense = await self.lookupContextualWordSenseWithAI(
                articleId: articleId,
                focusIndex: focusIndex,
                surfaceForm: targetSurface,
                lemma: targetLemma
            )
            guard !Task.isCancelled else { return }
            if var current = self.readerSelection,
               current.articleId == articleId,
               current.focusIndex == focusIndex,
               current.mode == .word,
               current.activeSpan.startTokenId == targetStart,
               current.activeSpan.endTokenId == targetEnd {
                current.isManualExpandPending = false
                current.manualContextualSense = sense
                self.readerSelection = current
            }
            onSenseResolved?(sense)
        }
    }

    private func mutateActiveCoreferenceSelection(
        articleId: String,
        focusIndex: Int,
        wordIndex: Int,
        _ mutate: (inout ReaderSelectionState) -> Void
    ) {
        guard var current = readerSelection,
              current.articleId == articleId,
              current.focusIndex == focusIndex,
              current.tappedWordIndex == wordIndex else {
            return
        }
        mutate(&current)
        readerSelection = current
    }

    @discardableResult
    public func resolveActiveCoreference(
        articleId: String,
        focusIndex: Int,
        wordIndex: Int
    ) async -> CoreferenceResolution? {
        guard aiSettings.effectiveCoreferenceEnabled else {
            mutateActiveCoreferenceSelection(articleId: articleId, focusIndex: focusIndex, wordIndex: wordIndex) {
                $0.isCoreferenceLoading = false
                $0.coreferenceResolution = nil
                $0.mode = .word
            }
            return nil
        }
        if let cached = try? service.cachedCoreferenceResolution(
            articleId: articleId,
            focusIndex: focusIndex,
            wordIndex: wordIndex
        ) {
            mutateActiveCoreferenceSelection(articleId: articleId, focusIndex: focusIndex, wordIndex: wordIndex) {
                $0.coreferenceResolution = cached
                $0.isCoreferenceLoading = false
            }
            return cached
        }

        guard service.hasEligibleAIModel(for: .coreference) else {
            mutateActiveCoreferenceSelection(articleId: articleId, focusIndex: focusIndex, wordIndex: wordIndex) {
                $0.isCoreferenceLoading = false
                $0.mode = .word
            }
            return nil
        }

        mutateActiveCoreferenceSelection(articleId: articleId, focusIndex: focusIndex, wordIndex: wordIndex) {
            $0.isCoreferenceLoading = true
        }

        let outcome = await runAITask(fallback: nil, invalidProviders: { $0?.newlyInvalidProviders ?? [] }) {
            try await service.resolveCoreferenceWithAI(
                articleId: articleId,
                focusIndex: focusIndex,
                wordIndex: wordIndex
            )
        }
        let resolved = outcome?.resolution
        mutateActiveCoreferenceSelection(articleId: articleId, focusIndex: focusIndex, wordIndex: wordIndex) {
            $0.isCoreferenceLoading = false
            $0.coreferenceResolution = resolved
            if resolved == nil {
                $0.mode = .word
            }
        }
        return resolved
    }

    public func clearReaderSelection() {
        manualExpandDebounceTask?.cancel()
        readerSelection = nil
    }
}
