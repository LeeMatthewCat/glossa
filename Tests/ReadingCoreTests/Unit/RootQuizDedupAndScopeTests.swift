import Foundation
import XCTest
@testable import ReadingCore

/// Phase 6-2.4 (#137): 字根測驗出題範圍（僅考單字庫／全部都考、1..N 動態範圍）、
/// 與每日測驗當日雙向去重、直接 FSRS（無冷卻期）與未到期防重複升級測試。
final class RootQuizDedupAndScopeTests: XCTestCase {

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
            domain: "RootQuizDedupAndScopeTests",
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

    private func makeSynthetic20WordRootService() throws -> ReadingService {
        let db = try SQLiteDatabase(path: ":memory:", readOnly: false)
        try db.execute(
            """
            CREATE TABLE entries (
                lemma TEXT PRIMARY KEY, ipa TEXT NOT NULL DEFAULT '', primary_pos TEXT NOT NULL,
                zh_brief TEXT NOT NULL, definitions_json TEXT NOT NULL DEFAULT '[]',
                examples_json TEXT NOT NULL DEFAULT '[]', inflections_json TEXT NOT NULL DEFAULT '[]',
                word_freq REAL NOT NULL DEFAULT 0.0
            );
            CREATE TABLE inflections (form TEXT NOT NULL, lemma TEXT NOT NULL, form_label TEXT NOT NULL, PRIMARY KEY (form, lemma));
            CREATE TABLE relations (source_lemma TEXT NOT NULL, target_lemma TEXT NOT NULL, relation_type TEXT NOT NULL, rank INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (source_lemma, target_lemma, relation_type));
            CREATE TABLE metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);
            CREATE TABLE roots (root_id TEXT PRIMARY KEY, family_id TEXT NOT NULL, canonical_form TEXT NOT NULL, origin TEXT NOT NULL DEFAULT '', core_meaning_zh TEXT NOT NULL, all_meanings_zh_json TEXT NOT NULL DEFAULT '[]', explanation_zh TEXT NOT NULL DEFAULT '', meaning_en TEXT NOT NULL DEFAULT '', etymology_note TEXT NOT NULL DEFAULT '');
            CREATE TABLE root_allomorphs (allomorph_id TEXT PRIMARY KEY, root_id TEXT NOT NULL, family_id TEXT NOT NULL, surface_form TEXT NOT NULL, is_canonical INTEGER NOT NULL DEFAULT 0, note_zh TEXT NOT NULL DEFAULT '');
            CREATE TABLE affixes (affix_id TEXT PRIMARY KEY, kind TEXT NOT NULL, canonical_form TEXT NOT NULL, surface_forms_json TEXT NOT NULL, origin TEXT NOT NULL DEFAULT '', core_meaning_zh TEXT NOT NULL, all_meanings_zh_json TEXT NOT NULL DEFAULT '[]', explanation_zh TEXT NOT NULL DEFAULT '', meaning_en TEXT NOT NULL DEFAULT '', categories_zh_json TEXT NOT NULL DEFAULT '[]');
            CREATE TABLE word_morphemes (lemma TEXT PRIMARY KEY, classification TEXT NOT NULL, segments_json TEXT NOT NULL, primary_root_id TEXT, primary_allomorph_id TEXT, root_ids_json TEXT NOT NULL DEFAULT '[]', allomorph_ids_json TEXT NOT NULL DEFAULT '[]', bridge_zh TEXT NOT NULL DEFAULT '');
            INSERT INTO roots (root_id, family_id, canonical_form, origin, core_meaning_zh) VALUES ('ject', 'fam_ject', 'ject', 'Latin', '投、擲');
            INSERT INTO root_allomorphs (allomorph_id, root_id, family_id, surface_form, is_canonical) VALUES ('ject', 'ject', 'fam_ject', 'ject', 1);
            """
        )
        // 15 common + 5 uncommon = 20 words
        for i in 1...20 {
            let lemma = String(format: "ject%02d", i)
            let freq = i <= 15 ? 4.5 : 2.5
            try db.execute(
                "INSERT INTO entries (lemma, primary_pos, zh_brief, word_freq) VALUES (?, '動', ?, ?);",
                bindings: [.text(lemma), .text("投擲\(i)"), .real(freq)]
            )
            try db.execute(
                "INSERT INTO word_morphemes (lemma, classification, segments_json, primary_root_id, primary_allomorph_id) VALUES (?, 'decomposable', '[]', 'ject', 'ject');",
                bindings: [.text(lemma)]
            )
        }
        return ReadingService(userDB: try UserDatabase(path: ":memory:"), referenceDictionary: ReferenceDictionary(database: db))
    }

