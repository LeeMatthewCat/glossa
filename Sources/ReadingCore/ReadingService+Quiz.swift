import Foundation

// MARK: - Flashcard Quiz Scheduling & Anti-Bloat Selection (#36)

extension ReadingService {
    public static let defaultQuizRoundLimit: Int = 20
    public static let defaultQuizMaxExtendedPerRound: Int = 5

    /// Counts due `active` vocabulary entries plus handed-off cram-staged entries (capped at 0–2 per daily session).
    /// Extended (`pos_family` / `related`), proper nouns, and ignored words are excluded.
    public func dueActiveQuizCount(now: Date = Date()) throws -> Int {
        let entries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        let activeDue = entries.reduce(0) { count, entry in
            guard !entry.isProperNoun, entry.entryKind == .active else { return count }
            return isActiveEntryDue(entry, at: now) ? count + 1 : count
        }
        let handedOffCram = try handedOffCramEntries(from: entries, now: now)
        return activeDue + min(Self.maxHandedOffCramPerDailyRound, handedOffCram.count)
    }

    /// Computes summary metrics for the Quiz Home screen based on the currently checked scope options.
    public func quizHomeSummary(
        scope: QuizScopeOptions = QuizScopeOptions(),
        roundLimit: Int = ReadingService.defaultQuizRoundLimit,
        now: Date = Date()
    ) throws -> QuizHomeSummary {
        let entries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        let dueActive = entries.filter { !$0.isProperNoun && $0.entryKind == .active && isActiveEntryDue($0, at: now) }.count
        let handedOffCramTotal = try handedOffCramEntries(from: entries, now: now).count
        let handedOffCramCapped = min(Self.maxHandedOffCramPerDailyRound, handedOffCramTotal)
        let posCount = entries.filter { !$0.isProperNoun && $0.entryKind == .posFamily && isExtendedEntryEligible($0, at: now) }.count
        let relCount = entries.filter { !$0.isProperNoun && $0.entryKind == .related && isExtendedEntryEligible($0, at: now) }.count

        let nextRound = try selectQuizRoundEntries(
            entries: entries,
            scope: scope,
            limit: roundLimit,
            maxExtendedPerRound: Self.defaultQuizMaxExtendedPerRound,
            excludingLemmas: [],
            blockedClusters: [],
            blockedLemmas: [],
            earlyPractice: false,
            now: now
        )
        let earlyRound = try selectQuizRoundEntries(
            entries: entries,
            scope: scope,
            limit: roundLimit,
            maxExtendedPerRound: Self.defaultQuizMaxExtendedPerRound,
            excludingLemmas: [],
            blockedClusters: [],
            blockedLemmas: [],
            earlyPractice: true,
            now: now
        )

        return QuizHomeSummary(
            dueActiveCount: dueActive,
            handedOffCramCount: handedOffCramCapped,
            posFamilyAvailableCount: posCount,
            relatedAvailableCount: relCount,
            nextRoundCount: nextRound.count,
            earlyPracticeAvailableCount: earlyRound.count
        )
    }

    /// Builds a due flashcard round (up to `limit`, default 20) with:
    /// - Descending Retrievability $R(t, S)$ ordering for due active words, tie-broken by offline `wordFreq` descending.
    /// - Extended words (`pos_family` / `related`) capped at 5 per round unless due active words are fewer than `limit - 5`.
    /// - Sibling dispersion: words from the same parent cluster never appear together in the same round.
    public func buildQuizRound(
        scope: QuizScopeOptions = QuizScopeOptions(),
        limit: Int = ReadingService.defaultQuizRoundLimit,
        maxExtendedPerRound: Int = ReadingService.defaultQuizMaxExtendedPerRound,
        excludingLemmas: Set<String> = [],
        blockedClusters: Set<String> = [],
        blockedLemmas: Set<String> = [],
        now: Date = Date()
    ) throws -> [QuizCardItem] {
        let entries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        let selected = try selectQuizRoundEntries(
            entries: entries,
            scope: scope,
            limit: limit,
            maxExtendedPerRound: maxExtendedPerRound,
            excludingLemmas: excludingLemmas,
            blockedClusters: blockedClusters,
            blockedLemmas: blockedLemmas,
            earlyPractice: false,
            now: now
        )
        return try selected.map { try makeQuizCard(for: $0, isAnchor: false) }
    }

