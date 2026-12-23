import Foundation

// MARK: - Morpheme Library Queries, Independent FSRS & Global Search (Phase 6-3, ADR-0013, #144)

extension ReadingService {
    // MARK: - Independent Morpheme FSRS (Cold-start empty, isolated from vocab_entries)

    /// Returns all persisted independent morpheme FSRS states (optionally filtered by `kind`).
    /// Cold-start databases return `[]` until the user marks familiarity or takes a morpheme quiz.
    public func allMorphemeFSRSStates(kind: MorphemeKind? = nil) throws -> [MorphemeFSRSState] {
        try userDB.fetchAllMorphemeFSRSStates(kind: kind)
    }

    /// Reads the independent FSRS state for a single morpheme, if tracked.
    public func morphemeFSRSState(kind: MorphemeKind, morphemeId: String) throws -> MorphemeFSRSState? {
        try userDB.fetchMorphemeFSRSState(kind: kind, morphemeId: morphemeId)
    }

    /// Manually sets 3-tier familiarity (`不會` / `不熟` / `已掌握`) for a root, prefix, or suffix.
    /// Persists ONLY to `morpheme_fsrs_states` via `FSRSEngine.calibrateManualFamiliarity`
    /// and NEVER mutates `vocab_entries` or affects the daily vocabulary due badge.
    @discardableResult
    public func setMorphemeFamiliarity(
        kind: MorphemeKind,
        morphemeId: String,
        familiarity: Familiarity,
        now: Date = Date()
    ) throws -> MorphemeFSRSState {
        let trimmedId = morphemeId.trimmingCharacters(in: .whitespacesAndNewlines)
        let existing = try userDB.fetchMorphemeFSRSState(kind: kind, morphemeId: trimmedId)
        let calibrated = FSRSEngine.calibrateManualFamiliarity(
            familiarity,
            current: existing?.fsrsCardState,
            now: now
        )
        let updated = MorphemeFSRSState(
            id: existing?.id ?? "\(kind.rawValue):\(trimmedId)",
            kind: kind,
            morphemeId: trimmedId,
            familiarity: familiarity,
            fsrsStability: calibrated.stability,
            fsrsDifficulty: calibrated.difficulty,
            fsrsDueAt: calibrated.dueAt,
            fsrsReps: calibrated.reps,
            fsrsLapses: calibrated.lapses,
            fsrsLastReviewAt: calibrated.lastReviewAt ?? now,
            createdAt: existing?.createdAt ?? now,
            updatedAt: now
        )
        return try userDB.upsertMorphemeFSRSState(updated)
    }

    /// Records a visit to a root or affix detail page to power the Hub "繼續學習" shelf.
    public func recordMorphemeVisit(
        kind: MorphemeKind,
        morphemeId: String,
        now: Date = Date()
    ) throws {
        try userDB.recordMorphemeRecentVisit(kind: kind, morphemeId: morphemeId, now: now)
    }

    // MARK: - Morpheme Hub Overview (Scheme B)

