import Foundation
import XCTest
import ReadingCore

final class FSRSTests: XCTestCase {

    func testRetrievabilityFormulaAndBoundaryConditions() {
        // Zero stability -> 0
        XCTAssertEqual(FSRSEngine.retrievability(elapsedDays: 5, stability: 0), 0.0, accuracy: 1e-9)
        // Zero elapsed -> 1.0
        XCTAssertEqual(FSRSEngine.retrievability(elapsedDays: 0, stability: 10), 1.0, accuracy: 1e-9)
        // Exact FSRS identity: R(t = S, S) == 0.90
        XCTAssertEqual(FSRSEngine.retrievability(elapsedDays: 10, stability: 10), 0.90, accuracy: 1e-6)
        XCTAssertEqual(FSRSEngine.retrievability(elapsedDays: 2.5, stability: 2.5), 0.90, accuracy: 1e-6)

        // Strictly decreasing over time
        let r1 = FSRSEngine.retrievability(elapsedDays: 1, stability: 5)
        let r5 = FSRSEngine.retrievability(elapsedDays: 5, stability: 5)
        let r15 = FSRSEngine.retrievability(elapsedDays: 15, stability: 5)
        XCTAssertGreaterThan(r1, r5)
        XCTAssertGreaterThan(r5, r15)
        XCTAssertGreaterThan(r15, 0.0)
    }

    func testBinaryReviewTransitionsAndDesiredRetentionOrdering() {
        let baseDate = Date(timeIntervalSince1970: 1_750_000_000)
        let newCard = FSRSCardState(entryKind: .active, familiarity: .unknown)

        // Desired retention ordering: 0.80 -> longer interval than 0.85 -> longer than 0.90
        let out80 = FSRSEngine.review(card: newCard, rating: .good, desiredRetention: 0.80, now: baseDate)
        let out85 = FSRSEngine.review(card: newCard, rating: .good, desiredRetention: 0.85, now: baseDate)
        let out90 = FSRSEngine.review(card: newCard, rating: .good, desiredRetention: 0.90, now: baseDate)

        XCTAssertGreaterThan(out80.intervalDays, out85.intervalDays)
        XCTAssertGreaterThan(out85.intervalDays, out90.intervalDays)
        XCTAssertEqual(out85.familiarity, .learning)
        XCTAssertEqual(out85.card.reps, 1)
        XCTAssertEqual(out85.card.lapses, 0)
        XCTAssertEqual(out85.card.lastReviewAt, baseDate)

        // Step-by-step upgrade: learning -> mastered on next scheduled review
        let nextReviewDate = baseDate.addingTimeInterval(out85.intervalDays * FSRSEngine.secondsPerDay)
        let secondGood = FSRSEngine.review(
            card: out85.card,
            rating: .good,
            desiredRetention: 0.85,
            now: nextReviewDate
        )
        XCTAssertEqual(secondGood.familiarity, .mastered)
        XCTAssertEqual(secondGood.card.reps, 2)
        XCTAssertGreaterThan(secondGood.card.stability, out85.card.stability)
        XCTAssertGreaterThan(secondGood.intervalDays, out85.intervalDays)

        // Step-by-step downgrade on Again: mastered -> learning, due immediately, lapses += 1
        let lapseDate = nextReviewDate.addingTimeInterval(secondGood.intervalDays * FSRSEngine.secondsPerDay)
        let lapsed = FSRSEngine.review(
            card: secondGood.card,
            rating: .again,
            desiredRetention: 0.85,
            now: lapseDate
        )
        XCTAssertEqual(lapsed.familiarity, .learning)
        XCTAssertEqual(lapsed.card.lapses, 1)
        XCTAssertEqual(lapsed.intervalDays, 0.0)
        XCTAssertEqual(lapsed.card.dueAt, lapseDate)
        XCTAssertLessThan(lapsed.card.stability, secondGood.card.stability)

        // Another Again: learning -> unknown
        let lapsedAgain = FSRSEngine.review(
            card: lapsed.card,
            rating: .again,
            desiredRetention: 0.85,
            now: lapseDate.addingTimeInterval(600)
        )
        XCTAssertEqual(lapsedAgain.familiarity, .unknown)
        XCTAssertEqual(lapsedAgain.card.lapses, 2)

        // Extended card promotion (`posFamily` / `related`)
        let posCard = FSRSCardState(entryKind: .posFamily, familiarity: nil)
        let posGood = FSRSEngine.review(card: posCard, rating: .good, now: baseDate)
        XCTAssertEqual(posGood.entryKind, .active)
        XCTAssertEqual(posGood.familiarity, .learning)

        let relCard = FSRSCardState(entryKind: .related, familiarity: nil)
        let relAgain = FSRSEngine.review(card: relCard, rating: .again, now: baseDate)
        XCTAssertEqual(relAgain.entryKind, .active)
        XCTAssertEqual(relAgain.familiarity, .unknown)
    }

