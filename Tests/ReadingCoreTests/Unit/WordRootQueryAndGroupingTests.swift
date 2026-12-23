import Foundation
import XCTest
@testable import ReadingCore

/// Phase 6-1.1 (#128): ReadingCore 離線字根查詢模型、同拼法同字根詞與單字庫分組排序單元測試。
final class WordRootQueryAndGroupingTests: XCTestCase {

    // MARK: - Helpers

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
            domain: "WordRootQueryAndGroupingTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate data/sample_reference.sqlite"]
        )
    }

    private func makeSampleV2Service() throws -> ReadingService {
        let refPath = try resolveSampleReferenceDBPath()
        let userDB = try UserDatabase(path: ":memory:")
        let refDict = try ReferenceDictionary(path: refPath)
        return ReadingService(userDB: userDB, referenceDictionary: refDict)
    }

    // MARK: - 1. Decomposable & Multi-Root Breakdown

    func testDecomposableAndMultiRootWordsReturnCompleteBreakdown() throws {
        let service = try makeSampleV2Service()

        // Single-root decomposable: reject = re- + ject
        let reject = try XCTUnwrap(service.wordRootBreakdown(forLemma: "reject"))
        XCTAssertEqual(reject.lemma, "reject")
        XCTAssertEqual(reject.classification, .decomposable)
        XCTAssertFalse(reject.isFreeRoot)
        XCTAssertFalse(reject.hasMultipleRoots)
        XCTAssertEqual(reject.primaryRoot.rootId, "ject")
        XCTAssertEqual(reject.primaryRoot.originDisplayZh, "拉丁語")
        XCTAssertEqual(reject.primaryAllomorphId, "ject")
        XCTAssertEqual(reject.primaryAllomorphSurfaceForm, "ject")
        XCTAssertEqual(reject.segments.count, 2)
        XCTAssertEqual(reject.segments[0].kind, .prefix)
        XCTAssertEqual(reject.segments[0].surface, "re-")
        XCTAssertEqual(reject.segments[1].kind, .root)
        XCTAssertEqual(reject.segments[1].surface, "ject")
        XCTAssertFalse(reject.segments[0].meaningZh.isEmpty)
        XCTAssertFalse(reject.segments[1].meaningZh.isEmpty)
        XCTAssertFalse(reject.bridgeZh.isEmpty)

        // Multi-root compound: autobiography = auto + bio + graph
        let autoBio = try XCTUnwrap(service.wordRootBreakdown(forLemma: "autobiography"))
        XCTAssertEqual(autoBio.classification, .decomposable)
        XCTAssertTrue(autoBio.hasMultipleRoots)
        XCTAssertEqual(autoBio.primaryRoot.rootId, "graph")
        XCTAssertEqual(autoBio.roots.map(\.root.rootId), ["auto", "bio", "graph"])
        XCTAssertEqual(autoBio.roots.map(\.allomorphId), ["auto", "bio", "graph"])
        XCTAssertFalse(autoBio.bridgeZh.isEmpty)

        // Polysemous prefix contrast: return (re- = 向後/回到) vs rewrite (re- = 再次)
        let ret = try XCTUnwrap(service.wordRootBreakdown(forLemma: "return"))
        let rew = try XCTUnwrap(service.wordRootBreakdown(forLemma: "rewrite"))
        XCTAssertNotEqual(ret.segments.first?.meaningZh, rew.segments.first?.meaningZh)
    }

    // MARK: - 2. Free Root Classification & Cognates

    func testFreeRootWordsAreMarkedAndCanExpandSameSpellingCognates() throws {
        let service = try makeSampleV2Service()

        for lemma in ["port", "act", "press", "form"] {
            let breakdown = try XCTUnwrap(service.wordRootBreakdown(forLemma: lemma), "Expected free_root breakdown for \(lemma)")
            XCTAssertEqual(breakdown.classification, .freeRoot)
            XCTAssertTrue(breakdown.isFreeRoot)
            XCTAssertFalse(breakdown.primaryRoot.coreMeaningZh.isEmpty)
            XCTAssertFalse(breakdown.bridgeZh.isEmpty)
        }

        let port = try XCTUnwrap(service.wordRootBreakdown(forLemma: "port"))
        XCTAssertEqual(port.primaryRoot.originChipDisplayZh, "拉丁語 portare")
        let portGroup = try XCTUnwrap(service.wordRootCognateGroup(forAllomorphId: port.primaryAllomorphId, excludingLemma: "port"))
        let dictLemmas = Set(portGroup.dictionaryCognates.map(\.lemma))
        XCTAssertTrue(dictLemmas.isSuperset(of: ["transport", "export", "import"]))
        XCTAssertFalse(dictLemmas.contains("port"))
    }

    // MARK: - 3. Opaque / Atomic / Unknown & Legacy Schema v1 Graceful Degradation

    func testOpaqueUnknownAndLegacySchemaV1SafelyDegradeWithoutErrors() throws {
        let v2Service = try makeSampleV2Service()
        XCTAssertNil(v2Service.wordRootBreakdown(forLemma: "understand"))
        XCTAssertNil(v2Service.wordRootBreakdown(forLemma: "carpet"))
        XCTAssertNil(v2Service.wordRootBreakdown(forLemma: "cat"))
        XCTAssertNil(v2Service.wordRootBreakdown(forLemma: "nonexistent_word_xyz"))
        XCTAssertNil(try v2Service.wordRootCognateGroup(forAllomorphId: "nonexistent_allomorph"))

        // Legacy schema v1 in-memory reference database (no roots/root_allomorphs/affixes/word_morphemes tables)
        let legacyService = try TestFixtureBuilder.makeInMemoryService()
        XCTAssertNil(legacyService.wordRootBreakdown(forLemma: "reject"))
        XCTAssertNil(legacyService.wordRootBreakdown(forLemma: "port"))
        XCTAssertNil(try legacyService.wordRootCognateGroup(forAllomorphId: "ject"))
        XCTAssertTrue(legacyService.freeRootLemmas(in: ["port", "act", "press"]).isEmpty)
    }

    // MARK: - 4. Same-Spelling Grouping, Active Family Allomorphs & Homograph Isolation

    func testSameSpellingCognatesActiveVariantsAndHomographIsolation() throws {
        let service = try makeSampleV2Service()

        // ject family has active allomorphs: ject, jac (adjacent), jet (jet)
        let jectGroup = try XCTUnwrap(service.wordRootCognateGroup(forAllomorphId: "ject", excludingLemma: "reject"))
        let jectLemmas = Set(jectGroup.dictionaryCognates.map(\.lemma))
        XCTAssertEqual(jectLemmas, Set(["project", "inject", "eject"]))
        XCTAssertFalse(jectLemmas.contains("adjacent"), "jac variant must not mix into ject same-spelling list")
        XCTAssertFalse(jectLemmas.contains("jet"), "jet variant must not mix into ject same-spelling list")

        XCTAssertTrue(jectGroup.hasOtherActiveAllomorphs)
        let variantIds = jectGroup.familyAllomorphs.map(\.allomorphId)
        XCTAssertEqual(variantIds.first, "ject", "Canonical allomorph should come first")
        XCTAssertEqual(Set(variantIds), Set(["ject", "jac", "jet"]))
        let jacVariant = try XCTUnwrap(jectGroup.familyAllomorphs.first(where: { $0.allomorphId == "jac" }))
        XCTAssertEqual(jacVariant.sampleLemmas, ["adjacent"])

        // Switching to `jac` shows `adjacent`
        let jacGroup = try XCTUnwrap(service.wordRootCognateGroup(forAllomorphId: "jac", excludingLemma: "reject"))
        XCTAssertEqual(jacGroup.dictionaryCognates.map(\.lemma), ["adjacent"])

        // Inactive allomorphs (e.g., `ag` in fam_act with 0 active words in sample DB) must be filtered out
        let actGroup = try XCTUnwrap(service.wordRootCognateGroup(forAllomorphId: "act", excludingLemma: "act"))
        XCTAssertEqual(actGroup.familyAllomorphs.map(\.allomorphId), ["act"])
        XCTAssertFalse(actGroup.hasOtherActiveAllomorphs)

        // Homograph isolation: ped_foot (pedal) vs ped_child (pediatric)
        let pedal = try XCTUnwrap(service.wordRootBreakdown(forLemma: "pedal"))
        let pediatric = try XCTUnwrap(service.wordRootBreakdown(forLemma: "pediatric"))
        XCTAssertEqual(pedal.primaryRoot.rootId, "ped_foot")
        XCTAssertEqual(pediatric.primaryRoot.rootId, "ped_child")
        XCTAssertNotEqual(pedal.primaryRoot.familyId, pediatric.primaryRoot.familyId)

        let pedFootGroup = try XCTUnwrap(service.wordRootCognateGroup(forAllomorphId: pedal.primaryAllomorphId))
        XCTAssertFalse(pedFootGroup.dictionaryCognates.map(\.lemma).contains("pediatric"))
        XCTAssertFalse(pedFootGroup.familyAllomorphs.map(\.allomorphId).contains("ped_child"))
    }

    // MARK: - 5. Vocab Cross-Reference, Familiarity Sorting & Exclusions

    func testCognateGroupCrossReferencesUserVocabSortsByFamiliarityAndExcludesSelfAndIgnored() throws {
        let service = try makeSampleV2Service()

        // Seed user vocab across different familiarities + ignored for `ject` & `port`
        // For `ject` words: project, reject, inject, eject
        _ = try service.setFamiliarity(lemma: "eject", familiarity: .mastered)
        _ = try service.setFamiliarity(lemma: "inject", familiarity: .learning)
        _ = try service.setFamiliarity(lemma: "project", familiarity: .unknown)
        // Viewing `reject` itself -> `reject` must be excluded even if collected
        _ = try service.setFamiliarity(lemma: "reject", familiarity: .mastered)

        let jectGroup = try XCTUnwrap(service.wordRootCognateGroup(forAllomorphId: "ject", excludingLemma: "reject"))
        XCTAssertEqual(
            jectGroup.savedCognates.map(\.lemma),
            ["eject", "inject", "project"],
            "Saved cognates must strictly sort Mastered -> Learning -> Unknown"
        )
        XCTAssertEqual(jectGroup.savedCognates.map(\.familiarity), [.mastered, .learning, .unknown])
        XCTAssertTrue(jectGroup.dictionaryCognates.isEmpty, "All non-self ject cognates are already in user vocab")

        // Mark `inject` as ignored -> excluded from BOTH savedCognates and dictionaryCognates
        _ = try service.markAsIgnored(lemma: "inject")
        let afterIgnore = try XCTUnwrap(service.wordRootCognateGroup(forAllomorphId: "ject", excludingLemma: "reject"))
        XCTAssertEqual(afterIgnore.savedCognates.map(\.lemma), ["eject", "project"])
        XCTAssertFalse(afterIgnore.dictionaryCognates.map(\.lemma).contains("inject"))

        // Check `port` with cramStaged + mastered + uncollected -> only `.active` goes to savedCognates;
        // non-active entries (cramStaged / posFamily / related) return to dictionaryCognates (#141).
        _ = try service.setVocabStatusStage(lemma: "import", stage: .cramStaged)
        _ = try service.setFamiliarity(lemma: "export", familiarity: .mastered)
        let portGroup = try XCTUnwrap(service.wordRootCognateGroup(forAllomorphId: "port", excludingLemma: "port"))
        XCTAssertEqual(portGroup.savedCognates.map(\.lemma), ["export"])
        XCTAssertEqual(portGroup.savedCognates.map(\.entryKind), [.active])
        XCTAssertEqual(Set(portGroup.dictionaryCognates.map(\.lemma)), Set(["transport", "import"]))
        XCTAssertFalse(portGroup.dictionaryCognates.map(\.lemma).contains("export"))
        XCTAssertFalse(portGroup.dictionaryCognates.map(\.lemma).contains("port"))

        // Auto-imported `.related` / `.posFamily` entries must NOT appear under "你的單字庫" (savedCognates);
        // they belong in dictionaryCognates until actively collected (#141).
        let freshService = try makeSampleV2Service()
        _ = try freshService.setFamiliarity(lemma: "reject", familiarity: .learning)
        // `reject` auto-imports `eject` as `.related` in sample_reference.sqlite
        let autoExtended = try XCTUnwrap(try freshService.vocabEntry(lemma: "eject"))
        XCTAssertEqual(autoExtended.entryKind, .related)
        let activeOnlyGroup = try XCTUnwrap(
            freshService.wordRootCognateGroup(forAllomorphId: "ject", excludingLemma: "reject")
        )
        XCTAssertTrue(
            activeOnlyGroup.savedCognates.isEmpty,
            "Auto-imported .related/.posFamily words must not be listed in savedCognates"
        )
        XCTAssertTrue(
            activeOnlyGroup.dictionaryCognates.map(\.lemma).contains("eject"),
            "Auto-imported .related/.posFamily words must return to dictionaryCognates"
        )

        // Check empty savedCognates case (press family has no saved entries)
        let pressGroup = try XCTUnwrap(service.wordRootCognateGroup(forAllomorphId: "press", excludingLemma: "press"))
        XCTAssertTrue(pressGroup.savedCognates.isEmpty)
        XCTAssertEqual(Set(pressGroup.dictionaryCognates.map(\.lemma)), Set(["express", "compress"]))
        // Verify frequency descending order
        if pressGroup.dictionaryCognates.count >= 2 {
            XCTAssertGreaterThanOrEqual(pressGroup.dictionaryCognates[0].wordFreq, pressGroup.dictionaryCognates[1].wordFreq)
        }
    }

    // MARK: - 6. Batch Free-Root Lookup & VocabSummaryItem Integration

    func testBatchFreeRootLemmasAndQueryVocabFlag() throws {
        let service = try makeSampleV2Service()

        let batch = service.freeRootLemmas(in: ["port", "act", "press", "form", "reject", "understand", "cat"])
        XCTAssertEqual(batch, Set(["port", "act", "press", "form"]))

        // Populate vocab library with free_root, decomposable, opaque, and proper noun `Port`
        _ = try service.collectActiveWord(lemma: "port", displayForm: "port")
        _ = try service.collectActiveWord(lemma: "reject", displayForm: "reject")
        _ = try service.collectActiveWord(lemma: "understand", displayForm: "understand")
        _ = try service.markAsProperNoun(lemma: "port", displayForm: "Port")

        let snapshot = try service.queryVocab(filter: .all)
        let portGeneral = try XCTUnwrap(snapshot.items.first(where: { $0.lemma == "port" && !$0.isProperNoun }))
        let portProper = try XCTUnwrap(snapshot.items.first(where: { $0.lemma == "port" && $0.isProperNoun }))
        let rejectItem = try XCTUnwrap(snapshot.items.first(where: { $0.lemma == "reject" }))
        let understandItem = try XCTUnwrap(snapshot.items.first(where: { $0.lemma == "understand" }))

        XCTAssertTrue(portGeneral.isFreeRoot)
        XCTAssertFalse(portProper.isFreeRoot, "Proper noun entry should not display free-root badge")
        XCTAssertFalse(rejectItem.isFreeRoot)
        XCTAssertFalse(understandItem.isFreeRoot)
    }

    // MARK: - 7. Phase 6-1.5.1 (#132): Offline Affix Detail, Merged Spelling Variants & Single/Multi Surface Forms

    func testAffixDetailMergesSpellingVariantsSortsAndExcludesSelfAndIgnored() throws {
        let service = try makeSampleV2Service()

        // `pre_in` has `import` (im-), `incomplete` (in-), `inject` (in-), `invisible` (in-)
        // Seed mastery states + ignored + self exclusion (`incomplete`)
        _ = try service.setFamiliarity(lemma: "invisible", familiarity: .mastered)
        _ = try service.setFamiliarity(lemma: "import", familiarity: .learning)
        _ = try service.markAsIgnored(lemma: "inject")
        _ = try service.setFamiliarity(lemma: "incomplete", familiarity: .unknown)

        let preInDetail = try XCTUnwrap(
            try service.wordAffixDetail(forAffixId: "pre_in", surface: "il-", excludingLemma: "incomplete")
        )
        XCTAssertEqual(preInDetail.affix.affixId, "pre_in")
        XCTAssertEqual(preInDetail.affix.kind, .prefix)
        XCTAssertEqual(preInDetail.affix.kind.labelZh, "前綴")
        XCTAssertEqual(preInDetail.displaySurface, "il-")
        XCTAssertEqual(preInDetail.affix.headerTitle(forSurface: preInDetail.displaySurface), "前綴 · il-")
        XCTAssertEqual(preInDetail.affix.categoriesZh, ["方向／位置", "否定／相反"])
        XCTAssertEqual(preInDetail.affix.originDisplayZh, "拉丁語")
        XCTAssertFalse(preInDetail.affix.explanationZh.isEmpty)
        XCTAssertTrue(preInDetail.showsCommonSurfaceForms)
        XCTAssertEqual(preInDetail.affix.surfaceForms, ["in-", "im-", "il-", "ir-"])
        XCTAssertEqual(preInDetail.affix.surfaceFormsDisplayText, "in- · im- · il- · ir-")

        // Merged across `in-` (invisible) and `im-` (import), excluding `incomplete` (self) & `inject` (ignored)
        XCTAssertTrue(preInDetail.showsSavedSection)
        XCTAssertEqual(preInDetail.savedExamples.map(\.lemma), ["invisible", "import"])
        XCTAssertEqual(preInDetail.savedExamples.map(\.familiarity), [.mastered, .learning])
        XCTAssertFalse(preInDetail.showsDictionarySection, "All other pre_in words are saved, self, or ignored")

        // `suf_tion` merges `-ion` (action) and `-ation` (transformation) with 0 saved words -> saved hidden
        let sufTionDetail = try XCTUnwrap(
            try service.wordAffixDetail(forAffixId: "suf_tion", surface: "-ation", excludingLemma: "transformation")
        )
        XCTAssertEqual(sufTionDetail.affix.kind, .suffix)
        XCTAssertEqual(sufTionDetail.affix.headerTitle(forSurface: sufTionDetail.displaySurface), "後綴 · -ation")
        XCTAssertEqual(sufTionDetail.affix.categoriesZh, ["名詞"])
        XCTAssertFalse(sufTionDetail.showsSavedSection)
        XCTAssertEqual(sufTionDetail.dictionaryExamples.map(\.lemma), ["action"])
        XCTAssertTrue(sufTionDetail.showsCommonSurfaceForms)

        // Single-surface affix (`pre_re`: ["re-"]) hides common surface forms row
        let preReDetail = try XCTUnwrap(
            try service.wordAffixDetail(forAffixId: "pre_re", surface: "re-", excludingLemma: "reject")
        )
        XCTAssertFalse(preReDetail.showsCommonSurfaceForms)
        XCTAssertEqual(preReDetail.affix.surfaceForms, ["re-"])
        XCTAssertEqual(Set(preReDetail.dictionaryExamples.map(\.lemma)), Set(["return", "rewrite"]))
    }

    // MARK: - 8. Phase 6-1.5.1 (#132): Cap at 6 Saved & 6 Dict, Raw Surface Normalization & Legacy Schema Degradation

    private func makeAffixTestDB(includeCategoriesColumn: Bool) throws -> SQLiteDatabase {
        let db = try SQLiteDatabase(path: ":memory:", readOnly: false)
        let categoriesCol = includeCategoriesColumn ? ", categories_zh_json TEXT NOT NULL DEFAULT '[]'" : ""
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
            CREATE TABLE affixes (
                affix_id TEXT PRIMARY KEY, kind TEXT NOT NULL, canonical_form TEXT NOT NULL,
                surface_forms_json TEXT NOT NULL, origin TEXT NOT NULL DEFAULT '',
                core_meaning_zh TEXT NOT NULL, all_meanings_zh_json TEXT NOT NULL DEFAULT '[]',
                explanation_zh TEXT NOT NULL DEFAULT '', meaning_en TEXT NOT NULL DEFAULT ''\(categoriesCol)
            );
            CREATE TABLE word_morphemes (
                lemma TEXT PRIMARY KEY, classification TEXT NOT NULL, segments_json TEXT NOT NULL,
                primary_root_id TEXT, primary_allomorph_id TEXT,
                root_ids_json TEXT NOT NULL DEFAULT '[]', allomorph_ids_json TEXT NOT NULL DEFAULT '[]',
                bridge_zh TEXT NOT NULL DEFAULT ''
            );
            """
        )
        return db
    }

    func testAffixDetailCapsAtSixNormalizesRawSurfacesAndDegradesOnLegacySchemas() throws {
        // 1. Legacy schema v1 safely returns nil
        let legacyV1Service = try TestFixtureBuilder.makeInMemoryService()
        XCTAssertNil(try legacyV1Service.wordAffixDetail(forAffixId: "suf_ic", surface: "-ical", excludingLemma: "critical"))

        // 2. Older schema v2 (affixes table exists WITHOUT `categories_zh_json` column) degrades categoriesZh to []
        let legacyV2DB = try makeAffixTestDB(includeCategoriesColumn: false)
        try legacyV2DB.execute(
            """
            INSERT INTO affixes (affix_id, kind, canonical_form, surface_forms_json, origin, core_meaning_zh, explanation_zh)
            VALUES ('suf_th', 'suffix', 'th', '["th"]', '', '狀態、序數', '構成名詞或序數。');
            INSERT INTO entries (lemma, primary_pos, zh_brief, word_freq) VALUES ('warmth', '名', '溫暖', 5.0);
            INSERT INTO entries (lemma, primary_pos, zh_brief, word_freq) VALUES ('length', '名', '長度', 6.0);
            INSERT INTO word_morphemes (lemma, classification, segments_json)
            VALUES
              ('warmth', 'decomposable', '[{"kind":"suffix","morpheme_id":"suf_th","allomorph_id":null,"surface":"-th","meaning_zh":"狀態"}]'),
              ('length', 'decomposable', '[{"kind":"suffix","morpheme_id":"suf_th","allomorph_id":null,"surface":"-th","meaning_zh":"狀態"}]');
            """
        )
        let legacyV2Service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: ReferenceDictionary(database: legacyV2DB)
        )
        let degraded = try XCTUnwrap(try legacyV2Service.wordAffixDetail(forAffixId: "suf_th", surface: "th", excludingLemma: "warmth"))
        XCTAssertTrue(degraded.affix.categoriesZh.isEmpty, "Missing categories_zh_json column must safely degrade to []")
        XCTAssertTrue(degraded.affix.originDisplayZh.isEmpty, "Empty origin must stay empty")
        XCTAssertFalse(degraded.showsCommonSurfaceForms)
        XCTAssertEqual(degraded.displaySurface, "-th")
        XCTAssertEqual(degraded.dictionaryExamples.map(\.lemma), ["length"])

        // 3. Cap at 6 saved + 6 dictionary examples & raw unhyphenated surface normalization (`["ic", "ical", "tic"]`)
        let capDB = try makeAffixTestDB(includeCategoriesColumn: true)
        try capDB.execute(
            """
            INSERT INTO affixes (affix_id, kind, canonical_form, surface_forms_json, origin, core_meaning_zh, explanation_zh, categories_zh_json)
            VALUES ('suf_ic', 'suffix', 'ic', '["ic", "ical", "tic"]', 'Greek / Latin', '……的', '接在名詞或字根後構成形容詞。', '["形容詞"]');
            """
        )
        let capUserDB = try UserDatabase(path: ":memory:")
        let capService = ReadingService(userDB: capUserDB, referenceDictionary: ReferenceDictionary(database: capDB))
        // Seed 8 saved words and 8 uncollected words across -ic / -ical / -tic
        for i in 1...8 {
            let savedWord = "saved\(i)ic"
            let dictWord = "dict\(i)ic"
            let surf = (i % 3 == 0) ? "-tic" : ((i % 2 == 0) ? "-ical" : "-ic")
            try capDB.execute(
                "INSERT INTO entries (lemma, primary_pos, zh_brief, word_freq) VALUES (?, '形', ?, ?);",
                bindings: [.text(savedWord), .text("已收\(i)"), .real(Double(i))]
            )
            try capDB.execute(
                "INSERT INTO entries (lemma, primary_pos, zh_brief, word_freq) VALUES (?, '形', ?, ?);",
                bindings: [.text(dictWord), .text("詞典\(i)"), .real(Double(i) + 10.0)]
            )
            let seg = "[{\"kind\":\"suffix\",\"morpheme_id\":\"suf_ic\",\"allomorph_id\":null,\"surface\":\"\(surf)\",\"meaning_zh\":\"……的\"}]"
            try capDB.execute(
                "INSERT INTO word_morphemes (lemma, classification, segments_json) VALUES (?, 'decomposable', ?);",
                bindings: [.text(savedWord), .text(seg)]
            )
            try capDB.execute(
                "INSERT INTO word_morphemes (lemma, classification, segments_json) VALUES (?, 'decomposable', ?);",
                bindings: [.text(dictWord), .text(seg)]
            )
            let fam: Familiarity = (i <= 2) ? .mastered : ((i <= 5) ? .learning : .unknown)
            _ = try capService.setFamiliarity(lemma: savedWord, familiarity: fam)
        }

        let capped = try XCTUnwrap(try capService.wordAffixDetail(forAffixId: "suf_ic", surface: "-ical", excludingLemma: "critical"))
        XCTAssertEqual(capped.affix.originDisplayZh, "希臘／拉丁語")
        XCTAssertEqual(capped.affix.surfaceForms, ["-ic", "-ical", "-tic"])
        XCTAssertEqual(capped.affix.surfaceFormsDisplayText, "-ic · -ical · -tic")
        XCTAssertEqual(capped.savedExamples.count, 6, "Saved examples must cap at 6")
        XCTAssertEqual(
            capped.savedExamples.map(\.lemma),
            ["saved2ic", "saved1ic", "saved5ic", "saved4ic", "saved3ic", "saved8ic"],
            "Saved examples must sort Mastered -> Learning -> Unknown, then wordFreq DESC"
        )
        XCTAssertEqual(capped.dictionaryExamples.count, 6, "Dictionary examples must cap at 6")
        XCTAssertEqual(
            capped.dictionaryExamples.map(\.lemma),
            ["dict8ic", "dict7ic", "dict6ic", "dict5ic", "dict4ic", "dict3ic"],
            "Dictionary examples must sort wordFreq DESC and cap at 6"
        )
    }
}
