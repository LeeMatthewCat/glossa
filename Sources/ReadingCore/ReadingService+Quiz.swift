import Foundation

// MARK: - Flashcard Quiz Scheduling & Anti-Bloat Selection (#36)

extension ReadingService {
    public static let defaultQuizRoundLimit: Int = 20
    public static let defaultQuizMaxExtendedPerRound: Int = 5

    /// Counts only due `active` vocabulary entries (`entry_kind == active && due <= now`).
    /// Extended (`pos_family` / `related`), proper nouns, and ignored words are excluded.
    public func dueActiveQuizCount(now: Date = Date()) throws -> Int {
        let entries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        return entries.reduce(0) { count, entry in
            guard !entry.isProperNoun, entry.entryKind == .active else { return count }
            return isActiveEntryDue(entry, at: now) ? count + 1 : count
        }
    }

    /// Computes summary metrics for the Quiz Home screen based on the currently checked scope options.
    public func quizHomeSummary(
        scope: QuizScopeOptions = QuizScopeOptions(),
        roundLimit: Int = ReadingService.defaultQuizRoundLimit,
        now: Date = Date()
    ) throws -> QuizHomeSummary {
        let entries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        let dueActive = entries.filter { !$0.isProperNoun && $0.entryKind == .active && isActiveEntryDue($0, at: now) }.count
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

        // 3. Sibling-dispersed 4-pass selection:
        //    Pass 1: Fill active words up to `limit - reservedExtended`
        //    Pass 2: Fill up to `maxExtendedPerRound` extended words
        //    Pass 3: Fill any remaining slots up to `limit` with remaining active words
        //    Pass 4: Only if active words could not fill up to `limit`, top up with remaining extended words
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
        let reservedExt = extendedCandidates.isEmpty ? 0 : min(effectiveMaxExt, extendedCandidates.count)
        let initialActiveTarget = max(0, limit - reservedExt)

        // Pass 1: Active priority up to initialActiveTarget
        for entry in activeCandidates {
            if chosen.count >= initialActiveTarget { break }
            if canSelect(entry) { commit(entry) }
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
            return QuizHintSentence(
                sentence: firstSource.sentenceText,
                sourceLabel: "出處文章：\(firstSource.articleTitle)",
                isFromArticle: true,
                matchedSurfaceForms: firstSource.matchedSurfaceForms,
                translationZh: nil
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
