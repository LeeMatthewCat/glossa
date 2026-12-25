import Foundation

// MARK: - Vocab Tags (#49)

extension ReadingService {
    private static let batchSeparators = CharacterSet(charactersIn: "\n\r,;，；\t")
    private static let batchTrimPunct = CharacterSet(charactersIn: ".,:;!?\"'()[]{}「」『』()（）")
    private static let batchPrefixRegex = try! NSRegularExpression(
        pattern: #"^\s*(?:(?:\(?\d{1,4}\)?\s*[.)、:：\-–—]\s*)|(?:[-•*·▪◦–—]\s+))+"#
    )

    public static func normalizeTagName(_ raw: String) -> String {
        UserDatabase.normalizeTagName(raw)
    }

    @discardableResult
    public func addTag(_ tagName: String, toLemma lemma: String, isProperNoun: Bool = false, now: Date = Date()) throws -> [String] {
        let normalizedLemma = try requireNormalizedLemma(lemma)
        guard let entry = try userDB.fetchVocabEntry(lemma: normalizedLemma, isProperNoun: isProperNoun),
              entry.entryKind != .ignored else {
            throw ReadingCoreError.invalidInput("詞條尚未加入單字庫，無法貼上標籤。")
        }
        return try userDB.addTag(name: tagName, toEntryId: entry.id, now: now)
    }

    @discardableResult
    public func removeTag(_ tagName: String, fromLemma lemma: String, isProperNoun: Bool = false, now: Date = Date()) throws -> [String] {
        let normalizedLemma = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedLemma.isEmpty,
              let entry = try userDB.fetchVocabEntry(lemma: normalizedLemma, isProperNoun: isProperNoun) else { return [] }
        return try userDB.removeTag(name: tagName, fromEntryId: entry.id, now: now)
    }

    public func tags(forLemma lemma: String, isProperNoun: Bool = false) throws -> [String] {
        let normalizedLemma = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedLemma.isEmpty,
              let entry = try userDB.fetchVocabEntry(lemma: normalizedLemma, isProperNoun: isProperNoun),
              entry.entryKind != .ignored else { return [] }
        return try userDB.fetchTags(forEntryId: entry.id)
    }

    public func listTagsWithCounts() throws -> [VocabTagSummary] { try userDB.fetchTagsWithCounts() }
    public func renameTag(from oldName: String, to newName: String, now: Date = Date()) throws {
        let oldKey = FormalQuizSessionRecord.tagCramSessionKey(tagName: oldName)
        let normalizedNew = Self.normalizeTagName(newName)
        let newKey = FormalQuizSessionRecord.tagCramSessionKey(tagName: normalizedNew)
        try userDB.renameTag(from: oldName, to: newName, now: now)
        if oldKey != newKey, let existing = try userDB.fetchFormalQuizSession(sessionKey: oldKey, now: now) {
            try userDB.deleteFormalQuizSession(sessionKey: oldKey)
            let migrated = FormalQuizSessionRecord(
                sessionKey: newKey,
                kind: .tagCram,
                tagName: normalizedNew,
                isEarlyPractice: false,
                stage: existing.stage,
                scope: existing.scope,
                roundNumber: existing.roundNumber,
                totalCount: existing.totalCount,
                answeredCount: existing.answeredCount,
                againCount: existing.againCount,
                goodCount: existing.goodCount,
                totalReviewed: existing.totalReviewed,
                handedOffCramCount: existing.handedOffCramCount,
                remainingSlots: existing.remainingSlots,
                roundWrongLemmas: existing.roundWrongLemmas,
                accumulatedWrongLemmas: existing.accumulatedWrongLemmas,
                sessionGoodLemmas: existing.sessionGoodLemmas,
                expiresAt: existing.expiresAt,
                createdAt: existing.createdAt,
                updatedAt: now
            )
            try userDB.upsertFormalQuizSession(migrated)
        }
    }
    public func deleteTag(named name: String) throws {
        try userDB.deleteTag(named: name)
        try? userDB.deleteFormalQuizSession(sessionKey: FormalQuizSessionRecord.tagCramSessionKey(tagName: name))
    }

    // MARK: - Batch Import & Cram Staging (#50)

