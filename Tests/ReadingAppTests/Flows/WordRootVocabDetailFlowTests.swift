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

        // Load `reject` in vocab detail slot -> default collapsed; `project` (mastered) sorts before auto-extended `eject` (related)
        appState.loadWordRootDrawer(forLemma: "reject", in: .vocabDetail)
        XCTAssertTrue(appState.vocabWordRootDrawer.isVisible)
        XCTAssertFalse(appState.vocabWordRootDrawer.isExpanded)
        XCTAssertTrue(appState.vocabWordRootDrawer.showsSavedSection)
        XCTAssertEqual(appState.vocabWordRootDrawer.cognateGroup?.savedCognates.map(\.lemma), ["project", "eject"])
        XCTAssertEqual(appState.vocabWordRootDrawer.cognateGroup?.savedCognates.first?.familiarity, .mastered)
        XCTAssertEqual(appState.vocabWordRootDrawer.cognateGroup?.savedCognates.last?.entryKind, .related)

        // Expand drawer
        appState.toggleWordRootDrawerExpanded(in: .vocabDetail)
        XCTAssertTrue(appState.vocabWordRootDrawer.isExpanded)

        // Simulate clicking saved cognate `project` -> switching detail target resets drawer to collapsed
        appState.loadWordRootDrawer(forLemma: "project", in: .vocabDetail)
        XCTAssertFalse(appState.vocabWordRootDrawer.isExpanded)
        XCTAssertEqual(appState.vocabWordRootDrawer.lemma, "project")
        XCTAssertEqual(appState.vocabWordRootDrawer.cognateGroup?.savedCognates.map(\.lemma), ["reject", "eject"])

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
}