    /// Computes pillar statistics, independent morpheme due counts, and up to 4 "繼續學習" items.
    public func morphemeHubSnapshot(now: Date = Date()) throws -> MorphemeHubSnapshot {
        guard let refDict = referenceDictionary, refDict.supportsWordRoots else {
            return MorphemeHubSnapshot()
        }

        let rootCatalog = refDict.rootLibraryCatalog()
        let prefixCatalog = refDict.affixLibraryCatalog(kind: .prefix)
        let suffixCatalog = refDict.affixLibraryCatalog(kind: .suffix)

        let fsrsList = try userDB.fetchAllMorphemeFSRSStates()
        var fsrsByKey: [String: MorphemeFSRSState] = [:]
        fsrsByKey.reserveCapacity(fsrsList.count)
        for state in fsrsList {
            fsrsByKey[state.identifier.storageKey] = state
        }

        let rootProgressMap = try userDB.fetchAllRootBrowseProgress()
        let recentVisits = try userDB.fetchRecentMorphemeVisits(limit: 16)

        // 1. Root pillar summary
        var rootMastered = 0
        var rootLearning = 0
        var rootUnknown = 0
        var rootDue = 0
        var rootUnlocked = 0
        var rootInProgress = 0
        for entry in rootCatalog {
            let alloId = entry.allomorph.allomorphId
            if let state = fsrsByKey[MorphemeIdentifier(kind: .root, morphemeId: alloId).storageKey] {
                switch state.familiarity {
                case .mastered: rootMastered += 1
                case .learning: rootLearning += 1
                case .unknown: rootUnknown += 1
                }
                if state.isDue(at: now) { rootDue += 1 }
            }
            if let progress = rootProgressMap[alloId] {
                let viewed = min(progress.viewedCount, entry.totalWordCount)
                let unlocked = progress.isQuizUnlocked || (entry.commonWordCount > 0 && viewed >= entry.commonWordCount)
                if unlocked {
                    rootUnlocked += 1
                } else if viewed > 0 {
                    rootInProgress += 1
                }
            }
        }
        let rootPillar = MorphemePillarSummary(
            kind: .root,
            totalCount: rootCatalog.count,
            masteredCount: rootMastered,
            learningCount: rootLearning,
            unknownCount: rootUnknown,
            dueCount: rootDue,
            rootUnlockedCount: rootUnlocked,
            rootInProgressCount: rootInProgress
        )

        // 2. Prefix & Suffix pillar summaries
        let prefixPillar = buildAffixPillarSummary(
            kind: .prefix,
            catalog: prefixCatalog,
            fsrsByKey: fsrsByKey,
            now: now
        )
        let suffixPillar = buildAffixPillarSummary(
            kind: .suffix,
            catalog: suffixCatalog,
            fsrsByKey: fsrsByKey,
            now: now
        )

        // 3. "繼續學習" (up to 4 most recently visited / active morphemes across all three kinds)
        let continueItems = buildContinueItems(
            refDict: refDict,
            recentVisits: recentVisits,
            rootProgressMap: rootProgressMap,
            fsrsByKey: fsrsByKey
        )

        return MorphemeHubSnapshot(
            rootPillar: rootPillar,
            prefixPillar: prefixPillar,
            suffixPillar: suffixPillar,
            continueItems: continueItems
        )
    }

    private func buildAffixPillarSummary(
        kind: WordAffixKind,
        catalog: [WordAffixCatalogEntry],
        fsrsByKey: [String: MorphemeFSRSState],
        now: Date
    ) -> MorphemePillarSummary {
        let mKind = MorphemeKind(affixKind: kind)
        var mastered = 0
        var learning = 0
        var unknown = 0
        var due = 0
        for entry in catalog {
            let key = MorphemeIdentifier(kind: mKind, morphemeId: entry.affix.affixId).storageKey
            if let state = fsrsByKey[key] {
                switch state.familiarity {
                case .mastered: mastered += 1
                case .learning: learning += 1
                case .unknown: unknown += 1
                }
                if state.isDue(at: now) { due += 1 }
            }
        }
        return MorphemePillarSummary(
            kind: mKind,
            totalCount: catalog.count,
            masteredCount: mastered,
            learningCount: learning,
            unknownCount: unknown,
            dueCount: due
        )
    }