    public func previewBatchImport(rawText: String) throws -> BatchImportPreview {
        let rawItems = Self.parseBatchWordItems(from: rawText)
        guard !rawItems.isEmpty else { return BatchImportPreview() }

        let existingEntries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        let existingGeneralLemmas = Set(existingEntries.filter { !$0.isProperNoun }.map(\.lemma))

        // Batch-resolve single words in one SQLite round-trip.
        let singleItems = rawItems.filter { !$0.contains(" ") }
        let batchResolved = referenceDictionary?.resolveSurfaceForms(singleItems) ?? [:]

        var seen: Set<String> = []
        var candidates: [BatchImportWordCandidate] = []
        candidates.reserveCapacity(rawItems.count)
        var newCount = 0, existingCount = 0

        for item in rawItems {
            let resolved: String
            if !item.contains(" "), let hit = batchResolved[WordTokenizer.normalizeSurfaceWord(item)] {
                resolved = hit.lemma
            } else {
                resolved = resolveLemma(for: item).lemma
            }
            let lemma = (resolved.isEmpty ? item : resolved).lowercased()
            guard !lemma.isEmpty, seen.insert(lemma).inserted else { continue }
            let exists = existingGeneralLemmas.contains(lemma)
            if exists { existingCount += 1 } else { newCount += 1 }
            candidates.append(BatchImportWordCandidate(lemma: lemma, displayForm: lemma, alreadyExists: exists))
        }
        return BatchImportPreview(parsedWords: candidates, newCount: newCount, existingCount: existingCount)
    }

    @discardableResult
    public func batchImportCramWords(rawText: String, tagName: String?, now: Date = Date()) throws -> BatchImportResult {
        let preview = try previewBatchImport(rawText: rawText)
        let cleanedTag = tagName.map(UserDatabase.normalizeTagName).flatMap { $0.isEmpty ? nil : $0 }

        var newEntries: [VocabEntry] = []
        var existingTaggedEntries: [VocabEntry] = []
        guard !preview.parsedWords.isEmpty else {
            return BatchImportResult(tagName: cleanedTag, newEntries: [], existingTaggedEntries: [])
        }

        try userDB.inTransaction {
            let tagId = try cleanedTag.map { try userDB.ensureTag(name: $0, now: now) }
            let existingByLemma = Dictionary(
                try userDB.fetchVocabEntries(forLemmas: preview.parsedWords.map(\.lemma))
                    .filter { !$0.isProperNoun }
                    .map { ($0.lemma, $0) },
                uniquingKeysWith: { first, _ in first }
            )

            for candidate in preview.parsedWords {
                if let existing = existingByLemma[candidate.lemma], existing.entryKind != .ignored {
                    if let tagId { try userDB.attachTag(tagId: tagId, toEntryId: existing.id, now: now) }
                    existingTaggedEntries.append(existing)
                } else {
                    let existingIgnored = existingByLemma[candidate.lemma]
                    let saved = try userDB.upsertVocabEntry(
                        buildVocabEntry(
                            id: existingIgnored?.id,
                            lemma: candidate.lemma,
                            displayForm: candidate.displayForm,
                            entryKind: .cramStaged,
                            createdAt: now,
                            updatedAt: now
                        )
                    )
                    if let tagId { try userDB.attachTag(tagId: tagId, toEntryId: saved.id, now: now) }
                    newEntries.append(saved)
                }
            }

            if let cleanedTag, !newEntries.isEmpty {
                try userDB.resetTagCramActivity(name: cleanedTag, now: now)
            }
        }

        return BatchImportResult(tagName: cleanedTag, newEntries: newEntries, existingTaggedEntries: existingTaggedEntries)
    }

