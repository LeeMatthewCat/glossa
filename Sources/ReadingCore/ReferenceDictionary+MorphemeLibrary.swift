import Foundation

// MARK: - Active Affix Library Catalog Queries (Phase 6-3, ADR-0013, #144)

extension ReferenceDictionary {
    /// Returns the full offline catalog of active affixes (only affixes with >= 1 non-opaque
    /// derivative word in `word_morphemes JOIN entries`), sorted by high-frequency derivative count.
    /// Cached in memory with zero N+1 SQL queries.
    public func affixLibraryCatalog(kind: WordAffixKind? = nil) -> [WordAffixCatalogEntry] {
        guard supportsWordRoots else { return [] }
        let fullCatalog: [WordAffixCatalogEntry]
        if let cached = cacheLock.withLock({ affixLibraryCatalogCache }) {
            fullCatalog = cached
        } else {
            fullCatalog = loadAffixLibraryCatalogUncached()
        }
        guard let kind else { return fullCatalog }
        return fullCatalog.filter { $0.affix.kind == kind }
    }

    /// Cached lookup for a single active affix catalog entry by `affixId`.
    public func affixCatalogEntry(forAffixId affixId: String) -> WordAffixCatalogEntry? {
        let key = affixId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, supportsWordRoots else { return nil }
        if let cachedMap = cacheLock.withLock({ affixLibraryCatalogByIdCache }) {
            return cachedMap[key]
        }
        _ = affixLibraryCatalog()
        return cacheLock.withLock({ affixLibraryCatalogByIdCache?[key] })
    }

    /// Resolves an active affix by either its `affixId`, canonical form, or any assimilated surface form
    /// (supports `morpheme:prefix:pre_in` and `morpheme:prefix:in-` origin reverse lookups).
    public func affixCatalogEntry(
        forIdentifierOrSpelling query: String,
        kind: WordAffixKind? = nil
    ) -> WordAffixCatalogEntry? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, supportsWordRoots else { return nil }
        if let direct = affixCatalogEntry(forAffixId: trimmed) {
            if kind == nil || direct.affix.kind == kind {
                return direct
            }
        }
        let lowerCore = trimmed.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        guard !lowerCore.isEmpty else { return nil }
        let candidates = affixLibraryCatalog(kind: kind)
        if let exactCanonical = candidates.first(where: {
            $0.affix.canonicalForm.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "-")) == lowerCore
        }) {
            return exactCanonical
        }
        return candidates.first { entry in
            entry.affix.surfaceForms.contains { form in
                form.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "-")) == lowerCore
            }
        }
    }

    private func loadAffixLibraryCatalogUncached() -> [WordAffixCatalogEntry] {
        let hasCategories = affixesHasCategoriesColumn
        let affixSQL = hasCategories
            ? """
              SELECT affix_id, kind, canonical_form, surface_forms_json, origin,
                     core_meaning_zh, all_meanings_zh_json, explanation_zh, meaning_en, categories_zh_json
              FROM affixes;
              """
            : """
              SELECT affix_id, kind, canonical_form, surface_forms_json, origin,
                     core_meaning_zh, all_meanings_zh_json, explanation_zh, meaning_en
              FROM affixes;
              """

        guard let affixRows = try? db.query(affixSQL),
              let wordRows = try? db.query(
                """
                SELECT wm.lemma, e.primary_pos, e.zh_brief, e.word_freq, wm.classification, wm.segments_json
                FROM word_morphemes wm
                JOIN entries e ON e.lemma = wm.lemma
                WHERE wm.classification != 'opaque_or_atomic'
                ORDER BY e.word_freq DESC, wm.lemma ASC;
                """
              ) else {
            return []
        }

        var wordsByAffixId: [String: [WordRootCognateRecord]] = [:]
        var seenPerAffixId: [String: Set<String>] = [:]

        for row in wordRows {
            let lemma = row.text(0).lowercased()
            guard let classification = WordMorphemeClassification(rawValue: row.text(4)),
                  classification != .opaqueOrAtomic,
                  let segments = decodeJSON([WordMorphemeSegment].self, from: row.text(5)) else {
                continue
            }

            let record = WordRootCognateRecord(
                lemma: lemma,
                primaryPos: row.text(1),
                zhBrief: row.text(2),
                wordFreq: row.double(3),
                classification: classification
            )

            for seg in segments where seg.kind == .prefix || seg.kind == .suffix {
                let affixId = seg.morphemeId.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !affixId.isEmpty else { continue }
                if seenPerAffixId[affixId, default: []].insert(lemma).inserted {
                    wordsByAffixId[affixId, default: []].append(record)
                }
            }
        }

        var catalog: [WordAffixCatalogEntry] = []
        catalog.reserveCapacity(affixRows.count)

        for row in affixRows {
            let affixId = row.text(0)
            guard let kind = WordAffixKind(rawValue: row.text(1)),
                  let words = wordsByAffixId[affixId],
                  !words.isEmpty else {
                continue
            }

            let surfaceForms = decodeJSON([String].self, from: row.text(3)) ?? []
            let allMeanings = decodeJSON([String].self, from: row.text(6)) ?? []
            let categories = hasCategories ? (decodeJSON([String].self, from: row.text(9)) ?? []) : []

            let info = WordAffixInfo(
                affixId: affixId,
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
            catalog.append(WordAffixCatalogEntry(affix: info, words: words))
        }

        catalog.sort { lhs, rhs in
            MorphemeCategoryPolicy.isHigherFrequencyAffixOrder(
                lhsHighFreq: lhs.highFreqWordCount,
                lhsTotal: lhs.totalWordCount,
                lhsMaxFreq: lhs.maxWordFreq,
                lhsCanonical: lhs.affix.canonicalForm,
                lhsId: lhs.affix.affixId,
                rhsHighFreq: rhs.highFreqWordCount,
                rhsTotal: rhs.totalWordCount,
                rhsMaxFreq: rhs.maxWordFreq,
                rhsCanonical: rhs.affix.canonicalForm,
                rhsId: rhs.affix.affixId
            )
        }

        var byId: [String: WordAffixCatalogEntry] = [:]
        byId.reserveCapacity(catalog.count)
        for item in catalog {
            byId[item.affix.affixId] = item
        }

        cacheLock.withLock {
            affixLibraryCatalogCache = catalog
            affixLibraryCatalogByIdCache = byId
        }
        return catalog
    }
}
