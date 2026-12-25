import Foundation

// MARK: - Morpheme Quiz Engine (Phase 6-3.4, ADR-0013, #147)

/// Deterministic SplitMix64 generator for reproducible distractor selection & option shuffling in tests.
private struct MorphemeQuizSeededRNG: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension ReadingService {
    // MARK: - Home Summary

    /// Summarizes independent morpheme FSRS due counts (isolated from daily vocab quiz badges)
    /// and any active unfinished Morpheme Quiz session.
    public func morphemeQuizHomeSummary(now: Date = Date()) throws -> MorphemeQuizHomeSummary {
        let rawSession = try userDB.fetchActiveMorphemeQuizSession(now: now)
        let activeSession = (rawSession?.remainingItems.isEmpty == false) ? rawSession : nil

        guard let refDict = referenceDictionary, refDict.supportsWordRoots else {
            return MorphemeQuizHomeSummary(
                activeSession: activeSession,
                defaultNewQuizCount: MorphemeQuizHomeSummary.defaultNewQuizBatchCount
            )
        }

        let fsrsStates = try userDB.fetchAllMorphemeFSRSStates()
        var dueRoots = 0
        var duePrefixes = 0
        var dueSuffixes = 0

        for state in fsrsStates where state.isDue(at: now) {
            switch state.kind {
            case .root:
                if refDict.rootCatalogEntry(forAllomorphId: state.morphemeId) != nil {
                    dueRoots += 1
                }
            case .prefix:
                if let entry = refDict.affixCatalogEntry(forAffixId: state.morphemeId),
                   entry.affix.kind == .prefix {
                    duePrefixes += 1
                }
            case .suffix:
                if let entry = refDict.affixCatalogEntry(forAffixId: state.morphemeId),
                   entry.affix.kind == .suffix {
                    dueSuffixes += 1
                }
            }
        }

        return MorphemeQuizHomeSummary(
            dueTotalCount: dueRoots + duePrefixes + dueSuffixes,
            dueRootCount: dueRoots,
            duePrefixCount: duePrefixes,
            dueSuffixCount: dueSuffixes,
            activeSession: activeSession,
            defaultNewQuizCount: MorphemeQuizHomeSummary.defaultNewQuizBatchCount
        )
    }

    // MARK: - Build & Resume Quiz Round

    /// Builds a 4-choice Morpheme Quiz round for either due FSRS review or high-frequency new morphemes.
    public func buildMorphemeQuizRound(
        mode: MorphemeQuizMode,
        scope: MorphemeQuizScope = .all,
        limit: Int = MorphemeQuizHomeSummary.defaultNewQuizBatchCount,
        now: Date = Date(),
        seed: UInt64? = nil
    ) throws -> MorphemeQuizRoundPlan {
        guard let refDict = referenceDictionary, refDict.supportsWordRoots else {
            return MorphemeQuizRoundPlan(mode: mode, scope: scope, questions: [], totalCount: 0)
        }

        let clampedLimit = max(1, limit)
        let context = MorphemeQuizCatalogContext(refDict: refDict)
        let fsrsStates = try userDB.fetchAllMorphemeFSRSStates()

        let targets: [MorphemeIdentifier]
        switch mode {
        case .dueReview:
            targets = selectDueReviewTargets(
                fsrsStates: fsrsStates,
                scope: scope,
                limit: clampedLimit,
                now: now,
                context: context
            )
        case .highFreqNew:
            targets = selectHighFreqNewTargets(
                fsrsStates: fsrsStates,
                scope: scope,
                limit: clampedLimit,
                context: context
            )
        }

        var rng = makeMorphemeQuizRNG(seed: seed)
        let questions = targets.compactMap { identifier in
            buildMorphemeQuizQuestion(for: identifier, context: context, rng: &rng)
        }

        return MorphemeQuizRoundPlan(
            mode: mode,
            scope: scope,
            questions: questions,
            totalCount: questions.count,
            priorAnsweredCount: 0,
            priorCorrectCount: 0,
            isResumed: false
        )
    }

