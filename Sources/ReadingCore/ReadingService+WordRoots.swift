import Foundation

// MARK: - Offline Word-Root Breakdown & Cognate Grouping (Phase 6-1, #128)

extension ReadingService {
    /// Returns the offline word-root breakdown for `lemma` (`decomposable` or `free_root`),
    /// or `nil` for `opaque_or_atomic`, missing words, or legacy databases without word-root tables.
    public func wordRootBreakdown(forLemma lemma: String) -> WordRootBreakdown? {
        referenceDictionary?.wordRootBreakdown(forLemma: lemma)
    }

    /// Batch-checks which lemmas are classified as `free_root` (本身即字根) with zero N+1 queries.
    public func freeRootLemmas(in lemmas: [String]) -> Set<String> {
        referenceDictionary?.freeRootLemmas(forLemmas: lemmas) ?? []
    }

    /// Returns offline affix metadata by `affixId`, or `nil` when missing or on legacy databases.
    public func affixInfo(forAffixId affixId: String) -> WordAffixInfo? {
        referenceDictionary?.affixInfo(forAffixId: affixId)
    }

    /// Builds the offline affix detail & representative words group for `affixId`:
    /// - Automatically merges all spelling variants sharing `affixId` (e.g. `-ic` / `-ical` / `-tic`).
    /// - Excludes `excludingLemma` and `.ignored` words.
    /// - Splits into `savedExamples` (familiarity sorted, max 6) and `dictionaryExamples` (wordFreq DESC, max 6).
    public func wordAffixDetail(
        forAffixId affixId: String,
        surface: String? = nil,
        excludingLemma: String? = nil
    ) throws -> WordAffixDetailGroup? {
        guard let refDict = referenceDictionary,
              refDict.supportsWordRoots,
              let affix = refDict.affixInfo(forAffixId: affixId) else {
            return nil
        }

        let excludedKey = excludingLemma?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rawExamples = refDict.affixExamples(forAffixId: affix.affixId)
            .filter { $0.lemma != excludedKey }

        let (saved, uncollected) = try partitionAndSortCognates(rawExamples)
        let resolvedSurface = surface.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            ?? affix.canonicalForm

        return WordAffixDetailGroup(
            affix: affix,
            displaySurface: resolvedSurface,
            savedExamples: Array(saved.prefix(WordAffixDetailGroup.maxSavedExamples)),
            dictionaryExamples: Array(uncollected.prefix(WordAffixDetailGroup.maxDictionaryExamples))
        )
    }

    /// Builds the same-spelling cognate group for `allomorphId`, cross-referenced with the user's vocab library:
    /// - Excludes `excludingLemma` (the currently viewed word) and any lemma marked `.ignored`.
    /// - Splits remaining cognates into `savedCognates` (active entries only, sorted Mastered -> Learning -> Unknown,
    ///   then wordFreq DESC, lemma ASC) and `dictionaryCognates` (uncollected & non-active words sorted wordFreq DESC, lemma ASC).
    /// - Includes all active allomorphs in the same etymological family (`familyAllomorphs`).
    public func wordRootCognateGroup(
        forAllomorphId allomorphId: String,
        excludingLemma: String? = nil
    ) throws -> WordRootCognateGroup? {
        guard let refDict = referenceDictionary,
              refDict.supportsWordRoots,
              let allomorph = refDict.rootAllomorph(forAllomorphId: allomorphId),
              let root = refDict.rootInfo(forRootId: allomorph.rootId) else {
            return nil
        }

        let excludedKey = excludingLemma?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rawCognates = refDict.cognates(forAllomorphId: allomorph.allomorphId)
            .filter { $0.lemma != excludedKey }

        let (saved, uncollected) = try partitionAndSortCognates(rawCognates)
        let familyAllomorphs = refDict.activeFamilyAllomorphs(forFamilyId: allomorph.familyId)

        return WordRootCognateGroup(
            root: root,
            allomorph: allomorph,
            savedCognates: saved,
            dictionaryCognates: uncollected,
            familyAllomorphs: familyAllomorphs
        )
    }

