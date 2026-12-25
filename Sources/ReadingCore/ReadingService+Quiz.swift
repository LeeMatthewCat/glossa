import Foundation

// MARK: - Flashcard Quiz Scheduling & Anti-Bloat Selection (#36)

extension ReadingService {
    public static let defaultQuizRoundLimit: Int = 20
    public static let defaultQuizMaxExtendedPerRound: Int = 5
    public static let defaultQuizMaxCarryOverPerRound: Int = 5

    /// Counts due `active` vocabulary entries plus handed-off cram-staged entries (capped at 0–2 per daily session),
    /// excluding words already quizzed in Root Quiz on the same local calendar day (#137).
    public func dueActiveQuizCount(now: Date = Date(), calendar: Calendar = .current) throws -> Int {
        let entries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        let rootReviewedToday = try dailyReviewedLemmas(channel: .rootQuiz, now: now, calendar: calendar)
        let activeDue = entries.reduce(0) { count, entry in
            (!entry.isProperNoun
             && entry.entryKind == .active
             && !rootReviewedToday.contains(entry.lemma.lowercased())
             && isActiveEntryDue(entry, at: now)) ? count + 1 : count
        }
        let handedOffCram = try handedOffCramEntries(from: entries, excludingLemmas: rootReviewedToday, now: now)
        return activeDue + min(Self.maxHandedOffCramPerDailyRound, handedOffCram.count)
    }