    // MARK: - 1. Dynamic 1..N Scope & Collected-Only vs All-Words Toggle

    func testRootQuizRespectsUnlockDynamic1ToNRangeAndScopeToggle() throws {
        let service = try makeSynthetic20WordRootService()
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        // Locked before viewing all 15 common words -> cannot build root quiz round
        _ = try service.recordRootBrowseProgress(allomorphId: "ject", viewedIndex: 9, now: now)
        XCTAssertNil(try service.buildRootQuizRound(allomorphId: "ject", scopeMode: .allWords, now: now))

        // Browse up to #17 (index 16) -> unlocked with dynamic 1..17 scope!
        _ = try service.recordRootBrowseProgress(allomorphId: "ject", viewedIndex: 16, now: now)
        for i in 1...5 {
            _ = try service.setFamiliarity(lemma: String(format: "ject%02d", i), familiarity: .unknown, now: now)
        }

        let fromRootAll = try XCTUnwrap(
            try service.buildRootQuizRound(
                allomorphId: "ject",
                scopeMode: .allWords,
                browseWordLimit: 17,
                launchedFromRootLibrary: true,
                now: now
            )
        )
        XCTAssertEqual(fromRootAll.cards.count, 17, "Launching from Root Library after viewing #17 must include 1..17")
        XCTAssertEqual(fromRootAll.collectedAvailableCount, 5)
        XCTAssertEqual(fromRootAll.allWordsAvailableCount, 17)
        XCTAssertEqual(fromRootAll.cards.filter(\.isUncollectedInRootQuiz).count, 12)

        let fromRootCollected = try XCTUnwrap(
            try service.buildRootQuizRound(
                allomorphId: "ject",
                scopeMode: .collectedOnly,
                browseWordLimit: 17,
                launchedFromRootLibrary: true,
                now: now
            )
        )
        XCTAssertEqual(fromRootCollected.cards.count, 5)
        XCTAssertTrue(fromRootCollected.cards.allSatisfy { !$0.isUncollectedInRootQuiz })

        // Launching from Quiz Home (`launchedFromRootLibrary: false`) with an uncommon word reviewed in Daily Quiz today:
        // `.collectedOnly` counts it as excluded (1), while `.allWords` (common zone 1..15 only) reports 0 excluded (#141).
        _ = try service.setFamiliarity(lemma: "ject17", familiarity: .mastered, now: now)
        try service.recordDailyQuizReviewLog(lemma: "ject17", channel: .daily, now: now)
        let fromHomeCollected = try XCTUnwrap(
            try service.buildRootQuizRound(
                allomorphId: "ject",
                scopeMode: .collectedOnly,
                launchedFromRootLibrary: false,
                now: now
            )
        )
        XCTAssertEqual(fromHomeCollected.excludedByDailyTodayCount, 1)
        let fromHomeAll = try XCTUnwrap(
            try service.buildRootQuizRound(
                allomorphId: "ject",
                scopeMode: .allWords,
                launchedFromRootLibrary: false,
                now: now
            )
        )
        XCTAssertEqual(fromHomeAll.allWordsAvailableCount, 15)
        XCTAssertEqual(fromHomeAll.excludedByDailyTodayCount, 0)
    }

    // MARK: - 2. Same-Day Bidirectional Deduplication Between Daily Quiz & Root Quiz

