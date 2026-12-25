import Foundation
import XCTest
@testable import ReadingCore

/// Phase 6-3.1 (#144): 詞素庫資料查詢、活躍詞綴分群、全域搜尋、字根 A–Z 篩選與獨立詞素 FSRS 持久化測試。
final class MorphemeLibraryDataAndFSRSTests: XCTestCase {
    private let baseNow = Date(timeIntervalSince1970: 1_767_000_000)

    private func locateFile(_ relativePath: String) throws -> URL {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent(relativePath)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            dir.deleteLastPathComponent()
        }
        throw NSError(
            domain: "MorphemeLibraryDataAndFSRSTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate \(relativePath)"]
        )
    }

    private func makeService(referencePath: String = "data/sample_reference.sqlite", userDBPath: String = ":memory:") throws -> ReadingService {
        let refURL = try locateFile(referencePath)
        let refDict = try ReferenceDictionary(path: refURL.path)
        let userDB = try UserDatabase(path: userDBPath)
        return ReadingService(userDB: userDB, referenceDictionary: refDict)
    }

    // MARK: - 1. Independent Morpheme FSRS Cold-Start, Persistence & Isolation from Vocab/Daily Quiz

    func testIndependentMorphemeFSRSColdStartPersistenceAndIsolation() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("morpheme-fsrs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let userDBPath = tempDir.appendingPathComponent("user.sqlite").path

        let service = try makeService(userDBPath: userDBPath)

        // Cold start: morpheme FSRS table must be completely empty (zero preloading)
        XCTAssertTrue(try service.allMorphemeFSRSStates().isEmpty)
        let initialHub = try service.morphemeHubSnapshot(now: baseNow)
        XCTAssertEqual(initialHub.totalDueMorphemeCount, 0)
        XCTAssertEqual(initialHub.prefixPillar.masteredCount, 0)
        XCTAssertEqual(try service.quizHomeSummary(now: baseNow).totalDailyDueCount, 0)

        // Mark familiarity for a prefix (unknown -> due immediately), a suffix (learning -> +1d), and a root (mastered -> +30d)
        let prefixState = try service.setMorphemeFamiliarity(
            kind: .prefix,
            morphemeId: "pre_in",
            familiarity: .unknown,
            now: baseNow
        )
        let suffixState = try service.setMorphemeFamiliarity(
            kind: .suffix,
            morphemeId: "suf_tion",
            familiarity: .learning,
            now: baseNow
        )
        let rootCatalog = try XCTUnwrap(service.queryRootLibrary().items.first)
        let rootState = try service.setMorphemeFamiliarity(
            kind: .root,
            morphemeId: rootCatalog.allomorphId,
            familiarity: .mastered,
            now: baseNow
        )

        XCTAssertEqual(prefixState.familiarity, .unknown)
        XCTAssertTrue(prefixState.isDue(at: baseNow))
        XCTAssertEqual(suffixState.familiarity, .learning)
        XCTAssertFalse(suffixState.isDue(at: baseNow))
        XCTAssertTrue(suffixState.isDue(at: baseNow.addingTimeInterval(2 * FSRSEngine.secondsPerDay)))
        XCTAssertEqual(rootState.familiarity, .mastered)
        XCTAssertFalse(rootState.isDue(at: baseNow.addingTimeInterval(10 * FSRSEngine.secondsPerDay)))

        // Strict isolation: vocab_entries and daily quiz dueCount must remain completely untouched
        XCTAssertTrue(try service.queryVocab(filter: .all).items.isEmpty)
        XCTAssertEqual(try service.quizHomeSummary(now: baseNow).totalDailyDueCount, 0)

        // Reopen database from disk to verify persistence
        let reopened = try makeService(userDBPath: userDBPath)
        let persisted = try reopened.allMorphemeFSRSStates()
        XCTAssertEqual(persisted.count, 3)
        XCTAssertEqual(try reopened.morphemeFSRSState(kind: .prefix, morphemeId: "pre_in")?.familiarity, .unknown)
        XCTAssertEqual(try reopened.morphemeFSRSState(kind: .suffix, morphemeId: "suf_tion")?.familiarity, .learning)
        XCTAssertEqual(try reopened.morphemeFSRSState(kind: .root, morphemeId: rootCatalog.allomorphId)?.familiarity, .mastered)

        // Root detail and root library item reflect independent morpheme familiarity
        let rootDetail = try XCTUnwrap(try reopened.rootLibraryDetail(forAllomorphId: rootCatalog.allomorphId))
        XCTAssertEqual(rootDetail.morphemeFSRSState?.familiarity, .mastered)
        XCTAssertEqual(rootDetail.summary.morphemeFamiliarity, .mastered)
    }

    // MARK: - 2. Active Affix Filtering, Semantic/POS Grouping & High-Frequency Ordering

    func testActiveAffixFilteringExcludesZeroWordAndOpaqueOnlyAffixes() throws {
        // Build an in-memory Schema v2 reference DB with active, inactive, and opaque-only affixes
        let db = try SQLiteDatabase(path: ":memory:")
        try db.execute("""
            CREATE TABLE entries (
                lemma TEXT PRIMARY KEY,
                primary_pos TEXT NOT NULL DEFAULT '',
                zh_brief TEXT NOT NULL DEFAULT '',
                word_freq REAL NOT NULL DEFAULT 0.0
            );
            CREATE TABLE roots (
                root_id TEXT PRIMARY KEY, family_id TEXT NOT NULL, canonical_form TEXT NOT NULL,
                origin TEXT NOT NULL DEFAULT '', core_meaning_zh TEXT NOT NULL DEFAULT '',
                all_meanings_zh_json TEXT NOT NULL DEFAULT '[]', explanation_zh TEXT NOT NULL DEFAULT '',
                meaning_en TEXT NOT NULL DEFAULT '', etymology_note TEXT NOT NULL DEFAULT ''
            );
            CREATE TABLE root_allomorphs (
                allomorph_id TEXT PRIMARY KEY, root_id TEXT NOT NULL, family_id TEXT NOT NULL,
                surface_form TEXT NOT NULL, is_canonical INTEGER NOT NULL DEFAULT 1, note_zh TEXT NOT NULL DEFAULT ''
            );
            CREATE TABLE affixes (
                affix_id TEXT PRIMARY KEY, kind TEXT NOT NULL, canonical_form TEXT NOT NULL,
                surface_forms_json TEXT NOT NULL DEFAULT '[]', origin TEXT NOT NULL DEFAULT '',
                core_meaning_zh TEXT NOT NULL DEFAULT '', all_meanings_zh_json TEXT NOT NULL DEFAULT '[]',
                explanation_zh TEXT NOT NULL DEFAULT '', meaning_en TEXT NOT NULL DEFAULT '',
                categories_zh_json TEXT NOT NULL DEFAULT '[]'
            );
            CREATE TABLE word_morphemes (
                lemma TEXT PRIMARY KEY, classification TEXT NOT NULL, segments_json TEXT NOT NULL DEFAULT '[]',
                primary_root_id TEXT, primary_allomorph_id TEXT,
                root_ids_json TEXT NOT NULL DEFAULT '[]', allomorph_ids_json TEXT NOT NULL DEFAULT '[]',
                bridge_zh TEXT NOT NULL DEFAULT ''
            );
        """)

        try db.execute("INSERT INTO entries VALUES ('inject', 'v.', '注射', 4.5), ('illegal', 'adj.', '非法的', 4.8), ('preview', 'n.', '預覽', 4.2), ('opaqueonly', 'n.', '不透明字', 5.0), ('action', 'n.', '行動', 5.4), ('active', 'adj.', '活躍的', 5.1);")
        try db.execute("INSERT INTO roots VALUES ('r_ject', 'f_ject', 'ject', 'Latin', '投、擲', '[\"投、擲\"]', '投擲', 'throw', '');")
        try db.execute("INSERT INTO root_allomorphs VALUES ('a_ject', 'r_ject', 'f_ject', 'ject', 1, '');")

        // Active prefixes: pre_in (2 high-freq words), pre_pre (1 high-freq word)
        // Inactive prefixes: pre_zero (0 words), pre_opaque (only opaque_or_atomic word)
        try db.execute("""
            INSERT INTO affixes VALUES
            ('pre_in', 'prefix', 'in', '["in-","im-","il-","ir-"]', 'Latin', '否定、相反；向內', '["否定、相反","向內、進入"]', '接形容詞表否定；接動詞表向內', 'not; into', '["否定／相反","方向／位置"]'),
            ('pre_pre', 'prefix', 'pre', '["pre-"]', 'Latin', '在……之前', '["在……之前"]', '表示時間在前', 'before', '["時間／順序"]'),
            ('pre_zero', 'prefix', 'ambi', '["ambi-"]', 'Latin', '兩邊', '["兩邊"]', '', 'both', '["程度／數量"]'),
            ('pre_opaque', 'prefix', 'sub', '["sub-"]', 'Latin', '在……之下', '["在……之下"]', '', 'under', '["方向／位置"]'),
            ('suf_tion', 'suffix', 'tion', '["-tion","-sion"]', 'Latin', '行為、狀態（名詞）', '["行為、狀態"]', '構成抽象名詞', 'action', '["名詞"]'),
            ('suf_ive', 'suffix', 'ive', '["-ive"]', 'Latin', '具有……傾向的（形容詞）', '["具有……傾向的"]', '構成形容詞', 'tending to', '["形容詞"]');
        """)

        try db.execute("""
            INSERT INTO word_morphemes VALUES
            ('inject', 'decomposable', '[{"kind":"prefix","morpheme_id":"pre_in","surface":"in-","meaning_zh":"向內"},{"kind":"root","morpheme_id":"r_ject","allomorph_id":"a_ject","surface":"ject","meaning_zh":"投"}]', 'r_ject', 'a_ject', '["r_ject"]', '["a_ject"]', '向內投 → 注射'),
            ('illegal', 'decomposable', '[{"kind":"prefix","morpheme_id":"pre_in","surface":"il-","meaning_zh":"非"}]', NULL, NULL, '[]', '[]', '不合法'),
            ('preview', 'decomposable', '[{"kind":"prefix","morpheme_id":"pre_pre","surface":"pre-","meaning_zh":"預先"}]', NULL, NULL, '[]', '[]', '預先看'),
            ('opaqueonly', 'opaque_or_atomic', '[{"kind":"prefix","morpheme_id":"pre_opaque","surface":"sub-","meaning_zh":"下"}]', NULL, NULL, '[]', '[]', ''),
            ('action', 'decomposable', '[{"kind":"suffix","morpheme_id":"suf_tion","surface":"-tion","meaning_zh":"名詞"}]', NULL, NULL, '[]', '[]', ''),
            ('active', 'decomposable', '[{"kind":"suffix","morpheme_id":"suf_ive","surface":"-ive","meaning_zh":"形容詞"}]', NULL, NULL, '[]', '[]', '');
        """)

        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: ReferenceDictionary(database: db)
        )

        let prefixAtlas = try service.queryAffixAtlas(kind: .prefix, now: baseNow)
        XCTAssertEqual(prefixAtlas.totalActiveCount, 2, "Zero-word and opaque-only affixes must be excluded")
        XCTAssertEqual(prefixAtlas.allItems.map(\.affixId), ["pre_in", "pre_pre"], "Higher frequency derivative count must come first")
        XCTAssertEqual(prefixAtlas.groups.map(\.categoryKey), ["否定／相反", "方向／位置", "時間／順序"])

        let suffixAtlas = try service.queryAffixAtlas(kind: .suffix, now: baseNow)
        XCTAssertEqual(suffixAtlas.totalActiveCount, 2)
        XCTAssertEqual(suffixAtlas.groups.map(\.categoryKey), ["名詞", "形容詞"])
    }

    func testFullReferenceDatabaseActiveAffixGroupingAndCounts() throws {
        // Run against the shipped data/reference.sqlite when present in the workspace
        let refURL: URL
        do {
            refURL = try locateFile("data/reference.sqlite")
        } catch {
            return
        }
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try ReferenceDictionary(path: refURL.path)
        )

        let prefixAtlas = try service.queryAffixAtlas(kind: .prefix, now: baseNow)
        let suffixAtlas = try service.queryAffixAtlas(kind: .suffix, now: baseNow)

        XCTAssertEqual(prefixAtlas.totalActiveCount, 57, "Shipped reference DB has 57 active prefixes")
        XCTAssertGreaterThanOrEqual(suffixAtlas.totalActiveCount, 139, "Shipped reference DB has ~139-140 active suffixes")
        XCTAssertEqual(
            prefixAtlas.groups.map(\.categoryKey),
            ["否定／相反", "方向／位置", "時間／順序", "程度／數量", "共同／關係", "使動"]
        )
        XCTAssertEqual(
            suffixAtlas.groups.map(\.categoryKey),
            ["名詞", "形容詞", "動詞", "副詞", "數詞"]
        )
        // Verify high-frequency ordering inside each group
        for group in prefixAtlas.groups + suffixAtlas.groups {
            for idx in 1..<group.items.count {
                let prev = group.items[idx - 1]
                let curr = group.items[idx]
                XCTAssertGreaterThanOrEqual(prev.highFreqWordCount, curr.highFreqWordCount)
            }
        }
    }

    // MARK: - 3. Global Search & Root Atlas A–Z Filter

    func testGlobalMorphemeSearchAndRootAZFiltering() throws {
        let service = try makeService()

        // Search by assimilated variant spelling ("im-" -> pre_in)
        let imSearch = try service.searchMorphemes(query: "im-")
        XCTAssertTrue(imSearch.prefixes.contains { $0.morphemeId == "pre_in" })

        // Search by Chinese meaning
        let meaningSearch = try service.searchMorphemes(query: "投")
        XCTAssertFalse(meaningSearch.roots.isEmpty)

        // Search by representative English word ("reject" -> ject root + re- prefix)
        let wordSearch = try service.searchMorphemes(query: "reject")
        XCTAssertTrue(wordSearch.roots.contains { $0.displayTitle.lowercased() == "ject" })
        XCTAssertTrue(wordSearch.prefixes.contains { $0.morphemeId == "pre_re" })

        // Root A–Z initial letter filter
        let allRoots = try service.queryRootLibrary()
        XCTAssertFalse(allRoots.availableInitialLetters.isEmpty)
        let jRoots = try service.queryRootLibrary(initialLetter: "J")
        XCTAssertFalse(jRoots.items.isEmpty)
        XCTAssertTrue(jRoots.items.allSatisfy { $0.initialLetter == "J" })
    }

    // MARK: - 4. Affix Detail Page, First-Origin Preservation & Hub Continue Shelf

    func testAffixDetailQuickCollectPreservesExistingOriginAndPopulatesHubContinue() throws {
        let service = try makeService()

        // Pre-collect "reject" from an article to verify its origin is NOT overwritten
        let article = try service.importArticle(
            title: "Design Note",
            rawBody: "We should not reject useful feedback.",
            now: baseNow
        )
        let fromArticle = try service.collectActiveWord(
            lemma: "reject",
            displayForm: "reject",
            origin: .article(articleId: article.id, focusIndex: 1),
            now: baseNow
        )
        XCTAssertEqual(fromArticle.originKind, .article)

        // Inspect re- affix detail
        let detailBefore = try XCTUnwrap(try service.morphemeAffixDetail(forAffixId: "pre_re"))
        XCTAssertEqual(detailBefore.displayForm, "re-")
        XCTAssertFalse(detailBefore.meaningCards.isEmpty)
        XCTAssertTrue(detailBefore.savedWords.contains { $0.lemma == "reject" })
        let uncollected = try XCTUnwrap(detailBefore.highFrequencyWords.first)

        // Collect a brand-new word from pre_re -> origin recorded as morpheme library ("詞素庫 · re-")
        let collectedNew = try service.collectWordFromAffixDetail(
            lemma: uncollected.lemma,
            affixId: "pre_re",
            now: baseNow.addingTimeInterval(60)
        )
        XCTAssertEqual(collectedNew.originKind, .root)
        XCTAssertEqual(collectedNew.originKind.displayTitle, "詞素庫")
        let resolvedOrigin = try XCTUnwrap(service.resolveMorphemeOrigin(collectedNew.originSourceLemma))
        XCTAssertEqual(resolvedOrigin.displaySpelling, "re-")
        XCTAssertEqual(resolvedOrigin.target, .affix(kind: .prefix, affixId: "pre_re"))

        // Re-collecting existing article word via affix page must preserve original `.article` origin
        let recollectedArticleWord = try service.collectWordFromAffixDetail(
            lemma: "reject",
            affixId: "pre_re",
            now: baseNow.addingTimeInterval(120)
        )
        XCTAssertEqual(recollectedArticleWord.originKind, .article)
        XCTAssertEqual(recollectedArticleWord.originArticleId, article.id)

        // Record recent visits & familiarity, verify Hub "繼續學習" caps at 4 sorted by recency
        try service.recordMorphemeVisit(kind: .prefix, morphemeId: "pre_re", now: baseNow.addingTimeInterval(10))
        _ = try service.setMorphemeFamiliarity(kind: .prefix, morphemeId: "pre_re", familiarity: .learning, now: baseNow.addingTimeInterval(20))
        try service.recordMorphemeVisit(kind: .suffix, morphemeId: "suf_tion", now: baseNow.addingTimeInterval(30))

        let hub = try service.morphemeHubSnapshot(now: baseNow.addingTimeInterval(40))
        XCTAssertGreaterThan(hub.totalActiveMorphemeCount, 0)
        XCTAssertEqual(hub.continueItems.first?.morphemeId, "suf_tion")
        XCTAssertTrue(hub.continueItems.contains { $0.morphemeId == "pre_re" && $0.statusTone == .learning })
        XCTAssertLessThanOrEqual(hub.continueItems.count, 4)
    }

    // MARK: - 5. Schema v7 -> v8 Migration Regression (Existing Pre-6-3 User DB)

    func testSchemaV7DatabaseMigratesMorphemeTablesAndLoadsMorphemeHub() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("morpheme-v7-migration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let userDBPath = tempDir.appendingPathComponent("user.sqlite").path

        // 1. Simulate an existing Phase 6-2 (schema v7) user database without Phase 6-3 morpheme tables.
        _ = try UserDatabase(path: userDBPath)
        do {
            let rawDB = try SQLiteDatabase(path: userDBPath, readOnly: false)
            try rawDB.execute("""
                DROP TABLE IF EXISTS morpheme_fsrs_states;
                DROP TABLE IF EXISTS morpheme_recent_visits;
                DROP TABLE IF EXISTS morpheme_quiz_sessions;
                PRAGMA user_version = 7;
            """)
        }

        // 2. Reopen via ReadingService (which runs UserDatabase.ensureSchema()) and verify full migration.
        let upgradedService = try makeService(userDBPath: userDBPath)
        let hub = try upgradedService.morphemeHubSnapshot(now: baseNow)
        XCTAssertGreaterThan(hub.totalActiveMorphemeCount, 0)
        XCTAssertGreaterThan(hub.rootPillar.totalCount, 0)
        XCTAssertGreaterThan(hub.prefixPillar.totalCount, 0)
        XCTAssertGreaterThan(hub.suffixPillar.totalCount, 0)

        let quizSummary = try upgradedService.morphemeQuizHomeSummary(now: baseNow)
        XCTAssertNil(quizSummary.activeSession)

        _ = try upgradedService.setMorphemeFamiliarity(kind: .prefix, morphemeId: "pre_re", familiarity: .learning, now: baseNow)
        try upgradedService.recordMorphemeVisit(kind: .prefix, morphemeId: "pre_re", now: baseNow)

        let verifyDB = try SQLiteDatabase(path: userDBPath, readOnly: true)
        let migratedVersion = try verifyDB.query("PRAGMA user_version;").first?.int(0) ?? 0
        XCTAssertGreaterThanOrEqual(migratedVersion, 8)
    }
}