    private func partitionAndSortCognates(
        _ rawRecords: [WordRootCognateRecord]
    ) throws -> (saved: [SavedRootCognateItem], uncollected: [WordRootCognateRecord]) {
        let candidateLemmas = rawRecords.map(\.lemma)
        let userEntries = try userDB.fetchVocabEntries(forLemmas: candidateLemmas)

        // Index user entries by lemma, preferring general entries over proper-noun entries.
        var generalByLemma: [String: VocabEntry] = [:]
        var properByLemma: [String: VocabEntry] = [:]
        for entry in userEntries {
            let key = entry.lemma.lowercased()
            if entry.isProperNoun {
                properByLemma[key] = entry
            } else {
                generalByLemma[key] = entry
            }
        }

        var saved: [SavedRootCognateItem] = []
        var uncollected: [WordRootCognateRecord] = []

        for record in rawRecords {
            let key = record.lemma
            if let general = generalByLemma[key] {
                if general.entryKind == .ignored {
                    continue
                }
                if general.entryKind == .active {
                    saved.append(
                        SavedRootCognateItem(
                            lemma: key,
                            displayForm: general.displayForm,
                            isProperNoun: false,
                            zhBrief: record.zhBrief,
                            primaryPos: record.primaryPos,
                            entryKind: general.entryKind,
                            familiarity: general.familiarity,
                            wordFreq: record.wordFreq
                        )
                    )
                } else {
                    uncollected.append(record)
                }
            } else if let proper = properByLemma[key], proper.entryKind == .ignored {
                continue
            } else {
                uncollected.append(record)
            }
        }

        saved.sort { lhs, rhs in
            let lRank = Self.savedCognateSortRank(familiarity: lhs.familiarity)
            let rRank = Self.savedCognateSortRank(familiarity: rhs.familiarity)
            if lRank != rRank { return lRank < rRank }
            if lhs.wordFreq != rhs.wordFreq { return lhs.wordFreq > rhs.wordFreq }
            return lhs.lemma < rhs.lemma
        }

        return (saved, uncollected)
    }

    // MARK: - Root Library Queries & Browse Progress (Phase 6-2, ADR-0012, #135)