    func testBidirectionalSameDayDeduplicationBetweenDailyAndRootQuiz() throws {
        let service = try makeService()
        let day1 = Date(timeIntervalSince1970: 1_750_000_000)
        let day2 = day1.addingTimeInterval(FSRSEngine.secondsPerDay)

        // Unlock `ject` (project, reject, inject, eject) and collect all 4 as `.unknown` (immediately due)
        _ = try service.recordRootBrowseProgress(allomorphId: "ject", viewedIndex: 3, now: day1)
        for lemma in ["project", "reject", "inject", "eject"] {
            _ = try service.setFamiliarity(lemma: lemma, familiarity: .unknown, origin: .root(allomorphId: "ject"), now: day1)
        }

        // Direction A: Answer `project` in Daily Quiz today -> Root Quiz today MUST exclude `project`
        _ = try service.recordQuizReview(lemma: "project", rating: .good, now: day1)
        let rootPlanAfterDaily = try XCTUnwrap(
            try service.buildRootQuizRound(allomorphId: "ject", scopeMode: .collectedOnly, now: day1)
        )
        XCTAssertFalse(rootPlanAfterDaily.cards.map(\.lemma).contains("project"))
        XCTAssertEqual(rootPlanAfterDaily.excludedByDailyTodayCount, 1)
        XCTAssertEqual(Set(rootPlanAfterDaily.cards.map(\.lemma)), Set(["reject", "inject", "eject"]))

        // Direction B: Answer `reject` in Root Quiz today (even `.again` -> due tomorrow, OR `.good`) ->
        // Daily Quiz today MUST exclude `reject`!
        let rootRes = try service.recordRootQuizReview(
            lemma: "reject",
            allomorphId: "ject",
            isUncollected: false,
            rating: .good,
            now: day1
        )
        XCTAssertTrue(rootRes.didMutateFSRS, "Direct FSRS with no 2-day cooldown must upgrade immediately")
        XCTAssertEqual(rootRes.entry?.familiarity, .learning)

        // Also answer `inject` with `.again` in Root Quiz -> must STILL be excluded from Daily Quiz today!
        let rootFail = try service.recordRootQuizReview(
            lemma: "inject",
            allomorphId: "ject",
            isUncollected: false,
            rating: .again,
            now: day1
        )
        XCTAssertTrue(rootFail.didMutateFSRS)
        XCTAssertEqual(rootFail.entry?.familiarity, .unknown)

        let dailyRoundToday = try service.buildQuizRound(now: day1)
        XCTAssertEqual(dailyRoundToday.map(\.lemma), ["eject"], "Both `reject` and `inject` reviewed in Root Quiz today must be excluded from Daily Quiz today")
        XCTAssertEqual(try service.dueActiveQuizCount(now: day1), 1)

        // Next calendar day: dedup resets cleanly (`inject` is due again on day2!)
        let dailyRoundTomorrow = try service.buildQuizRound(now: day2)
        XCTAssertTrue(dailyRoundTomorrow.map(\.lemma).contains("inject"))
    }

    // MARK: - 3. Direct FSRS Without Cooldown & Not-Due Practice Guard

    func testNotDueWordGoodDoesNotDoubleUpgradeWhileAgainDropsToUnknown() throws {
        let service = try makeService()
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        // Collect `project` as `.mastered` (due in 30 days -> NOT due today)
        let initial = try service.setFamiliarity(lemma: "project", familiarity: .mastered, now: now)
        let originalDueAt = initial.fsrsDueAt
        let originalStability = initial.fsrsStability

        // Answer `.good` in Root Quiz when NOT due -> pure practice, zero FSRS mutation, no double upgrade
        let goodNotDue = try service.recordRootQuizReview(
            lemma: "project",
            allomorphId: "ject",
            isUncollected: false,
            rating: .good,
            now: now
        )
        XCTAssertFalse(goodNotDue.didMutateFSRS)
        XCTAssertTrue(goodNotDue.wasNotDuePractice)
        let afterGood = try XCTUnwrap(try service.vocabEntry(lemma: "project"))
        XCTAssertEqual(afterGood.familiarity, .mastered)
        XCTAssertEqual(afterGood.fsrsDueAt, originalDueAt)
        XCTAssertEqual(afterGood.fsrsStability, originalStability)

        // Answer `.again` in Root Quiz when NOT due -> drops back to `.unknown` and schedules tomorrow!
        let failNotDue = try service.recordRootQuizReview(
            lemma: "project",
            allomorphId: "ject",
            isUncollected: false,
            rating: .again,
            now: now
        )
        XCTAssertTrue(failNotDue.didMutateFSRS)
        XCTAssertTrue(failNotDue.shouldRequeueInRound)
        let afterFail = try XCTUnwrap(try service.vocabEntry(lemma: "project"))
        XCTAssertEqual(afterFail.familiarity, .unknown)
    }
}
