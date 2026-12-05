import Foundation
import XCTest
import ReadingCore

final class VocabClassificationTests: XCTestCase {

    // MARK: - Helper with Dual-Hit Relation Fixture

    private func makeDualHitReferenceDictionary() throws -> ReferenceDictionary {
        let db = try SQLiteDatabase(path: ":memory:", readOnly: false)
        try db.execute(
            """
            CREATE TABLE entries (
                lemma TEXT PRIMARY KEY,
                ipa TEXT NOT NULL DEFAULT '',
                primary_pos TEXT NOT NULL,
                zh_brief TEXT NOT NULL,
                definitions_json TEXT NOT NULL,
                examples_json TEXT NOT NULL,
                inflections_json TEXT NOT NULL,
                word_freq REAL NOT NULL DEFAULT 0.0
            );
            CREATE TABLE inflections (
                form TEXT NOT NULL,
                lemma TEXT NOT NULL,
                form_label TEXT NOT NULL,
                PRIMARY KEY (form, lemma)
            );
            CREATE TABLE relations (
                source_lemma TEXT NOT NULL,
                target_lemma TEXT NOT NULL,
                relation_type TEXT NOT NULL,
                rank INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (source_lemma, target_lemma, relation_type)
            );
            CREATE TABLE metadata (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );
            """
        )

        let words: [(String, String, String)] = [
            ("adapt", "動", "適應"),
            ("adaptation", "名", "適應；改編"),
            ("adaptive", "形", "適應性的"),
            ("adjust", "動", "調整"),
            ("adopt", "動", "採用"),
            ("overlap", "形", "雙重命中詞"),
            ("other", "動", "另一個主動詞")
        ]
        for (lemma, pos, zh) in words {
            try db.execute(
                """
                INSERT INTO entries (lemma, ipa, primary_pos, zh_brief, definitions_json, examples_json, inflections_json, word_freq)
                VALUES (?, '', ?, ?, '[]', '[]', '[]', 4.5);
                """,
                bindings: [.text(lemma), .text(pos), .text(zh)]
            )
        }

        // `overlap` hits BOTH pos_family AND synonym/confusable for `adapt`.
        // Also for `other`, `adjust` is a pos_family (testing upgrade from `related` -> `pos_family` across active collects).
        let rels: [(String, String, String, Int)] = [
            ("adapt", "adaptation", "pos_family", 1),
            ("adapt", "adaptive", "pos_family", 2),
            ("adapt", "overlap", "pos_family", 3),
            ("adapt", "overlap", "synonym", 1),
            ("adapt", "overlap", "confusable", 1),
            ("adapt", "adjust", "synonym", 2),
            ("adapt", "adopt", "confusable", 2),
            ("other", "adjust", "pos_family", 1)
        ]
        for (src, dst, relType, rank) in rels {
            try db.execute(
                "INSERT INTO relations (source_lemma, target_lemma, relation_type, rank) VALUES (?, ?, ?, ?);",
                bindings: [.text(src), .text(dst), .text(relType), .int(rank)]
            )
        }
        return ReferenceDictionary(database: db)
    }

    // MARK: - Split Rules & Dual-Hit Priority (#31)

