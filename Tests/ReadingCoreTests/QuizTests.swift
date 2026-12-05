import XCTest
@testable import ReadingCore

final class QuizTests: XCTestCase {
    private let baseNow = Date(timeIntervalSince1970: 1_760_000_000)

    private func makeService(withSampleDict: Bool = true) throws -> (service: ReadingService, userDB: UserDatabase) {
        let userDB = try UserDatabase(path: ":memory:")
        let refDict = withSampleDict ? try TestFixtureBuilder.makeSampleReferenceDictionary() : nil
        let service = ReadingService(userDB: userDB, referenceDictionary: refDict)
        return (service, userDB)
    }

    private func insertVocab(
        into userDB: UserDatabase,
        lemma: String,
        entryKind: VocabEntryKind = .active,
        familiarity: Familiarity? = .unknown,
        isProperNoun: Bool = false,
        extendedSourceLemma: String? = nil,
        stability: Double = 2.0,
        difficulty: Double = 5.0,
        dueAt: Date?,
        reps: Int = 1,
        lapses: Int = 0,
        lastReviewAt: Date? = nil,
        now: Date
    ) throws -> VocabEntry {
        let entry = VocabEntry(
            id: UUID().uuidString,
            lemma: lemma,
            displayForm: lemma,
            isProperNoun: isProperNoun,
            entryKind: entryKind,
            familiarity: familiarity,
            properNote: isProperNoun ? "專有名詞" : "",
            extendedSourceLemma: extendedSourceLemma,
            fsrsStability: stability,
            fsrsDifficulty: difficulty,
            fsrsDueAt: dueAt,
            fsrsReps: reps,
            fsrsLapses: lapses,
            fsrsLastReviewAt: lastReviewAt,
            createdAt: now,
            updatedAt: now
        )
        return try userDB.upsertVocabEntry(entry)
    }

    // MARK: - #36.1 Due Active Count (Sidebar Badge)

    func testDueActiveCountExcludesExtendedProperIgnoredAndFutureDue() throws {
        let (service, userDB) = try makeService()
        let day = FSRSEngine.secondsPerDay

        // 1. Collect "adapt" (due now, auto-creates pos_family + related extended words)
        _ = try service.collectActiveWord(lemma: "adapt", now: baseNow)
        // 2. Active word due in the past
        _ = try insertVocab(
            into: userDB,
            lemma: "go",
            entryKind: .active,
            familiarity: .learning,
            dueAt: baseNow.addingTimeInterval(-day),
            lastReviewAt: baseNow.addingTimeInterval(-3 * day),
            now: baseNow
        )
        // 3. Active word due in the future (must NOT be counted)
        _ = try insertVocab(
            into: userDB,
            lemma: "model",
            entryKind: .active,
            familiarity: .mastered,
            dueAt: baseNow.addingTimeInterval(10 * day),
            lastReviewAt: baseNow,
            now: baseNow
        )
        // 4. Proper noun (must NOT be counted)
        _ = try service.markAsProperNoun(lemma: "transformer", displayForm: "Transformer", note: "架構", now: baseNow)
        // 5. Ignored word (must NOT be counted)
        _ = try service.markAsIgnored(lemma: "language", now: baseNow)

        let dueCount = try service.dueActiveQuizCount(now: baseNow)
        XCTAssertEqual(dueCount, 2, "Sidebar badge must count ONLY due active words (adapt + go)")

        let summary = try service.quizHomeSummary(scope: QuizScopeOptions(), now: baseNow)
        XCTAssertEqual(summary.dueActiveCount, 2)
        XCTAssertGreaterThan(summary.posFamilyAvailableCount, 0)
        XCTAssertGreaterThan(summary.relatedAvailableCount, 0)
        XCTAssertEqual(summary.nextRoundCount, 2)
        XCTAssertEqual(summary.earlyPracticeAvailableCount, 1, "Only model is future-due active")
    }

    // MARK: - #36.2 Descending Retrievability & WordFreq Tie-Breaker