    private func buildContinueItems(
        refDict: ReferenceDictionary,
        recentVisits: [MorphemeRecentVisit],
        rootProgressMap: [String: WordRootBrowseProgress],
        fsrsByKey: [String: MorphemeFSRSState]
    ) -> [MorphemeContinueItem] {
        struct ActivityCandidate {
            let kind: MorphemeKind
            let morphemeId: String
            let timestamp: Date
        }

        var latestByKey: [String: ActivityCandidate] = [:]
        func merge(kind: MorphemeKind, id: String, at date: Date) {
            let key = MorphemeIdentifier(kind: kind, morphemeId: id).storageKey
            if let existing = latestByKey[key], existing.timestamp >= date { return }
            latestByKey[key] = ActivityCandidate(kind: kind, morphemeId: id, timestamp: date)
        }

        for visit in recentVisits {
            merge(kind: visit.kind, id: visit.morphemeId, at: visit.visitedAt)
        }
        for (_, progress) in rootProgressMap where progress.viewedCount > 0 || progress.isQuizUnlocked {
            merge(kind: .root, id: progress.allomorphId, at: progress.updatedAt)
        }
        for (_, state) in fsrsByKey {
            merge(kind: state.kind, id: state.morphemeId, at: state.updatedAt)
        }

        let sortedCandidates = latestByKey.values.sorted { lhs, rhs in
            if lhs.timestamp != rhs.timestamp { return lhs.timestamp > rhs.timestamp }
            return lhs.morphemeId < rhs.morphemeId
        }

        var items: [MorphemeContinueItem] = []
        items.reserveCapacity(4)

        for candidate in sortedCandidates {
            if items.count >= 4 { break }
            let key = "\(candidate.kind.rawValue):\(candidate.morphemeId)"
            let fsrs = fsrsByKey[key]

            switch candidate.kind {
            case .root:
                guard let entry = refDict.rootCatalogEntry(forAllomorphId: candidate.morphemeId) else { continue }
                let progress = rootProgressMap[entry.allomorph.allomorphId]
                let viewed = min(progress?.viewedCount ?? 0, entry.totalWordCount)
                let unlocked = (progress?.isQuizUnlocked ?? false)
                    || (entry.commonWordCount > 0 && viewed >= entry.commonWordCount)

                let subtitle: String
                let tone: MorphemeStatusTone
                if unlocked {
                    subtitle = "已解鎖字根測驗"
                    tone = .mastered
                } else if viewed > 0 {
                    subtitle = "已看 \(min(viewed, entry.commonWordCount)) / \(entry.commonWordCount) 常用字"
                    tone = .learning
                } else if let fsrs {
                    subtitle = fsrs.familiarity.displayTitle
                    tone = Self.tone(for: fsrs.familiarity)
                } else {
                    subtitle = "\(entry.totalWordCount) 個衍生詞"
                    tone = .neutral
                }

                items.append(
                    MorphemeContinueItem(
                        kind: .root,
                        morphemeId: entry.allomorph.allomorphId,
                        displayTitle: entry.allomorph.surfaceForm,
                        coreMeaningZh: entry.root.coreMeaningZh,
                        statusSubtitle: subtitle,
                        statusTone: tone,
                        lastActivityAt: candidate.timestamp
                    )
                )

            case .prefix, .suffix:
                guard let entry = refDict.affixCatalogEntry(forAffixId: candidate.morphemeId) else { continue }
                let otherVariants = entry.affix.surfaceForms.filter { $0 != entry.displayForm }
                let variantSuffix = otherVariants.isEmpty
                    ? "\(entry.totalWordCount) 個代表字"
                    : otherVariants.prefix(3).joined(separator: " / ")
                let subtitle: String
                let tone: MorphemeStatusTone
                if let fsrs {
                    subtitle = "\(fsrs.familiarity.displayTitle) · \(variantSuffix)"
                    tone = Self.tone(for: fsrs.familiarity)
                } else {
                    subtitle = variantSuffix
                    tone = .neutral
                }

                items.append(
                    MorphemeContinueItem(
                        kind: candidate.kind,
                        morphemeId: entry.affix.affixId,
                        displayTitle: entry.displayForm,
                        coreMeaningZh: entry.affix.coreMeaningZh,
                        statusSubtitle: subtitle,
                        statusTone: tone,
                        lastActivityAt: candidate.timestamp
                    )
                )
            }
        }

        return items
    }

    // MARK: - Active Affix Atlas Queries (Prefix Semantic / Suffix POS Grouping)