    /// Builds an early-practice round from not-yet-due entries ordered by nearest `fsrs_due_at` ascending,
    /// while respecting the same extended word cap and sibling dispersion rules.
    public func buildEarlyPracticeRound(
        scope: QuizScopeOptions = QuizScopeOptions(),
        limit: Int = ReadingService.defaultQuizRoundLimit,
        maxExtendedPerRound: Int = ReadingService.defaultQuizMaxExtendedPerRound,
        excludingLemmas: Set<String> = [],
        now: Date = Date()
    ) throws -> [QuizCardItem] {
        let entries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        let selected = try selectQuizRoundEntries(
            entries: entries,
            scope: scope,
            limit: limit,
            maxExtendedPerRound: maxExtendedPerRound,
            excludingLemmas: excludingLemmas,
            blockedClusters: [],
            blockedLemmas: [],
            earlyPractice: true,
            now: now
        )
        return try selected.map { try makeQuizCard(for: $0, isAnchor: false) }
    }

    /// Hydrates a single `VocabEntry` into a display-ready `QuizCardItem` with dictionary info and sentence hint.
    public func makeQuizCard(for entry: VocabEntry, isAnchor: Bool = false) throws -> QuizCardItem {
        let normalized = entry.lemma.lowercased()
        let refEntry = referenceDictionary?.entry(forLemma: normalized)
        let fallback = try userDB.fetchFallbackEntry(lemma: normalized)
        let dictEntry = mergeDictionaryEntry(reference: refEntry, fallback: fallback)
        let hint = try resolveQuizHintSentence(forLemma: normalized, displayForm: entry.displayForm, dictionaryEntry: dictEntry)
        return QuizCardItem(
            entry: entry,
            dictionaryEntry: dictEntry,
            hintSentence: hint,
            isAnchor: isAnchor
        )
    }

    /// Computes a human-readable FSRS preview label for extended word 3-key ratings (`#41`).
    public func previewExtendedIntervalLabel(
        for rating: ExtendedInitialRating,
        desiredRetention: Double? = nil
    ) -> String {
        switch rating {
        case .unknown:
            return "進收尾 · 明天到期"
        case .learning:
            return "1～3 天後"
        case .mastered:
            return "30 天後"
        }
    }

    /// Computes a human-readable FSRS preview label shown beneath the `1 不會` / `2 會` buttons.
    public func previewQuizIntervalLabel(
        for card: QuizCardItem,
        rating: FSRSRating,
        failedToday: Bool,
        desiredRetention: Double? = nil,
        now: Date = Date()
    ) -> String {
        if card.isAnchor && rating == .good {
            return "熟詞陪考（不變動排程）"
        }
        if rating == .again {
            return "留待重考"
        }
        if failedToday {
            return "1 天後驗證"
        }
        let retention = desiredRetention ?? ((try? userDB.fetchPreferences().desiredRetention) ?? FSRSEngine.defaultDesiredRetention)
        let outcome = FSRSEngine.review(
            card: FSRSCardState(entry: card.entry),
            rating: .good,
            desiredRetention: retention,
            failedToday: false,
            now: now
        )
        let days = max(1, Int(outcome.intervalDays.rounded()))
        return "\(days) 天後"
    }

    // MARK: - Round 2+ Continuation & Wrong-Card Wrapup (#37)

    public static let defaultQuizMaxCarryOverPerRound: Int = 5