    func testDueActivePoolSortedByDescendingRetrievabilityThenWordFreq() throws {
        let (service, userDB) = try makeService()
        let day = FSRSEngine.secondsPerDay

        // Card A ("reshape", freq 4.3): stability 5d, reviewed 5d ago -> R ~ 0.90 (HIGHEST R)
        _ = try insertVocab(
            into: userDB,
            lemma: "reshape",
            stability: 5.0,
            dueAt: baseNow,
            lastReviewAt: baseNow.addingTimeInterval(-5 * day),
            now: baseNow
        )
        // Card B ("transformer", freq 4.4): stability 5d, reviewed 25d ago -> R ~ 0.70 (LOWEST R)
        _ = try insertVocab(
            into: userDB,
            lemma: "transformer",
            stability: 5.0,
            dueAt: baseNow.addingTimeInterval(-20 * day),
            lastReviewAt: baseNow.addingTimeInterval(-25 * day),
            now: baseNow
        )
        // Card C ("go", freq 6.5) & Card D ("model", freq 5.8) & Card E ("customrare", absent from dict):
        // All have identical stability=5.0 and elapsed=10d -> EQUAL R (~0.83), must tie-break by wordFreq desc!
        for lemma in ["customrare", "model", "go"] {
            _ = try insertVocab(
                into: userDB,
                lemma: lemma,
                stability: 5.0,
                dueAt: baseNow.addingTimeInterval(-5 * day),
                lastReviewAt: baseNow.addingTimeInterval(-10 * day),
                now: baseNow
            )
        }

        let round = try service.buildQuizRound(now: baseNow)
        let order = round.map(\.lemma)
        XCTAssertEqual(
            order,
            ["reshape", "go", "model", "customrare", "transformer"],
            "Due active words must be sorted by Descending Retrievability first, then offline wordFreq desc (missing freq last)"
        )
    }

    // MARK: - #36.3 Extended Word Cap (Max 5 Unless Active < 15)

    func testExtendedCapLimitsToFiveWhenEnoughDueActive() throws {
        let (service, userDB) = try makeService(withSampleDict: false)

        for i in 1...20 {
            _ = try insertVocab(
                into: userDB,
                lemma: String(format: "active%02d", i),
                entryKind: .active,
                familiarity: .unknown,
                dueAt: baseNow,
                lastReviewAt: baseNow,
                now: baseNow
            )
        }
        for i in 1...8 {
            _ = try insertVocab(
                into: userDB,
                lemma: String(format: "pos%02d", i),
                entryKind: .posFamily,
                familiarity: nil,
                extendedSourceLemma: String(format: "parentp%02d", i),
                stability: 0,
                dueAt: nil,
                reps: 0,
                now: baseNow
            )
        }
        for i in 1...8 {
            _ = try insertVocab(
                into: userDB,
                lemma: String(format: "rel%02d", i),
                entryKind: .related,
                familiarity: nil,
                extendedSourceLemma: String(format: "parentr%02d", i),
                stability: 0,
                dueAt: nil,
                reps: 0,
                now: baseNow
            )
        }

        // Unchecked -> 20 active, 0 extended
        let activeOnly = try service.buildQuizRound(scope: QuizScopeOptions(), now: baseNow)
        XCTAssertEqual(activeOnly.count, 20)
        XCTAssertTrue(activeOnly.allSatisfy { $0.entry.entryKind == .active })

        // Both checked -> 15 active + 5 extended = 20
        let mixed = try service.buildQuizRound(
            scope: QuizScopeOptions(includePosFamily: true, includeRelated: true),
            now: baseNow
        )
        XCTAssertEqual(mixed.count, 20)
        let activeCount = mixed.filter { $0.entry.entryKind == .active }.count
        let extCount = mixed.filter { $0.entry.entryKind.isExtended }.count
        XCTAssertEqual(activeCount, 15)
        XCTAssertEqual(extCount, 5)
    }

