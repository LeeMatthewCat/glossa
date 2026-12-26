import Foundation

/// Read-write personal SQLite database for articles, cached translations, vocab entries, relations, and preferences.
public final class UserDatabase: @unchecked Sendable {
    private let db: SQLiteDatabase
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let versionLock = NSLock()
    private var _articlesVersion: UInt64 = 1
    private var _preferencesVersion: UInt64 = 1
    private var _vocabVersion: UInt64 = 1
    private var _cachedVocabEntries: (version: UInt64, includeIgnored: Bool, rows: [VocabEntry])?
    private var _cachedEntryTagMap: (version: UInt64, map: [String: [String]])?
    private var _cachedRelationMap: (version: UInt64, map: [String: Set<String>])?
    private var _cachedMultiWordLemmas: (version: UInt64, set: Set<String>)?
    private var _cachedSavedPhraseLemmas: (version: UInt64, set: Set<String>)?
    private var _cachedFallbackMap: (version: UInt64, map: [String: FallbackDictionaryRecord])?
    private var _fallbackVersion: UInt64 = 1

    var articlesVersion: UInt64 { versionLock.withLock { _articlesVersion } }
    var preferencesVersion: UInt64 { versionLock.withLock { _preferencesVersion } }

    private func bumpArticlesVersion() { versionLock.withLock { _articlesVersion &+= 1 } }
    private func bumpPreferencesVersion() { versionLock.withLock { _preferencesVersion &+= 1 } }
    private func bumpFallbackVersion() {
        versionLock.withLock {
            _fallbackVersion &+= 1
            _cachedFallbackMap = nil
        }
    }
    private func bumpVocabVersion() {
        versionLock.withLock {
            _vocabVersion &+= 1
            _fallbackVersion &+= 1
            _cachedVocabEntries = nil
            _cachedEntryTagMap = nil
            _cachedRelationMap = nil
            _cachedMultiWordLemmas = nil
            _cachedSavedPhraseLemmas = nil
            _cachedFallbackMap = nil
        }
    }

    /// Schema version history (never downgrade; existing users may already be on v9):
    /// - v1–v5: core articles, vocab/tags/relations, AI caches (`cache_version` in v5).
    /// - v7 (v6 skipped during Phase 6-2): `root_browse_progress`, `daily_quiz_review_log`, `root_quiz_sessions`.
    /// - v8 (skipped in release): Phase 6-3 (`8002bc7`) added `morpheme_fsrs_states`, `morpheme_recent_visits`,
    ///   and `morpheme_quiz_sessions` without bumping `currentSchemaVersion` from 7.
    /// - v9: Phase 7-2 (`730f55a`) added `formal_quiz_sessions` and jumped directly from 7 -> 9;
    ///   `ensureSchema()` uses idempotent `CREATE TABLE IF NOT EXISTS` so both v7 and v8 databases upgrade cleanly.
    /// - v10: Phase 7-4 (#175) added 3-state contextual sense matching (`match_kind`, `matched_def_index`)
    ///   and single-word fallback phrase hint columns (`fallback_phrase_display`, `fallback_phrase_lemma`)
    ///   to `contextual_word_senses`.
    public static let currentSchemaVersion = 10

    private static let articleSelectColumns = """
        id, title, raw_body, paragraphs_json, sentence_count,
        farthest_focus_index, last_focus_index, created_at, updated_at, lang,
        blocks_json, source_url
        """

    private static let translationSelectColumns = """
        id, article_id, focus_index, source_text, translated_zh, provider, updated_at, lang, model_id
        """

    private static let vocabSelectColumns = """
        id, lemma, display_form, is_proper_noun, entry_kind, familiarity,
        proper_note, extended_source_lemma, fsrs_stability, fsrs_difficulty,
        fsrs_due_at, fsrs_reps, fsrs_lapses, fsrs_last_review_at,
        origin_kind, origin_article_id, origin_focus_index, origin_source_lemma,
        created_at, updated_at, lang, last_fsrs_upgrade_at, entry_form
        """

    private static let vocabSelectColumnsAliased = """
        e.id, e.lemma, e.display_form, e.is_proper_noun, e.entry_kind, e.familiarity,
        e.proper_note, e.extended_source_lemma, e.fsrs_stability, e.fsrs_difficulty,
        e.fsrs_due_at, e.fsrs_reps, e.fsrs_lapses, e.fsrs_last_review_at,
        e.origin_kind, e.origin_article_id, e.origin_focus_index, e.origin_source_lemma,
        e.created_at, e.updated_at, e.lang, e.last_fsrs_upgrade_at, e.entry_form
        """

    public init(path: String) throws {
        self.db = try SQLiteDatabase(path: path, readOnly: false)
        try ensureSchema()
    }

    public func ensureSchema() throws {
        let version = try db.query("PRAGMA user_version;").first?.int(0) ?? 0
        // Fast path for up-to-date v9+ databases; any v7 or v8 database runs the idempotent DDL below
        // to create missing Phase 6-3 morpheme tables and/or Phase 7-2 `formal_quiz_sessions`.
        if version >= Self.currentSchemaVersion {
            return
        }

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
                lang TEXT NOT NULL DEFAULT 'en',
                blocks_json TEXT,
                source_url TEXT
            );
            CREATE INDEX IF NOT EXISTS idx_articles_active_created
                ON articles(created_at DESC) WHERE deleted_at IS NULL;

            CREATE TABLE IF NOT EXISTS sentence_translations (
                id TEXT PRIMARY KEY,
                article_id TEXT NOT NULL,
                focus_index INTEGER NOT NULL,
                source_text TEXT NOT NULL,
                translated_zh TEXT NOT NULL,
                provider TEXT NOT NULL,
                model_id TEXT NOT NULL DEFAULT '',
                updated_at REAL NOT NULL,
                deleted_at REAL,
                lang TEXT NOT NULL DEFAULT 'en',
                UNIQUE(article_id, focus_index)
            );
            CREATE INDEX IF NOT EXISTS idx_sentence_translations_article
                ON sentence_translations(article_id, focus_index);

            CREATE TABLE IF NOT EXISTS contextual_word_senses (
                id TEXT PRIMARY KEY,
                article_id TEXT NOT NULL,
                focus_index INTEGER NOT NULL,
                lemma TEXT NOT NULL,
                pos TEXT NOT NULL,
                sense_zh TEXT NOT NULL,
                provider TEXT NOT NULL,
                model_id TEXT NOT NULL,
                updated_at REAL NOT NULL,
                deleted_at REAL,
                lang TEXT NOT NULL DEFAULT 'en',
                match_kind TEXT NOT NULL DEFAULT 'new_sense',
                matched_def_index INTEGER,
                fallback_phrase_display TEXT,
                fallback_phrase_lemma TEXT,
                UNIQUE(article_id, focus_index, lemma)
            );
            CREATE INDEX IF NOT EXISTS idx_contextual_word_senses_unit
                ON contextual_word_senses(article_id, focus_index);

            CREATE TABLE IF NOT EXISTS article_proper_noun_detections (
                id TEXT PRIMARY KEY,
                article_id TEXT NOT NULL UNIQUE,
                decision_model TEXT NOT NULL,
                detected_json TEXT NOT NULL,
                cache_version TEXT NOT NULL DEFAULT '3-2',
                updated_at REAL NOT NULL,
                deleted_at REAL,
                lang TEXT NOT NULL DEFAULT 'en'
            );

            CREATE TABLE IF NOT EXISTS article_phrase_cache (
                id TEXT PRIMARY KEY,
                article_id TEXT NOT NULL,
                chunk_start_index INTEGER NOT NULL,
                chunk_end_index INTEGER NOT NULL,
                phrases_json TEXT NOT NULL,
                provider TEXT NOT NULL DEFAULT '',
                model_id TEXT NOT NULL DEFAULT '',
                cache_version TEXT NOT NULL DEFAULT '3-2',
                updated_at REAL NOT NULL,
                deleted_at REAL,
                lang TEXT NOT NULL DEFAULT 'en',
                UNIQUE(article_id, chunk_start_index, chunk_end_index)
            );
            CREATE INDEX IF NOT EXISTS idx_article_phrase_cache_article
                ON article_phrase_cache(article_id, chunk_start_index, chunk_end_index);

            CREATE TABLE IF NOT EXISTS article_coreference_cache (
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
                cache_version TEXT NOT NULL DEFAULT '3-2',
                updated_at REAL NOT NULL,
                deleted_at REAL,
                lang TEXT NOT NULL DEFAULT 'en',
                UNIQUE(article_id, focus_index, token_index)
            );
            CREATE INDEX IF NOT EXISTS idx_article_coreference_cache_unit
                ON article_coreference_cache(article_id, focus_index);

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
            CREATE INDEX IF NOT EXISTS idx_vocab_entries_active_due
                ON vocab_entries(entry_kind, is_proper_noun, fsrs_due_at) WHERE deleted_at IS NULL;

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

            CREATE TABLE IF NOT EXISTS root_browse_progress (
                id TEXT PRIMARY KEY,
                allomorph_id TEXT NOT NULL UNIQUE,
                root_id TEXT NOT NULL,
                viewed_count INTEGER NOT NULL DEFAULT 0,
                last_viewed_index INTEGER NOT NULL DEFAULT 0,
                common_word_count INTEGER NOT NULL DEFAULT 0,
                is_quiz_unlocked INTEGER NOT NULL DEFAULT 0,
                unlocked_at REAL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                deleted_at REAL
            );
            CREATE INDEX IF NOT EXISTS idx_root_browse_progress_allomorph
                ON root_browse_progress(allomorph_id) WHERE deleted_at IS NULL;

            CREATE TABLE IF NOT EXISTS daily_quiz_review_log (
                id TEXT PRIMARY KEY,
                review_day TEXT NOT NULL,
                lemma TEXT NOT NULL,
                channel TEXT NOT NULL,
                reviewed_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                deleted_at REAL,
                UNIQUE(review_day, lemma, channel)
            );
            CREATE INDEX IF NOT EXISTS idx_daily_quiz_review_log_day_channel
                ON daily_quiz_review_log(review_day, channel) WHERE deleted_at IS NULL;

            CREATE TABLE IF NOT EXISTS root_quiz_sessions (
                id TEXT PRIMARY KEY,
                allomorph_id TEXT NOT NULL UNIQUE,
                surface_form TEXT NOT NULL,
                scope_mode TEXT NOT NULL,
                scope_word_limit INTEGER NOT NULL DEFAULT 0,
                launched_from_root_library INTEGER NOT NULL DEFAULT 0,
                total_count INTEGER NOT NULL DEFAULT 0,
                answered_count INTEGER NOT NULL DEFAULT 0,
                remaining_lemmas_json TEXT NOT NULL DEFAULT '[]',
                wrong_lemmas_json TEXT NOT NULL DEFAULT '[]',
                expires_at REAL NOT NULL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                deleted_at REAL
            );
            CREATE INDEX IF NOT EXISTS idx_root_quiz_sessions_expires
                ON root_quiz_sessions(expires_at) WHERE deleted_at IS NULL;

            CREATE TABLE IF NOT EXISTS morpheme_fsrs_states (
                id TEXT PRIMARY KEY,
                morpheme_kind TEXT NOT NULL,
                morpheme_id TEXT NOT NULL,
                familiarity TEXT NOT NULL,
                fsrs_stability REAL NOT NULL DEFAULT 0,
                fsrs_difficulty REAL NOT NULL DEFAULT 0,
                fsrs_due_at REAL,
                fsrs_reps INTEGER NOT NULL DEFAULT 0,
                fsrs_lapses INTEGER NOT NULL DEFAULT 0,
                fsrs_last_review_at REAL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                deleted_at REAL,
                UNIQUE(morpheme_kind, morpheme_id)
            );
            CREATE INDEX IF NOT EXISTS idx_morpheme_fsrs_due
                ON morpheme_fsrs_states(morpheme_kind, fsrs_due_at) WHERE deleted_at IS NULL;

            CREATE TABLE IF NOT EXISTS morpheme_recent_visits (
                id TEXT PRIMARY KEY,
                morpheme_kind TEXT NOT NULL,
                morpheme_id TEXT NOT NULL,
                visited_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                deleted_at REAL,
                UNIQUE(morpheme_kind, morpheme_id)
            );
            CREATE INDEX IF NOT EXISTS idx_morpheme_recent_visits_time
                ON morpheme_recent_visits(visited_at DESC) WHERE deleted_at IS NULL;

