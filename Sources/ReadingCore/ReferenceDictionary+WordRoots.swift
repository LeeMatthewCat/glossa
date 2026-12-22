import Foundation

// MARK: - Offline Word-Root Queries (Schema v2, ADR-0011)

extension ReferenceDictionary {
    /// Returns true only when all four Schema v2 word-root tables exist in this reference database.
    /// Legacy Schema v1 databases safely degrade to `false`.
    public var supportsWordRoots: Bool {
        if let cached = cacheLock.withLock({ cachedHasWordRootTables }) {
            return cached
        }
        let count = (try? db.query(
            """
            SELECT COUNT(*) FROM sqlite_master
            WHERE type = 'table' AND name IN ('roots', 'root_allomorphs', 'affixes', 'word_morphemes');
            """
        ).first)?.int(0) ?? 0
        let supported = (count == 4)
        cacheLock.withLock { cachedHasWordRootTables = supported }
        return supported
    }

    /// Returns true if the `affixes` table includes the Phase 6-1.5 `categories_zh_json` column.
    var affixesHasCategoriesColumn: Bool {
        if let cached = cacheLock.withLock({ cachedAffixesHasCategoriesColumn }) {
            return cached
        }
        guard supportsWordRoots else {
            cacheLock.withLock { cachedAffixesHasCategoriesColumn = false }
            return false
        }
        let rows = (try? db.query("PRAGMA table_info(affixes);")) ?? []
        let hasColumn = rows.contains { $0.text(1) == "categories_zh_json" }
        cacheLock.withLock { cachedAffixesHasCategoriesColumn = hasColumn }
        return hasColumn
    }

    /// Returns the offline word-root breakdown for `lemma`, or `nil` for `opaque_or_atomic`, missing words,
    /// or legacy databases without Schema v2 word-root tables.
    public func wordRootBreakdown(forLemma lemma: String) -> WordRootBreakdown? {
        let key = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty, supportsWordRoots else { return nil }

        if let cached = cacheLock.withLock({ wordRootBreakdownCache[key] }) {
            return cached
        }

        let breakdown = loadWordRootBreakdownUncached(forLemma: key)
        cacheLock.withLock {
            evictIfNeeded(&wordRootBreakdownCache)
            wordRootBreakdownCache[key] = breakdown
        }
        return breakdown
    }

    /// Fetches root metadata by `root_id` (cached).
    public func rootInfo(forRootId rootId: String) -> WordRootInfo? {
        let key = rootId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, supportsWordRoots else { return nil }

        if let cached = cacheLock.withLock({ rootInfoCache[key] }) {
            return cached
        }

        guard let row = try? db.query(
            """
            SELECT root_id, family_id, canonical_form, origin, core_meaning_zh,
                   all_meanings_zh_json, explanation_zh, meaning_en, etymology_note
            FROM roots WHERE root_id = ? LIMIT 1;
            """,
            bindings: [.text(key)]
        ).first else {
            cacheLock.withLock {
                evictIfNeeded(&rootInfoCache)
                rootInfoCache[key] = nil
            }
            return nil
        }

        let info = WordRootInfo(
            rootId: row.text(0),
            familyId: row.text(1),
            canonicalForm: row.text(2),
            origin: row.text(3),
            coreMeaningZh: row.text(4),
            allMeaningsZh: decodeJSON([String].self, from: row.text(5)) ?? [],
            explanationZh: row.text(6),
            meaningEn: row.text(7),
            etymologyNote: row.text(8)
        )
        cacheLock.withLock {
            evictIfNeeded(&rootInfoCache)
            rootInfoCache[key] = info
        }
        return info
    }

