import Foundation
import XCTest
@testable import ReadingCore

/// Phase 6-2.6 (#140): 測驗背面同字根已掌握錨點篩選與每日測驗同字根 8–10 題防連考排程測試。
final class QuizRootAnchorsAndSpacingTests: XCTestCase {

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
            domain: "QuizRootAnchorsAndSpacingTests",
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

    // MARK: - 1. Back-of-Card Mastered Anchors Filtering & Silent Omission

    func testQuizBackRootContextFiltersOnlyMasteredSameRootAnchorsAndOmitsWhenEmpty() throws {
        let service = try makeService()
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        // Initially no mastered cognates -> breakdown exists, masteredAnchors is empty (silent omission)
        let emptyCtx = try service.quizBackRootContext(forLemma: "reject")
        XCTAssertNotNil(emptyCtx.breakdown)
        XCTAssertTrue(emptyCtx.masteredAnchors.isEmpty)

        // Seed `ject` family with different familiarities:
        // - `project`: mastered (SHOULD appear as anchor)
        // - `eject`: mastered (SHOULD appear as anchor)
        // - `inject`: learning (must NOT appear as mastered anchor)
        // - `reject`: mastered (self — must NOT appear as anchor for `reject`)
        _ = try service.setFamiliarity(lemma: "project", familiarity: .mastered, now: now)
        _ = try service.setFamiliarity(lemma: "eject", familiarity: .mastered, now: now)
        _ = try service.setFamiliarity(lemma: "inject", familiarity: .learning, now: now)
        _ = try service.setFamiliarity(lemma: "reject", familiarity: .mastered, now: now)

        let ctx = try service.quizBackRootContext(forLemma: "reject")
        XCTAssertEqual(ctx.breakdown?.primaryRoot.rootId, "ject")
        XCTAssertEqual(Set(ctx.masteredAnchors.map(\.lemma)), Set(["project", "eject"]))
        XCTAssertFalse(ctx.masteredAnchors.map(\.lemma).contains("inject"), "Non-mastered words must not appear as mastered anchors")
        XCTAssertFalse(ctx.masteredAnchors.map(\.lemma).contains("reject"), "Self lemma must not appear as its own anchor")

        // Opaque word (`understand`) returns `(nil, [])`
        let opaqueCtx = try service.quizBackRootContext(forLemma: "understand")
        XCTAssertNil(opaqueCtx.breakdown)
        XCTAssertTrue(opaqueCtx.masteredAnchors.isEmpty)

        // Verify `buildQuizRound` hydrates breakdown & mastered anchors onto `QuizCardItem`
        _ = try service.setFamiliarity(lemma: "inject", familiarity: .unknown, now: now) // due now
        let round = try service.buildQuizRound(now: now)
        let injectCard = try XCTUnwrap(round.first(where: { $0.lemma == "inject" }))
        XCTAssertEqual(injectCard.wordRootBreakdown?.primaryRoot.rootId, "ject")
        XCTAssertTrue(Set(injectCard.masteredRootAnchors.map(\.lemma)).isSuperset(of: ["project", "eject"]))
    }

    // MARK: - 2. Daily Quiz Anti-Clustering Spacing Algorithm (8–10 Cards Apart)

    func testDailyQuizRootSpacerMaintainsAtLeast8To10GapWhenPoolAllows() {
        struct MockCard: Equatable {
            let id: String
            let root: String?
        }

        // 20 cards where 3 `ject` words start clustered right next to each other at indices 0, 1, 2
        var deck: [MockCard] = [
            MockCard(id: "ject1", root: "ject"),
            MockCard(id: "ject2", root: "ject"),
            MockCard(id: "ject3", root: "ject")
        ]
        for i in 1...17 {
            deck.append(MockCard(id: "other\(i)", root: "root_\(i)"))
        }

        let spaced = DailyQuizRootSpacer.spaceByRoot(deck, minSpacing: 9) { $0.root }
        XCTAssertEqual(spaced.count, 20, "Must emit all 20 items without dropping any")
        XCTAssertEqual(Set(spaced.map(\.id)), Set(deck.map(\.id)))

        let jectIndices = spaced.enumerated().compactMap { $0.element.root == "ject" ? $0.offset : nil }
        XCTAssertEqual(jectIndices.count, 3)
        for i in 0..<(jectIndices.count - 1) {
            let gap = jectIndices[i + 1] - jectIndices[i]
            XCTAssertGreaterThanOrEqual(gap, 9, "Same-root cards must be spaced at least 9 slots apart (8–10 rule)")
        }
    }