    @discardableResult
    public func setVocabStatusStage(
        lemma: String,
        stage: VocabStatusStage,
        displayForm: String? = nil,
        origin: VocabOrigin = .manual,
        now: Date = Date()
    ) throws -> VocabEntry {
        let normalized = try requireNormalizedLemma(lemma)
        let desiredRetention = try cachedPreferences().desiredRetention

        return try userDB.inTransaction {
            let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            let resolvedDisplay = (displayForm?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
                ?? existing?.displayForm ?? normalized

            switch stage {
            case .cramStaged:
                return try userDB.upsertVocabEntry(
                    buildVocabEntry(
                        id: existing?.id,
                        lemma: normalized,
                        displayForm: resolvedDisplay,
                        entryKind: .cramStaged,
                        origin: entryOrigin(existing, fallback: origin),
                        createdAt: existing?.createdAt ?? now,
                        updatedAt: now
                    )
                )

            case .unknown, .learning, .mastered:
                let targetFamiliarity = stage.familiarity ?? .unknown
                let wasCramOrNew = (existing == nil || existing?.entryKind == .cramStaged || existing?.entryKind == .ignored)
                let current: VocabEntry?
                if existing == nil || existing?.entryKind != .active {
                    current = try collectActiveWord(
                        lemma: normalized,
                        displayForm: resolvedDisplay,
                        origin: entryOrigin(existing, fallback: origin),
                        now: now
                    )
                } else {
                    current = existing
                }

                let fsrsCard: FSRSCardState
                if wasCramOrNew {
                    let initRating: ExtendedInitialRating = switch targetFamiliarity {
                    case .unknown: .unknown
                    case .learning: .learning
                    case .mastered: .mastered
                    }
                    fsrsCard = FSRSEngine.reviewExtendedInitial(rating: initRating, desiredRetention: desiredRetention, now: now).card
                } else {
                    fsrsCard = FSRSEngine.calibrateManualFamiliarity(
                        targetFamiliarity, current: current.map(FSRSCardState.init(entry:)), now: now
                    )
                }

                return try userDB.upsertVocabEntry(
                    buildVocabEntry(
                        id: current?.id ?? existing?.id,
                        lemma: normalized,
                        displayForm: current?.displayForm ?? resolvedDisplay,
                        entryKind: .active,
                        familiarity: targetFamiliarity,
                        fsrs: fsrsCard,
                        lastFsrsUpgradeAt: current?.lastFsrsUpgradeAt ?? existing?.lastFsrsUpgradeAt,
                        origin: entryOrigin(current ?? existing, fallback: origin),
                        createdAt: current?.createdAt ?? existing?.createdAt ?? now,
                        updatedAt: now
                    )
                )
            }
        }
    }

    public static func parseBatchWordItems(from rawText: String) -> [String] {
        var results: [String] = []
        for chunk in rawText.components(separatedBy: batchSeparators) {
            var s = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty else { continue }
            let nsLen = (s as NSString).length
            if let match = batchPrefixRegex.firstMatch(in: s, range: NSRange(location: 0, length: nsLen)),
               let swiftRange = Range(match.range, in: s) {
                s.removeSubrange(swiftRange)
            }
            s = s.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: batchTrimPunct)
            let collapsed = s.split(whereSeparator: \.isWhitespace).map(String.init).joined(separator: " ")
            guard !collapsed.isEmpty, WordTokenizer.containsASCIILetter(collapsed) else { continue }
            results.append(collapsed)
        }
        return results
    }

    // MARK: - Tag Cram Quiz & Dual-Track FSRS Isolation (#52)

    public func buildTagCramRound(tagName: String, now: Date = Date()) throws -> [QuizCardItem] {
        let entries = try userDB.fetchVocabEntries(forTagName: tagName).filter { !$0.isProperNoun }
        guard !entries.isEmpty else { return [] }
        try userDB.touchTagLastCrammed(name: tagName, now: now)
        return try makeQuizCards(for: entries.map { ($0, false) })
    }

