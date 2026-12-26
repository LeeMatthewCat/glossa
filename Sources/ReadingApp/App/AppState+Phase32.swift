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
    public var matchedPhrase: DetectedPhrase?
    public var matchedPhraseTokenIds: [Int]
    public var matchedPhraseBridgeTokenIds: [Int]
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
        if let outcome, outcome.failureStage == .none, !outcome.wasDisabled {
            _ = reconcileActiveSelectionWithScannedPhrases(articleId: articleId)
        }
        return outcome?.phrases ?? []
    }

    /// Non-invasively reconciles an open reader lookup selection after background Layer 2 phrase
    /// scanning completes: fades in / updates the top `片語｜單字` capsule switch data WITHOUT
    /// changing the user's current `mode`, `activeSpan`, or visible definitions (#178).
    @discardableResult
    public func reconcileActiveSelectionWithScannedPhrases(
        articleId: String,
        tokensOverride: [TextToken]? = nil
    ) -> Bool {
        guard var sel = readerSelection,
              sel.articleId == articleId,
              sel.mode != .properNoun,
              sel.mode != .coreference else {
            return false
        }
        guard (try? service.hasUpToDatePhraseCache(articleId: articleId, focusIndex: sel.focusIndex)) == true else {
            return false
        }

        let tokens: [TextToken]
        if let tokensOverride {
            tokens = tokensOverride
        } else if let article = try? service.getArticle(id: articleId),
                  sel.focusIndex >= 0 && sel.focusIndex < article.focusUnits.count {
            tokens = service.tokenize(unit: article.focusUnits[sel.focusIndex])
        } else {
            return false
        }

        let resolved = try? service.resolveBestPhraseForTap(
            articleId: articleId,
            focusIndex: sel.focusIndex,
            tokens: tokens,
            tappedWordIndex: sel.tappedWordIndex
        )

        if let resolved {
            // While user is already reading an active phrase, never swap out to a different phrase/span
            // behind their back (which would desync the sentence box & capsule from open definitions).
            if sel.mode == .phrase {
                let samePhraseSpan = sel.matchedPhrase?.lemma == resolved.phrase.lemma
                    && sel.matchedPhraseTokenIds == resolved.tokenIds
                    && sel.matchedPhraseBridgeTokenIds == resolved.bridgeTokenIds
                guard samePhraseSpan else { return false }
            }
            let changed = sel.matchedPhrase != resolved.phrase
                || sel.matchedPhraseTokenIds != resolved.tokenIds
                || sel.matchedPhraseBridgeTokenIds != resolved.bridgeTokenIds
            guard changed else { return false }
            sel.matchedPhrase = resolved.phrase
            sel.matchedPhraseTokenIds = resolved.tokenIds
            sel.matchedPhraseBridgeTokenIds = resolved.bridgeTokenIds
            readerSelection = sel
            return true
        }

        // Layer 2 audited this sentence and rejected an earlier Layer 1 candidate (not user-saved):
        // only clean up the switch bar if user is already viewing `.word` mode; never yank `.phrase`.
        if sel.mode == .word,
           let existing = sel.matchedPhrase,
           existing.provider != DetectedPhrase.aiFallbackProvider {
            sel.matchedPhrase = nil
            sel.matchedPhraseTokenIds = []
            sel.matchedPhraseBridgeTokenIds = []
            readerSelection = sel
            return true
        }

        return false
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
            guard let phrase = sel.matchedPhrase,
                  (!phrase.requiresPhraseDetectionToggle || aiSettings.effectivePhraseDetectionEnabled),
                  !sel.matchedPhraseTokenIds.isEmpty else {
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
        let availability = service.aiAvailabilityStatus(for: .lookupAndBackfill, estimatedTokens: 500)
        let shouldQueryAI = (availability == .available)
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

    /// Promotes a single-word fallback phrase hint (discovered by the contextual sense model)
    /// into a merged phrase selection on the current sentence when its words align in `tokens`.
    @discardableResult
    public func selectFallbackPhrase(
        _ fallback: ContextualFallbackPhrase,
        tokens: [TextToken]
    ) -> ReaderSelectionState? {
        guard var sel = readerSelection,
              !fallback.lemma.isEmpty else {
            return nil
        }
        guard let aligned = service.alignPhraseTextToWordPositions(
            text: fallback.displayForm,
            segments: nil,
            lemma: fallback.lemma,
            in: tokens,
            coveringWordIndex: sel.tappedWordIndex
        ), aligned.count >= 2 else {
            return nil
        }

        let wordTokens = tokens.filter(\.isWord)
        let tokenIds = aligned.compactMap { pos in
            (pos >= 0 && pos < wordTokens.count) ? wordTokens[pos].id : nil
        }
        guard tokenIds.count >= 2,
              let firstId = tokenIds.first,
              let lastId = tokenIds.last else {
            return nil
        }

        let bridgePositions = PhraseNormalizer.computeBridgePositions(for: aligned)
        let bridgeTokenIds = bridgePositions.compactMap { pos in
            (pos >= 0 && pos < wordTokens.count) ? wordTokens[pos].id : nil
        }
        let isDiscontinuous = !bridgePositions.isEmpty
        let displayForm = isDiscontinuous
            ? fallback.lemma
            : (fallback.displayForm.isEmpty ? fallback.lemma : fallback.displayForm)

        let phrase = DetectedPhrase(
            focusIndex: sel.focusIndex,
            lemma: fallback.lemma,
            displayForm: displayForm,
            isDiscontinuous: isDiscontinuous,
            wordPositions: aligned,
            bridgePositions: bridgePositions,
            provider: DetectedPhrase.aiFallbackProvider,
            modelId: "contextual-sense"
        )

        manualExpandDebounceTask?.cancel()
        sel.isManualExpandPending = false
        sel.manualContextualSense = nil
        sel.matchedPhrase = phrase
        sel.matchedPhraseTokenIds = tokenIds
        sel.matchedPhraseBridgeTokenIds = bridgeTokenIds
        sel.mode = .phrase
        sel.activeSpan = TokenSpan(
            startTokenId: firstId,
            endTokenId: lastId,
            wordTokenIds: tokenIds,
            surfaceText: phrase.displayForm,
            matchedLemma: phrase.lemma
        )
        readerSelection = sel
        return sel
    }

    public func clearReaderSelection() {
        if let task = manualExpandDebounceTask {
            task.cancel()
            manualExpandDebounceTask = nil
        }
        if readerSelection != nil {
            readerSelection = nil
        }
    }
}
