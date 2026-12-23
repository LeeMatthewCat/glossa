import Foundation
import ReadingCore

// MARK: - Cross-Page Context Navigation Stack (Phase 6-2.3, ADR-0012, #138)

public struct PendingVocabTarget: Equatable, Hashable, Sendable {
    public let lemma: String
    public let isProperNoun: Bool

    public init(lemma: String, isProperNoun: Bool = false) {
        self.lemma = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.isProperNoun = isProperNoun
    }
}

public struct VocabLibraryReturnSnapshot: Equatable, Sendable {
    public let selectedFilter: VocabFilter
    public let searchQuery: String
    public let formFilter: VocabFormFilter
    public let originFilter: VocabOriginFilter
    public let articleFilter: VocabArticleFilter
    public let tagFilter: VocabTagFilter
    public let selectedLemma: String?
    public let selectedIsProperNoun: Bool

    public init(
        selectedFilter: VocabFilter = .all,
        searchQuery: String = "",
        formFilter: VocabFormFilter = .all,
        originFilter: VocabOriginFilter = .all,
        articleFilter: VocabArticleFilter = .all,
        tagFilter: VocabTagFilter = .all,
        selectedLemma: String? = nil,
        selectedIsProperNoun: Bool = false
    ) {
        self.selectedFilter = selectedFilter
        self.searchQuery = searchQuery
        self.formFilter = formFilter
        self.originFilter = originFilter
        self.articleFilter = articleFilter
        self.tagFilter = tagFilter
        self.selectedLemma = selectedLemma
        self.selectedIsProperNoun = selectedIsProperNoun
    }
}

public enum CrossPageReturnEntry: Equatable, Sendable {
    case vocab(lemma: String, isProperNoun: Bool, snapshot: VocabLibraryReturnSnapshot?)
    case article(articleId: String, articleTitle: String, focusIndex: Int, lookupLemma: String, isCollected: Bool)
    case rootLibrary(
        allomorphId: String,
        surfaceForm: String,
        mode: RootLibrarySubMode,
        filter: WordRootLibraryFilter,
        sort: WordRootLibrarySort,
        search: String
    )
    case affixDetail(
        affixId: String,
        kind: WordAffixKind,
        displayForm: String,
        returnOrigin: MorphemeLibraryRoute
    )

    public var backButtonLabel: String {
        switch self {
        case .vocab(let lemma, _, _):
            return "← 返回單字庫：\(lemma)"
        case .article(_, let title, let focusIndex, _, _):
            if focusIndex >= 0 {
                return "← 返回文章：\(title) (第 \(focusIndex + 1) 句)"
            }
            return "← 返回文章：\(title)"
        case .rootLibrary(_, let surfaceForm, _, _, _, _):
            return "← 返回詞素庫：\(surfaceForm)"
        case .affixDetail(_, _, let displayForm, _):
            return "← 返回詞素庫：\(displayForm)"
        }
    }

    public var quizBackButtonLabel: String {
        switch self {
        case .rootLibrary(_, let surfaceForm, _, _, _, _):
            return "‹ 返回詞素庫：\(surfaceForm)"
        case .affixDetail(_, _, let displayForm, _):
            return "‹ 返回詞素庫：\(displayForm)"
        case .vocab(let lemma, _, _):
            return "‹ 返回單字庫：\(lemma)"
        case .article(_, let title, _, _, _):
            return "‹ 返回文章：\(title)"
        }
    }

    public var contextHintText: String {
        switch self {
        case .vocab:
            return "保留原本單字庫的捲動位置與篩選條件"
        case .article(_, _, _, let lemma, let isCollected):
            return isCollected ? "保留原本閱讀句與查詞位置" : "\(lemma) 維持未收錄狀態"
        case .rootLibrary(_, let surfaceForm, _, _, _, _):
            return "返回剛才停留在詞素庫 \(surfaceForm) 的瀏覽位置"
        case .affixDetail(_, _, let displayForm, _):
            return "返回剛才瀏覽的詞綴重點整理頁 \(displayForm)"
        }
    }
}

extension AppState {
    public var activeCrossPageReturnEntry: CrossPageReturnEntry? {
        crossPageReturnStack.last
    }