    /// Resumes an active (non-expired) unfinished Morpheme Quiz session, regenerating fresh 4-choice options
    /// for each remaining morpheme identifier while preserving prior progress counts.
    public func resumeMorphemeQuizRound(
        now: Date = Date(),
        seed: UInt64? = nil
    ) throws -> MorphemeQuizRoundPlan? {
        guard let session = try userDB.fetchActiveMorphemeQuizSession(now: now),
              !session.remainingItems.isEmpty,
              let refDict = referenceDictionary,
              refDict.supportsWordRoots else {
            return nil
        }

        let context = MorphemeQuizCatalogContext(refDict: refDict)
        var rng = makeMorphemeQuizRNG(seed: seed)
        let questions = session.remainingItems.compactMap { identifier in
            buildMorphemeQuizQuestion(for: identifier, context: context, rng: &rng)
        }
        guard !questions.isEmpty else { return nil }

        let totalCount = max(session.totalCount, session.answeredCount + questions.count)
        return MorphemeQuizRoundPlan(
            mode: session.mode,
            scope: session.scope,
            questions: questions,
            totalCount: totalCount,
            priorAnsweredCount: session.answeredCount,
            priorCorrectCount: session.correctCount,
            isResumed: true
        )
    }

    /// Builds a single 4-choice Morpheme Quiz question for a specific morpheme identifier using
    /// same-kind, cross-group anti-collision distractor generation.
    public func buildMorphemeQuizQuestion(
        for identifier: MorphemeIdentifier,
        seed: UInt64? = nil
    ) -> MorphemeQuizQuestion? {
        guard let refDict = referenceDictionary, refDict.supportsWordRoots else {
            return nil
        }
        let context = MorphemeQuizCatalogContext(refDict: refDict)
        var rng = makeMorphemeQuizRNG(seed: seed)
        return buildMorphemeQuizQuestion(for: identifier, context: context, rng: &rng)
    }

    // MARK: - Record Answer (Independent Morpheme FSRS Only)

    /// Evaluates a selected option, updates ONLY `morpheme_fsrs_states` via `FSRSEngine.review`,
    /// and never touches `vocab_entries`, `daily_quiz_review_log`, or the daily vocabulary due badge.
    @discardableResult
    public func recordMorphemeQuizAnswer(
        question: MorphemeQuizQuestion,
        selectedIndex: Int,
        now: Date = Date()
    ) throws -> MorphemeQuizAnswerResult {
        let isCorrect = question.options.indices.contains(selectedIndex)
            && selectedIndex == question.correctIndex
        let rating: FSRSRating = isCorrect ? .good : .again

        let existing = try userDB.fetchMorphemeFSRSState(kind: question.kind, morphemeId: question.morphemeId)
        let desiredRetention = (try? getPreferences().desiredRetention) ?? FSRSEngine.defaultDesiredRetention
        let currentCard = existing?.fsrsCardState ?? FSRSCardState(
            entryKind: .active,
            familiarity: .unknown,
            stability: 0,
            difficulty: 0,
            dueAt: nil,
            reps: 0,
            lapses: 0,
            lastReviewAt: nil
        )

        let outcome = FSRSEngine.review(
            card: currentCard,
            rating: rating,
            desiredRetention: desiredRetention,
            failedToday: false,
            now: now
        )

        let updatedState = MorphemeFSRSState(
            id: existing?.id ?? "\(question.kind.rawValue):\(question.morphemeId)",
            kind: question.kind,
            morphemeId: question.morphemeId,
            familiarity: outcome.familiarity,
            fsrsStability: outcome.card.stability,
            fsrsDifficulty: outcome.card.difficulty,
            fsrsDueAt: outcome.card.dueAt,
            fsrsReps: outcome.card.reps,
            fsrsLapses: outcome.card.lapses,
            fsrsLastReviewAt: outcome.card.lastReviewAt ?? now,
            createdAt: existing?.createdAt ?? now,
            updatedAt: now
        )
        let persisted = try userDB.upsertMorphemeFSRSState(updatedState)

        let actionPrefix = existing == nil ? "已納入詞素 FSRS" : "已更新詞素 FSRS"
        let scheduleLabel = persisted.scheduleSummaryZh(now: now)
        let fsrsSummaryZh = "\(actionPrefix)：\(persisted.familiarity.displayTitle) · \(scheduleLabel)"

        return MorphemeQuizAnswerResult(
            question: question,
            selectedIndex: selectedIndex,
            isCorrect: isCorrect,
            updatedState: persisted,
            fsrsSummaryZh: fsrsSummaryZh
        )
    }