    /// Queries active prefixes (grouped by semantic `categoriesZh`) or active suffixes
    /// (grouped by POS `categoriesZh`), ordered by high-frequency derivative count.
    public func queryAffixAtlas(
        kind: WordAffixKind,
        search: String = "",
        now: Date = Date()
    ) throws -> MorphemeAffixAtlasSnapshot {
        guard let refDict = referenceDictionary, refDict.supportsWordRoots else {
            return MorphemeAffixAtlasSnapshot(kind: kind)
        }

        let catalog = refDict.affixLibraryCatalog(kind: kind)
        guard !catalog.isEmpty else {
            return MorphemeAffixAtlasSnapshot(kind: kind)
        }

        let mKind = MorphemeKind(affixKind: kind)
        let fsrsList = try userDB.fetchAllMorphemeFSRSStates(kind: mKind)
        var fsrsById: [String: MorphemeFSRSState] = [:]
        fsrsById.reserveCapacity(fsrsList.count)
        for state in fsrsList {
            fsrsById[state.morphemeId] = state
        }

        let userEntries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        var activeLemmas: Set<String> = []
        activeLemmas.reserveCapacity(userEntries.count)
        for entry in userEntries where !entry.isProperNoun && entry.entryKind == .active {
            activeLemmas.insert(entry.lemma.lowercased())
        }

        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        var allItems: [MorphemeAffixLibraryItem] = []
        allItems.reserveCapacity(catalog.count)
        var masteredTotal = 0
        var learningTotal = 0
        var unknownTotal = 0
        var dueTotal = 0

        for entry in catalog {
            let state = fsrsById[entry.affix.affixId]
            if let state {
                switch state.familiarity {
                case .mastered: masteredTotal += 1
                case .learning: learningTotal += 1
                case .unknown: unknownTotal += 1
                }
                if state.isDue(at: now) { dueTotal += 1 }
            }

            if !query.isEmpty, !Self.matchesAffixSearch(entry: entry, query: query) {
                continue
            }

            let savedCount = entry.words.reduce(into: 0) { count, word in
                if activeLemmas.contains(word.lemma) { count += 1 }
            }
            allItems.append(
                MorphemeAffixLibraryItem(
                    affixId: entry.affix.affixId,
                    kind: entry.affix.kind,
                    canonicalForm: entry.affix.canonicalForm,
                    displayForm: entry.displayForm,
                    compactTileTitle: entry.compactTileTitle,
                    surfaceForms: entry.affix.surfaceForms,
                    origin: entry.affix.origin,
                    originDisplayZh: entry.affix.originDisplayZh,
                    categoriesZh: entry.affix.categoriesZh,
                    coreMeaningZh: entry.affix.coreMeaningZh,
                    allMeaningsZh: entry.affix.allMeaningsZh,
                    explanationZh: entry.affix.explanationZh,
                    totalWordCount: entry.totalWordCount,
                    highFreqWordCount: entry.highFreqWordCount,
                    savedWordCount: savedCount,
                    maxWordFreq: entry.maxWordFreq,
                    fsrsState: state
                )
            )
        }

        // Group items by canonical categories (multi-category affixes appear in each matching group).
        let canonicalOrder = MorphemeCategoryPolicy.canonicalOrder(for: kind)
        var groupedMap: [String: [MorphemeAffixLibraryItem]] = [:]
        var extraKeys: [String] = []

        for item in allItems {
            let cats = item.categoriesZh.isEmpty ? ["其他"] : item.categoriesZh
            for cat in cats {
                groupedMap[cat, default: []].append(item)
                if !canonicalOrder.contains(cat), !extraKeys.contains(cat) {
                    extraKeys.append(cat)
                }
            }
        }

        let orderedKeys = canonicalOrder + extraKeys
        var groups: [MorphemeAffixCategoryGroup] = []
        groups.reserveCapacity(orderedKeys.count)
        for key in orderedKeys {
            guard let items = groupedMap[key], !items.isEmpty else { continue }
            let masteredInGroup = items.filter { $0.familiarity == .mastered }.count
            groups.append(
                MorphemeAffixCategoryGroup(
                    categoryKey: key,
                    displayTitle: MorphemeCategoryPolicy.displayTitle(for: key, kind: kind),
                    items: items,
                    masteredCount: masteredInGroup
                )
            )
        }

        return MorphemeAffixAtlasSnapshot(
            kind: kind,
            groups: groups,
            allItems: allItems,
            totalActiveCount: catalog.count,
            masteredCount: masteredTotal,
            learningCount: learningTotal,
            unknownCount: unknownTotal,
            dueCount: dueTotal
        )
    }