    /// Builds the next 20-card continuation round:
    /// - Selects up to `maxCarryOver` (default 5) wrong words prioritized by highest FSRS difficulty `D`
    ///   (drawing from the just-finished round's wrong words first, then any overflow wrong words still
    ///   waiting in `accumulatedWrongLemmas`).
    /// - Fills the remaining `roundLimit - carryOver.count` slots with fresh due words (excluding words
    ///   already answered Good or already in the wrong pool, and enforcing sibling dispersion).
    /// - Never pulls not-yet-due words if fresh due words are fewer than needed.
    /// - Evenly interleaves carry-over cards into the fresh due list.
    public func buildContinuationRound(
        roundWrongLemmas: [String],
        accumulatedWrongLemmas: [String] = [],
        sessionGoodLemmas: Set<String> = [],
        scope: QuizScopeOptions = QuizScopeOptions(),
        roundLimit: Int = ReadingService.defaultQuizRoundLimit,
        maxCarryOver: Int = ReadingService.defaultQuizMaxCarryOverPerRound,
        maxExtendedPerRound: Int = ReadingService.defaultQuizMaxExtendedPerRound,
        maxHandedOffCramPerRound: Int = ReadingService.maxHandedOffCramPerDailyRound,
        now: Date = Date()
    ) throws -> QuizContinuationPlan {
        guard roundLimit > 0 else { return QuizContinuationPlan() }

        let allEntries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        var generalByLemma: [String: VocabEntry] = [:]
        generalByLemma.reserveCapacity(allEntries.count)
        for entry in allEntries where !entry.isProperNoun && entry.entryKind != .ignored {
            generalByLemma[entry.lemma.lowercased()] = entry
        }

        let normalizedRoundWrong = orderedUniqueLowercased(roundWrongLemmas)
        let roundWrongSet = Set(normalizedRoundWrong)
        let normalizedOverflowWrong = orderedUniqueLowercased(accumulatedWrongLemmas).filter { !roundWrongSet.contains($0) }

        let sortedRoundWrongEntries = normalizedRoundWrong
            .compactMap { generalByLemma[$0] }
            .sorted(by: Self.sortByDifficultyDescThenLemma)
        let sortedOverflowEntries = normalizedOverflowWrong
            .compactMap { generalByLemma[$0] }
            .sorted(by: Self.sortByDifficultyDescThenLemma)

        let carryCap = max(0, min(maxCarryOver, roundLimit))
        var carryOverEntries: [VocabEntry] = []
        var carryClusters: Set<String> = []
        var carryBlockedLemmas: Set<String> = []
        var carryLemmaSet: Set<String> = []

        func trySelectCarryOver(_ entry: VocabEntry) -> Bool {
            guard carryOverEntries.count < carryCap else { return false }
            let lemma = entry.lemma.lowercased()
            let cluster = parentClusterKey(for: entry)
            guard !carryLemmaSet.contains(lemma),
                  !carryBlockedLemmas.contains(lemma),
                  !carryClusters.contains(cluster),
                  !carryClusters.contains(lemma) else {
                return false
            }
            let rels = (try? userDB.fetchRelatedEntries(forEntryId: entry.id)) ?? []
            let relLemmas = Set(rels.filter { $0.relationType != .properCounterpart }.map { $0.entry.lemma.lowercased() })
            guard relLemmas.isDisjoint(with: carryLemmaSet) else {
                return false
            }

            carryOverEntries.append(entry)
            carryLemmaSet.insert(lemma)
            carryClusters.insert(cluster)
            carryClusters.insert(lemma)
            carryBlockedLemmas.formUnion(relLemmas)
            return true
        }

        for entry in sortedRoundWrongEntries {
            _ = trySelectCarryOver(entry)
        }
        for entry in sortedOverflowEntries {
            _ = trySelectCarryOver(entry)
        }

        let allWrongOrdered = (sortedRoundWrongEntries + sortedOverflowEntries).map { $0.lemma.lowercased() }
        let deferredWrongLemmas = allWrongOrdered.filter { !carryLemmaSet.contains($0) }

        // Exclude session-good lemmas AND all wrong lemmas (both selected carry-overs and deferred overflow)
        // from the fresh due pool so overflow wrong cards stay in the accumulated pool instead of leaking as fresh.
        var freshExclusions = Set(sessionGoodLemmas.map { $0.lowercased() })
        freshExclusions.formUnion(allWrongOrdered)

        let needFresh = max(0, roundLimit - carryOverEntries.count)
        let freshEntries = try selectQuizRoundEntries(
            entries: allEntries,
            scope: scope,
            limit: needFresh,
            maxExtendedPerRound: min(maxExtendedPerRound, needFresh),
            maxHandedOffCramPerRound: min(maxHandedOffCramPerRound, needFresh),
            excludingLemmas: freshExclusions,
            blockedClusters: carryClusters,
            blockedLemmas: carryBlockedLemmas,
            earlyPractice: false,
            now: now
        )

        let freshCards = try freshEntries.map { try makeQuizCard(for: $0, isAnchor: false) }
        let carryCards = try carryOverEntries.map { try makeQuizCard(for: $0, isAnchor: false) }

        let interleaved = Self.evenlyInterleave(carryCards, into: freshCards)

        return QuizContinuationPlan(
            cards: interleaved,
            carryOverLemmas: carryOverEntries.map(\.lemma),
            freshDueLemmas: freshEntries.map(\.lemma),
            deferredWrongLemmas: deferredWrongLemmas
        )
    }