    // MARK: - Unfinished Session Persistence (Midnight +1h Grace via QuizSessionExpiryPolicy)

    /// Persists an unfinished Morpheme Quiz session with expiry `max(endOfLocalDay, exitedAt + 1 hour)`.
    @discardableResult
    public func saveUnfinishedMorphemeQuizSession(
        mode: MorphemeQuizMode,
        scope: MorphemeQuizScope,
        totalCount: Int,
        answeredCount: Int,
        correctCount: Int,
        remainingItems: [MorphemeIdentifier],
        exitedAt: Date = Date(),
        calendar: Calendar = .current
    ) throws -> MorphemeQuizSessionRecord {
        let (expiresAt, _) = QuizSessionExpiryPolicy.computeExpiry(exitedAt: exitedAt, calendar: calendar)
        let record = MorphemeQuizSessionRecord(
            mode: mode,
            scope: scope,
            totalCount: totalCount,
            answeredCount: answeredCount,
            correctCount: correctCount,
            remainingItems: remainingItems,
            expiresAt: expiresAt,
            createdAt: exitedAt,
            updatedAt: exitedAt
        )
        return try userDB.upsertMorphemeQuizSession(record)
    }

    /// Removes the active unfinished Morpheme Quiz session (e.g. on completion or explicit discard).
    public func clearUnfinishedMorphemeQuizSession() throws {
        try userDB.deleteActiveMorphemeQuizSession()
    }

    // MARK: - Internal Catalog Snapshot & Target Selection

    private struct MorphemeQuizCatalogContext {
        let rootCatalog: [WordRootCatalogEntry]
        let prefixCatalog: [WordAffixCatalogEntry]
        let suffixCatalog: [WordAffixCatalogEntry]
        let rootById: [String: WordRootCatalogEntry]
        let prefixById: [String: WordAffixCatalogEntry]
        let suffixById: [String: WordAffixCatalogEntry]
        let rootFamilyForms: [String: [String]]

        init(refDict: ReferenceDictionary) {
            let roots = refDict.rootLibraryCatalog()
            let prefixes = refDict.affixLibraryCatalog(kind: .prefix)
            let suffixes = refDict.affixLibraryCatalog(kind: .suffix)
            self.rootCatalog = roots
            self.prefixCatalog = prefixes
            self.suffixCatalog = suffixes

            var rMap: [String: WordRootCatalogEntry] = [:]
            rMap.reserveCapacity(roots.count)
            var famForms: [String: [String]] = [:]
            for entry in roots {
                rMap[entry.allomorph.allomorphId] = entry
                famForms[entry.allomorph.familyId, default: []].append(entry.allomorph.surfaceForm)
            }
            self.rootById = rMap
            self.rootFamilyForms = famForms

            var pMap: [String: WordAffixCatalogEntry] = [:]
            pMap.reserveCapacity(prefixes.count)
            for entry in prefixes {
                pMap[entry.affix.affixId] = entry
            }
            self.prefixById = pMap

            var sMap: [String: WordAffixCatalogEntry] = [:]
            sMap.reserveCapacity(suffixes.count)
            for entry in suffixes {
                sMap[entry.affix.affixId] = entry
            }
            self.suffixById = sMap
        }

