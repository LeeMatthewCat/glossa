import Foundation
import XCTest
@testable import ReadingCore

/// #86 Schema v5 遷移、備份欄位驗證與片語切分保留 `cache_version` 測試。
final class CacheVersionSchemaV5EdgeCaseTests: XCTestCase {
    func testMigrateSchemaV4ToV5SetsLegacyCacheVersion32OnAllThreeCacheTables() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("schema-v4-migrate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbURL = dir.appendingPathComponent("legacy-v4.sqlite")
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        // 手工建立一個 Schema v4（尚無 cache_version 欄位）的舊資料庫並寫入三張 AI 快取表資料
        do {
            let raw = try SQLiteDatabase(path: dbURL.path, readOnly: false)
            try raw.execute(
                """
                CREATE TABLE articles (
                    id TEXT PRIMARY KEY,
                    title TEXT NOT NULL,
                    raw_body TEXT NOT NULL,
                    paragraphs_json TEXT NOT NULL,
                    sentence_count INTEGER NOT NULL,
                    farthest_focus_index INTEGER NOT NULL DEFAULT 0,
                    last_focus_index INTEGER NOT NULL DEFAULT 0,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL,
                    deleted_at REAL,
                    lang TEXT NOT NULL DEFAULT 'en',
                    blocks_json TEXT,
                    source_url TEXT
                );
                CREATE TABLE article_proper_noun_detections (
                    id TEXT PRIMARY KEY,
                    article_id TEXT NOT NULL UNIQUE,
                    decision_model TEXT NOT NULL,
                    detected_json TEXT NOT NULL,
                    updated_at REAL NOT NULL,
                    deleted_at REAL,
                    lang TEXT NOT NULL DEFAULT 'en'
                );
                CREATE TABLE article_phrase_cache (
                    id TEXT PRIMARY KEY,
                    article_id TEXT NOT NULL,
                    chunk_start_index INTEGER NOT NULL,
                    chunk_end_index INTEGER NOT NULL,
                    phrases_json TEXT NOT NULL,
                    provider TEXT NOT NULL DEFAULT '',
                    model_id TEXT NOT NULL DEFAULT '',
                    updated_at REAL NOT NULL,
                    deleted_at REAL,
                    lang TEXT NOT NULL DEFAULT 'en',
                    UNIQUE(article_id, chunk_start_index, chunk_end_index)
                );
                CREATE TABLE article_coreference_cache (
                    id TEXT PRIMARY KEY,
                    article_id TEXT NOT NULL,
                    focus_index INTEGER NOT NULL,
                    token_index INTEGER NOT NULL,
                    pronoun_word TEXT NOT NULL,
                    target_kind TEXT NOT NULL,
                    target_focus_index INTEGER NOT NULL,
                    target_word_positions_json TEXT NOT NULL,
                    target_text TEXT NOT NULL,
                    summary_zh TEXT NOT NULL,
                    provider TEXT NOT NULL DEFAULT '',
                    model_id TEXT NOT NULL DEFAULT '',
                    updated_at REAL NOT NULL,
                    deleted_at REAL,
                    lang TEXT NOT NULL DEFAULT 'en',
                    UNIQUE(article_id, focus_index, token_index)
                );
                PRAGMA user_version = 4;
                """
            )
            try raw.execute(
                """
                INSERT INTO article_proper_noun_detections (id, article_id, decision_model, detected_json, updated_at, deleted_at, lang)
                VALUES ('pn-1', 'art-1', 'gemini-decision-1', '[{"term":"Transformer","lemma":"transformer","unitIndices":[1]}]', ?, NULL, 'en');
                """,
                bindings: [.real(now.timeIntervalSince1970)]
            )
            try raw.execute(
                """
                INSERT INTO article_phrase_cache (id, article_id, chunk_start_index, chunk_end_index, phrases_json, provider, model_id, updated_at, deleted_at, lang)
                VALUES ('ph-1', 'art-1', 0, 5, '[]', 'google', 'gemma-4-31b-it', ?, NULL, 'en');
                """,
                bindings: [.real(now.timeIntervalSince1970)]
            )
            try raw.execute(
                """
                INSERT INTO article_coreference_cache (
                    id, article_id, focus_index, token_index, pronoun_word, target_kind,
                    target_focus_index, target_word_positions_json, target_text, summary_zh,
                    provider, model_id, updated_at, deleted_at, lang
                ) VALUES (
                    'co-1', 'art-1', 2, 0, 'it', 'span',
                    1, '[1,2]', 'the service', '指前文的服務',
                    'google', 'gemma-4-31b-it', ?, NULL, 'en'
                );
                """,
                bindings: [.real(now.timeIntervalSince1970)]
            )
        }

        // 以 UserDatabase 開啟即自動遷移至最新 Schema（>= v5）
        let migratedDB = try UserDatabase(path: dbURL.path)
        let inspector = try SQLiteDatabase(path: dbURL.path, readOnly: true)
        XCTAssertGreaterThanOrEqual(try inspector.query("PRAGMA user_version;").first?.int(0) ?? 0, 5)

        let properCache = try XCTUnwrap(try migratedDB.fetchProperNounDetectionCache(articleId: "art-1"))
        XCTAssertEqual(properCache.cacheVersion, "3-2")
        XCTAssertEqual(properCache.detected.map(\.term), ["Transformer"])

        let phraseChunk = try XCTUnwrap(try migratedDB.fetchPhraseScanChunk(articleId: "art-1", coveringFocusIndex: 2))
        XCTAssertEqual(phraseChunk.cacheVersion, "3-2")

        let coref = try XCTUnwrap(try migratedDB.fetchCoreferenceResolution(articleId: "art-1", focusIndex: 2, tokenIndex: 0))
        XCTAssertEqual(coref.cacheVersion, "3-2")
    }

