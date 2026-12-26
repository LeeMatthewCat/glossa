import XCTest
@testable import ReadingCore
import ReadingTestSupport

final class FormalQuizSessionPersistenceTests: XCTestCase {
    private var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int = 0) -> Date {
        let components = DateComponents(
            calendar: utcCalendar,
            timeZone: TimeZone(secondsFromGMT: 0),
            year: year, month: month, day: day,
            hour: hour, minute: minute, second: second
        )
        return utcCalendar.date(from: components)!
    }

    private func makeService() throws -> (ReadingService, URL) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("formal-quiz-session-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let dbPath = tempDir.appendingPathComponent("user.sqlite").path
        let service = try ReadingService(userDBPath: dbPath)
        return (service, tempDir)
    }

    func testDailyQuizSessionMiddaySaveResumeAndExpiryAutoCleanup() throws {
        let (service, tempDir) = try makeService()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let t1400 = makeDate(year: 2026, month: 6, day: 10, hour: 14, minute: 0)
        for lemma in ["alpha", "beta", "gamma"] {
            _ = try service.collectActiveWord(lemma: lemma, now: t1400)
        }

        let saved = try service.saveUnfinishedDailyQuizSession(
            isEarlyPractice: false,
            stage: .card,
            scope: QuizScopeOptions(includePosFamily: true, includeRelated: false),
            roundNumber: 1,
            totalCount: 3,
            answeredCount: 1,
            againCount: 0,
            goodCount: 1,
            totalReviewed: 1,
            handedOffCramCount: 0,
            remainingSlots: [
                FormalQuizRemainingSlot(lemma: "beta"),
                FormalQuizRemainingSlot(lemma: "gamma")
            ],
            roundWrongLemmas: [],
            accumulatedWrongLemmas: [],
            sessionGoodLemmas: ["alpha"],
            now: t1400,
            calendar: utcCalendar
        )

        XCTAssertFalse(saved.isMidnightGrace(calendar: utcCalendar))
        XCTAssertEqual(saved.expiryClockHHmm(calendar: utcCalendar), "00:00")

        // Same day at 21:00 -> still resumable with only remaining lemmas
        let t2100 = makeDate(year: 2026, month: 6, day: 10, hour: 21, minute: 0)
        let summaryBefore = try service.quizHomeSummary(now: t2100, calendar: utcCalendar)
        XCTAssertEqual(summaryBefore.inProgressDailySession?.remainingCount, 2)

        let resumed = try service.resumeFormalQuizSession(
            sessionKey: FormalQuizSessionRecord.dailySessionKey,
            now: t2100
        )
        XCTAssertNotNil(resumed)
        XCTAssertEqual(resumed?.cards.map(\.lemma), ["beta", "gamma"])
        XCTAssertEqual(resumed?.session.answeredCount, 1)

        // Next day at 00:05 -> expired and auto-purged without error
        let tNextDay = makeDate(year: 2026, month: 6, day: 11, hour: 0, minute: 5)
        let summaryAfter = try service.quizHomeSummary(now: tNextDay, calendar: utcCalendar)
        XCTAssertNil(summaryAfter.inProgressDailySession)
        XCTAssertNil(try service.resumeFormalQuizSession(sessionKey: FormalQuizSessionRecord.dailySessionKey, now: tNextDay))
        XCTAssertTrue(try service.activeFormalQuizSessions(now: tNextDay).isEmpty)
    }

    func testDailyAndTagCramCrossMidnightOneHourGraceBoundary() throws {
        let (service, tempDir) = try makeService()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let t2330 = makeDate(year: 2026, month: 6, day: 10, hour: 23, minute: 30)
        _ = try service.batchImportCramWords(rawText: "apple\nbanana\ncherry", tagName: "期中考", now: t2330)
        _ = try service.collectActiveWord(lemma: "delta", now: t2330)

        let dailySaved = try service.saveUnfinishedDailyQuizSession(
            isEarlyPractice: false,
            stage: .wrapup,
            scope: .init(),
            roundNumber: 1,
            totalCount: 2,
            answeredCount: 1,
            againCount: 1,
            goodCount: 0,
            totalReviewed: 1,
            handedOffCramCount: 0,
            remainingSlots: [
                FormalQuizRemainingSlot(lemma: "delta", isAnchor: true)
            ],
            roundWrongLemmas: [],
            accumulatedWrongLemmas: [],
            sessionGoodLemmas: ["delta"],
            now: t2330,
            calendar: utcCalendar
        )

        let tagSaved = try service.saveUnfinishedTagCramQuizSession(
            tagName: "期中考",
            totalCount: 3,
            answeredCount: 1,
            againCount: 0,
            goodCount: 1,
            remainingSlots: [
                FormalQuizRemainingSlot(lemma: "banana"),
                FormalQuizRemainingSlot(lemma: "cherry")
            ],
            now: t2330,
            calendar: utcCalendar
        )

        XCTAssertTrue(dailySaved.isMidnightGrace(calendar: utcCalendar))
        XCTAssertEqual(dailySaved.expiryClockHHmm(calendar: utcCalendar), "00:30")
        XCTAssertTrue(tagSaved.isMidnightGrace(calendar: utcCalendar))
        XCTAssertEqual(tagSaved.expiryClockHHmm(calendar: utcCalendar), "00:30")

        // At 00:29 next day (within 1h grace) -> both still resumable, preserving wrapup isAnchor flag
        let t0029 = makeDate(year: 2026, month: 6, day: 11, hour: 0, minute: 29)
        let dailyResumed = try service.resumeFormalQuizSession(sessionKey: FormalQuizSessionRecord.dailySessionKey, now: t0029)
        XCTAssertEqual(dailyResumed?.session.stage, .wrapup)
        XCTAssertEqual(dailyResumed?.cards.first?.lemma, "delta")
        XCTAssertEqual(dailyResumed?.cards.first?.isAnchor, true)

        let tagKey = FormalQuizSessionRecord.tagCramSessionKey(tagName: "期中考")
        let tagResumed = try service.resumeFormalQuizSession(sessionKey: tagKey, now: t0029)
        XCTAssertEqual(tagResumed?.cards.map(\.lemma), ["banana", "cherry"])

        // At 00:31 next day (past 1h grace) -> both automatically purged
        let t0031 = makeDate(year: 2026, month: 6, day: 11, hour: 0, minute: 31)
        let summaryExpired = try service.quizHomeSummary(now: t0031, calendar: utcCalendar)
        XCTAssertNil(summaryExpired.inProgressDailySession)
        XCTAssertTrue(summaryExpired.inProgressTagCramSessions.isEmpty)
        XCTAssertNil(try service.resumeFormalQuizSession(sessionKey: tagKey, now: t0031))
    }

    func testTagRenameMigratesAndTagDeleteCleansFormalQuizSession() throws {
        let (service, tempDir) = try makeService()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = makeDate(year: 2026, month: 6, day: 10, hour: 15, minute: 0)
        _ = try service.batchImportCramWords(rawText: "orbit\nsignal", tagName: "期中", now: now)
        _ = try service.saveUnfinishedTagCramQuizSession(
            tagName: "期中",
            totalCount: 2,
            answeredCount: 1,
            againCount: 0,
            goodCount: 1,
            remainingSlots: [FormalQuizRemainingSlot(lemma: "signal")],
            now: now,
            calendar: utcCalendar
        )

        try service.renameTag(from: "期中", to: "期中考", now: now)
        let oldKey = FormalQuizSessionRecord.tagCramSessionKey(tagName: "期中")
        let newKey = FormalQuizSessionRecord.tagCramSessionKey(tagName: "期中考")
        XCTAssertNil(try service.resumeFormalQuizSession(sessionKey: oldKey, now: now))
        let migrated = try service.resumeFormalQuizSession(sessionKey: newKey, now: now)
        XCTAssertEqual(migrated?.session.tagName, "期中考")
        XCTAssertEqual(migrated?.cards.map(\.lemma), ["signal"])

        try service.deleteTag(named: "期中考")
        XCTAssertNil(try service.resumeFormalQuizSession(sessionKey: newKey, now: now))
    }

    func testSchemaV8DatabaseMigratesFormalQuizSessionsTableToV9() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("formal-quiz-v8-migration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let userDBPath = tempDir.appendingPathComponent("user.sqlite").path

        _ = try UserDatabase(path: userDBPath)
        do {
            let rawDB = try SQLiteDatabase(path: userDBPath, readOnly: false)
            try rawDB.execute("""
                DROP TABLE IF EXISTS formal_quiz_sessions;
                PRAGMA user_version = 8;
            """)
        }

        let upgradedService = try ReadingService(userDBPath: userDBPath)
        let now = makeDate(year: 2026, month: 6, day: 10, hour: 10, minute: 0)
        _ = try upgradedService.collectActiveWord(lemma: "migrate", now: now)
        _ = try upgradedService.saveUnfinishedDailyQuizSession(
            isEarlyPractice: false,
            stage: .card,
            scope: .init(),
            roundNumber: 1,
            totalCount: 1,
            answeredCount: 0,
            againCount: 0,
            goodCount: 0,
            totalReviewed: 0,
            handedOffCramCount: 0,
            remainingSlots: [FormalQuizRemainingSlot(lemma: "migrate")],
            roundWrongLemmas: [],
            accumulatedWrongLemmas: [],
            sessionGoodLemmas: [],
            now: now,
            calendar: utcCalendar
        )

        let verifyDB = try SQLiteDatabase(path: userDBPath, readOnly: true)
        let version = try verifyDB.query("PRAGMA user_version;").first?.int(0) ?? 0
        XCTAssertGreaterThanOrEqual(version, 9)
        let resumed = try upgradedService.resumeFormalQuizSession(
            sessionKey: FormalQuizSessionRecord.dailySessionKey,
            now: now
        )
        XCTAssertEqual(resumed?.cards.map(\.lemma), ["migrate"])
    }

    func testResumedDailyQuizExcludesWordsReviewedInRootQuizOnSameDay() throws {
        let (service, tempDir) = try makeService()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = makeDate(year: 2026, month: 6, day: 10, hour: 16, minute: 0)
        for lemma in ["reject", "project"] {
            _ = try service.collectActiveWord(lemma: lemma, now: now)
        }
        _ = try service.saveUnfinishedDailyQuizSession(
            isEarlyPractice: false,
            stage: .card,
            scope: .init(),
            roundNumber: 1,
            totalCount: 2,
            answeredCount: 0,
            againCount: 0,
            goodCount: 0,
            totalReviewed: 0,
            handedOffCramCount: 0,
            remainingSlots: [
                FormalQuizRemainingSlot(lemma: "reject"),
                FormalQuizRemainingSlot(lemma: "project")
            ],
            roundWrongLemmas: [],
            accumulatedWrongLemmas: [],
            sessionGoodLemmas: [],
            now: now,
            calendar: utcCalendar
        )

        // Simulate reviewing "reject" in Root Quiz on the same calendar day before resuming Daily Quiz.
        _ = try service.recordRootQuizReview(
            lemma: "reject",
            allomorphId: "root_ject",
            isUncollected: false,
            rating: .good,
            now: now,
            calendar: utcCalendar
        )

        let resumed = try service.resumeFormalQuizSession(
            sessionKey: FormalQuizSessionRecord.dailySessionKey,
            now: now,
            calendar: utcCalendar
        )
        XCTAssertEqual(resumed?.cards.map(\.lemma), ["project"])
    }

    func testSharedQuizSessionExpiryPolicyConsistencyAcrossAllQuizModes() throws {
        let midday = makeDate(year: 2026, month: 6, day: 10, hour: 14, minute: 0)
        let nearMidnight = makeDate(year: 2026, month: 6, day: 10, hour: 23, minute: 0, second: 1)
        let (middayExpiry, middayGrace) = QuizSessionExpiryPolicy.computeExpiry(exitedAt: midday, calendar: utcCalendar)
        let (graceExpiry, graceActive) = QuizSessionExpiryPolicy.computeExpiry(exitedAt: nearMidnight, calendar: utcCalendar)

        XCTAssertFalse(middayGrace)
        XCTAssertEqual(middayExpiry, makeDate(year: 2026, month: 6, day: 11, hour: 0, minute: 0))
        XCTAssertTrue(graceActive)
        XCTAssertEqual(graceExpiry, makeDate(year: 2026, month: 6, day: 11, hour: 0, minute: 0, second: 1))

        let formal = FormalQuizSessionRecord(
            sessionKey: FormalQuizSessionRecord.dailySessionKey,
            kind: .daily,
            totalCount: 3,
            answeredCount: 1,
            remainingSlots: [FormalQuizRemainingSlot(lemma: "alpha")],
            expiresAt: graceExpiry,
            createdAt: nearMidnight,
            updatedAt: nearMidnight
        )
        let root = RootQuizSessionRecord(
            allomorphId: "ject",
            surfaceForm: "ject",
            scopeMode: .collectedOnly,
            scopeWordLimit: 4,
            launchedFromRootLibrary: false,
            totalCount: 3,
            answeredCount: 1,
            remainingLemmas: ["reject"],
            expiresAt: graceExpiry,
            createdAt: nearMidnight,
            updatedAt: nearMidnight
        )
        let morpheme = MorphemeQuizSessionRecord(
            mode: .highFreqNew,
            scope: .all,
            totalCount: 3,
            answeredCount: 1,
            correctCount: 1,
            remainingItems: [MorphemeIdentifier(kind: .root, morphemeId: "ject")],
            expiresAt: graceExpiry,
            createdAt: nearMidnight,
            updatedAt: nearMidnight
        )

        let records: [any UnfinishedQuizSessionExpiring] = [formal, root, morpheme]
        for record in records {
            XCTAssertTrue(record.isMidnightGrace(calendar: utcCalendar))
            XCTAssertEqual(record.expiryClockHHmm(calendar: utcCalendar), "00:00")
            XCTAssertTrue(record.isActive(at: makeDate(year: 2026, month: 6, day: 11, hour: 0, minute: 0, second: 0)))
            XCTAssertFalse(record.isActive(at: graceExpiry))
        }
    }

    func testSchemaV7UpgradeToV9AndV9IdempotentReopenCompatibility() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("schema-v7-to-v9-compat-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let userDBPath = tempDir.appendingPathComponent("user.sqlite").path

        let now = makeDate(year: 2026, month: 6, day: 10, hour: 15, minute: 0)
        do {
            let seedService = try ReadingService(userDBPath: userDBPath)
            _ = try seedService.collectActiveWord(lemma: "compat", now: now)
        }

        // Simulate a v7 database missing both Phase 6-3 morpheme tables (skipped v8) and Phase 7-2 formal_quiz_sessions (v9).
        do {
            let rawDB = try SQLiteDatabase(path: userDBPath, readOnly: false)
            try rawDB.execute("""
                DROP TABLE IF EXISTS morpheme_fsrs_states;
                DROP TABLE IF EXISTS morpheme_recent_visits;
                DROP TABLE IF EXISTS morpheme_quiz_sessions;
                DROP TABLE IF EXISTS formal_quiz_sessions;
                PRAGMA user_version = 7;
            """)
        }

        // Upgrade v7 -> v9 and verify existing data + newly created session tables work.
        let upgradedService = try ReadingService(userDBPath: userDBPath)
        XCTAssertNotNil(try upgradedService.vocabEntry(lemma: "compat"))
        _ = try upgradedService.saveUnfinishedDailyQuizSession(
            isEarlyPractice: false,
            stage: .card,
            scope: .init(),
            roundNumber: 1,
            totalCount: 1,
            answeredCount: 0,
            againCount: 0,
            goodCount: 0,
            totalReviewed: 0,
            handedOffCramCount: 0,
            remainingSlots: [FormalQuizRemainingSlot(lemma: "compat")],
            roundWrongLemmas: [],
            accumulatedWrongLemmas: [],
            sessionGoodLemmas: [],
            now: now,
            calendar: utcCalendar
        )
        _ = try upgradedService.saveUnfinishedMorphemeQuizSession(
            mode: .highFreqNew,
            scope: .all,
            totalCount: 1,
            answeredCount: 0,
            correctCount: 0,
            remainingItems: [MorphemeIdentifier(kind: .root, morphemeId: "ject")],
            exitedAt: now,
            calendar: utcCalendar
        )

        // Reopen an already-upgraded database idempotently without losing persisted sessions or vocab.
        let reopenedService = try ReadingService(userDBPath: userDBPath)
        let verifyDB = try SQLiteDatabase(path: userDBPath, readOnly: true)
        XCTAssertEqual(try verifyDB.query("PRAGMA user_version;").first?.int(0), UserDatabase.currentSchemaVersion)
        XCTAssertNotNil(try reopenedService.vocabEntry(lemma: "compat"))
        XCTAssertEqual(
            try reopenedService.resumeFormalQuizSession(
                sessionKey: FormalQuizSessionRecord.dailySessionKey,
                now: now,
                calendar: utcCalendar
            )?.cards.map(\.lemma),
            ["compat"]
        )
        XCTAssertEqual(try reopenedService.morphemeQuizHomeSummary(now: now).activeSession?.remainingCount, 1)
    }
}