        func contains(_ identifier: MorphemeIdentifier) -> Bool {
            switch identifier.kind {
            case .root: return rootById[identifier.morphemeId] != nil
            case .prefix: return prefixById[identifier.morphemeId] != nil
            case .suffix: return suffixById[identifier.morphemeId] != nil
            }
        }
    }

    private func makeMorphemeQuizRNG(seed: UInt64?) -> MorphemeQuizSeededRNG {
        let resolvedSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        return MorphemeQuizSeededRNG(seed: resolvedSeed)
    }

    private func selectDueReviewTargets(
        fsrsStates: [MorphemeFSRSState],
        scope: MorphemeQuizScope,
        limit: Int,
        now: Date,
        context: MorphemeQuizCatalogContext
    ) -> [MorphemeIdentifier] {
        let dueStates = fsrsStates
            .filter { state in
                scope.matches(state.kind)
                    && state.isDue(at: now)
                    && context.contains(state.identifier)
            }
            .sorted { lhs, rhs in
                let lhsDue = lhs.fsrsDueAt ?? .distantPast
                let rhsDue = rhs.fsrsDueAt ?? .distantPast
                if lhsDue != rhsDue { return lhsDue < rhsDue }
                if lhs.kind.rawValue != rhs.kind.rawValue { return lhs.kind.rawValue < rhs.kind.rawValue }
                return lhs.morphemeId < rhs.morphemeId
            }

        return Array(dueStates.prefix(limit).map(\.identifier))
    }

    private func selectHighFreqNewTargets(
        fsrsStates: [MorphemeFSRSState],
        scope: MorphemeQuizScope,
        limit: Int,
        context: MorphemeQuizCatalogContext
    ) -> [MorphemeIdentifier] {
        var fsrsByKey: [String: MorphemeFSRSState] = [:]
        fsrsByKey.reserveCapacity(fsrsStates.count)
        for state in fsrsStates {
            fsrsByKey[state.identifier.storageKey] = state
        }

        func partitionedAffixes(
            _ catalog: [WordAffixCatalogEntry],
            kind: MorphemeKind
        ) -> (untracked: [MorphemeIdentifier], tracked: [MorphemeIdentifier]) {
            var untracked: [MorphemeIdentifier] = []
            var tracked: [(id: MorphemeIdentifier, due: Date)] = []
            for entry in catalog {
                let ident = MorphemeIdentifier(kind: kind, morphemeId: entry.affix.affixId)
                if let state = fsrsByKey[ident.storageKey] {
                    tracked.append((ident, state.fsrsDueAt ?? .distantFuture))
                } else {
                    untracked.append(ident)
                }
            }
            tracked.sort { lhs, rhs in
                if lhs.due != rhs.due { return lhs.due < rhs.due }
                return lhs.id.morphemeId < rhs.id.morphemeId
            }
            return (untracked, tracked.map(\.id))
        }

        func partitionedRoots() -> (untracked: [MorphemeIdentifier], tracked: [MorphemeIdentifier]) {
            var untrackedPrimary: [MorphemeIdentifier] = []
            var untrackedSecondary: [MorphemeIdentifier] = []
            var seenUntrackedFamilies: Set<String> = []

            var trackedEntries: [(id: MorphemeIdentifier, familyId: String, due: Date)] = []

            for entry in context.rootCatalog {
                let ident = MorphemeIdentifier(kind: .root, morphemeId: entry.allomorph.allomorphId)
                if let state = fsrsByKey[ident.storageKey] {
                    trackedEntries.append((ident, entry.allomorph.familyId, state.fsrsDueAt ?? .distantFuture))
                } else {
                    if seenUntrackedFamilies.insert(entry.allomorph.familyId).inserted {
                        untrackedPrimary.append(ident)
                    } else {
                        untrackedSecondary.append(ident)
                    }
                }
            }

            trackedEntries.sort { lhs, rhs in
                if lhs.due != rhs.due { return lhs.due < rhs.due }
                return lhs.id.morphemeId < rhs.id.morphemeId
            }
            var trackedPrimary: [MorphemeIdentifier] = []
            var trackedSecondary: [MorphemeIdentifier] = []
            var seenTrackedFamilies: Set<String> = []
            for item in trackedEntries {
                if seenTrackedFamilies.insert(item.familyId).inserted {
                    trackedPrimary.append(item.id)
                } else {
                    trackedSecondary.append(item.id)
                }
            }

            return (untrackedPrimary + untrackedSecondary, trackedPrimary + trackedSecondary)
        }

        switch scope {
        case .prefixes:
            let parts = partitionedAffixes(context.prefixCatalog, kind: .prefix)
            return Array((parts.untracked + parts.tracked).prefix(limit))
        case .suffixes:
            let parts = partitionedAffixes(context.suffixCatalog, kind: .suffix)
            return Array((parts.untracked + parts.tracked).prefix(limit))
        case .roots:
            let parts = partitionedRoots()
            return Array((parts.untracked + parts.tracked).prefix(limit))
        case .all:
            let prefixParts = partitionedAffixes(context.prefixCatalog, kind: .prefix)
            let suffixParts = partitionedAffixes(context.suffixCatalog, kind: .suffix)
            let rootParts = partitionedRoots()

            var selected: [MorphemeIdentifier] = []
            selected.reserveCapacity(limit)

            // Phase 1: Interleave untracked high-frequency prefixes / suffixes / roots evenly.
            interleave(
                queues: [prefixParts.untracked, suffixParts.untracked, rootParts.untracked],
                limit: limit,
                into: &selected
            )
            // Phase 2: Graceful fallback to tracked morphemes if untracked pool is smaller than `limit`.
            if selected.count < limit {
                interleave(
                    queues: [prefixParts.tracked, suffixParts.tracked, rootParts.tracked],
                    limit: limit,
                    into: &selected
                )
            }
            return selected
        }
    }