    func testExtendedFillsUpToTwentyWhenDueActiveFewerThanFifteen() throws {
        let (service, userDB) = try makeService(withSampleDict: false)

        for i in 1...10 {
            _ = try insertVocab(
                into: userDB,
                lemma: String(format: "active%02d", i),
                entryKind: .active,
                familiarity: .unknown,
                dueAt: baseNow,
                lastReviewAt: baseNow,
                now: baseNow
            )
        }
        for i in 1...15 {
            _ = try insertVocab(
                into: userDB,
                lemma: String(format: "ext%02d", i),
                entryKind: i % 2 == 0 ? .posFamily : .related,
                familiarity: nil,
                extendedSourceLemma: String(format: "src%02d", i),
                stability: 0,
                dueAt: nil,
                reps: 0,
                now: baseNow
            )
        }

        let round = try service.buildQuizRound(
            scope: QuizScopeOptions(includePosFamily: true, includeRelated: true),
            now: baseNow
        )
        XCTAssertEqual(round.count, 20)
        XCTAssertEqual(round.filter { $0.entry.entryKind == .active }.count, 10)
        XCTAssertEqual(round.filter { $0.entry.entryKind.isExtended }.count, 10)
    }

    // MARK: - #36.4 Sibling Dispersion

    func testSiblingDispersionPreventsParentAndChildrenOrSiblingsInSameRound() throws {
        let (service, userDB) = try makeService()
        let day = FSRSEngine.secondsPerDay

        // Collecting "adapt" auto-imports pos_family ("adaptation", "adaptive", ...) and related ("adjust", "adopt", ...)
        _ = try service.collectActiveWord(lemma: "adapt", now: baseNow)

        // When "adapt" is due and extended checkboxes are enabled, NONE of its children may appear in the same round.
        let roundWithParent = try service.buildQuizRound(
            scope: QuizScopeOptions(includePosFamily: true, includeRelated: true),
            now: baseNow
        )
        XCTAssertEqual(roundWithParent.map(\.lemma), ["adapt"], "Children of adapt must be dispersed out of adapt's round")

        // Defer "adapt" to the future so only its extended children are eligible: at most ONE sibling from adapt's cluster!
        _ = try service.setFamiliarity(lemma: "adapt", familiarity: .mastered, now: baseNow)
        let roundWithoutParent = try service.buildQuizRound(
            scope: QuizScopeOptions(includePosFamily: true, includeRelated: true),
            now: baseNow
        )
        XCTAssertEqual(roundWithoutParent.count, 1, "At most one sibling sharing parent cluster 'adapt' may appear in a round")
        XCTAssertEqual(roundWithoutParent.first?.entry.extendedSourceLemma, "adapt")

        // Even if "adaptation" is promoted to active (extendedSourceLemma == nil) and both adapt & adaptation are due,
        // vocab_relations keeps them dispersed!
        _ = try service.setFamiliarity(lemma: "adapt", familiarity: .unknown, now: baseNow)
        _ = try service.recordQuizReview(lemma: "adaptation", rating: .again, now: baseNow)
        let promotedAdaptation = try XCTUnwrap(try userDB.fetchVocabEntry(lemma: "adaptation", isProperNoun: false))
        XCTAssertEqual(promotedAdaptation.entryKind, .active)
        XCTAssertNil(promotedAdaptation.extendedSourceLemma)

        let roundAfterPromotion = try service.buildQuizRound(
            scope: QuizScopeOptions(),
            now: baseNow.addingTimeInterval(day * 1.1)
        )
        let lemmas = Set(roundAfterPromotion.map(\.lemma))
        XCTAssertFalse(
            lemmas.contains("adapt") && lemmas.contains("adaptation"),
            "Promoted sibling must still be dispersed from parent via vocab_relations"
        )
    }

    // MARK: - #36.5 Early Practice Ordering