    func testSameDayFailedTodaySafeguardCapsFamiliarityAndDueAtOneDay() {
        let baseDate = Date(timeIntervalSince1970: 1_750_000_000)
        let failedCard = FSRSCardState(
            entryKind: .active,
            familiarity: .learning,
            stability: 12.0,
            difficulty: 5.5,
            dueAt: baseDate,
            reps: 4,
            lapses: 1,
            lastReviewAt: baseDate
        )

        let retryTime = baseDate.addingTimeInterval(600) // 10 minutes later
        let outcome = FSRSEngine.review(
            card: failedCard,
            rating: .good,
            desiredRetention: 0.85,
            failedToday: true,
            now: retryTime
        )

        XCTAssertEqual(outcome.familiarity, .unknown, "Phase 2.5 (#41): same-day pass after failure must stay unknown (red)")
        XCTAssertEqual(outcome.intervalDays, 1.0, accuracy: 1e-6)
        let expectedDue = retryTime.addingTimeInterval(FSRSEngine.secondsPerDay)
        XCTAssertEqual(outcome.card.dueAt?.timeIntervalSince1970 ?? 0, expectedDue.timeIntervalSince1970, accuracy: 1.0)
        XCTAssertEqual(outcome.card.reps, 5)
        XCTAssertEqual(outcome.card.lapses, 1)

        // Next calendar day (failedToday == false): answering Good upgrades unknown -> learning
        let nextDay = retryTime.addingTimeInterval(FSRSEngine.secondsPerDay + 60)
        let nextDayOutcome = FSRSEngine.review(
            card: outcome.card,
            rating: .good,
            desiredRetention: 0.85,
            failedToday: false,
            now: nextDay
        )
        XCTAssertEqual(nextDayOutcome.familiarity, .learning)
    }

    func testExtendedInitialThreeKeyRatingSchedulesAndNoSameDayReflow() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        let unknownOut = FSRSEngine.reviewExtendedInitial(rating: .unknown, desiredRetention: 0.85, now: now)
        XCTAssertEqual(unknownOut.entryKind, .active)
        XCTAssertEqual(unknownOut.familiarity, .unknown)
        XCTAssertEqual(unknownOut.intervalDays, 1.0, accuracy: 1e-6)
        XCTAssertEqual(unknownOut.card.dueAt?.timeIntervalSince(now) ?? 0, FSRSEngine.secondsPerDay, accuracy: 1.0)
        XCTAssertEqual(unknownOut.card.reps, 1)
        XCTAssertEqual(unknownOut.card.lapses, 1)

        for retention in FSRSEngine.supportedRetentions {
            let learningOut = FSRSEngine.reviewExtendedInitial(rating: .learning, desiredRetention: retention, now: now)
            XCTAssertEqual(learningOut.entryKind, .active)
            XCTAssertEqual(learningOut.familiarity, .learning)
            XCTAssertGreaterThanOrEqual(learningOut.intervalDays, 1.0)
            XCTAssertLessThanOrEqual(learningOut.intervalDays, 3.0)
        }

