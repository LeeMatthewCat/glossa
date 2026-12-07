import Foundation

// MARK: - Vocab Tags (#49)

extension ReadingService {
    /// Domain-level tag name normalization (trims whitespace and strips leading `#`).
    public static func normalizeTagName(_ raw: String) -> String {
        UserDatabase.normalizeTagName(raw)
    }

    /// Adds a tag to an already-saved vocabulary entry (general or proper noun) without altering its category or familiarity.
    @discardableResult
    public func addTag(
        _ tagName: String,
        toLemma lemma: String,
        isProperNoun: Bool = false,
        now: Date = Date()
    ) throws -> [String] {
        let normalizedLemma = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedLemma.isEmpty else {
            throw ReadingCoreError.invalidInput("Lemma cannot be empty.")
        }
        guard let entry = try userDB.fetchVocabEntry(lemma: normalizedLemma, isProperNoun: isProperNoun),
              entry.entryKind != .ignored else {
            throw ReadingCoreError.invalidInput("詞條尚未加入單字庫，無法貼上標籤。")
        }
        return try userDB.addTag(name: tagName, toEntryId: entry.id, now: now)
    }

    /// Removes a tag from a vocabulary entry and automatically cleans up empty tags.
    @discardableResult
    public func removeTag(
        _ tagName: String,
        fromLemma lemma: String,
        isProperNoun: Bool = false,
        now: Date = Date()
    ) throws -> [String] {
        let normalizedLemma = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedLemma.isEmpty,
              let entry = try userDB.fetchVocabEntry(lemma: normalizedLemma, isProperNoun: isProperNoun) else {
            return []
        }
        return try userDB.removeTag(name: tagName, fromEntryId: entry.id, now: now)
    }

    /// Lists all tags currently attached to a vocabulary entry.
    public func tags(forLemma lemma: String, isProperNoun: Bool = false) throws -> [String] {
        let normalizedLemma = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedLemma.isEmpty,
              let entry = try userDB.fetchVocabEntry(lemma: normalizedLemma, isProperNoun: isProperNoun),
              entry.entryKind != .ignored else {
            return []
        }
        return try userDB.fetchTags(forEntryId: entry.id)
    }

    /// Lists all non-empty tags along with entry counts and cram counts.
    public func listTagsWithCounts() throws -> [VocabTagSummary] {
        try userDB.fetchTagsWithCounts()
    }

    /// Renames a tag atomically (merging into target if a tag with the new name already exists).
    public func renameTag(from oldName: String, to newName: String, now: Date = Date()) throws {
        try userDB.renameTag(from: oldName, to: newName, now: now)
    }

    /// Deletes a tag and removes all associations with vocabulary entries.
    public func deleteTag(named name: String) throws {
        try userDB.deleteTag(named: name)
    }

    // MARK: - Batch Import & Cram Staging (#50)

    /// Parses a multiline / comma / semicolon separated word list, stripping numbering, bullets, and duplicates,
    /// and reports how many words are new vs. already present in the user's vocabulary library.
    public func previewBatchImport(rawText: String) throws -> BatchImportPreview {
        let rawItems = Self.parseBatchWordItems(from: rawText)
        guard !rawItems.isEmpty else {
            return BatchImportPreview()
        }

        let existingEntries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        let existingGeneralLemmas = Set(existingEntries.filter { !$0.isProperNoun }.map(\.lemma))

        var seen: Set<String> = []
        var candidates: [BatchImportWordCandidate] = []
        var newCount = 0
        var existingCount = 0

        for item in rawItems {
            let (resolved, _) = resolveLemma(for: item)
            let lemma = (resolved.isEmpty ? item : resolved).lowercased()
            guard !lemma.isEmpty, seen.insert(lemma).inserted else { continue }
            let exists = existingGeneralLemmas.contains(lemma)
            if exists {
                existingCount += 1
            } else {
                newCount += 1
            }
            candidates.append(
                BatchImportWordCandidate(
                    lemma: lemma,
                    displayForm: lemma,
                    alreadyExists: exists
                )
            )
        }

        return BatchImportPreview(
            parsedWords: candidates,
            newCount: newCount,
            existingCount: existingCount
        )
    }

