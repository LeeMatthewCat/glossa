import Foundation
import XCTest
@testable import ReadingCore

/// Phase 6-2.1 (#135): 獨立字根庫資料查詢、高頻排序、動態常用分界（上限 25）與瀏覽進度持久化測試。
final class RootLibraryDataAndProgressTests: XCTestCase {

    // MARK: - Helpers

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
            domain: "RootLibraryDataAndProgressTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate data/sample_reference.sqlite"]
        )
    }

    private func makeSampleV2Service(userDBPath: String = ":memory:") throws -> ReadingService {
        let refPath = try resolveSampleReferenceDBPath()
        let userDB = try UserDatabase(path: userDBPath)
        let refDict = try ReferenceDictionary(path: refPath)
        return ReadingService(userDB: userDB, referenceDictionary: refDict)
    }

    private func makeSyntheticWordRootDB() throws -> SQLiteDatabase {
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
            CREATE TABLE roots (
                root_id TEXT PRIMARY KEY, family_id TEXT NOT NULL, canonical_form TEXT NOT NULL,
                origin TEXT NOT NULL DEFAULT '', core_meaning_zh TEXT NOT NULL,
                all_meanings_zh_json TEXT NOT NULL DEFAULT '[]', explanation_zh TEXT NOT NULL DEFAULT '',
                meaning_en TEXT NOT NULL DEFAULT '', etymology_note TEXT NOT NULL DEFAULT ''
            );
            CREATE TABLE root_allomorphs (
                allomorph_id TEXT PRIMARY KEY, root_id TEXT NOT NULL, family_id TEXT NOT NULL,
                surface_form TEXT NOT NULL, is_canonical INTEGER NOT NULL DEFAULT 0, note_zh TEXT NOT NULL DEFAULT ''
            );
            CREATE TABLE affixes (
                affix_id TEXT PRIMARY KEY, kind TEXT NOT NULL, canonical_form TEXT NOT NULL,
                surface_forms_json TEXT NOT NULL, origin TEXT NOT NULL DEFAULT '',
                core_meaning_zh TEXT NOT NULL, all_meanings_zh_json TEXT NOT NULL DEFAULT '[]',
                explanation_zh TEXT NOT NULL DEFAULT '', meaning_en TEXT NOT NULL DEFAULT '',
                categories_zh_json TEXT NOT NULL DEFAULT '[]'
            );
            CREATE TABLE word_morphemes (
                lemma TEXT PRIMARY KEY, classification TEXT NOT NULL, segments_json TEXT NOT NULL,
                primary_root_id TEXT, primary_allomorph_id TEXT,
                root_ids_json TEXT NOT NULL DEFAULT '[]', allomorph_ids_json TEXT NOT NULL DEFAULT '[]',
                bridge_zh TEXT NOT NULL DEFAULT ''
            );
            """
        )
        return db
    }

    // MARK: - 1. Default High-Frequency Sorting, Affix Exclusion, Search & Status Filters

    func testDefaultHighFrequencySortingExcludesAffixesAndSupportsSearchAndFilters() throws {
        let service = try makeSampleV2Service()

        let snapshot = try service.queryRootLibrary()
        XCTAssertFalse(snapshot.items.isEmpty)
        XCTAssertEqual(snapshot.counts.all, snapshot.totalCatalogCount)
        XCTAssertEqual(snapshot.counts.notStarted, snapshot.totalCatalogCount)
        XCTAssertEqual(snapshot.counts.inProgress, 0)
        XCTAssertEqual(snapshot.counts.quizUnlocked, 0)

        // Excludes affixes (`pre_re`, `pre_in`, `suf_tion`) and inactive allomorphs (`ag` with 0 words).
        let ids = Set(snapshot.items.map(\.allomorphId))
        XCTAssertTrue(ids.contains("ject"))
        XCTAssertTrue(ids.contains("port"))
        XCTAssertFalse(ids.contains("pre_re"))
        XCTAssertFalse(ids.contains("suf_tion"))
        XCTAssertFalse(ids.contains("ag"))

        // High-frequency sort puts roots with higher commonWordCount / totalWordCount first.
        for idx in 0..<(snapshot.items.count - 1) {
            let lhs = snapshot.items[idx]
            let rhs = snapshot.items[idx + 1]
            XCTAssertGreaterThanOrEqual(lhs.commonWordCount, rhs.commonWordCount)
        }

        // Search by root spelling (`jac`)
        let bySpelling = try service.queryRootLibrary(search: "jac")
        XCTAssertEqual(bySpelling.items.map(\.allomorphId), ["jac"])

        // Search by Chinese core meaning (`投、擲`)
        let byMeaning = try service.queryRootLibrary(search: "投、擲")
        XCTAssertEqual(Set(byMeaning.items.map(\.allomorphId)), Set(["ject", "jac", "jet"]))

        // Search by derived word lemma (`transport`)
        let byDerivedWord = try service.queryRootLibrary(search: "transport")
        XCTAssertEqual(byDerivedWord.items.map(\.allomorphId), ["port"])

        // Advance `ject` partially (2 / 4 -> inProgress) and complete `port` (4 / 4 -> quizUnlocked)
        _ = try service.recordRootBrowseProgress(allomorphId: "ject", viewedIndex: 1)
        _ = try service.recordRootBrowseProgress(allomorphId: "port", viewedIndex: 3)

        let unlockedSnap = try service.queryRootLibrary(filter: .quizUnlocked)
        XCTAssertEqual(unlockedSnap.items.map(\.allomorphId), ["port"])
        XCTAssertEqual(unlockedSnap.counts.quizUnlocked, 1)
        XCTAssertEqual(unlockedSnap.counts.inProgress, 1)

        let inProgressSnap = try service.queryRootLibrary(filter: .inProgress)
        XCTAssertEqual(inProgressSnap.items.map(\.allomorphId), ["ject"])
        XCTAssertEqual(inProgressSnap.items.first?.viewedCount, 2)

        let notStartedSnap = try service.queryRootLibrary(filter: .notStarted)
        XCTAssertFalse(notStartedSnap.items.map(\.allomorphId).contains("port"))
        XCTAssertFalse(notStartedSnap.items.map(\.allomorphId).contains("ject"))
    }

    // MARK: - 2. Dynamic Common/Uncommon Cutoff (Cap 25) & User Vocab Stats

    func testDynamicCommonCutoffCapsAt25AndComputesAccurateVocabStats() throws {
        let db = try makeSyntheticWordRootDB()
        try db.execute(
            """
            INSERT INTO roots (root_id, family_id, canonical_form, origin, core_meaning_zh) VALUES
              ('fic', 'fam_fic', 'fic', 'Latin', '做、製造'),
              ('ject', 'fam_ject', 'ject', 'Latin', '投、擲'),
              ('rare', 'fam_rare', 'rare', 'Greek', '稀有詞根');
            INSERT INTO root_allomorphs (allomorph_id, root_id, family_id, surface_form, is_canonical) VALUES
              ('fic', 'fic', 'fam_fic', 'fic', 1),
              ('ject', 'ject', 'fam_ject', 'ject', 1),
              ('rare', 'rare', 'fam_rare', 'rare', 1);
            INSERT INTO affixes (affix_id, kind, canonical_form, surface_forms_json, core_meaning_zh) VALUES
              ('pre_re', 'prefix', 're', '["re-"]', '向後');
            """
        )

        // 1. `fic`: 32 high-freq words (>= 4.0) -> dynamic common cutoff MUST cap at 25 (7 uncommon)
        for i in 1...32 {
            let lemma = String(format: "ficword%02d", i)
            let freq = 6.0 - Double(i) * 0.05
            try db.execute(
                "INSERT INTO entries (lemma, primary_pos, zh_brief, word_freq) VALUES (?, '名', ?, ?);",
                bindings: [.text(lemma), .text("製作\(i)"), .real(freq)]
            )
            try db.execute(
                "INSERT INTO word_morphemes (lemma, classification, segments_json, primary_root_id, primary_allomorph_id) VALUES (?, 'decomposable', '[]', 'fic', 'fic');",
                bindings: [.text(lemma)]
            )
        }

        // 2. `ject`: 15 high-freq words (>= 3.3) + 9 low-freq words (< 3.3) = 24 total -> common = 15, uncommon = 9
        for i in 1...24 {
            let lemma = String(format: "jectword%02d", i)
            let freq = i <= 15 ? (5.5 - Double(i) * 0.1) : (3.1 - Double(i - 15) * 0.1)
            try db.execute(
                "INSERT INTO entries (lemma, primary_pos, zh_brief, word_freq) VALUES (?, '動', ?, ?);",
                bindings: [.text(lemma), .text("投擲\(i)"), .real(freq)]
            )
            try db.execute(
                "INSERT INTO word_morphemes (lemma, classification, segments_json, primary_root_id, primary_allomorph_id) VALUES (?, 'decomposable', '[]', 'ject', 'ject');",
                bindings: [.text(lemma)]
            )
        }

        // 3. `rare`: 8 low-freq words (all < 3.3) -> fallback minimum common = 5, uncommon = 3
        for i in 1...8 {
            let lemma = String(format: "rareword%02d", i)
            let freq = 2.8 - Double(i) * 0.1
            try db.execute(
                "INSERT INTO entries (lemma, primary_pos, zh_brief, word_freq) VALUES (?, '形', ?, ?);",
                bindings: [.text(lemma), .text("稀有\(i)"), .real(freq)]
            )
            try db.execute(
                "INSERT INTO word_morphemes (lemma, classification, segments_json, primary_root_id, primary_allomorph_id) VALUES (?, 'decomposable', '[]', 'rare', 'rare');",
                bindings: [.text(lemma)]
            )
        }

        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: ReferenceDictionary(database: db)
        )

        // Seed user vocab entries on `ject`: 2 mastered, 1 learning, 1 unknown, 1 ignored (must not count)
        _ = try service.setFamiliarity(lemma: "jectword01", familiarity: .mastered)
        _ = try service.setFamiliarity(lemma: "jectword02", familiarity: .mastered)
        _ = try service.setFamiliarity(lemma: "jectword03", familiarity: .learning)
        _ = try service.setFamiliarity(lemma: "jectword04", familiarity: .unknown)
        _ = try service.markAsIgnored(lemma: "jectword05")

        let snapshot = try service.queryRootLibrary()
        XCTAssertEqual(snapshot.items.map(\.allomorphId), ["fic", "ject", "rare"])

        let fic = try XCTUnwrap(snapshot.items.first(where: { $0.allomorphId == "fic" }))
        XCTAssertEqual(fic.totalWordCount, 32)
        XCTAssertEqual(fic.commonWordCount, 25, "Common word cutoff must never exceed 25")
        XCTAssertEqual(fic.uncommonWordCount, 7)

        let ject = try XCTUnwrap(snapshot.items.first(where: { $0.allomorphId == "ject" }))
        XCTAssertEqual(ject.totalWordCount, 24)
        XCTAssertEqual(ject.commonWordCount, 15)
        XCTAssertEqual(ject.uncommonWordCount, 9)
        XCTAssertEqual(ject.savedWordCount, 4, "Ignored words must not be counted in savedWordCount")
        XCTAssertEqual(ject.masteredWordCount, 2)
        XCTAssertEqual(ject.learningWordCount, 1)
        XCTAssertEqual(ject.unknownWordCount, 1)

        let rare = try XCTUnwrap(snapshot.items.first(where: { $0.allomorphId == "rare" }))
        XCTAssertEqual(rare.totalWordCount, 8)
        XCTAssertEqual(rare.commonWordCount, 5, "All-low-frequency roots fall back to min(total, 5)")
        XCTAssertEqual(rare.uncommonWordCount, 3)

        // Verify detail snapshot marks ranks 1...15 as common and 16...24 as uncommon
        let jectDetail = try XCTUnwrap(try service.rootLibraryDetail(forAllomorphId: "ject"))
        XCTAssertEqual(jectDetail.commonWords.count, 15)
        XCTAssertEqual(jectDetail.uncommonWords.count, 9)
        XCTAssertEqual(jectDetail.words.first?.rank, 1)
        XCTAssertEqual(jectDetail.words.first?.vocabEntry?.familiarity, .mastered)
    }

    // MARK: - 3. Browse Progress Persistence & Automatic Quiz Unlock Threshold

    func testBrowseProgressPersistsAcrossReopenAndUnlocksOnlyAfterLastCommonWord() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("root-progress-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let userDBPath = tempDir.appendingPathComponent("user.sqlite").path

        let db = try makeSyntheticWordRootDB()
        try db.execute(
            """
            INSERT INTO roots (root_id, family_id, canonical_form, origin, core_meaning_zh)
            VALUES ('spect', 'fam_spect', 'spect', 'Latin', '看、觀察');
            INSERT INTO root_allomorphs (allomorph_id, root_id, family_id, surface_form, is_canonical)
            VALUES ('spect', 'spect', 'fam_spect', 'spect', 1);
            """
        )
        // 15 common + 5 uncommon = 20 words
        for i in 1...20 {
            let lemma = String(format: "spectword%02d", i)
            let freq = i <= 15 ? 4.5 : 2.5
            try db.execute(
                "INSERT INTO entries (lemma, primary_pos, zh_brief, word_freq) VALUES (?, '動', ?, ?);",
                bindings: [.text(lemma), .text("觀察\(i)"), .real(freq)]
            )
            try db.execute(
                "INSERT INTO word_morphemes (lemma, classification, segments_json, primary_root_id, primary_allomorph_id) VALUES (?, 'decomposable', '[]', 'spect', 'spect');",
                bindings: [.text(lemma)]
            )
        }
        let refDict = ReferenceDictionary(database: db)

        let t1 = Date(timeIntervalSince1970: 1_700_000_000)
        do {
            let service = ReadingService(userDB: try UserDatabase(path: userDBPath), referenceDictionary: refDict)
            // View up to #10 (index 9) -> 10 / 15, still locked
            let mid = try XCTUnwrap(try service.recordRootBrowseProgress(allomorphId: "spect", viewedIndex: 9, now: t1))
            XCTAssertEqual(mid.viewedCount, 10)
            XCTAssertEqual(mid.lastViewedIndex, 9)
            XCTAssertFalse(mid.isQuizUnlocked)
            XCTAssertNil(mid.unlockedAt)

            let detail = try XCTUnwrap(try service.rootLibraryDetail(forAllomorphId: "spect"))
            XCTAssertEqual(detail.summary.progressStatus, .inProgress)
            XCTAssertEqual(detail.summary.viewedCount, 10)
            XCTAssertEqual(detail.summary.remainingCommonWordCount, 5)
            XCTAssertEqual(detail.summary.nextResumeIndex, 10, "Resume from #11 (0-based index 10)")
            XCTAssertEqual(detail.summary.quizScopeWordCount, 0)
        }

        // Re-open persistent SQLite from disk and verify 10 / 15 survived
        let t2 = t1.addingTimeInterval(600)
        do {
            let reopened = ReadingService(userDB: try UserDatabase(path: userDBPath), referenceDictionary: refDict)
            let persisted = try XCTUnwrap(try reopened.rootBrowseProgress(forAllomorphId: "spect"))
            XCTAssertEqual(persisted.viewedCount, 10)
            XCTAssertFalse(persisted.isQuizUnlocked)

            // View #14 (index 13) -> still 14 / 15, NOT unlocked yet
            let almost = try XCTUnwrap(try reopened.recordRootBrowseProgress(allomorphId: "spect", viewedIndex: 13, now: t2))
            XCTAssertEqual(almost.viewedCount, 14)
            XCTAssertFalse(almost.isQuizUnlocked)

            // View #15 (index 14, last common word) -> automatically unlocks!
            let t3 = t2.addingTimeInterval(60)
            let unlocked = try XCTUnwrap(try reopened.recordRootBrowseProgress(allomorphId: "spect", viewedIndex: 14, now: t3))
            XCTAssertEqual(unlocked.viewedCount, 15)
            XCTAssertTrue(unlocked.isQuizUnlocked)
            XCTAssertEqual(unlocked.unlockedAt, t3)

            // Continue browsing into uncommon words (#17, index 16) -> quizScopeWordCount expands to 17
            let t4 = t3.addingTimeInterval(60)
            let extended = try XCTUnwrap(try reopened.recordRootBrowseProgress(allomorphId: "spect", viewedIndex: 16, now: t4))
            XCTAssertEqual(extended.viewedCount, 17)
            XCTAssertTrue(extended.isQuizUnlocked)
            XCTAssertEqual(extended.unlockedAt, t3, "Original unlock timestamp must be preserved")

            // Revisiting #1 (index 0) keeps viewedCount monotonic and unlocked state intact
            let revisited = try XCTUnwrap(try reopened.recordRootBrowseProgress(allomorphId: "spect", viewedIndex: 0, now: t4.addingTimeInterval(30)))
            XCTAssertEqual(revisited.viewedCount, 17)
            XCTAssertEqual(revisited.lastViewedIndex, 0)
            XCTAssertTrue(revisited.isQuizUnlocked)

            let finalDetail = try XCTUnwrap(try reopened.rootLibraryDetail(forAllomorphId: "spect"))
            XCTAssertEqual(finalDetail.summary.progressStatus, .quizUnlocked)
            XCTAssertEqual(finalDetail.summary.quizScopeWordCount, 17)
        }
    }

    // MARK: - 4. Legacy Schema v1 Graceful Degradation

    func testLegacySchemaV1ReferenceDBSafelyReturnsEmptyRootLibrary() throws {
        let legacyService = try TestFixtureBuilder.makeInMemoryService()
        let snapshot = try legacyService.queryRootLibrary()
        XCTAssertTrue(snapshot.items.isEmpty)
        XCTAssertEqual(snapshot.totalCatalogCount, 0)
        XCTAssertNil(try legacyService.rootLibraryDetail(forAllomorphId: "ject"))
        XCTAssertNil(try legacyService.recordRootBrowseProgress(allomorphId: "ject", viewedIndex: 0))
    }
}