    func testBackupExportAndRestorePreservesCacheVersionsAndValidatesSchemaV5Columns() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("schema-v5-backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let srcURL = dir.appendingPathComponent("src.sqlite")
        let backupURL = dir.appendingPathComponent("backup.sqlite")
        let dstURL = dir.appendingPathComponent("dst.sqlite")

        let srcDB = try UserDatabase(path: srcURL.path)
        let srcService = ReadingService(userDB: srcDB)
        let article = try srcService.importArticle(
            title: "Backup Cache Version Test",
            rawBody: "Transformer models run on Kubernetes. It scales reliably."
        )
        _ = try srcDB.upsertProperNounDetectionCache(ArticleProperNounDetectionCache(
            articleId: article.id,
            decisionModel: "gemini-decision-1",
            detected: [DetectedProperNoun(term: "Kubernetes", unitIndices: [1])],
            cacheVersion: AICacheVersion.properNounTarget
        ))
        _ = try srcDB.upsertPhraseScanChunk(ArticlePhraseScanChunk(
            articleId: article.id,
            chunkStartIndex: 0,
            chunkEndIndex: 2,
            phrases: [],
            provider: "google",
            modelId: "gemma-4-31b-it",
            cacheVersion: AICacheVersion.phraseTarget
        ))
        _ = try srcDB.upsertCoreferenceResolution(CoreferenceResolution(
            articleId: article.id,
            focusIndex: 2,
            tokenIndex: 0,
            pronounWord: "It",
            kind: .span,
            targetFocusIndex: 1,
            targetWordPositions: [4],
            targetText: "Kubernetes",
            summaryZh: "指 Kubernetes",
            provider: "google",
            modelId: "gemma-4-31b-it",
            cacheVersion: AICacheVersion.coreferenceTarget
        ))

        try srcDB.exportBackup(to: backupURL)

        let dstDB = try UserDatabase(path: dstURL.path)
        try dstDB.importBackup(from: backupURL)

        XCTAssertEqual(try dstDB.fetchProperNounDetectionCache(articleId: article.id)?.cacheVersion, "3-3")
        XCTAssertEqual(try dstDB.fetchPhraseScanChunk(articleId: article.id, coveringFocusIndex: 1)?.cacheVersion, AICacheVersion.phraseTarget)
        XCTAssertEqual(try dstDB.fetchCoreferenceResolution(articleId: article.id, focusIndex: 2, tokenIndex: 0)?.cacheVersion, "3-2")

        // 驗證缺乏 article_proper_noun_detections.cache_version 的損壞 v5 備份會被拒絕
        let brokenURL = dir.appendingPathComponent("broken-v5.sqlite")
        try FileManager.default.copyItem(at: backupURL, to: brokenURL)
        do {
            let raw = try SQLiteDatabase(path: brokenURL.path, readOnly: false)
            try raw.execute("DROP TABLE article_proper_noun_detections;")
            try raw.execute(
                """
                CREATE TABLE article_proper_noun_detections (
                    id TEXT PRIMARY KEY,
                    article_id TEXT NOT NULL UNIQUE,
                    decision_model TEXT NOT NULL,
                    detected_json TEXT NOT NULL,
                    updated_at REAL NOT NULL,
                    deleted_at REAL,
                    lang TEXT NOT NULL DEFAULT 'en'
                );
                PRAGMA user_version = \(UserDatabase.currentSchemaVersion);
                """
            )
        }
        XCTAssertThrowsError(try dstDB.importBackup(from: brokenURL)) { error in
            guard case ReadingCoreError.invalidBackupFile = error else {
                XCTFail("預期 invalidBackupFile，實際為 \(error)")
                return
            }
        }
    }