    private func interleave(
        queues: [[MorphemeIdentifier]],
        limit: Int,
        into output: inout [MorphemeIdentifier]
    ) {
        var cursors = Array(repeating: 0, count: queues.count)
        while output.count < limit {
            var progressed = false
            for idx in queues.indices {
                if output.count >= limit { break }
                if cursors[idx] < queues[idx].count {
                    output.append(queues[idx][cursors[idx]])
                    cursors[idx] += 1
                    progressed = true
                }
            }
            if !progressed { break }
        }
    }

    // MARK: - Question Construction & Cross-Group Anti-Collision Distractor Generator

    private struct DistractorCandidate {
        let morphemeId: String
        let text: String
        let normalizedText: String
        let meaningTokens: Set<String>
        let categoriesZh: [String]
        let familyId: String?
    }

    private func buildMorphemeQuizQuestion(
        for identifier: MorphemeIdentifier,
        context: MorphemeQuizCatalogContext,
        rng: inout MorphemeQuizSeededRNG
    ) -> MorphemeQuizQuestion? {
        switch identifier.kind {
        case .prefix:
            guard let target = context.prefixById[identifier.morphemeId] else { return nil }
            return buildAffixQuestion(target: target, pool: context.prefixCatalog, rng: &rng)
        case .suffix:
            guard let target = context.suffixById[identifier.morphemeId] else { return nil }
            return buildAffixQuestion(target: target, pool: context.suffixCatalog, rng: &rng)
        case .root:
            guard let target = context.rootById[identifier.morphemeId] else { return nil }
            return buildRootQuestion(
                target: target,
                pool: context.rootCatalog,
                familyForms: context.rootFamilyForms[target.allomorph.familyId] ?? [],
                rng: &rng
            )
        }
    }

