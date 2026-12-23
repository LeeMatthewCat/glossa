import Foundation

// MARK: - Daily Quiz Same-Root Anti-Clustering Spacer (Phase 6-2.6, ADR-0012, #140)

public enum DailyQuizRootSpacer {
    /// Target minimum index distance between two cards sharing the same root in a daily round (8–10 cards apart).
    public static let defaultMinSpacing: Int = 9

    /// Reorders `items` to keep items sharing the same non-nil root key at least `minSpacing` slots apart
    /// whenever possible. When the pool is too small or concentrated to meet `minSpacing`, maximizes distance
    /// gracefully while guaranteeing every input item is emitted exactly once in O(N²) time.
    public static func spaceByRoot<T>(
        _ items: [T],
        minSpacing: Int = defaultMinSpacing,
        rootKey: (T) -> String?
    ) -> [T] {
        guard items.count > 1, minSpacing > 1 else { return items }

        var remaining: [(item: T, key: String?)] = items.map { ($0, rootKey($0)) }
        var result: [T] = []
        result.reserveCapacity(items.count)
        var lastIndexByKey: [String: Int] = [:]

        for pos in 0..<items.count {
            var chosenIndex: Int? = nil
            for (idx, candidate) in remaining.enumerated() {
                guard let key = candidate.key, let lastPos = lastIndexByKey[key] else {
                    chosenIndex = idx
                    break
                }
                if (pos - lastPos) >= minSpacing {
                    chosenIndex = idx
                    break
                }
            }

            if chosenIndex == nil {
                // Pool too small/dense to satisfy full `minSpacing`: pick the candidate farthest from its last occurrence.
                var bestIdx = 0
                var bestDistance = -1
                for (idx, candidate) in remaining.enumerated() {
                    let distance: Int
                    if let key = candidate.key, let lastPos = lastIndexByKey[key] {
                        distance = pos - lastPos
                    } else {
                        distance = Int.max
                    }
                    if distance > bestDistance {
                        bestDistance = distance
                        bestIdx = idx
                    }
                }
                chosenIndex = bestIdx
            }

            let picked = remaining.remove(at: chosenIndex!)
            result.append(picked.item)
            if let key = picked.key {
                lastIndexByKey[key] = pos
            }
        }

        return result
    }
}

// MARK: - Root Quiz Session Expiry & Midnight +1 Hour Grace Policy (Phase 6-2.5, ADR-0012, #139)

public enum RootQuizSessionPolicy {
    public static let midnightGraceSeconds: TimeInterval = 3_600

    /// Computes unfinished root-quiz session retention deadline: `max(endOfLocalDay, exitedAt + 1 hour)`.
    /// Returns `isMidnightGraceActive = true` when exiting within 1 hour of midnight (e.g. `23:49 -> 00:49`).
    public static func computeExpiry(
        exitedAt: Date,
        calendar: Calendar = .current
    ) -> (expiresAt: Date, isMidnightGraceActive: Bool) {
        let startOfDay = calendar.startOfDay(for: exitedAt)
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay)
            ?? exitedAt.addingTimeInterval(midnightGraceSeconds)
        let graceDeadline = exitedAt.addingTimeInterval(midnightGraceSeconds)
        if graceDeadline > endOfDay {
            return (graceDeadline, true)
        }
        return (endOfDay, false)
    }

    public static func formatClockHHmm(_ date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
    }

    /// Returns true when `expiresAt` extends strictly past the end of `savedAt`'s local calendar day
    /// (handles `23:00:01 -> 00:00:01` as well as `23:49 -> 00:49` cleanly without minute heuristics).
    public static func isMidnightGrace(
        savedAt: Date,
        expiresAt: Date,
        calendar: Calendar = .current
    ) -> Bool {
        let startOfDay = calendar.startOfDay(for: savedAt)
        guard let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else {
            return false
        }
        return expiresAt > endOfDay
    }
}

// MARK: - Root Quiz Engine, Dynamic Scope & Bidirectional Daily Dedup (Phase 6-2.4, ADR-0012, #137)

