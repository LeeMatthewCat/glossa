import Foundation

/// Read-write personal SQLite database for articles, cached translations, vocab entries, relations, and preferences.
public final class UserDatabase: @unchecked Sendable {
    private let db: SQLiteDatabase
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(path: String) throws {
        self.db = try SQLiteDatabase(path: path, readOnly: false)
        try ensureSchema()
    }

    public func ensureSchema() throws {
        try db.execute(
            """
            CREATE TABLE IF NOT EXISTS articles (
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
                lang TEXT NOT NULL DEFAULT 'en'
            );

            CREATE TABLE IF NOT EXISTS sentence_translations (
                id TEXT PRIMARY KEY,
                article_id TEXT NOT NULL,
                focus_index INTEGER NOT NULL,
                source_text TEXT NOT NULL,
                translated_zh TEXT NOT NULL,
                provider TEXT NOT NULL,
                updated_at REAL NOT NULL,
                deleted_at REAL,
                lang TEXT NOT NULL DEFAULT 'en',
                UNIQUE(article_id, focus_index)
            );
            CREATE INDEX IF NOT EXISTS idx_sentence_translations_article
                ON sentence_translations(article_id, focus_index);

            CREATE TABLE IF NOT EXISTS vocab_entries (
                id TEXT PRIMARY KEY,
                lemma TEXT NOT NULL,
                display_form TEXT NOT NULL,
                is_proper_noun INTEGER NOT NULL DEFAULT 0,
                entry_kind TEXT NOT NULL,
                familiarity TEXT,
                proper_note TEXT NOT NULL DEFAULT '',
                extended_source_lemma TEXT,
                fsrs_stability REAL NOT NULL DEFAULT 0,
                fsrs_difficulty REAL NOT NULL DEFAULT 0,
                fsrs_due_at REAL,
                fsrs_reps INTEGER NOT NULL DEFAULT 0,
                fsrs_lapses INTEGER NOT NULL DEFAULT 0,
                fsrs_last_review_at REAL,
                last_fsrs_upgrade_at REAL,
                origin_kind TEXT NOT NULL DEFAULT 'manual',
                origin_article_id TEXT,
                origin_focus_index INTEGER,
                origin_source_lemma TEXT,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                deleted_at REAL,
                lang TEXT NOT NULL DEFAULT 'en',
                UNIQUE(lemma, is_proper_noun)
            );
            CREATE INDEX IF NOT EXISTS idx_vocab_entries_lemma ON vocab_entries(lemma);
            CREATE INDEX IF NOT EXISTS idx_vocab_entries_kind ON vocab_entries(entry_kind, familiarity);

            CREATE TABLE IF NOT EXISTS vocab_relations (
                id TEXT PRIMARY KEY,
                source_entry_id TEXT NOT NULL,
                target_entry_id TEXT NOT NULL,
                relation_type TEXT NOT NULL,
                updated_at REAL NOT NULL,
                deleted_at REAL,
                UNIQUE(source_entry_id, target_entry_id, relation_type)
            );
            CREATE INDEX IF NOT EXISTS idx_vocab_relations_source ON vocab_relations(source_entry_id);
            CREATE INDEX IF NOT EXISTS idx_vocab_relations_target ON vocab_relations(target_entry_id);

            CREATE TABLE IF NOT EXISTS preferences (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL,
                updated_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS fallback_dictionary_cache (
                id TEXT NOT NULL DEFAULT '',
                lemma TEXT PRIMARY KEY,
                display_form TEXT NOT NULL,
                primary_pos TEXT NOT NULL DEFAULT '',
                zh_brief TEXT NOT NULL DEFAULT '',
                definitions_json TEXT NOT NULL,
                examples_json TEXT NOT NULL DEFAULT '[]',
                source TEXT NOT NULL,
                format_version INTEGER NOT NULL DEFAULT 1,
                updated_at REAL NOT NULL,
                deleted_at REAL,
                lang TEXT NOT NULL DEFAULT 'en'
            );

            CREATE TABLE IF NOT EXISTS example_translations (
                id TEXT PRIMARY KEY,
                source_text TEXT NOT NULL UNIQUE,
                translated_zh TEXT NOT NULL,
                provider TEXT NOT NULL DEFAULT 'apple_offline',
                updated_at REAL NOT NULL,
                deleted_at REAL,
                lang TEXT NOT NULL DEFAULT 'en'
            );

            CREATE TABLE IF NOT EXISTS vocab_tags (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL UNIQUE COLLATE NOCASE,
                last_crammed_at REAL,
                handed_off_at REAL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                deleted_at REAL
            );
            CREATE INDEX IF NOT EXISTS idx_vocab_tags_name ON vocab_tags(name);

            CREATE TABLE IF NOT EXISTS vocab_entry_tags (
                id TEXT PRIMARY KEY,
                entry_id TEXT NOT NULL,
                tag_id TEXT NOT NULL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                deleted_at REAL,
                UNIQUE(entry_id, tag_id)
            );
            CREATE INDEX IF NOT EXISTS idx_vocab_entry_tags_entry ON vocab_entry_tags(entry_id);
            CREATE INDEX IF NOT EXISTS idx_vocab_entry_tags_tag ON vocab_entry_tags(tag_id);
            """
        )
        let fallbackCols = try db.query("PRAGMA table_info(fallback_dictionary_cache);").map { $0.text(1) }
        let articleCols = try db.query("PRAGMA table_info(articles);").map { $0.text(1) }
        if !articleCols.contains("blocks_json") {
            try db.execute("ALTER TABLE articles ADD COLUMN blocks_json TEXT;")
        }
        if !articleCols.contains("source_url") {
            try db.execute("ALTER TABLE articles ADD COLUMN source_url TEXT;")
        }
        if !fallbackCols.contains("examples_json") {
            try db.execute("ALTER TABLE fallback_dictionary_cache ADD COLUMN examples_json TEXT NOT NULL DEFAULT '[]';")
        }
        if !fallbackCols.contains("format_version") {
            try db.execute("ALTER TABLE fallback_dictionary_cache ADD COLUMN format_version INTEGER NOT NULL DEFAULT 1;")
        }

        // Phase 2 (#32): add fsrs_last_review_at column for existing user databases.
        let vocabCols = try db.query("PRAGMA table_info(vocab_entries);").map { $0.text(1) }
        if !vocabCols.contains("fsrs_last_review_at") {
            try db.execute("ALTER TABLE vocab_entries ADD COLUMN fsrs_last_review_at REAL;")
        }
        // Phase 2.5 (#42): add vocab origin tracking columns (no legacy guessing in app code).
        if !vocabCols.contains("origin_kind") {
            try db.execute("ALTER TABLE vocab_entries ADD COLUMN origin_kind TEXT NOT NULL DEFAULT 'manual';")
        }
        if !vocabCols.contains("origin_article_id") {
            try db.execute("ALTER TABLE vocab_entries ADD COLUMN origin_article_id TEXT;")
        }
        if !vocabCols.contains("origin_focus_index") {
            try db.execute("ALTER TABLE vocab_entries ADD COLUMN origin_focus_index INTEGER;")
        }
        if !vocabCols.contains("origin_source_lemma") {
            try db.execute("ALTER TABLE vocab_entries ADD COLUMN origin_source_lemma TEXT;")
        }
        // Phase 2.6 (#52): track daily FSRS upgrade timestamp for tag cram max-1-upgrade-per-day rule.
        if !vocabCols.contains("last_fsrs_upgrade_at") {
            try db.execute("ALTER TABLE vocab_entries ADD COLUMN last_fsrs_upgrade_at REAL;")
        }

        // Phase 2 (#31): painless migration of legacy `extended` rows to `pos_family` or `related`.
        try db.execute(
            """
            UPDATE vocab_entries
            SET entry_kind = CASE
                WHEN EXISTS (
                    SELECT 1 FROM vocab_relations r
                    WHERE r.deleted_at IS NULL
                      AND r.relation_type = 'pos_family'
                      AND (r.source_entry_id = vocab_entries.id OR r.target_entry_id = vocab_entries.id)
                ) THEN 'pos_family'
                ELSE 'related'
            END
            WHERE entry_kind = 'extended';
            """
        )
    }