    // MARK: - Affix Full-Width Study Page Query & Quick Collect

    /// Returns true if `affixId` is an active affix in the Morpheme Library (>= 1 non-opaque derivative word).
    public func isActiveMorphemeAffix(affixId: String) -> Bool {
        referenceDictionary?.affixCatalogEntry(forAffixId: affixId) != nil
    }

    /// Loads full-width study page data for a single active affix:
    /// full meanings, assimilated spelling variants, user's saved words, and high-frequency representative words.
    public func morphemeAffixDetail(
        forAffixId affixId: String,
        maxHighFrequencyWords: Int = 24
    ) throws -> MorphemeAffixDetailSnapshot? {
        guard let refDict = referenceDictionary,
              refDict.supportsWordRoots,
              let catalogEntry = refDict.affixCatalogEntry(forAffixId: affixId) else {
            return nil
        }

        let mKind = MorphemeKind(affixKind: catalogEntry.affix.kind)
        let fsrsState = try userDB.fetchMorphemeFSRSState(kind: mKind, morphemeId: catalogEntry.affix.affixId)

        let lemmas = catalogEntry.words.map(\.lemma)
        let userEntries = try userDB.fetchVocabEntries(forLemmas: lemmas)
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

        var savedWords: [MorphemeAffixDetailWordItem] = []
        var uncollectedWords: [MorphemeAffixDetailWordItem] = []

        for (idx, record) in catalogEntry.words.enumerated() {
            let key = record.lemma
            if let general = generalByLemma[key] {
                if general.entryKind == .ignored { continue }
                if general.entryKind == .active {
                    savedWords.append(
                        MorphemeAffixDetailWordItem(
                            rank: idx + 1,
                            lemma: key,
                            displayForm: general.displayForm,
                            primaryPos: record.primaryPos,
                            zhBrief: record.zhBrief,
                            wordFreq: record.wordFreq,
                            breakdown: refDict.wordRootBreakdown(forLemma: key),
                            vocabEntry: general
                        )
                    )
                    continue
                }
            } else if let proper = properByLemma[key], proper.entryKind == .ignored {
                continue
            }

            if uncollectedWords.count < maxHighFrequencyWords {
                uncollectedWords.append(
                    MorphemeAffixDetailWordItem(
                        rank: idx + 1,
                        lemma: key,
                        primaryPos: record.primaryPos,
                        zhBrief: record.zhBrief,
                        wordFreq: record.wordFreq,
                        breakdown: refDict.wordRootBreakdown(forLemma: key),
                        vocabEntry: generalByLemma[key]
                    )
                )
            }
        }

        savedWords.sort { lhs, rhs in
            let lRank = Self.savedWordFamiliarityRank(lhs.vocabEntry?.familiarity)
            let rRank = Self.savedWordFamiliarityRank(rhs.vocabEntry?.familiarity)
            if lRank != rRank { return lRank < rRank }
            if lhs.wordFreq != rhs.wordFreq { return lhs.wordFreq > rhs.wordFreq }
            return lhs.lemma < rhs.lemma
        }

        let meaningCards = Self.buildAffixMeaningCards(for: catalogEntry.affix)

        return MorphemeAffixDetailSnapshot(
            affix: catalogEntry.affix,
            displayForm: catalogEntry.displayForm,
            totalWordCount: catalogEntry.totalWordCount,
            fsrsState: fsrsState,
            meaningCards: meaningCards,
            savedWords: savedWords,
            highFrequencyWords: uncollectedWords
        )
    }