    /// Batch-imports words into `.cramStaged` (manual origin) and optionally attaches a shared tag.
    /// Existing non-ignored entries only receive the tag while keeping their familiarity and FSRS schedule intact.
    @discardableResult
    public func batchImportCramWords(
        rawText: String,
        tagName: String?,
        now: Date = Date()
    ) throws -> BatchImportResult {
        let preview = try previewBatchImport(rawText: rawText)
        let cleanedTag = tagName.map(UserDatabase.normalizeTagName).flatMap { $0.isEmpty ? nil : $0 }

        var newEntries: [VocabEntry] = []
        var existingTaggedEntries: [VocabEntry] = []

        try userDB.inTransaction {
            for candidate in preview.parsedWords {
                if let existing = try userDB.fetchVocabEntry(lemma: candidate.lemma, isProperNoun: false),
                   existing.entryKind != .ignored {
                    if let cleanedTag {
                        _ = try userDB.addTag(name: cleanedTag, toEntryId: existing.id, now: now)
                    }
                    existingTaggedEntries.append(existing)
                } else {
                    let existingIgnored = try userDB.fetchVocabEntry(lemma: candidate.lemma, isProperNoun: false)
                    let entry = VocabEntry(
                        id: existingIgnored?.id ?? UUID().uuidString,
                        lemma: candidate.lemma,
                        displayForm: candidate.displayForm,
                        isProperNoun: false,
                        entryKind: .cramStaged,
                        familiarity: nil,
                        properNote: "",
                        extendedSourceLemma: nil,
                        fsrsStability: 0,
                        fsrsDifficulty: 0,
                        fsrsDueAt: nil,
                        fsrsReps: 0,
                        fsrsLapses: 0,
                        fsrsLastReviewAt: nil,
                        originKind: .manual,
                        originArticleId: nil,
                        originFocusIndex: nil,
                        originSourceLemma: nil,
                        createdAt: now,
                        updatedAt: now
                    )
                    let saved = try userDB.upsertVocabEntry(entry)
                    if let cleanedTag {
                        _ = try userDB.addTag(name: cleanedTag, toEntryId: saved.id, now: now)
                    }
                    newEntries.append(saved)
                }
            }

            if let cleanedTag, !newEntries.isEmpty {
                try userDB.resetTagCramActivity(name: cleanedTag, now: now)
            }
        }

        return BatchImportResult(
            tagName: cleanedTag,
            newEntries: newEntries,
            existingTaggedEntries: existingTaggedEntries
        )
    }