extension ReadingService {
    /// Formats `date` into a local calendar day key (`yyyy-MM-dd`) using the supplied injectable calendar.
    public static func localDayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    public func recordDailyQuizReviewLog(
        lemma: String,
        channel: DailyQuizReviewChannel,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws {
        let dayKey = Self.localDayKey(for: now, calendar: calendar)
        try userDB.recordDailyQuizReview(dayKey: dayKey, lemma: lemma, channel: channel, now: now)
    }

    public func deleteDailyQuizReviewLog(
        lemma: String,
        channel: DailyQuizReviewChannel,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws {
        let dayKey = Self.localDayKey(for: now, calendar: calendar)
        try userDB.deleteDailyQuizReview(dayKey: dayKey, lemma: lemma, channel: channel)
    }

    public func dailyReviewedLemmas(
        channel: DailyQuizReviewChannel,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> Set<String> {
        let dayKey = Self.localDayKey(for: now, calendar: calendar)
        return try userDB.fetchDailyReviewedLemmas(dayKey: dayKey, channel: channel)
    }

    /// Builds the Quiz Home "字根測驗" section summary:
    /// - Active non-expired unfinished root quiz sessions
    /// - Unlocked roots (with same-day daily-quiz exclusions counted)
    /// - Locked roots (in-progress roots first, then top high-frequency locked roots up to `lockedPreviewLimit`)
    public func rootQuizHomeSummary(
        lockedPreviewLimit: Int = 3,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> RootQuizHomeSummary {
        guard let refDict = referenceDictionary, refDict.supportsWordRoots else {
            return RootQuizHomeSummary()
        }

        let dayKey = Self.localDayKey(for: now, calendar: calendar)
        let reviewedInDailyToday = try userDB.fetchDailyReviewedLemmas(dayKey: dayKey, channel: .daily)
        let reviewedInRootQuizToday = try userDB.fetchDailyReviewedLemmas(dayKey: dayKey, channel: .rootQuiz)
        let sessions = try userDB.fetchActiveRootQuizSessions(now: now)

        let catalog = refDict.rootLibraryCatalog()
        guard !catalog.isEmpty else {
            return RootQuizHomeSummary(
                inProgressSessions: sessions,
                unlockedRoots: [],
                lockedRoots: [],
                dailyExcludedByRootQuizCount: reviewedInRootQuizToday.count
            )
        }

        let userEntries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        var activeByLemma: [String: VocabEntry] = [:]
        activeByLemma.reserveCapacity(userEntries.count)
        for entry in userEntries where !entry.isProperNoun && entry.entryKind == .active {
            activeByLemma[entry.lemma.lowercased()] = entry
        }
        let progressMap = try userDB.fetchAllRootBrowseProgress()

        var unlocked: [RootQuizDeckItem] = []
        var lockedInProgress: [RootQuizDeckItem] = []
        var lockedNotStarted: [RootQuizDeckItem] = []

        for entry in catalog {
            let alloId = entry.allomorph.allomorphId
            let progress = progressMap[alloId]
            let viewed = min(progress?.viewedCount ?? 0, entry.totalWordCount)
            let isUnlocked = (progress?.isQuizUnlocked ?? false)
                || (entry.commonWordCount > 0 && viewed >= entry.commonWordCount)

            var savedCount = 0
            var excludedToday = 0
            var availableCollected = 0
            for word in entry.words {
                if activeByLemma[word.lemma] != nil {
                    savedCount += 1
                    if reviewedInDailyToday.contains(word.lemma) {
                        excludedToday += 1
                    } else {
                        availableCollected += 1
                    }
                }
            }

            let commonLimit = max(entry.commonWordCount, min(viewed, entry.totalWordCount))
            let allCandidates = entry.words.prefix(commonLimit)
            let availableAll = allCandidates.reduce(0) { count, word in
                let isCollected = activeByLemma[word.lemma] != nil
                if isCollected && reviewedInDailyToday.contains(word.lemma) {
                    return count
                }
                return count + 1
            }

            let deck = RootQuizDeckItem(
                allomorphId: alloId,
                rootId: entry.root.rootId,
                surfaceForm: entry.allomorph.surfaceForm,
                coreMeaningZh: entry.root.coreMeaningZh,
                totalWordCount: entry.totalWordCount,
                commonWordCount: entry.commonWordCount,
                viewedCount: viewed,
                savedWordCount: savedCount,
                excludedByDailyTodayCount: excludedToday,
                availableCollectedCount: availableCollected,
                availableAllWordsCount: availableAll,
                isQuizUnlocked: isUnlocked
            )

            if isUnlocked {
                unlocked.append(deck)
            } else if viewed > 0 {
                lockedInProgress.append(deck)
            } else if lockedNotStarted.count < max(0, lockedPreviewLimit) {
                lockedNotStarted.append(deck)
            }
        }

        // Prioritize in-progress locked roots, filling remaining preview slots with top high-freq locked roots.
        let lockedPreview = Array((lockedInProgress + lockedNotStarted).prefix(max(0, lockedPreviewLimit)))

        return RootQuizHomeSummary(
            inProgressSessions: sessions,
            unlockedRoots: unlocked,
            lockedRoots: lockedPreview,
            dailyExcludedByRootQuizCount: reviewedInRootQuizToday.count
        )
    }

    /// Builds a Root Quiz round for an unlocked `allomorphId` with bidirectional same-day dedup
    /// against Daily Flashcard Quiz.
    /// - When `launchedFromRootLibrary == true`: covers `1...N` (`N = max(commonWordCount, browseWordLimit ?? viewedCount)`).
    /// - When `launchedFromRootLibrary == false`: `.collectedOnly` covers all collected active words for this root;
    ///   `.allWords` covers the root's common zone (`commonWordCount`).
    public func buildRootQuizRound(
        allomorphId: String,
        scopeMode: RootQuizScopeMode,
        browseWordLimit: Int? = nil,
        launchedFromRootLibrary: Bool = false,
        specificLemmas: [String]? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> RootQuizRoundPlan? {
        guard let refDict = referenceDictionary,
              refDict.supportsWordRoots,
              let catalogEntry = refDict.rootCatalogEntry(forAllomorphId: allomorphId) else {
            return nil
        }

        let progress = try userDB.fetchRootBrowseProgress(allomorphId: catalogEntry.allomorph.allomorphId)
        let viewed = min(progress?.viewedCount ?? 0, catalogEntry.totalWordCount)
        let isUnlocked = (progress?.isQuizUnlocked ?? false)
            || (catalogEntry.commonWordCount > 0 && viewed >= catalogEntry.commonWordCount)
        guard isUnlocked else { return nil }

        let dayKey = Self.localDayKey(for: now, calendar: calendar)
        let reviewedInDailyToday = try userDB.fetchDailyReviewedLemmas(dayKey: dayKey, channel: .daily)

        let allLemmas = catalogEntry.words.map(\.lemma)
        let userEntries = try userDB.fetchVocabEntries(forLemmas: allLemmas)
        var activeByLemma: [String: VocabEntry] = [:]
        var ignoredLemmas: Set<String> = []
        for entry in userEntries where !entry.isProperNoun {
            let key = entry.lemma.lowercased()
            if entry.entryKind == .ignored {
                ignoredLemmas.insert(key)
            } else if entry.entryKind == .active {
                activeByLemma[key] = entry
            }
        }

        let resolvedLimit: Int = {
            if launchedFromRootLibrary {
                let raw = browseWordLimit ?? max(catalogEntry.commonWordCount, viewed)
                return min(catalogEntry.totalWordCount, max(catalogEntry.commonWordCount, raw))
            }
            return min(catalogEntry.totalWordCount, catalogEntry.commonWordCount)
        }()

        // Compute available counts for both scopes so the UI toggle pills show live numbers.
        let collectedPoolRecords: [WordRootCognateRecord] = {
            let base = launchedFromRootLibrary
                ? Array(catalogEntry.words.prefix(resolvedLimit))
                : catalogEntry.words
            return base.filter { record in
                !ignoredLemmas.contains(record.lemma) && activeByLemma[record.lemma] != nil
            }
        }()

        let allPoolRecords: [WordRootCognateRecord] = Array(catalogEntry.words.prefix(resolvedLimit))
            .filter { !ignoredLemmas.contains($0.lemma) }

        var collectedEligible: [WordRootCognateRecord] = []
        for record in collectedPoolRecords where !reviewedInDailyToday.contains(record.lemma) {
            collectedEligible.append(record)
        }

        let allEligible: [WordRootCognateRecord] = allPoolRecords.filter { record in
            if activeByLemma[record.lemma] != nil && reviewedInDailyToday.contains(record.lemma) {
                return false
            }
            return true
        }

        // Count daily-dedup exclusions within the active scope so top counts and footer caption always align (#141).
        let excludedByDailyCount: Int = (scopeMode == .collectedOnly)
            ? (collectedPoolRecords.count - collectedEligible.count)
            : (allPoolRecords.count - allEligible.count)

        let selectedRecords: [WordRootCognateRecord]
        if let specificLemmas {
            let recordByLemma = Dictionary(uniqueKeysWithValues: catalogEntry.words.map { ($0.lemma, $0) })
            selectedRecords = specificLemmas.compactMap { raw in
                let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !ignoredLemmas.contains(key), let rec = recordByLemma[key] else { return nil }
                if activeByLemma[key] != nil && reviewedInDailyToday.contains(key) {
                    return nil
                }
                if scopeMode == .collectedOnly && activeByLemma[key] == nil {
                    return nil
                }
                return rec
            }
        } else {
            selectedRecords = (scopeMode == .collectedOnly) ? collectedEligible : allEligible
        }

        let cards = try makeRootQuizCards(
            records: selectedRecords,
            activeByLemma: activeByLemma,
            allomorphId: catalogEntry.allomorph.allomorphId,
            now: now
        )

        return RootQuizRoundPlan(
            allomorphId: catalogEntry.allomorph.allomorphId,
            surfaceForm: catalogEntry.allomorph.surfaceForm,
            coreMeaningZh: catalogEntry.root.coreMeaningZh,
            scopeMode: scopeMode,
            commonWordCount: catalogEntry.commonWordCount,
            scopeWordLimit: resolvedLimit,
            launchedFromRootLibrary: launchedFromRootLibrary,
            collectedAvailableCount: collectedEligible.count,
            allWordsAvailableCount: allEligible.count,
            excludedByDailyTodayCount: excludedByDailyCount,
            cards: cards
        )
    }

    /// Resolves back-of-card word-root breakdown and user's already-mastered same-root anchor words (#140).
    /// Returns `(nil, [])` for opaque/atomic words or legacy v1 databases; returns `[]` anchors when none are mastered.
    public func quizBackRootContext(
        forLemma lemma: String,
        maxAnchors: Int = 3
    ) throws -> (breakdown: WordRootBreakdown?, masteredAnchors: [SavedRootCognateItem]) {
        guard let breakdown = wordRootBreakdown(forLemma: lemma) else {
            return (nil, [])
        }
        guard let group = try wordRootCognateGroup(
            forAllomorphId: breakdown.primaryAllomorphId,
            excludingLemma: breakdown.lemma
        ) else {
            return (breakdown, [])
        }
        let mastered = group.savedCognates.filter { item in
            !item.isProperNoun && item.entryKind == .active && item.familiarity == .mastered
        }
        return (breakdown, Array(mastered.prefix(max(0, maxAnchors))))
    }

    private func makeRootQuizCards(
        records: [WordRootCognateRecord],
        activeByLemma: [String: VocabEntry],
        allomorphId: String,
        now: Date
    ) throws -> [QuizCardItem] {
        guard !records.isEmpty else { return [] }
        let lemmas = records.map(\.lemma)
        let refMap = referenceDictionary?.entries(forLemmas: lemmas) ?? [:]
        let fbMap = try userDB.fetchFallbackEntries(forLemmas: lemmas)

        var cards: [QuizCardItem] = []
        cards.reserveCapacity(records.count)

        for record in records {
            let norm = record.lemma.lowercased()
            let dictEntry = mergeDictionaryEntry(reference: refMap[norm], fallback: fbMap[norm])
            let existingActive = activeByLemma[norm]
            let isUncollected = (existingActive == nil)

            let cardEntry = existingActive ?? VocabEntry(
                id: "uncollected#\(norm)",
                lemma: norm,
                displayForm: norm,
                isProperNoun: false,
                entryKind: .active,
                familiarity: nil,
                properNote: "",
                extendedSourceLemma: nil,
                originKind: .root,
                originSourceLemma: allomorphId,
                createdAt: now,
                updatedAt: now
            )

            let hint: QuizHintSentence? = {
                if !isUncollected, let src = try? findSourceSentences(forLemma: norm).first {
                    let cachedZh = try? userDB.fetchTranslationTexts(forArticleIds: [src.articleId])[src.articleId]?[src.focusIndex]
                    return QuizHintSentence(
                        sentence: src.sentenceText,
                        sourceLabel: "出處文章：\(src.articleTitle)",
                        isFromArticle: true,
                        matchedSurfaceForms: src.matchedSurfaceForms,
                        translationZh: cachedZh,
                        articleId: src.articleId,
                        focusIndex: src.focusIndex
                    )
                }
                if let ex = dictEntry?.examples.first, !ex.en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let zh = ex.zh.trimmingCharacters(in: .whitespacesAndNewlines)
                    return QuizHintSentence(
                        sentence: ex.en,
                        sourceLabel: "離線詞典例句提示",
                        isFromArticle: false,
                        matchedSurfaceForms: [norm],
                        translationZh: zh.isEmpty ? nil : zh
                    )
                }
                return nil
            }()

            let rootCtx: (breakdown: WordRootBreakdown?, masteredAnchors: [SavedRootCognateItem]) =
                (try? quizBackRootContext(forLemma: norm)) ?? (breakdown: nil, masteredAnchors: [])

            cards.append(
                QuizCardItem(
                    entry: cardEntry,
                    dictionaryEntry: dictEntry,
                    hintSentence: hint,
                    isAnchor: false,
                    isUncollectedInRootQuiz: isUncollected,
                    rootAllomorphId: allomorphId,
                    wordRootBreakdown: rootCtx.breakdown,
                    masteredRootAnchors: rootCtx.masteredAnchors
                )
            )
        }

        return cards
    }

    /// Applies a 2-key (`again` / `good`) review inside a Root Quiz session:
    /// - Uncollected words: pure practice ONLY (never added to vocab, never mutates FSRS, never logs daily dedup).
    /// - Collected active words:
    ///   - Direct FSRS (no 2-day cooldown).
    ///   - `.again`: always drops familiarity back to `.unknown` (due tomorrow), mutates FSRS, requeues in round, logs `root_quiz` daily dedup.
    ///   - `.good` when due & not upgraded today: normal FSRS `.good` upgrade, logs `root_quiz` daily dedup.
    ///   - `.good` when NOT due (or already upgraded today): practice only (no double upgrade), logs `root_quiz` daily dedup.
    @discardableResult
    public func recordRootQuizReview(
        lemma: String,
        allomorphId: String,
        isUncollected: Bool,
        rating: FSRSRating,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> RootQuizReviewResult {
        let normalized = try requireNormalizedLemma(lemma)
        let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)

        if isUncollected || existing == nil || existing?.entryKind != .active {
            return RootQuizReviewResult(
                entry: existing,
                outcome: nil,
                didMutateFSRS: false,
                wasNotDuePractice: false,
                wasUncollectedPractice: true,
                shouldRequeueInRound: rating == .again,
                intervalLabel: rating == .again ? "僅本輪重考，不加入單字庫" : "直接進下一題，不加入單字庫"
            )
        }

        let activeEntry = existing!
        let desiredRetention = try cachedPreferences().desiredRetention
        let dayKey = Self.localDayKey(for: now, calendar: calendar)

        switch rating {
        case .again:
            let rawOutcome = FSRSEngine.review(
                card: FSRSCardState(entry: activeEntry),
                rating: .again,
                desiredRetention: desiredRetention,
                failedToday: true,
                now: now
            )
            let dueTomorrow = now.addingTimeInterval(FSRSEngine.secondsPerDay)
            let tomorrowCard = FSRSCardState(
                entryKind: .active,
                familiarity: .unknown,
                stability: rawOutcome.card.stability,
                difficulty: rawOutcome.card.difficulty,
                dueAt: dueTomorrow,
                reps: rawOutcome.card.reps,
                lapses: rawOutcome.card.lapses,
                lastReviewAt: now
            )
            let outcome = FSRSReviewOutcome(
                card: tomorrowCard,
                entryKind: .active,
                familiarity: .unknown,
                intervalDays: 1.0,
                retrievabilityBefore: rawOutcome.retrievabilityBefore
            )
            let saved = try userDB.upsertVocabEntry(
                buildVocabEntry(
                    id: activeEntry.id,
                    lemma: activeEntry.lemma,
                    displayForm: activeEntry.displayForm,
                    entryKind: .active,
                    familiarity: .unknown,
                    properNote: activeEntry.properNote,
                    extendedSourceLemma: activeEntry.extendedSourceLemma,
                    fsrs: tomorrowCard,
                    lastFsrsUpgradeAt: activeEntry.lastFsrsUpgradeAt,
                    origin: entryOrigin(activeEntry),
                    createdAt: activeEntry.createdAt,
                    updatedAt: now
                )
            )
            try userDB.recordDailyQuizReview(dayKey: dayKey, lemma: normalized, channel: .rootQuiz, now: now)
            return RootQuizReviewResult(
                entry: saved,
                outcome: outcome,
                didMutateFSRS: true,
                wasNotDuePractice: false,
                wasUncollectedPractice: false,
                shouldRequeueInRound: true,
                intervalLabel: "本輪重考 · 明天到期"
            )

        case .good:
            guard isActiveEntryDue(activeEntry, at: now) && !hasUpgradedFSRS(entry: activeEntry, on: now, calendar: calendar) else {
                try userDB.recordDailyQuizReview(dayKey: dayKey, lemma: normalized, channel: .rootQuiz, now: now)
                return RootQuizReviewResult(
                    entry: activeEntry,
                    outcome: nil,
                    didMutateFSRS: false,
                    wasNotDuePractice: true,
                    wasUncollectedPractice: false,
                    shouldRequeueInRound: false,
                    intervalLabel: "未到期練習（不重複升級）"
                )
            }

            let outcome = FSRSEngine.review(
                card: FSRSCardState(entry: activeEntry),
                rating: .good,
                desiredRetention: desiredRetention,
                failedToday: false,
                now: now
            )
            let saved = try userDB.upsertVocabEntry(
                buildVocabEntry(
                    id: activeEntry.id,
                    lemma: activeEntry.lemma,
                    displayForm: activeEntry.displayForm,
                    entryKind: .active,
                    familiarity: outcome.familiarity,
                    properNote: activeEntry.properNote,
                    extendedSourceLemma: activeEntry.extendedSourceLemma,
                    fsrs: outcome.card,
                    lastFsrsUpgradeAt: now,
                    origin: entryOrigin(activeEntry),
                    createdAt: activeEntry.createdAt,
                    updatedAt: now
                )
            )
            try userDB.recordDailyQuizReview(dayKey: dayKey, lemma: normalized, channel: .rootQuiz, now: now)
            return RootQuizReviewResult(
                entry: saved,
                outcome: outcome,
                didMutateFSRS: true,
                wasNotDuePractice: false,
                wasUncollectedPractice: false,
                shouldRequeueInRound: false,
                intervalLabel: Self.formatRootQuizGoodIntervalLabel(outcome: outcome)
            )
        }
    }

    private static func formatRootQuizGoodIntervalLabel(outcome: FSRSReviewOutcome) -> String {
        let days = max(1, Int(outcome.intervalDays.rounded()))
        return "升為\(outcome.familiarity.displayTitle) · \(days) 天後再考（今日正常測驗排除）"
    }

    public func deleteRootQuizSession(allomorphId: String) throws {
        try userDB.deleteRootQuizSession(allomorphId: allomorphId)
    }

    /// Quick 3-level collect & rate (`+ 不會 / + 不熟 / + 已掌握`) for an uncollected word in Root Quiz (#139).
    /// Replaces the card's 2-key practice rating in a single action, records first-origin as `.root(allomorphId:)`,
    /// applies `FSRSEngine.reviewExtendedInitial`, and logs `root_quiz` daily dedup for the actual answer calendar day.
    @discardableResult
    public func collectAndRateUncollectedRootQuizWord(
        lemma: String,
        allomorphId: String,
        rating: ExtendedInitialRating,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> RootQuizReviewResult {
        let normalized = try requireNormalizedLemma(lemma)
        let desiredRetention = try cachedPreferences().desiredRetention
        let dayKey = Self.localDayKey(for: now, calendar: calendar)

        return try userDB.inTransaction {
            let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            let outcome = FSRSEngine.reviewExtendedInitial(
                rating: rating,
                desiredRetention: desiredRetention,
                now: now
            )
            let origin = VocabOrigin.root(allomorphId: allomorphId)
            let collected = (existing == nil || existing?.entryKind != .active)
                ? try collectActiveWord(lemma: normalized, displayForm: normalized, origin: origin, now: now)
                : existing!

            let saved = try userDB.upsertVocabEntry(
                buildVocabEntry(
                    id: collected.id,
                    lemma: collected.lemma,
                    displayForm: collected.displayForm,
                    entryKind: .active,
                    familiarity: outcome.familiarity,
                    properNote: collected.properNote,
                    extendedSourceLemma: collected.extendedSourceLemma,
                    fsrs: outcome.card,
                    lastFsrsUpgradeAt: rating == .unknown ? collected.lastFsrsUpgradeAt : now,
                    origin: entryOrigin(collected, fallback: origin),
                    createdAt: collected.createdAt,
                    updatedAt: now
                )
            )
            try userDB.recordDailyQuizReview(dayKey: dayKey, lemma: normalized, channel: .rootQuiz, now: now)

            let intervalLabel: String = {
                switch rating {
                case .unknown: return "本輪重考 · 明天到期"
                case .learning: return "1~3 天後到期"
                case .mastered: return "30 天後到期"
                }
            }()

            return RootQuizReviewResult(
                entry: saved,
                outcome: outcome,
                didMutateFSRS: true,
                wasNotDuePractice: false,
                wasUncollectedPractice: false,
                shouldRequeueInRound: rating == .unknown,
                intervalLabel: intervalLabel
            )
        }
    }

    /// Saves an unfinished Root Quiz session with expiry `max(endOfLocalDay, exitedAt + 1 hour)` (#139).
    @discardableResult
    public func saveUnfinishedRootQuizSession(
        allomorphId: String,
        surfaceForm: String,
        scopeMode: RootQuizScopeMode,
        scopeWordLimit: Int,
        launchedFromRootLibrary: Bool,
        totalCount: Int,
        answeredCount: Int,
        remainingLemmas: [String],
        wrongLemmas: [String] = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> RootQuizSessionRecord {
        let (expiresAt, _) = RootQuizSessionPolicy.computeExpiry(exitedAt: now, calendar: calendar)
        let record = RootQuizSessionRecord(
            allomorphId: allomorphId,
            surfaceForm: surfaceForm,
            scopeMode: scopeMode,
            scopeWordLimit: scopeWordLimit,
            launchedFromRootLibrary: launchedFromRootLibrary,
            totalCount: totalCount,
            answeredCount: answeredCount,
            remainingLemmas: remainingLemmas,
            wrongLemmas: wrongLemmas,
            expiresAt: expiresAt,
            createdAt: now,
            updatedAt: now
        )
        return try userDB.upsertRootQuizSession(record)
    }

    /// Loads an active (non-expired) unfinished Root Quiz session and hydrates its remaining cards.
    public func resumeRootQuizSession(
        allomorphId: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> (session: RootQuizSessionRecord, plan: RootQuizRoundPlan)? {
        guard let session = try userDB.fetchRootQuizSession(allomorphId: allomorphId, now: now),
              !session.remainingLemmas.isEmpty else {
            return nil
        }
        guard let plan = try buildRootQuizRound(
            allomorphId: session.allomorphId,
            scopeMode: session.scopeMode,
            browseWordLimit: session.launchedFromRootLibrary ? session.scopeWordLimit : nil,
            launchedFromRootLibrary: session.launchedFromRootLibrary,
            specificLemmas: session.remainingLemmas,
            now: now,
            calendar: calendar
        ) else {
            return nil
        }
        return (session, plan)
    }

    public func previewRootQuizIntervalLabel(
        for card: QuizCardItem,
        rating: FSRSRating,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        if card.isUncollectedInRootQuiz {
            return rating == .again ? "僅本輪重考，不加入單字庫" : "直接進下一題，不加入單字庫"
        }
        if rating == .again {
            return "本輪重考 · 明天到期"
        }
        guard isActiveEntryDue(card.entry, at: now) && !hasUpgradedFSRS(entry: card.entry, on: now, calendar: calendar) else {
            return "未到期練習（不重複升級）"
        }
        let retention = (try? cachedPreferences().desiredRetention) ?? FSRSEngine.defaultDesiredRetention
        let outcome = FSRSEngine.review(
            card: FSRSCardState(entry: card.entry),
            rating: .good,
            desiredRetention: retention,
            failedToday: false,
            now: now
        )
        return Self.formatRootQuizGoodIntervalLabel(outcome: outcome)
    }

    private func hasUpgradedFSRS(entry: VocabEntry, on day: Date, calendar: Calendar) -> Bool {
        entry.lastFsrsUpgradeAt.map { calendar.isDate($0, inSameDayAs: day) } ?? false
    }
}