    /// Fetches affix metadata by `affix_id` (cached).
    /// Safely degrades `categoriesZh` to `[]` when reading older Schema v2 databases without `categories_zh_json`.
    public func affixInfo(forAffixId affixId: String) -> WordAffixInfo? {
        let key = affixId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, supportsWordRoots else { return nil }

        if let cached = cacheLock.withLock({ affixInfoCache[key] }) {
            return cached
        }

        let hasCategories = affixesHasCategoriesColumn
        let sql = hasCategories
            ? """
              SELECT affix_id, kind, canonical_form, surface_forms_json, origin,
                     core_meaning_zh, all_meanings_zh_json, explanation_zh, meaning_en, categories_zh_json
              FROM affixes WHERE affix_id = ? LIMIT 1;
              """
            : """
              SELECT affix_id, kind, canonical_form, surface_forms_json, origin,
                     core_meaning_zh, all_meanings_zh_json, explanation_zh, meaning_en
              FROM affixes WHERE affix_id = ? LIMIT 1;
              """

        guard let row = try? db.query(sql, bindings: [.text(key)]).first,
              let kind = WordAffixKind(rawValue: row.text(1)) else {
            cacheLock.withLock {
                evictIfNeeded(&affixInfoCache)
                affixInfoCache[key] = nil
            }
            return nil
        }

        let surfaceForms = decodeJSON([String].self, from: row.text(3)) ?? []
        let allMeanings = decodeJSON([String].self, from: row.text(6)) ?? []
        let categories = hasCategories ? (decodeJSON([String].self, from: row.text(9)) ?? []) : []

        let info = WordAffixInfo(
            affixId: row.text(0),
            kind: kind,
            canonicalForm: row.text(2),
            surfaceForms: surfaceForms,
            origin: row.text(4),
            categoriesZh: categories,
            coreMeaningZh: row.text(5),
            allMeaningsZh: allMeanings,
            explanationZh: row.text(7),
            meaningEn: row.text(8)
        )
        cacheLock.withLock {
            evictIfNeeded(&affixInfoCache)
            affixInfoCache[key] = info
        }
        return info
    }

    /// Returns all non-opaque dictionary words using `affixId` across all of its spelling variants,
    /// sorted by frequency descending then lemma ascending (cached).
    public func affixExamples(forAffixId affixId: String) -> [WordRootCognateRecord] {
        let key = affixId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, supportsWordRoots else { return [] }

        if let cached = cacheLock.withLock({ affixExamplesCache[key] }) {
            return cached
        }

        let rows = (try? db.query(
            """
            SELECT wm.lemma, e.primary_pos, e.zh_brief, e.word_freq, wm.classification
            FROM word_morphemes wm
            JOIN entries e ON e.lemma = wm.lemma
            WHERE wm.classification != 'opaque_or_atomic'
              AND EXISTS (
                  SELECT 1 FROM json_each(wm.segments_json)
                  WHERE json_extract(value, '$.morpheme_id') = ?
                    AND json_extract(value, '$.kind') IN ('prefix', 'suffix')
              )
            ORDER BY e.word_freq DESC, wm.lemma ASC;
            """,
            bindings: [.text(key)]
        )) ?? []

        let records = parseWordMorphemeRecords(from: rows)

        cacheLock.withLock {
            evictIfNeeded(&affixExamplesCache)
            affixExamplesCache[key] = records
        }
        return records
    }

    /// Fetches metadata (including active cognate count and representative sample lemmas) for a specific `allomorph_id`.
    public func rootAllomorph(forAllomorphId allomorphId: String) -> WordRootAllomorph? {
        let key = allomorphId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, supportsWordRoots else { return nil }

        if let cached = cacheLock.withLock({ allomorphMetaCache[key] }) {
            return cached
        }

        guard let row = try? db.query(
            """
            SELECT allomorph_id, root_id, family_id, surface_form, is_canonical, note_zh
            FROM root_allomorphs WHERE allomorph_id = ? LIMIT 1;
            """,
            bindings: [.text(key)]
        ).first else {
            cacheLock.withLock {
                evictIfNeeded(&allomorphMetaCache)
                allomorphMetaCache[key] = nil
            }
            return nil
        }

        let cognateRecords = cognates(forAllomorphId: key)
        let model = WordRootAllomorph(
            allomorphId: row.text(0),
            rootId: row.text(1),
            familyId: row.text(2),
            surfaceForm: row.text(3),
            isCanonical: row.int(4) != 0,
            noteZh: row.text(5),
            activeWordCount: cognateRecords.count,
            sampleLemmas: Array(cognateRecords.prefix(2).map(\.lemma))
        )
        cacheLock.withLock {
            evictIfNeeded(&allomorphMetaCache)
            allomorphMetaCache[key] = model
        }
        return model
    }

    /// Returns all non-opaque words sharing the exact same spelling allomorph (`allomorph_id`),
    /// sorted by frequency descending then lemma ascending (cached).
    public func cognates(forAllomorphId allomorphId: String) -> [WordRootCognateRecord] {
        let key = allomorphId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, supportsWordRoots else { return [] }

        if let cached = cacheLock.withLock({ allomorphCognatesCache[key] }) {
            return cached
        }

        let rows = (try? db.query(
            """
            SELECT wm.lemma, e.primary_pos, e.zh_brief, e.word_freq, wm.classification
            FROM word_morphemes wm
            JOIN entries e ON e.lemma = wm.lemma
            WHERE wm.classification != 'opaque_or_atomic'
              AND (
                  wm.primary_allomorph_id = ?
                  OR EXISTS (SELECT 1 FROM json_each(wm.allomorph_ids_json) WHERE value = ?)
              )
            ORDER BY e.word_freq DESC, wm.lemma ASC;
            """,
            bindings: [.text(key), .text(key)]
        )) ?? []

        let records = parseWordMorphemeRecords(from: rows)

        cacheLock.withLock {
            evictIfNeeded(&allomorphCognatesCache)
            allomorphCognatesCache[key] = records
        }
        return records
    }