    func testDailyQuizRootSpacerDegradesGracefullyWithoutDroppingOrLoopingOnTinyOrDensePools() {
        struct MockCard: Equatable {
            let id: String
            let root: String?
        }

        // Case A: All 5 cards share the same root -> must emit all 5 without hanging or dropping
        let allSame = (1...5).map { MockCard(id: "j\($0)", root: "ject") }
        let spacedSame = DailyQuizRootSpacer.spaceByRoot(allSame, minSpacing: 9) { $0.root }
        XCTAssertEqual(spacedSame.map(\.id), allSame.map(\.id))

        // Case B: 3 `ject` + 3 `port` -> should interleave `ject, port, ject, port, ject, port`
        let twoRoots = [
            MockCard(id: "j1", root: "ject"),
            MockCard(id: "j2", root: "ject"),
            MockCard(id: "j3", root: "ject"),
            MockCard(id: "p1", root: "port"),
            MockCard(id: "p2", root: "port"),
            MockCard(id: "p3", root: "port")
        ]
        let spacedTwo = DailyQuizRootSpacer.spaceByRoot(twoRoots, minSpacing: 9) { $0.root }
        XCTAssertEqual(spacedTwo.count, 6)
        XCTAssertEqual(Set(spacedTwo.map(\.id)), Set(twoRoots.map(\.id)))
        for i in 0..<(spacedTwo.count - 1) {
            XCTAssertNotEqual(spacedTwo[i].root, spacedTwo[i + 1].root, "Dense 2-root pool should alternate maximally")
        }
    }

    // MARK: - 3. End-to-End Daily Quiz Round Integration With Synthetic 20-Card DB

    func testBuildDailyQuizRoundSpacesSameRootWordsAcross20CardDeck() throws {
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

        let service = ReadingService(userDB: try UserDatabase(path: ":memory:"), referenceDictionary: ReferenceDictionary(database: db))
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        // 2 high-frequency `ject` words (would normally sit at #0 and #1!) + 18 unrelated words
        for i in 1...2 {
            let lemma = "jecthigh\(i)"
            try db.execute("INSERT INTO entries (lemma, primary_pos, zh_brief, word_freq) VALUES (?, '動', '投擲', ?);", bindings: [.text(lemma), .real(6.0 - Double(i) * 0.01)])
            try db.execute("INSERT INTO word_morphemes (lemma, classification, segments_json, primary_root_id, primary_allomorph_id) VALUES (?, 'decomposable', '[]', 'ject', 'ject');", bindings: [.text(lemma)])
            _ = try service.setFamiliarity(lemma: lemma, familiarity: .unknown, now: now)
        }
        for i in 1...18 {
            let lemma = String(format: "plain%02d", i)
            try db.execute("INSERT INTO entries (lemma, primary_pos, zh_brief, word_freq) VALUES (?, '名', '一般字', ?);", bindings: [.text(lemma), .real(4.0 - Double(i) * 0.05)])
            _ = try service.setFamiliarity(lemma: lemma, familiarity: .unknown, now: now)
        }

        let round = try service.buildQuizRound(limit: 20, now: now)
        XCTAssertEqual(round.count, 20)
        let jectPositions = round.enumerated().compactMap { $0.element.lemma.hasPrefix("jecthigh") ? $0.offset : nil }
        XCTAssertEqual(jectPositions.count, 2)
        XCTAssertGreaterThanOrEqual(jectPositions[1] - jectPositions[0], 9, "Daily quiz must space same-root words at least 9 positions apart")
    }
}