        let masteredOut = FSRSEngine.reviewExtendedInitial(rating: .mastered, desiredRetention: 0.85, now: now)
        XCTAssertEqual(masteredOut.entryKind, .active)
        XCTAssertEqual(masteredOut.familiarity, .mastered)
        XCTAssertEqual(masteredOut.intervalDays, 30.0, accuracy: 1e-6)
        XCTAssertEqual(masteredOut.card.dueAt?.timeIntervalSince(now) ?? 0, 30.0 * FSRSEngine.secondsPerDay, accuracy: 1.0)
    }

    func testManualFamiliarityCalibrationMatchesSpecSchedule() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        let unknownState = FSRSEngine.calibrateManualFamiliarity(.unknown, current: nil, now: now)
        XCTAssertEqual(unknownState.familiarity, .unknown)
        XCTAssertEqual(unknownState.dueAt, now)
        XCTAssertGreaterThan(unknownState.stability, 0)

        let learningState = FSRSEngine.calibrateManualFamiliarity(.learning, current: unknownState, now: now)
        XCTAssertEqual(learningState.familiarity, .learning)
        XCTAssertEqual(
            learningState.dueAt?.timeIntervalSince(now) ?? 0,
            FSRSEngine.secondsPerDay,
            accuracy: 1.0
        )

        let masteredState = FSRSEngine.calibrateManualFamiliarity(.mastered, current: learningState, now: now)
        XCTAssertEqual(masteredState.familiarity, .mastered)
        XCTAssertEqual(
            masteredState.dueAt?.timeIntervalSince(now) ?? 0,
            30.0 * FSRSEngine.secondsPerDay,
            accuracy: 1.0
        )
        XCTAssertGreaterThanOrEqual(masteredState.stability, 30.0)
    }

    func testDatabaseMigrationAddsFsrsLastReviewAtAndPersistsAllSixFields() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reading-fsrs-migration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbPath = tempDir.appendingPathComponent("legacy_fsrs.sqlite").path
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        // Create legacy Phase 1 schema WITHOUT `fsrs_last_review_at`
        do {
            let rawDB = try SQLiteDatabase(path: dbPath, readOnly: false)
            try rawDB.execute(
                """
                CREATE TABLE vocab_entries (
                    id TEXT PRIMARY KEY, lemma TEXT NOT NULL, display_form TEXT NOT NULL,
                    is_proper_noun INTEGER NOT NULL DEFAULT 0, entry_kind TEXT NOT NULL,
                    familiarity TEXT, proper_note TEXT NOT NULL DEFAULT '', extended_source_lemma TEXT,
                    fsrs_stability REAL NOT NULL DEFAULT 0, fsrs_difficulty REAL NOT NULL DEFAULT 0,
                    fsrs_due_at REAL, fsrs_reps INTEGER NOT NULL DEFAULT 0, fsrs_lapses INTEGER NOT NULL DEFAULT 0,
                    created_at REAL NOT NULL, updated_at REAL NOT NULL, deleted_at REAL, lang TEXT NOT NULL DEFAULT 'en',
                    UNIQUE(lemma, is_proper_noun)
                );
                """
            )
            try rawDB.execute(
                "INSERT INTO vocab_entries (id, lemma, display_form, is_proper_noun, entry_kind, familiarity, created_at, updated_at) VALUES ('e1', 'adapt', 'adapt', 0, 'active', 'unknown', ?, ?);",
                bindings: [.real(now.timeIntervalSince1970), .real(now.timeIntervalSince1970)]
            )
        }

        // Opening via ReadingService must auto-add `fsrs_last_review_at` without losing data
        let service = try ReadingService(userDBPath: dbPath)
        let (reviewedEntry, outcome) = try service.recordQuizReview(lemma: "adapt", rating: .good, now: now)
        XCTAssertEqual(reviewedEntry.familiarity, .learning)
        XCTAssertEqual(reviewedEntry.fsrsReps, 1)
        XCTAssertEqual(reviewedEntry.fsrsLapses, 0)
        XCTAssertEqual(reviewedEntry.fsrsStability, outcome.card.stability, accuracy: 1e-6)
        XCTAssertEqual(reviewedEntry.fsrsDifficulty, outcome.card.difficulty, accuracy: 1e-6)
        XCTAssertEqual(reviewedEntry.fsrsDueAt?.timeIntervalSince1970 ?? 0, outcome.card.dueAt?.timeIntervalSince1970 ?? -1, accuracy: 1e-3)
        XCTAssertEqual(reviewedEntry.fsrsLastReviewAt?.timeIntervalSince1970 ?? 0, now.timeIntervalSince1970, accuracy: 1e-3)

        // Manual familiarity change syncs FSRS schedule and writes back all 6 fields
        let manualTime = now.addingTimeInterval(3600)
        let mastered = try service.setFamiliarity(lemma: "adapt", familiarity: .mastered, now: manualTime)
        XCTAssertEqual(mastered.familiarity, .mastered)
        XCTAssertEqual(mastered.fsrsReps, 1, "Manual calibration preserves existing quiz reps")
        XCTAssertEqual(mastered.fsrsDueAt?.timeIntervalSince(manualTime) ?? 0, 30.0 * FSRSEngine.secondsPerDay, accuracy: 1.0)
        XCTAssertEqual(mastered.fsrsLastReviewAt?.timeIntervalSince1970 ?? 0, manualTime.timeIntervalSince1970, accuracy: 1e-3)

        // Reopen from disk to confirm all 6 fields persisted through ON CONFLICT DO UPDATE
        let reopened = try ReadingService(userDBPath: dbPath)
        let fetched = try XCTUnwrap(try reopened.lookupWord(surfaceForm: "adapt").generalEntry)
        XCTAssertEqual(fetched.fsrsStability, mastered.fsrsStability, accuracy: 1e-6)
        XCTAssertEqual(fetched.fsrsDifficulty, mastered.fsrsDifficulty, accuracy: 1e-6)
        XCTAssertEqual(fetched.fsrsDueAt?.timeIntervalSince1970 ?? 0, mastered.fsrsDueAt?.timeIntervalSince1970 ?? -1, accuracy: 1e-3)
        XCTAssertEqual(fetched.fsrsReps, 1)
        XCTAssertEqual(fetched.fsrsLapses, 0)
        XCTAssertEqual(fetched.fsrsLastReviewAt?.timeIntervalSince1970 ?? 0, manualTime.timeIntervalSince1970, accuracy: 1e-3)
    }

    func testDesiredRetentionPreferencePersistsAndDrivesReviewIntervals() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reading-retention-pref-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbPath = tempDir.appendingPathComponent("prefs.sqlite").path
        let service = try ReadingService(userDBPath: dbPath)

        // Default is 0.85
        XCTAssertEqual(try service.getPreferences().desiredRetention, 0.85, accuracy: 1e-6)

        // Persist 0.80 and verify reopen
        var prefs: UserPreferences = try service.getPreferences()
        prefs.desiredRetention = 0.80
        try service.savePreferences(prefs)

        let reopened = try ReadingService(userDBPath: dbPath)
        XCTAssertEqual(try reopened.getPreferences().desiredRetention, 0.80, accuracy: 1e-6)

        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let (_, relaxedOutcome) = try reopened.recordQuizReview(lemma: "alpha", rating: .good, now: now)

        prefs.desiredRetention = 0.90
        try reopened.savePreferences(prefs)
        let (_, strictOutcome) = try reopened.recordQuizReview(lemma: "beta", rating: .good, now: now)

        XCTAssertGreaterThan(relaxedOutcome.intervalDays, strictOutcome.intervalDays)
    }

    func testManualMasteredCalibrationGrowsFrom30DaysOnNextGoodReview() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let mastered = FSRSEngine.calibrateManualFamiliarity(.mastered, current: nil, now: now)
        XCTAssertGreaterThanOrEqual(mastered.reps, 1)
        XCTAssertGreaterThanOrEqual(mastered.stability, 30.0)

        let thirtyDaysLater = now.addingTimeInterval(30.0 * FSRSEngine.secondsPerDay)
        let outcome = FSRSEngine.review(
            card: mastered,
            rating: .good,
            desiredRetention: 0.85,
            failedToday: false,
            now: thirtyDaysLater
        )
        XCTAssertEqual(outcome.familiarity, .mastered)
        XCTAssertGreaterThan(outcome.card.stability, 30.0, "Manually mastered card must grow from 30d stability, not reset to new-card initial stability")
    }
}
