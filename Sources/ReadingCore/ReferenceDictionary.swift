import Foundation

/// Read-only access to the bundled offline reference dictionary SQLite database.
public final class ReferenceDictionary: @unchecked Sendable {
    private let db: SQLiteDatabase
    private let decoder = JSONDecoder()

    public init(path: String) throws {
        self.db = try SQLiteDatabase(path: path, readOnly: true)
    }

    /// Initializes with an already-opened database (useful for in-memory test fixtures).
    public init(database: SQLiteDatabase) {
        self.db = database
    }

    /// Resolves any surface word form (e.g. "went", "reshaped", "Models") to its dictionary lemma
    /// and optional inflection label (e.g. "過去式").
    public func resolveSurfaceForm(_ surfaceForm: String) -> (lemma: String, inflectionLabel: String?) {
        let normalized = WordTokenizer.normalizeSurfaceWord(surfaceForm)
        guard !normalized.isEmpty else { return ("", nil) }

        if let resolved = resolveExactOrInflection(normalized) {
            return resolved
        }

        // Strip trailing possessive "'s" (e.g. "model's" -> "model")
        if normalized.hasSuffix("'s"), normalized.count > 2 {
            let base = String(normalized.dropLast(2))
            if let resolved = resolveExactOrInflection(base) {
                return resolved
            }
            return (base, nil)
        }

        return (normalized, nil)
    }

    /// Fetches the full dictionary entry including definitions, examples, inflections, and related words.
    public func entry(forLemma lemma: String) -> DictionaryEntry? {
        let key = lemma.lowercased()
        guard let rows = try? db.query(
            """
            SELECT lemma, ipa, primary_pos, zh_brief, definitions_json, examples_json, inflections_json, word_freq
            FROM entries
            WHERE lemma = ?
            LIMIT 1;
            """,
            bindings: [.text(key)]
        ), let row = rows.first else {
            return nil
        }

        let definitions = decodeJSON([DictionaryDefinition].self, from: row.text(4)) ?? []
        let examples = decodeJSON([DictionaryExample].self, from: row.text(5)) ?? []
        let inflections = decodeJSON([DictionaryInflection].self, from: row.text(6)) ?? []
        let related = relatedGroups(forLemma: key)

        return DictionaryEntry(
            lemma: row.text(0),
            ipa: row.text(1),
            primaryPos: row.text(2),
            zhBrief: row.text(3),
            definitions: definitions,
            examples: examples,
            inflections: inflections,
            wordFreq: row.double(7),
            relatedGroups: related
        )
    }

    /// Lightweight summary lookup for a lemma (`zhBrief` and `primaryPos`).
    public func briefSummary(forLemma lemma: String) -> (zhBrief: String, primaryPos: String)? {
        let key = lemma.lowercased()
        guard let rows = try? db.query(
            "SELECT zh_brief, primary_pos FROM entries WHERE lemma = ? LIMIT 1;",
            bindings: [.text(key)]
        ), let row = rows.first else {
            return nil
        }
        return (row.text(0), row.text(1))
    }

    /// Returns grouped related words for a lemma directly from the reference database.
    public func relatedGroups(forLemma lemma: String) -> RelatedWordGroups {
        let key = lemma.lowercased()
        guard let rows = try? db.query(
            """
            SELECT r.target_lemma, r.relation_type, e.zh_brief, e.primary_pos
            FROM relations r
            JOIN entries e ON e.lemma = r.target_lemma
            WHERE r.source_lemma = ?
            ORDER BY r.relation_type ASC, r.rank ASC, r.target_lemma ASC;
            """,
            bindings: [.text(key)]
        ) else {
            return RelatedWordGroups()
        }

        var posFamily: [RelatedWordItem] = []
        var synonyms: [RelatedWordItem] = []
        var confusables: [RelatedWordItem] = []

        for row in rows {
            let target = row.text(0)
            guard let type = RelationType(rawValue: row.text(1)) else { continue }
            let item = RelatedWordItem(
                lemma: target,
                english: target,
                zhBrief: row.text(2),
                pos: row.text(3),
                relationType: type
            )
            switch type {
            case .posFamily:
                posFamily.append(item)
            case .synonym:
                if synonyms.count < 3 {
                    synonyms.append(item)
                }
            case .confusable:
                if confusables.count < 3 {
                    confusables.append(item)
                }
            case .properCounterpart:
                break
            }
        }

        return RelatedWordGroups(
            posFamily: posFamily,
            synonyms: synonyms,
            confusables: confusables,
            properCounterparts: []
        )
    }

    /// Reads a value from the `metadata` table.
    public func metadata(forKey key: String) -> String? {
        guard let rows = try? db.query(
            "SELECT value FROM metadata WHERE key = ? LIMIT 1;",
            bindings: [.text(key)]
        ) else {
            return nil
        }
        return rows.first?.text(0)
    }

    /// Parses open-source dictionary attributions stored under metadata key `"licenses"`.
    public func licenses() -> [LicenseAttribution] {
        guard let raw = metadata(forKey: "licenses") else { return [] }
        return decodeJSON([LicenseAttribution].self, from: raw) ?? []
    }

    private func resolveExactOrInflection(_ lowercased: String) -> (lemma: String, inflectionLabel: String?)? {
        if let exactRows = try? db.query(
            "SELECT lemma FROM entries WHERE lemma = ? LIMIT 1;",
            bindings: [.text(lowercased)]
        ), let exact = exactRows.first {
            return (exact.text(0), nil)
        }

        if let inflRows = try? db.query(
            """
            SELECT i.lemma, i.form_label
            FROM inflections i
            LEFT JOIN entries e ON e.lemma = i.lemma
            WHERE i.form = ?
            ORDER BY COALESCE(e.word_freq, 0) DESC, i.lemma ASC
            LIMIT 1;
            """,
            bindings: [.text(lowercased)]
        ), let match = inflRows.first {
            let label = match.text(1)
            return (match.text(0), label.isEmpty ? nil : label)
        }

        return nil
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from raw: String) -> T? {
        guard let data = raw.data(using: .utf8) else { return nil }
        return try? decoder.decode(type, from: data)
    }
}
