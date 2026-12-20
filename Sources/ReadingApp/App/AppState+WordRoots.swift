import Foundation
import ReadingCore

// MARK: - Word-Root Coaxial Drawer State (Phase 6-1, #127 / #129 / #130)

public enum WordRootDrawerSlot: Hashable, Sendable {
    case readerLookup
    case vocabDetail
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

    public init(
        lemma: String = "",
        breakdown: WordRootBreakdown? = nil,
        cognateGroup: WordRootCognateGroup? = nil,
        isExpanded: Bool = false,
        selectedRootId: String? = nil,
        selectedAllomorphId: String? = nil,
        showAllDictCognates: Bool = false
    ) {
        self.lemma = lemma
        self.breakdown = breakdown
        self.cognateGroup = cognateGroup
        self.isExpanded = isExpanded
        self.selectedRootId = selectedRootId
        self.selectedAllomorphId = selectedAllomorphId
        self.showAllDictCognates = showAllDictCognates
    }

    public var isVisible: Bool {
        breakdown != nil
    }

    public var canExpand: Bool {
        guard let group = cognateGroup else { return false }
        return group.hasAnyCognates || group.hasOtherActiveAllomorphs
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
        isProperNoun: Bool = false
    ) {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !isProperNoun,
              !normalized.isEmpty,
              let breakdown = service.wordRootBreakdown(forLemma: normalized) else {
            setWordRootDrawer(WordRootDrawerState(), for: slot)
            return
        }

        let group = try? service.wordRootCognateGroup(
            forAllomorphId: breakdown.primaryAllomorphId,
            excludingLemma: breakdown.lemma
        )
        setWordRootDrawer(
            WordRootDrawerState(
                lemma: breakdown.lemma,
                breakdown: breakdown,
                cognateGroup: group,
                isExpanded: false,
                selectedRootId: breakdown.primaryRoot.rootId,
                selectedAllomorphId: breakdown.primaryAllomorphId,
                showAllDictCognates: false
            ),
            for: slot
        )
    }

    /// Resets the drawer slot back to empty/collapsed (e.g. when closing lookup card or clearing selection).
    public func resetWordRootDrawer(in slot: WordRootDrawerSlot) {
        setWordRootDrawer(WordRootDrawerState(), for: slot)
    }

    /// Refreshes the cognate grouping for the currently loaded lemma & selected allomorph
    /// without disturbing expansion state.
    public func refreshWordRootDrawer(in slot: WordRootDrawerSlot) {
        var state = wordRootDrawer(for: slot)
        guard let breakdown = state.breakdown,
              let allomorphId = state.selectedAllomorphId ?? breakdown.primaryAllomorphId as String? else {
            return
        }
        state.cognateGroup = try? service.wordRootCognateGroup(
            forAllomorphId: allomorphId,
            excludingLemma: breakdown.lemma
        )
        if state.isExpanded && !state.canExpand {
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
        } else if state.canExpand {
            state.isExpanded = true
        }
        setWordRootDrawer(state, for: slot)
    }

    /// Switches to another root within a multi-root compound word (e.g. `autobiography`: `auto` / `bio` / `graph`).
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
            showToast("已將「\(saved.displayForm)」加入單字庫")
            return saved
        } catch {
            showToast("加入單字庫失敗")
            return nil
        }
    }
}