            CREATE TABLE IF NOT EXISTS morpheme_quiz_sessions (
                id TEXT PRIMARY KEY,
                session_key TEXT NOT NULL UNIQUE,
                mode TEXT NOT NULL,
                scope TEXT NOT NULL,
                total_count INTEGER NOT NULL DEFAULT 0,
                answered_count INTEGER NOT NULL DEFAULT 0,
                correct_count INTEGER NOT NULL DEFAULT 0,
                remaining_items_json TEXT NOT NULL DEFAULT '[]',
                expires_at REAL NOT NULL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                deleted_at REAL
            );
            CREATE INDEX IF NOT EXISTS idx_morpheme_quiz_sessions_expires
                ON morpheme_quiz_sessions(expires_at) WHERE deleted_at IS NULL;

            CREATE TABLE IF NOT EXISTS formal_quiz_sessions (
                id TEXT PRIMARY KEY,
                session_key TEXT NOT NULL UNIQUE,
                kind TEXT NOT NULL,
                tag_name TEXT,
                is_early_practice INTEGER NOT NULL DEFAULT 0,
                stage TEXT NOT NULL DEFAULT 'card',
                include_pos_family INTEGER NOT NULL DEFAULT 0,
                include_related INTEGER NOT NULL DEFAULT 0,
                round_number INTEGER NOT NULL DEFAULT 1,
                total_count INTEGER NOT NULL DEFAULT 0,
                answered_count INTEGER NOT NULL DEFAULT 0,
                again_count INTEGER NOT NULL DEFAULT 0,
                good_count INTEGER NOT NULL DEFAULT 0,
                total_reviewed INTEGER NOT NULL DEFAULT 0,
                handed_off_cram_count INTEGER NOT NULL DEFAULT 0,
                remaining_slots_json TEXT NOT NULL DEFAULT '[]',
                round_wrong_lemmas_json TEXT NOT NULL DEFAULT '[]',
                accumulated_wrong_lemmas_json TEXT NOT NULL DEFAULT '[]',
                session_good_lemmas_json TEXT NOT NULL DEFAULT '[]',
                expires_at REAL NOT NULL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                deleted_at REAL
            );
            CREATE INDEX IF NOT EXISTS idx_formal_quiz_sessions_expires
                ON formal_quiz_sessions(expires_at) WHERE deleted_at IS NULL;
            """
        )

        try ensureColumns(table: "articles", [
            ("blocks_json", "TEXT"),
            ("source_url", "TEXT")
        ])
        try ensureColumns(table: "sentence_translations", [
            ("model_id", "TEXT NOT NULL DEFAULT ''")
        ])
        try ensureColumns(table: "contextual_word_senses", [
            ("match_kind", "TEXT NOT NULL DEFAULT 'new_sense'"),
            ("matched_def_index", "INTEGER"),
            ("fallback_phrase_display", "TEXT"),
            ("fallback_phrase_lemma", "TEXT")
        ])
        try ensureColumns(table: "fallback_dictionary_cache", [
            ("examples_json", "TEXT NOT NULL DEFAULT '[]'"),
            ("format_version", "INTEGER NOT NULL DEFAULT 1")
        ])
        try ensureColumns(table: "vocab_entries", [
            ("fsrs_last_review_at", "REAL"),
            ("origin_kind", "TEXT NOT NULL DEFAULT 'manual'"),
            ("origin_article_id", "TEXT"),
            ("origin_focus_index", "INTEGER"),
            ("origin_source_lemma", "TEXT"),
            ("last_fsrs_upgrade_at", "REAL"),
            ("entry_form", "TEXT NOT NULL DEFAULT 'word'")
        ])
        try ensureColumns(table: "article_proper_noun_detections", [
            ("cache_version", "TEXT NOT NULL DEFAULT '3-2'")
        ])
        try ensureColumns(table: "article_phrase_cache", [
            ("cache_version", "TEXT NOT NULL DEFAULT '3-2'")
        ])
        try ensureColumns(table: "article_coreference_cache", [
            ("cache_version", "TEXT NOT NULL DEFAULT '3-2'")
        ])

        try db.execute(
            """
            UPDATE vocab_entries
            SET entry_form = 'phrase'
            WHERE is_proper_noun = 0
              AND entry_form = 'word'
              AND (lemma LIKE '% %' OR lemma LIKE '%...%' OR lemma LIKE '%…%');
            """
        )

        // Painless migration of legacy `extended` rows to `pos_family` or `related`.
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

        try db.execute("PRAGMA user_version = \(Self.currentSchemaVersion);")
    }

    private func ensureColumns(table: String, _ columns: [(name: String, definition: String)]) throws {
        let existing = Set(try db.query("PRAGMA table_info(\(table));").map { $0.text(1) })
        for (name, def) in columns where !existing.contains(name) {
            try db.execute("ALTER TABLE \(table) ADD COLUMN \(name) \(def);")
        }
    }

    private func encodeJSON<T: Encodable>(_ value: T, fallback: String = "[]") throws -> String {
        String(data: try encoder.encode(value), encoding: .utf8) ?? fallback
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from raw: String) -> T? {
        guard !raw.isEmpty, let data = raw.data(using: .utf8) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    public func inTransaction<T>(_ body: () throws -> T) throws -> T {
        try db.inTransaction(body)
    }

    // MARK: - Articles

    public func insertArticle(_ article: Article) throws {
        try db.execute(
            """
            INSERT INTO articles (
                id, title, raw_body, paragraphs_json, sentence_count,
                farthest_focus_index, last_focus_index, created_at, updated_at, deleted_at, lang,
                blocks_json, source_url
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, ?);
            """,
            bindings: [
                .text(article.id), .text(article.title), .text(article.rawBody),
                .text(try encodeJSON(article.paragraphs)), .int(article.sentenceCount),
                .int(article.farthestFocusIndex), .int(article.lastFocusIndex),
                .real(article.createdAt.timeIntervalSince1970), .real(article.updatedAt.timeIntervalSince1970),
                .text(article.lang), .text(try encodeJSON(article.blocks)),
                .optionalText(article.sourceURL)
            ]
        )
        bumpArticlesVersion()
    }

    public func fetchArticles() throws -> [Article] {
        try db.query(
            "SELECT \(Self.articleSelectColumns) FROM articles WHERE deleted_at IS NULL ORDER BY created_at DESC;"
        ).map(mapArticle)
    }

    /// Lightweight metadata + precomputed preview fetch for Article Library / sidebar (omits `raw_body`, `paragraphs`, and `blocks`).
    public func fetchArticleSummaries() throws -> [Article] {
        try db.query(
            """
            SELECT id, title, paragraphs_json, sentence_count,
                   farthest_focus_index, last_focus_index, created_at, updated_at, lang, source_url
            FROM articles WHERE deleted_at IS NULL ORDER BY created_at DESC;
            """
        ).map { row in
            let id = row.text(0)
            let paragraphsJSON = row.text(2)
            let preview: String
            if let fast = Self.extractPreviewFromParagraphsJSON(paragraphsJSON) {
                preview = fast
            } else {
                let rawBody = (try? db.query(
                    "SELECT raw_body FROM articles WHERE id = ? LIMIT 1;",
                    bindings: [.text(id)]
                ).first?.text(0)) ?? ""
                let parsed = decodeJSON([[String]].self, from: paragraphsJSON) ?? []
                preview = ArticleSplitter.makePreview(rawBody: rawBody, paragraphs: parsed)
            }
            return Article(
                id: id,
                title: row.text(1),
                rawBody: "",
                paragraphs: [],
                sentenceCount: row.int(3),
                farthestFocusIndex: row.int(4),
                lastFocusIndex: row.int(5),
                createdAt: row.date(6),
                updatedAt: row.date(7),
                lang: row.text(8),
                blocks: [],
                sourceURL: row.optionalText(9),
                precomputedPreview: preview
            )
        }
    }

    public func fetchArticleFocusBounds(id: String) throws -> (sentenceCount: Int, farthestFocusIndex: Int)? {
        guard let row = try db.query(
            "SELECT sentence_count, farthest_focus_index FROM articles WHERE id = ? AND deleted_at IS NULL LIMIT 1;",
            bindings: [.text(id)]
        ).first else {
            return nil
        }
        return (row.int(0), row.int(1))
    }

    public func shrinkMemory() {
        versionLock.withLock {
            _cachedVocabEntries = nil
            _cachedEntryTagMap = nil
            _cachedRelationMap = nil
            _cachedMultiWordLemmas = nil
            _cachedSavedPhraseLemmas = nil
            _cachedFallbackMap = nil
        }
        db.shrinkMemory()
    }

    private static func extractPreviewFromParagraphsJSON(_ json: String, maxLength: Int = 160) -> String? {
        let stopThreshold = maxLength + 32
        var collected = ""
        collected.reserveCapacity(stopThreshold + 16)
        let bytes = Array(json.utf8)
        let count = bytes.count
        var i = 0
        while i < count && collected.count <= stopThreshold {
            guard bytes[i] == 0x22 else {
                i += 1
                continue
            }
            i += 1
            var stringBytes: [UInt8] = []
            while i < count {
                let b = bytes[i]
                if b == 0x22 {
                    i += 1
                    break
                } else if b == 0x5C {
                    i += 1
                    guard i < count else { return nil }
                    let esc = bytes[i]
                    switch esc {
                    case 0x22, 0x5C, 0x2F: stringBytes.append(esc)
                    case 0x62: stringBytes.append(0x08)
                    case 0x66: stringBytes.append(0x0C)
                    case 0x6E: stringBytes.append(0x0A)
                    case 0x72: stringBytes.append(0x0D)
                    case 0x74: stringBytes.append(0x09)
                    case 0x75:
                        guard i + 4 < count else { return nil }
                        let hexStr = String(decoding: bytes[(i + 1)...(i + 4)], as: UTF8.self)
                        guard let val = UInt32(hexStr, radix: 16) else { return nil }
                        if val >= 0xD800 && val <= 0xDBFF {
                            guard i + 10 < count, bytes[i + 5] == 0x5C, bytes[i + 6] == 0x75 else { return nil }
                            let lowHex = String(decoding: bytes[(i + 7)...(i + 10)], as: UTF8.self)
                            guard let low = UInt32(lowHex, radix: 16), low >= 0xDC00 && low <= 0xDFFF else { return nil }
                            let scalarVal = 0x10000 + ((val - 0xD800) << 10) + (low - 0xDC00)
                            if let sc = UnicodeScalar(scalarVal) {
                                stringBytes.append(contentsOf: String(sc).utf8)
                            }
                            i += 6
                        } else if let sc = UnicodeScalar(val) {
                            stringBytes.append(contentsOf: String(sc).utf8)
                        }
                        i += 4
                    default:
                        return nil
                    }
                    i += 1
                } else {
                    stringBytes.append(b)
                    i += 1
                }
            }
            if let decoded = String(bytes: stringBytes, encoding: .utf8) {
                if !collected.isEmpty { collected.append(" ") }
                collected.append(decoded)
            } else {
                return nil
            }
        }
        let trimmed = collected.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.count > maxLength else { return trimmed }
        let prefix = String(trimmed.prefix(maxLength))
        if let lastSpace = prefix.lastIndex(of: " ") {
            return String(prefix[..<lastSpace]) + "…"
        }
        return prefix + "…"
    }

    public func fetchArticle(id: String) throws -> Article? {
        try db.query(
            "SELECT \(Self.articleSelectColumns) FROM articles WHERE id = ? AND deleted_at IS NULL LIMIT 1;",
            bindings: [.text(id)]
        ).first.map(mapArticle)
    }

    public func updateArticleFocus(id: String, lastFocusIndex: Int, farthestFocusIndex: Int, updatedAt: Date) throws {
        try db.execute(
            "UPDATE articles SET last_focus_index = ?, farthest_focus_index = ?, updated_at = ? WHERE id = ? AND deleted_at IS NULL;",
            bindings: [.int(lastFocusIndex), .int(farthestFocusIndex), .real(updatedAt.timeIntervalSince1970), .text(id)]
        )
    }

    public func deleteArticle(id: String) throws {
        try db.inTransaction {
            try db.execute("DELETE FROM sentence_translations WHERE article_id = ?;", bindings: [.text(id)])
            try db.execute("DELETE FROM contextual_word_senses WHERE article_id = ?;", bindings: [.text(id)])
            try db.execute("DELETE FROM article_proper_noun_detections WHERE article_id = ?;", bindings: [.text(id)])
            try db.execute("DELETE FROM article_phrase_cache WHERE article_id = ?;", bindings: [.text(id)])
            try db.execute("DELETE FROM article_coreference_cache WHERE article_id = ?;", bindings: [.text(id)])
            try db.execute("DELETE FROM articles WHERE id = ?;", bindings: [.text(id)])
        }
        bumpArticlesVersion()
    }

    private func mapArticle(_ row: SQLiteRow) -> Article {
        Article(
            id: row.text(0),
            title: row.text(1),
            rawBody: row.text(2),
            paragraphs: decodeJSON([[String]].self, from: row.text(3)) ?? [],
            sentenceCount: row.int(4),
            farthestFocusIndex: row.int(5),
            lastFocusIndex: row.int(6),
            createdAt: row.date(7),
            updatedAt: row.date(8),
            lang: row.text(9),
            blocks: row.optionalText(10).flatMap { decodeJSON([ArticleBlock].self, from: $0) },
            sourceURL: row.optionalText(11)
        )
    }

    // MARK: - Sentence Translations

    public func fetchTranslation(articleId: String, focusIndex: Int) throws -> SentenceTranslation? {
        try db.query(
            "SELECT \(Self.translationSelectColumns) FROM sentence_translations WHERE article_id = ? AND focus_index = ? AND deleted_at IS NULL LIMIT 1;",
            bindings: [.text(articleId), .int(focusIndex)]
        ).first.map(mapTranslation)
    }

    public func fetchTranslations(articleId: String) throws -> [SentenceTranslation] {
        try db.query(
            "SELECT \(Self.translationSelectColumns) FROM sentence_translations WHERE article_id = ? AND deleted_at IS NULL ORDER BY focus_index ASC;",
            bindings: [.text(articleId)]
        ).map(mapTranslation)
    }

    public func fetchTranslationTexts(forArticleIds articleIds: Set<String>) throws -> [String: [Int: String]] {
        let ids = Array(articleIds)
        guard !ids.isEmpty else { return [:] }
        var map: [String: [Int: String]] = [:]
        try SQLiteDatabase.forEachChunk(ids) { chunk, placeholders in
            let rows = try db.query(
                "SELECT article_id, focus_index, translated_zh FROM sentence_translations WHERE article_id IN (\(placeholders)) AND deleted_at IS NULL;",
                bindings: chunk.map(SQLiteValue.text)
            )
            for row in rows {
                let zh = row.text(2).trimmingCharacters(in: .whitespacesAndNewlines)
                if !zh.isEmpty {
                    map[row.text(0), default: [:]][row.int(1)] = zh
                }
            }
        }
        return map
    }

    public func upsertTranslation(_ translation: SentenceTranslation) throws {
        try db.execute(
            """
            INSERT INTO sentence_translations (
                id, article_id, focus_index, source_text, translated_zh, provider, model_id, updated_at, deleted_at, lang
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULL, ?)
            ON CONFLICT(article_id, focus_index) DO UPDATE SET
                source_text = excluded.source_text,
                translated_zh = excluded.translated_zh,
                provider = excluded.provider,
                model_id = excluded.model_id,
                updated_at = excluded.updated_at,
                deleted_at = NULL,
                lang = excluded.lang;
            """,
            bindings: [
                .text(translation.id), .text(translation.articleId), .int(translation.focusIndex),
                .text(translation.sourceText), .text(translation.translatedZh), .text(translation.provider),
                .text(translation.modelId),
                .real(translation.updatedAt.timeIntervalSince1970), .text(translation.lang)
            ]
        )
    }

    private func mapTranslation(_ row: SQLiteRow) -> SentenceTranslation {
        SentenceTranslation(
            id: row.text(0), articleId: row.text(1), focusIndex: row.int(2),
            sourceText: row.text(3), translatedZh: row.text(4), provider: row.text(5),
            modelId: row.text(8),
            updatedAt: row.date(6), lang: row.text(7)
        )
    }

    // MARK: - Contextual Word Senses (#62)

    public func fetchContextualWordSense(articleId: String, focusIndex: Int, lemma: String) throws -> ContextualWordSense? {
        try db.query(
            """
            SELECT id, article_id, focus_index, lemma, pos, sense_zh, provider, model_id, updated_at, lang,
                   match_kind, matched_def_index, fallback_phrase_display, fallback_phrase_lemma
            FROM contextual_word_senses
            WHERE article_id = ? AND focus_index = ? AND lemma = ? AND deleted_at IS NULL
            LIMIT 1;
            """,
            bindings: [.text(articleId), .int(focusIndex), .text(lemma.lowercased())]
        ).first.map(mapContextualWordSense)
    }

    @discardableResult
    public func upsertContextualWordSense(_ sense: ContextualWordSense) throws -> ContextualWordSense {
        try db.execute(
            """
            INSERT INTO contextual_word_senses (
                id, article_id, focus_index, lemma, pos, sense_zh, provider, model_id, updated_at, deleted_at, lang,
                match_kind, matched_def_index, fallback_phrase_display, fallback_phrase_lemma
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, ?, ?, ?)
            ON CONFLICT(article_id, focus_index, lemma) DO UPDATE SET
                pos = excluded.pos,
                sense_zh = excluded.sense_zh,
                provider = excluded.provider,
                model_id = excluded.model_id,
                updated_at = excluded.updated_at,
                deleted_at = NULL,
                lang = excluded.lang,
                match_kind = excluded.match_kind,
                matched_def_index = excluded.matched_def_index,
                fallback_phrase_display = excluded.fallback_phrase_display,
                fallback_phrase_lemma = excluded.fallback_phrase_lemma;
            """,
            bindings: [
                .text(sense.id), .text(sense.articleId), .int(sense.focusIndex),
                .text(sense.lemma.lowercased()), .text(sense.pos), .text(sense.senseZh),
                .text(sense.provider), .text(sense.modelId),
                .real(sense.updatedAt.timeIntervalSince1970), .text(sense.lang),
                .text(sense.matchKind.rawValue),
                sense.matchedDefinitionIndex.map { .int($0) } ?? .null,
                .optionalText(sense.fallbackPhrase?.displayForm),
                .optionalText(sense.fallbackPhrase?.lemma)
            ]
        )
        return try fetchContextualWordSense(articleId: sense.articleId, focusIndex: sense.focusIndex, lemma: sense.lemma) ?? sense
    }

    private func mapContextualWordSense(_ row: SQLiteRow) -> ContextualWordSense {
        let matchKind = ContextualSenseMatchKind(rawValue: row.text(10)) ?? .newSense
        let matchedDefIndex = row.optionalInt(11)
        let rawDisplay = row.optionalText(12)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawLemma = row.optionalText(13)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallbackPhrase: ContextualFallbackPhrase?
        if !rawDisplay.isEmpty || !rawLemma.isEmpty {
            let candidate = ContextualFallbackPhrase(
                displayForm: rawDisplay.isEmpty ? rawLemma : rawDisplay,
                lemma: rawLemma.isEmpty ? rawDisplay : rawLemma
            )
            fallbackPhrase = candidate.lemma.isEmpty ? nil : candidate
        } else {
            fallbackPhrase = nil
        }

        return ContextualWordSense(
            id: row.text(0),
            articleId: row.text(1),
            focusIndex: row.int(2),
            lemma: row.text(3),
            pos: row.text(4),
            senseZh: row.text(5),
            provider: row.text(6),
            modelId: row.text(7),
            updatedAt: row.date(8),
            lang: row.text(9),
            matchKind: matchKind,
            matchedDefinitionIndex: matchedDefIndex,
            fallbackPhrase: fallbackPhrase
        )
    }

    // MARK: - Article Proper Noun Detection Cache (#63, #86)

    public func fetchProperNounDetectionCache(articleId: String) throws -> ArticleProperNounDetectionCache? {
        try db.query(
            """
            SELECT id, article_id, decision_model, detected_json, cache_version, updated_at, lang
            FROM article_proper_noun_detections
            WHERE article_id = ? AND deleted_at IS NULL
            LIMIT 1;
            """,
            bindings: [.text(articleId)]
        ).first.map { row in
            ArticleProperNounDetectionCache(
                id: row.text(0),
                articleId: row.text(1),
                decisionModel: row.text(2),
                detected: decodeJSON([DetectedProperNoun].self, from: row.text(3)) ?? [],
                cacheVersion: row.text(4),
                updatedAt: row.date(5),
                lang: row.text(6)
            )
        }
    }

    @discardableResult
    public func upsertProperNounDetectionCache(_ cache: ArticleProperNounDetectionCache) throws -> ArticleProperNounDetectionCache {
        try db.execute(
            """
            INSERT INTO article_proper_noun_detections (
                id, article_id, decision_model, detected_json, cache_version, updated_at, deleted_at, lang
            ) VALUES (?, ?, ?, ?, ?, ?, NULL, ?)
            ON CONFLICT(article_id) DO UPDATE SET
                decision_model = excluded.decision_model,
                detected_json = excluded.detected_json,
                cache_version = excluded.cache_version,
                updated_at = excluded.updated_at,
                deleted_at = NULL,
                lang = excluded.lang;
            """,
            bindings: [
                .text(cache.id), .text(cache.articleId), .text(cache.decisionModel),
                .text(try encodeJSON(cache.detected)), .text(cache.cacheVersion),
                .real(cache.updatedAt.timeIntervalSince1970), .text(cache.lang)
            ]
        )
        return try fetchProperNounDetectionCache(articleId: cache.articleId) ?? cache
    }

    // MARK: - Article Phrase Scan Cache (#66, #67, #86)

    public func fetchPhraseScanChunks(articleId: String) throws -> [ArticlePhraseScanChunk] {
        try db.query(
            """
            SELECT id, article_id, chunk_start_index, chunk_end_index, phrases_json, provider, model_id, cache_version, updated_at, lang
            FROM article_phrase_cache
            WHERE article_id = ? AND deleted_at IS NULL
            ORDER BY chunk_start_index ASC, chunk_end_index ASC;
            """,
            bindings: [.text(articleId)]
        ).map(mapPhraseScanChunk)
    }

    public func fetchPhraseScanChunk(articleId: String, coveringFocusIndex focusIndex: Int) throws -> ArticlePhraseScanChunk? {
        try db.query(
            """
            SELECT id, article_id, chunk_start_index, chunk_end_index, phrases_json, provider, model_id, cache_version, updated_at, lang
            FROM article_phrase_cache
            WHERE article_id = ? AND chunk_start_index <= ? AND chunk_end_index >= ? AND deleted_at IS NULL
            LIMIT 1;
            """,
            bindings: [.text(articleId), .int(focusIndex), .int(focusIndex)]
        ).first.map(mapPhraseScanChunk)
    }

    @discardableResult
    public func upsertPhraseScanChunk(_ chunk: ArticlePhraseScanChunk) throws -> ArticlePhraseScanChunk {
        try db.inTransaction {
            let overlapping = try db.query(
                """
                SELECT id, article_id, chunk_start_index, chunk_end_index, phrases_json, provider, model_id, cache_version, updated_at, lang
                FROM article_phrase_cache
                WHERE article_id = ? AND deleted_at IS NULL
                  AND chunk_start_index <= ? AND chunk_end_index >= ?;
                """,
                bindings: [.text(chunk.articleId), .int(chunk.chunkEndIndex), .int(chunk.chunkStartIndex)]
            ).map(mapPhraseScanChunk)

            func makeRemainder(from existing: ArticlePhraseScanChunk, start: Int, end: Int) -> ArticlePhraseScanChunk {
                let slicePhrases = existing.phrases.filter { $0.focusIndex >= start && $0.focusIndex <= end }
                return ArticlePhraseScanChunk(
                    id: UUID().uuidString,
                    articleId: existing.articleId,
                    chunkStartIndex: start,
                    chunkEndIndex: end,
                    phrases: slicePhrases,
                    provider: existing.provider,
                    modelId: existing.modelId,
                    cacheVersion: existing.cacheVersion,
                    updatedAt: existing.updatedAt,
                    lang: existing.lang
                )
            }

            var trimmedRemainders: [ArticlePhraseScanChunk] = []
            for existing in overlapping {
                try db.execute("DELETE FROM article_phrase_cache WHERE id = ?;", bindings: [.text(existing.id)])

                if existing.chunkStartIndex < chunk.chunkStartIndex {
                    trimmedRemainders.append(makeRemainder(from: existing, start: existing.chunkStartIndex, end: chunk.chunkStartIndex - 1))
                }
                if existing.chunkEndIndex > chunk.chunkEndIndex {
                    trimmedRemainders.append(makeRemainder(from: existing, start: chunk.chunkEndIndex + 1, end: existing.chunkEndIndex))
                }
            }

            for remainder in trimmedRemainders {
                try insertPhraseScanChunkRow(remainder)
            }

            var seenIds: Set<String> = []
            let dedupedPhrases = chunk.phrases.filter { phrase in
                phrase.focusIndex >= chunk.chunkStartIndex
                    && phrase.focusIndex <= chunk.chunkEndIndex
                    && seenIds.insert(phrase.id).inserted
            }
            let normalizedChunk = ArticlePhraseScanChunk(
                id: chunk.id,
                articleId: chunk.articleId,
                chunkStartIndex: chunk.chunkStartIndex,
                chunkEndIndex: chunk.chunkEndIndex,
                phrases: dedupedPhrases,
                provider: chunk.provider,
                modelId: chunk.modelId,
                cacheVersion: chunk.cacheVersion,
                updatedAt: chunk.updatedAt,
                lang: chunk.lang
            )
            try insertPhraseScanChunkRow(normalizedChunk)
        }
        return try fetchPhraseScanChunk(articleId: chunk.articleId, coveringFocusIndex: chunk.chunkStartIndex) ?? chunk
    }

    private func insertPhraseScanChunkRow(_ chunk: ArticlePhraseScanChunk) throws {
        try db.execute(
            """
            INSERT INTO article_phrase_cache (
                id, article_id, chunk_start_index, chunk_end_index, phrases_json,
                provider, model_id, cache_version, updated_at, deleted_at, lang
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?)
            ON CONFLICT(article_id, chunk_start_index, chunk_end_index) DO UPDATE SET
                phrases_json = excluded.phrases_json,
                provider = excluded.provider,
                model_id = excluded.model_id,
                cache_version = excluded.cache_version,
                updated_at = excluded.updated_at,
                deleted_at = NULL,
                lang = excluded.lang;
            """,
            bindings: [
                .text(chunk.id), .text(chunk.articleId),
                .int(chunk.chunkStartIndex), .int(chunk.chunkEndIndex),
                .text(try encodeJSON(chunk.phrases)),
                .text(chunk.provider), .text(chunk.modelId), .text(chunk.cacheVersion),
                .real(chunk.updatedAt.timeIntervalSince1970), .text(chunk.lang)
            ]
        )
    }

    private func mapPhraseScanChunk(_ row: SQLiteRow) -> ArticlePhraseScanChunk {
        ArticlePhraseScanChunk(
            id: row.text(0),
            articleId: row.text(1),
            chunkStartIndex: row.int(2),
            chunkEndIndex: row.int(3),
            phrases: decodeJSON([DetectedPhrase].self, from: row.text(4)) ?? [],
            provider: row.text(5),
            modelId: row.text(6),
            cacheVersion: row.text(7),
            updatedAt: row.date(8),
            lang: row.text(9)
        )
    }

    // MARK: - Article Coreference Cache (#68, #86)

    public func fetchCoreferenceResolution(
        articleId: String,
        focusIndex: Int,
        tokenIndex: Int
    ) throws -> CoreferenceResolution? {
        try db.query(
            """
            SELECT id, article_id, focus_index, token_index, pronoun_word, target_kind,
                   target_focus_index, target_word_positions_json, target_text, summary_zh,
                   provider, model_id, cache_version, updated_at, lang
            FROM article_coreference_cache
            WHERE article_id = ? AND focus_index = ? AND token_index = ? AND deleted_at IS NULL
            LIMIT 1;
            """,
            bindings: [.text(articleId), .int(focusIndex), .int(tokenIndex)]
        ).first.map(mapCoreferenceResolution)
    }

    @discardableResult
    public func upsertCoreferenceResolution(_ resolution: CoreferenceResolution) throws -> CoreferenceResolution {
        try db.execute(
            """
            INSERT INTO article_coreference_cache (
                id, article_id, focus_index, token_index, pronoun_word, target_kind,
                target_focus_index, target_word_positions_json, target_text, summary_zh,
                provider, model_id, cache_version, updated_at, deleted_at, lang
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?)
            ON CONFLICT(article_id, focus_index, token_index) DO UPDATE SET
                pronoun_word = excluded.pronoun_word,
                target_kind = excluded.target_kind,
                target_focus_index = excluded.target_focus_index,
                target_word_positions_json = excluded.target_word_positions_json,
                target_text = excluded.target_text,
                summary_zh = excluded.summary_zh,
                provider = excluded.provider,
                model_id = excluded.model_id,
                cache_version = excluded.cache_version,
                updated_at = excluded.updated_at,
                deleted_at = NULL,
                lang = excluded.lang;
            """,
            bindings: [
                .text(resolution.id), .text(resolution.articleId),
                .int(resolution.focusIndex), .int(resolution.tokenIndex),
                .text(resolution.pronounWord), .text(resolution.kind.rawValue),
                .int(resolution.targetFocusIndex), .text(try encodeJSON(resolution.targetWordPositions)),
                .text(resolution.targetText), .text(resolution.summaryZh),
                .text(resolution.provider), .text(resolution.modelId), .text(resolution.cacheVersion),
                .real(resolution.updatedAt.timeIntervalSince1970), .text(resolution.lang)
            ]
        )
        return try fetchCoreferenceResolution(
            articleId: resolution.articleId,
            focusIndex: resolution.focusIndex,
            tokenIndex: resolution.tokenIndex
        ) ?? resolution
    }

    private func mapCoreferenceResolution(_ row: SQLiteRow) -> CoreferenceResolution {
        CoreferenceResolution(
            id: row.text(0),
            articleId: row.text(1),
            focusIndex: row.int(2),
            tokenIndex: row.int(3),
            pronounWord: row.text(4),
            kind: CoreferenceTargetKind(rawValue: row.text(5)) ?? .span,
            targetFocusIndex: row.int(6),
            targetWordPositions: decodeJSON([Int].self, from: row.text(7)) ?? [],
            targetText: row.text(8),
            summaryZh: row.text(9),
            provider: row.text(10),
            modelId: row.text(11),
            cacheVersion: row.text(12),
            updatedAt: row.date(13),
            lang: row.text(14)
        )
    }

    // MARK: - Vocab Entries

    public func fetchVocabEntry(lemma: String, isProperNoun: Bool) throws -> VocabEntry? {
        try db.query(
            "SELECT \(Self.vocabSelectColumns) FROM vocab_entries WHERE lemma = ? AND is_proper_noun = ? AND deleted_at IS NULL LIMIT 1;",
            bindings: [.text(lemma.lowercased()), .bool(isProperNoun)]
        ).first.map(mapVocabEntry)
    }

    public func fetchVocabEntry(id: String) throws -> VocabEntry? {
        try db.query(
            "SELECT \(Self.vocabSelectColumns) FROM vocab_entries WHERE id = ? AND deleted_at IS NULL LIMIT 1;",
            bindings: [.text(id)]
        ).first.map(mapVocabEntry)
    }

    public func fetchVocabEntries(forLemmas lemmas: [String]) throws -> [VocabEntry] {
        let unique = Array(Set(lemmas.map { $0.lowercased() }.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [] }
        var result: [VocabEntry] = []
        result.reserveCapacity(unique.count)
        try SQLiteDatabase.forEachChunk(unique) { chunk, placeholders in
            let rows = try db.query(
                "SELECT \(Self.vocabSelectColumns) FROM vocab_entries WHERE lemma IN (\(placeholders)) AND deleted_at IS NULL;",
                bindings: chunk.map(SQLiteValue.text)
            )
            result.append(contentsOf: rows.map(mapVocabEntry))
        }
        return result
    }

    public func fetchMultiWordVocabLemmas() throws -> Set<String> {
        let ver = versionLock.withLock { _vocabVersion }
        if let hit = versionLock.withLock({ _cachedMultiWordLemmas }), hit.version == ver {
            return hit.set
        }
        let rows = try db.query(
            "SELECT lemma FROM vocab_entries WHERE deleted_at IS NULL AND entry_kind != 'ignored' AND lemma LIKE '% %';"
        )
        var set: Set<String> = []
        set.reserveCapacity(rows.count)
        for row in rows { set.insert(row.text(0).lowercased()) }
        versionLock.withLock {
            if _vocabVersion == ver { _cachedMultiWordLemmas = (ver, set) }
        }
        return set
    }

    public func fetchSavedPhraseLemmas() throws -> Set<String> {
        let ver = versionLock.withLock { _vocabVersion }
        if let hit = versionLock.withLock({ _cachedSavedPhraseLemmas }), hit.version == ver {
            return hit.set
        }
        let rows = try db.query(
            """
            SELECT lemma FROM vocab_entries
            WHERE deleted_at IS NULL
              AND is_proper_noun = 0
              AND entry_kind != 'ignored'
              AND (entry_form = 'phrase' OR lemma LIKE '% %' OR lemma LIKE '%...%');
            """
        )
        var set: Set<String> = []
        set.reserveCapacity(rows.count)
        for row in rows {
            let lemma = row.text(0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !lemma.isEmpty {
                set.insert(lemma)
            }
        }
        versionLock.withLock {
            if _vocabVersion == ver { _cachedSavedPhraseLemmas = (ver, set) }
        }
        return set
    }

    public func fetchAllVocabEntries(includeIgnored: Bool = false) throws -> [VocabEntry] {
        let ver = versionLock.withLock { _vocabVersion }
        if let hit = versionLock.withLock({ _cachedVocabEntries }), hit.version == ver && hit.includeIgnored == includeIgnored {
            return hit.rows
        }
        let sql = includeIgnored
            ? "SELECT \(Self.vocabSelectColumns) FROM vocab_entries WHERE deleted_at IS NULL ORDER BY updated_at DESC, lemma ASC;"
            : "SELECT \(Self.vocabSelectColumns) FROM vocab_entries WHERE deleted_at IS NULL AND entry_kind != 'ignored' ORDER BY updated_at DESC, lemma ASC;"
        let rows = try db.query(sql).map(mapVocabEntry)
        versionLock.withLock {
            if _vocabVersion == ver { _cachedVocabEntries = (ver, includeIgnored, rows) }
        }
        return rows
    }

    public func upsertVocabEntry(_ entry: VocabEntry) throws -> VocabEntry {
        let lowerLemma = entry.lemma.lowercased()
        let rows = try db.query(
            """
            INSERT INTO vocab_entries (
                id, lemma, display_form, is_proper_noun, entry_kind, entry_form, familiarity,
                proper_note, extended_source_lemma, fsrs_stability, fsrs_difficulty,
                fsrs_due_at, fsrs_reps, fsrs_lapses, fsrs_last_review_at, last_fsrs_upgrade_at,
                origin_kind, origin_article_id, origin_focus_index, origin_source_lemma,
                created_at, updated_at, deleted_at, lang
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?)
            ON CONFLICT(lemma, is_proper_noun) DO UPDATE SET
                display_form = excluded.display_form,
                entry_kind = excluded.entry_kind,
                entry_form = excluded.entry_form,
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
                deleted_at = NULL
            RETURNING id, created_at, lang;
            """,
            bindings: [
                .text(entry.id), .text(lowerLemma), .text(entry.displayForm),
                .bool(entry.isProperNoun), .text(entry.entryKind.rawValue),
                .text(entry.entryForm.rawValue),
                .optionalText(entry.familiarity?.rawValue), .text(entry.properNote),
                .optionalText(entry.extendedSourceLemma), .real(entry.fsrsStability),
                .real(entry.fsrsDifficulty), .optionalDate(entry.fsrsDueAt),
                .int(entry.fsrsReps), .int(entry.fsrsLapses),
                .optionalDate(entry.fsrsLastReviewAt), .optionalDate(entry.lastFsrsUpgradeAt),
                .text(entry.originKind.rawValue), .optionalText(entry.originArticleId),
                entry.originFocusIndex.map { .int($0) } ?? .null,
                .optionalText(entry.originSourceLemma),
                .real(entry.createdAt.timeIntervalSince1970), .real(entry.updatedAt.timeIntervalSince1970),
                .text(entry.lang)
            ]
        )
        bumpVocabVersion()
        guard let ret = rows.first else {
            return try fetchVocabEntry(lemma: lowerLemma, isProperNoun: entry.isProperNoun) ?? entry
        }
        return VocabEntry(
            id: ret.text(0),
            lemma: lowerLemma,
            displayForm: entry.displayForm,
            isProperNoun: entry.isProperNoun,
            entryKind: entry.entryKind,
            entryForm: entry.entryForm,
            familiarity: entry.familiarity,
            properNote: entry.properNote,
            extendedSourceLemma: entry.extendedSourceLemma,
            fsrsStability: entry.fsrsStability,
            fsrsDifficulty: entry.fsrsDifficulty,
            fsrsDueAt: entry.fsrsDueAt,
            fsrsReps: entry.fsrsReps,
            fsrsLapses: entry.fsrsLapses,
            fsrsLastReviewAt: entry.fsrsLastReviewAt,
            lastFsrsUpgradeAt: entry.lastFsrsUpgradeAt,
            originKind: entry.originKind,
            originArticleId: entry.originArticleId,
            originFocusIndex: entry.originFocusIndex,
            originSourceLemma: entry.originSourceLemma,
            createdAt: ret.date(1),
            updatedAt: entry.updatedAt,
            lang: ret.text(2)
        )
    }

    public func deleteVocabEntry(lemma: String, isProperNoun: Bool) throws {
        try db.inTransaction {
            if let existing = try fetchVocabEntry(lemma: lemma, isProperNoun: isProperNoun) {
                try db.execute("DELETE FROM vocab_entry_tags WHERE entry_id = ?;", bindings: [.text(existing.id)])
                try db.execute("DELETE FROM vocab_relations WHERE source_entry_id = ? OR target_entry_id = ?;", bindings: [.text(existing.id), .text(existing.id)])
                try db.execute("DELETE FROM vocab_entries WHERE id = ?;", bindings: [.text(existing.id)])
                try pruneEmptyTags()
            }
        }
        bumpVocabVersion()
    }

    private func mapVocabEntry(_ row: SQLiteRow) -> VocabEntry {
        let lemma = row.text(1)
        let isProperNoun = row.bool(3)
        let storedForm = row.optionalText(22).flatMap(VocabEntryForm.init(rawValue:))
        return VocabEntry(
            id: row.text(0),
            lemma: lemma,
            displayForm: row.text(2),
            isProperNoun: isProperNoun,
            entryKind: VocabEntryKind(rawValue: row.text(4)) ?? .active,
            entryForm: storedForm ?? VocabEntryForm.infer(fromLemma: lemma, isProperNoun: isProperNoun),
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
        for (src, dst) in [(sourceEntryId, targetEntryId), (targetEntryId, sourceEntryId)] {
            try db.execute(
                """
                INSERT INTO vocab_relations (id, source_entry_id, target_entry_id, relation_type, updated_at, deleted_at)
                VALUES (?, ?, ?, ?, ?, NULL)
                ON CONFLICT(source_entry_id, target_entry_id, relation_type) DO UPDATE SET
                    updated_at = excluded.updated_at,
                    deleted_at = NULL;
                """,
                bindings: [.text(UUID().uuidString), .text(src), .text(dst), .text(relationType.rawValue), .real(ts)]
            )
        }
        bumpVocabVersion()
    }

    public func fetchRelatedEntries(forEntryId entryId: String) throws -> [(entry: VocabEntry, relationType: RelationType)] {
        let rows = try db.query(
            """
            SELECT \(Self.vocabSelectColumnsAliased), r.relation_type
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