    func testEarlyPracticeDrawsNearestUpcomingDueDatesRespectingCapAndSiblings() throws {
        let (service, userDB) = try makeService(withSampleDict: false)
        let day = FSRSEngine.secondsPerDay

        _ = try insertVocab(into: userDB, lemma: "soon", familiarity: .learning, dueAt: baseNow.addingTimeInterval(1 * day), lastReviewAt: baseNow, now: baseNow)
        _ = try insertVocab(into: userDB, lemma: "later", familiarity: .mastered, dueAt: baseNow.addingTimeInterval(10 * day), lastReviewAt: baseNow, now: baseNow)
        _ = try insertVocab(into: userDB, lemma: "medium", familiarity: .learning, dueAt: baseNow.addingTimeInterval(3 * day), lastReviewAt: baseNow, now: baseNow)
        // Extended sibling of "soon" should be dispersed
        _ = try insertVocab(
            into: userDB,
            lemma: "sooner",
            entryKind: .posFamily,
            familiarity: nil,
            extendedSourceLemma: "soon",
            stability: 0,
            dueAt: nil,
            reps: 0,
            now: baseNow
        )
        // Independent extended word should be allowed when checkbox is enabled
        _ = try insertVocab(
            into: userDB,
            lemma: "otherpos",
            entryKind: .posFamily,
            familiarity: nil,
            extendedSourceLemma: "other",
            stability: 0,
            dueAt: nil,
            reps: 0,
            now: baseNow
        )

        let earlyActiveOnly = try service.buildEarlyPracticeRound(scope: QuizScopeOptions(), now: baseNow)
        XCTAssertEqual(earlyActiveOnly.map(\.lemma), ["soon", "medium", "later"])

        let earlyWithPos = try service.buildEarlyPracticeRound(
            scope: QuizScopeOptions(includePosFamily: true, includeRelated: false),
            now: baseNow
        )
        XCTAssertEqual(earlyWithPos.map(\.lemma), ["soon", "medium", "later", "otherpos"])
        XCTAssertFalse(earlyWithPos.map(\.lemma).contains("sooner"), "Sibling of 'soon' must still be dispersed in early practice")
    }

    // MARK: - #36.6 Hint Sentence Resolution (Article Source First, Dictionary Fallback)

    func testHintSentencePrefersSourceArticleThenFallsBackToDictionaryExample() throws {
        let (service, _) = try makeService()
        _ = try service.importArticle(
            title: "Design Note",
            rawBody: "Great systems adapt gracefully under heavy load.",
            now: baseNow
        )
        let adaptEntry = try service.collectActiveWord(lemma: "adapt", now: baseNow)
        let goEntry = try service.collectActiveWord(lemma: "go", now: baseNow)

        let adaptCard = try service.makeQuizCard(for: adaptEntry)
        let adaptHint = try XCTUnwrap(adaptCard.hintSentence)
        XCTAssertTrue(adaptHint.isFromArticle)
        XCTAssertEqual(adaptHint.sentence, "Great systems adapt gracefully under heavy load.")
        XCTAssertTrue(adaptHint.sourceLabel.contains("Design Note"))

        let goCard = try service.makeQuizCard(for: goEntry)
        let goHint = try XCTUnwrap(goCard.hintSentence)
        XCTAssertFalse(goHint.isFromArticle)
        XCTAssertEqual(goHint.sentence, "They went home early.")
        XCTAssertEqual(goHint.sourceLabel, "離線詞典例句提示")
    }

    // MARK: - #36.7 Extended Promotion & Same-Day Retry Persistence