    public func inTransaction<T>(_ body: () throws -> T) throws -> T {
        try db.inTransaction(body)
    }

    // MARK: - Articles

    public func insertArticle(_ article: Article) throws {
        let paragraphsData = try encoder.encode(article.paragraphs)
        let paragraphsJSON = String(data: paragraphsData, encoding: .utf8) ?? "[]"
        let blocksJSON = String(data: try encoder.encode(article.blocks), encoding: .utf8) ?? "[]"
        try db.execute(
            """
            INSERT INTO articles (
                id, title, raw_body, paragraphs_json, sentence_count,
                farthest_focus_index, last_focus_index, created_at, updated_at, deleted_at, lang,
                blocks_json, source_url
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, ?);
            """,
            bindings: [
                .text(article.id),
                .text(article.title),
                .text(article.rawBody),
                .text(paragraphsJSON),
                .int(article.sentenceCount),
                .int(article.farthestFocusIndex),
                .int(article.lastFocusIndex),
                .real(article.createdAt.timeIntervalSince1970),
                .real(article.updatedAt.timeIntervalSince1970),
                .text(article.lang),
                .text(blocksJSON),
                article.sourceURL.map { .text($0) } ?? .null
            ]
        )
    }

    public func fetchArticles() throws -> [Article] {
        let rows = try db.query(
            """
            SELECT id, title, raw_body, paragraphs_json, sentence_count,
                   farthest_focus_index, last_focus_index, created_at, updated_at, lang,
                   blocks_json, source_url
            FROM articles
            WHERE deleted_at IS NULL
            ORDER BY created_at DESC;
            """
        )
        return rows.map(mapArticle)
    }

    public func fetchArticle(id: String) throws -> Article? {
        let rows = try db.query(
            """
            SELECT id, title, raw_body, paragraphs_json, sentence_count,
                   farthest_focus_index, last_focus_index, created_at, updated_at, lang,
                   blocks_json, source_url
            FROM articles
            WHERE id = ? AND deleted_at IS NULL
            LIMIT 1;
            """,
            bindings: [.text(id)]
        )
        return rows.first.map(mapArticle)
    }

    public func updateArticleFocus(id: String, lastFocusIndex: Int, farthestFocusIndex: Int, updatedAt: Date) throws {
        try db.execute(
            """
            UPDATE articles
            SET last_focus_index = ?, farthest_focus_index = ?, updated_at = ?
            WHERE id = ? AND deleted_at IS NULL;
            """,
            bindings: [
                .int(lastFocusIndex),
                .int(farthestFocusIndex),
                .real(updatedAt.timeIntervalSince1970),
                .text(id)
            ]
        )
    }