    private func parseWordMorphemeRecords(from rows: [SQLiteRow]) -> [WordRootCognateRecord] {
        var seen: Set<String> = []
        var records: [WordRootCognateRecord] = []
        records.reserveCapacity(rows.count)
        for row in rows {
            let lemma = row.text(0).lowercased()
            guard seen.insert(lemma).inserted,
                  let classification = WordMorphemeClassification(rawValue: row.text(4)),
                  classification != .opaqueOrAtomic else { continue }
            records.append(
                WordRootCognateRecord(
                    lemma: lemma,
                    primaryPos: row.text(1),
                    zhBrief: row.text(2),
                    wordFreq: row.double(3),
                    classification: classification
                )
            )
        }
        return records
    }

    /// Returns all allomorphs in `familyId` that have at least one active (non-opaque) word in the dictionary,
    /// along with representative high-frequency sample lemmas.
    public func activeFamilyAllomorphs(forFamilyId familyId: String, maxSampleLemmas: Int = 2) -> [WordRootAllomorph] {
        let key = familyId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, supportsWordRoots else { return [] }

        if maxSampleLemmas == 2, let cached = cacheLock.withLock({ familyAllomorphsCache[key] }) {
            return cached
        }

        let rows = (try? db.query(
            """
            SELECT allomorph_id, root_id, family_id, surface_form, is_canonical, note_zh
            FROM root_allomorphs
            WHERE family_id = ?;
            """,
            bindings: [.text(key)]
        )) ?? []

        var active: [WordRootAllomorph] = []
        active.reserveCapacity(rows.count)
        for row in rows {
            let allomorphId = row.text(0)
            let cognateList = cognates(forAllomorphId: allomorphId)
            guard !cognateList.isEmpty else { continue }
            let sampleLimit = max(0, maxSampleLemmas)
            let item = WordRootAllomorph(
                allomorphId: allomorphId,
                rootId: row.text(1),
                familyId: row.text(2),
                surfaceForm: row.text(3),
                isCanonical: row.int(4) != 0,
                noteZh: row.text(5),
                activeWordCount: cognateList.count,
                sampleLemmas: Array(cognateList.prefix(sampleLimit).map(\.lemma))
            )
            active.append(item)
        }

        active.sort { lhs, rhs in
            if lhs.isCanonical != rhs.isCanonical { return lhs.isCanonical && !rhs.isCanonical }
            if lhs.activeWordCount != rhs.activeWordCount { return lhs.activeWordCount > rhs.activeWordCount }
            if lhs.surfaceForm != rhs.surfaceForm { return lhs.surfaceForm < rhs.surfaceForm }
            return lhs.allomorphId < rhs.allomorphId
        }

        if maxSampleLemmas == 2 {
            cacheLock.withLock {
                evictIfNeeded(&familyAllomorphsCache)
                familyAllomorphsCache[key] = active
                for item in active {
                    evictIfNeeded(&allomorphMetaCache)
                    allomorphMetaCache[item.allomorphId] = item
                }
            }
        }
        return active
    }

