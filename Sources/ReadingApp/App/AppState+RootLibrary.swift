import Foundation
import ReadingCore

// MARK: - Root Library ViewModel State & Actions (Phase 6-2.2, #136)

public enum RootLibrarySubMode: Equatable, Sendable {
    case home
    case cardBrowse(index: Int)

    public var isCardBrowse: Bool {
        if case .cardBrowse = self { return true }
        return false
    }

    public var cardIndex: Int? {
        if case .cardBrowse(let idx) = self { return idx }
        return nil
    }
}

public enum RootCardMorphemeSelection: Equatable, Sendable {
    case none
    case affix(affixId: String, surface: String)
    case root(rootId: String, allomorphId: String, surface: String)
}

extension AppState {
    public var currentRootCardWord: WordRootLibraryWordItem? {
        guard case .cardBrowse(let idx) = rootLibraryMode,
              let detail = rootDetailSnapshot,
              detail.words.indices.contains(idx) else {
            return nil
        }
        return detail.words[idx]
    }

    public var canGoToPreviousRootCard: Bool {
        guard case .cardBrowse(let idx) = rootLibraryMode else { return false }
        return idx > 0
    }

    public var canGoToNextRootCard: Bool {
        guard case .cardBrowse(let idx) = rootLibraryMode,
              let detail = rootDetailSnapshot else { return false }
        return idx + 1 < detail.words.count
    }

    public func openRootLibrary(allomorphId: String? = nil, highlightLemma: String? = nil, highlightBadge: String? = nil) {
        stopSpeaking()
        rootLibraryHighlightedLemma = highlightLemma?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        rootLibraryHighlightBadge = highlightBadge
        if let allomorphId, !allomorphId.isEmpty {
            selectedRootAllomorphId = allomorphId
            rootLibraryMode = .home
            clearRootCardMorphemeState()
        }
        if destination != .rootLibrary {
            destination = .rootLibrary
        } else {
            refreshRootLibrary()
        }
    }

    public func setRootLibraryFilter(_ filter: WordRootLibraryFilter) {
        rootLibraryFilter = filter
        refreshRootLibrary()
    }

    public func setRootLibrarySort(_ sort: WordRootLibrarySort) {
        rootLibrarySort = sort
        refreshRootLibrary()
    }

    public func setRootLibrarySearch(_ search: String) {
        rootLibrarySearch = search
        refreshRootLibrary()
    }

    public func refreshRootLibrary() {
        let snapshot = (try? service.queryRootLibrary(
            filter: rootLibraryFilter,
            search: rootLibrarySearch,
            sort: rootLibrarySort
        )) ?? WordRootLibrarySnapshot()

        rootLibrarySnapshot = snapshot
        rootLibraryTotalCount = snapshot.totalCatalogCount

        if let current = selectedRootAllomorphId {
            // Keep explicit selection if it still exists in catalog (even if filtered out of list when jumping).
            if (try? service.rootLibraryDetail(forAllomorphId: current)) == nil {
                selectedRootAllomorphId = snapshot.items.first?.allomorphId
            }
        } else {
            selectedRootAllomorphId = snapshot.items.first?.allomorphId
        }

        reloadSelectedRootDetail()
    }

    public func selectRootAllomorph(_ allomorphId: String, resetToHome: Bool = true) {
        stopSpeaking()
        selectedRootAllomorphId = allomorphId
        if resetToHome {
            rootLibraryMode = .home
            clearRootCardMorphemeState()
        }
        reloadSelectedRootDetail()
    }

    public func openRootCardBrowse(at index: Int, now: Date = Date()) {
        stopSpeaking()
        guard let allomorphId = selectedRootAllomorphId else { return }
        if rootDetailSnapshot == nil || rootDetailSnapshot?.allomorph.allomorphId != allomorphId {
            reloadSelectedRootDetail()
        }
        guard let detail = rootDetailSnapshot, !detail.words.isEmpty else { return }
        let clamped = min(max(0, index), detail.words.count - 1)
        rootLibraryMode = .cardBrowse(index: clamped)
        clearRootCardMorphemeState()

        _ = try? service.recordRootBrowseProgress(allomorphId: allomorphId, viewedIndex: clamped, now: now)
        refreshRootLibrary()
        loadCurrentRootCardResources()
    }

    public func resumeRootCardBrowse(now: Date = Date()) {
        guard let summary = rootDetailSnapshot?.summary else { return }
        openRootCardBrowse(at: summary.nextResumeIndex, now: now)
    }