    public func deleteArticle(id: String) throws {
        try db.inTransaction {
            try db.execute(
                "DELETE FROM sentence_translations WHERE article_id = ?;",
                bindings: [.text(id)]
            )
            try db.execute(
                "DELETE FROM articles WHERE id = ?;",
                bindings: [.text(id)]
            )
        }
    }

    private func mapArticle(_ row: SQLiteRow) -> Article {
        let rawJSON = row.text(3)
        let paragraphs: [[String]] = rawJSON.data(using: .utf8)
            .flatMap { try? decoder.decode([[String]].self, from: $0) } ?? []
        return Article(
            id: row.text(0),
            title: row.text(1),
            rawBody: row.text(2),
            paragraphs: paragraphs,
            sentenceCount: row.int(4),
            farthestFocusIndex: row.int(5),
            lastFocusIndex: row.int(6),
            createdAt: row.date(7),
            updatedAt: row.date(8),
            lang: row.text(9),
            blocks: row.optionalText(10).flatMap { $0.data(using: .utf8) }
                .flatMap { try? decoder.decode([ArticleBlock].self, from: $0) },
            sourceURL: row.optionalText(11)
        )
    }

    // MARK: - Sentence Translations

    public func fetchTranslation(articleId: String, focusIndex: Int) throws -> SentenceTranslation? {
        let rows = try db.query(
            """
            SELECT id, article_id, focus_index, source_text, translated_zh, provider, updated_at, lang
            FROM sentence_translations
            WHERE article_id = ? AND focus_index = ? AND deleted_at IS NULL
            LIMIT 1;
            """,
            bindings: [.text(articleId), .int(focusIndex)]
        )
        return rows.first.map(mapTranslation)
    }

    public func fetchTranslations(articleId: String) throws -> [SentenceTranslation] {
        let rows = try db.query(
            """
            SELECT id, article_id, focus_index, source_text, translated_zh, provider, updated_at, lang
            FROM sentence_translations
            WHERE article_id = ? AND deleted_at IS NULL
            ORDER BY focus_index ASC;
            """,
            bindings: [.text(articleId)]
        )
        return rows.map(mapTranslation)
    }

    public func upsertTranslation(_ translation: SentenceTranslation) throws {
        try db.execute(
            """
            INSERT INTO sentence_translations (
                id, article_id, focus_index, source_text, translated_zh, provider, updated_at, deleted_at, lang
            ) VALUES (?, ?, ?, ?, ?, ?, ?, NULL, ?)
            ON CONFLICT(article_id, focus_index) DO UPDATE SET
                source_text = excluded.source_text,
                translated_zh = excluded.translated_zh,
                provider = excluded.provider,
                updated_at = excluded.updated_at,
                deleted_at = NULL,
                lang = excluded.lang;
            """,
            bindings: [
                .text(translation.id),
                .text(translation.articleId),
                .int(translation.focusIndex),
                .text(translation.sourceText),
                .text(translation.translatedZh),
                .text(translation.provider),
                .real(translation.updatedAt.timeIntervalSince1970),
                .text(translation.lang)
            ]
        )
    }

    private func mapTranslation(_ row: SQLiteRow) -> SentenceTranslation {
        SentenceTranslation(
            id: row.text(0),
            articleId: row.text(1),
            focusIndex: row.int(2),
            sourceText: row.text(3),
            translatedZh: row.text(4),
            provider: row.text(5),
            updatedAt: row.date(6),
            lang: row.text(7)
        )
    }

    // MARK: - Vocab Entries

    public func fetchVocabEntry(lemma: String, isProperNoun: Bool) throws -> VocabEntry? {
        let rows = try db.query(
            """
            SELECT id, lemma, display_form, is_proper_noun, entry_kind, familiarity,
                   proper_note, extended_source_lemma, fsrs_stability, fsrs_difficulty,
                   fsrs_due_at, fsrs_reps, fsrs_lapses, fsrs_last_review_at,
                   origin_kind, origin_article_id, origin_focus_index, origin_source_lemma,
                   created_at, updated_at, lang, last_fsrs_upgrade_at
            FROM vocab_entries
            WHERE lemma = ? AND is_proper_noun = ? AND deleted_at IS NULL
            LIMIT 1;
            """,
            bindings: [.text(lemma.lowercased()), .bool(isProperNoun)]
        )
        return rows.first.map(mapVocabEntry)
    }

    public func fetchVocabEntry(id: String) throws -> VocabEntry? {
        let rows = try db.query(
            """
            SELECT id, lemma, display_form, is_proper_noun, entry_kind, familiarity,
                   proper_note, extended_source_lemma, fsrs_stability, fsrs_difficulty,
                   fsrs_due_at, fsrs_reps, fsrs_lapses, fsrs_last_review_at,
                   origin_kind, origin_article_id, origin_focus_index, origin_source_lemma,
                   created_at, updated_at, lang, last_fsrs_upgrade_at
            FROM vocab_entries
            WHERE id = ? AND deleted_at IS NULL
            LIMIT 1;
            """,
            bindings: [.text(id)]
        )
        return rows.first.map(mapVocabEntry)
    }

