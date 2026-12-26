import Foundation
import ReadingCore

// MARK: - Word-Root & Affix Coaxial Drawer State (Phase 6-1 & 6-1.5, #127–#133)

public enum WordRootDrawerSlot: Hashable, Sendable {
    case readerLookup
    case vocabDetail
}

public enum WordRootDrawerSelectionMode: Equatable, Sendable {
    case root
    case affix(affixId: String, surface: String)
}

public struct WordRootDrawerState: Equatable, Sendable {
    public static let defaultVisibleDictLimit = 3

    public var lemma: String
    public var breakdown: WordRootBreakdown?
    public var cognateGroup: WordRootCognateGroup?
    public var isExpanded: Bool
    public var selectedRootId: String?
    public var selectedAllomorphId: String?
    public var showAllDictCognates: Bool
    public var selectionMode: WordRootDrawerSelectionMode
    public var affixDetail: WordAffixDetailGroup?
    public var clickableAffixIds: Set<String>

    public init(
        lemma: String = "",
        breakdown: WordRootBreakdown? = nil,
        cognateGroup: WordRootCognateGroup? = nil,
        isExpanded: Bool = false,
        selectedRootId: String? = nil,
        selectedAllomorphId: String? = nil,
        showAllDictCognates: Bool = false,
        selectionMode: WordRootDrawerSelectionMode = .root,
        affixDetail: WordAffixDetailGroup? = nil,
        clickableAffixIds: Set<String> = []
    ) {
        self.lemma = lemma
        self.breakdown = breakdown
        self.cognateGroup = cognateGroup
        self.isExpanded = isExpanded
        self.selectedRootId = selectedRootId
        self.selectedAllomorphId = selectedAllomorphId
        self.showAllDictCognates = showAllDictCognates
        self.selectionMode = selectionMode
        self.affixDetail = affixDetail
        self.clickableAffixIds = clickableAffixIds
    }

    public var isVisible: Bool {
        breakdown != nil
    }

    public var isShowingAffixDetail: Bool {
        if case .affix = selectionMode, affixDetail != nil {
            return true
        }
        return false
    }

    public var selectedAffixId: String? {
        if case .affix(let affixId, _) = selectionMode {
            return affixId
        }
        return nil
    }

    public var selectedAffixSurface: String? {
        if case .affix(_, let surface) = selectionMode {
            return surface
        }
        return nil
    }

    public var canExpand: Bool {
        guard let group = cognateGroup else { return false }
        return group.hasAnyCognates || group.hasOtherActiveAllomorphs
    }

    public var isExpandedContentAvailable: Bool {
        switch selectionMode {
        case .root:
            return canExpand
        case .affix:
            return affixDetail != nil
        }
    }

    public func isAffixSegmentClickable(_ segment: WordMorphemeSegment) -> Bool {
        segment.kind != .root && clickableAffixIds.contains(segment.morphemeId)
    }

    public func isAffixSegmentSelected(_ segment: WordMorphemeSegment) -> Bool {
        guard isExpanded, segment.kind != .root else { return false }
        if case .affix(let affixId, let surface) = selectionMode, affixDetail != nil {
            return affixId == segment.morphemeId && surface == segment.surface
        }
        return false
    }

    public var showsSavedSection: Bool {
        !(cognateGroup?.savedCognates.isEmpty ?? true)
    }

    public var showsDictionarySection: Bool {
        !(cognateGroup?.dictionaryCognates.isEmpty ?? true)
    }

    public var showsVariantsRow: Bool {
        cognateGroup?.hasOtherActiveAllomorphs ?? false
    }

    public var totalCognateCount: Int {
        cognateGroup?.totalCognateCount ?? 0
    }

    /// Collapsed right-side action label: avoids showing "(0)" when only sibling cognate variants exist (#127).
    public var collapsedActionLabel: String? {
        guard canExpand else { return nil }
        if totalCognateCount > 0 {
            return "展開同字根詞 (\(totalCognateCount))"
        }
        let otherVariants = max(0, (cognateGroup?.familyAllomorphs.count ?? 1) - 1)
        return otherVariants > 0 ? "查看同源變體 (\(otherVariants))" : nil
    }

