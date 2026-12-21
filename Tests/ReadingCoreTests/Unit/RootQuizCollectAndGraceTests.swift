import Foundation
import XCTest
@testable import ReadingCore

/// Phase 6-2.5 (#139): 未收錄單字純練習不入庫、3 階順手入庫定級（reviewExtendedInitial）、
/// 與跨午夜 1 小時緩衝（使用可注入時鐘與日曆，不依賴真實系統時間）單元測試。
final class RootQuizCollectAndGraceTests: XCTestCase {

    private var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeUTCDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        var comps = DateComponents()
        comps.calendar = utcCalendar
        comps.timeZone = TimeZone(secondsFromGMT: 0)!
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return comps.date!
    }

    private func resolveSampleReferenceDBPath() throws -> String {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("data/sample_reference.sqlite")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate.path
            }
            dir = dir.deletingLastPathComponent()
        }
        throw NSError(
            domain: "RootQuizCollectAndGraceTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate data/sample_reference.sqlite"]
        )
    }

    private func makeService() throws -> ReadingService {
        let refPath = try resolveSampleReferenceDBPath()
        return ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try ReferenceDictionary(path: refPath)
        )
    }

    // MARK: - 1. Uncollected Practice vs 3-Level Quick Collect (`reviewExtendedInitial`)

    func testUncollectedPurePracticeDoesNotCollectWhileThreeKeyQuickCollectAppliesExtendedInitial() throws {
        let service = try makeService()
        let cal = utcCalendar
        let now = makeUTCDate(year: 2026, month: 12, day: 21, hour: 15, minute: 0)

        // Pure practice `.again` and `.good` must NOT add to vocab library or mutate FSRS
        let practiceFail = try service.recordRootQuizReview(
            lemma: "eject",
            allomorphId: "ject",
            isUncollected: true,
            rating: .again,
            now: now,
            calendar: cal
        )
        XCTAssertTrue(practiceFail.wasUncollectedPractice)
        XCTAssertFalse(practiceFail.didMutateFSRS)
        XCTAssertTrue(practiceFail.shouldRequeueInRound)
        XCTAssertNil(try service.vocabEntry(lemma: "eject"))

        let practicePass = try service.recordRootQuizReview(
            lemma: "eject",
            allomorphId: "ject",
            isUncollected: true,
            rating: .good,
            now: now,
            calendar: cal
        )
        XCTAssertTrue(practicePass.wasUncollectedPractice)
        XCTAssertFalse(practicePass.didMutateFSRS)
        XCTAssertNil(try service.vocabEntry(lemma: "eject"))

        // Quick 3-level collect: `+ 不會`, `+ 不熟`, `+ 已掌握`
        let unknownRes = try service.collectAndRateUncollectedRootQuizWord(
            lemma: "reject",
            allomorphId: "ject",
            rating: .unknown,
            now: now,
            calendar: cal
        )
        XCTAssertTrue(unknownRes.didMutateFSRS)
        XCTAssertTrue(unknownRes.shouldRequeueInRound)
        XCTAssertEqual(unknownRes.entry?.familiarity, .unknown)
        XCTAssertEqual(unknownRes.entry?.originKind, .root)
        XCTAssertEqual(unknownRes.entry?.originSourceLemma, "ject")
        XCTAssertEqual(unknownRes.outcome?.intervalDays, 1.0)

        let learningRes = try service.collectAndRateUncollectedRootQuizWord(
            lemma: "inject",
            allomorphId: "ject",
            rating: .learning,
            now: now,
            calendar: cal
        )
        XCTAssertEqual(learningRes.entry?.familiarity, .learning)
        XCTAssertEqual(learningRes.entry?.originKind, .root)
        XCTAssertFalse(learningRes.shouldRequeueInRound)
        let learningDays = try XCTUnwrap(learningRes.outcome?.intervalDays)
        XCTAssertTrue((1.0...3.0).contains(learningDays))

        let masteredRes = try service.collectAndRateUncollectedRootQuizWord(
            lemma: "project",
            allomorphId: "ject",
            rating: .mastered,
            now: now,
            calendar: cal
        )
        XCTAssertEqual(masteredRes.entry?.familiarity, .mastered)
        XCTAssertEqual(masteredRes.entry?.originKind, .root)
        XCTAssertEqual(masteredRes.outcome?.intervalDays, 30.0)
    }

    // MARK: - 2. Midnight +1 Hour Grace Boundary & Actual Answer Calendar Day Dedup

    func testMidnightGraceBoundaryComputes0049AndLogsDedupOnActualAnswerCalendarDay() throws {
        let service = try makeService()
        let cal = utcCalendar

        // Standard daytime exit at 14:30 -> expires at local midnight (00:00 next day), grace NOT active
        let daytime = makeUTCDate(year: 2026, month: 12, day: 21, hour: 14, minute: 30)
        let (daytimeExpiry, daytimeGrace) = RootQuizSessionPolicy.computeExpiry(exitedAt: daytime, calendar: cal)
        XCTAssertFalse(daytimeGrace)
        XCTAssertEqual(daytimeExpiry, makeUTCDate(year: 2026, month: 12, day: 22, hour: 0, minute: 0))

        // Edge case: 23:00:01 -> 00:00:01 (minute == 0, still strictly after midnight!)
        let exit230001 = makeUTCDate(year: 2026, month: 12, day: 21, hour: 23, minute: 0).addingTimeInterval(1)
        let (expiry000001, grace000001) = RootQuizSessionPolicy.computeExpiry(exitedAt: exit230001, calendar: cal)
        XCTAssertTrue(grace000001)
        XCTAssertTrue(RootQuizSessionPolicy.isMidnightGrace(savedAt: exit230001, expiresAt: expiry000001, calendar: cal))

        // Late-night exit at 23:49 -> expires at 00:49 next day, grace IS active!
        let exit2349 = makeUTCDate(year: 2026, month: 12, day: 21, hour: 23, minute: 49)
        let (graceExpiry, graceActive) = RootQuizSessionPolicy.computeExpiry(exitedAt: exit2349, calendar: cal)
        XCTAssertTrue(graceActive)
        XCTAssertEqual(graceExpiry, makeUTCDate(year: 2026, month: 12, day: 22, hour: 0, minute: 49))
        XCTAssertEqual(RootQuizSessionPolicy.formatClockHHmm(graceExpiry, calendar: cal), "00:49")

        // Unlock `ject` and collect `project` + `reject`
        _ = try service.recordRootBrowseProgress(allomorphId: "ject", viewedIndex: 3, now: exit2349)
        _ = try service.setFamiliarity(lemma: "project", familiarity: .unknown, now: exit2349)
        _ = try service.setFamiliarity(lemma: "reject", familiarity: .unknown, now: exit2349)

        // Save unfinished session at 23:49 with `reject` remaining
        let saved = try service.saveUnfinishedRootQuizSession(
            allomorphId: "ject",
            surfaceForm: "ject",
            scopeMode: .collectedOnly,
            scopeWordLimit: 4,
            launchedFromRootLibrary: true,
            totalCount: 2,
            answeredCount: 1,
            remainingLemmas: ["reject"],
            now: exit2349,
            calendar: cal
        )
        XCTAssertEqual(saved.expiresAt, makeUTCDate(year: 2026, month: 12, day: 22, hour: 0, minute: 49))

        // Resume at 00:20 (inside grace window) -> succeeds!
        let resume0020 = makeUTCDate(year: 2026, month: 12, day: 22, hour: 0, minute: 20)
        let resumed = try XCTUnwrap(try service.resumeRootQuizSession(allomorphId: "ject", now: resume0020, calendar: cal))
        XCTAssertEqual(resumed.plan.cards.map(\.lemma), ["reject"])

        // Answer `reject` at 00:20 -> dedup MUST record on 2026-12-22 (actual answer day), NOT 2026-12-21!
        _ = try service.recordRootQuizReview(
            lemma: "reject",
            allomorphId: "ject",
            isUncollected: false,
            rating: .good,
            now: resume0020,
            calendar: cal
        )
        let dec21Dedup = try service.dailyReviewedLemmas(channel: .rootQuiz, now: exit2349, calendar: cal)
        let dec22Dedup = try service.dailyReviewedLemmas(channel: .rootQuiz, now: resume0020, calendar: cal)
        XCTAssertFalse(dec21Dedup.contains("reject"))
        XCTAssertTrue(dec22Dedup.contains("reject"), "Resumed answer after midnight must log dedup on the actual answer calendar day")

        // Past 00:50 (after grace expiry) -> session is expired and returns nil!
        let afterExpiry = makeUTCDate(year: 2026, month: 12, day: 22, hour: 0, minute: 50)
        XCTAssertNil(try service.resumeRootQuizSession(allomorphId: "ject", now: afterExpiry, calendar: cal))
    }
}