    /// Builds the wrapup queue for unresolved wrong words, interleaving 1 familiar anchor card
    /// after every 2 wrong cards (when familiar anchor words from earlier in the session exist).
    public func buildWrapupQueue(
        wrongLemmas: [String],
        anchorLemmas: [String]
    ) throws -> [QuizCardItem] {
        let uniqueWrongs = orderedUniqueLowercased(wrongLemmas)
        guard !uniqueWrongs.isEmpty else { return [] }

        let allEntries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        var generalByLemma: [String: VocabEntry] = [:]
        for entry in allEntries where !entry.isProperNoun && entry.entryKind != .ignored {
            generalByLemma[entry.lemma.lowercased()] = entry
        }

        let wrongEntries = uniqueWrongs
            .compactMap { generalByLemma[$0] }
            .sorted(by: Self.sortByDifficultyDescThenLemma)
        guard !wrongEntries.isEmpty else { return [] }

        let wrongSet = Set(wrongEntries.map { $0.lemma.lowercased() })
        let anchorEntries = orderedUniqueLowercased(anchorLemmas)
            .filter { !wrongSet.contains($0) }
            .compactMap { generalByLemma[$0] }

        var queue: [QuizCardItem] = []
        queue.reserveCapacity(wrongEntries.count + anchorEntries.count)
        var anchorIdx = 0

        for (idx, wrongEntry) in wrongEntries.enumerated() {
            queue.append(try makeQuizCard(for: wrongEntry, isAnchor: false))
            if (idx + 1) % 2 == 0, anchorIdx < anchorEntries.count {
                queue.append(try makeQuizCard(for: anchorEntries[anchorIdx], isAnchor: true))
                anchorIdx += 1
            }
        }

        return queue
    }

    private static func sortByDifficultyDescThenLemma(_ lhs: VocabEntry, _ rhs: VocabEntry) -> Bool {
        if abs(lhs.fsrsDifficulty - rhs.fsrsDifficulty) > 1e-6 {
            return lhs.fsrsDifficulty > rhs.fsrsDifficulty
        }
        return lhs.lemma < rhs.lemma
    }

    private func orderedUniqueLowercased(_ items: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for raw in items {
            let norm = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !norm.isEmpty && seen.insert(norm).inserted {
                result.append(norm)
            }
        }
        return result
    }

    private static func evenlyInterleave(_ carry: [QuizCardItem], into base: [QuizCardItem]) -> [QuizCardItem] {
        guard !carry.isEmpty else { return base }
        guard !base.isEmpty else { return carry }

        var result = base
        let baseCount = base.count
        let carryCount = carry.count
        for (idx, item) in carry.enumerated() {
            let rawPos = Int(floor(Double(idx + 1) * Double(baseCount) / Double(carryCount + 1))) + idx
            let clampedPos = min(max(0, rawPos), result.count)
            result.insert(item, at: clampedPos)
        }
        return result
    }

    // MARK: - Internal Selection & Helpers

    func isActiveEntryDue(_ entry: VocabEntry, at now: Date) -> Bool {
        guard !entry.isProperNoun, entry.entryKind == .active else { return false }
        if let dueAt = entry.fsrsDueAt {
            return dueAt <= now
        }
        // Legacy Phase 1 active entries without fsrs_due_at: treat non-mastered entries as due.
        return entry.familiarity != .mastered
    }

    func isExtendedEntryEligible(_ entry: VocabEntry, at now: Date) -> Bool {
        guard !entry.isProperNoun, entry.entryKind.isExtended else { return false }
        if let dueAt = entry.fsrsDueAt {
            return dueAt <= now
        }
        return true
    }

    func retrievabilityScore(for entry: VocabEntry, at now: Date) -> Double {
        guard entry.fsrsStability > 0 else { return 0.0 }
        let elapsedDays: Double
        if let lastReview = entry.fsrsLastReviewAt {
            elapsedDays = max(0.0, now.timeIntervalSince(lastReview) / FSRSEngine.secondsPerDay)
        } else if let dueAt = entry.fsrsDueAt {
            let overdueDays = max(0.0, now.timeIntervalSince(dueAt) / FSRSEngine.secondsPerDay)
            elapsedDays = entry.fsrsStability + overdueDays
        } else {
            elapsedDays = max(0.0, now.timeIntervalSince(entry.updatedAt) / FSRSEngine.secondsPerDay)
        }
        return FSRSEngine.retrievability(elapsedDays: elapsedDays, stability: entry.fsrsStability)
    }

    func parentClusterKey(for entry: VocabEntry) -> String {
        if let source = entry.extendedSourceLemma?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !source.isEmpty {
            return source
        }
        return entry.lemma.lowercased()
    }

