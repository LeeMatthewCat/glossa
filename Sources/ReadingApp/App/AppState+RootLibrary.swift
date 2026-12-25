import Foundation
import ReadingCore

// MARK: - Morpheme & Root Library ViewModel State & Actions (Phase 6-2 / 6-3, #136, #145)

public enum MorphemeLibraryRoute: Equatable, Sendable {
    case hub
    case rootAtlas
    case prefixAtlas
    case suffixAtlas
    case rootDetail(allomorphId: String)
    case affixDetail(affixId: String, kind: WordAffixKind)

    public var isDetailPage: Bool {
        switch self {
        case .rootDetail, .affixDetail: return true
        case .hub, .rootAtlas, .prefixAtlas, .suffixAtlas: return false
        }
    }
}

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

    public func openMorphemeLibrary(now: Date = Date()) {
        stopSpeaking()
        morphemeRoute = .hub
        morphemeGlobalSearch = ""
        morphemeGlobalSearchSnapshot = .init()
        rootLibraryMode = .home
        clearRootCardMorphemeState()
        if destination != .rootLibrary {
            destination = .rootLibrary
        } else {
            refreshMorphemeHub(now: now)
        }
    }

    public func openMorphemeHub(now: Date = Date()) {
        stopSpeaking()
        clearCrossPageReturnStack()
        morphemeRoute = .hub
        rootLibraryMode = .home
        clearRootCardMorphemeState()
        refreshMorphemeHub(now: now)
    }

    public func openRootAtlas(now: Date = Date()) {
        stopSpeaking()
        clearCrossPageReturnStack()
        morphemeRoute = .rootAtlas
        rootLibraryMode = .home
        clearRootCardMorphemeState()
        refreshMorphemeHub(now: now)
        refreshRootLibrary()
    }

    public func openAffixAtlas(_ kind: WordAffixKind, now: Date = Date()) {
        stopSpeaking()
        clearCrossPageReturnStack()
        morphemeRoute = (kind == .prefix) ? .prefixAtlas : .suffixAtlas
        rootLibraryMode = .home
        clearRootCardMorphemeState()
        refreshMorphemeHub(now: now)
        refreshAffixAtlas(kind: kind, now: now)
    }

    public func openRootDetailFromAtlas(
        allomorphId: String,
        returnOrigin: MorphemeLibraryRoute = .rootAtlas,
        now: Date = Date()
    ) {
        stopSpeaking()
        morphemeDetailReturnOrigin = returnOrigin
        selectedRootAllomorphId = allomorphId
        rootLibraryMode = .home
        clearRootCardMorphemeState()
        morphemeRoute = .rootDetail(allomorphId: allomorphId)
        try? service.recordMorphemeVisit(kind: .root, morphemeId: allomorphId, now: now)
        if destination != .rootLibrary {
            destination = .rootLibrary
        }
        reloadSelectedRootDetail()
        refreshMorphemeHub(now: now)
    }

    public func openAffixDetail(
        affixId: String,
        returnOrigin: MorphemeLibraryRoute? = nil,
        now: Date = Date()
    ) {
        stopSpeaking()
        guard let detail = try? service.morphemeAffixDetail(forAffixId: affixId) else {
            return
        }
        let defaultOrigin: MorphemeLibraryRoute = (detail.affix.kind == .prefix) ? .prefixAtlas : .suffixAtlas
        morphemeDetailReturnOrigin = returnOrigin ?? defaultOrigin
        selectedAffixId = detail.affix.affixId
        affixDetailSnapshot = detail
        morphemeRoute = .affixDetail(affixId: detail.affix.affixId, kind: detail.affix.kind)
        try? service.recordMorphemeVisit(kind: MorphemeKind(affixKind: detail.affix.kind), morphemeId: detail.affix.affixId, now: now)
        if destination != .rootLibrary {
            destination = .rootLibrary
        }
        refreshMorphemeHub(now: now)
    }

    public func openMorphemeDetail(
        kind: MorphemeKind,
        morphemeId: String,
        returnOrigin: MorphemeLibraryRoute = .hub,
        now: Date = Date()
    ) {
        switch kind {
        case .root:
            openRootDetailFromAtlas(allomorphId: morphemeId, returnOrigin: returnOrigin, now: now)
        case .prefix, .suffix:
            openAffixDetail(affixId: morphemeId, returnOrigin: returnOrigin, now: now)
        }
    }

    public func returnFromMorphemeDetail(now: Date = Date()) {
        stopSpeaking()
        clearCrossPageReturnStack()
        rootLibraryMode = .home
        clearRootCardMorphemeState()
        rootLibraryHighlightedLemma = nil
        rootLibraryHighlightBadge = nil
        switch morphemeDetailReturnOrigin {
        case .hub:
            openMorphemeHub(now: now)
        case .rootAtlas:
            openRootAtlas(now: now)
        case .prefixAtlas:
            openAffixAtlas(.prefix, now: now)
        case .suffixAtlas:
            openAffixAtlas(.suffix, now: now)
        case .rootDetail, .affixDetail:
            openMorphemeHub(now: now)
        }
    }

    public func morphemeDetailBackButtonLabel(for kind: MorphemeKind) -> String {
        switch morphemeDetailReturnOrigin {
        case .hub:
            return "← 返回詞素庫 · 總覽"
        case .rootAtlas:
            return "← 返回詞素庫 · 字根"
        case .prefixAtlas:
            return "← 返回詞素庫 · 前綴"
        case .suffixAtlas:
            return "← 返回詞素庫 · 後綴"
        case .rootDetail, .affixDetail:
            return "← 返回詞素庫 · \(kind.labelZh)"
        }
    }

    public func setMorphemeGlobalSearch(_ query: String) {
        morphemeGlobalSearch = query
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            morphemeGlobalSearchSnapshot = .init()
        } else {
            morphemeGlobalSearchSnapshot = (try? service.searchMorphemes(query: trimmed)) ?? .init(query: trimmed)
        }
    }

    public func setRootLibraryLetterFilter(_ letter: String?) {
        rootLibraryLetterFilter = letter?.uppercased()
        refreshRootLibrary()
    }

    public func setAffixAtlasSearch(_ query: String, kind: WordAffixKind) {
        switch kind {
        case .prefix:
            prefixAtlasSearch = query
        case .suffix:
            suffixAtlasSearch = query
        }
        refreshAffixAtlas(kind: kind)
    }

    public func refreshMorphemeHub(now: Date = Date()) {
        let hub = (try? service.morphemeHubSnapshot(now: now)) ?? MorphemeHubSnapshot()
        morphemeHubSnapshot = hub
        morphemeLibraryTotalCount = hub.totalActiveMorphemeCount
        rootLibraryTotalCount = hub.rootPillar.totalCount
        morphemeQuizHomeSummary = (try? service.morphemeQuizHomeSummary(now: now)) ?? .init()
    }

    public func refreshAffixAtlas(kind: WordAffixKind, now: Date = Date()) {
        switch kind {
        case .prefix:
            prefixAtlasSnapshot = (try? service.queryAffixAtlas(kind: .prefix, search: prefixAtlasSearch, now: now))
                ?? MorphemeAffixAtlasSnapshot(kind: .prefix)
        case .suffix:
            suffixAtlasSnapshot = (try? service.queryAffixAtlas(kind: .suffix, search: suffixAtlasSearch, now: now))
                ?? MorphemeAffixAtlasSnapshot(kind: .suffix)
        }
    }

    /// Sets 3-tier familiarity (`不會` / `不熟` / `已掌握`) directly in independent morpheme FSRS
    /// without mutating `vocab_entries` or the daily quiz badge (#146).
    @discardableResult
    public func setMorphemeFamiliarity(
        kind: MorphemeKind,
        morphemeId: String,
        familiarity: Familiarity,
        now: Date = Date()
    ) -> MorphemeFSRSState? {
        do {
            let saved = try service.setMorphemeFamiliarity(
                kind: kind,
                morphemeId: morphemeId,
                familiarity: familiarity,
                now: now
            )
            refreshMorphemeHub(now: now)
            switch kind {
            case .root:
                refreshRootLibrary()
            case .prefix:
                refreshAffixAtlas(kind: .prefix, now: now)
                if selectedAffixId == morphemeId {
                    affixDetailSnapshot = try? service.morphemeAffixDetail(forAffixId: morphemeId)
                }
            case .suffix:
                refreshAffixAtlas(kind: .suffix, now: now)
                if selectedAffixId == morphemeId {
                    affixDetailSnapshot = try? service.morphemeAffixDetail(forAffixId: morphemeId)
                }
            }
            return saved
        } catch {
            showSidebarToast(
                badge: .error,
                title: "更新熟悉度失敗",
                description: "無法寫入詞素熟悉度，請稍後再試。",
                duration: .long
            )
            return nil
        }
    }

    /// Collects a representative word from the Affix Detail page (`+` button), recording first-origin
    /// as `詞素庫 · <拼法>` while preserving existing vocab entry origins untouched (#146).
    @discardableResult
    public func collectWordFromAffixDetail(
        lemma: String,
        affixId: String,
        now: Date = Date()
    ) -> VocabEntry? {
        do {
            let saved = try service.collectWordFromAffixDetail(lemma: lemma, affixId: affixId, now: now)
            reloadVocabState(includeTags: false, includeQuizSummary: true, now: now)
            if selectedAffixId == affixId {
                affixDetailSnapshot = try? service.morphemeAffixDetail(forAffixId: affixId)
            }
            if let affix = service.affixInfo(forAffixId: affixId) {
                refreshAffixAtlas(kind: affix.kind, now: now)
                let label = affix.kind.formattedSurface(affix.canonicalForm)
                showSidebarToast(
                    badge: .success,
                    title: "已加入單字庫",
                    description: "已將「\(saved.displayForm)」加入單字庫（詞素庫 · \(label)）。",
                    duration: .short
                )
            } else {
                showSidebarToast(
                    badge: .success,
                    title: "已加入單字庫",
                    description: "已將「\(saved.displayForm)」加入單字庫。",
                    duration: .short
                )
            }
            return saved
        } catch {
            showSidebarToast(
                badge: .error,
                title: "加入單字庫失敗",
                description: "無法加入此詞條，請稍後再試。",
                duration: .long
            )
            return nil
        }
    }

    /// Jumps from an Affix Detail page's saved-word card into Vocab Library Detail,
    /// pushing a return entry so the top bar returns directly back to the affix study page (#149).
    public func jumpFromAffixDetailToVocabDetail(lemma: String) {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return }
        stopSpeaking()
        if let detail = affixDetailSnapshot {
            crossPageReturnStack.append(
                .affixDetail(
                    affixId: detail.affix.affixId,
                    kind: detail.affix.kind,
                    displayForm: detail.displayForm,
                    returnOrigin: morphemeDetailReturnOrigin
                )
            )
        }
        pendingVocabRestoreSnapshot = nil
        pendingVocabTarget = PendingVocabTarget(lemma: normalized, isProperNoun: false)
        destination = .vocab
    }

    /// Launches Morpheme Quiz from Morpheme Hub or Atlas pages (#148).
    public func requestMorphemeQuiz(isDueReview: Bool, scopeKind: MorphemeKind?) {
        let scope: MorphemeQuizScope = {
            switch scopeKind {
            case .root: return .roots
            case .prefix: return .prefixes
            case .suffix: return .suffixes
            case nil: return .all
            }
        }()
        let mode: MorphemeQuizMode = isDueReview ? .dueReview : .highFreqNew
        _ = startMorphemeQuiz(mode: mode, scope: scope, launchedFromMorphemeLibrary: true)
    }

    public func openRootLibrary(allomorphId: String? = nil, highlightLemma: String? = nil, highlightBadge: String? = nil) {
        stopSpeaking()
        rootLibraryHighlightedLemma = highlightLemma?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        rootLibraryHighlightBadge = highlightBadge
        if let allomorphId, !allomorphId.isEmpty {
            selectedRootAllomorphId = allomorphId
            rootLibraryMode = .home
            morphemeDetailReturnOrigin = .rootAtlas
            morphemeRoute = .rootDetail(allomorphId: allomorphId)
            try? service.recordMorphemeVisit(kind: .root, morphemeId: allomorphId)
            clearRootCardMorphemeState()
        } else {
            morphemeRoute = .hub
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
            sort: rootLibrarySort,
            initialLetter: rootLibraryLetterFilter
        )) ?? WordRootLibrarySnapshot()

        rootLibrarySnapshot = snapshot
        rootLibraryTotalCount = snapshot.totalCatalogCount
        refreshMorphemeHub()

        if let current = selectedRootAllomorphId {
            // Keep explicit selection if it still exists in catalog (even if filtered out of list when jumping).
            if (try? service.rootLibraryDetail(forAllomorphId: current)) == nil {
                selectedRootAllomorphId = snapshot.items.first?.allomorphId
            }
        } else {
            selectedRootAllomorphId = snapshot.items.first?.allomorphId
        }

        reloadSelectedRootDetail()
        if case .prefixAtlas = morphemeRoute {
            refreshAffixAtlas(kind: .prefix)
        } else if case .suffixAtlas = morphemeRoute {
            refreshAffixAtlas(kind: .suffix)
        } else if case .affixDetail(let affixId, _) = morphemeRoute {
            affixDetailSnapshot = try? service.morphemeAffixDetail(forAffixId: affixId)
        }
    }

    public func selectRootAllomorph(_ allomorphId: String, resetToHome: Bool = true) {
        stopSpeaking()
        selectedRootAllomorphId = allomorphId
        morphemeRoute = .rootDetail(allomorphId: allomorphId)
        try? service.recordMorphemeVisit(kind: .root, morphemeId: allomorphId)
        if resetToHome {
            rootLibraryMode = .home
            clearRootCardMorphemeState()
        }
        reloadSelectedRootDetail()
        refreshMorphemeHub()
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
            showSidebarToast(
                badge: .error,
                title: "更新熟悉度失敗",
                description: "無法寫入詞條熟悉度，請稍後再試。",
                duration: .long
            )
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
            showSidebarToast(
                badge: .success,
                title: "已加入單字庫",
                description: "已將「\(saved.displayForm)」加入單字庫。",
                duration: .short
            )
            return saved
        } catch {
            showSidebarToast(
                badge: .error,
                title: "加入單字庫失敗",
                description: "無法加入此詞條，請稍後再試。",
                duration: .long
            )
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
            showSidebarToast(
                badge: .warning,
                title: "尚未解鎖測驗",
                description: "請先看完此字根的全部常用字以解鎖字根測驗。",
                duration: .long
            )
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