    func testExtendedPromotionAndSameDayRetryCap() throws {
        let (service, userDB) = try makeService()
        _ = try service.collectActiveWord(lemma: "adapt", now: baseNow)

        // Extended pos_family rated Good -> immediately becomes active(.learning)
        let (promotedGood, goodOutcome) = try service.recordQuizReview(lemma: "adaptation", rating: .good, now: baseNow)
        XCTAssertEqual(promotedGood.entryKind, .active)
        XCTAssertEqual(promotedGood.familiarity, .learning)
        XCTAssertEqual(goodOutcome.entryKind, .active)
        XCTAssertGreaterThan(promotedGood.fsrsStability, 0)
        XCTAssertNotNil(promotedGood.fsrsDueAt)

        // Extended related rated Again -> immediately becomes active(.unknown)
        let (promotedAgain, _) = try service.recordQuizReview(lemma: "adopt", rating: .again, now: baseNow)
        XCTAssertEqual(promotedAgain.entryKind, .active)
        XCTAssertEqual(promotedAgain.familiarity, .unknown)

        // Active word: mastered -> Again -> learning; then same-day Good -> stays learning & due = +1d
        _ = try service.setFamiliarity(lemma: "go", familiarity: .mastered, now: baseNow)
        let (afterFail, _) = try service.recordQuizReview(lemma: "go", rating: .again, failedToday: false, now: baseNow)
        XCTAssertEqual(afterFail.familiarity, .learning)

        let fiveMinsLater = baseNow.addingTimeInterval(300)
        let (afterRetry, retryOutcome) = try service.recordQuizReview(
            lemma: "go",
            rating: .good,
            failedToday: true,
            now: fiveMinsLater
        )
        XCTAssertEqual(afterRetry.familiarity, .unknown, "Phase 2.5 (#41): same-day retry must stay unknown (red)")
        XCTAssertEqual(retryOutcome.intervalDays, 1.0, accuracy: 1e-6)
        let persisted = try XCTUnwrap(try userDB.fetchVocabEntry(lemma: "go", isProperNoun: false))
        XCTAssertEqual(persisted.fsrsDueAt?.timeIntervalSince(fiveMinsLater) ?? 0, FSRSEngine.secondsPerDay, accuracy: 1.0)
    }

    func testExtendedThreeKeyReviewAndSnapshotRollback() throws {
        let (service, userDB) = try makeService()
        _ = try service.collectActiveWord(lemma: "adapt", now: baseNow)
        // Defer adapt so today's dueActiveQuizCount starts at 0
        _ = try service.setFamiliarity(lemma: "adapt", familiarity: .mastered, now: baseNow)
        XCTAssertEqual(try service.dueActiveQuizCount(now: baseNow), 0)

        let preSnap = try XCTUnwrap(try service.vocabEntry(lemma: "adaptation", isProperNoun: false))
        XCTAssertEqual(preSnap.entryKind, .posFamily)

        // Extended rated .unknown -> active(.unknown), due tomorrow (+1d), dueActiveQuizCount stays 0!
        let (promotedUnknown, unknownOut) = try service.recordExtendedQuizReview(lemma: "adaptation", rating: .unknown, now: baseNow)
        XCTAssertEqual(promotedUnknown.entryKind, .active)
        XCTAssertEqual(promotedUnknown.familiarity, .unknown)
        XCTAssertEqual(unknownOut.intervalDays, 1.0, accuracy: 1e-6)
        XCTAssertEqual(try service.dueActiveQuizCount(now: baseNow), 0, "Newly failed extended word must NOT reflow into today's due count")

        // Snapshot rollback restores exact pre-answer state without double counting reps/lapses
        try service.restoreVocabEntrySnapshot(preSnap, lemma: "adaptation")
        let restored = try XCTUnwrap(try userDB.fetchVocabEntry(lemma: "adaptation", isProperNoun: false))
        XCTAssertEqual(restored.entryKind, .posFamily)
        XCTAssertNil(restored.familiarity)
        XCTAssertEqual(restored.fsrsReps, 0)
        XCTAssertEqual(restored.fsrsLapses, 0)

        // Re-rate as .mastered -> active(.mastered), reps == 1, lapses == 0, due +30d
        let (promotedMastered, masteredOut) = try service.recordExtendedQuizReview(lemma: "adaptation", rating: .mastered, now: baseNow)
        XCTAssertEqual(promotedMastered.entryKind, .active)
        XCTAssertEqual(promotedMastered.familiarity, .mastered)
        XCTAssertEqual(promotedMastered.fsrsReps, 1)
        XCTAssertEqual(promotedMastered.fsrsLapses, 0)
        XCTAssertEqual(masteredOut.intervalDays, 30.0, accuracy: 1e-6)
    }