    /// Transitions a vocabulary entry across the 4-way `[ 暫存 | 不會 | 不熟 | 已掌握 ]` control (#50):
    /// - `.cramStaged`: reverts to cram staging (clears FSRS schedule, preserves tags & origin).
    /// - Promoting from `.cramStaged` to `.unknown`: schedules tomorrow (+1 day) so today's due count is unaffected.
    /// - Promoting from `.cramStaged` to `.learning` / `.mastered`: applies FSRS initial rating (1~3d / 30d).
    /// - Adjusting an already-active entry uses standard manual calibration.
    @discardableResult
    public func setVocabStatusStage(
        lemma: String,
        stage: VocabStatusStage,
        displayForm: String? = nil,
        origin: VocabOrigin = .manual,
        now: Date = Date()
    ) throws -> VocabEntry {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else {
            throw ReadingCoreError.invalidInput("Lemma cannot be empty.")
        }

        let desiredRetention = try userDB.fetchPreferences().desiredRetention

        return try userDB.inTransaction {
            let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            let resolvedDisplay = (displayForm?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
                ?? existing?.displayForm
                ?? normalized

            switch stage {
            case .cramStaged:
                let reverted = VocabEntry(
                    id: existing?.id ?? UUID().uuidString,
                    lemma: normalized,
                    displayForm: resolvedDisplay,
                    isProperNoun: false,
                    entryKind: .cramStaged,
                    familiarity: nil,
                    properNote: "",
                    extendedSourceLemma: nil,
                    fsrsStability: 0,
                    fsrsDifficulty: 0,
                    fsrsDueAt: nil,
                    fsrsReps: 0,
                    fsrsLapses: 0,
                    fsrsLastReviewAt: nil,
                    originKind: existing?.originKind ?? origin.kind,
                    originArticleId: existing?.originArticleId ?? origin.articleId,
                    originFocusIndex: existing?.originFocusIndex ?? origin.focusIndex,
                    originSourceLemma: existing?.originSourceLemma ?? origin.sourceLemma,
                    createdAt: existing?.createdAt ?? now,
                    updatedAt: now
                )
                return try userDB.upsertVocabEntry(reverted)

            case .unknown, .learning, .mastered:
                let targetFamiliarity = stage.familiarity ?? .unknown
                let wasCramOrNew = (existing == nil || existing?.entryKind == .cramStaged || existing?.entryKind == .ignored)

                if existing == nil || existing?.entryKind != .active {
                    _ = try collectActiveWord(
                        lemma: normalized,
                        displayForm: resolvedDisplay,
                        origin: existing.map {
                            VocabOrigin(
                                kind: $0.originKind,
                                articleId: $0.originArticleId,
                                focusIndex: $0.originFocusIndex,
                                sourceLemma: $0.originSourceLemma
                            )
                        } ?? origin,
                        now: now
                    )
                }

                let current = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
                let fsrsCard: FSRSCardState
                if wasCramOrNew {
                    let initRating: ExtendedInitialRating = {
                        switch targetFamiliarity {
                        case .unknown: return .unknown
                        case .learning: return .learning
                        case .mastered: return .mastered
                        }
                    }()
                    fsrsCard = FSRSEngine.reviewExtendedInitial(
                        rating: initRating,
                        desiredRetention: desiredRetention,
                        now: now
                    ).card
                } else {
                    fsrsCard = FSRSEngine.calibrateManualFamiliarity(
                        targetFamiliarity,
                        current: current.map(FSRSCardState.init(entry:)),
                        now: now
                    )
                }

                let updated = VocabEntry(
                    id: current?.id ?? existing?.id ?? UUID().uuidString,
                    lemma: normalized,
                    displayForm: current?.displayForm ?? resolvedDisplay,
                    isProperNoun: false,
                    entryKind: .active,
                    familiarity: targetFamiliarity,
                    properNote: "",
                    extendedSourceLemma: nil,
                    fsrsStability: fsrsCard.stability,
                    fsrsDifficulty: fsrsCard.difficulty,
                    fsrsDueAt: fsrsCard.dueAt,
                    fsrsReps: fsrsCard.reps,
                    fsrsLapses: fsrsCard.lapses,
                    fsrsLastReviewAt: fsrsCard.lastReviewAt,
                    lastFsrsUpgradeAt: current?.lastFsrsUpgradeAt ?? existing?.lastFsrsUpgradeAt,
                    originKind: current?.originKind ?? existing?.originKind ?? origin.kind,
                    originArticleId: current?.originArticleId ?? existing?.originArticleId ?? origin.articleId,
                    originFocusIndex: current?.originFocusIndex ?? existing?.originFocusIndex ?? origin.focusIndex,
                    originSourceLemma: current?.originSourceLemma ?? existing?.originSourceLemma ?? origin.sourceLemma,
                    createdAt: current?.createdAt ?? existing?.createdAt ?? now,
                    updatedAt: now
                )
                return try userDB.upsertVocabEntry(updated)
            }
        }
    }

    /// Parses raw pasted word lists separated by newlines, commas, semicolons, or tabs,
    /// cleaning leading list numbers/bullets and stray punctuation.
    public static func parseBatchWordItems(from rawText: String) -> [String] {
        let separators = CharacterSet(charactersIn: "\n\r,;，；\t")
        let chunks = rawText.components(separatedBy: separators)
        let prefixPattern = #"^\s*(?:(?:\(?\d{1,4}\)?\s*[.)、:：\-–—]\s*)|(?:[-•*·▪◦–—]\s+))+"#

        var results: [String] = []
        for chunk in chunks {
            var s = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty else { continue }
            if let range = s.range(of: prefixPattern, options: .regularExpression) {
                s.removeSubrange(range)
            }
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
            // Trim surrounding quotes/punctuation while keeping apostrophes/hyphens inside words.
            s = s.trimmingCharacters(in: CharacterSet(charactersIn: ".,:;!?\"'()[]{}「」『』()（）"))
            // Collapse multiple internal spaces into single space.
            let collapsed = s.split(whereSeparator: \.isWhitespace).map(String.init).joined(separator: " ")
            guard !collapsed.isEmpty else { continue }
            // Must contain at least one ASCII letter to be an English vocab item.
            let hasASCIILetter = collapsed.unicodeScalars.contains { ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) }
            guard hasASCIILetter else { continue }
            results.append(collapsed)
        }
        return results
    }