    public var hasRootLibraryReturnEntry: Bool {
        if case .rootLibrary = activeCrossPageReturnEntry { return true }
        return false
    }

    public func clearCrossPageReturnStack() {
        crossPageReturnStack.removeAll()
        rootLibraryHighlightedLemma = nil
        rootLibraryHighlightBadge = nil
    }

    /// Jumps from Vocab Detail (origin pill or WordRootDrawerView) into Root Library,
    /// pushing a return entry that restores filter state, selection, and scroll position on return.
    public func jumpFromVocabToRootLibrary(
        allomorphId: String,
        sourceLemma: String,
        isProperNoun: Bool = false,
        vocabSnapshot: VocabLibraryReturnSnapshot? = nil
    ) {
        let normalizedAllo = allomorphId.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedLemma = sourceLemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedAllo.isEmpty else { return }

        stopSpeaking()
        crossPageReturnStack.append(
            .vocab(lemma: normalizedLemma, isProperNoun: isProperNoun, snapshot: vocabSnapshot)
        )
        openRootLibrary(
            allomorphId: normalizedAllo,
            highlightLemma: normalizedLemma.isEmpty ? nil : normalizedLemma,
            highlightBadge: "自單字庫定位"
        )
    }

    /// Jumps from Article Reader LookupTrayView (works for both collected and uncollected words) into Root Library
    /// without forcing vocabulary collection.
    public func jumpFromArticleToRootLibrary(
        allomorphId: String,
        articleId: String,
        focusIndex: Int,
        lookupLemma: String
    ) {
        let normalizedAllo = allomorphId.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedLemma = lookupLemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedAllo.isEmpty else { return }

        stopSpeaking()
        let title = articles.first(where: { $0.id == articleId })?.title
            ?? (try? service.getArticle(id: articleId))?.title
            ?? "文章"
        let existingEntry = try? service.vocabEntry(lemma: normalizedLemma, isProperNoun: false)
        let isCollected = (existingEntry?.entryKind == .active)

        crossPageReturnStack.append(
            .article(
                articleId: articleId,
                articleTitle: title,
                focusIndex: focusIndex,
                lookupLemma: normalizedLemma,
                isCollected: isCollected
            )
        )
        openRootLibrary(
            allomorphId: normalizedAllo,
            highlightLemma: normalizedLemma.isEmpty ? nil : normalizedLemma,
            highlightBadge: isCollected ? "自文章定位" : "文章定位 · 未收錄"
        )
    }

    /// Jumps from Vocab Detail (origin pill or 6-1.5 affix drawer) straight to `#affixDetailPage`,
    /// pushing a return entry that restores Vocab Library filter/selection state (#149).
    public func jumpFromVocabToAffix(
        affixId: String,
        sourceLemma: String,
        isProperNoun: Bool = false,
        vocabSnapshot: VocabLibraryReturnSnapshot? = nil,
        now: Date = Date()
    ) {
        let normalizedAffix = affixId.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedLemma = sourceLemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedAffix.isEmpty, service.isActiveMorphemeAffix(affixId: normalizedAffix) else { return }

        stopSpeaking()
        crossPageReturnStack.append(
            .vocab(lemma: normalizedLemma, isProperNoun: isProperNoun, snapshot: vocabSnapshot)
        )
        openAffixDetail(affixId: normalizedAffix, returnOrigin: nil, now: now)
    }

    /// Jumps from Article Reader LookupTrayView's 6-1.5 affix drawer straight to `#affixDetailPage`,
    /// pushing a return entry that restores the exact reading focus sentence (#149).
    public func jumpFromArticleToAffix(
        affixId: String,
        articleId: String,
        focusIndex: Int,
        lookupLemma: String,
        now: Date = Date()
    ) {
        let normalizedAffix = affixId.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedLemma = lookupLemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedAffix.isEmpty, service.isActiveMorphemeAffix(affixId: normalizedAffix) else { return }

        stopSpeaking()
        let title = articles.first(where: { $0.id == articleId })?.title
            ?? (try? service.getArticle(id: articleId))?.title
            ?? "文章"
        let existingEntry = try? service.vocabEntry(lemma: normalizedLemma, isProperNoun: false)
        let isCollected = (existingEntry?.entryKind == .active)

        crossPageReturnStack.append(
            .article(
                articleId: articleId,
                articleTitle: title,
                focusIndex: focusIndex,
                lookupLemma: normalizedLemma,
                isCollected: isCollected
            )
        )
        openAffixDetail(affixId: normalizedAffix, returnOrigin: nil, now: now)
    }