    /// Queries the standalone Root Library (same-spelling roots only, excluding affixes),
    /// cross-referencing user vocabulary counts and persisted browse progress.
    public func queryRootLibrary(
        filter: WordRootLibraryFilter = .all,
        search: String = "",
        sort: WordRootLibrarySort = .highFrequency,
        initialLetter: String? = nil
    ) throws -> WordRootLibrarySnapshot {
        guard let refDict = referenceDictionary, refDict.supportsWordRoots else {
            return WordRootLibrarySnapshot()
        }

        let catalog = refDict.rootLibraryCatalog()
        guard !catalog.isEmpty else { return WordRootLibrarySnapshot() }

        let userEntries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        var generalEntryByLemma: [String: VocabEntry] = [:]
        generalEntryByLemma.reserveCapacity(userEntries.count)
        for entry in userEntries where !entry.isProperNoun && entry.entryKind != .ignored {
            generalEntryByLemma[entry.lemma.lowercased()] = entry
        }

        let progressMap = try userDB.fetchAllRootBrowseProgress()
        let rootFSRSStates = try userDB.fetchAllMorphemeFSRSStates(kind: .root)
        var rootFamiliarityById: [String: Familiarity] = [:]
        rootFamiliarityById.reserveCapacity(rootFSRSStates.count)
        for state in rootFSRSStates {
            rootFamiliarityById[state.morphemeId] = state.familiarity
        }

        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedLetter: String? = {
            guard let raw = initialLetter?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
                  raw.count == 1 else {
                return nil
            }
            return raw
        }()

        var matchedItems: [WordRootLibraryItem] = []
        matchedItems.reserveCapacity(catalog.count)
        var availableLettersSet: Set<String> = []
        var unlockedCount = 0
        var inProgressCount = 0
        var notStartedCount = 0

        for entry in catalog {
            if !query.isEmpty, !Self.matchesRootSearch(entry: entry, query: query) {
                continue
            }

            let item = buildRootLibraryItem(
                catalogEntry: entry,
                generalEntryByLemma: generalEntryByLemma,
                progress: progressMap[entry.allomorph.allomorphId],
                morphemeFamiliarity: rootFamiliarityById[entry.allomorph.allomorphId]
            )

            switch item.progressStatus {
            case .quizUnlocked: unlockedCount += 1
            case .inProgress: inProgressCount += 1
            case .notStarted: notStartedCount += 1
            }

            let passesFilter: Bool = {
                switch filter {
                case .all: return true
                case .quizUnlocked: return item.progressStatus == .quizUnlocked
                case .inProgress: return item.progressStatus == .inProgress
                case .notStarted: return item.progressStatus == .notStarted
                }
            }()
            if passesFilter {
                let letter = item.initialLetter
                if letter != "#" {
                    availableLettersSet.insert(letter)
                }
                if let normalizedLetter, letter != normalizedLetter {
                    continue
                }
                matchedItems.append(item)
            }
        }

        switch sort {
        case .highFrequency:
            // Catalog is already pre-sorted by highFrequency; enforce deterministic order if needed.
            matchedItems.sort { lhs, rhs in
                WordRootLibraryPolicy.isHigherFrequencyOrder(
                    lhsCommon: lhs.commonWordCount,
                    lhsTotal: lhs.totalWordCount,
                    lhsMaxFreq: lhs.maxWordFreq,
                    lhsSurface: lhs.surfaceForm,
                    lhsId: lhs.allomorphId,
                    rhsCommon: rhs.commonWordCount,
                    rhsTotal: rhs.totalWordCount,
                    rhsMaxFreq: rhs.maxWordFreq,
                    rhsSurface: rhs.surfaceForm,
                    rhsId: rhs.allomorphId
                )
            }
        case .totalWordCount:
            matchedItems.sort { lhs, rhs in
                if lhs.totalWordCount != rhs.totalWordCount { return lhs.totalWordCount > rhs.totalWordCount }
                if lhs.commonWordCount != rhs.commonWordCount { return lhs.commonWordCount > rhs.commonWordCount }
                if lhs.surfaceForm != rhs.surfaceForm { return lhs.surfaceForm < rhs.surfaceForm }
                return lhs.allomorphId < rhs.allomorphId
            }
        case .alphabetical:
            matchedItems.sort { lhs, rhs in
                let cmp = lhs.surfaceForm.localizedCaseInsensitiveCompare(rhs.surfaceForm)
                if cmp != .orderedSame { return cmp == .orderedAscending }
                return lhs.allomorphId < rhs.allomorphId
            }
        }

        let counts = WordRootLibraryCounts(
            all: unlockedCount + inProgressCount + notStartedCount,
            quizUnlocked: unlockedCount,
            inProgress: inProgressCount,
            notStarted: notStartedCount
        )
        return WordRootLibrarySnapshot(
            items: matchedItems,
            counts: counts,
            totalCatalogCount: catalog.count,
            availableInitialLetters: availableLettersSet.sorted()
        )
    }