    private func buildAffixQuestion(
        target: WordAffixCatalogEntry,
        pool: [WordAffixCatalogEntry],
        rng: inout MorphemeQuizSeededRNG
    ) -> MorphemeQuizQuestion? {
        let mKind = MorphemeKind(affixKind: target.affix.kind)
        let correctText = Self.resolvedCoreMeaning(
            core: target.affix.coreMeaningZh,
            allMeanings: target.affix.allMeaningsZh,
            englishFallback: target.affix.meaningEn
        )
        guard !correctText.isEmpty else { return nil }

        let candidates: [DistractorCandidate] = pool.compactMap { entry in
            guard entry.affix.affixId != target.affix.affixId else { return nil }
            let text = Self.resolvedCoreMeaning(
                core: entry.affix.coreMeaningZh,
                allMeanings: entry.affix.allMeaningsZh,
                englishFallback: entry.affix.meaningEn
            )
            guard !text.isEmpty else { return nil }
            return DistractorCandidate(
                morphemeId: entry.affix.affixId,
                text: text,
                normalizedText: text.lowercased(),
                meaningTokens: MorphemeQuizDistractorPolicy.meaningTokens(from: text),
                categoriesZh: entry.affix.categoriesZh,
                familyId: nil
            )
        }

        let distractors = selectAntiCollisionDistractors(
            targetId: target.affix.affixId,
            targetText: correctText,
            targetCategories: target.affix.categoriesZh,
            targetFamilyId: nil,
            candidates: candidates,
            rng: &rng
        )
        guard distractors.count == 3 else { return nil }

        let (options, correctIndex) = materializeOptions(
            kind: mKind,
            targetId: target.affix.affixId,
            targetText: correctText,
            distractors: distractors,
            rng: &rng
        )

        let stem = target.displayForm
        let promptLineZh: String
        switch target.affix.kind {
        case .prefix:
            promptLineZh = "下列哪一項最符合前綴 \(stem) 的核心意義？"
        case .suffix:
            promptLineZh = "下列哪一項最符合後綴 \(stem) 的核心意義與詞性？"
        }

        let variantLineZh: String
        if target.affix.surfaceForms.count > 1 {
            variantLineZh = "拼法同化變體：\(target.affix.surfaceForms.joined(separator: " · "))"
        } else {
            variantLineZh = ""
        }

        let exampleSummaryZh = Self.formatExampleSummary(from: target.words)

        return MorphemeQuizQuestion(
            kind: mKind,
            morphemeId: target.affix.affixId,
            stem: stem,
            originDisplayZh: target.affix.originDisplayZh,
            promptLineZh: promptLineZh,
            options: options,
            correctIndex: correctIndex,
            variantLineZh: variantLineZh,
            exampleSummaryZh: exampleSummaryZh,
            coreMeaningZh: correctText,
            allMeaningsZh: target.affix.allMeaningsZh.isEmpty ? [correctText] : target.affix.allMeaningsZh
        )
    }