    // MARK: - #37.1 Continuation Round Boundary: <5 Wrong Fills to 20

    func testContinuationRoundBoundaryLessThanFiveWrongFillsToTwenty() throws {
        let (service, userDB) = try makeService(withSampleDict: false)

        for i in 1...2 {
            _ = try insertVocab(
                into: userDB,
                lemma: String(format: "wrong%02d", i),
                difficulty: 8.0 + Double(i),
                dueAt: baseNow,
                lastReviewAt: baseNow,
                now: baseNow
            )
        }
        for i in 1...22 {
            _ = try insertVocab(
                into: userDB,
                lemma: String(format: "fresh%02d", i),
                difficulty: 5.0,
                dueAt: baseNow,
                lastReviewAt: baseNow,
                now: baseNow
            )
        }

        let plan = try service.buildContinuationRound(
            roundWrongLemmas: ["wrong01", "wrong02"],
            accumulatedWrongLemmas: ["wrong01", "wrong02"],
            sessionGoodLemmas: [],
            now: baseNow
        )

        XCTAssertEqual(plan.totalCount, 20)
        XCTAssertEqual(plan.carryOverLemmas, ["wrong02", "wrong01"], "Carry-overs sorted by FSRS difficulty D descending")
        XCTAssertEqual(plan.freshDueLemmas.count, 18, "<5 wrong must fill remaining slots with fresh due words up to 20")
        XCTAssertTrue(plan.deferredWrongLemmas.isEmpty)

        // Verify even interleaving (not clumped at indices 0..1 or 18..19)
        let carryIndices = plan.cards.enumerated().compactMap { idx, card in
            plan.carryOverLemmas.contains(card.lemma) ? idx : nil
        }
        XCTAssertEqual(carryIndices.count, 2)
        XCTAssertGreaterThan(carryIndices[1] - carryIndices[0], 3, "Carry-over cards should be evenly interleaved")
    }

    // MARK: - #37.2 Continuation Round Boundary: >5 Wrong Picks Top 5 by D & Defers Overflow

    func testContinuationRoundBoundaryMoreThanFiveWrongTakesHighestDifficultyAndKeepsOverflow() throws {
        let (service, userDB) = try makeService(withSampleDict: false)

        // 8 wrong words with difficulties 2.0 ... 9.0
        for i in 1...8 {
            _ = try insertVocab(
                into: userDB,
                lemma: String(format: "w%02d", i),
                difficulty: Double(i + 1),
                dueAt: baseNow,
                lastReviewAt: baseNow,
                now: baseNow
            )
        }
        for i in 1...20 {
            _ = try insertVocab(
                into: userDB,
                lemma: String(format: "f%02d", i),
                difficulty: 5.0,
                dueAt: baseNow,
                lastReviewAt: baseNow,
                now: baseNow
            )
        }

        let allWrong = (1...8).map { String(format: "w%02d", $0) }
        let plan = try service.buildContinuationRound(
            roundWrongLemmas: allWrong,
            accumulatedWrongLemmas: allWrong,
            sessionGoodLemmas: [],
            now: baseNow
        )

        XCTAssertEqual(plan.totalCount, 20)
        XCTAssertEqual(plan.carryOverLemmas, ["w08", "w07", "w06", "w05", "w04"], "Must pick top 5 highest-difficulty wrong cards")
        XCTAssertEqual(plan.deferredWrongLemmas, ["w03", "w02", "w01"], "Remaining 3 wrong cards stay in accumulated wrong pool")
        XCTAssertEqual(plan.freshDueLemmas.count, 15)
        XCTAssertTrue(
            Set(plan.freshDueLemmas).isDisjoint(with: Set(plan.deferredWrongLemmas)),
            "Deferred overflow wrong cards must NOT leak into fresh due slots"
        )
    }