    /// Loads full Root Home & Card Browser detail for a single same-spelling root allomorph.
    public func rootLibraryDetail(forAllomorphId allomorphId: String) throws -> WordRootDetailSnapshot? {
        guard let refDict = referenceDictionary,
              refDict.supportsWordRoots,
              let catalogEntry = refDict.rootCatalogEntry(forAllomorphId: allomorphId) else {
            return nil
        }

        let lemmas = catalogEntry.words.map(\.lemma)
        let userEntries = try userDB.fetchVocabEntries(forLemmas: lemmas)
        var generalEntryByLemma: [String: VocabEntry] = [:]
        generalEntryByLemma.reserveCapacity(userEntries.count)
        for entry in userEntries where !entry.isProperNoun && entry.entryKind != .ignored {
            generalEntryByLemma[entry.lemma.lowercased()] = entry
        }

        let progress = try userDB.fetchRootBrowseProgress(allomorphId: catalogEntry.allomorph.allomorphId)
        let morphemeFSRSState = try userDB.fetchMorphemeFSRSState(
            kind: .root,
            morphemeId: catalogEntry.allomorph.allomorphId
        )
        let summary = buildRootLibraryItem(
            catalogEntry: catalogEntry,
            generalEntryByLemma: generalEntryByLemma,
            progress: progress,
            morphemeFamiliarity: morphemeFSRSState?.familiarity
        )
        let familyAllomorphs = refDict.activeFamilyAllomorphs(forFamilyId: catalogEntry.allomorph.familyId)

        var wordItems: [WordRootLibraryWordItem] = []
        wordItems.reserveCapacity(catalogEntry.words.count)
        for (idx, record) in catalogEntry.words.enumerated() {
            let rank = idx + 1
            wordItems.append(
                WordRootLibraryWordItem(
                    rank: rank,
                    lemma: record.lemma,
                    primaryPos: record.primaryPos,
                    zhBrief: record.zhBrief,
                    wordFreq: record.wordFreq,
                    classification: record.classification,
                    isCommon: rank <= catalogEntry.commonWordCount,
                    breakdown: refDict.wordRootBreakdown(forLemma: record.lemma),
                    vocabEntry: generalEntryByLemma[record.lemma]
                )
            )
        }

        return WordRootDetailSnapshot(
            summary: summary,
            root: catalogEntry.root,
            allomorph: catalogEntry.allomorph,
            familyAllomorphs: familyAllomorphs,
            words: wordItems,
            morphemeFSRSState: morphemeFSRSState
        )
    }

    /// Lightweight cached lookup for a root allomorph's display surface form (e.g. "ject").
    public func rootAllomorphSurfaceForm(forAllomorphId allomorphId: String) -> String? {
        referenceDictionary?.rootCatalogEntry(forAllomorphId: allomorphId)?.allomorph.surfaceForm
            ?? referenceDictionary?.rootAllomorph(forAllomorphId: allomorphId)?.surfaceForm
    }

    /// Reads persisted browse progress for `allomorphId`, if any.
    public func rootBrowseProgress(forAllomorphId allomorphId: String) throws -> WordRootBrowseProgress? {
        try userDB.fetchRootBrowseProgress(allomorphId: allomorphId)
    }

    /// Persists browse progress when viewing card `viewedIndex` (0-based) of `allomorphId`.
    /// Monotonically advances `viewedCount` and automatically unlocks the root quiz once all
    /// dynamic common words (`commonWordCount`) have been viewed.
    @discardableResult
    public func recordRootBrowseProgress(
        allomorphId: String,
        viewedIndex: Int,
        now: Date = Date()
    ) throws -> WordRootBrowseProgress? {
        guard let refDict = referenceDictionary,
              refDict.supportsWordRoots,
              let catalogEntry = refDict.rootCatalogEntry(forAllomorphId: allomorphId),
              catalogEntry.totalWordCount > 0 else {
            return nil
        }

        let clampedIndex = min(max(0, viewedIndex), catalogEntry.totalWordCount - 1)
        let existing = try userDB.fetchRootBrowseProgress(allomorphId: catalogEntry.allomorph.allomorphId)
        let previousViewed = existing?.viewedCount ?? 0
        let newViewedCount = min(catalogEntry.totalWordCount, max(previousViewed, clampedIndex + 1))
        let unlockedNow = (existing?.isQuizUnlocked ?? false)
            || (catalogEntry.commonWordCount > 0 && newViewedCount >= catalogEntry.commonWordCount)
        let unlockedAt: Date? = {
            if let prior = existing?.unlockedAt { return prior }
            return unlockedNow ? now : nil
        }()

        let updated = WordRootBrowseProgress(
            id: existing?.id ?? catalogEntry.allomorph.allomorphId,
            allomorphId: catalogEntry.allomorph.allomorphId,
            rootId: catalogEntry.root.rootId,
            viewedCount: newViewedCount,
            lastViewedIndex: clampedIndex,
            commonWordCount: catalogEntry.commonWordCount,
            isQuizUnlocked: unlockedNow,
            unlockedAt: unlockedAt,
            createdAt: existing?.createdAt ?? now,
            updatedAt: now
        )
        return try userDB.upsertRootBrowseProgress(updated)
    }