    public func fetchAllVocabEntries(includeIgnored: Bool = false) throws -> [VocabEntry] {
        let whereClause = includeIgnored
            ? "WHERE deleted_at IS NULL"
            : "WHERE deleted_at IS NULL AND entry_kind != 'ignored'"
        let rows = try db.query(
            """
            SELECT id, lemma, display_form, is_proper_noun, entry_kind, familiarity,
                   proper_note, extended_source_lemma, fsrs_stability, fsrs_difficulty,
                   fsrs_due_at, fsrs_reps, fsrs_lapses, fsrs_last_review_at,
                   origin_kind, origin_article_id, origin_focus_index, origin_source_lemma,
                   created_at, updated_at, lang, last_fsrs_upgrade_at
            FROM vocab_entries
            \(whereClause)
            ORDER BY updated_at DESC, lemma ASC;
            """
        )
        return rows.map(mapVocabEntry)
    }

    public func upsertVocabEntry(_ entry: VocabEntry) throws -> VocabEntry {
        try db.execute(
            """
            INSERT INTO vocab_entries (
                id, lemma, display_form, is_proper_noun, entry_kind, familiarity,
                proper_note, extended_source_lemma, fsrs_stability, fsrs_difficulty,
                fsrs_due_at, fsrs_reps, fsrs_lapses, fsrs_last_review_at, last_fsrs_upgrade_at,
                origin_kind, origin_article_id, origin_focus_index, origin_source_lemma,
                created_at, updated_at, deleted_at, lang
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?)
            ON CONFLICT(lemma, is_proper_noun) DO UPDATE SET
                display_form = excluded.display_form,
                entry_kind = excluded.entry_kind,
                familiarity = excluded.familiarity,
                proper_note = excluded.proper_note,
                extended_source_lemma = excluded.extended_source_lemma,
                fsrs_stability = excluded.fsrs_stability,
                fsrs_difficulty = excluded.fsrs_difficulty,
                fsrs_due_at = excluded.fsrs_due_at,
                fsrs_reps = excluded.fsrs_reps,
                fsrs_lapses = excluded.fsrs_lapses,
                fsrs_last_review_at = excluded.fsrs_last_review_at,
                last_fsrs_upgrade_at = excluded.last_fsrs_upgrade_at,
                origin_kind = excluded.origin_kind,
                origin_article_id = excluded.origin_article_id,
                origin_focus_index = excluded.origin_focus_index,
                origin_source_lemma = excluded.origin_source_lemma,
                updated_at = excluded.updated_at,
                deleted_at = NULL;
            """,
            bindings: [
                .text(entry.id),
                .text(entry.lemma.lowercased()),
                .text(entry.displayForm),
                .bool(entry.isProperNoun),
                .text(entry.entryKind.rawValue),
                .optionalText(entry.familiarity?.rawValue),
                .text(entry.properNote),
                .optionalText(entry.extendedSourceLemma),
                .real(entry.fsrsStability),
                .real(entry.fsrsDifficulty),
                .optionalDate(entry.fsrsDueAt),
                .int(entry.fsrsReps),
                .int(entry.fsrsLapses),
                .optionalDate(entry.fsrsLastReviewAt),
                .optionalDate(entry.lastFsrsUpgradeAt),
                .text(entry.originKind.rawValue),
                .optionalText(entry.originArticleId),
                entry.originFocusIndex.map { .int($0) } ?? .null,
                .optionalText(entry.originSourceLemma),
                .real(entry.createdAt.timeIntervalSince1970),
                .real(entry.updatedAt.timeIntervalSince1970),
                .text(entry.lang)
            ]
        )
        // Return the persisted row (preserving original id & created_at on conflict update).
        return try fetchVocabEntry(lemma: entry.lemma, isProperNoun: entry.isProperNoun) ?? entry
    }

    public func deleteVocabEntry(lemma: String, isProperNoun: Bool) throws {
        try db.inTransaction {
            if let existing = try fetchVocabEntry(lemma: lemma, isProperNoun: isProperNoun) {
                try db.execute(
                    "DELETE FROM vocab_entry_tags WHERE entry_id = ?;",
                    bindings: [.text(existing.id)]
                )
                try db.execute(
                    "DELETE FROM vocab_relations WHERE source_entry_id = ? OR target_entry_id = ?;",
                    bindings: [.text(existing.id), .text(existing.id)]
                )
                try db.execute(
                    "DELETE FROM vocab_entries WHERE id = ?;",
                    bindings: [.text(existing.id)]
                )
                try pruneEmptyTags()
            }
        }
    }

    private func mapVocabEntry(_ row: SQLiteRow) -> VocabEntry {
        VocabEntry(
            id: row.text(0),
            lemma: row.text(1),
            displayForm: row.text(2),
            isProperNoun: row.bool(3),
            entryKind: VocabEntryKind(rawValue: row.text(4)) ?? .active,
            familiarity: row.optionalText(5).flatMap { Familiarity(rawValue: $0) },
            properNote: row.text(6),
            extendedSourceLemma: row.optionalText(7),
            fsrsStability: row.double(8),
            fsrsDifficulty: row.double(9),
            fsrsDueAt: row.optionalDate(10),
            fsrsReps: row.int(11),
            fsrsLapses: row.int(12),
            fsrsLastReviewAt: row.optionalDate(13),
            lastFsrsUpgradeAt: row.optionalDate(21),
            originKind: VocabOriginKind(rawValue: row.text(14)) ?? .manual,
            originArticleId: row.optionalText(15),
            originFocusIndex: row.optionalInt(16),
            originSourceLemma: row.optionalText(17),
            createdAt: row.date(18),
            updatedAt: row.date(19),
            lang: row.text(20)
        )
    }

    // MARK: - Vocab Relations