    /// Jumps from a Root Word Card's 6-1.5 affix drawer straight to `#affixDetailPage`,
    /// pushing a `.rootLibrary` return entry preserving exact root card index (#149).
    public func jumpFromRootCardToAffix(
        affixId: String,
        now: Date = Date()
    ) {
        let normalizedAffix = affixId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedAffix.isEmpty, service.isActiveMorphemeAffix(affixId: normalizedAffix) else { return }

        stopSpeaking()
        let alloId = selectedRootAllomorphId ?? rootDetailSnapshot?.allomorph.allomorphId ?? ""
        let surface = rootDetailSnapshot?.allomorph.surfaceForm ?? alloId
        if !alloId.isEmpty {
            crossPageReturnStack.append(
                .rootLibrary(
                    allomorphId: alloId,
                    surfaceForm: surface,
                    mode: rootLibraryMode,
                    filter: rootLibraryFilter,
                    sort: rootLibrarySort,
                    search: rootLibrarySearch
                )
            )
        }
        openAffixDetail(affixId: normalizedAffix, returnOrigin: nil, now: now)
    }

    /// Jumps from Root Library (Root Home preview card or Word Card) into Vocab Library Detail
    /// while preserving the entry's original first-encounter origin.
    public func jumpFromRootLibraryToVocabDetail(lemma: String) {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return }

        stopSpeaking()
        let alloId = selectedRootAllomorphId ?? rootDetailSnapshot?.allomorph.allomorphId ?? ""
        let surface = rootDetailSnapshot?.allomorph.surfaceForm ?? alloId
        if !alloId.isEmpty {
            crossPageReturnStack.append(
                .rootLibrary(
                    allomorphId: alloId,
                    surfaceForm: surface,
                    mode: rootLibraryMode,
                    filter: rootLibraryFilter,
                    sort: rootLibrarySort,
                    search: rootLibrarySearch
                )
            )
        }
        pendingVocabRestoreSnapshot = nil
        pendingVocabTarget = PendingVocabTarget(lemma: normalized, isProperNoun: false)
        destination = .vocab
    }

    /// Pops the top cross-page return entry and restores the originating page, filters, scroll anchor, or sentence.
    @discardableResult
    public func popCrossPageReturn() -> CrossPageReturnEntry? {
        guard let entry = crossPageReturnStack.popLast() else { return nil }
        stopSpeaking()
        switch entry {
        case .vocab(let lemma, let isProperNoun, let snapshot):
            rootLibraryHighlightedLemma = nil
            rootLibraryHighlightBadge = nil
            pendingVocabRestoreSnapshot = snapshot
            pendingVocabTarget = PendingVocabTarget(lemma: lemma, isProperNoun: isProperNoun)
            destination = .vocab

        case .article(let articleId, _, let focusIndex, _, _):
            rootLibraryHighlightedLemma = nil
            rootLibraryHighlightBadge = nil
            openArticle(id: articleId, focusIndex: focusIndex)

        case .rootLibrary(let allomorphId, _, let mode, let filter, let sort, let search):
            rootLibraryFilter = filter
            rootLibrarySort = sort
            rootLibrarySearch = search
            selectedRootAllomorphId = allomorphId
            morphemeRoute = .rootDetail(allomorphId: allomorphId)
            rootLibraryMode = mode
            if destination != .rootLibrary {
                destination = .rootLibrary
            } else {
                refreshRootLibrary()
            }
            if case .cardBrowse(let idx) = mode {
                openRootCardBrowse(at: idx)
            }

        case .affixDetail(let affixId, _, _, let returnOrigin):
            openAffixDetail(affixId: affixId, returnOrigin: returnOrigin)
        }
        return entry
    }
}