    private func buildRootLibraryItem(
        catalogEntry: WordRootCatalogEntry,
        generalEntryByLemma: [String: VocabEntry],
        progress: WordRootBrowseProgress?,
        morphemeFamiliarity: Familiarity? = nil
    ) -> WordRootLibraryItem {
        var savedCount = 0
        var unknownCount = 0
        var learningCount = 0
        var masteredCount = 0

        for word in catalogEntry.words {
            if let entry = generalEntryByLemma[word.lemma], entry.entryKind == .active {
                savedCount += 1
                switch entry.familiarity ?? .unknown {
                case .unknown: unknownCount += 1
                case .learning: learningCount += 1
                case .mastered: masteredCount += 1
                }
            }
        }

        let viewedCount = min(progress?.viewedCount ?? 0, catalogEntry.totalWordCount)
        let isUnlocked = (progress?.isQuizUnlocked ?? false)
            || (catalogEntry.commonWordCount > 0 && viewedCount >= catalogEntry.commonWordCount)

        return WordRootLibraryItem(
            allomorphId: catalogEntry.allomorph.allomorphId,
            rootId: catalogEntry.root.rootId,
            familyId: catalogEntry.allomorph.familyId,
            surfaceForm: catalogEntry.allomorph.surfaceForm,
            origin: catalogEntry.root.origin,
            originDisplayZh: catalogEntry.root.originDisplayZh,
            originChipDisplayZh: catalogEntry.root.originChipDisplayZh,
            coreMeaningZh: catalogEntry.root.coreMeaningZh,
            explanationZh: catalogEntry.root.explanationZh,
            etymologyNote: catalogEntry.root.etymologyNote,
            totalWordCount: catalogEntry.totalWordCount,
            commonWordCount: catalogEntry.commonWordCount,
            savedWordCount: savedCount,
            unknownWordCount: unknownCount,
            learningWordCount: learningCount,
            masteredWordCount: masteredCount,
            viewedCount: viewedCount,
            lastViewedIndex: progress?.lastViewedIndex ?? 0,
            isQuizUnlocked: isUnlocked,
            maxWordFreq: catalogEntry.maxWordFreq,
            morphemeFamiliarity: morphemeFamiliarity
        )
    }

    private static func matchesRootSearch(entry: WordRootCatalogEntry, query: String) -> Bool {
        if entry.allomorph.surfaceForm.lowercased().contains(query) { return true }
        if entry.root.coreMeaningZh.lowercased().contains(query) { return true }
        if entry.root.meaningEn.lowercased().contains(query) { return true }
        if entry.root.allMeaningsZh.contains(where: { $0.lowercased().contains(query) }) { return true }
        if entry.words.contains(where: { $0.lemma.contains(query) || $0.zhBrief.lowercased().contains(query) }) {
            return true
        }
        return false
    }

    private static func savedCognateSortRank(familiarity: Familiarity?) -> Int {
        switch familiarity ?? .unknown {
        case .mastered: return 0
        case .learning: return 1
        case .unknown: return 2
        }
    }
}