    func testOverlappingPhraseChunkSplitPreservesRemainderCacheVersion() throws {
        let db = try UserDatabase(path: ":memory:")
        let p1 = DetectedPhrase(focusIndex: 1, lemma: "in light of", wordPositions: [0, 1, 2])
        let p5 = DetectedPhrase(focusIndex: 5, lemma: "come up with", wordPositions: [1, 2, 3])
        let p9 = DetectedPhrase(focusIndex: 9, lemma: "take ... for granted", wordPositions: [2, 5, 6])

        _ = try db.upsertPhraseScanChunk(ArticlePhraseScanChunk(
            articleId: "art-split",
            chunkStartIndex: 0,
            chunkEndIndex: 10,
            phrases: [p1, p5, p9],
            provider: "google",
            modelId: "model-old",
            cacheVersion: "3-2"
        ))

        let updatedMid = DetectedPhrase(focusIndex: 5, lemma: "carry out", wordPositions: [0, 1])
        _ = try db.upsertPhraseScanChunk(ArticlePhraseScanChunk(
            articleId: "art-split",
            chunkStartIndex: 4,
            chunkEndIndex: 6,
            phrases: [updatedMid],
            provider: "google",
            modelId: "model-new",
            cacheVersion: "3-4"
        ))

        let chunks = try db.fetchPhraseScanChunks(articleId: "art-split")
        XCTAssertEqual(chunks.count, 3)

        XCTAssertEqual(chunks[0].chunkStartIndex, 0)
        XCTAssertEqual(chunks[0].chunkEndIndex, 3)
        XCTAssertEqual(chunks[0].cacheVersion, "3-2")
        XCTAssertEqual(chunks[0].phrases.map(\.lemma), ["in light of"])

        XCTAssertEqual(chunks[1].chunkStartIndex, 4)
        XCTAssertEqual(chunks[1].chunkEndIndex, 6)
        XCTAssertEqual(chunks[1].cacheVersion, "3-4")
        XCTAssertEqual(chunks[1].phrases.map(\.lemma), ["carry out"])

        XCTAssertEqual(chunks[2].chunkStartIndex, 7)
        XCTAssertEqual(chunks[2].chunkEndIndex, 10)
        XCTAssertEqual(chunks[2].cacheVersion, "3-2")
        XCTAssertEqual(chunks[2].phrases.map(\.lemma), ["take ... for granted"])
    }

    func testCacheVersionComparisonCoversPhaseSemverSchemeSwitchAndMalformedValues() {
        // Phase 格式 ("X-Y")
        XCTAssertTrue(AICacheVersion.isUpToDate("3-2", target: "3-2"))
        XCTAssertTrue(AICacheVersion.isUpToDate("3-3", target: "3-3"))
        XCTAssertTrue(AICacheVersion.isUpToDate("3-4", target: "3-3"))
        XCTAssertFalse(AICacheVersion.isUpToDate("3-2", target: "3-3"))
        XCTAssertFalse(AICacheVersion.isUpToDate("3-2", target: "7-4"))
        XCTAssertTrue(AICacheVersion.isUpToDate("7-4", target: "7-4"))
        XCTAssertFalse(AICacheVersion.isUpToDate("3-1", target: "3-2"))

        // 語意化版本 ("X.Y.Z") 與由 Phase 切換至語意化版本
        XCTAssertTrue(AICacheVersion.isUpToDate("1.0.8", target: "1.0.8"))
        XCTAssertTrue(AICacheVersion.isUpToDate("1.0.9", target: "1.0.8"))
        XCTAssertFalse(AICacheVersion.isUpToDate("1.0.7", target: "1.0.8"))
        XCTAssertFalse(AICacheVersion.isUpToDate("3-3", target: "1.0.8"))

        // 空字串與異常格式視為需重掃
        XCTAssertFalse(AICacheVersion.isUpToDate("", target: "3-3"))
        XCTAssertFalse(AICacheVersion.isUpToDate("invalid", target: "3-3"))
    }
}