    public func upsertBidirectionalRelation(
        sourceEntryId: String,
        targetEntryId: String,
        relationType: RelationType,
        now: Date = Date()
    ) throws {
        guard sourceEntryId != targetEntryId else { return }
        let ts = now.timeIntervalSince1970
        let pairs = [(sourceEntryId, targetEntryId), (targetEntryId, sourceEntryId)]
        for (src, dst) in pairs {
            try db.execute(
                """
                INSERT INTO vocab_relations (id, source_entry_id, target_entry_id, relation_type, updated_at, deleted_at)
                VALUES (?, ?, ?, ?, ?, NULL)
                ON CONFLICT(source_entry_id, target_entry_id, relation_type) DO UPDATE SET
                    updated_at = excluded.updated_at,
                    deleted_at = NULL;
                """,
                bindings: [
                    .text(UUID().uuidString),
                    .text(src),
                    .text(dst),
                    .text(relationType.rawValue),
                    .real(ts)
                ]
            )
        }
    }

    public func fetchRelatedEntries(forEntryId entryId: String) throws -> [(entry: VocabEntry, relationType: RelationType)] {
        let rows = try db.query(
            """
            SELECT e.id, e.lemma, e.display_form, e.is_proper_noun, e.entry_kind, e.familiarity,
                   e.proper_note, e.extended_source_lemma, e.fsrs_stability, e.fsrs_difficulty,
                   e.fsrs_due_at, e.fsrs_reps, e.fsrs_lapses, e.fsrs_last_review_at,
                   e.origin_kind, e.origin_article_id, e.origin_focus_index, e.origin_source_lemma,
                   e.created_at, e.updated_at, e.lang, e.last_fsrs_upgrade_at,
                   r.relation_type
            FROM vocab_relations r
            JOIN vocab_entries e ON e.id = r.target_entry_id
            WHERE r.source_entry_id = ?
              AND r.deleted_at IS NULL
              AND e.deleted_at IS NULL
              AND e.entry_kind != 'ignored'
            ORDER BY r.relation_type ASC, e.lemma ASC;
            """,
            bindings: [.text(entryId)]
        )

        return rows.compactMap { row in
            guard let type = RelationType(rawValue: row.text(22)) else { return nil }
            return (mapVocabEntry(row), type)
        }
    }

    // MARK: - Vocab Tags (#49)

