import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 6-1.3 (#130): 單字庫詳情頁全寬同軸字根抽屜、快速預覽、清單「本身即字根」標記離線流程測試。
@MainActor
final class WordRootVocabDetailFlowTests: XCTestCase {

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
            domain: "WordRootVocabDetailFlowTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate data/sample_reference.sqlite"]
        )
    }

    private func makeAppState() throws -> AppState {
        let refPath = try resolveSampleReferenceDBPath()
        let userDB = try UserDatabase(path: ":memory:")
        let refDict = try ReferenceDictionary(path: refPath)
        let service = ReadingService(userDB: userDB, referenceDictionary: refDict)
        return AppState(service: service)
    }

    // MARK: - 1. Vocab Detail Drawer Lifecycle, Saved Jump Reset & Empty Saved Row Hidden

    func testVocabDetailDrawerDecomposableFreeRootOpaqueAndSwitchingReset() throws {
        let appState = try makeAppState()
        _ = try appState.service.setFamiliarity(lemma: "reject", familiarity: .learning)
        _ = try appState.service.setFamiliarity(lemma: "project", familiarity: .mastered)
        _ = try appState.service.collectActiveWord(lemma: "port", displayForm: "port")
        _ = try appState.service.collectActiveWord(lemma: "understand", displayForm: "understand")

        // Load `reject` in vocab detail slot -> default collapsed; only `.active` `project` appears in savedCognates,
        // while auto-extended `eject` (`.related`) stays in dictionaryCognates (#141).
        appState.loadWordRootDrawer(forLemma: "reject", in: .vocabDetail)
        XCTAssertTrue(appState.vocabWordRootDrawer.isVisible)
        XCTAssertFalse(appState.vocabWordRootDrawer.isExpanded)
        XCTAssertTrue(appState.vocabWordRootDrawer.showsSavedSection)
        XCTAssertEqual(appState.vocabWordRootDrawer.cognateGroup?.savedCognates.map(\.lemma), ["project"])
        XCTAssertEqual(appState.vocabWordRootDrawer.cognateGroup?.savedCognates.first?.familiarity, .mastered)
        XCTAssertTrue(appState.vocabWordRootDrawer.cognateGroup?.dictionaryCognates.map(\.lemma).contains("eject") ?? false)

        // Expand drawer
        appState.toggleWordRootDrawerExpanded(in: .vocabDetail)
        XCTAssertTrue(appState.vocabWordRootDrawer.isExpanded)

        // Simulate clicking saved cognate `project` -> switching detail target resets drawer to collapsed
        appState.loadWordRootDrawer(forLemma: "project", in: .vocabDetail)
        XCTAssertFalse(appState.vocabWordRootDrawer.isExpanded)
        XCTAssertEqual(appState.vocabWordRootDrawer.lemma, "project")
        XCTAssertEqual(appState.vocabWordRootDrawer.cognateGroup?.savedCognates.map(\.lemma), ["reject"])

        // Load free_root `port` with 0 other saved `port` cognates -> showsSavedSection is false
        appState.loadWordRootDrawer(forLemma: "port", in: .vocabDetail)
        appState.toggleWordRootDrawerExpanded(in: .vocabDetail)
        XCTAssertEqual(appState.vocabWordRootDrawer.breakdown?.isFreeRoot, true)
        XCTAssertFalse(appState.vocabWordRootDrawer.showsSavedSection, "Empty saved row must be hidden in Vocab Detail")
        XCTAssertTrue(appState.vocabWordRootDrawer.showsDictionarySection)

        // Opaque word hides drawer completely
        appState.loadWordRootDrawer(forLemma: "understand", in: .vocabDetail)
        XCTAssertFalse(appState.vocabWordRootDrawer.isVisible)
    }

    // MARK: - 2. Dict Cognate `+` Collect & Word-Body Single-Word Quick Preview

    func testVocabDetailQuickAddAndSingleWordQuickPreviewCollectFlow() throws {
        let appState = try makeAppState()
        _ = try appState.service.collectActiveWord(lemma: "port", displayForm: "port")

        appState.loadWordRootDrawer(forLemma: "port", in: .vocabDetail)
        appState.toggleWordRootDrawerExpanded(in: .vocabDetail)
        XCTAssertFalse(appState.vocabWordRootDrawer.showsSavedSection)

        // Direct `+` collect `transport` -> moves immediately to savedCognates while staying expanded
        let directSaved = appState.collectWordRootCognate(lemma: "transport", in: .vocabDetail)
        XCTAssertNotNil(directSaved)
        XCTAssertTrue(appState.vocabWordRootDrawer.isExpanded)
        XCTAssertTrue(appState.vocabWordRootDrawer.showsSavedSection)
        XCTAssertEqual(appState.vocabWordRootDrawer.cognateGroup?.savedCognates.map(\.lemma), ["transport"])
        XCTAssertFalse(
            appState.vocabWordRootDrawer.cognateGroup?.dictionaryCognates.map(\.lemma).contains("transport") ?? true
        )

        // Click word body on `export` -> opens single-word Quick Preview sheet with uncollected state
        appState.startSingleWordQuickPreview(lemma: "export")
        let session = try XCTUnwrap(appState.quickPreviewSession)
        XCTAssertTrue(session.isSingleWordPreview)
        XCTAssertEqual(session.items.count, 1)
        XCTAssertEqual(session.currentItem?.lemma, "export")
        XCTAssertEqual(session.currentItem?.isCollectedInVocab, false)

        // One-click "加入單字庫" inside Quick Preview -> marks collected and refreshes vocab detail root drawer
        let previewCollected = appState.collectQuickPreviewSingleWord()
        XCTAssertNotNil(previewCollected)
        XCTAssertEqual(appState.quickPreviewSession?.currentItem?.isCollectedInVocab, true)
        XCTAssertEqual(
            Set(appState.vocabWordRootDrawer.cognateGroup?.savedCognates.map(\.lemma) ?? []),
            Set(["transport", "export"])
        )

        // Render QuickPreviewSheetView cleanly across all 3 themes
        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }
            let sheet = QuickPreviewSheetView(appState: appState, onFinish: { _ in }, onStartTagCram: { _ in })
            let host = NSHostingView(rootView: sheet)
            host.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(host.fittingSize.height, 200)
        }
        appState.finishQuickPreview()
        XCTAssertNil(appState.quickPreviewSession)
    }

    // MARK: - 3. Master List Free-Root Badge & VocabLibraryView Render Check

    func testVocabMasterListFreeRootBadgeAndViewLayoutAcrossThemes() throws {
        let appState = try makeAppState()
        _ = try appState.service.collectActiveWord(lemma: "port", displayForm: "port")
        _ = try appState.service.collectActiveWord(lemma: "act", displayForm: "act")
        _ = try appState.service.collectActiveWord(lemma: "reject", displayForm: "reject")
        _ = try appState.service.collectActiveWord(lemma: "understand", displayForm: "understand")
        appState.reloadVocabState()

        let snapshot = try appState.service.queryVocab(filter: .all)
        let byLemma = Dictionary(uniqueKeysWithValues: snapshot.items.map { ($0.lemma, $0) })
        XCTAssertEqual(byLemma["port"]?.isFreeRoot, true)
        XCTAssertEqual(byLemma["act"]?.isFreeRoot, true)
        XCTAssertEqual(byLemma["reject"]?.isFreeRoot, false)
        XCTAssertEqual(byLemma["understand"]?.isFreeRoot, false)

        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }
            appState.loadWordRootDrawer(forLemma: "reject", in: .vocabDetail)
            appState.toggleWordRootDrawerExpanded(in: .vocabDetail)
            let view = VocabLibraryView(appState: appState).frame(width: 1120, height: 740)
            let host = NSHostingView(rootView: view)
            host.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(host.fittingSize.width, 800)
        }
    }

    // MARK: - 4. Phase 6-1.5.2 (#133): Vocab Detail Affix Drawer Lifecycle, In-Place Switching, `+` Sync & Edge Cases

    func testVocabDetailAffixDrawerSwitchingQuickAddSyncAndEdgeCases() throws {
        let appState = try makeAppState()
        _ = try appState.service.collectActiveWord(lemma: "transformation", displayForm: "transformation")
        _ = try appState.service.collectActiveWord(lemma: "invisible", displayForm: "invisible")
        _ = try appState.service.collectActiveWord(lemma: "adjacent", displayForm: "adjacent")
        _ = try appState.service.collectActiveWord(lemma: "autobiography", displayForm: "autobiography")
        _ = try appState.service.collectActiveWord(lemma: "reject", displayForm: "reject")
        _ = try appState.service.collectActiveWord(lemma: "port", displayForm: "port")
        appState.reloadVocabState()

        // 1. Default collapsed -> one-step expand suffix `-ation` in Vocab Detail
        appState.loadWordRootDrawer(forLemma: "transformation", in: .vocabDetail)
        XCTAssertTrue(appState.vocabWordRootDrawer.isVisible)
        XCTAssertFalse(appState.vocabWordRootDrawer.isExpanded)
        appState.selectWordAffix(affixId: "suf_tion", surface: "-ation", in: .vocabDetail)
        XCTAssertTrue(appState.vocabWordRootDrawer.isExpanded)
        XCTAssertTrue(appState.vocabWordRootDrawer.isShowingAffixDetail)
        XCTAssertEqual(appState.vocabWordRootDrawer.affixDetail?.affix.headerTitle(forSurface: "-ation"), "後綴 · -ation")
        XCTAssertEqual(appState.vocabWordRootDrawer.affixDetail?.affix.categoriesZh, ["名詞"])
        XCTAssertFalse(appState.vocabWordRootDrawer.affixDetail?.showsSavedSection ?? true, "0 saved suf_tion examples must hide row")
        XCTAssertEqual(appState.vocabWordRootDrawer.affixDetail?.dictionaryExamples.map(\.lemma), ["action"])

        // 2. Switch in place to prefix `trans-` -> collect `transport` via `+` -> left vocab list & affix drawer both update while staying expanded
        appState.selectWordAffix(affixId: "pre_trans", surface: "trans-", in: .vocabDetail)
        XCTAssertTrue(appState.vocabWordRootDrawer.isShowingAffixDetail)
        XCTAssertEqual(appState.vocabWordRootDrawer.selectedAffixId, "pre_trans")
        let revBefore = appState.dataRevision
        let collected = appState.collectWordRootCognate(lemma: "transport", in: .vocabDetail)
        XCTAssertNotNil(collected)
        XCTAssertGreaterThan(appState.dataRevision, revBefore, "Collecting via `+` must bump dataRevision to refresh Vocab left list")
        XCTAssertTrue(appState.vocabWordRootDrawer.isExpanded)
        XCTAssertTrue(appState.vocabWordRootDrawer.isShowingAffixDetail)
        XCTAssertEqual(appState.vocabWordRootDrawer.affixDetail?.savedExamples.first?.lemma, "transport")
        let vocabLemmasAfterAdd = Set(try appState.service.queryVocab(filter: .all).items.map(\.lemma))
        XCTAssertTrue(vocabLemmasAfterAdd.contains("transport"))

        // 3. Single-word Quick Preview collect from dictionary affix word refreshes affix drawer while staying expanded
        appState.selectWordAffix(affixId: "suf_tion", surface: "-ation", in: .vocabDetail)
        appState.startSingleWordQuickPreview(lemma: "action")
        XCTAssertEqual(appState.quickPreviewSession?.currentItem?.lemma, "action")
        _ = appState.collectQuickPreviewSingleWord()
        XCTAssertTrue(appState.vocabWordRootDrawer.isExpanded)
        XCTAssertTrue(appState.vocabWordRootDrawer.isShowingAffixDetail)
        XCTAssertEqual(appState.vocabWordRootDrawer.affixDetail?.savedExamples.map(\.lemma), ["action"])
        XCTAssertTrue(appState.vocabWordRootDrawer.affixDetail?.dictionaryExamples.isEmpty ?? false)
        appState.finishQuickPreview()

        // 4. Switch in place from affix back to root `form`, then collapse resets cleanly
        appState.selectWordRoot(rootId: "form", allomorphId: "form", in: .vocabDetail)
        XCTAssertTrue(appState.vocabWordRootDrawer.isExpanded)
        XCTAssertFalse(appState.vocabWordRootDrawer.isShowingAffixDetail)
        appState.toggleWordRootDrawerExpanded(in: .vocabDetail)
        XCTAssertFalse(appState.vocabWordRootDrawer.isExpanded)

        // 5. Multi-category prefix (`invisible` -> `pre_in`: 方向／位置 + 否定／相反) & 0 saved hides saved row
        appState.loadWordRootDrawer(forLemma: "invisible", in: .vocabDetail)
        appState.selectWordAffix(affixId: "pre_in", surface: "in-", in: .vocabDetail)
        let preIn = try XCTUnwrap(appState.vocabWordRootDrawer.affixDetail)
        XCTAssertEqual(preIn.affix.categoriesZh, ["方向／位置", "否定／相反"])
        XCTAssertFalse(preIn.showsSavedSection)
        XCTAssertTrue(preIn.showsCommonSurfaceForms)

        // 6. Multi-category suffix (`adjacent` -> `suf_ent`: 形容詞 + 名詞) & single-surface suffix (`autobiography` -> `suf_y`)
        appState.loadWordRootDrawer(forLemma: "adjacent", in: .vocabDetail)
        XCTAssertFalse(appState.vocabWordRootDrawer.isExpanded, "Switching word from left list must reset drawer")
        appState.selectWordAffix(affixId: "suf_ent", surface: "-ent", in: .vocabDetail)
        XCTAssertEqual(appState.vocabWordRootDrawer.affixDetail?.affix.categoriesZh, ["形容詞", "名詞"])

        appState.loadWordRootDrawer(forLemma: "autobiography", in: .vocabDetail)
        appState.selectWordAffix(affixId: "suf_y", surface: "-y", in: .vocabDetail)
        let sufY = try XCTUnwrap(appState.vocabWordRootDrawer.affixDetail)
        XCTAssertEqual(sufY.affix.categoriesZh, ["形容詞", "名詞"])
        XCTAssertFalse(sufY.showsCommonSurfaceForms, "Single-spelling affix `-y` must hide common surface forms row")

        // 7. Single-surface prefix (`reject` -> `pre_re`) hides common surface forms row
        appState.loadWordRootDrawer(forLemma: "reject", in: .vocabDetail)
        appState.selectWordAffix(affixId: "pre_re", surface: "re-", in: .vocabDetail)
        XCTAssertFalse(appState.vocabWordRootDrawer.affixDetail?.showsCommonSurfaceForms ?? true)

        // 8. `free_root` (`port`) has no clickable affixes and preserves root expansion + list badge
        appState.loadWordRootDrawer(forLemma: "port", in: .vocabDetail)
        XCTAssertTrue(appState.vocabWordRootDrawer.breakdown?.isFreeRoot ?? false)
        XCTAssertTrue(appState.vocabWordRootDrawer.clickableAffixIds.isEmpty)
        appState.toggleWordRootDrawerExpanded(in: .vocabDetail)
        XCTAssertTrue(appState.vocabWordRootDrawer.isExpanded)
        XCTAssertFalse(appState.vocabWordRootDrawer.isShowingAffixDetail)
    }

    // MARK: - 5. Phase 6-1.5.2 (#133): Vocab Detail Affix Drawer Three-Theme Render Verification (Paper / Light / Dark)

    func testVocabDetailAffixDrawerRendersCleanlyAcrossAllThreeThemes() throws {
        let appState = try makeAppState()
        _ = try appState.service.setFamiliarity(lemma: "action", familiarity: .mastered)
        _ = try appState.service.collectActiveWord(lemma: "transformation", displayForm: "transformation")
        _ = try appState.service.collectActiveWord(lemma: "invisible", displayForm: "invisible")
        appState.reloadVocabState()

        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }

            // Suffix expanded with saved + dict chips (mirrors #vocabSuffixExpanded)
            appState.loadWordRootDrawer(forLemma: "transformation", in: .vocabDetail)
            appState.selectWordAffix(affixId: "suf_tion", surface: "-ation", in: .vocabDetail)
            let suffixDrawer = WordRootDrawerView(
                appState: appState,
                slot: .vocabDetail,
                hostStyle: .vocabDetail,
                onSelectSavedCognate: { _ in },
                onSelectDictCognate: { _ in }
            ).frame(width: 760)
            let suffixHost = NSHostingView(rootView: suffixDrawer)
            suffixHost.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(suffixHost.fittingSize.height, 90, "Vocab suffix drawer must render in \(theme)")

            // Multi-category prefix expanded with 0 saved chips (mirrors #lookupPrefixExpanded edge case)
            appState.loadWordRootDrawer(forLemma: "invisible", in: .vocabDetail)
            appState.selectWordAffix(affixId: "pre_in", surface: "in-", in: .vocabDetail)
            let prefixDrawer = WordRootDrawerView(
                appState: appState,
                slot: .vocabDetail,
                hostStyle: .vocabDetail,
                onSelectSavedCognate: { _ in },
                onSelectDictCognate: { _ in }
            ).frame(width: 760)
            let prefixHost = NSHostingView(rootView: prefixDrawer)
            prefixHost.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(prefixHost.fittingSize.height, 90, "Vocab multi-category prefix drawer must render in \(theme)")

            // Full VocabLibraryView layout remains intact across themes
            let fullView = VocabLibraryView(appState: appState).frame(width: 1120, height: 740)
            let fullHost = NSHostingView(rootView: fullView)
            fullHost.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(fullHost.fittingSize.width, 800)
        }
    }
}