    /// Collects a representative word directly from an affix detail page into the user's vocabulary library.
    /// Records first-origin as `.affix(kind:affixId:)` (`詞素庫 · <拼法>`); if the word is already an active
    /// vocab entry, its original first-encounter origin is preserved untouched.
    @discardableResult
    public func collectWordFromAffixDetail(
        lemma: String,
        affixId: String,
        now: Date = Date()
    ) throws -> VocabEntry {
        let origin: VocabOrigin
        if let affix = referenceDictionary?.affixInfo(forAffixId: affixId) {
            origin = .affix(kind: affix.kind, affixId: affix.affixId)
        } else {
            origin = .manual
        }
        return try collectActiveWord(lemma: lemma, displayForm: lemma, origin: origin, now: now)
    }

    /// Resolves a stored `origin_source_lemma` (when `originKind == .root`) into a human-readable
    /// morpheme display spelling and typed navigation target (`root` or `affix`).
    public func resolveMorphemeOrigin(_ rawOriginSource: String?) -> (displaySpelling: String, target: MorphemeOriginRef)? {
        guard let parsed = MorphemeOriginRef.parse(rawOriginSource) else { return nil }
        switch parsed {
        case let .root(allomorphId):
            let surface = rootAllomorphSurfaceForm(forAllomorphId: allomorphId) ?? allomorphId
            return (surface, .root(allomorphId: allomorphId))
        case let .affix(kind, affixIdOrSpelling):
            if let catalogEntry = referenceDictionary?.affixCatalogEntry(forIdentifierOrSpelling: affixIdOrSpelling, kind: kind) {
                return (catalogEntry.displayForm, .affix(kind: catalogEntry.affix.kind, affixId: catalogEntry.affix.affixId))
            }
            if let info = referenceDictionary?.affixInfo(forAffixId: affixIdOrSpelling) {
                let display = info.kind.formattedSurface(info.canonicalForm)
                return (display.isEmpty ? affixIdOrSpelling : display, .affix(kind: info.kind, affixId: info.affixId))
            }
            let formatted = kind.formattedSurface(affixIdOrSpelling)
            return (formatted.isEmpty ? affixIdOrSpelling : formatted, .affix(kind: kind, affixId: affixIdOrSpelling))
        }
    }

    // MARK: - Global Morpheme Search (Roots + Prefixes + Suffixes)