    /// Single-query batch fetch of all non-proper-counterpart sibling lemmas keyed by `source_entry_id`.
    public func fetchAllNonProperRelationLemmaMap() throws -> [String: Set<String>] {
        let ver = versionLock.withLock { _vocabVersion }
        if let hit = versionLock.withLock({ _cachedRelationMap }), hit.version == ver {
            return hit.map
        }
        let rows = try db.query(
            """
            SELECT r.source_entry_id, e.lemma
            FROM vocab_relations r
            JOIN vocab_entries e ON e.id = r.target_entry_id
            WHERE r.deleted_at IS NULL
              AND r.relation_type != 'proper_counterpart'
              AND e.deleted_at IS NULL
              AND e.entry_kind != 'ignored';
            """
        )
        var map: [String: Set<String>] = [:]
        for row in rows {
            map[row.text(0), default: []].insert(row.text(1).lowercased())
        }
        versionLock.withLock {
            if _vocabVersion == ver { _cachedRelationMap = (ver, map) }
        }
        return map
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
        let ts = now.timeIntervalSince1970
        if let row = try db.query("SELECT id FROM vocab_tags WHERE name = ? COLLATE NOCASE LIMIT 1;", bindings: [.text(cleaned)]).first {
            let tagId = row.text(0)
            try db.execute("UPDATE vocab_tags SET deleted_at = NULL, updated_at = ? WHERE id = ?;", bindings: [.real(ts), .text(tagId)])
            return tagId
        }
        let newId = UUID().uuidString
        try db.execute(
            "INSERT INTO vocab_tags (id, name, last_crammed_at, handed_off_at, created_at, updated_at, deleted_at) VALUES (?, ?, NULL, NULL, ?, ?, NULL);",
            bindings: [.text(newId), .text(cleaned), .real(ts), .real(ts)]
        )
        return newId
    }

