import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 6-1.2 (#129): 閱讀頁查詞卡片全寬同軸字根抽屜狀態流轉與三主題渲染離線測試。
@MainActor
final class WordRootReaderLookupFlowTests: XCTestCase {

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
            domain: "WordRootReaderLookupFlowTests",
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

    // MARK: - 1. Default Collapsed, Free Root, Opaque Hidden & Switch Reset

    func testLookupDrawerDefaultCollapsedFreeRootOpaqueHiddenAndResetOnSwitch() throws {
        let appState = try makeAppState()

        // Decomposable word: visible, default collapsed
        appState.loadWordRootDrawer(forLemma: "reject", in: .readerLookup)
        XCTAssertTrue(appState.readerWordRootDrawer.isVisible)
        XCTAssertFalse(appState.readerWordRootDrawer.isExpanded)
        XCTAssertTrue(appState.readerWordRootDrawer.canExpand)
        XCTAssertEqual(appState.readerWordRootDrawer.selectedRootId, "ject")
        XCTAssertEqual(appState.readerWordRootDrawer.selectedAllomorphId, "ject")
        XCTAssertEqual(appState.readerWordRootDrawer.breakdown?.isFreeRoot, false)

        // Expand in place
        appState.toggleWordRootDrawerExpanded(in: .readerLookup)
        XCTAssertTrue(appState.readerWordRootDrawer.isExpanded)

        // Switching to free_root (`port`) automatically resets expanded -> false and updates root
        appState.loadWordRootDrawer(forLemma: "port", in: .readerLookup)
        XCTAssertTrue(appState.readerWordRootDrawer.isVisible)
        XCTAssertFalse(appState.readerWordRootDrawer.isExpanded, "Switching word must reset drawer to collapsed")
        XCTAssertEqual(appState.readerWordRootDrawer.breakdown?.isFreeRoot, true)
        XCTAssertEqual(appState.readerWordRootDrawer.selectedRootId, "port")
        XCTAssertTrue(appState.readerWordRootDrawer.canExpand)

        // Expand free_root -> sees transport / export / import
        appState.toggleWordRootDrawerExpanded(in: .readerLookup)
        XCTAssertTrue(appState.readerWordRootDrawer.isExpanded)
        let dictLemmas = Set(appState.readerWordRootDrawer.cognateGroup?.dictionaryCognates.map(\.lemma) ?? [])
        XCTAssertTrue(dictLemmas.isSuperset(of: ["transport", "export", "import"]))

        // Opaque word (`understand`) completely hides drawer
        appState.loadWordRootDrawer(forLemma: "understand", in: .readerLookup)
        XCTAssertFalse(appState.readerWordRootDrawer.isVisible)
        XCTAssertFalse(appState.readerWordRootDrawer.isExpanded)

        // Proper noun mode hides drawer even if lemma has root data
        appState.loadWordRootDrawer(forLemma: "port", in: .readerLookup, isProperNoun: true)
        XCTAssertFalse(appState.readerWordRootDrawer.isVisible)
    }

    // MARK: - 2. Empty Saved Row Hidden, Familiarity Sort, Quick-Add `+` & Expand Remaining

    func testEmptySavedRowHiddenQuickAddMovesCognateAndExpandRemaining() throws {
        let appState = try makeAppState()

        // Initially no saved words sharing `ject` -> `showsSavedSection` must be false
        appState.loadWordRootDrawer(forLemma: "reject", in: .readerLookup)
        appState.toggleWordRootDrawerExpanded(in: .readerLookup)
        XCTAssertFalse(appState.readerWordRootDrawer.showsSavedSection, "Empty saved cognates row must be hidden")
        XCTAssertTrue(appState.readerWordRootDrawer.showsDictionarySection)
        XCTAssertEqual(
            Set(appState.readerWordRootDrawer.cognateGroup?.dictionaryCognates.map(\.lemma) ?? []),
            Set(["project", "inject", "eject"])
        )

        // One-click `+` adds `project` into user vocab and immediately moves it into `你的單字庫`
        let added = appState.collectWordRootCognate(lemma: "project", in: .readerLookup)
        XCTAssertNotNil(added)
        XCTAssertTrue(appState.readerWordRootDrawer.isExpanded, "Collecting a cognate must preserve expanded state")
        XCTAssertTrue(appState.readerWordRootDrawer.showsSavedSection)
        XCTAssertEqual(appState.readerWordRootDrawer.cognateGroup?.savedCognates.map(\.lemma), ["project"])
        XCTAssertFalse(
            appState.readerWordRootDrawer.cognateGroup?.dictionaryCognates.map(\.lemma).contains("project") ?? true
        )

        // Verify familiarity sorting when multiple cognates are saved: Mastered -> Learning -> Unknown
        _ = try appState.service.setFamiliarity(lemma: "eject", familiarity: .mastered)
        _ = try appState.service.setFamiliarity(lemma: "inject", familiarity: .learning)
        appState.refreshWordRootDrawer(in: .readerLookup)
        XCTAssertEqual(
            appState.readerWordRootDrawer.cognateGroup?.savedCognates.map(\.lemma),
            ["eject", "inject", "project"]
        )

        // Verify default visible cap (3) + "展開其餘 N 個字" on `form` (has form, transform, transformation, transformer)
        // Excluding none (or let's load a synthetic cognate group with 4 dictionary cognates)
        // Using `form` family: 4 words exist; excluding a non-form lemma via direct state verify
        let fourRecords = [
            WordRootCognateRecord(lemma: "alpha", primaryPos: "名", zhBrief: "甲", wordFreq: 6.0, classification: .decomposable),
            WordRootCognateRecord(lemma: "beta", primaryPos: "名", zhBrief: "乙", wordFreq: 5.5, classification: .decomposable),
            WordRootCognateRecord(lemma: "gamma", primaryPos: "名", zhBrief: "丙", wordFreq: 5.0, classification: .decomposable),
            WordRootCognateRecord(lemma: "delta", primaryPos: "名", zhBrief: "丁", wordFreq: 4.5, classification: .decomposable),
            WordRootCognateRecord(lemma: "epsilon", primaryPos: "名", zhBrief: "戊", wordFreq: 4.0, classification: .decomposable)
        ]
        let root = try XCTUnwrap(appState.service.wordRootBreakdown(forLemma: "reject")?.primaryRoot)
        let allo = WordRootAllomorph(allomorphId: "test", rootId: root.rootId, familyId: root.familyId, surfaceForm: "test")
        let group = WordRootCognateGroup(
            root: root,
            allomorph: allo,
            savedCognates: [],
            dictionaryCognates: fourRecords,
            familyAllomorphs: [allo]
        )
        appState.readerWordRootDrawer = WordRootDrawerState(
            lemma: "reject",
            breakdown: appState.service.wordRootBreakdown(forLemma: "reject"),
            cognateGroup: group,
            isExpanded: true,
            selectedRootId: root.rootId,
            selectedAllomorphId: "test",
            showAllDictCognates: false
        )
        XCTAssertEqual(appState.readerWordRootDrawer.visibleDictionaryCognates.count, 3)
        XCTAssertEqual(appState.readerWordRootDrawer.remainingDictionaryCognateCount, 2)
        appState.expandAllDictionaryCognates(in: .readerLookup)
        XCTAssertEqual(appState.readerWordRootDrawer.visibleDictionaryCognates.count, 5)
        XCTAssertEqual(appState.readerWordRootDrawer.remainingDictionaryCognateCount, 0)
    }

    // MARK: - 3. Cognate Variants Switching & Multi-Root Compound Switching

    func testCognateVariantSwitchingAndMultiRootCompoundSwitching() throws {
        let appState = try makeAppState()

        // `reject` (`ject` family) has 3 active allomorphs: ject, jac, jet
        appState.loadWordRootDrawer(forLemma: "reject", in: .readerLookup)
        appState.toggleWordRootDrawerExpanded(in: .readerLookup)
        XCTAssertTrue(appState.readerWordRootDrawer.showsVariantsRow)
        XCTAssertEqual(appState.readerWordRootDrawer.selectedAllomorphId, "ject")

        // Switch variant in place to `jac` -> displays `adjacent`, stays expanded
        appState.selectWordRootAllomorph("jac", in: .readerLookup)
        XCTAssertTrue(appState.readerWordRootDrawer.isExpanded)
        XCTAssertEqual(appState.readerWordRootDrawer.selectedAllomorphId, "jac")
        XCTAssertEqual(appState.readerWordRootDrawer.cognateGroup?.dictionaryCognates.map(\.lemma), ["adjacent"])

        // Switch variant to `jet` -> displays `jet`
        appState.selectWordRootAllomorph("jet", in: .readerLookup)
        XCTAssertEqual(appState.readerWordRootDrawer.cognateGroup?.dictionaryCognates.map(\.lemma), ["jet"])

        // Single-variant family (`act` in sample DB) hides variants row
        appState.loadWordRootDrawer(forLemma: "act", in: .readerLookup)
        appState.toggleWordRootDrawerExpanded(in: .readerLookup)
        XCTAssertFalse(appState.readerWordRootDrawer.showsVariantsRow)

        // Zero same-spelling cognates with sibling variants (`jet` in sample DB) shows variant cue instead of "(0)"
        appState.loadWordRootDrawer(forLemma: "jet", in: .readerLookup)
        XCTAssertEqual(appState.readerWordRootDrawer.totalCognateCount, 0)
        XCTAssertTrue(appState.readerWordRootDrawer.showsVariantsRow)
        XCTAssertEqual(appState.readerWordRootDrawer.collapsedActionLabel, "查看同源變體 (2)")

        // Multi-root word (`autobiography` = auto + bio + graph): switching to isolated `bio` collapses instead of empty drawer
        appState.loadWordRootDrawer(forLemma: "autobiography", in: .readerLookup)
        XCTAssertEqual(appState.readerWordRootDrawer.selectedRootId, "graph")
        XCTAssertEqual(appState.readerWordRootDrawer.breakdown?.hasMultipleRoots, true)
        appState.selectWordRoot(rootId: "bio", allomorphId: "bio", in: .readerLookup)
        XCTAssertEqual(appState.readerWordRootDrawer.selectedRootId, "bio")
        XCTAssertEqual(appState.readerWordRootDrawer.selectedAllomorphId, "bio")
        XCTAssertFalse(appState.readerWordRootDrawer.isExpanded, "Isolated root with 0 cognates and 0 variants must not stay expanded")
    }

    // MARK: - 4. All 3 Themes Render Smoke Check (Paper / Light / Dark)

    func testWordRootDrawerAndLookupTrayRenderCleanlyAcrossAllThreeThemes() throws {
        let appState = try makeAppState()
        _ = try appState.service.setFamiliarity(lemma: "project", familiarity: .mastered)
        let lookup = try appState.service.lookupWord(surfaceForm: "reject")
        let history = LookupHistory(entries: [LookupItem(surfaceForm: "reject", lemma: "reject")])

        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }
            appState.loadWordRootDrawer(forLemma: "reject", in: .readerLookup)
            appState.toggleWordRootDrawerExpanded(in: .readerLookup)

            let tray = LookupTrayView(
                appState: appState,
                result: lookup,
                history: history,
                availableWidth: 820,
                onSelectHistoryIndex: { _ in },
                onGoBack: {},
                onLookupChained: { _ in },
                onRefreshLookup: { _ in },
                onClose: {}
            )
            let host = NSHostingView(rootView: tray.frame(width: 820))
            host.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(host.fittingSize.height, 100, "LookupTrayView with expanded root drawer must lay out in \(theme)")
        }
    }

    // MARK: - 5. Phase 6-1.5.1 (#132): One-Step Affix Expand, In-Place Root/Affix Switching, Collapse & Word Switch Reset

    func testReaderLookupAffixOneStepExpandInPlaceSwitchAndReset() throws {
        let appState = try makeAppState()

        // `transformation` = `trans-` (pre_trans) + `form` (root) + `-ation` (suf_tion)
        appState.loadWordRootDrawer(forLemma: "transformation", in: .readerLookup)
        XCTAssertTrue(appState.readerWordRootDrawer.isVisible)
        XCTAssertFalse(appState.readerWordRootDrawer.isExpanded)
        XCTAssertFalse(appState.readerWordRootDrawer.isShowingAffixDetail)
        XCTAssertTrue(appState.readerWordRootDrawer.clickableAffixIds.contains("pre_trans"))
        XCTAssertTrue(appState.readerWordRootDrawer.clickableAffixIds.contains("suf_tion"))

        // 1. From collapsed, clicking `-ation` directly expands into suffix detail in one step
        appState.selectWordAffix(affixId: "suf_tion", surface: "-ation", in: .readerLookup)
        XCTAssertTrue(appState.readerWordRootDrawer.isExpanded)
        XCTAssertTrue(appState.readerWordRootDrawer.isShowingAffixDetail)
        XCTAssertEqual(appState.readerWordRootDrawer.selectedAffixId, "suf_tion")
        XCTAssertEqual(appState.readerWordRootDrawer.selectedAffixSurface, "-ation")
        let suffixDetail = try XCTUnwrap(appState.readerWordRootDrawer.affixDetail)
        XCTAssertEqual(suffixDetail.affix.headerTitle(forSurface: suffixDetail.displaySurface), "後綴 · -ation")
        XCTAssertEqual(suffixDetail.affix.categoriesZh, ["名詞"])
        XCTAssertFalse(suffixDetail.showsSavedSection, "0 saved words using suf_tion must hide saved row")
        XCTAssertEqual(suffixDetail.dictionaryExamples.map(\.lemma), ["action"])
        XCTAssertTrue(suffixDetail.showsCommonSurfaceForms)

        // 2. While expanded, clicking `trans-` switches in place to prefix detail
        appState.selectWordAffix(affixId: "pre_trans", surface: "trans-", in: .readerLookup)
        XCTAssertTrue(appState.readerWordRootDrawer.isExpanded)
        XCTAssertTrue(appState.readerWordRootDrawer.isShowingAffixDetail)
        XCTAssertEqual(appState.readerWordRootDrawer.selectedAffixId, "pre_trans")
        let prefixDetail = try XCTUnwrap(appState.readerWordRootDrawer.affixDetail)
        XCTAssertEqual(prefixDetail.affix.headerTitle(forSurface: prefixDetail.displaySurface), "前綴 · trans-")
        XCTAssertEqual(prefixDetail.affix.categoriesZh, ["方向／位置"])
        XCTAssertEqual(Set(prefixDetail.dictionaryExamples.map(\.lemma)), Set(["transform", "transformer", "transport"]))

        // 3. Clicking `+` on `transport` keeps affix drawer expanded and moves `transport` into savedExamples
        let added = appState.collectWordRootCognate(lemma: "transport", in: .readerLookup)
        XCTAssertNotNil(added)
        XCTAssertTrue(appState.readerWordRootDrawer.isExpanded)
        XCTAssertTrue(appState.readerWordRootDrawer.isShowingAffixDetail)
        XCTAssertEqual(appState.readerWordRootDrawer.affixDetail?.savedExamples.first?.lemma, "transport")
        XCTAssertEqual(appState.readerWordRootDrawer.affixDetail?.savedExamples.first?.entryKind, .active)
        XCTAssertFalse(
            appState.readerWordRootDrawer.affixDetail?.dictionaryExamples.map(\.lemma).contains("transport") ?? true
        )

        // 4. While in affix mode, clicking root `form` switches in place back to root cognates
        appState.selectWordRoot(rootId: "form", allomorphId: "form", in: .readerLookup)
        XCTAssertTrue(appState.readerWordRootDrawer.isExpanded)
        XCTAssertFalse(appState.readerWordRootDrawer.isShowingAffixDetail)
        XCTAssertNil(appState.readerWordRootDrawer.affixDetail)
        XCTAssertEqual(appState.readerWordRootDrawer.selectedRootId, "form")

        // 5. Switch back to affix, then collapse (`收合`) -> resets affix selection state cleanly
        appState.selectWordAffix(affixId: "suf_tion", surface: "-ation", in: .readerLookup)
        XCTAssertTrue(appState.readerWordRootDrawer.isShowingAffixDetail)
        appState.toggleWordRootDrawerExpanded(in: .readerLookup)
        XCTAssertFalse(appState.readerWordRootDrawer.isExpanded)
        XCTAssertFalse(appState.readerWordRootDrawer.isShowingAffixDetail)
        XCTAssertNil(appState.readerWordRootDrawer.affixDetail)

        // 6. Expand affix on `invisible` (`pre_in` multi-category prefix), then switch word -> resets to collapsed
        appState.loadWordRootDrawer(forLemma: "invisible", in: .readerLookup)
        appState.selectWordAffix(affixId: "pre_in", surface: "in-", in: .readerLookup)
        XCTAssertEqual(appState.readerWordRootDrawer.affixDetail?.affix.categoriesZh, ["方向／位置", "否定／相反"])
        appState.loadWordRootDrawer(forLemma: "reject", in: .readerLookup)
        XCTAssertFalse(appState.readerWordRootDrawer.isExpanded)
        XCTAssertFalse(appState.readerWordRootDrawer.isShowingAffixDetail)
        XCTAssertNil(appState.readerWordRootDrawer.affixDetail)
    }

    // MARK: - 6. Phase 6-1.5.1 (#132): Affix Drawer Three-Theme Render Smoke Check (Paper / Light / Dark)

    func testAffixDetailDrawerRendersCleanlyAcrossAllThreeThemesInLookupTray() throws {
        let appState = try makeAppState()
        let lookup = try appState.service.lookupWord(surfaceForm: "invisible")
        let history = LookupHistory(entries: [LookupItem(surfaceForm: "invisible", lemma: "invisible")])

        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }
            appState.loadWordRootDrawer(forLemma: "invisible", in: .readerLookup)
            appState.selectWordAffix(affixId: "pre_in", surface: "in-", in: .readerLookup)

            let tray = LookupTrayView(
                appState: appState,
                result: lookup,
                history: history,
                availableWidth: 820,
                onSelectHistoryIndex: { _ in },
                onGoBack: {},
                onLookupChained: { _ in },
                onRefreshLookup: { _ in },
                onClose: {}
            )
            let host = NSHostingView(rootView: tray.frame(width: 820))
            host.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(host.fittingSize.height, 140, "LookupTrayView with expanded affix drawer must lay out in \(theme)")
        }
    }

    // MARK: - 7. Phase 7-4 (#185): Focus-Unit Switch Disappear Race & Owner Token Lifecycle

    func testSwitchingFocusUnitDisappearDoesNotOverwriteNewWordRootDrawer() throws {
        let appState = try makeAppState()
        let tokenA = UUID()
        let tokenB = UUID()
        let tokenC = UUID()
        let tokenD = UUID()

        // 1. Focus unit A opens `reject` and expands its word-root drawer
        appState.loadWordRootDrawer(forLemma: "reject", in: .readerLookup, ownerToken: tokenA)
        appState.toggleWordRootDrawerExpanded(in: .readerLookup)
        XCTAssertTrue(appState.readerWordRootDrawer.isVisible)
        XCTAssertTrue(appState.readerWordRootDrawer.isExpanded)

        // 2. Focus unit B opens `port` before A finishes its removal transition
        appState.loadWordRootDrawer(forLemma: "port", in: .readerLookup, ownerToken: tokenB)
        XCTAssertTrue(appState.readerWordRootDrawer.isVisible)
        XCTAssertEqual(appState.readerWordRootDrawer.lemma, "port")
        XCTAssertFalse(appState.readerWordRootDrawer.isExpanded, "New focus unit must start collapsed")

        // 3. Stale `onDisappear` from A fires late -> must NOT clear B's drawer
        appState.resetWordRootDrawer(in: .readerLookup, ownerToken: tokenA)
        XCTAssertTrue(appState.readerWordRootDrawer.isVisible, "Stale disappear must not wipe new tray's drawer")
        XCTAssertEqual(appState.readerWordRootDrawer.lemma, "port")

        // 4. B can still expand and switch to another word's variants cleanly
        appState.toggleWordRootDrawerExpanded(in: .readerLookup)
        XCTAssertTrue(appState.readerWordRootDrawer.isExpanded)

        // 5. Same-lemma cross-unit switch (`reject` expanded -> another sentence's `reject`)
        appState.loadWordRootDrawer(forLemma: "reject", in: .readerLookup, ownerToken: tokenB)
        appState.toggleWordRootDrawerExpanded(in: .readerLookup)
        appState.loadWordRootDrawer(forLemma: "reject", in: .readerLookup, ownerToken: tokenC)
        appState.resetWordRootDrawer(in: .readerLookup, ownerToken: tokenB)
        XCTAssertTrue(appState.readerWordRootDrawer.isVisible)
        XCTAssertEqual(appState.readerWordRootDrawer.lemma, "reject")
        XCTAssertFalse(appState.readerWordRootDrawer.isExpanded)
        appState.toggleWordRootDrawerExpanded(in: .readerLookup)
        appState.selectWordRootAllomorph("jac", in: .readerLookup)
        XCTAssertEqual(appState.readerWordRootDrawer.selectedAllomorphId, "jac")

        // 6. Multi-word phrase and opaque word hide drawer and clear previous expansion
        appState.loadWordRootDrawer(forLemma: "take in", in: .readerLookup, ownerToken: tokenD)
        appState.resetWordRootDrawer(in: .readerLookup, ownerToken: tokenC)
        XCTAssertFalse(appState.readerWordRootDrawer.isVisible)
        XCTAssertFalse(appState.readerWordRootDrawer.isExpanded)

        // 7. Re-opening `reject` and closing the active tray properly resets drawer state
        appState.loadWordRootDrawer(forLemma: "reject", in: .readerLookup, ownerToken: tokenD)
        appState.toggleWordRootDrawerExpanded(in: .readerLookup)
        XCTAssertTrue(appState.readerWordRootDrawer.isExpanded)
        appState.resetWordRootDrawer(in: .readerLookup, ownerToken: tokenD)
        XCTAssertFalse(appState.readerWordRootDrawer.isVisible)
        XCTAssertFalse(appState.readerWordRootDrawer.isExpanded)
        XCTAssertEqual(appState.readerWordRootDrawer.lemma, "")
    }
}