    func testCollectActiveWordSplitsPosFamilyAndRelatedWithPosFamilyPriority() throws {
        let userDB = try UserDatabase(path: ":memory:")
        let refDict = try makeDualHitReferenceDictionary()
        let service = ReadingService(userDB: userDB, referenceDictionary: refDict)

        _ = try service.collectActiveWord(lemma: "adapt")

        let counts = try service.vocabCounts()
        XCTAssertEqual(counts.unknown, 1)
        XCTAssertEqual(counts.posFamily, 3) // adaptation, adaptive, overlap
        XCTAssertEqual(counts.related, 2)   // adjust (synonym), adopt (confusable)
        XCTAssertEqual(counts.all, 6)

        let posLemmas = Set(try service.listVocab(filter: .posFamily).map(\.lemma))
        let relLemmas = Set(try service.listVocab(filter: .related).map(\.lemma))
        XCTAssertEqual(posLemmas, ["adaptation", "adaptive", "overlap"])
        XCTAssertEqual(relLemmas, ["adjust", "adopt"])

        // Highlight styles reflect distinct posFamily vs related, both controlled by showExtendedHighlights toggle
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "adaptation", showExtendedHighlights: true), .posFamily)
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "overlap", showExtendedHighlights: true), .posFamily)
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "adjust", showExtendedHighlights: true), .related)
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "adopt", showExtendedHighlights: true), .related)

        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "adaptation", showExtendedHighlights: false), .none)
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "adopt", showExtendedHighlights: false), .none)

        // Lookup exposes extendedSourceLemma for both posFamily and related
        let posLookup = try service.lookupWord(surfaceForm: "adaptation")
        XCTAssertEqual(posLookup.generalEntry?.entryKind, .posFamily)
        XCTAssertEqual(posLookup.extendedSourceLemma, "adapt")

        let relLookup = try service.lookupWord(surfaceForm: "adopt")
        XCTAssertEqual(relLookup.generalEntry?.entryKind, .related)
        XCTAssertEqual(relLookup.extendedSourceLemma, "adapt")

        // Collecting `other` where `adjust` is a pos_family upgrades existing `related` -> `pos_family`
        _ = try service.collectActiveWord(lemma: "other")
        let upgradedAdjust = try service.lookupWord(surfaceForm: "adjust")
        XCTAssertEqual(upgradedAdjust.generalEntry?.entryKind, .posFamily)
        XCTAssertEqual(try service.vocabCounts().posFamily, 4)
        XCTAssertEqual(try service.vocabCounts().related, 1)
    }

    // MARK: - Legacy Database Auto-Migration (#31)

    func testLegacyExtendedRowsAutoMigrateWithoutDataLoss() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reading-migration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbPath = tempDir.appendingPathComponent("legacy_user.sqlite").path
        let now = Date().timeIntervalSince1970

        // Create a Phase 1 legacy database with `extended` rows and bidirectional relations
        do {
            let rawDB = try SQLiteDatabase(path: dbPath, readOnly: false)
            try rawDB.execute(
                """
                CREATE TABLE articles (
                    id TEXT PRIMARY KEY, title TEXT NOT NULL, raw_body TEXT NOT NULL,
                    paragraphs_json TEXT NOT NULL, sentence_count INTEGER NOT NULL,
                    farthest_focus_index INTEGER NOT NULL DEFAULT 0, last_focus_index INTEGER NOT NULL DEFAULT 0,
                    created_at REAL NOT NULL, updated_at REAL NOT NULL, deleted_at REAL, lang TEXT NOT NULL DEFAULT 'en'
                );
                CREATE TABLE vocab_entries (
                    id TEXT PRIMARY KEY, lemma TEXT NOT NULL, display_form TEXT NOT NULL,
                    is_proper_noun INTEGER NOT NULL DEFAULT 0, entry_kind TEXT NOT NULL,
                    familiarity TEXT, proper_note TEXT NOT NULL DEFAULT '', extended_source_lemma TEXT,
                    fsrs_stability REAL NOT NULL DEFAULT 0, fsrs_difficulty REAL NOT NULL DEFAULT 0,
                    fsrs_due_at REAL, fsrs_reps INTEGER NOT NULL DEFAULT 0, fsrs_lapses INTEGER NOT NULL DEFAULT 0,
                    created_at REAL NOT NULL, updated_at REAL NOT NULL, deleted_at REAL, lang TEXT NOT NULL DEFAULT 'en',
                    UNIQUE(lemma, is_proper_noun)
                );
                CREATE TABLE vocab_relations (
                    id TEXT PRIMARY KEY, source_entry_id TEXT NOT NULL, target_entry_id TEXT NOT NULL,
                    relation_type TEXT NOT NULL, updated_at REAL NOT NULL, deleted_at REAL,
                    UNIQUE(source_entry_id, target_entry_id, relation_type)
                );
                """
            )

            // Active source word `adapt`
            try rawDB.execute(
                "INSERT INTO vocab_entries (id, lemma, display_form, is_proper_noun, entry_kind, familiarity, created_at, updated_at) VALUES ('e-adapt', 'adapt', 'adapt', 0, 'active', 'unknown', ?, ?);",
                bindings: [.real(now), .real(now)]
            )
            // Legacy extended: pure pos_family
            try rawDB.execute(
                "INSERT INTO vocab_entries (id, lemma, display_form, is_proper_noun, entry_kind, extended_source_lemma, created_at, updated_at) VALUES ('e-adaptation', 'adaptation', 'adaptation', 0, 'extended', 'adapt', ?, ?);",
                bindings: [.real(now), .real(now)]
            )
            // Legacy extended: BOTH pos_family and synonym -> must migrate to pos_family
            try rawDB.execute(
                "INSERT INTO vocab_entries (id, lemma, display_form, is_proper_noun, entry_kind, extended_source_lemma, created_at, updated_at) VALUES ('e-dual', 'adaptive', 'adaptive', 0, 'extended', 'adapt', ?, ?);",
                bindings: [.real(now), .real(now)]
            )
            // Legacy extended: pure synonym -> related
            try rawDB.execute(
                "INSERT INTO vocab_entries (id, lemma, display_form, is_proper_noun, entry_kind, extended_source_lemma, created_at, updated_at) VALUES ('e-adjust', 'adjust', 'adjust', 0, 'extended', 'adapt', ?, ?);",
                bindings: [.real(now), .real(now)]
            )
            // Legacy extended: pure confusable -> related
            try rawDB.execute(
                "INSERT INTO vocab_entries (id, lemma, display_form, is_proper_noun, entry_kind, extended_source_lemma, created_at, updated_at) VALUES ('e-adopt', 'adopt', 'adopt', 0, 'extended', 'adapt', ?, ?);",
                bindings: [.real(now), .real(now)]
            )
            // Legacy extended: orphan without relations -> preserved as related (zero data loss)
            try rawDB.execute(
                "INSERT INTO vocab_entries (id, lemma, display_form, is_proper_noun, entry_kind, extended_source_lemma, created_at, updated_at) VALUES ('e-orphan', 'orphanword', 'orphanword', 0, 'extended', 'deletedsrc', ?, ?);",
                bindings: [.real(now), .real(now)]
            )

            let rels: [(String, String, String, String)] = [
                ("r1", "e-adapt", "e-adaptation", "pos_family"),
                ("r2", "e-adaptation", "e-adapt", "pos_family"),
                ("r3", "e-adapt", "e-dual", "pos_family"),
                ("r4", "e-dual", "e-adapt", "pos_family"),
                ("r5", "e-adapt", "e-dual", "synonym"),
                ("r6", "e-dual", "e-adapt", "synonym"),
                ("r7", "e-adapt", "e-adjust", "synonym"),
                ("r8", "e-adjust", "e-adapt", "synonym"),
                ("r9", "e-adapt", "e-adopt", "confusable"),
                ("r10", "e-adopt", "e-adapt", "confusable")
            ]
            for (id, src, dst, type) in rels {
                try rawDB.execute(
                    "INSERT INTO vocab_relations (id, source_entry_id, target_entry_id, relation_type, updated_at) VALUES (?, ?, ?, ?, ?);",
                    bindings: [.text(id), .text(src), .text(dst), .text(type), .real(now)]
                )
            }
        }

        // Opening via UserDatabase / ReadingService triggers automatic painless migration
        let service = try ReadingService(userDBPath: dbPath)

        let counts = try service.vocabCounts()
        XCTAssertEqual(counts.unknown, 1)
        XCTAssertEqual(counts.posFamily, 2) // adaptation, adaptive (dual)
        XCTAssertEqual(counts.related, 3)   // adjust, adopt, orphanword
        XCTAssertEqual(counts.all, 6)       // Zero entries lost!

        let posLemmas = Set(try service.listVocab(filter: .posFamily).map(\.lemma))
        let relLemmas = Set(try service.listVocab(filter: .related).map(\.lemma))
        XCTAssertEqual(posLemmas, ["adaptation", "adaptive"])
        XCTAssertEqual(relLemmas, ["adjust", "adopt", "orphanword"])

        // Re-opening the migrated DB is idempotent
        let reopened = try ReadingService(userDBPath: dbPath)
        XCTAssertEqual(try reopened.vocabCounts(), counts)
    }
}