    public func attachTag(tagId: String, toEntryId entryId: String, now: Date = Date()) throws {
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
        bumpVocabVersion()
    }

    @discardableResult
    public func addTag(name: String, toEntryId entryId: String, now: Date = Date()) throws -> [String] {
        try db.inTransaction {
            let tagId = try ensureTag(name: name, now: now)
            try attachTag(tagId: tagId, toEntryId: entryId, now: now)
            return try fetchTags(forEntryId: entryId)
        }
    }

    @discardableResult
    public func removeTag(name: String, fromEntryId entryId: String, now: Date = Date()) throws -> [String] {
        let cleaned = Self.normalizeTagName(name)
        guard !cleaned.isEmpty else { return try fetchTags(forEntryId: entryId) }
        return try db.inTransaction {
            if let tagId = try db.query("SELECT id FROM vocab_tags WHERE name = ? COLLATE NOCASE LIMIT 1;", bindings: [.text(cleaned)]).first?.text(0) {
                try db.execute("DELETE FROM vocab_entry_tags WHERE entry_id = ? AND tag_id = ?;", bindings: [.text(entryId), .text(tagId)])
                try pruneEmptyTags()
                bumpVocabVersion()
            }
            return try fetchTags(forEntryId: entryId)
        }
    }

    public func removeAllTags(forEntryId entryId: String) throws {
        try db.inTransaction {
            try db.execute("DELETE FROM vocab_entry_tags WHERE entry_id = ?;", bindings: [.text(entryId)])
            try pruneEmptyTags()
        }
        bumpVocabVersion()
    }