    @discardableResult
    public func recordTagCramReview(
        lemma: String,
        isProperNoun: Bool = false,
        rating: FSRSRating,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> TagCramReviewResult {
        let normalized = try requireNormalizedLemma(lemma)
        guard let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: isProperNoun) else {
            throw ReadingCoreError.invalidInput("找不到詞條 \(normalized)")
        }

        guard !existing.isProperNoun && existing.entryKind == .active else {
            return TagCramReviewResult(
                entry: existing, outcome: nil, didMutateFSRS: false,
                shouldRequeueInRound: rating == .again,
                intervalLabel: rating == .again ? "本輪重考（不寫入 FSRS）" : "過關（不寫入 FSRS）"
            )
        }

        let desiredRetention = try cachedPreferences().desiredRetention

        switch rating {
        case .again:
            let rawOutcome = FSRSEngine.review(
                card: FSRSCardState(entry: existing), rating: .again, desiredRetention: desiredRetention, failedToday: true, now: now
            )
            let dueTomorrow = now.addingTimeInterval(FSRSEngine.secondsPerDay)
            let tomorrowCard = FSRSCardState(
                entryKind: .active, familiarity: .unknown,
                stability: rawOutcome.card.stability, difficulty: rawOutcome.card.difficulty,
                dueAt: dueTomorrow, reps: rawOutcome.card.reps, lapses: rawOutcome.card.lapses, lastReviewAt: now
            )
            let outcome = FSRSReviewOutcome(
                card: tomorrowCard, entryKind: .active, familiarity: .unknown,
                intervalDays: 1.0, retrievabilityBefore: rawOutcome.retrievabilityBefore
            )
            let saved = try userDB.upsertVocabEntry(
                buildVocabEntry(
                    id: existing.id, lemma: existing.lemma, displayForm: existing.displayForm,
                    entryKind: .active, familiarity: .unknown, properNote: existing.properNote,
                    extendedSourceLemma: existing.extendedSourceLemma, fsrs: tomorrowCard,
                    lastFsrsUpgradeAt: existing.lastFsrsUpgradeAt, origin: entryOrigin(existing),
                    createdAt: existing.createdAt, updatedAt: now
                )
            )
            return TagCramReviewResult(entry: saved, outcome: outcome, didMutateFSRS: true, shouldRequeueInRound: true, intervalLabel: "本輪重考 · 明天到期")

        case .good:
            let upgradedToday = existing.lastFsrsUpgradeAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false
            guard isActiveEntryDue(existing, at: now) && !upgradedToday else {
                return TagCramReviewResult(entry: existing, outcome: nil, didMutateFSRS: false, shouldRequeueInRound: false, intervalLabel: "考前練習（不變動排程）")
            }

            let outcome = FSRSEngine.review(
                card: FSRSCardState(entry: existing), rating: .good, desiredRetention: desiredRetention, failedToday: false, now: now
            )
            let saved = try userDB.upsertVocabEntry(
                buildVocabEntry(
                    id: existing.id, lemma: existing.lemma, displayForm: existing.displayForm,
                    entryKind: .active, familiarity: outcome.familiarity, properNote: existing.properNote,
                    extendedSourceLemma: existing.extendedSourceLemma, fsrs: outcome.card,
                    lastFsrsUpgradeAt: now, origin: entryOrigin(existing),
                    createdAt: existing.createdAt, updatedAt: now
                )
            )
            let days = max(1, Int(outcome.intervalDays.rounded()))
            return TagCramReviewResult(entry: saved, outcome: outcome, didMutateFSRS: true, shouldRequeueInRound: false, intervalLabel: "今日升級 · \(days) 天後")
        }
    }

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
        if rating == .again { return "退回不會 · 明天到期" }
        let upgradedToday = entry.lastFsrsUpgradeAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false
        if isActiveEntryDue(entry, at: now) && !upgradedToday {
            let retention = (try? cachedPreferences().desiredRetention) ?? FSRSEngine.defaultDesiredRetention
            let outcome = FSRSEngine.review(
                card: FSRSCardState(entry: entry), rating: .good, desiredRetention: retention, failedToday: false, now: now
            )
            return "今日同步升級 · \(max(1, Int(outcome.intervalDays.rounded()))) 天後"
        }
        return "考前練習（不變動排程）"
    }

    // MARK: - Cram Staging 7-Day Auto-Handoff & Manual Handoff (#53)

    public static let cramAutoHandoffDays: Double = TagHandoffMeta.autoHandoffDays
    public static let maxHandedOffCramPerDailyRound: Int = 2

    public func handOffTagToLongTermReview(tagName: String, now: Date = Date()) throws {
        try userDB.markTagHandedOff(name: tagName, now: now)
    }

    public func handedOffCramEntries(
        from entries: [VocabEntry]? = nil,
        excludingLemmas: Set<String> = [],
        now: Date = Date()
    ) throws -> [VocabEntry] {
        let allEntries = try entries ?? userDB.fetchAllVocabEntries(includeIgnored: false)
        let cramEntries = allEntries.filter {
            !$0.isProperNoun && $0.entryKind == .cramStaged && !excludingLemmas.contains($0.lemma.lowercased())
        }
        guard !cramEntries.isEmpty else { return [] }

        let entryTagMap = try userDB.fetchAllEntryTagMap()
        let tagMetaMap = try userDB.fetchTagHandoffMetaMap()

        return cramEntries
            .filter { entry in
                let tags = entryTagMap[entry.id] ?? []
                if tags.isEmpty { return true }
                return tags.contains { tagMetaMap[$0.lowercased()]?.isHandedOff(at: now) ?? false }
            }
            .sorted { lhs, rhs in
                lhs.createdAt != rhs.createdAt ? lhs.createdAt < rhs.createdAt : lhs.lemma < rhs.lemma
            }
    }
}