    public func returnToRootHome() {
        stopSpeaking()
        rootLibraryMode = .home
        clearRootCardMorphemeState()
        reloadSelectedRootDetail()
    }

    public func goToPreviousRootCard(now: Date = Date()) {
        guard case .cardBrowse(let idx) = rootLibraryMode, idx > 0 else { return }
        openRootCardBrowse(at: idx - 1, now: now)
    }

    public func goToNextRootCard(now: Date = Date()) {
        guard case .cardBrowse(let idx) = rootLibraryMode,
              let detail = rootDetailSnapshot,
              idx + 1 < detail.words.count else { return }
        openRootCardBrowse(at: idx + 1, now: now)
    }

    public func selectRootCardMorpheme(_ segment: WordMorphemeSegment) {
        guard let word = currentRootCardWord else { return }
        switch segment.kind {
        case .prefix, .suffix:
            if case .affix(let currentId, let currentSurface) = rootCardMorphemeSelection,
               currentId == segment.morphemeId && currentSurface == segment.surface {
                collapseRootCardMorphemeDetail()
                return
            }
            guard let detail = try? service.wordAffixDetail(
                forAffixId: segment.morphemeId,
                surface: segment.surface,
                excludingLemma: word.lemma
            ) else {
                return
            }
            rootCardMorphemeSelection = .affix(affixId: segment.morphemeId, surface: segment.surface)
            rootCardAffixDetail = detail
            rootCardRootCognateGroup = nil
            rootCardShowAllDictCognates = false

        case .root:
            let allomorphId = segment.allomorphId ?? word.breakdown?.primaryAllomorphId ?? selectedRootAllomorphId ?? ""
            guard !allomorphId.isEmpty else { return }
            if case .root(let currentRootId, let currentAlloId, _) = rootCardMorphemeSelection,
               currentRootId == segment.morphemeId && currentAlloId == allomorphId {
                collapseRootCardMorphemeDetail()
                return
            }
            guard let group = try? service.wordRootCognateGroup(
                forAllomorphId: allomorphId,
                excludingLemma: word.lemma
            ) else {
                return
            }
            rootCardMorphemeSelection = .root(
                rootId: group.root.rootId,
                allomorphId: group.allomorph.allomorphId,
                surface: segment.surface
            )
            rootCardRootCognateGroup = group
            rootCardAffixDetail = nil
            rootCardShowAllDictCognates = false
        }
    }

    public func selectRootCardFreeRootDetail() {
        guard let word = currentRootCardWord,
              let breakdown = word.breakdown else { return }
        let synthetic = WordMorphemeSegment(
            kind: .root,
            morphemeId: breakdown.primaryRoot.rootId,
            allomorphId: breakdown.primaryAllomorphId,
            surface: breakdown.primaryAllomorphSurfaceForm,
            meaningZh: breakdown.primaryRoot.coreMeaningZh
        )
        selectRootCardMorpheme(synthetic)
    }

    public func selectRootCardDrawerAllomorph(_ allomorphId: String) {
        guard let word = currentRootCardWord,
              let group = try? service.wordRootCognateGroup(
                  forAllomorphId: allomorphId,
                  excludingLemma: word.lemma
              ) else { return }
        rootCardMorphemeSelection = .root(
            rootId: group.root.rootId,
            allomorphId: group.allomorph.allomorphId,
            surface: group.allomorph.surfaceForm
        )
        rootCardRootCognateGroup = group
        rootCardAffixDetail = nil
        rootCardShowAllDictCognates = false
    }

    public func collapseRootCardMorphemeDetail() {
        clearRootCardMorphemeState()
    }

    public func expandAllRootCardDictCognates() {
        rootCardShowAllDictCognates = true
    }

    @discardableResult
    public func setRootCardFamiliarity(_ familiarity: Familiarity, now: Date = Date()) -> VocabEntry? {
        guard let word = currentRootCardWord else { return nil }
        let origin: VocabOrigin = selectedRootAllomorphId.map { .root(allomorphId: $0) } ?? .manual
        do {
            let saved = try service.setFamiliarity(
                lemma: word.lemma,
                familiarity: familiarity,
                displayForm: word.lemma,
                origin: origin,
                now: now
            )
            reloadVocabState(includeTags: false, includeQuizSummary: true, now: now)
            refreshRootLibrary()
            refreshRootCardMorphemeDetailIfOpen()
            return saved
        } catch {
            showToast("更新熟悉度失敗")
            return nil
        }
    }