    public func fetchTags(forEntryId entryId: String) throws -> [String] {
        try db.query(
            """
            SELECT t.name
            FROM vocab_entry_tags et
            JOIN vocab_tags t ON t.id = et.tag_id
            WHERE et.entry_id = ? AND et.deleted_at IS NULL AND t.deleted_at IS NULL
            ORDER BY et.created_at ASC, t.name COLLATE NOCASE ASC;
            """,
            bindings: [.text(entryId)]
        ).map { $0.text(0) }
    }

    public func fetchAllEntryTagMap() throws -> [String: [String]] {
        let ver = versionLock.withLock { _vocabVersion }
        if let hit = versionLock.withLock({ _cachedEntryTagMap }), hit.version == ver {
            return hit.map
        }
        let rows = try db.query(
            """
            SELECT et.entry_id, t.name
            FROM vocab_entry_tags et
            JOIN vocab_tags t ON t.id = et.tag_id
            WHERE et.deleted_at IS NULL AND t.deleted_at IS NULL
            ORDER BY et.created_at ASC, t.name COLLATE NOCASE ASC;
            """
        )
        var map: [String: [String]] = [:]
        for row in rows {
            map[row.text(0), default: []].append(row.text(1))
        }
        versionLock.withLock {
            if _vocabVersion == ver { _cachedEntryTagMap = (ver, map) }
        }
        return map
    }

    public func fetchTagsWithCounts() throws -> [VocabTagSummary] {
        try db.query(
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
        ).map { row in
            VocabTagSummary(
                id: row.text(0), name: row.text(1), entryCount: row.int(6), cramCount: row.int(7),
                lastCrammedAt: row.optionalDate(2), handedOffAt: row.optionalDate(3),
                createdAt: row.date(4), updatedAt: row.date(5)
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
            guard let oldId = try db.query(
                "SELECT id FROM vocab_tags WHERE name = ? COLLATE NOCASE AND deleted_at IS NULL LIMIT 1;",
                bindings: [.text(cleanedOld)]
            ).first?.text(0) else { return }

            if let targetId = try db.query(
                "SELECT id FROM vocab_tags WHERE name = ? COLLATE NOCASE AND deleted_at IS NULL AND id != ? LIMIT 1;",
                bindings: [.text(cleanedNew), .text(oldId)]
            ).first?.text(0) {
                let linkedEntries = try db.query(
                    "SELECT entry_id FROM vocab_entry_tags WHERE tag_id = ? AND deleted_at IS NULL;",
                    bindings: [.text(oldId)]
                )
                for entryRow in linkedEntries {
                    try attachTag(tagId: targetId, toEntryId: entryRow.text(0), now: now)
                }
                try db.execute("DELETE FROM vocab_entry_tags WHERE tag_id = ?;", bindings: [.text(oldId)])
                try db.execute("DELETE FROM vocab_tags WHERE id = ?;", bindings: [.text(oldId)])
                try db.execute("UPDATE vocab_tags SET name = ?, updated_at = ? WHERE id = ?;", bindings: [.text(cleanedNew), .real(ts), .text(targetId)])
            } else {
                try db.execute("UPDATE vocab_tags SET name = ?, updated_at = ? WHERE id = ?;", bindings: [.text(cleanedNew), .real(ts), .text(oldId)])
            }
            try pruneEmptyTags()
        }
        bumpVocabVersion()
    }

    public func deleteTag(named name: String) throws {
        let cleaned = Self.normalizeTagName(name)
        guard !cleaned.isEmpty else { return }
        try db.inTransaction {
            guard let tagId = try db.query("SELECT id FROM vocab_tags WHERE name = ? COLLATE NOCASE LIMIT 1;", bindings: [.text(cleaned)]).first?.text(0) else { return }
            try db.execute("DELETE FROM vocab_entry_tags WHERE tag_id = ?;", bindings: [.text(tagId)])
            try db.execute("DELETE FROM vocab_tags WHERE id = ?;", bindings: [.text(tagId)])
        }
        bumpVocabVersion()
    }

    public func fetchVocabEntries(forTagName name: String) throws -> [VocabEntry] {
        let cleaned = Self.normalizeTagName(name)
        guard !cleaned.isEmpty else { return [] }
        return try db.query(
            """
            SELECT \(Self.vocabSelectColumnsAliased)
            FROM vocab_tags t
            JOIN vocab_entry_tags et ON et.tag_id = t.id AND et.deleted_at IS NULL
            JOIN vocab_entries e ON e.id = et.entry_id AND e.deleted_at IS NULL AND e.entry_kind != 'ignored'
            WHERE t.name = ? COLLATE NOCASE AND t.deleted_at IS NULL
            ORDER BY CASE WHEN e.entry_kind = 'cram_staged' THEN 0 ELSE 1 END,
                     et.created_at ASC,
                     e.lemma ASC;
            """,
            bindings: [.text(cleaned)]
        ).map(mapVocabEntry)
    }

    private func updateTagTimestamps(name: String, setClause: String, now: Date) throws {
        let cleaned = Self.normalizeTagName(name)
        guard !cleaned.isEmpty else { return }
        let ts = now.timeIntervalSince1970
        try db.execute(
            "UPDATE vocab_tags SET \(setClause) WHERE name = ? COLLATE NOCASE AND deleted_at IS NULL;",
            bindings: [.real(ts), .real(ts), .text(cleaned)]
        )
    }

    public func touchTagLastCrammed(name: String, now: Date = Date()) throws {
        try updateTagTimestamps(name: name, setClause: "last_crammed_at = ?, updated_at = ?", now: now)
    }

    public func markTagHandedOff(name: String, now: Date = Date()) throws {
        try updateTagTimestamps(name: name, setClause: "handed_off_at = ?, updated_at = ?", now: now)
    }

    public func resetTagCramActivity(name: String, now: Date = Date()) throws {
        try updateTagTimestamps(name: name, setClause: "last_crammed_at = ?, handed_off_at = NULL, updated_at = ?", now: now)
    }

    public func fetchTagHandoffMetaMap() throws -> [String: TagHandoffMeta] {
        let rows = try db.query("SELECT name, last_crammed_at, handed_off_at, created_at FROM vocab_tags WHERE deleted_at IS NULL;")
        var map: [String: TagHandoffMeta] = [:]
        map.reserveCapacity(rows.count)
        for row in rows {
            map[row.text(0).lowercased()] = TagHandoffMeta(
                lastCrammedAt: row.optionalDate(1), handedOffAt: row.optionalDate(2), createdAt: row.date(3)
            )
        }
        return map
    }

    public func pruneEmptyTags() throws {
        try db.execute(
            """
            DELETE FROM vocab_tags
            WHERE NOT EXISTS (
                SELECT 1
                FROM vocab_entry_tags et
                JOIN vocab_entries e ON e.id = et.entry_id
                WHERE et.tag_id = vocab_tags.id
                  AND et.deleted_at IS NULL
                  AND e.deleted_at IS NULL
                  AND e.entry_kind != 'ignored'
            );
            """
        )
    }

    // MARK: - Fallback Dictionary Cache (#13)

    private func mapFallbackRecord(_ row: SQLiteRow) -> FallbackDictionaryRecord {
        FallbackDictionaryRecord(
            lemma: row.text(0),
            displayForm: row.text(1),
            primaryPos: row.text(2),
            zhBrief: row.text(3),
            definitions: decodeJSON([DictionaryDefinition].self, from: row.text(4)) ?? [],
            examples: decodeJSON([DictionaryExample].self, from: row.text(5)) ?? [],
            source: DictionarySource(rawValue: row.text(6)) ?? .appleOfflineTranslation,
            formatVersion: row.int(8),
            updatedAt: Date(timeIntervalSince1970: row.double(7))
        )
    }

    public func fetchFallbackEntry(lemma: String) throws -> FallbackDictionaryRecord? {
        try db.query(
            """
            SELECT lemma, display_form, primary_pos, zh_brief, definitions_json, examples_json, source, updated_at, format_version
            FROM fallback_dictionary_cache
            WHERE lemma = ? AND deleted_at IS NULL
            LIMIT 1;
            """,
            bindings: [.text(lemma.lowercased())]
        ).first.map(mapFallbackRecord)
    }

    public func fetchFallbackEntries(forLemmas lemmas: [String]) throws -> [String: FallbackDictionaryRecord] {
        let unique = Array(Set(lemmas.map { $0.lowercased() }.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [:] }
        let currentVersion = versionLock.withLock { _fallbackVersion }
        let allCached: [String: FallbackDictionaryRecord]
        if let cached = versionLock.withLock({ _cachedFallbackMap }), cached.version == currentVersion {
            allCached = cached.map
        } else {
            let rows = try db.query(
                """
                SELECT lemma, display_form, primary_pos, zh_brief, definitions_json, examples_json, source, updated_at, format_version
                FROM fallback_dictionary_cache
                WHERE deleted_at IS NULL;
                """
            )
            var loaded: [String: FallbackDictionaryRecord] = [:]
            loaded.reserveCapacity(rows.count)
            for row in rows {
                let record = mapFallbackRecord(row)
                loaded[record.lemma.lowercased()] = record
            }
            versionLock.withLock {
                if _fallbackVersion == currentVersion {
                    _cachedFallbackMap = (currentVersion, loaded)
                }
            }
            allCached = loaded
        }
        guard !allCached.isEmpty else { return [:] }
        var map: [String: FallbackDictionaryRecord] = [:]
        map.reserveCapacity(min(unique.count, allCached.count))
        for key in unique {
            if let record = allCached[key] {
                map[key] = record
            }
        }
        return map
    }

    @discardableResult
    public func upsertFallbackEntry(_ record: FallbackDictionaryRecord) throws -> FallbackDictionaryRecord {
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
                .text(UUID().uuidString), .text(record.lemma.lowercased()), .text(record.displayForm),
                .text(record.primaryPos), .text(record.zhBrief),
                .text(try encodeJSON(record.definitions)), .text(try encodeJSON(record.examples)),
                .text(record.source.rawValue), .int(record.formatVersion),
                .real(record.updatedAt.timeIntervalSince1970)
            ]
        )
        bumpFallbackVersion()
        return record
    }