    // MARK: - Tag Cram Quiz & Dual-Track FSRS Isolation (#52)

    /// Builds a tag cram quiz round covering ALL non-ignored entries under `tagName`
    /// (both gray cram-staged words and existing active words) and updates `last_crammed_at`.
    public func buildTagCramRound(tagName: String, now: Date = Date()) throws -> [QuizCardItem] {
        let entries = try userDB.fetchVocabEntries(forTagName: tagName)
        guard !entries.isEmpty else { return [] }
        try userDB.touchTagLastCrammed(name: tagName, now: now)
        return try entries.map { try makeQuizCard(for: $0, isAnchor: false) }
    }

    /// Applies the dual-track FSRS state machine for a Tag Cram (`標籤刷題`) rating (#52):
    /// - Cram-staged (or non-active) entries: NEVER write to FSRS; `.again` requeues in current round.
    /// - Active entries:
    ///   - `.again`: resets to `.unknown`, schedules tomorrow (+1d, no same-day due badge bloat), requeues in current round.
    ///   - `.good`: if due today AND not yet FSRS-upgraded today, applies FSRS Good once and marks `lastFsrsUpgradeAt = now`.
    ///     Otherwise practice-only with zero FSRS mutation.
    @discardableResult
    public func recordTagCramReview(
        lemma: String,
        isProperNoun: Bool = false,
        rating: FSRSRating,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> TagCramReviewResult {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else {
            throw ReadingCoreError.invalidInput("Lemma cannot be empty.")
        }
        guard let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: isProperNoun) else {
            throw ReadingCoreError.invalidInput("找不到詞條 \(normalized)")
        }

        // Cram-staged or non-active entries stay completely isolated from FSRS.
        guard !existing.isProperNoun && existing.entryKind == .active else {
            return TagCramReviewResult(
                entry: existing,
                outcome: nil,
                didMutateFSRS: false,
                shouldRequeueInRound: rating == .again,
                intervalLabel: rating == .again ? "本輪重考（不寫入 FSRS）" : "過關（不寫入 FSRS）"
            )
        }

        let desiredRetention = try userDB.fetchPreferences().desiredRetention

        switch rating {
        case .again:
            let rawOutcome = FSRSEngine.review(
                card: FSRSCardState(entry: existing),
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
            let updated = VocabEntry(
                id: existing.id,
                lemma: existing.lemma,
                displayForm: existing.displayForm,
                isProperNoun: false,
                entryKind: .active,
                familiarity: .unknown,
                properNote: existing.properNote,
                extendedSourceLemma: existing.extendedSourceLemma,
                fsrsStability: tomorrowCard.stability,
                fsrsDifficulty: tomorrowCard.difficulty,
                fsrsDueAt: dueTomorrow,
                fsrsReps: tomorrowCard.reps,
                fsrsLapses: tomorrowCard.lapses,
                fsrsLastReviewAt: now,
                lastFsrsUpgradeAt: existing.lastFsrsUpgradeAt,
                originKind: existing.originKind,
                originArticleId: existing.originArticleId,
                originFocusIndex: existing.originFocusIndex,
                originSourceLemma: existing.originSourceLemma,
                createdAt: existing.createdAt,
                updatedAt: now
            )
            let saved = try userDB.upsertVocabEntry(updated)
            return TagCramReviewResult(
                entry: saved,
                outcome: outcome,
                didMutateFSRS: true,
                shouldRequeueInRound: true,
                intervalLabel: "本輪重考 · 明天到期"
            )

        case .good:
            let upgradedToday = existing.lastFsrsUpgradeAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false
            let isDue = isActiveEntryDue(existing, at: now)
            guard isDue && !upgradedToday else {
                return TagCramReviewResult(
                    entry: existing,
                    outcome: nil,
                    didMutateFSRS: false,
                    shouldRequeueInRound: false,
                    intervalLabel: "考前練習（不變動排程）"
                )
            }

            let outcome = FSRSEngine.review(
                card: FSRSCardState(entry: existing),
                rating: .good,
                desiredRetention: desiredRetention,
                failedToday: false,
                now: now
            )
            let updated = VocabEntry(
                id: existing.id,
                lemma: existing.lemma,
                displayForm: existing.displayForm,
                isProperNoun: false,
                entryKind: .active,
                familiarity: outcome.familiarity,
                properNote: existing.properNote,
                extendedSourceLemma: existing.extendedSourceLemma,
                fsrsStability: outcome.card.stability,
                fsrsDifficulty: outcome.card.difficulty,
                fsrsDueAt: outcome.card.dueAt,
                fsrsReps: outcome.card.reps,
                fsrsLapses: outcome.card.lapses,
                fsrsLastReviewAt: outcome.card.lastReviewAt,
                lastFsrsUpgradeAt: now,
                originKind: existing.originKind,
                originArticleId: existing.originArticleId,
                originFocusIndex: existing.originFocusIndex,
                originSourceLemma: existing.originSourceLemma,
                createdAt: existing.createdAt,
                updatedAt: now
            )
            let saved = try userDB.upsertVocabEntry(updated)
            let days = max(1, Int(outcome.intervalDays.rounded()))
            return TagCramReviewResult(
                entry: saved,
                outcome: outcome,
                didMutateFSRS: true,
                shouldRequeueInRound: false,
                intervalLabel: "今日升級 · \(days) 天後"
            )
        }
    }

    /// Preview label shown beneath rating buttons during Tag Cram (`標籤刷題`).
    public func previewTagCramIntervalLabel(
        for card: QuizCardItem,
        rating: FSRSRating,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        let entry = card.entry
        guard !entry.isProperNoun && entry.entryKind == .active else {
            return rating == .again ? "本輪重考（不寫入 FSRS）" : "過關（不寫入 FSRS）"
        }
        if rating == .again {
            return "退回不會 · 明天到期"
        }
        let upgradedToday = entry.lastFsrsUpgradeAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false
        if isActiveEntryDue(entry, at: now) && !upgradedToday {
            let retention = (try? userDB.fetchPreferences().desiredRetention) ?? FSRSEngine.defaultDesiredRetention
            let outcome = FSRSEngine.review(
                card: FSRSCardState(entry: entry),
                rating: .good,
                desiredRetention: retention,
                failedToday: false,
                now: now
            )
            let days = max(1, Int(outcome.intervalDays.rounded()))
            return "今日同步升級 · \(days) 天後"
        }
        return "考前練習（不變動排程）"
    }

    // MARK: - Cram Staging 7-Day Auto-Handoff & Manual Handoff (#53)

    public static let cramAutoHandoffDays: Double = TagHandoffMeta.autoHandoffDays
    public static let maxHandedOffCramPerDailyRound: Int = 2

    /// Manually hands off all cram-staged entries under `tagName` to the daily FSRS review candidate pool.
    public func handOffTagToLongTermReview(tagName: String, now: Date = Date()) throws {
        try userDB.markTagHandedOff(name: tagName, now: now)
    }

    /// Evaluates whether a `.cramStaged` entry has handed off to the daily FSRS pool:
    /// - Entry has all tags removed (`tags.isEmpty`), OR
    /// - At least one of its tags was manually handed off (`handedOffAt != nil`) or has not been crammed for >= 7 days.
    public func handedOffCramEntries(
        from entries: [VocabEntry]? = nil,
        excludingLemmas: Set<String> = [],
        now: Date = Date()
    ) throws -> [VocabEntry] {
        let allEntries = try entries ?? userDB.fetchAllVocabEntries(includeIgnored: false)
        let cramEntries = allEntries.filter {
            !$0.isProperNoun
                && $0.entryKind == .cramStaged
                && !excludingLemmas.contains($0.lemma.lowercased())
        }
        guard !cramEntries.isEmpty else { return [] }

        let entryTagMap = try userDB.fetchAllEntryTagMap()
        let tagMetaMap = try userDB.fetchTagHandoffMetaMap()

        return cramEntries
            .filter { entry in
                let tags = entryTagMap[entry.id] ?? []
                if tags.isEmpty {
                    return true
                }
                return tags.contains { tagName in
                    tagMetaMap[tagName.lowercased()]?.isHandedOff(at: now) ?? false
                }
            }
            .sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.lemma < rhs.lemma
            }
    }
}