    private func buildRootQuestion(
        target: WordRootCatalogEntry,
        pool: [WordRootCatalogEntry],
        familyForms: [String],
        rng: inout MorphemeQuizSeededRNG
    ) -> MorphemeQuizQuestion? {
        let correctText = Self.resolvedCoreMeaning(
            core: target.root.coreMeaningZh,
            allMeanings: target.root.allMeaningsZh,
            englishFallback: target.root.meaningEn
        )
        guard !correctText.isEmpty else { return nil }

        let candidates: [DistractorCandidate] = pool.compactMap { entry in
            guard entry.allomorph.allomorphId != target.allomorph.allomorphId else { return nil }
            let text = Self.resolvedCoreMeaning(
                core: entry.root.coreMeaningZh,
                allMeanings: entry.root.allMeaningsZh,
                englishFallback: entry.root.meaningEn
            )
            guard !text.isEmpty else { return nil }
            return DistractorCandidate(
                morphemeId: entry.allomorph.allomorphId,
                text: text,
                normalizedText: text.lowercased(),
                meaningTokens: MorphemeQuizDistractorPolicy.meaningTokens(from: text),
                categoriesZh: [],
                familyId: entry.allomorph.familyId
            )
        }

        let distractors = selectAntiCollisionDistractors(
            targetId: target.allomorph.allomorphId,
            targetText: correctText,
            targetCategories: [],
            targetFamilyId: target.allomorph.familyId,
            candidates: candidates,
            rng: &rng
        )
        guard distractors.count == 3 else { return nil }

        let (options, correctIndex) = materializeOptions(
            kind: .root,
            targetId: target.allomorph.allomorphId,
            targetText: correctText,
            distractors: distractors,
            rng: &rng
        )

        let stem = target.allomorph.surfaceForm
        let promptLineZh = "下列哪一項最符合字根 \(stem) 的核心意義？"

        var orderedForms: [String] = [stem]
        var seenLower: Set<String> = [stem.lowercased()]
        for form in familyForms {
            let trimmed = form.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, seenLower.insert(trimmed.lowercased()).inserted {
                orderedForms.append(trimmed)
            }
        }
        let variantLineZh = orderedForms.count > 1
            ? "同源變體：\(orderedForms.joined(separator: " · "))"
            : ""

        let exampleSummaryZh = Self.formatExampleSummary(from: target.words)

        return MorphemeQuizQuestion(
            kind: .root,
            morphemeId: target.allomorph.allomorphId,
            stem: stem,
            originDisplayZh: target.root.originDisplayZh,
            promptLineZh: promptLineZh,
            options: options,
            correctIndex: correctIndex,
            variantLineZh: variantLineZh,
            exampleSummaryZh: exampleSummaryZh,
            coreMeaningZh: correctText,
            allMeaningsZh: target.root.allMeaningsZh.isEmpty ? [correctText] : target.root.allMeaningsZh
        )
    }