    func selectQuizRoundEntries(
        entries: [VocabEntry],
        scope: QuizScopeOptions,
        limit: Int,
        maxExtendedPerRound: Int,
        maxHandedOffCramPerRound: Int = ReadingService.maxHandedOffCramPerDailyRound,
        excludingLemmas: Set<String>,
        blockedClusters: Set<String>,
        blockedLemmas: Set<String>,
        earlyPractice: Bool,
        now: Date
    ) throws -> [VocabEntry] {
        guard limit > 0 else { return [] }
        let normalizedExclusions = Set(excludingLemmas.map { $0.lowercased() })

        let eligibleEntries = entries.filter { entry in
            !entry.isProperNoun && entry.entryKind != .ignored && !normalizedExclusions.contains(entry.lemma.lowercased())
        }
        let freqMap = referenceDictionary?.wordFreqs(forLemmas: eligibleEntries.map(\.lemma)) ?? [:]
        func freq(for entry: VocabEntry) -> Double {
            freqMap[entry.lemma.lowercased()] ?? -1.0
        }

        // 1. Active candidate pool
        let activeCandidates: [VocabEntry]
        if earlyPractice {
            activeCandidates = eligibleEntries
                .filter { $0.entryKind == .active && !isActiveEntryDue($0, at: now) }
                .sorted { lhs, rhs in
                    let lhsDue = lhs.fsrsDueAt ?? .distantFuture
                    let rhsDue = rhs.fsrsDueAt ?? .distantFuture
                    if lhsDue != rhsDue {
                        return lhsDue < rhsDue
                    }
                    let lhsFreq = freq(for: lhs)
                    let rhsFreq = freq(for: rhs)
                    if abs(lhsFreq - rhsFreq) > 1e-6 {
                        return lhsFreq > rhsFreq
                    }
                    return lhs.lemma < rhs.lemma
                }
        } else {
            activeCandidates = eligibleEntries
                .filter { $0.entryKind == .active && isActiveEntryDue($0, at: now) }
                .sorted { lhs, rhs in
                    let lhsR = retrievabilityScore(for: lhs, at: now)
                    let rhsR = retrievabilityScore(for: rhs, at: now)
                    if abs(lhsR - rhsR) > 1e-6 {
                        return lhsR > rhsR
                    }
                    let lhsFreq = freq(for: lhs)
                    let rhsFreq = freq(for: rhs)
                    if abs(lhsFreq - rhsFreq) > 1e-6 {
                        return lhsFreq > rhsFreq
                    }
                    return lhs.lemma < rhs.lemma
                }
        }

        // 2. Extended candidate pool (pos_family / related)
        let extendedCandidates: [VocabEntry] = eligibleEntries
            .filter { entry in
                guard isExtendedEntryEligible(entry, at: now) else { return false }
                if entry.entryKind == .posFamily && scope.includePosFamily { return true }
                if entry.entryKind == .related && scope.includeRelated { return true }
                return false
            }
            .sorted { lhs, rhs in
                let lhsFreq = freq(for: lhs)
                let rhsFreq = freq(for: rhs)
                if abs(lhsFreq - rhsFreq) > 1e-6 {
                    return lhsFreq > rhsFreq
                }
                if lhs.entryKind != rhs.entryKind {
                    return lhs.entryKind == .posFamily
                }
                return lhs.lemma < rhs.lemma
            }

        // 2b. Handed-off cram-staged candidate pool (daily review only, capped at 0–2 per session after dispersion, #53)
        let effectiveMaxCram = earlyPractice ? 0 : max(0, min(maxHandedOffCramPerRound, limit))
        let handedOffCramCandidates: [VocabEntry] = effectiveMaxCram == 0
            ? []
            : try handedOffCramEntries(from: entries, excludingLemmas: normalizedExclusions, now: now)

        // 3. Sibling-dispersed selection:
        //    Reserve up to 2 slots for handed-off cram-staged words and up to `maxExtendedPerRound` for extended words.
        var chosen: [VocabEntry] = []
        var chosenLemmas: Set<String> = normalizedExclusions
        var usedClusters: Set<String> = Set(blockedClusters.map { $0.lowercased() })
        var forbiddenLemmas: Set<String> = Set(blockedLemmas.map { $0.lowercased() })

        var relationCache: [String: Set<String>] = [:]
        func relatedSiblingLemmas(for entry: VocabEntry) -> Set<String> {
            if let cached = relationCache[entry.id] {
                return cached
            }
            let rels = (try? userDB.fetchRelatedEntries(forEntryId: entry.id)) ?? []
            let lemmas = Set(
                rels
                    .filter { $0.relationType != .properCounterpart }
                    .map { $0.entry.lemma.lowercased() }
            )
            relationCache[entry.id] = lemmas
            return lemmas
        }

        func canSelect(_ entry: VocabEntry) -> Bool {
            let lemma = entry.lemma.lowercased()
            guard !chosenLemmas.contains(lemma), !forbiddenLemmas.contains(lemma) else { return false }
            let cluster = parentClusterKey(for: entry)
            if usedClusters.contains(cluster) || usedClusters.contains(lemma) {
                return false
            }
            let rels = relatedSiblingLemmas(for: entry)
            if !rels.isDisjoint(with: chosenLemmas) {
                return false
            }
            return true
        }

        func commit(_ entry: VocabEntry) {
            let lemma = entry.lemma.lowercased()
            let cluster = parentClusterKey(for: entry)
            chosen.append(entry)
            chosenLemmas.insert(lemma)
            usedClusters.insert(cluster)
            usedClusters.insert(lemma)
            for relLemma in relatedSiblingLemmas(for: entry) {
                forbiddenLemmas.insert(relLemma)
            }
        }

        let effectiveMaxExt = max(0, min(maxExtendedPerRound, limit))
        let reservedCram = min(effectiveMaxCram, handedOffCramCandidates.count)
        let reservedExt = extendedCandidates.isEmpty ? 0 : min(effectiveMaxExt, min(extendedCandidates.count, max(0, limit - reservedCram)))
        let initialActiveTarget = max(0, limit - reservedExt - reservedCram)

        // Pass 1: Active priority up to initialActiveTarget
        for entry in activeCandidates {
            if chosen.count >= initialActiveTarget { break }
            if canSelect(entry) { commit(entry) }
        }

        // Pass 1b: Handed-off cram-staged entries (0–2 max per daily session, evaluating dispersion across full pool)
        var cramAdded = 0
        for entry in handedOffCramCandidates {
            if chosen.count >= limit || cramAdded >= effectiveMaxCram { break }
            if canSelect(entry) {
                commit(entry)
                cramAdded += 1
            }
        }

        // Pass 2: Extended words up to effectiveMaxExt
        var extendedAdded = 0
        for entry in extendedCandidates {
            if chosen.count >= limit || extendedAdded >= effectiveMaxExt { break }
            if canSelect(entry) {
                commit(entry)
                extendedAdded += 1
            }
        }

        // Pass 3: Remaining active words up to limit
        for entry in activeCandidates {
            if chosen.count >= limit { break }
            if canSelect(entry) { commit(entry) }
        }

        // Pass 4: Active exhausted (< limit - effectiveMaxExt); top up with remaining extended words
        for entry in extendedCandidates {
            if chosen.count >= limit { break }
            if canSelect(entry) {
                commit(entry)
                extendedAdded += 1
            }
        }

        return chosen
    }