    public var visibleDictionaryCognates: [WordRootCognateRecord] {
        guard let all = cognateGroup?.dictionaryCognates else { return [] }
        if showAllDictCognates || all.count <= Self.defaultVisibleDictLimit {
            return all
        }
        return Array(all.prefix(Self.defaultVisibleDictLimit))
    }

    public var remainingDictionaryCognateCount: Int {
        guard let all = cognateGroup?.dictionaryCognates, !showAllDictCognates else { return 0 }
        return max(0, all.count - Self.defaultVisibleDictLimit)
    }
}

extension AppState {
    public func wordRootDrawer(for slot: WordRootDrawerSlot) -> WordRootDrawerState {
        switch slot {
        case .readerLookup: return readerWordRootDrawer
        case .vocabDetail: return vocabWordRootDrawer
        }
    }

    private func setWordRootDrawer(_ state: WordRootDrawerState, for slot: WordRootDrawerSlot) {
        switch slot {
        case .readerLookup: readerWordRootDrawer = state
        case .vocabDetail: vocabWordRootDrawer = state
        }
    }

    /// Loads offline word-root breakdown and initial same-spelling cognates for `lemma`,
    /// resetting expansion and variant state back to defaults.
    public func loadWordRootDrawer(
        forLemma lemma: String,
        in slot: WordRootDrawerSlot,
        isProperNoun: Bool = false,
        ownerToken: UUID? = nil
    ) {
        wordRootDrawerOwnerTokens[slot] = ownerToken
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !isProperNoun,
              !normalized.isEmpty,
              !normalized.contains(where: \.isWhitespace),
              let breakdown = service.wordRootBreakdown(forLemma: normalized) else {
            setWordRootDrawer(WordRootDrawerState(), for: slot)
            return
        }

        let group = try? service.wordRootCognateGroup(
            forAllomorphId: breakdown.primaryAllomorphId,
            excludingLemma: breakdown.lemma
        )
        var clickableAffixes: Set<String> = []
        for segment in breakdown.segments where segment.kind != .root {
            if !segment.morphemeId.isEmpty, service.affixInfo(forAffixId: segment.morphemeId) != nil {
                clickableAffixes.insert(segment.morphemeId)
            }
        }
        setWordRootDrawer(
            WordRootDrawerState(
                lemma: breakdown.lemma,
                breakdown: breakdown,
                cognateGroup: group,
                isExpanded: false,
                selectedRootId: breakdown.primaryRoot.rootId,
                selectedAllomorphId: breakdown.primaryAllomorphId,
                showAllDictCognates: false,
                selectionMode: .root,
                affixDetail: nil,
                clickableAffixIds: clickableAffixes
            ),
            for: slot
        )
    }

    /// Resets the drawer slot back to empty/collapsed. When `ownerToken` is provided,
    /// ignores stale resets from a disappearing view after a newer view took ownership (#185).
    public func resetWordRootDrawer(in slot: WordRootDrawerSlot, ownerToken: UUID? = nil) {
        if let ownerToken, wordRootDrawerOwnerTokens[slot] != ownerToken {
            return
        }
        wordRootDrawerOwnerTokens.removeValue(forKey: slot)
        setWordRootDrawer(WordRootDrawerState(), for: slot)
    }

    /// Refreshes the cognate grouping (and active affix detail when in affix mode) for the currently loaded lemma
    /// without disturbing expansion state.
    public func refreshWordRootDrawer(in slot: WordRootDrawerSlot) {
        var state = wordRootDrawer(for: slot)
        guard let breakdown = state.breakdown else {
            return
        }
        let allomorphId = state.selectedAllomorphId ?? breakdown.primaryAllomorphId
        state.cognateGroup = try? service.wordRootCognateGroup(
            forAllomorphId: allomorphId,
            excludingLemma: breakdown.lemma
        )
        if case .affix(let affixId, let surface) = state.selectionMode {
            state.affixDetail = try? service.wordAffixDetail(
                forAffixId: affixId,
                surface: surface,
                excludingLemma: breakdown.lemma
            )
            if state.affixDetail == nil {
                state.selectionMode = .root
            }
        }
        if state.isExpanded && !state.isExpandedContentAvailable {
            state.isExpanded = false
        }
        setWordRootDrawer(state, for: slot)
    }