    // MARK: - Example Sentence Translations (#29)

    public func fetchExampleTranslations(for sentences: [String]) throws -> [String: String] {
        let normalized = Array(Set(sentences.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }))
        guard !normalized.isEmpty else { return [:] }
        var result: [String: String] = [:]
        result.reserveCapacity(normalized.count)
        try SQLiteDatabase.forEachChunk(normalized) { chunk, placeholders in
            let rows = try db.query(
                "SELECT source_text, translated_zh FROM example_translations WHERE source_text IN (\(placeholders)) AND deleted_at IS NULL;",
                bindings: chunk.map(SQLiteValue.text)
            )
            for row in rows {
                let zh = row.text(1)
                if !zh.isEmpty { result[row.text(0)] = zh }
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
            bindings: [.text(UUID().uuidString), .text(key), .text(zh), .text(provider), .real(now.timeIntervalSince1970)]
        )
    }

    // MARK: - Preferences

    public func fetchPreferences() throws -> AppPreferences {
        let rows = try db.query("SELECT key, value FROM preferences;")
        var map: [String: String] = [:]
        map.reserveCapacity(rows.count)
        for row in rows { map[row.text(0)] = row.text(1) }
        let parsedRetention = map["desiredRetention"].flatMap(Double.init)
        let desiredRetention = parsedRetention.flatMap { ($0 >= 0.70 && $0 <= 0.97) ? $0 : nil } ?? FSRSEngine.defaultDesiredRetention
        let rawSystemVoice = map["systemSpeechVoiceId"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let systemVoice = (rawSystemVoice?.isEmpty == false) ? rawSystemVoice : nil
        let rawNeuralVoice = map["neuralSpeechVoiceId"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let neuralVoice = (rawNeuralVoice?.isEmpty == false) ? rawNeuralVoice! : AppPreferences.defaultNeuralSpeechVoiceId
        let interfaceZoom = map["interfaceZoom"].flatMap(Int.init).map(InterfaceZoom.clamped(percent:)) ?? .default
        return AppPreferences(
            theme: map["theme"].flatMap(AppTheme.init(rawValue:)) ?? .paper,
            interfaceZoom: interfaceZoom,
            fontSize: map["readerFontSize"].flatMap(ReaderFontSize.init(rawValue:)) ?? .standard,
            showExtendedHighlights: map["showExtendedHighlights"].map { $0 != "false" } ?? true,
            speechRate: map["speechRate"].flatMap(SpeechRate.init(rawValue:)) ?? .standard,
            speechEngine: map["speechEngine"].flatMap(SpeechEngineKind.init(rawValue:)) ?? .system,
            systemSpeechVoiceId: systemVoice,
            neuralSpeechVoiceId: neuralVoice,
            showEnglishDefinitions: map["showEnglishDefinitions"].map { $0 == "true" } ?? false,
            desiredRetention: desiredRetention,
            autoSpeakOnLookup: map["autoSpeakOnLookup"].map { $0 == "true" } ?? false,
            autoSpeakOnQuiz: map["autoSpeakOnQuiz"].map { $0 == "true" } ?? false
        )
    }

    public func savePreferences(_ prefs: AppPreferences, now: Date = Date()) throws {
        let ts = now.timeIntervalSince1970
        let clampedRetention = min(0.97, max(0.70, prefs.desiredRetention))
        let pairs: [(String, String)] = [
            ("theme", prefs.theme.rawValue),
            ("interfaceZoom", String(prefs.interfaceZoom.rawValue)),
            ("readerFontSize", prefs.fontSize.rawValue),
            ("showExtendedHighlights", prefs.showExtendedHighlights ? "true" : "false"),
            ("speechRate", prefs.speechRate.rawValue),
            ("speechEngine", prefs.speechEngine.rawValue),
            ("systemSpeechVoiceId", prefs.systemSpeechVoiceId ?? ""),
            ("neuralSpeechVoiceId", prefs.neuralSpeechVoiceId),
            ("showEnglishDefinitions", prefs.showEnglishDefinitions ? "true" : "false"),
            ("desiredRetention", String(format: "%.2f", clampedRetention)),
            ("autoSpeakOnLookup", prefs.autoSpeakOnLookup ? "true" : "false"),
            ("autoSpeakOnQuiz", prefs.autoSpeakOnQuiz ? "true" : "false")
        ]
        try db.inTransaction {
            for (key, value) in pairs {
                try db.execute(
                    "INSERT INTO preferences (key, value, updated_at) VALUES (?, ?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at;",
                    bindings: [.text(key), .text(value), .real(ts)]
                )
            }
        }
        bumpPreferencesVersion()
    }

    // MARK: - Onboarding Completion Flag

    private static let onboardingCompletedKey = "hasCompletedOnboarding"

    public func fetchOnboardingCompleted() throws -> Bool? {
        guard let raw = try db.query(
            "SELECT value FROM preferences WHERE key = ? LIMIT 1;",
            bindings: [.text(Self.onboardingCompletedKey)]
        ).first?.text(0) else {
            return nil
        }
        return raw == "true"
    }

    public func saveOnboardingCompleted(_ completed: Bool, now: Date = Date()) throws {
        try db.execute(
            "INSERT INTO preferences (key, value, updated_at) VALUES (?, ?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at;",
            bindings: [.text(Self.onboardingCompletedKey), .text(completed ? "true" : "false"), .real(now.timeIntervalSince1970)]
        )
    }

    // MARK: - AI Settings Config (Key-Free; API Keys Live Exclusively in APIKeyStoring / Keychain)

    private static let aiSettingsConfigKey = "aiSettingsConfig"

    public func fetchAISettingsConfig() throws -> AISettingsConfig {
        guard let raw = try db.query(
            "SELECT value FROM preferences WHERE key = ? LIMIT 1;",
            bindings: [.text(Self.aiSettingsConfigKey)]
        ).first?.text(0) else {
            return AISettingsConfig()
        }
        return decodeJSON(AISettingsConfig.self, from: raw) ?? AISettingsConfig()
    }

    public func saveAISettingsConfig(_ config: AISettingsConfig, now: Date = Date()) throws {
        let raw = try encodeJSON(config, fallback: "{}")
        try db.execute(
            "INSERT INTO preferences (key, value, updated_at) VALUES (?, ?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at;",
            bindings: [.text(Self.aiSettingsConfigKey), .text(raw), .real(now.timeIntervalSince1970)]
        )
        bumpPreferencesVersion()
    }

    // MARK: - Root Library Browse Progress (Phase 6-2, #135)

    public func fetchAllRootBrowseProgress() throws -> [String: WordRootBrowseProgress] {
        let rows = try db.query(
            """
            SELECT id, allomorph_id, root_id, viewed_count, last_viewed_index,
                   common_word_count, is_quiz_unlocked, unlocked_at, created_at, updated_at
            FROM root_browse_progress
            WHERE deleted_at IS NULL;
            """
        )
        var result: [String: WordRootBrowseProgress] = [:]
        result.reserveCapacity(rows.count)
        for row in rows {
            let item = mapRootBrowseProgress(row)
            result[item.allomorphId] = item
        }
        return result
    }

    public func fetchRootBrowseProgress(allomorphId: String) throws -> WordRootBrowseProgress? {
        let key = allomorphId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        return try db.query(
            """
            SELECT id, allomorph_id, root_id, viewed_count, last_viewed_index,
                   common_word_count, is_quiz_unlocked, unlocked_at, created_at, updated_at
            FROM root_browse_progress
            WHERE allomorph_id = ? AND deleted_at IS NULL
            LIMIT 1;
            """,
            bindings: [.text(key)]
        ).first.map(mapRootBrowseProgress)
    }

    @discardableResult
    public func upsertRootBrowseProgress(_ progress: WordRootBrowseProgress) throws -> WordRootBrowseProgress {
        try db.execute(
            """
            INSERT INTO root_browse_progress (
                id, allomorph_id, root_id, viewed_count, last_viewed_index,
                common_word_count, is_quiz_unlocked, unlocked_at, created_at, updated_at, deleted_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)
            ON CONFLICT(allomorph_id) DO UPDATE SET
                root_id = excluded.root_id,
                viewed_count = excluded.viewed_count,
                last_viewed_index = excluded.last_viewed_index,
                common_word_count = excluded.common_word_count,
                is_quiz_unlocked = excluded.is_quiz_unlocked,
                unlocked_at = excluded.unlocked_at,
                updated_at = excluded.updated_at,
                deleted_at = NULL;
            """,
            bindings: [
                .text(progress.id),
                .text(progress.allomorphId),
                .text(progress.rootId),
                .int(progress.viewedCount),
                .int(progress.lastViewedIndex),
                .int(progress.commonWordCount),
                .bool(progress.isQuizUnlocked),
                .optionalDate(progress.unlockedAt),
                .real(progress.createdAt.timeIntervalSince1970),
                .real(progress.updatedAt.timeIntervalSince1970)
            ]
        )
        return progress
    }

    private func mapRootBrowseProgress(_ row: SQLiteRow) -> WordRootBrowseProgress {
        WordRootBrowseProgress(
            id: row.text(0),
            allomorphId: row.text(1),
            rootId: row.text(2),
            viewedCount: row.int(3),
            lastViewedIndex: row.int(4),
            commonWordCount: row.int(5),
            isQuizUnlocked: row.bool(6),
            unlockedAt: row.optionalDate(7),
            createdAt: row.date(8),
            updatedAt: row.date(9)
        )
    }

    // MARK: - Daily Quiz Review Dedup Log & Root Quiz Sessions (Phase 6-2.4 / 6-2.5, #137, #139)

    public func recordDailyQuizReview(
        dayKey: String,
        lemma: String,
        channel: DailyQuizReviewChannel,
        now: Date = Date()
    ) throws {
        let normLemma = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !dayKey.isEmpty, !normLemma.isEmpty else { return }
        let id = "\(dayKey)#\(normLemma)#\(channel.rawValue)"
        let ts = now.timeIntervalSince1970
        try db.execute(
            """
            INSERT INTO daily_quiz_review_log (id, review_day, lemma, channel, reviewed_at, updated_at, deleted_at)
            VALUES (?, ?, ?, ?, ?, ?, NULL)
            ON CONFLICT(review_day, lemma, channel) DO UPDATE SET
                reviewed_at = excluded.reviewed_at,
                updated_at = excluded.updated_at,
                deleted_at = NULL;
            """,
            bindings: [.text(id), .text(dayKey), .text(normLemma), .text(channel.rawValue), .real(ts), .real(ts)]
        )
    }

    public func deleteDailyQuizReview(
        dayKey: String,
        lemma: String,
        channel: DailyQuizReviewChannel
    ) throws {
        let normLemma = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !dayKey.isEmpty, !normLemma.isEmpty else { return }
        try db.execute(
            "DELETE FROM daily_quiz_review_log WHERE review_day = ? AND lemma = ? AND channel = ?;",
            bindings: [.text(dayKey), .text(normLemma), .text(channel.rawValue)]
        )
    }

    public func fetchDailyReviewedLemmas(
        dayKey: String,
        channel: DailyQuizReviewChannel
    ) throws -> Set<String> {
        guard !dayKey.isEmpty else { return [] }
        let rows = try db.query(
            """
            SELECT lemma FROM daily_quiz_review_log
            WHERE review_day = ? AND channel = ? AND deleted_at IS NULL;
            """,
            bindings: [.text(dayKey), .text(channel.rawValue)]
        )
        var result: Set<String> = []
        result.reserveCapacity(rows.count)
        for row in rows {
            result.insert(row.text(0).lowercased())
        }
        return result
    }

    public func fetchActiveRootQuizSessions(now: Date = Date()) throws -> [RootQuizSessionRecord] {
        let rows = try db.query(
            """
            SELECT id, allomorph_id, surface_form, scope_mode, scope_word_limit,
                   launched_from_root_library, total_count, answered_count,
                   remaining_lemmas_json, wrong_lemmas_json, expires_at, created_at, updated_at
            FROM root_quiz_sessions
            WHERE deleted_at IS NULL AND expires_at > ?
            ORDER BY updated_at DESC;
            """,
            bindings: [.real(now.timeIntervalSince1970)]
        )
        return rows.map(mapRootQuizSession)
    }

    public func fetchRootQuizSession(allomorphId: String, now: Date = Date()) throws -> RootQuizSessionRecord? {
        let key = allomorphId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        return try db.query(
            """
            SELECT id, allomorph_id, surface_form, scope_mode, scope_word_limit,
                   launched_from_root_library, total_count, answered_count,
                   remaining_lemmas_json, wrong_lemmas_json, expires_at, created_at, updated_at
            FROM root_quiz_sessions
            WHERE allomorph_id = ? AND deleted_at IS NULL AND expires_at > ?
            LIMIT 1;
            """,
            bindings: [.text(key), .real(now.timeIntervalSince1970)]
        ).first.map(mapRootQuizSession)
    }

    @discardableResult
    public func upsertRootQuizSession(_ session: RootQuizSessionRecord) throws -> RootQuizSessionRecord {
        let remainingJSON = try encodeJSON(session.remainingLemmas)
        let wrongJSON = try encodeJSON(session.wrongLemmas)
        try db.execute(
            """
            INSERT INTO root_quiz_sessions (
                id, allomorph_id, surface_form, scope_mode, scope_word_limit,
                launched_from_root_library, total_count, answered_count,
                remaining_lemmas_json, wrong_lemmas_json, expires_at, created_at, updated_at, deleted_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)
            ON CONFLICT(allomorph_id) DO UPDATE SET
                surface_form = excluded.surface_form,
                scope_mode = excluded.scope_mode,
                scope_word_limit = excluded.scope_word_limit,
                launched_from_root_library = excluded.launched_from_root_library,
                total_count = excluded.total_count,
                answered_count = excluded.answered_count,
                remaining_lemmas_json = excluded.remaining_lemmas_json,
                wrong_lemmas_json = excluded.wrong_lemmas_json,
                expires_at = excluded.expires_at,
                updated_at = excluded.updated_at,
                deleted_at = NULL;
            """,
            bindings: [
                .text(session.id),
                .text(session.allomorphId),
                .text(session.surfaceForm),
                .text(session.scopeMode.rawValue),
                .int(session.scopeWordLimit),
                .bool(session.launchedFromRootLibrary),
                .int(session.totalCount),
                .int(session.answeredCount),
                .text(remainingJSON),
                .text(wrongJSON),
                .real(session.expiresAt.timeIntervalSince1970),
                .real(session.createdAt.timeIntervalSince1970),
                .real(session.updatedAt.timeIntervalSince1970)
            ]
        )
        return session
    }

    public func deleteRootQuizSession(allomorphId: String) throws {
        let key = allomorphId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        try db.execute("DELETE FROM root_quiz_sessions WHERE allomorph_id = ?;", bindings: [.text(key)])
    }

    // MARK: - Formal Quiz Unfinished Sessions (Daily & Tag Cram, Phase 7-2 #160)

    private static let formalQuizSessionSelectColumns = """
        id, session_key, kind, tag_name, is_early_practice, stage,
        include_pos_family, include_related, round_number,
        total_count, answered_count, again_count, good_count,
        total_reviewed, handed_off_cram_count, remaining_slots_json,
        round_wrong_lemmas_json, accumulated_wrong_lemmas_json, session_good_lemmas_json,
        expires_at, created_at, updated_at
        """

    public func purgeExpiredFormalQuizSessions(now: Date = Date()) throws {
        try db.execute(
            "DELETE FROM formal_quiz_sessions WHERE deleted_at IS NOT NULL OR expires_at <= ?;",
            bindings: [.real(now.timeIntervalSince1970)]
        )
    }

    public func fetchActiveFormalQuizSessions(now: Date = Date()) throws -> [FormalQuizSessionRecord] {
        let rows = try db.query(
            """
            SELECT \(Self.formalQuizSessionSelectColumns)
            FROM formal_quiz_sessions
            WHERE deleted_at IS NULL AND expires_at > ?
            ORDER BY updated_at DESC;
            """,
            bindings: [.real(now.timeIntervalSince1970)]
        )
        return rows.map(mapFormalQuizSession)
    }

    public func fetchFormalQuizSession(sessionKey: String, now: Date = Date()) throws -> FormalQuizSessionRecord? {
        let key = sessionKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        return try db.query(
            """
            SELECT \(Self.formalQuizSessionSelectColumns)
            FROM formal_quiz_sessions
            WHERE session_key = ? AND deleted_at IS NULL AND expires_at > ?
            LIMIT 1;
            """,
            bindings: [.text(key), .real(now.timeIntervalSince1970)]
        ).first.map(mapFormalQuizSession)
    }

    @discardableResult
    public func upsertFormalQuizSession(_ session: FormalQuizSessionRecord) throws -> FormalQuizSessionRecord {
        let remainingJSON = try encodeJSON(session.remainingSlots)
        let roundWrongJSON = try encodeJSON(session.roundWrongLemmas)
        let accumWrongJSON = try encodeJSON(session.accumulatedWrongLemmas)
        let goodJSON = try encodeJSON(session.sessionGoodLemmas)
        try db.execute(
            """
            INSERT INTO formal_quiz_sessions (
                id, session_key, kind, tag_name, is_early_practice, stage,
                include_pos_family, include_related, round_number,
                total_count, answered_count, again_count, good_count,
                total_reviewed, handed_off_cram_count, remaining_slots_json,
                round_wrong_lemmas_json, accumulated_wrong_lemmas_json, session_good_lemmas_json,
                expires_at, created_at, updated_at, deleted_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)
            ON CONFLICT(session_key) DO UPDATE SET
                kind = excluded.kind,
                tag_name = excluded.tag_name,
                is_early_practice = excluded.is_early_practice,
                stage = excluded.stage,
                include_pos_family = excluded.include_pos_family,
                include_related = excluded.include_related,
                round_number = excluded.round_number,
                total_count = excluded.total_count,
                answered_count = excluded.answered_count,
                again_count = excluded.again_count,
                good_count = excluded.good_count,
                total_reviewed = excluded.total_reviewed,
                handed_off_cram_count = excluded.handed_off_cram_count,
                remaining_slots_json = excluded.remaining_slots_json,
                round_wrong_lemmas_json = excluded.round_wrong_lemmas_json,
                accumulated_wrong_lemmas_json = excluded.accumulated_wrong_lemmas_json,
                session_good_lemmas_json = excluded.session_good_lemmas_json,
                expires_at = excluded.expires_at,
                updated_at = excluded.updated_at,
                deleted_at = NULL;
            """,
            bindings: [
                .text(session.id),
                .text(session.sessionKey),
                .text(session.kind.rawValue),
                session.tagName.map { .text($0) } ?? .null,
                .bool(session.isEarlyPractice),
                .text(session.stage.rawValue),
                .bool(session.scope.includePosFamily),
                .bool(session.scope.includeRelated),
                .int(session.roundNumber),
                .int(session.totalCount),
                .int(session.answeredCount),
                .int(session.againCount),
                .int(session.goodCount),
                .int(session.totalReviewed),
                .int(session.handedOffCramCount),
                .text(remainingJSON),
                .text(roundWrongJSON),
                .text(accumWrongJSON),
                .text(goodJSON),
                .real(session.expiresAt.timeIntervalSince1970),
                .real(session.createdAt.timeIntervalSince1970),
                .real(session.updatedAt.timeIntervalSince1970)
            ]
        )
        return session
    }

    public func deleteFormalQuizSession(sessionKey: String) throws {
        let key = sessionKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        try db.execute("DELETE FROM formal_quiz_sessions WHERE session_key = ?;", bindings: [.text(key)])
    }

    private func mapFormalQuizSession(_ row: SQLiteRow) -> FormalQuizSessionRecord {
        FormalQuizSessionRecord(
            id: row.text(0),
            sessionKey: row.text(1),
            kind: FormalQuizSessionKind(rawValue: row.text(2)) ?? .daily,
            tagName: row.optionalText(3),
            isEarlyPractice: row.bool(4),
            stage: QuizStage(rawValue: row.text(5)) ?? .card,
            scope: QuizScopeOptions(includePosFamily: row.bool(6), includeRelated: row.bool(7)),
            roundNumber: max(1, row.int(8)),
            totalCount: row.int(9),
            answeredCount: row.int(10),
            againCount: row.int(11),
            goodCount: row.int(12),
            totalReviewed: row.int(13),
            handedOffCramCount: row.int(14),
            remainingSlots: decodeJSON([FormalQuizRemainingSlot].self, from: row.text(15)) ?? [],
            roundWrongLemmas: decodeJSON([String].self, from: row.text(16)) ?? [],
            accumulatedWrongLemmas: decodeJSON([String].self, from: row.text(17)) ?? [],
            sessionGoodLemmas: decodeJSON([String].self, from: row.text(18)) ?? [],
            expiresAt: row.date(19),
            createdAt: row.date(20),
            updatedAt: row.date(21)
        )
    }

    private func mapRootQuizSession(_ row: SQLiteRow) -> RootQuizSessionRecord {
        RootQuizSessionRecord(
            id: row.text(0),
            allomorphId: row.text(1),
            surfaceForm: row.text(2),
            scopeMode: RootQuizScopeMode(rawValue: row.text(3)) ?? .collectedOnly,
            scopeWordLimit: row.int(4),
            launchedFromRootLibrary: row.bool(5),
            totalCount: row.int(6),
            answeredCount: row.int(7),
            remainingLemmas: decodeJSON([String].self, from: row.text(8)) ?? [],
            wrongLemmas: decodeJSON([String].self, from: row.text(9)) ?? [],
            expiresAt: row.date(10),
            createdAt: row.date(11),
            updatedAt: row.date(12)
        )
    }

    // MARK: - Independent Morpheme FSRS & Recent Visits (Phase 6-3, ADR-0013, #144)

    public func fetchAllMorphemeFSRSStates(kind: MorphemeKind? = nil) throws -> [MorphemeFSRSState] {
        let rows: [SQLiteRow]
        if let kind {
            rows = try db.query(
                """
                SELECT id, morpheme_kind, morpheme_id, familiarity,
                       fsrs_stability, fsrs_difficulty, fsrs_due_at,
                       fsrs_reps, fsrs_lapses, fsrs_last_review_at,
                       created_at, updated_at
                FROM morpheme_fsrs_states
                WHERE morpheme_kind = ? AND deleted_at IS NULL
                ORDER BY updated_at DESC;
                """,
                bindings: [.text(kind.rawValue)]
            )
        } else {
            rows = try db.query(
                """
                SELECT id, morpheme_kind, morpheme_id, familiarity,
                       fsrs_stability, fsrs_difficulty, fsrs_due_at,
                       fsrs_reps, fsrs_lapses, fsrs_last_review_at,
                       created_at, updated_at
                FROM morpheme_fsrs_states
                WHERE deleted_at IS NULL
                ORDER BY updated_at DESC;
                """
            )
        }
        return rows.compactMap(mapMorphemeFSRSState)
    }

    public func fetchMorphemeFSRSState(kind: MorphemeKind, morphemeId: String) throws -> MorphemeFSRSState? {
        let key = morphemeId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        return try db.query(
            """
            SELECT id, morpheme_kind, morpheme_id, familiarity,
                   fsrs_stability, fsrs_difficulty, fsrs_due_at,
                   fsrs_reps, fsrs_lapses, fsrs_last_review_at,
                   created_at, updated_at
            FROM morpheme_fsrs_states
            WHERE morpheme_kind = ? AND morpheme_id = ? AND deleted_at IS NULL
            LIMIT 1;
            """,
            bindings: [.text(kind.rawValue), .text(key)]
        ).first.flatMap(mapMorphemeFSRSState)
    }

    @discardableResult
    public func upsertMorphemeFSRSState(_ state: MorphemeFSRSState) throws -> MorphemeFSRSState {
        try db.execute(
            """
            INSERT INTO morpheme_fsrs_states (
                id, morpheme_kind, morpheme_id, familiarity,
                fsrs_stability, fsrs_difficulty, fsrs_due_at,
                fsrs_reps, fsrs_lapses, fsrs_last_review_at,
                created_at, updated_at, deleted_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)
            ON CONFLICT(morpheme_kind, morpheme_id) DO UPDATE SET
                familiarity = excluded.familiarity,
                fsrs_stability = excluded.fsrs_stability,
                fsrs_difficulty = excluded.fsrs_difficulty,
                fsrs_due_at = excluded.fsrs_due_at,
                fsrs_reps = excluded.fsrs_reps,
                fsrs_lapses = excluded.fsrs_lapses,
                fsrs_last_review_at = excluded.fsrs_last_review_at,
                updated_at = excluded.updated_at,
                deleted_at = NULL;
            """,
            bindings: [
                .text(state.id),
                .text(state.kind.rawValue),
                .text(state.morphemeId),
                .text(state.familiarity.rawValue),
                .real(state.fsrsStability),
                .real(state.fsrsDifficulty),
                .optionalDate(state.fsrsDueAt),
                .int(state.fsrsReps),
                .int(state.fsrsLapses),
                .optionalDate(state.fsrsLastReviewAt),
                .real(state.createdAt.timeIntervalSince1970),
                .real(state.updatedAt.timeIntervalSince1970)
            ]
        )
        return state
    }

    private func mapMorphemeFSRSState(_ row: SQLiteRow) -> MorphemeFSRSState? {
        guard let kind = MorphemeKind(rawValue: row.text(1)),
              let familiarity = Familiarity(rawValue: row.text(3)) else {
            return nil
        }
        return MorphemeFSRSState(
            id: row.text(0),
            kind: kind,
            morphemeId: row.text(2),
            familiarity: familiarity,
            fsrsStability: row.double(4),
            fsrsDifficulty: row.double(5),
            fsrsDueAt: row.optionalDate(6),
            fsrsReps: row.int(7),
            fsrsLapses: row.int(8),
            fsrsLastReviewAt: row.optionalDate(9),
            createdAt: row.date(10),
            updatedAt: row.date(11)
        )
    }

    public func fetchRecentMorphemeVisits(limit: Int = 12) throws -> [MorphemeRecentVisit] {
        let clampedLimit = max(1, limit)
        let rows = try db.query(
            """
            SELECT id, morpheme_kind, morpheme_id, visited_at, updated_at
            FROM morpheme_recent_visits
            WHERE deleted_at IS NULL
            ORDER BY visited_at DESC
            LIMIT ?;
            """,
            bindings: [.int(clampedLimit)]
        )
        return rows.compactMap { row in
            guard let kind = MorphemeKind(rawValue: row.text(1)) else { return nil }
            return MorphemeRecentVisit(
                id: row.text(0),
                kind: kind,
                morphemeId: row.text(2),
                visitedAt: row.date(3),
                updatedAt: row.date(4)
            )
        }
    }

    public func recordMorphemeRecentVisit(
        kind: MorphemeKind,
        morphemeId: String,
        now: Date = Date()
    ) throws {
        let key = morphemeId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        let id = "\(kind.rawValue):\(key)"
        let ts = now.timeIntervalSince1970
        try db.execute(
            """
            INSERT INTO morpheme_recent_visits (id, morpheme_kind, morpheme_id, visited_at, updated_at, deleted_at)
            VALUES (?, ?, ?, ?, ?, NULL)
            ON CONFLICT(morpheme_kind, morpheme_id) DO UPDATE SET
                visited_at = excluded.visited_at,
                updated_at = excluded.updated_at,
                deleted_at = NULL;
            """,
            bindings: [.text(id), .text(kind.rawValue), .text(key), .real(ts), .real(ts)]
        )
    }

    // MARK: - Morpheme Quiz Unfinished Sessions (Phase 6-3.4, ADR-0013, #147)

    public func fetchActiveMorphemeQuizSession(now: Date = Date()) throws -> MorphemeQuizSessionRecord? {
        return try db.query(
            """
            SELECT id, mode, scope, total_count, answered_count, correct_count,
                   remaining_items_json, expires_at, created_at, updated_at
            FROM morpheme_quiz_sessions
            WHERE session_key = ? AND deleted_at IS NULL AND expires_at > ?
            LIMIT 1;
            """,
            bindings: [
                .text(MorphemeQuizSessionRecord.activeSessionKey),
                .real(now.timeIntervalSince1970)
            ]
        ).first.flatMap(mapMorphemeQuizSession)
    }

    @discardableResult
    public func upsertMorphemeQuizSession(_ session: MorphemeQuizSessionRecord) throws -> MorphemeQuizSessionRecord {
        let remainingJSON = try encodeJSON(session.remainingItems)
        try db.execute(
            """
            INSERT INTO morpheme_quiz_sessions (
                id, session_key, mode, scope, total_count, answered_count, correct_count,
                remaining_items_json, expires_at, created_at, updated_at, deleted_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)
            ON CONFLICT(session_key) DO UPDATE SET
                id = excluded.id,
                mode = excluded.mode,
                scope = excluded.scope,
                total_count = excluded.total_count,
                answered_count = excluded.answered_count,
                correct_count = excluded.correct_count,
                remaining_items_json = excluded.remaining_items_json,
                expires_at = excluded.expires_at,
                created_at = excluded.created_at,
                updated_at = excluded.updated_at,
                deleted_at = NULL;
            """,
            bindings: [
                .text(session.id),
                .text(MorphemeQuizSessionRecord.activeSessionKey),
                .text(session.mode.rawValue),
                .text(session.scope.rawValue),
                .int(session.totalCount),
                .int(session.answeredCount),
                .int(session.correctCount),
                .text(remainingJSON),
                .real(session.expiresAt.timeIntervalSince1970),
                .real(session.createdAt.timeIntervalSince1970),
                .real(session.updatedAt.timeIntervalSince1970)
            ]
        )
        return session
    }

    public func deleteActiveMorphemeQuizSession() throws {
        try db.execute(
            "DELETE FROM morpheme_quiz_sessions WHERE session_key = ?;",
            bindings: [.text(MorphemeQuizSessionRecord.activeSessionKey)]
        )
    }

    private func mapMorphemeQuizSession(_ row: SQLiteRow) -> MorphemeQuizSessionRecord? {
        guard let mode = MorphemeQuizMode(rawValue: row.text(1)),
              let scope = MorphemeQuizScope(rawValue: row.text(2)) else {
            return nil
        }
        return MorphemeQuizSessionRecord(
            id: row.text(0),
            mode: mode,
            scope: scope,
            totalCount: row.int(3),
            answeredCount: row.int(4),
            correctCount: row.int(5),
            remainingItems: decodeJSON([MorphemeIdentifier].self, from: row.text(6)) ?? [],
            expiresAt: row.date(7),
            createdAt: row.date(8),
            updatedAt: row.date(9)
        )
    }

    // MARK: - Backup & Restore

    public func exportBackup(to destinationURL: URL) throws {
        try db.backup(to: destinationURL)
    }

    public func importBackup(from sourceURL: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sourceURL.path) else {
            throw ReadingCoreError.invalidBackupFile("Backup file does not exist.")
        }

        let stagingDir = fm.temporaryDirectory
            .appendingPathComponent("reading-restore-stage-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        let stagedURL = stagingDir.appendingPathComponent("staged.sqlite")
        let validatedURL = stagingDir.appendingPathComponent("validated.sqlite")

        try wrapInvalidBackup(prefix: "Unable to stage backup file") {
            let validator = try SQLiteDatabase(path: sourceURL.path, readOnly: true)
            guard try validator.query("PRAGMA quick_check;").first?.text(0).lowercased() == "ok" else {
                throw ReadingCoreError.invalidBackupFile("SQLite integrity check failed.")
            }
            let existingTables = Set(
                try validator.query("SELECT name FROM sqlite_master WHERE type = 'table';").map { $0.text(0) }
            )
            for required in ["articles", "vocab_entries"] where !existingTables.contains(required) {
                throw ReadingCoreError.invalidBackupFile("Missing required table '\(required)'.")
            }
            try validator.backup(to: stagedURL)
        }

        try wrapInvalidBackup(prefix: "Backup schema validation failed") {
            let stagedUserDB = try UserDatabase(path: stagedURL.path)
            try stagedUserDB.validateCoreTableSchemas()
            try stagedUserDB.exportBackup(to: validatedURL)
        }

        try db.restore(from: validatedURL, requiredTables: ["articles", "vocab_entries"])
        try ensureSchema()
        bumpArticlesVersion()
        bumpPreferencesVersion()
        bumpVocabVersion()
    }

    private func wrapInvalidBackup<T>(prefix: String, _ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch let error as ReadingCoreError {
            if case .invalidBackupFile = error { throw error }
            throw ReadingCoreError.invalidBackupFile("\(prefix): \(error.localizedDescription)")
        } catch {
            throw ReadingCoreError.invalidBackupFile("\(prefix): \(error.localizedDescription)")
        }
    }

    private func validateCoreTableSchemas() throws {
        _ = try db.query("SELECT \(Self.articleSelectColumns) FROM articles LIMIT 0;")
        _ = try db.query("SELECT \(Self.vocabSelectColumns) FROM vocab_entries LIMIT 0;")
        _ = try db.query("SELECT \(Self.translationSelectColumns) FROM sentence_translations LIMIT 0;")
        _ = try db.query("SELECT id, article_id, focus_index, lemma, pos, sense_zh, provider, model_id, updated_at, lang, match_kind, matched_def_index, fallback_phrase_display, fallback_phrase_lemma FROM contextual_word_senses LIMIT 0;")
        _ = try db.query("SELECT key, value, updated_at FROM preferences LIMIT 0;")
        _ = try db.query("SELECT id, article_id, decision_model, detected_json, cache_version, updated_at, lang FROM article_proper_noun_detections LIMIT 0;")
        _ = try db.query("SELECT id, article_id, chunk_start_index, chunk_end_index, phrases_json, provider, model_id, cache_version, updated_at, lang FROM article_phrase_cache LIMIT 0;")
        _ = try db.query("SELECT id, article_id, focus_index, token_index, pronoun_word, target_kind, target_focus_index, target_word_positions_json, target_text, summary_zh, provider, model_id, cache_version, updated_at, lang FROM article_coreference_cache LIMIT 0;")
    }
}
