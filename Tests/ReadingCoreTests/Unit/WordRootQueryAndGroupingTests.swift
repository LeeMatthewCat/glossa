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

        // Check `port` with cramStaged + mastered + uncollected -> dictionaryCognates descending wordFreq without duplicates
        _ = try service.setVocabStatusStage(lemma: "import", stage: .cramStaged)
        _ = try service.setFamiliarity(lemma: "export", familiarity: .mastered)
        let portGroup = try XCTUnwrap(service.wordRootCognateGroup(forAllomorphId: "port", excludingLemma: "port"))
        XCTAssertEqual(portGroup.savedCognates.map(\.lemma), ["export", "import"])
        XCTAssertEqual(portGroup.savedCognates.map(\.entryKind), [.active, .cramStaged])
        XCTAssertEqual(portGroup.dictionaryCognates.map(\.lemma), ["transport"])
        XCTAssertFalse(portGroup.dictionaryCognates.map(\.lemma).contains("export"))
        XCTAssertFalse(portGroup.dictionaryCognates.map(\.lemma).contains("import"))
        XCTAssertFalse(portGroup.dictionaryCognates.map(\.lemma).contains("port"))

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
}