    /// Searches across all roots, active prefixes, and active suffixes by spelling, assimilated/cognate variants,
    /// Chinese/English meanings, categories, and representative words.
    public func searchMorphemes(
        query rawQuery: String,
        limitPerKind: Int = 25
    ) throws -> MorphemeSearchSnapshot {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty,
              let refDict = referenceDictionary,
              refDict.supportsWordRoots else {
            return MorphemeSearchSnapshot(query: query)
        }

        let lowered = query.lowercased()
        let stripped = lowered.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let fsrsList = try userDB.fetchAllMorphemeFSRSStates()
        var fsrsByKey: [String: MorphemeFSRSState] = [:]
        for state in fsrsList {
            fsrsByKey[state.identifier.storageKey] = state
        }

        // 1. Roots (also check cognate family surface forms!)
        let rootCatalog = refDict.rootLibraryCatalog()
        var familyFormsByFamilyId: [String: [String]] = [:]
        for entry in rootCatalog {
            familyFormsByFamilyId[entry.allomorph.familyId, default: []].append(entry.allomorph.surfaceForm)
        }

        var rootHits: [MorphemeSearchHit] = []
        for entry in rootCatalog {
            let scoreAndExample = Self.scoreRootMatch(
                entry: entry,
                familyForms: familyFormsByFamilyId[entry.allomorph.familyId] ?? [],
                query: lowered,
                stripped: stripped
            )
            guard let (score, matchedLemma) = scoreAndExample else { continue }
            let key = MorphemeIdentifier(kind: .root, morphemeId: entry.allomorph.allomorphId).storageKey
            let siblings = (familyFormsByFamilyId[entry.allomorph.familyId] ?? [])
                .filter { $0 != entry.allomorph.surfaceForm }
            rootHits.append(
                MorphemeSearchHit(
                    kind: .root,
                    morphemeId: entry.allomorph.allomorphId,
                    displayTitle: entry.allomorph.surfaceForm,
                    variantSummary: siblings.isEmpty ? "" : siblings.prefix(3).joined(separator: " / "),
                    coreMeaningZh: entry.root.coreMeaningZh,
                    totalWordCount: entry.totalWordCount,
                    familiarity: fsrsByKey[key]?.familiarity,
                    matchedExampleLemma: matchedLemma,
                    relevanceScore: score
                )
            )
        }
        rootHits.sort(by: Self.searchHitSort)

        // 2. Prefixes & Suffixes
        func searchAffixes(kind: WordAffixKind) -> [MorphemeSearchHit] {
            let mKind = MorphemeKind(affixKind: kind)
            var hits: [MorphemeSearchHit] = []
            for entry in refDict.affixLibraryCatalog(kind: kind) {
                guard let (score, matchedLemma) = Self.scoreAffixMatch(entry: entry, query: lowered, stripped: stripped) else {
                    continue
                }
                let key = MorphemeIdentifier(kind: mKind, morphemeId: entry.affix.affixId).storageKey
                hits.append(
                    MorphemeSearchHit(
                        kind: mKind,
                        morphemeId: entry.affix.affixId,
                        displayTitle: entry.displayForm,
                        variantSummary: entry.affix.surfaceForms.count > 1 ? entry.compactTileTitle : "",
                        coreMeaningZh: entry.affix.coreMeaningZh,
                        totalWordCount: entry.totalWordCount,
                        familiarity: fsrsByKey[key]?.familiarity,
                        matchedExampleLemma: matchedLemma,
                        relevanceScore: score
                    )
                )
            }
            hits.sort(by: Self.searchHitSort)
            return Array(hits.prefix(max(1, limitPerKind)))
        }

        return MorphemeSearchSnapshot(
            query: query,
            roots: Array(rootHits.prefix(max(1, limitPerKind))),
            prefixes: searchAffixes(kind: .prefix),
            suffixes: searchAffixes(kind: .suffix)
        )
    }

    // MARK: - Helpers

    private static func matchesAffixSearch(entry: WordAffixCatalogEntry, query: String) -> Bool {
        let stripped = query.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return scoreAffixMatch(entry: entry, query: query, stripped: stripped) != nil
    }

    private static func scoreRootMatch(
        entry: WordRootCatalogEntry,
        familyForms: [String],
        query: String,
        stripped: String
    ) -> (score: Int, matchedExample: String?)? {
        let surface = entry.allomorph.surfaceForm.lowercased()
        if surface == query || (!stripped.isEmpty && surface == stripped) {
            return (100, nil)
        }
        if surface.hasPrefix(query) || (!stripped.isEmpty && surface.hasPrefix(stripped)) {
            return (85, nil)
        }
        if surface.contains(query) || (!stripped.isEmpty && surface.contains(stripped)) {
            return (70, nil)
        }
        if familyForms.contains(where: { $0.lowercased() == stripped || $0.lowercased().contains(query) }) {
            return (65, nil)
        }
        if entry.root.coreMeaningZh.lowercased().contains(query)
            || entry.root.allMeaningsZh.contains(where: { $0.lowercased().contains(query) })
            || entry.root.meaningEn.lowercased().contains(query) {
            return (60, nil)
        }
        if let word = entry.words.first(where: { $0.lemma == query }) {
            return (55, word.lemma)
        }
        if let word = entry.words.first(where: { $0.lemma.contains(query) || $0.zhBrief.lowercased().contains(query) }) {
            return (40, word.lemma)
        }
        return nil
    }