    // MARK: - #37.3 Continuation Round Boundary: Insufficient Fresh Due Never Pulls Future Cards

    func testContinuationRoundWhenFreshDueInsufficientDoesNotPullFutureCards() throws {
        let (service, userDB) = try makeService(withSampleDict: false)
        let day = FSRSEngine.secondsPerDay

        for i in 1...3 {
            _ = try insertVocab(into: userDB, lemma: "w\(i)", difficulty: 7.0, dueAt: baseNow, lastReviewAt: baseNow, now: baseNow)
        }
        for i in 1...4 {
            _ = try insertVocab(into: userDB, lemma: "due\(i)", difficulty: 5.0, dueAt: baseNow, lastReviewAt: baseNow, now: baseNow)
        }
        for i in 1...10 {
            _ = try insertVocab(
                into: userDB,
                lemma: "future\(i)",
                familiarity: .learning,
                difficulty: 5.0,
                dueAt: baseNow.addingTimeInterval(Double(i) * day),
                lastReviewAt: baseNow,
                now: baseNow
            )
        }

        let plan = try service.buildContinuationRound(
            roundWrongLemmas: ["w1", "w2", "w3"],
            accumulatedWrongLemmas: ["w1", "w2", "w3"],
            sessionGoodLemmas: [],
            now: baseNow
        )

        XCTAssertEqual(plan.totalCount, 7, "Should emit only 3 carry-over + 4 fresh due = 7")
        XCTAssertEqual(plan.carryOverLemmas.count, 3)
        XCTAssertEqual(plan.freshDueLemmas.count, 4)
        XCTAssertFalse(plan.cards.contains { $0.lemma.hasPrefix("future") }, "Continuation must NEVER pull not-yet-due cards")
    }

    // MARK: - #37.4 Continuation Sibling Dispersion & Wrapup Interleaving

    func testContinuationRespectsSiblingDispersionAndWrapupInterleavesAnchors() throws {
        let (service, userDB) = try makeService()
        _ = try service.collectActiveWord(lemma: "adapt", now: baseNow)
        _ = try service.collectActiveWord(lemma: "go", now: baseNow)
        _ = try service.collectActiveWord(lemma: "model", now: baseNow)

        // Carry-over is "adapt" -> its extended siblings ("adaptation", "adopt") must be dispersed from fresh slice
        let plan = try service.buildContinuationRound(
            roundWrongLemmas: ["adapt"],
            accumulatedWrongLemmas: ["adapt"],
            sessionGoodLemmas: [],
            scope: QuizScopeOptions(includePosFamily: true, includeRelated: true),
            now: baseNow
        )
        let lemmas = Set(plan.cards.map(\.lemma))
        XCTAssertTrue(lemmas.contains("adapt"))
        XCTAssertFalse(lemmas.contains("adaptation"))
        XCTAssertFalse(lemmas.contains("adopt"))

        // Wrapup interleaving: 4 wrong + 2 anchors -> [W1, W2, A1, W3, W4, A2]
        for i in 1...4 {
            _ = try insertVocab(into: userDB, lemma: "err\(i)", difficulty: Double(10 - i), dueAt: baseNow, lastReviewAt: baseNow, now: baseNow)
        }
        for i in 1...2 {
            _ = try insertVocab(into: userDB, lemma: "ok\(i)", familiarity: .mastered, dueAt: baseNow.addingTimeInterval(86400 * 5), lastReviewAt: baseNow, now: baseNow)
        }

        let wrapup = try service.buildWrapupQueue(
            wrongLemmas: ["err1", "err2", "err3", "err4"],
            anchorLemmas: ["ok1", "ok2", "err1"] // err1 must be excluded from anchors
        )
        XCTAssertEqual(wrapup.map(\.lemma), ["err1", "err2", "ok1", "err3", "err4", "ok2"])
        XCTAssertEqual(wrapup.map(\.isAnchor), [false, false, true, false, false, true])
    }
}
