import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

/// Read-only access to the bundled offline reference dictionary SQLite database with in-memory caching and batch lookups.
public final class ReferenceDictionary: @unchecked Sendable {
    public struct BriefRecord: Sendable {
        public let zhBrief: String
        public let primaryPos: String
        public let definitions: [DictionaryDefinition]
    }

    let db: SQLiteDatabase
    let decoder = JSONDecoder()
    let cacheLock = NSLock()
    private var resolveCache: [String: (lemma: String, inflectionLabel: String?)] = [:]
    private var entryCache: [String: DictionaryEntry?] = [:]
    private var briefCache: [String: BriefRecord?] = [:]
    private var wordFreqCache: [String: Double?] = [:]
    private var relatedCache: [String: RelatedWordGroups] = [:]
    private var knownEntryCache: [String: Bool] = [:]
    private var cachedPhraseSet: Set<String>? = nil
    private var cachedCandidatePhraseSet: Set<String>? = nil
    private var cachedMaxPhraseWordCount: Int? = nil
    var cachedHasWordRootTables: Bool? = nil
    var cachedAffixesHasCategoriesColumn: Bool? = nil
    var wordRootBreakdownCache: [String: WordRootBreakdown?] = [:]
    var rootInfoCache: [String: WordRootInfo?] = [:]
    var affixInfoCache: [String: WordAffixInfo?] = [:]
    var affixExamplesCache: [String: [WordRootCognateRecord]] = [:]
    var allomorphCognatesCache: [String: [WordRootCognateRecord]] = [:]
    var familyAllomorphsCache: [String: [WordRootAllomorph]] = [:]
    var allomorphMetaCache: [String: WordRootAllomorph?] = [:]
    var freeRootCache: [String: Bool] = [:]
    var rootLibraryCatalogCache: [WordRootCatalogEntry]? = nil
    var rootLibraryCatalogByIdCache: [String: WordRootCatalogEntry]? = nil
    var affixLibraryCatalogCache: [WordAffixCatalogEntry]? = nil
    var affixLibraryCatalogByIdCache: [String: WordAffixCatalogEntry]? = nil
    var maxCacheEntries = 2_048
    private static let entryCacheCap = 256
    private static let briefCacheCap = 2_048
    private static let relatedCacheCap = 256
    var cacheCounts: (resolve: Int, entry: Int, brief: Int, wordFreq: Int, related: Int) {
        cacheLock.withLock {
            (resolveCache.count, entryCache.count, briefCache.count, wordFreqCache.count, relatedCache.count)
        }
    }
    #if canImport(NaturalLanguage)
    private let lemmaTagger = NLTagger(tagSchemes: [.lemma])
    #endif