    private func resolveQuizHintSentence(
        forLemma lemma: String,
        displayForm: String,
        dictionaryEntry: DictionaryEntry?
    ) throws -> QuizHintSentence? {
        if let firstSource = try findSourceSentences(forLemma: lemma).first {
            let cachedArticleZh = try? userDB.fetchTranslation(
                articleId: firstSource.articleId,
                focusIndex: firstSource.focusIndex
            )?.translatedZh
            let trimmedZh = cachedArticleZh?.trimmingCharacters(in: .whitespacesAndNewlines)
            return QuizHintSentence(
                sentence: firstSource.sentenceText,
                sourceLabel: "出處文章：\(firstSource.articleTitle)",
                isFromArticle: true,
                matchedSurfaceForms: firstSource.matchedSurfaceForms,
                translationZh: (trimmedZh?.isEmpty == false) ? trimmedZh : nil,
                articleId: firstSource.articleId,
                focusIndex: firstSource.focusIndex
            )
        }
        if let firstExample = dictionaryEntry?.examples.first,
           !firstExample.en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let zh = firstExample.zh.trimmingCharacters(in: .whitespacesAndNewlines)
            return QuizHintSentence(
                sentence: firstExample.en,
                sourceLabel: "離線詞典例句提示",
                isFromArticle: false,
                matchedSurfaceForms: [displayForm.isEmpty ? lemma : displayForm],
                translationZh: zh.isEmpty ? nil : zh
            )
        }
        return nil
    }
}