    /// Batch-checks which lemmas are classified as `free_root` (本身即字根) with in-memory caching and zero N+1 queries.
    public func freeRootLemmas(forLemmas lemmas: [String]) -> Set<String> {
        guard supportsWordRoots else { return [] }
        let unique = Array(Set(lemmas.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [] }

        var found: Set<String> = []
        var misses: [String] = []
        cacheLock.withLock {
            for key in unique {
                if let hit = freeRootCache[key] {
                    if hit { found.insert(key) }
                } else {
                    misses.append(key)
                }
            }
        }
        guard !misses.isEmpty else { return found }

        var queriedFound: Set<String> = []
        SQLiteDatabase.forEachChunk(misses, size: 250) { chunk, ph in
            if let rows = try? db.query(
                "SELECT lemma FROM word_morphemes WHERE classification = 'free_root' AND lemma IN (\(ph));",
                bindings: chunk.map(SQLiteValue.text)
            ) {
                for row in rows {
                    queriedFound.insert(row.text(0).lowercased())
                }
            }
        }

        cacheLock.withLock {
            evictIfNeeded(&freeRootCache, incoming: misses.count)
            for key in misses {
                let isFree = queriedFound.contains(key)
                freeRootCache[key] = isFree
                if isFree { found.insert(key) }
            }
        }
        return found
    }

    /// Returns the full offline catalog of active same-spelling root allomorphs (excluding affixes and
    /// allomorphs with zero non-opaque words), cached in memory to avoid N+1 queries.
    public func rootLibraryCatalog() -> [WordRootCatalogEntry] {
        guard supportsWordRoots else { return [] }
        if let cached = cacheLock.withLock({ rootLibraryCatalogCache }) {
            return cached
        }

        guard let rootRows = try? db.query(
            """
            SELECT ra.allomorph_id, ra.root_id, ra.family_id, ra.surface_form, ra.is_canonical, ra.note_zh,
                   r.canonical_form, r.origin, r.core_meaning_zh, r.all_meanings_zh_json,
                   r.explanation_zh, r.meaning_en, r.etymology_note
            FROM root_allomorphs ra
            JOIN roots r ON r.root_id = ra.root_id;
            """
        ), let wordRows = try? db.query(
            """
            SELECT wm.lemma, e.primary_pos, e.zh_brief, e.word_freq, wm.classification,
                   wm.primary_allomorph_id, wm.allomorph_ids_json
            FROM word_morphemes wm
            JOIN entries e ON e.lemma = wm.lemma
            WHERE wm.classification != 'opaque_or_atomic'
            ORDER BY e.word_freq DESC, wm.lemma ASC;
            """
        ) else {
            // Do not cache empty results on transient SQL failure.
            return []
        }

        var wordsByAllomorph: [String: [WordRootCognateRecord]] = [:]
        var seenPerAllomorph: [String: Set<String>] = [:]

        for row in wordRows {
            let lemma = row.text(0).lowercased()
            guard let classification = WordMorphemeClassification(rawValue: row.text(4)),
                  classification != .opaqueOrAtomic else { continue }
            let record = WordRootCognateRecord(
                lemma: lemma,
                primaryPos: row.text(1),
                zhBrief: row.text(2),
                wordFreq: row.double(3),
                classification: classification
            )

            var targetAllomorphs: [String] = []
            let primaryAllo = row.text(5).trimmingCharacters(in: .whitespacesAndNewlines)
            if !primaryAllo.isEmpty {
                targetAllomorphs.append(primaryAllo)
            }
            if let extraAllos = decodeJSON([String].self, from: row.text(6)) {
                for allo in extraAllos {
                    let trimmed = allo.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty, !targetAllomorphs.contains(trimmed) {
                        targetAllomorphs.append(trimmed)
                    }
                }
            }

            for alloId in targetAllomorphs {
                if seenPerAllomorph[alloId, default: []].insert(lemma).inserted {
                    wordsByAllomorph[alloId, default: []].append(record)
                }
            }
        }

        var catalog: [WordRootCatalogEntry] = []
        catalog.reserveCapacity(rootRows.count)
        var byId: [String: WordRootCatalogEntry] = [:]
        byId.reserveCapacity(rootRows.count)

        for row in rootRows {
            let allomorphId = row.text(0)
            guard let words = wordsByAllomorph[allomorphId], !words.isEmpty else { continue }

            let rootId = row.text(1)
            let familyId = row.text(2)
            let surfaceForm = row.text(3)
            let isCanonical = row.int(4) != 0
            let noteZh = row.text(5)

            let rootInfo = WordRootInfo(
                rootId: rootId,
                familyId: familyId,
                canonicalForm: row.text(6),
                origin: row.text(7),
                coreMeaningZh: row.text(8),
                allMeaningsZh: decodeJSON([String].self, from: row.text(9)) ?? [],
                explanationZh: row.text(10),
                meaningEn: row.text(11),
                etymologyNote: row.text(12)
            )
            let allomorph = WordRootAllomorph(
                allomorphId: allomorphId,
                rootId: rootId,
                familyId: familyId,
                surfaceForm: surfaceForm,
                isCanonical: isCanonical,
                noteZh: noteZh,
                activeWordCount: words.count,
                sampleLemmas: Array(words.prefix(2).map(\.lemma))
            )
            let entry = WordRootCatalogEntry(
                root: rootInfo,
                allomorph: allomorph,
                words: words
            )
            catalog.append(entry)
            byId[allomorphId] = entry
        }

        catalog.sort { lhs, rhs in
            WordRootLibraryPolicy.isHigherFrequencyOrder(
                lhsCommon: lhs.commonWordCount,
                lhsTotal: lhs.totalWordCount,
                lhsMaxFreq: lhs.maxWordFreq,
                lhsSurface: lhs.allomorph.surfaceForm,
                lhsId: lhs.allomorph.allomorphId,
                rhsCommon: rhs.commonWordCount,
                rhsTotal: rhs.totalWordCount,
                rhsMaxFreq: rhs.maxWordFreq,
                rhsSurface: rhs.allomorph.surfaceForm,
                rhsId: rhs.allomorph.allomorphId
            )
        }

        cacheLock.withLock {
            rootLibraryCatalogCache = catalog
            rootLibraryCatalogByIdCache = byId
        }
        return catalog
    }

    /// Returns the catalog entry for a specific active `allomorph_id`, or `nil` when missing or inactive.
    public func rootCatalogEntry(forAllomorphId allomorphId: String) -> WordRootCatalogEntry? {
        let key = allomorphId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, supportsWordRoots else { return nil }
        if let map = cacheLock.withLock({ rootLibraryCatalogByIdCache }) {
            return map[key]
        }
        _ = rootLibraryCatalog()
        return cacheLock.withLock { rootLibraryCatalogByIdCache?[key] }
    }

    // MARK: - Internal Breakdown Loader

    private func loadWordRootBreakdownUncached(forLemma key: String) -> WordRootBreakdown? {
        guard let row = try? db.query(
            """
            SELECT lemma, classification, segments_json, primary_root_id, primary_allomorph_id,
                   root_ids_json, allomorph_ids_json, bridge_zh
            FROM word_morphemes
            WHERE lemma = ?
            LIMIT 1;
            """,
            bindings: [.text(key)]
        ).first else {
            return nil
        }

        guard let classification = WordMorphemeClassification(rawValue: row.text(1)),
              classification != .opaqueOrAtomic else {
            return nil
        }

        let segments = decodeJSON([WordMorphemeSegment].self, from: row.text(2)) ?? []
        let primaryRootId = row.text(3)
        let primaryAllomorphId = row.text(4)
        let rootIds = decodeJSON([String].self, from: row.text(5)) ?? []
        let allomorphIds = decodeJSON([String].self, from: row.text(6)) ?? []
        let bridgeZh = row.text(7)

        guard !primaryRootId.isEmpty,
              !primaryAllomorphId.isEmpty,
              let primaryRoot = rootInfo(forRootId: primaryRootId) else {
            return nil
        }

        let primarySurface = allomorphSurfaceForm(forAllomorphId: primaryAllomorphId) ?? primaryRoot.canonicalForm

        var orderedRefs: [WordRootEntryRef] = []
        var seenPairs: Set<String> = []

        func appendRootRef(rootId: String, allomorphId: String) {
            guard !rootId.isEmpty, !allomorphId.isEmpty else { return }
            let pairKey = "\(rootId)#\(allomorphId)"
            guard seenPairs.insert(pairKey).inserted else { return }
            guard let info = rootInfo(forRootId: rootId) else { return }
            let surface = allomorphSurfaceForm(forAllomorphId: allomorphId) ?? info.canonicalForm
            orderedRefs.append(
                WordRootEntryRef(root: info, allomorphId: allomorphId, allomorphSurfaceForm: surface)
            )
        }

        // Preserve order of root segments in the word first.
        for seg in segments where seg.kind == .root {
            if let alloId = seg.allomorphId, !alloId.isEmpty {
                appendRootRef(rootId: seg.morphemeId, allomorphId: alloId)
            }
        }
        // Include any additional pairs declared in root_ids_json / allomorph_ids_json.
        for (idx, rId) in rootIds.enumerated() {
            let aId = idx < allomorphIds.count ? allomorphIds[idx] : rId
            appendRootRef(rootId: rId, allomorphId: aId)
        }
        // Guarantee primary root is present.
        appendRootRef(rootId: primaryRootId, allomorphId: primaryAllomorphId)

        return WordRootBreakdown(
            lemma: row.text(0).lowercased(),
            classification: classification,
            segments: segments,
            primaryRoot: primaryRoot,
            primaryAllomorphId: primaryAllomorphId,
            primaryAllomorphSurfaceForm: primarySurface,
            roots: orderedRefs,
            bridgeZh: bridgeZh
        )
    }

    private func allomorphSurfaceForm(forAllomorphId allomorphId: String) -> String? {
        if let cached = cacheLock.withLock({ allomorphMetaCache[allomorphId] }), let model = cached {
            return model.surfaceForm
        }
        return (try? db.query(
            "SELECT surface_form FROM root_allomorphs WHERE allomorph_id = ? LIMIT 1;",
            bindings: [.text(allomorphId)]
        ).first)?.text(0)
    }
}