    /// Selects 3 distractors with progressive relaxation for tiny fixtures:
    /// 1. Strict cross-group (disjoint `categoriesZh` for affixes; distinct `familyId` for roots)
    ///    AND zero core-meaning token overlap with target (preferring pairwise-disjoint distractors first).
    /// 2. Relax group constraint while keeping zero core-meaning token overlap with target.
    /// 3. Last resort: unique option text and unique `morphemeId`.
    private func selectAntiCollisionDistractors(
        targetId: String,
        targetText: String,
        targetCategories: [String],
        targetFamilyId: String?,
        candidates: [DistractorCandidate],
        rng: inout MorphemeQuizSeededRNG
    ) -> [DistractorCandidate] {
        let targetNormalized = targetText.lowercased()
        let targetTokens = MorphemeQuizDistractorPolicy.meaningTokens(from: targetText)

        var shuffled = candidates
        shuffled.shuffle(using: &rng)

        var chosen: [DistractorCandidate] = []
        chosen.reserveCapacity(3)
        var usedIds: Set<String> = [targetId]
        var usedTexts: Set<String> = [targetNormalized]
        var usedFamilies: Set<String> = targetFamilyId.map { [$0] } ?? []
        var usedTokens: Set<String> = targetTokens

        func isCrossGroup(_ candidate: DistractorCandidate) -> Bool {
            if let targetFamilyId {
                return candidate.familyId != targetFamilyId
            }
            return !MorphemeQuizDistractorPolicy.hasCategoryOverlap(targetCategories, candidate.categoriesZh)
        }

        func hasTargetMeaningOverlap(_ candidate: DistractorCandidate) -> Bool {
            guard !targetTokens.isEmpty, !candidate.meaningTokens.isEmpty else { return false }
            return !candidate.meaningTokens.isDisjoint(with: targetTokens)
        }

        func appendMatching(_ predicate: (DistractorCandidate) -> Bool) {
            for candidate in shuffled {
                if chosen.count >= 3 { break }
                guard !usedIds.contains(candidate.morphemeId),
                      !usedTexts.contains(candidate.normalizedText),
                      predicate(candidate) else {
                    continue
                }
                chosen.append(candidate)
                usedIds.insert(candidate.morphemeId)
                usedTexts.insert(candidate.normalizedText)
                if let fam = candidate.familyId {
                    usedFamilies.insert(fam)
                }
                usedTokens.formUnion(candidate.meaningTokens)
            }
        }

        // Tier 1a: Strict cross-group + disjoint meaning tokens across ALL selected options + distinct root families.
        appendMatching { candidate in
            guard isCrossGroup(candidate), !hasTargetMeaningOverlap(candidate) else { return false }
            if let fam = candidate.familyId, usedFamilies.contains(fam) { return false }
            if !candidate.meaningTokens.isEmpty && !candidate.meaningTokens.isDisjoint(with: usedTokens) {
                return false
            }
            return true
        }

        // Tier 1b: Strict cross-group + zero meaning token overlap with target (allows token overlap between two distractors if needed).
        if chosen.count < 3 {
            appendMatching { candidate in
                isCrossGroup(candidate) && !hasTargetMeaningOverlap(candidate)
            }
        }

        // Tier 2a: Relax affix category / root family constraint, still preserve zero meaning token overlap with target (and distinct root family if possible).
        if chosen.count < 3 {
            appendMatching { candidate in
                guard !hasTargetMeaningOverlap(candidate) else { return false }
                if let fam = candidate.familyId, fam == targetFamilyId { return false }
                return true
            }
        }

        // Tier 2b: Zero meaning token overlap with target regardless of group/family.
        if chosen.count < 3 {
            appendMatching { candidate in
                !hasTargetMeaningOverlap(candidate)
            }
        }

        // Tier 3: Last-resort fallback for ultra-tiny test dictionaries — guarantee unique text & id.
        if chosen.count < 3 {
            appendMatching { _ in true }
        }

        return chosen
    }

    private func materializeOptions(
        kind: MorphemeKind,
        targetId: String,
        targetText: String,
        distractors: [DistractorCandidate],
        rng: inout MorphemeQuizSeededRNG
    ) -> (options: [MorphemeQuizOption], correctIndex: Int) {
        var options: [MorphemeQuizOption] = [
            MorphemeQuizOption(
                id: "\(kind.rawValue):\(targetId)",
                text: targetText,
                isCorrect: true,
                sourceMorphemeId: targetId
            )
        ]
        for distractor in distractors {
            options.append(
                MorphemeQuizOption(
                    id: "\(kind.rawValue):\(distractor.morphemeId)",
                    text: distractor.text,
                    isCorrect: false,
                    sourceMorphemeId: distractor.morphemeId
                )
            )
        }
        options.shuffle(using: &rng)
        let correctIndex = options.firstIndex(where: { $0.isCorrect }) ?? 0
        return (options, correctIndex)
    }

    private static func resolvedCoreMeaning(
        core: String,
        allMeanings: [String],
        englishFallback: String
    ) -> String {
        let trimmedCore = core.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCore.isEmpty { return trimmedCore }
        if let first = allMeanings.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }).first(where: { !$0.isEmpty }) {
            return first
        }
        return englishFallback.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func formatExampleSummary(from words: [WordRootCognateRecord]) -> String {
        let parts: [String] = words.prefix(3).map { word in
            let zh = word.zhBrief.trimmingCharacters(in: .whitespacesAndNewlines)
            if zh.isEmpty {
                return word.lemma
            }
            return "\(word.lemma)（\(zh)）"
        }
        guard !parts.isEmpty else { return "" }
        return "代表例字：\(parts.joined(separator: " · "))"
    }
}