    /// Refreshes all currently visible word-root drawer slots (reader lookup and/or vocab detail).
    public func refreshVisibleWordRootDrawers() {
        if readerWordRootDrawer.isVisible {
            refreshWordRootDrawer(in: .readerLookup)
        }
        if vocabWordRootDrawer.isVisible {
            refreshWordRootDrawer(in: .vocabDetail)
        }
    }

    public func toggleWordRootDrawerExpanded(in slot: WordRootDrawerSlot) {
        var state = wordRootDrawer(for: slot)
        guard state.isVisible else { return }
        if state.isExpanded {
            state.isExpanded = false
            state.selectionMode = .root
            state.affixDetail = nil
        } else {
            state.selectionMode = .root
            state.affixDetail = nil
            if state.canExpand {
                state.isExpanded = true
            }
        }
        setWordRootDrawer(state, for: slot)
    }

    /// Expands the drawer directly into an affix detail view (from collapsed) or switches in place (when already expanded).
    public func selectWordAffix(affixId: String, surface: String, in slot: WordRootDrawerSlot) {
        var state = wordRootDrawer(for: slot)
        guard let breakdown = state.breakdown else { return }
        guard let detail = try? service.wordAffixDetail(
            forAffixId: affixId,
            surface: surface,
            excludingLemma: breakdown.lemma
        ) else {
            return
        }
        state.selectionMode = .affix(affixId: affixId, surface: surface)
        state.affixDetail = detail
        state.isExpanded = true
        setWordRootDrawer(state, for: slot)
    }

    /// Switches to a root in the breakdown (works both for multi-root compounds and switching back from affix mode).
    public func selectWordRoot(rootId: String, allomorphId: String, in slot: WordRootDrawerSlot) {
        var state = wordRootDrawer(for: slot)
        guard let breakdown = state.breakdown else { return }
        guard breakdown.roots.contains(where: { $0.root.rootId == rootId && $0.allomorphId == allomorphId }) else {
            return
        }
        let group = try? service.wordRootCognateGroup(
            forAllomorphId: allomorphId,
            excludingLemma: breakdown.lemma
        )
        state.selectionMode = .root
        state.affixDetail = nil
        state.selectedRootId = rootId
        state.selectedAllomorphId = allomorphId
        state.cognateGroup = group
        state.showAllDictCognates = false
        state.isExpanded = state.canExpand
        setWordRootDrawer(state, for: slot)
    }

    /// Switches the active spelling variant in place within the cognate variants row (e.g. `ject` -> `jac` -> `jet`).
    public func selectWordRootAllomorph(_ allomorphId: String, in slot: WordRootDrawerSlot) {
        var state = wordRootDrawer(for: slot)
        guard let breakdown = state.breakdown else { return }
        guard let group = try? service.wordRootCognateGroup(
            forAllomorphId: allomorphId,
            excludingLemma: breakdown.lemma
        ) else {
            return
        }
        state.selectionMode = .root
        state.affixDetail = nil
        state.selectedRootId = group.root.rootId
        state.selectedAllomorphId = group.allomorph.allomorphId
        state.cognateGroup = group
        state.showAllDictCognates = false
        if !state.canExpand {
            state.isExpanded = false
        }
        setWordRootDrawer(state, for: slot)
    }

    public func expandAllDictionaryCognates(in slot: WordRootDrawerSlot) {
        var state = wordRootDrawer(for: slot)
        state.showAllDictCognates = true
        setWordRootDrawer(state, for: slot)
    }

    /// One-click `+` collection of a high-frequency dictionary cognate into the user's vocab library,
    /// immediately refreshing the drawer's saved/dictionary cognate split.
    @discardableResult
    public func collectWordRootCognate(
        lemma: String,
        in slot: WordRootDrawerSlot,
        now: Date = Date()
    ) -> VocabEntry? {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return nil }
        do {
            let saved = try service.collectActiveWord(
                lemma: normalized,
                displayForm: normalized,
                origin: .manual,
                now: now
            )
            reloadVocabState(now: now)
            refreshVisibleWordRootDrawers()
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
}