    public init(path: String) throws {
        self.db = try SQLiteDatabase(path: path, readOnly: true)
    }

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
            evictIfNeeded(&resolveCache)
            resolveCache[normalized] = resolved
        }
        return resolved
    }

    /// Batch-resolves many normalized surface forms with chunked SQLite `IN (...)` queries before falling back to NLTagger.
    public func resolveSurfaceForms(_ surfaceForms: [String]) -> [String: (lemma: String, inflectionLabel: String?)] {
        var result: [String: (lemma: String, inflectionLabel: String?)] = [:]
        var uncached: [String] = []
        var seenUncached: Set<String> = []

        cacheLock.withLock {
            for raw in surfaceForms {
                let norm = WordTokenizer.normalizeSurfaceWord(raw)
                guard !norm.isEmpty else { continue }
                if let hit = resolveCache[norm] {
                    result[norm] = hit
                } else if seenUncached.insert(norm).inserted {
                    uncached.append(norm)
                }
            }
        }
        guard !uncached.isEmpty else { return result }

        // 1. Batch exact match in `entries`
        var remaining: [String] = []
        var exactHits: Set<String> = []
        SQLiteDatabase.forEachChunk(uncached, size: 250) { chunk, ph in
            if let rows = try? db.query("SELECT lemma FROM entries WHERE lemma IN (\(ph));", bindings: chunk.map(SQLiteValue.text)) {
                for row in rows { exactHits.insert(row.text(0).lowercased()) }
            }
        }
        var newlyResolved: [String: (lemma: String, inflectionLabel: String?)] = [:]
        for w in uncached {
            if exactHits.contains(w) {
                newlyResolved[w] = (w, nil)
            } else {
                remaining.append(w)
            }
        }

        // 2. Batch inflection match in `inflections`
        if !remaining.isEmpty {
            var inflBest: [String: (lemma: String, label: String?, freq: Double)] = [:]
            SQLiteDatabase.forEachChunk(remaining, size: 250) { chunk, ph in
                let sql = """
                    SELECT i.form, i.lemma, i.form_label, COALESCE(e.word_freq, 0)
                    FROM inflections i
                    LEFT JOIN entries e ON e.lemma = i.lemma
                    WHERE i.form IN (\(ph));
                    """
                if let rows = try? db.query(sql, bindings: chunk.map(SQLiteValue.text)) {
                    for row in rows {
                        let form = row.text(0).lowercased()
                        let lemma = row.text(1)
                        let rawLabel = row.text(2)
                        let label: String? = rawLabel.isEmpty ? nil : rawLabel
                        let freq = row.double(3)
                        if let existing = inflBest[form] {
                            if freq > existing.freq || (freq == existing.freq && lemma < existing.lemma) {
                                inflBest[form] = (lemma, label, freq)
                            }
                        } else {
                            inflBest[form] = (lemma, label, freq)
                        }
                    }
                }
            }
            var stillRemaining: [String] = []
            for w in remaining {
                if let hit = inflBest[w] {
                    newlyResolved[w] = (hit.lemma, hit.label)
                } else {
                    stillRemaining.append(w)
                }
            }
            // 3. Possessive + system lemmatizer fallback for remaining misses
            for w in stillRemaining {
                newlyResolved[w] = resolveAfterDirectMiss(w)
            }
        }

        cacheLock.withLock {
            evictIfNeeded(&resolveCache, incoming: newlyResolved.count)
            for (k, v) in newlyResolved {
                resolveCache[k] = v
                result[k] = v
            }
        }
        return result
    }

    private func resolveSurfaceFormUncached(_ normalized: String) -> (lemma: String, inflectionLabel: String?) {
        if let resolved = resolveExactOrInflection(normalized) { return resolved }
        return resolveAfterDirectMiss(normalized)
    }

    private func resolveAfterDirectMiss(_ normalized: String) -> (lemma: String, inflectionLabel: String?) {
        if normalized.hasSuffix("'s"), normalized.count > 2 {
            let base = String(normalized.dropLast(2))
            if let resolved = resolveExactOrInflection(base) { return resolved }
            if let nlResolved = resolveWithSystemLemmatizer(base) { return nlResolved }
            return (base, nil)
        }
        if let nlResolved = resolveWithSystemLemmatizer(normalized) { return nlResolved }
        return (normalized, nil)
    }

    private func resolveWithSystemLemmatizer(_ word: String) -> (lemma: String, inflectionLabel: String?)? {
        guard word.count > 1, !word.contains(" "), !word.contains("-"),
              !word.utf8.contains(where: { $0 >= 48 && $0 <= 57 }) else { return nil }
        #if canImport(NaturalLanguage)
        let candidate: String? = cacheLock.withLock {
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

    /// Fetches the full dictionary entry including definitions, examples, inflections, and related words (cached).
    public func entry(forLemma lemma: String) -> DictionaryEntry? {
        let key = lemma.lowercased()
        if let cached = cacheLock.withLock({ entryCache[key] }) {
            return cached
        }
        guard let row = try? db.query(
            """
            SELECT lemma, ipa, primary_pos, zh_brief, definitions_json, examples_json, inflections_json, word_freq
            FROM entries WHERE lemma = ? LIMIT 1;
            """,
            bindings: [.text(key)]
        ).first else {
            cacheLock.withLock {
                evictIfNeeded(&entryCache)
                entryCache[key] = nil
            }
            return nil
        }

        let related = relatedGroups(forLemma: key)
        let entry = mapEntry(row, related: related)
        cacheLock.withLock {
            evictIfNeeded(&entryCache, cap: Self.entryCacheCap)
            evictIfNeeded(&briefCache, cap: Self.briefCacheCap)
            evictIfNeeded(&wordFreqCache)
            entryCache[key] = entry
            briefCache[key] = BriefRecord(zhBrief: entry.zhBrief, primaryPos: entry.primaryPos, definitions: entry.definitions)
            wordFreqCache[key] = entry.wordFreq
        }
        return entry
    }

    /// Batch-fetches full dictionary entries with chunked `IN (...)` queries and populates the cache.
    public func entries(forLemmas lemmas: [String]) -> [String: DictionaryEntry] {
        let unique = Array(Set(lemmas.map { $0.lowercased() }.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [:] }
        var result: [String: DictionaryEntry] = [:]
        result.reserveCapacity(unique.count)
        var misses: [String] = []

        cacheLock.withLock {
            for k in unique {
                if let cached = entryCache[k] {
                    if let e = cached { result[k] = e }
                } else {
                    misses.append(k)
                }
            }
        }
        guard !misses.isEmpty else { return result }

        let relMap = relatedGroups(forLemmas: misses)
        var fetched: [String: DictionaryEntry] = [:]
        SQLiteDatabase.forEachChunk(misses) { chunk, ph in
            if let rows = try? db.query(
                """
                SELECT lemma, ipa, primary_pos, zh_brief, definitions_json, examples_json, inflections_json, word_freq
                FROM entries WHERE lemma IN (\(ph));
                """,
                bindings: chunk.map(SQLiteValue.text)
            ) {
                for row in rows {
                    let key = row.text(0).lowercased()
                    let entry = mapEntry(row, related: relMap[key] ?? RelatedWordGroups())
                    fetched[key] = entry
                }
            }
        }

        cacheLock.withLock {
            evictIfNeeded(&entryCache, incoming: misses.count, cap: Self.entryCacheCap)
            evictIfNeeded(&briefCache, incoming: fetched.count, cap: Self.briefCacheCap)
            evictIfNeeded(&wordFreqCache, incoming: fetched.count)
            for k in misses {
                if let e = fetched[k] {
                    entryCache[k] = e
                    briefCache[k] = BriefRecord(zhBrief: e.zhBrief, primaryPos: e.primaryPos, definitions: e.definitions)
                    wordFreqCache[k] = e.wordFreq
                    result[k] = e
                } else {
                    entryCache[k] = nil
                }
            }
        }
        return result
    }

    private func mapEntry(_ row: SQLiteRow, related: RelatedWordGroups) -> DictionaryEntry {
        DictionaryEntry(
            lemma: row.text(0),
            ipa: row.text(1),
            primaryPos: row.text(2),
            zhBrief: row.text(3),
            definitions: decodeJSON([DictionaryDefinition].self, from: row.text(4)) ?? [],
            examples: decodeJSON([DictionaryExample].self, from: row.text(5)) ?? [],
            inflections: decodeJSON([DictionaryInflection].self, from: row.text(6)) ?? [],
            wordFreq: row.double(7),
            relatedGroups: related
        )
    }

    /// Lightweight batch fetch for Vocab Library lists (avoids loading relations, examples, and inflections).
    public func briefRecords(forLemmas lemmas: [String], includeDefinitions: Bool = false) -> [String: BriefRecord] {
        let unique = Array(Set(lemmas.map { $0.lowercased() }.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [:] }
        var result: [String: BriefRecord] = [:]
        result.reserveCapacity(unique.count)
        var misses: [String] = []

        cacheLock.withLock {
            for k in unique {
                if let cached = briefCache[k] {
                    if let rec = cached {
                        if !includeDefinitions || !rec.definitions.isEmpty {
                            result[k] = rec
                        } else {
                            misses.append(k)
                        }
                    }
                } else {
                    misses.append(k)
                }
            }
        }
        guard !misses.isEmpty else { return result }

        var fetched: [String: BriefRecord] = [:]
        SQLiteDatabase.forEachChunk(misses) { chunk, ph in
            let sql = includeDefinitions
                ? "SELECT lemma, zh_brief, primary_pos, definitions_json FROM entries WHERE lemma IN (\(ph));"
                : "SELECT lemma, zh_brief, primary_pos, CASE WHEN zh_brief = '' THEN definitions_json ELSE '' END FROM entries WHERE lemma IN (\(ph));"
            if let rows = try? db.query(sql, bindings: chunk.map(SQLiteValue.text)) {
                for row in rows {
                    let key = row.text(0).lowercased()
                    let defsRaw = row.text(3)
                    let defs = defsRaw.isEmpty ? [] : (decodeJSON([DictionaryDefinition].self, from: defsRaw) ?? [])
                    fetched[key] = BriefRecord(zhBrief: row.text(1), primaryPos: row.text(2), definitions: defs)
                }
            }
        }

        cacheLock.withLock {
            evictIfNeeded(&briefCache, incoming: misses.count, cap: Self.briefCacheCap)
            for k in misses {
                if let rec = fetched[k] {
                    briefCache[k] = rec
                    result[k] = rec
                } else {
                    briefCache[k] = nil
                }
            }
        }
        return result
    }

    public func containsEntry(forLemma lemma: String) -> Bool {
        let key = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return false }
        if let hit = cacheLock.withLock({ knownEntryCache[key] }) {
            return hit
        }
        if let cachedEntry = cacheLock.withLock({ entryCache[key] }) {
            let exists = cachedEntry != nil
            cacheLock.withLock {
                evictIfNeeded(&knownEntryCache)
                knownEntryCache[key] = exists
            }
            return exists
        }
        let exists = ((try? db.query("SELECT 1 FROM entries WHERE lemma = ? LIMIT 1;", bindings: [.text(key)]).first) != nil)
        cacheLock.withLock {
            evictIfNeeded(&knownEntryCache)
            knownEntryCache[key] = exists
        }
        return exists
    }

    public func containsEntries(forLemmas lemmas: [String]) -> Set<String> {
        let unique = Array(Set(lemmas.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [] }
        var found: Set<String> = []
        var misses: [String] = []
        cacheLock.withLock {
            for key in unique {
                if let hit = knownEntryCache[key] {
                    if hit { found.insert(key) }
                } else if let cachedEntry = entryCache[key] {
                    let exists = cachedEntry != nil
                    knownEntryCache[key] = exists
                    if exists { found.insert(key) }
                } else {
                    misses.append(key)
                }
            }
        }
        guard !misses.isEmpty else { return found }

        var queriedFound: Set<String> = []
        SQLiteDatabase.forEachChunk(misses, size: 250) { chunk, ph in
            if let rows = try? db.query("SELECT lemma FROM entries WHERE lemma IN (\(ph));", bindings: chunk.map(SQLiteValue.text)) {
                for row in rows {
                    queriedFound.insert(row.text(0).lowercased())
                }
            }
        }
        cacheLock.withLock {
            evictIfNeeded(&knownEntryCache, incoming: misses.count)
            for key in misses {
                let exists = queriedFound.contains(key)
                knownEntryCache[key] = exists
                if exists { found.insert(key) }
            }
        }
        return found
    }

    private static let minimalFunctionWords: Set<String> = [
        "a", "an", "the",
        "to", "of", "in", "on", "at", "for", "with", "by", "from", "as",
        "it", "its", "this", "that", "these", "those",
        "you", "your", "he", "him", "his", "she", "her", "we", "us", "our", "they", "them", "their", "i", "me", "my",
        "and", "or", "but", "if", "so", "not", "no",
        "is", "am", "are", "was", "were", "be", "been", "being"
    ]

    private static let placeholderPhraseWords: Set<String> = [
        "one's", "someone's", "someone", "something", "somebody", "oneself"
    ]

    private func loadRawPhraseSetIfNeeded() -> Set<String> {
        if let existing = cacheLock.withLock({ cachedPhraseSet }) {
            return existing
        }
        guard let rows = try? db.query("SELECT lemma FROM entries WHERE lemma LIKE '% %';") else {
            return []
        }
        var loaded: Set<String> = []
        loaded.reserveCapacity(rows.count)
        for row in rows { loaded.insert(row.text(0).lowercased()) }
        cacheLock.withLock { cachedPhraseSet = loaded }
        return loaded
    }

    private func loadCandidatePhrasesIfNeeded() -> (set: Set<String>, maxWordCount: Int) {
        if let hit = cacheLock.withLock({ () -> (Set<String>, Int)? in
            guard let set = cachedCandidatePhraseSet, let maxWords = cachedMaxPhraseWordCount else { return nil }
            return (set, maxWords)
        }) {
            return hit
        }

        let rawPhrases = loadRawPhraseSetIfNeeded()
        var filtered: Set<String> = []
        filtered.reserveCapacity(rawPhrases.count)
        var computedMax = 0

        for raw in rawPhrases {
            let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !key.contains("..."), !key.contains("…") else { continue }
            let words = key.split(whereSeparator: \.isWhitespace).map {
                WordTokenizer.normalizeSurfaceWord(String($0))
            }
            guard words.count >= 2 else { continue }
            if words.contains(where: { word in
                let stripped = word.trimmingCharacters(in: CharacterSet(charactersIn: "()[]{}.,;:!?\""))
                return Self.placeholderPhraseWords.contains(word) || Self.placeholderPhraseWords.contains(stripped)
            }) {
                continue
            }
            if words.count == 2 && words.allSatisfy({ Self.minimalFunctionWords.contains($0) }) {
                continue
            }
            filtered.insert(words.joined(separator: " "))
            if words.count > computedMax {
                computedMax = words.count
            }
        }

        let boundedMax = min(6, computedMax)
        cacheLock.withLock {
            cachedCandidatePhraseSet = filtered
            cachedMaxPhraseWordCount = boundedMax
        }
        return (filtered, boundedMax)
    }

    /// Cached clean multi-word phrases for 0ms Layer 1 offline matching,
    /// filtering out pure 2-word function-word bigrams and placeholder dictionary lemmas.
    public func candidatePhraseSet() -> Set<String> {
        loadCandidatePhrasesIfNeeded().set
    }

    /// Cached bounded max word count across `candidatePhraseSet()` for fast n-gram scanning.
    public var maxPhraseWordCount: Int {
        loadCandidatePhrasesIfNeeded().maxWordCount
    }

    public func containsPhrase(_ phrase: String) -> Bool {
        let key = phrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard key.contains(" ") else { return false }
        return loadRawPhraseSetIfNeeded().contains(key)
    }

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
        ) else { return [] }
        return rows.map {
            InflectionBaseLink(lemma: $0.text(0), formLabel: $0.text(1), primaryPos: $0.text(2), zhBrief: $0.text(3))
        }
    }

    /// Batch-looks up all base lemmas registered in `inflections` for the given surface forms
    /// (hits `idx_inflections_form`, chunked by 250). Handles possessive `'s` / `’s` via
    /// `WordTokenizer.normalizeSurfaceWord` and returns `[:]` safely if empty or table is absent.
    public func inflectionBaseLemmas(forSurfaceForms surfaceForms: [String]) -> [String: [String]] {
        var seenNorms: Set<String> = []
        var queryForms: [String] = []
        var seenQueryForms: Set<String> = []
        var queryToOriginals: [String: [String]] = [:]

        for raw in surfaceForms {
            let norm = WordTokenizer.normalizeSurfaceWord(raw)
            guard !norm.isEmpty, !norm.contains(" "), seenNorms.insert(norm).inserted else { continue }
            if seenQueryForms.insert(norm).inserted {
                queryForms.append(norm)
            }
            queryToOriginals[norm, default: []].append(norm)

            if norm.hasSuffix("'s"), norm.count > 2 {
                let base = String(norm.dropLast(2))
                if !base.isEmpty {
                    if seenQueryForms.insert(base).inserted {
                        queryForms.append(base)
                    }
                    queryToOriginals[base, default: []].append(norm)
                }
            }
        }
        guard !queryForms.isEmpty else { return [:] }

        var setsBySurface: [String: Set<String>] = [:]
        SQLiteDatabase.forEachChunk(queryForms, size: 250) { chunk, ph in
            let sql = "SELECT form, lemma FROM inflections WHERE form IN (\(ph));"
            guard let rows = try? db.query(sql, bindings: chunk.map(SQLiteValue.text)) else { return }
            for row in rows {
                let form = row.text(0).lowercased()
                let lemma = row.text(1).lowercased()
                guard !lemma.isEmpty, let originals = queryToOriginals[form] else { continue }
                for orig in originals where lemma != orig {
                    setsBySurface[orig, default: []].insert(lemma)
                }
            }
        }
        return setsBySurface.mapValues { $0.sorted() }
    }

    public func wordFreq(forLemma lemma: String) -> Double? {
        let key = lemma.lowercased()
        if let cached = cacheLock.withLock({ wordFreqCache[key] }) { return cached }
        let val = (try? db.query("SELECT word_freq FROM entries WHERE lemma = ? LIMIT 1;", bindings: [.text(key)]).first)?.double(0)
        cacheLock.withLock {
            evictIfNeeded(&wordFreqCache)
            wordFreqCache[key] = val
        }
        return val
    }

    public func wordFreqs(forLemmas lemmas: [String]) -> [String: Double] {
        let unique = Array(Set(lemmas.map { $0.lowercased() }.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [:] }
        var result: [String: Double] = [:]
        result.reserveCapacity(unique.count)
        var misses: [String] = []
        cacheLock.withLock {
            for k in unique {
                if let cached = wordFreqCache[k] {
                    if let f = cached { result[k] = f }
                } else {
                    misses.append(k)
                }
            }
        }
        guard !misses.isEmpty else { return result }
        var fetched: [String: Double] = [:]
        SQLiteDatabase.forEachChunk(misses) { chunk, ph in
            if let rows = try? db.query("SELECT lemma, word_freq FROM entries WHERE lemma IN (\(ph));", bindings: chunk.map(SQLiteValue.text)) {
                for row in rows { fetched[row.text(0).lowercased()] = row.double(1) }
            }
        }
        cacheLock.withLock {
            evictIfNeeded(&wordFreqCache, incoming: misses.count)
            for k in misses {
                wordFreqCache[k] = fetched[k]
                if let f = fetched[k] { result[k] = f }
            }
        }
        return result
    }

    public func briefSummary(forLemma lemma: String) -> (zhBrief: String, primaryPos: String)? {
        let key = lemma.lowercased()
        if let cached = cacheLock.withLock({ briefCache[key] }) {
            return cached.map { ($0.zhBrief, $0.primaryPos) }
        }
        guard let row = try? db.query("SELECT zh_brief, primary_pos FROM entries WHERE lemma = ? LIMIT 1;", bindings: [.text(key)]).first else {
            cacheLock.withLock {
                evictIfNeeded(&briefCache, cap: Self.briefCacheCap)
                briefCache[key] = nil
            }
            return nil
        }
        let rec = BriefRecord(zhBrief: row.text(0), primaryPos: row.text(1), definitions: [])
        cacheLock.withLock {
            evictIfNeeded(&briefCache, cap: Self.briefCacheCap)
            briefCache[key] = rec
        }
        return (rec.zhBrief, rec.primaryPos)
    }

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

    public func relatedGroups(forLemma lemma: String) -> RelatedWordGroups {
        let key = lemma.lowercased()
        if let cached = cacheLock.withLock({ relatedCache[key] }) { return cached }
        let groups = relatedGroups(forLemmas: [key])[key] ?? RelatedWordGroups()
        return groups
    }

    private func relatedGroups(forLemmas lemmas: [String]) -> [String: RelatedWordGroups] {
        let unique = Array(Set(lemmas.map { $0.lowercased() }.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [:] }
        var result: [String: RelatedWordGroups] = [:]
        var misses: [String] = []
        cacheLock.withLock {
            for k in unique {
                if let cached = relatedCache[k] { result[k] = cached } else { misses.append(k) }
            }
        }
        guard !misses.isEmpty else { return result }

        var buckets: [String: (pos: [RelatedWordItem], syn: [RelatedWordItem], conf: [RelatedWordItem])] = [:]
        SQLiteDatabase.forEachChunk(misses) { chunk, ph in
            if let rows = try? db.query(
                """
                SELECT r.source_lemma, r.target_lemma, r.relation_type, e.zh_brief, e.primary_pos
                FROM relations r
                JOIN entries e ON e.lemma = r.target_lemma
                WHERE r.source_lemma IN (\(ph))
                ORDER BY r.source_lemma ASC, r.relation_type ASC, r.rank ASC, r.target_lemma ASC;
                """,
                bindings: chunk.map(SQLiteValue.text)
            ) {
                for row in rows {
                    let source = row.text(0).lowercased()
                    let target = row.text(1)
                    guard let type = RelationType(rawValue: row.text(2)) else { continue }
                    let item = RelatedWordItem(lemma: target, english: target, zhBrief: row.text(3), pos: row.text(4), relationType: type)
                    var b = buckets[source] ?? ([], [], [])
                    switch type {
                    case .posFamily: b.pos.append(item)
                    case .synonym: if b.syn.count < 3 { b.syn.append(item) }
                    case .confusable: if b.conf.count < 3 { b.conf.append(item) }
                    case .properCounterpart: break
                    }
                    buckets[source] = b
                }
            }
        }

        cacheLock.withLock {
            evictIfNeeded(&relatedCache, incoming: misses.count, cap: Self.relatedCacheCap)
            for k in misses {
                let b = buckets[k]
                let g = RelatedWordGroups(posFamily: b?.pos ?? [], synonyms: b?.syn ?? [], confusables: b?.conf ?? [], properCounterparts: [])
                relatedCache[k] = g
                result[k] = g
            }
        }
        return result
    }

    public func metadata(forKey key: String) -> String? {
        (try? db.query("SELECT value FROM metadata WHERE key = ? LIMIT 1;", bindings: [.text(key)]).first)?.text(0)
    }

    public func licenses() -> [LicenseAttribution] {
        guard let raw = metadata(forKey: "licenses") else { return [] }
        return decodeJSON([LicenseAttribution].self, from: raw) ?? []
    }

    private func resolveExactOrInflection(_ lowercased: String) -> (lemma: String, inflectionLabel: String?)? {
        if let exact = try? db.query("SELECT lemma FROM entries WHERE lemma = ? LIMIT 1;", bindings: [.text(lowercased)]).first {
            return (exact.text(0), nil)
        }
        if let match = try? db.query(
            """
            SELECT i.lemma, i.form_label
            FROM inflections i
            LEFT JOIN entries e ON e.lemma = i.lemma
            WHERE i.form = ?
            ORDER BY COALESCE(e.word_freq, 0) DESC, i.lemma ASC
            LIMIT 1;
            """,
            bindings: [.text(lowercased)]
        ).first {
            let label = match.text(1)
            return (match.text(0), label.isEmpty ? nil : label)
        }
        return nil
    }

    public func trimCaches() {
        cacheLock.withLock {
            resolveCache.removeAll(keepingCapacity: false)
            entryCache.removeAll(keepingCapacity: false)
            briefCache.removeAll(keepingCapacity: false)
            wordFreqCache.removeAll(keepingCapacity: false)
            relatedCache.removeAll(keepingCapacity: false)
            knownEntryCache.removeAll(keepingCapacity: false)
            cachedPhraseSet = nil
            cachedCandidatePhraseSet = nil
            cachedMaxPhraseWordCount = nil
            wordRootBreakdownCache.removeAll(keepingCapacity: false)
            rootInfoCache.removeAll(keepingCapacity: false)
            affixInfoCache.removeAll(keepingCapacity: false)
            affixExamplesCache.removeAll(keepingCapacity: false)
            allomorphCognatesCache.removeAll(keepingCapacity: false)
            familyAllomorphsCache.removeAll(keepingCapacity: false)
            allomorphMetaCache.removeAll(keepingCapacity: false)
            freeRootCache.removeAll(keepingCapacity: false)
            rootLibraryCatalogCache = nil
            rootLibraryCatalogByIdCache = nil
        }
        db.shrinkMemory()
    }

    func evictIfNeeded<V>(_ cache: inout [String: V], incoming: Int = 1, cap: Int? = nil) {
        let limit = min(maxCacheEntries, cap ?? maxCacheEntries)
        if cache.count + incoming > limit {
            cache.removeAll(keepingCapacity: false)
        }
    }

    func decodeJSON<T: Decodable>(_ type: T.Type, from raw: String) -> T? {
        guard !raw.isEmpty, let data = raw.data(using: .utf8) else { return nil }
        return try? decoder.decode(type, from: data)
    }
}