    /// Computes summary metrics for the Quiz Home screen based on the currently checked scope options.
    public func quizHomeSummary(
        scope: QuizScopeOptions = QuizScopeOptions(),
        roundLimit: Int = ReadingService.defaultQuizRoundLimit,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> QuizHomeSummary {
        let entries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        let rootReviewedToday = try dailyReviewedLemmas(channel: .rootQuiz, now: now, calendar: calendar)
        var dueActive = 0, posCount = 0, relCount = 0
        var eligibleLemmas: [String] = []
        eligibleLemmas.reserveCapacity(entries.count)
        for entry in entries where !entry.isProperNoun && entry.entryKind != .ignored {
            let norm = entry.lemma.lowercased()
            eligibleLemmas.append(entry.lemma)
            if rootReviewedToday.contains(norm) { continue }
            if entry.entryKind == .active && isActiveEntryDue(entry, at: now) { dueActive += 1 }
            else if entry.entryKind == .posFamily && isExtendedEntryEligible(entry, at: now) { posCount += 1 }
            else if entry.entryKind == .related && isExtendedEntryEligible(entry, at: now) { relCount += 1 }
        }

        let handedOffCram = try handedOffCramEntries(from: entries, excludingLemmas: rootReviewedToday, now: now)
        let freqMap = referenceDictionary?.wordFreqs(forLemmas: eligibleLemmas) ?? [:]
        let relationMap = try userDB.fetchAllNonProperRelationLemmaMap()

        let filteredEntries = entries.filter { !rootReviewedToday.contains($0.lemma.lowercased()) }
        let nextRound = try selectQuizRoundEntries(
            entries: filteredEntries, scope: scope, limit: roundLimit,
            maxExtendedPerRound: Self.defaultQuizMaxExtendedPerRound,
            excludingLemmas: [], blockedClusters: [], blockedLemmas: [],
            earlyPractice: false, now: now,
            precomputedFreqMap: freqMap, precomputedRelationMap: relationMap, precomputedHandedOffCram: handedOffCram
        )
        let earlyRound = try selectQuizRoundEntries(
            entries: entries, scope: scope, limit: roundLimit,
            maxExtendedPerRound: Self.defaultQuizMaxExtendedPerRound,
            excludingLemmas: [], blockedClusters: [], blockedLemmas: [],
            earlyPractice: true, now: now,
            precomputedFreqMap: freqMap, precomputedRelationMap: relationMap, precomputedHandedOffCram: []
        )

        try? userDB.purgeExpiredFormalQuizSessions(now: now)
        let activeSessions = (try? userDB.fetchActiveFormalQuizSessions(now: now)) ?? []
        let existingTagKeys = Set(((try? userDB.fetchTagsWithCounts()) ?? []).map {
            FormalQuizSessionRecord.tagCramSessionKey(tagName: $0.name)
        })
        let dailySession = activeSessions.first {
            $0.kind == .daily && $0.sessionKey == FormalQuizSessionRecord.dailySessionKey && !$0.remainingSlots.isEmpty
        }
        let tagSessions = activeSessions.filter {
            $0.kind == .tagCram && !$0.remainingSlots.isEmpty && existingTagKeys.contains($0.sessionKey)
        }

        return QuizHomeSummary(
            dueActiveCount: dueActive,
            handedOffCramCount: min(Self.maxHandedOffCramPerDailyRound, handedOffCram.count),
            posFamilyAvailableCount: posCount,
            relatedAvailableCount: relCount,
            nextRoundCount: nextRound.count,
            earlyPracticeAvailableCount: earlyRound.count,
            inProgressDailySession: dailySession,
            inProgressTagCramSessions: tagSessions
        )
    }

    // MARK: - Formal Quiz Unfinished Session Persistence & Cross-Midnight Grace (#160)

    /// Saves an unfinished Daily Quiz (`字卡測驗`) session with expiry `max(endOfLocalDay, exitedAt + 1 hour)`.
    @discardableResult
    public func saveUnfinishedDailyQuizSession(
        isEarlyPractice: Bool,
        stage: QuizStage,
        scope: QuizScopeOptions,
        roundNumber: Int,
        totalCount: Int,
        answeredCount: Int,
        againCount: Int,
        goodCount: Int,
        totalReviewed: Int,
        handedOffCramCount: Int,
        remainingSlots: [FormalQuizRemainingSlot],
        roundWrongLemmas: [String],
        accumulatedWrongLemmas: [String],
        sessionGoodLemmas: [String],
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> FormalQuizSessionRecord {
        let (expiresAt, _) = QuizSessionExpiryPolicy.computeExpiry(exitedAt: now, calendar: calendar)
        let record = FormalQuizSessionRecord(
            sessionKey: FormalQuizSessionRecord.dailySessionKey,
            kind: .daily,
            tagName: nil,
            isEarlyPractice: isEarlyPractice,
            stage: stage == .wrapup ? .wrapup : .card,
            scope: scope,
            roundNumber: max(1, roundNumber),
            totalCount: totalCount,
            answeredCount: answeredCount,
            againCount: againCount,
            goodCount: goodCount,
            totalReviewed: totalReviewed,
            handedOffCramCount: handedOffCramCount,
            remainingSlots: remainingSlots,
            roundWrongLemmas: roundWrongLemmas,
            accumulatedWrongLemmas: accumulatedWrongLemmas,
            sessionGoodLemmas: sessionGoodLemmas,
            expiresAt: expiresAt,
            createdAt: now,
            updatedAt: now
        )
        return try userDB.upsertFormalQuizSession(record)
    }

    /// Saves an unfinished Tag Cram Quiz (`標籤刷題`) session with expiry `max(endOfLocalDay, exitedAt + 1 hour)`.
    @discardableResult
    public func saveUnfinishedTagCramQuizSession(
        tagName: String,
        totalCount: Int,
        answeredCount: Int,
        againCount: Int,
        goodCount: Int,
        remainingSlots: [FormalQuizRemainingSlot],
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> FormalQuizSessionRecord {
        let normalizedTag = Self.normalizeTagName(tagName)
        let key = FormalQuizSessionRecord.tagCramSessionKey(tagName: normalizedTag)
        let (expiresAt, _) = QuizSessionExpiryPolicy.computeExpiry(exitedAt: now, calendar: calendar)
        let record = FormalQuizSessionRecord(
            sessionKey: key,
            kind: .tagCram,
            tagName: normalizedTag,
            isEarlyPractice: false,
            stage: .card,
            scope: .init(),
            roundNumber: 1,
            totalCount: totalCount,
            answeredCount: answeredCount,
            againCount: againCount,
            goodCount: goodCount,
            totalReviewed: answeredCount,
            handedOffCramCount: 0,
            remainingSlots: remainingSlots,
            roundWrongLemmas: [],
            accumulatedWrongLemmas: [],
            sessionGoodLemmas: [],
            expiresAt: expiresAt,
            createdAt: now,
            updatedAt: now
        )
        return try userDB.upsertFormalQuizSession(record)
    }

    /// Purges expired formal quiz sessions and returns all currently valid sessions.
    public func activeFormalQuizSessions(now: Date = Date()) throws -> [FormalQuizSessionRecord] {
        try userDB.purgeExpiredFormalQuizSessions(now: now)
        return try userDB.fetchActiveFormalQuizSessions(now: now)
    }

    /// Loads an active unfinished Daily Quiz or Tag Cram session and hydrates its remaining cards.
    /// Automatically cleans up expired or empty sessions without throwing, and enforces same-day Root Quiz dedup for Daily Quiz.
    public func resumeFormalQuizSession(
        sessionKey: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> (session: FormalQuizSessionRecord, cards: [QuizCardItem])? {
        try userDB.purgeExpiredFormalQuizSessions(now: now)
        guard let session = try userDB.fetchFormalQuizSession(sessionKey: sessionKey, now: now),
              !session.remainingSlots.isEmpty else {
            return nil
        }

        let entriesByLemma: [String: VocabEntry]
        let rootReviewedToday: Set<String>
        switch session.kind {
        case .daily:
            rootReviewedToday = session.isEarlyPractice
                ? []
                : (try dailyReviewedLemmas(channel: .rootQuiz, now: now, calendar: calendar))
            let uniqueLemmas = Array(Set(session.remainingSlots.map { $0.lemma.lowercased() }))
            let fetched = try userDB.fetchVocabEntries(forLemmas: uniqueLemmas)
                .filter { !$0.isProperNoun && $0.entryKind != .ignored }
            entriesByLemma = Dictionary(
                fetched.map { ($0.lemma.lowercased(), $0) },
                uniquingKeysWith: { first, _ in first }
            )
        case .tagCram:
            rootReviewedToday = []
            guard let tagName = session.tagName, !tagName.isEmpty else {
                try? userDB.deleteFormalQuizSession(sessionKey: sessionKey)
                return nil
            }
            let tagged = try userDB.fetchVocabEntries(forTagName: tagName)
                .filter { !$0.isProperNoun && $0.entryKind != .ignored }
            entriesByLemma = Dictionary(
                tagged.map { ($0.lemma.lowercased(), $0) },
                uniquingKeysWith: { first, _ in first }
            )
        }

        let pairs: [(entry: VocabEntry, isAnchor: Bool)] = session.remainingSlots.compactMap { slot in
            let norm = slot.lemma.lowercased()
            if !rootReviewedToday.isEmpty && rootReviewedToday.contains(norm) {
                return nil
            }
            guard let entry = entriesByLemma[norm] else { return nil }
            return (entry, slot.isAnchor)
        }
        guard !pairs.isEmpty else {
            try? userDB.deleteFormalQuizSession(sessionKey: sessionKey)
            return nil
        }

        let cards = try makeQuizCards(for: pairs)
        return (session, cards)
    }

    public func deleteFormalQuizSession(sessionKey: String) throws {
        try userDB.deleteFormalQuizSession(sessionKey: sessionKey)
    }

    public func buildQuizRound(
        scope: QuizScopeOptions = QuizScopeOptions(),
        limit: Int = ReadingService.defaultQuizRoundLimit,
        maxExtendedPerRound: Int = ReadingService.defaultQuizMaxExtendedPerRound,
        excludingLemmas: Set<String> = [],
        blockedClusters: Set<String> = [],
        blockedLemmas: Set<String> = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> [QuizCardItem] {
        try buildStandardRound(
            scope: scope, limit: limit, maxExtendedPerRound: maxExtendedPerRound,
            excludingLemmas: excludingLemmas, blockedClusters: blockedClusters,
            blockedLemmas: blockedLemmas, earlyPractice: false, now: now, calendar: calendar
        )
    }

    public func buildEarlyPracticeRound(
        scope: QuizScopeOptions = QuizScopeOptions(),
        limit: Int = ReadingService.defaultQuizRoundLimit,
        maxExtendedPerRound: Int = ReadingService.defaultQuizMaxExtendedPerRound,
        excludingLemmas: Set<String> = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> [QuizCardItem] {
        try buildStandardRound(
            scope: scope, limit: limit, maxExtendedPerRound: maxExtendedPerRound,
            excludingLemmas: excludingLemmas, blockedClusters: [], blockedLemmas: [],
            earlyPractice: true, now: now, calendar: calendar
        )
    }

    private func buildStandardRound(
        scope: QuizScopeOptions,
        limit: Int,
        maxExtendedPerRound: Int,
        excludingLemmas: Set<String>,
        blockedClusters: Set<String>,
        blockedLemmas: Set<String>,
        earlyPractice: Bool,
        now: Date,
        calendar: Calendar
    ) throws -> [QuizCardItem] {
        let allEntries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        let entries: [VocabEntry]
        if !earlyPractice {
            let rootReviewedToday = try dailyReviewedLemmas(channel: .rootQuiz, now: now, calendar: calendar)
            entries = rootReviewedToday.isEmpty
                ? allEntries
                : allEntries.filter { !rootReviewedToday.contains($0.lemma.lowercased()) }
        } else {
            entries = allEntries
        }
        let selected = try selectQuizRoundEntries(
            entries: entries, scope: scope, limit: limit, maxExtendedPerRound: maxExtendedPerRound,
            excludingLemmas: excludingLemmas, blockedClusters: blockedClusters,
            blockedLemmas: blockedLemmas, earlyPractice: earlyPractice, now: now
        )
        return try makeQuizCards(for: selected.map { ($0, false) })
    }

    /// Hydrates a single `VocabEntry` into a display-ready `QuizCardItem`.
    public func makeQuizCard(for entry: VocabEntry, isAnchor: Bool = false) throws -> QuizCardItem {
        try makeQuizCards(for: [(entry, isAnchor)]).first!
    }

    /// Batch-hydrates quiz cards using chunked dictionary/fallback lookups, cached corpus index, and a single translation batch query.
    func makeQuizCards(for pairs: [(entry: VocabEntry, isAnchor: Bool)]) throws -> [QuizCardItem] {
        guard !pairs.isEmpty else { return [] }
        let lemmas = pairs.map { $0.entry.lemma.lowercased() }
        let refMap = referenceDictionary?.entries(forLemmas: lemmas) ?? [:]
        let fbMap = try userDB.fetchFallbackEntries(forLemmas: lemmas)

        var firstSources: [SourceSentenceMatch?] = []
        firstSources.reserveCapacity(pairs.count)
        var neededArticleIds: Set<String> = []

        for (entry, _) in pairs {
            let match = try findSourceSentences(forLemma: entry.lemma.lowercased()).first
            firstSources.append(match)
            if let match { neededArticleIds.insert(match.articleId) }
        }

        let translationMap = neededArticleIds.isEmpty
            ? [:]
            : try userDB.fetchTranslationTexts(forArticleIds: neededArticleIds)

        var cards: [QuizCardItem] = []
        cards.reserveCapacity(pairs.count)
        for (idx, (entry, isAnchor)) in pairs.enumerated() {
            let normalized = entry.lemma.lowercased()
            let dictEntry = mergeDictionaryEntry(reference: refMap[normalized], fallback: fbMap[normalized])
            let hint: QuizHintSentence?
            if let firstSource = firstSources[idx] {
                let cachedZh = translationMap[firstSource.articleId]?[firstSource.focusIndex]
                hint = QuizHintSentence(
                    sentence: firstSource.sentenceText,
                    sourceLabel: "出處文章：\(firstSource.articleTitle)",
                    isFromArticle: true,
                    matchedSurfaceForms: firstSource.matchedSurfaceForms,
                    translationZh: cachedZh,
                    articleId: firstSource.articleId,
                    focusIndex: firstSource.focusIndex
                )
            } else if let firstExample = dictEntry?.examples.first,
                      !firstExample.en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let zh = firstExample.zh.trimmingCharacters(in: .whitespacesAndNewlines)
                hint = QuizHintSentence(
                    sentence: firstExample.en,
                    sourceLabel: "離線詞典例句提示",
                    isFromArticle: false,
                    matchedSurfaceForms: [entry.displayForm.isEmpty ? normalized : entry.displayForm],
                    translationZh: zh.isEmpty ? nil : zh
                )
            } else {
                hint = nil
            }
            let rootCtx: (breakdown: WordRootBreakdown?, masteredAnchors: [SavedRootCognateItem]) =
                (try? quizBackRootContext(forLemma: normalized)) ?? (breakdown: nil, masteredAnchors: [])
            cards.append(
                QuizCardItem(
                    entry: entry,
                    dictionaryEntry: dictEntry,
                    hintSentence: hint,
                    isAnchor: isAnchor,
                    wordRootBreakdown: rootCtx.breakdown,
                    masteredRootAnchors: rootCtx.masteredAnchors
                )
            )
        }
        return cards
    }

    public func previewExtendedIntervalLabel(
        for rating: ExtendedInitialRating,
        desiredRetention: Double? = nil
    ) -> String {
        switch rating {
        case .unknown: return "進收尾 · 明天到期"
        case .learning: return "1～3 天後"
        case .mastered: return "30 天後"
        }
    }

    public func previewQuizIntervalLabel(
        for card: QuizCardItem,
        rating: FSRSRating,
        failedToday: Bool,
        desiredRetention: Double? = nil,
        now: Date = Date()
    ) -> String {
        if card.isAnchor && rating == .good { return "熟詞陪考（不變動排程）" }
        if rating == .again { return "留待重考" }
        if failedToday { return "1 天後驗證" }
        let retention = desiredRetention ?? ((try? cachedPreferences().desiredRetention) ?? FSRSEngine.defaultDesiredRetention)
        let outcome = FSRSEngine.review(
            card: FSRSCardState(entry: card.entry), rating: .good, desiredRetention: retention, failedToday: false, now: now
        )
        return "\(max(1, Int(outcome.intervalDays.rounded()))) 天後"
    }

    // MARK: - Round 2+ Continuation & Wrong-Card Wrapup (#37)

    public func buildContinuationRound(
        roundWrongLemmas: [String],
        accumulatedWrongLemmas: [String] = [],
        sessionGoodLemmas: Set<String> = [],
        scope: QuizScopeOptions = QuizScopeOptions(),
        roundLimit: Int = ReadingService.defaultQuizRoundLimit,
        maxCarryOver: Int = ReadingService.defaultQuizMaxCarryOverPerRound,
        maxExtendedPerRound: Int = ReadingService.defaultQuizMaxExtendedPerRound,
        maxHandedOffCramPerRound: Int = ReadingService.maxHandedOffCramPerDailyRound,
        now: Date = Date(),
        calendar: Calendar = .current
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

        let sortedRoundWrongEntries = normalizedRoundWrong.compactMap { generalByLemma[$0] }.sorted(by: Self.sortByDifficultyDescThenLemma)
        let sortedOverflowEntries = normalizedOverflowWrong.compactMap { generalByLemma[$0] }.sorted(by: Self.sortByDifficultyDescThenLemma)
        let relationMap = try userDB.fetchAllNonProperRelationLemmaMap()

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
                  !carryClusters.contains(lemma) else { return false }
            let relLemmas = relationMap[entry.id] ?? []
            guard relLemmas.isDisjoint(with: carryLemmaSet) else { return false }

            carryOverEntries.append(entry)
            carryLemmaSet.insert(lemma)
            carryClusters.insert(cluster)
            carryClusters.insert(lemma)
            carryBlockedLemmas.formUnion(relLemmas)
            return true
        }

        for entry in sortedRoundWrongEntries { _ = trySelectCarryOver(entry) }
        for entry in sortedOverflowEntries { _ = trySelectCarryOver(entry) }

        let allWrongOrdered = (sortedRoundWrongEntries + sortedOverflowEntries).map { $0.lemma.lowercased() }
        let deferredWrongLemmas = allWrongOrdered.filter { !carryLemmaSet.contains($0) }

        let freshExclusions = Set(sessionGoodLemmas.map { $0.lowercased() }).union(allWrongOrdered)
        let rootReviewedToday = try dailyReviewedLemmas(channel: .rootQuiz, now: now, calendar: calendar)
        let eligibleFreshPool = rootReviewedToday.isEmpty
            ? allEntries
            : allEntries.filter { !rootReviewedToday.contains($0.lemma.lowercased()) }

        let needFresh = max(0, roundLimit - carryOverEntries.count)
        let freshEntries = try selectQuizRoundEntries(
            entries: eligibleFreshPool, scope: scope, limit: needFresh,
            maxExtendedPerRound: min(maxExtendedPerRound, needFresh),
            maxHandedOffCramPerRound: min(maxHandedOffCramPerRound, needFresh),
            excludingLemmas: freshExclusions, blockedClusters: carryClusters,
            blockedLemmas: carryBlockedLemmas, earlyPractice: false, now: now,
            precomputedRelationMap: relationMap
        )

        let allHydrated = try makeQuizCards(for: (freshEntries + carryOverEntries).map { ($0, false) })
        let freshCards = Array(allHydrated.prefix(freshEntries.count))
        let carryCards = Array(allHydrated.dropFirst(freshEntries.count))
        let interleaved = Self.evenlyInterleave(carryCards, into: freshCards)
        let finalCards: [QuizCardItem] = {
            if let refDict = referenceDictionary, refDict.supportsWordRoots, interleaved.count > 1 {
                return DailyQuizRootSpacer.spaceByRoot(interleaved) { card in
                    card.wordRootBreakdown?.primaryRoot.rootId
                        ?? refDict.wordRootBreakdown(forLemma: card.lemma)?.primaryRoot.rootId
                }
            }
            return interleaved
        }()

        return QuizContinuationPlan(
            cards: finalCards,
            carryOverLemmas: carryOverEntries.map(\.lemma),
            freshDueLemmas: freshEntries.map(\.lemma),
            deferredWrongLemmas: deferredWrongLemmas
        )
    }

    public func buildWrapupQueue(wrongLemmas: [String], anchorLemmas: [String]) throws -> [QuizCardItem] {
        let uniqueWrongs = orderedUniqueLowercased(wrongLemmas)
        guard !uniqueWrongs.isEmpty else { return [] }

        let allEntries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        var generalByLemma: [String: VocabEntry] = [:]
        for entry in allEntries where !entry.isProperNoun && entry.entryKind != .ignored {
            generalByLemma[entry.lemma.lowercased()] = entry
        }

        let wrongEntries = uniqueWrongs.compactMap { generalByLemma[$0] }.sorted(by: Self.sortByDifficultyDescThenLemma)
        guard !wrongEntries.isEmpty else { return [] }

        let wrongSet = Set(wrongEntries.map { $0.lemma.lowercased() })
        let anchorEntries = orderedUniqueLowercased(anchorLemmas).filter { !wrongSet.contains($0) }.compactMap { generalByLemma[$0] }

        var orderedPairs: [(VocabEntry, Bool)] = []
        orderedPairs.reserveCapacity(wrongEntries.count + anchorEntries.count)
        var anchorIdx = 0
        for (idx, wrongEntry) in wrongEntries.enumerated() {
            orderedPairs.append((wrongEntry, false))
            if (idx + 1) % 2 == 0, anchorIdx < anchorEntries.count {
                orderedPairs.append((anchorEntries[anchorIdx], true))
                anchorIdx += 1
            }
        }
        return try makeQuizCards(for: orderedPairs)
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
            if !norm.isEmpty && seen.insert(norm).inserted { result.append(norm) }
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
            result.insert(item, at: min(max(0, rawPos), result.count))
        }
        return result
    }

    // MARK: - Internal Selection & Helpers

    func isActiveEntryDue(_ entry: VocabEntry, at now: Date) -> Bool {
        guard !entry.isProperNoun, entry.entryKind == .active else { return false }
        if let dueAt = entry.fsrsDueAt { return dueAt <= now }
        return entry.familiarity != .mastered
    }

    func isExtendedEntryEligible(_ entry: VocabEntry, at now: Date) -> Bool {
        guard !entry.isProperNoun, entry.entryKind.isExtended else { return false }
        if let dueAt = entry.fsrsDueAt { return dueAt <= now }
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
        if let source = entry.extendedSourceLemma?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !source.isEmpty {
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
        now: Date,
        precomputedFreqMap: [String: Double]? = nil,
        precomputedRelationMap: [String: Set<String>]? = nil,
        precomputedHandedOffCram: [VocabEntry]? = nil
    ) throws -> [VocabEntry] {
        guard limit > 0 else { return [] }
        let normalizedExclusions = Set(excludingLemmas.map { $0.lowercased() })

        let eligibleEntries = entries.filter { entry in
            !entry.isProperNoun && entry.entryKind != .ignored && !normalizedExclusions.contains(entry.lemma.lowercased())
        }
        let freqMap = precomputedFreqMap ?? (referenceDictionary?.wordFreqs(forLemmas: eligibleEntries.map(\.lemma)) ?? [:])
        let relationMap = try precomputedRelationMap ?? userDB.fetchAllNonProperRelationLemmaMap()

        // 1. Active candidate pool (Schwartzian precomputed sort keys)
        let activeCandidates: [VocabEntry]
        if earlyPractice {
            activeCandidates = eligibleEntries
                .filter { $0.entryKind == .active && !isActiveEntryDue($0, at: now) }
                .map { ($0, $0.fsrsDueAt ?? .distantFuture, freqMap[$0.lemma.lowercased()] ?? -1.0) }
                .sorted { lhs, rhs in
                    if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
                    if abs(lhs.2 - rhs.2) > 1e-6 { return lhs.2 > rhs.2 }
                    return lhs.0.lemma < rhs.0.lemma
                }
                .map(\.0)
        } else {
            activeCandidates = eligibleEntries
                .filter { $0.entryKind == .active && isActiveEntryDue($0, at: now) }
                .map { ($0, retrievabilityScore(for: $0, at: now), freqMap[$0.lemma.lowercased()] ?? -1.0) }
                .sorted { lhs, rhs in
                    if abs(lhs.1 - rhs.1) > 1e-6 { return lhs.1 > rhs.1 }
                    if abs(lhs.2 - rhs.2) > 1e-6 { return lhs.2 > rhs.2 }
                    return lhs.0.lemma < rhs.0.lemma
                }
                .map(\.0)
        }

        // 2. Extended candidate pool
        let extendedCandidates: [VocabEntry] = eligibleEntries
            .filter { entry in
                guard isExtendedEntryEligible(entry, at: now) else { return false }
                return (entry.entryKind == .posFamily && scope.includePosFamily)
                    || (entry.entryKind == .related && scope.includeRelated)
            }
            .map { ($0, freqMap[$0.lemma.lowercased()] ?? -1.0) }
            .sorted { lhs, rhs in
                if abs(lhs.1 - rhs.1) > 1e-6 { return lhs.1 > rhs.1 }
                if lhs.0.entryKind != rhs.0.entryKind { return lhs.0.entryKind == .posFamily }
                return lhs.0.lemma < rhs.0.lemma
            }
            .map(\.0)

        // 2b. Handed-off cram-staged candidate pool
        let effectiveMaxCram = earlyPractice ? 0 : max(0, min(maxHandedOffCramPerRound, limit))
        let handedOffCramCandidates: [VocabEntry]
        if effectiveMaxCram == 0 {
            handedOffCramCandidates = []
        } else if let precomputed = precomputedHandedOffCram {
            handedOffCramCandidates = normalizedExclusions.isEmpty
                ? precomputed
                : precomputed.filter { !normalizedExclusions.contains($0.lemma.lowercased()) }
        } else {
            handedOffCramCandidates = try handedOffCramEntries(from: entries, excludingLemmas: normalizedExclusions, now: now)
        }

        // 3. Sibling-dispersed selection using single-query relationMap
        var chosen: [VocabEntry] = []
        var chosenLemmas: Set<String> = normalizedExclusions
        var usedClusters: Set<String> = Set(blockedClusters.map { $0.lowercased() })
        var forbiddenLemmas: Set<String> = Set(blockedLemmas.map { $0.lowercased() })

        func canSelect(_ entry: VocabEntry) -> Bool {
            let lemma = entry.lemma.lowercased()
            guard !chosenLemmas.contains(lemma), !forbiddenLemmas.contains(lemma) else { return false }
            let cluster = parentClusterKey(for: entry)
            if usedClusters.contains(cluster) || usedClusters.contains(lemma) { return false }
            if let rels = relationMap[entry.id], !rels.isDisjoint(with: chosenLemmas) { return false }
            return true
        }

        func commit(_ entry: VocabEntry) {
            let lemma = entry.lemma.lowercased()
            chosen.append(entry)
            chosenLemmas.insert(lemma)
            usedClusters.insert(parentClusterKey(for: entry))
            usedClusters.insert(lemma)
            if let rels = relationMap[entry.id] { forbiddenLemmas.formUnion(rels) }
        }

        let effectiveMaxExt = max(0, min(maxExtendedPerRound, limit))
        let reservedCram = min(effectiveMaxCram, handedOffCramCandidates.count)
        let reservedExt = extendedCandidates.isEmpty ? 0 : min(effectiveMaxExt, min(extendedCandidates.count, max(0, limit - reservedCram)))
        let initialActiveTarget = max(0, limit - reservedExt - reservedCram)

        for entry in activeCandidates {
            if chosen.count >= initialActiveTarget { break }
            if canSelect(entry) { commit(entry) }
        }
        var cramAdded = 0
        for entry in handedOffCramCandidates {
            if chosen.count >= limit || cramAdded >= effectiveMaxCram { break }
            if canSelect(entry) { commit(entry); cramAdded += 1 }
        }
        var extendedAdded = 0
        for entry in extendedCandidates {
            if chosen.count >= limit || extendedAdded >= effectiveMaxExt { break }
            if canSelect(entry) { commit(entry); extendedAdded += 1 }
        }
        for entry in activeCandidates {
            if chosen.count >= limit { break }
            if canSelect(entry) { commit(entry) }
        }
        for entry in extendedCandidates {
            if chosen.count >= limit { break }
            if canSelect(entry) { commit(entry); extendedAdded += 1 }
        }
        if let refDict = referenceDictionary, refDict.supportsWordRoots, chosen.count > 1 {
            return DailyQuizRootSpacer.spaceByRoot(chosen) { entry in
                refDict.wordRootBreakdown(forLemma: entry.lemma)?.primaryRoot.rootId
            }
        }
        return chosen
    }
}