    @discardableResult
    public func collectRootCardMorphemeCognate(lemma: String, now: Date = Date()) -> VocabEntry? {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return nil }
        let origin: VocabOrigin = {
            switch rootCardMorphemeSelection {
            case .root(_, let drawerAlloId, _):
                return .root(allomorphId: drawerAlloId)
            case .affix:
                return .manual
            case .none:
                return selectedRootAllomorphId.map { .root(allomorphId: $0) } ?? .manual
            }
        }()
        do {
            let saved = try service.collectActiveWord(
                lemma: normalized,
                displayForm: normalized,
                origin: origin,
                now: now
            )
            reloadVocabState(includeTags: false, includeQuizSummary: true, now: now)
            refreshRootLibrary()
            refreshRootCardMorphemeDetailIfOpen()
            showToast("已將「\(saved.displayForm)」加入單字庫")
            return saved
        } catch {
            showToast("加入單字庫失敗")
            return nil
        }
    }

    public func speakCurrentRootCardWord() {
        guard let word = currentRootCardWord else { return }
        toggleSpeak(word.lemma)
    }

    /// Entry point for launching Root Quiz from Root Home or Card Browser (#137).
    public func launchRootQuizFromLibrary(
        allomorphId: String,
        scopeWordCount: Int,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        stopSpeaking()
        guard let detail = try? service.rootLibraryDetail(forAllomorphId: allomorphId),
              detail.summary.isQuizUnlocked else {
            showToast("請先看完此字根的全部常用字以解鎖字根測驗")
            return
        }
        let started = startRootQuiz(
            allomorphId: detail.allomorph.allomorphId,
            scopeMode: .allWords,
            browseWordLimit: max(detail.summary.commonWordCount, scopeWordCount),
            launchedFromRootLibrary: true,
            now: now,
            calendar: calendar
        )
        guard started else { return }
        crossPageReturnStack.append(
            .rootLibrary(
                allomorphId: detail.allomorph.allomorphId,
                surfaceForm: detail.allomorph.surfaceForm,
                mode: rootLibraryMode,
                filter: rootLibraryFilter,
                sort: rootLibrarySort,
                search: rootLibrarySearch
            )
        )
        destination = .quiz
    }

    // MARK: - Internal Refresh Helpers

    private func reloadSelectedRootDetail() {
        guard let allomorphId = selectedRootAllomorphId else {
            rootDetailSnapshot = nil
            rootCardDictionaryEntry = nil
            rootCardClickableAffixIds = []
            return
        }
        rootDetailSnapshot = try? service.rootLibraryDetail(forAllomorphId: allomorphId)
        if case .cardBrowse(let idx) = rootLibraryMode {
            if let detail = rootDetailSnapshot, !detail.words.isEmpty {
                let clamped = min(max(0, idx), detail.words.count - 1)
                if clamped != idx {
                    rootLibraryMode = .cardBrowse(index: clamped)
                }
                loadCurrentRootCardResources()
            } else {
                rootLibraryMode = .home
                clearRootCardMorphemeState()
            }
        }
    }

    private func loadCurrentRootCardResources() {
        guard let word = currentRootCardWord else {
            rootCardDictionaryEntry = nil
            rootCardClickableAffixIds = []
            return
        }
        let detail = try? service.vocabDetail(lemma: word.lemma, isProperNoun: false)
        rootCardDictionaryEntry = detail?.dictionaryEntry

        var clickable: Set<String> = []
        if let segments = word.breakdown?.segments {
            for seg in segments where seg.kind != .root {
                if !seg.morphemeId.isEmpty, service.affixInfo(forAffixId: seg.morphemeId) != nil {
                    clickable.insert(seg.morphemeId)
                }
            }
        }
        rootCardClickableAffixIds = clickable
    }

    private func refreshRootCardMorphemeDetailIfOpen() {
        guard let word = currentRootCardWord else { return }
        switch rootCardMorphemeSelection {
        case .none:
            return
        case .affix(let affixId, let surface):
            rootCardAffixDetail = try? service.wordAffixDetail(
                forAffixId: affixId,
                surface: surface,
                excludingLemma: word.lemma
            )
        case .root(_, let allomorphId, _):
            rootCardRootCognateGroup = try? service.wordRootCognateGroup(
                forAllomorphId: allomorphId,
                excludingLemma: word.lemma
            )
        }
    }

    private func clearRootCardMorphemeState() {
        rootCardMorphemeSelection = .none
        rootCardAffixDetail = nil
        rootCardRootCognateGroup = nil
        rootCardShowAllDictCognates = false
    }
}
