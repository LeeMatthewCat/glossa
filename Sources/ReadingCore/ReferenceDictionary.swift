import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

/// Read-only access to the bundled offline reference dictionary SQLite database.
public final class ReferenceDictionary: @unchecked Sendable {
    private let db: SQLiteDatabase
    private let decoder = JSONDecoder()
    private let cacheLock = NSLock()
    private var resolveCache: [String: (lemma: String, inflectionLabel: String?)] = [:]
    private var cachedPhraseSet: Set<String>? = nil
    #if canImport(NaturalLanguage)
    private let lemmaTagger = NLTagger(tagSchemes: [.lemma])
    #endif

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

        if let cached = cacheLock.withLock({ resolveCache[normalized] }) {
            return cached
        }

        let resolved = resolveSurfaceFormUncached(normalized)
        cacheLock.withLock {
            resolveCache[normalized] = resolved
        }
        return resolved
    }

    private func resolveSurfaceFormUncached(_ normalized: String) -> (lemma: String, inflectionLabel: String?) {
        if let resolved = resolveExactOrInflection(normalized) {
            return resolved
        }

        // Strip trailing possessive "'s" (e.g. "model's" -> "model")
        if normalized.hasSuffix("'s"), normalized.count > 2 {
            let base = String(normalized.dropLast(2))
            if let resolved = resolveExactOrInflection(base) {
                return resolved
            }
            if let nlResolved = resolveWithSystemLemmatizer(base) {
                return nlResolved
            }
            return (base, nil)
        }

        if let nlResolved = resolveWithSystemLemmatizer(normalized) {
            return nlResolved
        }

        return (normalized, nil)
    }

    private func resolveWithSystemLemmatizer(_ word: String) -> (lemma: String, inflectionLabel: String?)? {
        guard !word.contains(" "), !word.contains("-") else { return nil }
        #if canImport(NaturalLanguage)
        let candidate: String? = cacheLock.withLock {
            // Try bare word first, then light verb context if bare word stays unchanged.
            func tagLemma(_ text: String, targetRange: Range<String.Index>) -> String? {
                lemmaTagger.string = text
                lemmaTagger.setLanguage(.english, range: text.startIndex..<text.endIndex)
                let (tag, _) = lemmaTagger.tag(at: targetRange.lowerBound, unit: .word, scheme: .lemma)
                let raw = tag?.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return (raw?.isEmpty == false) ? raw : nil
            }
            if let bare = tagLemma(word, targetRange: word.startIndex..<word.endIndex), bare != word {
                return bare
            }
            let framed = "They \(word) it."
            if let range = framed.range(of: word),
               let contextual = tagLemma(framed, targetRange: range),
               contextual != word {
                return contextual
            }
            return nil
        }
        if let candidate, candidate != word, let resolved = resolveExactOrInflection(candidate) {
            let label = resolved.inflectionLabel ?? Self.inferInflectionLabel(surface: word, lemma: resolved.lemma)
            return (resolved.lemma, label)
        }
        #endif
        return nil
    }

    private static func inferInflectionLabel(surface: String, lemma: String) -> String {
        if surface.hasSuffix("ing") { return "現在分詞" }
        if surface.hasSuffix("ed") { return "過去式／過去分詞" }
        if surface.hasSuffix("er") && !lemma.hasSuffix("er") { return "比較級" }
        if surface.hasSuffix("est") && !lemma.hasSuffix("est") { return "最高級" }
        if surface.hasSuffix("s") { return "複數／第三人稱" }
        return "詞形變化"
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

    /// Returns true if the offline reference dictionary explicitly contains the multi-word phrase/idiom.
    public func containsPhrase(_ phrase: String) -> Bool {
        let key = phrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard key.contains(" ") else { return false }
        if let existing = cacheLock.withLock({ cachedPhraseSet }) {
            return existing.contains(key)
        }
        guard let rows = try? db.query("SELECT lemma FROM entries WHERE lemma LIKE '% %';") else {
            return false
        }
        var loaded: Set<String> = []
        loaded.reserveCapacity(rows.count)
        for row in rows {
            loaded.insert(row.text(0).lowercased())
        }
        cacheLock.withLock {
            cachedPhraseSet = loaded
        }
        return loaded.contains(key)
    }

    /// Returns base-lemma links for an independent-meaning inflected form (e.g. "building" -> "build").
    public func baseLemmaLinks(forSurfaceForm surfaceForm: String, excludingLemma: String) -> [InflectionBaseLink] {
        let form = WordTokenizer.normalizeSurfaceWord(surfaceForm)
        let excluded = excludingLemma.lowercased()
        guard !form.isEmpty, !form.contains(" "), form == excluded else { return [] }
        guard let rows = try? db.query(
            """
            SELECT i.lemma, i.form_label, e.primary_pos, e.zh_brief
            FROM inflections i
            JOIN entries e ON e.lemma = i.lemma
            WHERE i.form = ? AND i.lemma != ?
            ORDER BY e.word_freq DESC, i.lemma ASC
            LIMIT 1;
            """,
            bindings: [.text(form), .text(excluded)]
        ) else {
            return []
        }
        return rows.map { row in
            InflectionBaseLink(
                lemma: row.text(0),
                formLabel: row.text(1),
                primaryPos: row.text(2),
                zhBrief: row.text(3)
            )
        }
    }

    /// Lightweight word frequency lookup for a lemma (nil if absent from offline dictionary).
    public func wordFreq(forLemma lemma: String) -> Double? {
        let key = lemma.lowercased()
        guard let rows = try? db.query(
            "SELECT word_freq FROM entries WHERE lemma = ? LIMIT 1;",
            bindings: [.text(key)]
        ), let row = rows.first else {
            return nil
        }
        return row.double(0)
    }

    /// Batch word frequency lookup for a set of lemmas (missing lemmas are omitted).
    public func wordFreqs(forLemmas lemmas: [String]) -> [String: Double] {
        let unique = Array(Set(lemmas.map { $0.lowercased() }.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [:] }

        var result: [String: Double] = [:]
        result.reserveCapacity(unique.count)
        let chunkSize = 200
        var offset = 0
        while offset < unique.count {
            let end = min(offset + chunkSize, unique.count)
            let chunk = Array(unique[offset..<end])
            let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ", ")
            let bindings: [SQLiteValue] = chunk.map { .text($0) }
            if let rows = try? db.query(
                "SELECT lemma, word_freq FROM entries WHERE lemma IN (\(placeholders));",
                bindings: bindings
            ) {
                for row in rows {
                    result[row.text(0).lowercased()] = row.double(1)
                }
            }
            offset = end
        }
        return result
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

    /// Prefix search over offline reference entries ordered by exact match first, then word frequency (#27).
    public func searchEntries(prefix: String, limit: Int = 8) -> [(lemma: String, zhBrief: String, primaryPos: String)] {
        let normalized = prefix.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty, limit > 0 else { return [] }

        let rows: [SQLiteRow]?
        if let upperBound = Self.prefixUpperBound(normalized) {
            rows = try? db.query(
                """
                SELECT lemma, zh_brief, primary_pos
                FROM entries
                WHERE lemma >= ? AND lemma < ?
                ORDER BY CASE WHEN lemma = ? THEN 0 ELSE 1 END, word_freq DESC, lemma ASC
                LIMIT ?;
                """,
                bindings: [.text(normalized), .text(upperBound), .text(normalized), .int(limit)]
            )
        } else {
            rows = try? db.query(
                """
                SELECT lemma, zh_brief, primary_pos
                FROM entries
                WHERE lemma LIKE ?
                ORDER BY CASE WHEN lemma = ? THEN 0 ELSE 1 END, word_freq DESC, lemma ASC
                LIMIT ?;
                """,
                bindings: [.text("\(normalized)%"), .text(normalized), .int(limit)]
            )
        }
        return (rows ?? []).map { ($0.text(0), $0.text(1), $0.text(2)) }
    }

    private static func prefixUpperBound(_ prefix: String) -> String? {
        var scalars = Array(prefix.unicodeScalars)
        while let last = scalars.popLast() {
            if let next = UnicodeScalar(last.value + 1) {
                scalars.append(next)
                return String(String.UnicodeScalarView(scalars))
            }
        }
        return nil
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