    private static func scoreAffixMatch(
        entry: WordAffixCatalogEntry,
        query: String,
        stripped: String
    ) -> (score: Int, matchedExample: String?)? {
        let canonical = entry.affix.canonicalForm.lowercased()
        let display = entry.displayForm.lowercased()
        if display == query || canonical == query || (!stripped.isEmpty && canonical == stripped) {
            return (100, nil)
        }
        if entry.affix.surfaceForms.contains(where: {
            let f = $0.lowercased()
            let fc = f.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            return f == query || (!stripped.isEmpty && fc == stripped)
        }) {
            return (95, nil)
        }
        if display.hasPrefix(query) || (!stripped.isEmpty && canonical.hasPrefix(stripped)) {
            return (85, nil)
        }
        if entry.affix.surfaceForms.contains(where: { $0.lowercased().contains(query) || (!stripped.isEmpty && $0.lowercased().contains(stripped)) }) {
            return (75, nil)
        }
        if entry.affix.coreMeaningZh.lowercased().contains(query)
            || entry.affix.allMeaningsZh.contains(where: { $0.lowercased().contains(query) })
            || entry.affix.meaningEn.lowercased().contains(query)
            || entry.affix.explanationZh.lowercased().contains(query)
            || entry.affix.categoriesZh.contains(where: { $0.lowercased().contains(query) }) {
            return (60, nil)
        }
        if let word = entry.words.first(where: { $0.lemma == query }) {
            return (55, word.lemma)
        }
        if let word = entry.words.first(where: { $0.lemma.contains(query) || $0.zhBrief.lowercased().contains(query) }) {
            return (40, word.lemma)
        }
        return nil
    }

    private static func searchHitSort(_ lhs: MorphemeSearchHit, _ rhs: MorphemeSearchHit) -> Bool {
        if lhs.relevanceScore != rhs.relevanceScore { return lhs.relevanceScore > rhs.relevanceScore }
        if lhs.totalWordCount != rhs.totalWordCount { return lhs.totalWordCount > rhs.totalWordCount }
        return lhs.displayTitle < rhs.displayTitle
    }

    private static func buildAffixMeaningCards(for affix: WordAffixInfo) -> [MorphemeAffixMeaningCard] {
        let rawMeanings: [String]
        if !affix.allMeaningsZh.isEmpty {
            rawMeanings = affix.allMeaningsZh
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        } else {
            rawMeanings = affix.coreMeaningZh
                .components(separatedBy: CharacterSet(charactersIn: "；;"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }

        let zhOrdinals = ["一", "二", "三", "四", "五", "六"]
        let items = rawMeanings.isEmpty ? [affix.coreMeaningZh] : rawMeanings
        let cleanedExplanation = affix.explanationZh.trimmingCharacters(in: .whitespacesAndNewlines)

        return items.enumerated().map { idx, meaning in
            let prefixLabel: String
            if items.count > 1 {
                let ord = idx < zhOrdinals.count ? zhOrdinals[idx] : "\(idx + 1)"
                prefixLabel = "義項\(ord)：\(meaning)"
            } else {
                prefixLabel = meaning
            }
            // For single-meaning affixes, place full explanation directly in the card;
            // for multi-meaning affixes, `explanationZh` is displayed as a unified overview above the cards
            // so we never chop a cohesive paragraph at semicolons into mismatched sense cards.
            let detail: String
            if items.count == 1 {
                if !cleanedExplanation.isEmpty {
                    detail = cleanedExplanation
                } else if !affix.meaningEn.isEmpty {
                    detail = "英文語意：\(affix.meaningEn)"
                } else {
                    detail = ""
                }
            } else {
                detail = ""
            }
            return MorphemeAffixMeaningCard(index: idx + 1, title: prefixLabel, detail: detail)
        }
    }

    private static func tone(for familiarity: Familiarity) -> MorphemeStatusTone {
        switch familiarity {
        case .unknown: return .unknown
        case .learning: return .learning
        case .mastered: return .mastered
        }
    }

    private static func savedWordFamiliarityRank(_ familiarity: Familiarity?) -> Int {
        switch familiarity ?? .unknown {
        case .mastered: return 0
        case .learning: return 1
        case .unknown: return 2
        }
    }
}