    public static func normalizeTagName(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasPrefix("#") {
            trimmed = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    public func ensureTag(name: String, now: Date = Date()) throws -> String {
        let cleaned = Self.normalizeTagName(name)
        guard !cleaned.isEmpty else {
            throw ReadingCoreError.invalidInput("標籤名稱不能為空。")
        }
        let existing = try db.query(
            """
            SELECT id FROM vocab_tags
            WHERE name = ? COLLATE NOCASE
            LIMIT 1;
            """,
            bindings: [.text(cleaned)]
        )
        let ts = now.timeIntervalSince1970
        if let row = existing.first {
            let tagId = row.text(0)
            try db.execute(
                """
                UPDATE vocab_tags
                SET deleted_at = NULL, updated_at = ?
                WHERE id = ?;
                """,
                bindings: [.real(ts), .text(tagId)]
            )
            return tagId
        }
        let newId = UUID().uuidString
        try db.execute(
            """
            INSERT INTO vocab_tags (id, name, last_crammed_at, handed_off_at, created_at, updated_at, deleted_at)
            VALUES (?, ?, NULL, NULL, ?, ?, NULL);
            """,
            bindings: [.text(newId), .text(cleaned), .real(ts), .real(ts)]
        )
        return newId
    }

    @discardableResult
    public func addTag(name: String, toEntryId entryId: String, now: Date = Date()) throws -> [String] {
        try db.inTransaction {
            let tagId = try ensureTag(name: name, now: now)
            let ts = now.timeIntervalSince1970
            try db.execute(
                """
                INSERT INTO vocab_entry_tags (id, entry_id, tag_id, created_at, updated_at, deleted_at)
                VALUES (?, ?, ?, ?, ?, NULL)
                ON CONFLICT(entry_id, tag_id) DO UPDATE SET
                    updated_at = excluded.updated_at,
                    deleted_at = NULL;
                """,
                bindings: [.text(UUID().uuidString), .text(entryId), .text(tagId), .real(ts), .real(ts)]
            )
            return try fetchTags(forEntryId: entryId)
        }
    }

    @discardableResult
    public func removeTag(name: String, fromEntryId entryId: String, now: Date = Date()) throws -> [String] {
        let cleaned = Self.normalizeTagName(name)
        guard !cleaned.isEmpty else { return try fetchTags(forEntryId: entryId) }
        return try db.inTransaction {
            let rows = try db.query(
                "SELECT id FROM vocab_tags WHERE name = ? COLLATE NOCASE LIMIT 1;",
                bindings: [.text(cleaned)]
            )
            if let tagId = rows.first?.text(0) {
                try db.execute(
                    "DELETE FROM vocab_entry_tags WHERE entry_id = ? AND tag_id = ?;",
                    bindings: [.text(entryId), .text(tagId)]
                )
                try pruneEmptyTags()
            }
            return try fetchTags(forEntryId: entryId)
        }
    }

    public func removeAllTags(forEntryId entryId: String) throws {
        try db.inTransaction {
            try db.execute(
                "DELETE FROM vocab_entry_tags WHERE entry_id = ?;",
                bindings: [.text(entryId)]
            )
            try pruneEmptyTags()
        }
    }

    public func fetchTags(forEntryId entryId: String) throws -> [String] {
        let rows = try db.query(
            """
            SELECT t.name
            FROM vocab_entry_tags et
            JOIN vocab_tags t ON t.id = et.tag_id
            WHERE et.entry_id = ?
              AND et.deleted_at IS NULL
              AND t.deleted_at IS NULL
            ORDER BY et.created_at ASC, t.name COLLATE NOCASE ASC;
            """,
            bindings: [.text(entryId)]
        )
        return rows.map { $0.text(0) }
    }

    public func fetchAllEntryTagMap() throws -> [String: [String]] {
        let rows = try db.query(
            """
            SELECT et.entry_id, t.name
            FROM vocab_entry_tags et
            JOIN vocab_tags t ON t.id = et.tag_id
            WHERE et.deleted_at IS NULL
              AND t.deleted_at IS NULL
            ORDER BY et.created_at ASC, t.name COLLATE NOCASE ASC;
            """
        )
        var map: [String: [String]] = [:]
        for row in rows {
            map[row.text(0), default: []].append(row.text(1))
        }
        return map
    }

    public func fetchTagsWithCounts() throws -> [VocabTagSummary] {
        let rows = try db.query(
            """
            SELECT t.id, t.name, t.last_crammed_at, t.handed_off_at, t.created_at, t.updated_at,
                   COUNT(e.id) AS entry_count,
                   SUM(CASE WHEN e.entry_kind = 'cram_staged' THEN 1 ELSE 0 END) AS cram_count
            FROM vocab_tags t
            JOIN vocab_entry_tags et ON et.tag_id = t.id AND et.deleted_at IS NULL
            JOIN vocab_entries e ON e.id = et.entry_id AND e.deleted_at IS NULL AND e.entry_kind != 'ignored'
            WHERE t.deleted_at IS NULL
            GROUP BY t.id
            HAVING COUNT(e.id) > 0
            ORDER BY t.updated_at DESC, t.name COLLATE NOCASE ASC;
            """
        )
        return rows.map { row in
            VocabTagSummary(
                id: row.text(0),
                name: row.text(1),
                entryCount: row.int(6),
                cramCount: row.int(7),
                lastCrammedAt: row.optionalDate(2),
                handedOffAt: row.optionalDate(3),
                createdAt: row.date(4),
                updatedAt: row.date(5)
            )
        }
    }

    public func renameTag(from oldName: String, to newName: String, now: Date = Date()) throws {
        let cleanedOld = Self.normalizeTagName(oldName)
        let cleanedNew = Self.normalizeTagName(newName)
        guard !cleanedOld.isEmpty, !cleanedNew.isEmpty else {
            throw ReadingCoreError.invalidInput("標籤名稱不能為空。")
        }
        let ts = now.timeIntervalSince1970
        try db.inTransaction {
            let oldRows = try db.query(
                "SELECT id, last_crammed_at, handed_off_at FROM vocab_tags WHERE name = ? COLLATE NOCASE AND deleted_at IS NULL LIMIT 1;",
                bindings: [.text(cleanedOld)]
            )
            guard let oldRow = oldRows.first else { return }
            let oldId = oldRow.text(0)

            let collisionRows = try db.query(
                "SELECT id FROM vocab_tags WHERE name = ? COLLATE NOCASE AND deleted_at IS NULL AND id != ? LIMIT 1;",
                bindings: [.text(cleanedNew), .text(oldId)]
            )
            if let targetId = collisionRows.first?.text(0) {
                // Merge links from oldId into existing targetId atomically
                let linkedEntries = try db.query(
                    "SELECT entry_id FROM vocab_entry_tags WHERE tag_id = ? AND deleted_at IS NULL;",
                    bindings: [.text(oldId)]
                )
                for entryRow in linkedEntries {
                    try db.execute(
                        """
                        INSERT INTO vocab_entry_tags (id, entry_id, tag_id, created_at, updated_at, deleted_at)
                        VALUES (?, ?, ?, ?, ?, NULL)
                        ON CONFLICT(entry_id, tag_id) DO UPDATE SET
                            updated_at = excluded.updated_at,
                            deleted_at = NULL;
                        """,
                        bindings: [.text(UUID().uuidString), .text(entryRow.text(0)), .text(targetId), .real(ts), .real(ts)]
                    )
                }
                try db.execute("DELETE FROM vocab_entry_tags WHERE tag_id = ?;", bindings: [.text(oldId)])
                try db.execute("DELETE FROM vocab_tags WHERE id = ?;", bindings: [.text(oldId)])
                try db.execute(
                    "UPDATE vocab_tags SET name = ?, updated_at = ? WHERE id = ?;",
                    bindings: [.text(cleanedNew), .real(ts), .text(targetId)]
                )
            } else {
                try db.execute(
                    "UPDATE vocab_tags SET name = ?, updated_at = ? WHERE id = ?;",
                    bindings: [.text(cleanedNew), .real(ts), .text(oldId)]
                )
            }
            try pruneEmptyTags()
        }
    }

    public func deleteTag(named name: String) throws {
        let cleaned = Self.normalizeTagName(name)
        guard !cleaned.isEmpty else { return }
        try db.inTransaction {
            let rows = try db.query(
                "SELECT id FROM vocab_tags WHERE name = ? COLLATE NOCASE LIMIT 1;",
                bindings: [.text(cleaned)]
            )
            guard let tagId = rows.first?.text(0) else { return }
            try db.execute("DELETE FROM vocab_entry_tags WHERE tag_id = ?;", bindings: [.text(tagId)])
            try db.execute("DELETE FROM vocab_tags WHERE id = ?;", bindings: [.text(tagId)])
        }
    }

    public func fetchVocabEntries(forTagName name: String) throws -> [VocabEntry] {
        let cleaned = Self.normalizeTagName(name)
        guard !cleaned.isEmpty else { return [] }
        let rows = try db.query(
            """
            SELECT e.id, e.lemma, e.display_form, e.is_proper_noun, e.entry_kind, e.familiarity,
                   e.proper_note, e.extended_source_lemma, e.fsrs_stability, e.fsrs_difficulty,
                   e.fsrs_due_at, e.fsrs_reps, e.fsrs_lapses, e.fsrs_last_review_at,
                   e.origin_kind, e.origin_article_id, e.origin_focus_index, e.origin_source_lemma,
                   e.created_at, e.updated_at, e.lang, e.last_fsrs_upgrade_at
            FROM vocab_tags t
            JOIN vocab_entry_tags et ON et.tag_id = t.id AND et.deleted_at IS NULL
            JOIN vocab_entries e ON e.id = et.entry_id AND e.deleted_at IS NULL AND e.entry_kind != 'ignored'
            WHERE t.name = ? COLLATE NOCASE AND t.deleted_at IS NULL
            ORDER BY CASE WHEN e.entry_kind = 'cram_staged' THEN 0 ELSE 1 END,
                     et.created_at ASC,
                     e.lemma ASC;
            """,
            bindings: [.text(cleaned)]
        )
        return rows.map(mapVocabEntry)
    }

    public func touchTagLastCrammed(name: String, now: Date = Date()) throws {
        let cleaned = Self.normalizeTagName(name)
        guard !cleaned.isEmpty else { return }
        let ts = now.timeIntervalSince1970
        try db.execute(
            """
            UPDATE vocab_tags
            SET last_crammed_at = ?, updated_at = ?
            WHERE name = ? COLLATE NOCASE AND deleted_at IS NULL;
            """,
            bindings: [.real(ts), .real(ts), .text(cleaned)]
        )
    }

    public func markTagHandedOff(name: String, now: Date = Date()) throws {
        let cleaned = Self.normalizeTagName(name)
        guard !cleaned.isEmpty else { return }
        let ts = now.timeIntervalSince1970
        try db.execute(
            """
            UPDATE vocab_tags
            SET handed_off_at = ?, updated_at = ?
            WHERE name = ? COLLATE NOCASE AND deleted_at IS NULL;
            """,
            bindings: [.real(ts), .real(ts), .text(cleaned)]
        )
    }

    public func fetchTagHandoffMetaMap() throws -> [String: TagHandoffMeta] {
        let rows = try db.query(
            """
            SELECT name, last_crammed_at, handed_off_at, created_at
            FROM vocab_tags
            WHERE deleted_at IS NULL;
            """
        )
        var map: [String: TagHandoffMeta] = [:]
        for row in rows {
            map[row.text(0).lowercased()] = TagHandoffMeta(
                lastCrammedAt: row.optionalDate(1),
                handedOffAt: row.optionalDate(2),
                createdAt: row.date(3)
            )
        }
        return map
    }

    public func resetTagCramActivity(name: String, now: Date = Date()) throws {
        let cleaned = Self.normalizeTagName(name)
        guard !cleaned.isEmpty else { return }
        let ts = now.timeIntervalSince1970
        try db.execute(
            """
            UPDATE vocab_tags
            SET last_crammed_at = ?, handed_off_at = NULL, updated_at = ?
            WHERE name = ? COLLATE NOCASE AND deleted_at IS NULL;
            """,
            bindings: [.real(ts), .real(ts), .text(cleaned)]
        )
    }

    public func pruneEmptyTags() throws {
        try db.execute(
            """
            DELETE FROM vocab_tags
            WHERE id NOT IN (
                SELECT DISTINCT et.tag_id
                FROM vocab_entry_tags et
                JOIN vocab_entries e ON e.id = et.entry_id
                WHERE et.deleted_at IS NULL
                  AND e.deleted_at IS NULL
                  AND e.entry_kind != 'ignored'
            );
            """
        )
    }

    // MARK: - Fallback Dictionary Cache (#13)

    public func fetchFallbackEntry(lemma: String) throws -> FallbackDictionaryRecord? {
        let key = lemma.lowercased()
        let rows = try db.query(
            """
            SELECT lemma, display_form, primary_pos, zh_brief, definitions_json, examples_json, source, updated_at, format_version
            FROM fallback_dictionary_cache
            WHERE lemma = ? AND deleted_at IS NULL
            LIMIT 1;
            """,
            bindings: [.text(key)]
        )
        guard let row = rows.first else { return nil }
        let defsData = row.text(4).data(using: .utf8) ?? Data()
        let definitions = (try? decoder.decode([DictionaryDefinition].self, from: defsData)) ?? []
        let examplesData = row.text(5).data(using: .utf8) ?? Data()
        let examples = (try? decoder.decode([DictionaryExample].self, from: examplesData)) ?? []
        let source = DictionarySource(rawValue: row.text(6)) ?? .appleOfflineTranslation
        return FallbackDictionaryRecord(
            lemma: row.text(0),
            displayForm: row.text(1),
            primaryPos: row.text(2),
            zhBrief: row.text(3),
            definitions: definitions,
            examples: examples,
            source: source,
            formatVersion: row.int(8),
            updatedAt: Date(timeIntervalSince1970: row.double(7))
        )
    }

    @discardableResult
    public func upsertFallbackEntry(_ record: FallbackDictionaryRecord) throws -> FallbackDictionaryRecord {
        let defsData = try encoder.encode(record.definitions)
        let defsJSON = String(data: defsData, encoding: .utf8) ?? "[]"
        let examplesData = try encoder.encode(record.examples)
        let examplesJSON = String(data: examplesData, encoding: .utf8) ?? "[]"
        try db.execute(
            """
            INSERT INTO fallback_dictionary_cache (
                id, lemma, display_form, primary_pos, zh_brief, definitions_json, examples_json, source, format_version, updated_at, deleted_at, lang
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, 'en')
            ON CONFLICT(lemma) DO UPDATE SET
                display_form = excluded.display_form,
                primary_pos = excluded.primary_pos,
                zh_brief = excluded.zh_brief,
                definitions_json = excluded.definitions_json,
                examples_json = excluded.examples_json,
                source = excluded.source,
                format_version = excluded.format_version,
                updated_at = excluded.updated_at,
                deleted_at = NULL;
            """,
            bindings: [
                .text(UUID().uuidString),
                .text(record.lemma.lowercased()),
                .text(record.displayForm),
                .text(record.primaryPos),
                .text(record.zhBrief),
                .text(defsJSON),
                .text(examplesJSON),
                .text(record.source.rawValue),
                .int(record.formatVersion),
                .real(record.updatedAt.timeIntervalSince1970)
            ]
        )
        return record
    }

    // MARK: - Example Sentence Translations (#29)

    public func fetchExampleTranslations(for sentences: [String]) throws -> [String: String] {
        let normalized = Array(Set(sentences.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }))
        guard !normalized.isEmpty else { return [:] }
        var result: [String: String] = [:]
        for sentence in normalized {
            let rows = try db.query(
                """
                SELECT translated_zh
                FROM example_translations
                WHERE source_text = ? AND deleted_at IS NULL
                LIMIT 1;
                """,
                bindings: [.text(sentence)]
            )
            if let zh = rows.first?.text(0), !zh.isEmpty {
                result[sentence] = zh
            }
        }
        return result
    }

    public func upsertExampleTranslation(
        sourceText: String,
        translatedZh: String,
        provider: String = "apple_offline",
        now: Date = Date()
    ) throws {
        let key = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let zh = translatedZh.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !zh.isEmpty else { return }
        try db.execute(
            """
            INSERT INTO example_translations (id, source_text, translated_zh, provider, updated_at, deleted_at, lang)
            VALUES (?, ?, ?, ?, ?, NULL, 'en')
            ON CONFLICT(source_text) DO UPDATE SET
                translated_zh = excluded.translated_zh,
                provider = excluded.provider,
                updated_at = excluded.updated_at,
                deleted_at = NULL;
            """,
            bindings: [
                .text(UUID().uuidString),
                .text(key),
                .text(zh),
                .text(provider),
                .real(now.timeIntervalSince1970)
            ]
        )
    }

    // MARK: - Preferences

    public func fetchPreferences() throws -> AppPreferences {
        let rows = try db.query("SELECT key, value FROM preferences;")
        var map: [String: String] = [:]
        for row in rows {
            map[row.text(0)] = row.text(1)
        }
        let parsedRetention = map["desiredRetention"].flatMap(Double.init)
        let desiredRetention: Double = {
            guard let r = parsedRetention, r >= 0.70 && r <= 0.97 else {
                return FSRSEngine.defaultDesiredRetention
            }
            return r
        }()
        return AppPreferences(
            theme: map["theme"].flatMap(AppTheme.init(rawValue:)) ?? .paper,
            fontSize: map["readerFontSize"].flatMap(ReaderFontSize.init(rawValue:)) ?? .standard,
            showExtendedHighlights: map["showExtendedHighlights"].map { $0 != "false" } ?? true,
            speechRate: map["speechRate"].flatMap(SpeechRate.init(rawValue:)) ?? .standard,
            showEnglishDefinitions: map["showEnglishDefinitions"].map { $0 == "true" } ?? false,
            desiredRetention: desiredRetention
        )
    }

    public func savePreferences(_ prefs: AppPreferences, now: Date = Date()) throws {
        let ts = now.timeIntervalSince1970
        let clampedRetention = min(0.97, max(0.70, prefs.desiredRetention))
        let pairs: [(String, String)] = [
            ("theme", prefs.theme.rawValue),
            ("readerFontSize", prefs.fontSize.rawValue),
            ("showExtendedHighlights", prefs.showExtendedHighlights ? "true" : "false"),
            ("speechRate", prefs.speechRate.rawValue),
            ("showEnglishDefinitions", prefs.showEnglishDefinitions ? "true" : "false"),
            ("desiredRetention", String(format: "%.2f", clampedRetention))
        ]
        try db.inTransaction {
            for (key, value) in pairs {
                try db.execute(
                    """
                    INSERT INTO preferences (key, value, updated_at)
                    VALUES (?, ?, ?)
                    ON CONFLICT(key) DO UPDATE SET
                        value = excluded.value,
                        updated_at = excluded.updated_at;
                    """,
                    bindings: [.text(key), .text(value), .real(ts)]
                )
            }
        }
    }

    // MARK: - Backup & Restore

    public func exportBackup(to destinationURL: URL) throws {
        try db.backup(to: destinationURL)
    }

    public func importBackup(from sourceURL: URL) throws {
        try db.restore(from: sourceURL, requiredTables: ["articles", "vocab_entries"])
        try ensureSchema()
    }
}
