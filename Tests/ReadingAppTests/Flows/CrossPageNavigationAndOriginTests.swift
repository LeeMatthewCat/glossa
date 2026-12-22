import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 6-2.3 (#138): 首次出處保留（字根庫出處與文章／手動出處不覆蓋）與三頁雙向脈絡返回條測試。
@MainActor
final class CrossPageNavigationAndOriginTests: XCTestCase {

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
            domain: "CrossPageNavigationAndOriginTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate data/sample_reference.sqlite"]
        )
    }

    private func makeAppState() throws -> AppState {
        let refPath = try resolveSampleReferenceDBPath()
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try ReferenceDictionary(path: refPath)
        )
        return AppState(service: service)
    }

    // MARK: - 1. First-Origin Preservation Rule

    func testRootLibraryFirstOriginIsRecordedAndExistingArticleOrManualOriginIsNeverOverwritten() throws {
        let appState = try makeAppState()
        let article = try appState.service.importArticle(
            title: "Designing with AI",
            rawBody: "The team launched a project. They had to reject the proposal."
        )
        appState.reloadAll()

        // 1. Existing article origin (`project`) + existing manual origin (`inject`)
        _ = try appState.service.collectActiveWord(
            lemma: "project",
            displayForm: "project",
            origin: .article(articleId: article.id, focusIndex: 1)
        )
        _ = try appState.service.collectActiveWord(
            lemma: "inject",
            displayForm: "inject",
            origin: .manual
        )

        // 2. Open Root Library on `ject` and grade all three words:
        //    - `reject` is brand new -> origin MUST become `.root` (`ject`)
        //    - `project` already had `.article` -> origin MUST stay `.article` (articleId + focusIndex)
        //    - `inject` already had `.manual` -> origin MUST stay `.manual`
        appState.openRootLibrary(allomorphId: "ject")
        let detail = try XCTUnwrap(appState.rootDetailSnapshot)

        let rejectIdx = try XCTUnwrap(detail.words.firstIndex(where: { $0.lemma == "reject" }))
        appState.openRootCardBrowse(at: rejectIdx)
        let savedReject = try XCTUnwrap(appState.setRootCardFamiliarity(.learning))
        XCTAssertEqual(savedReject.originKind, .root)
        XCTAssertEqual(savedReject.originSourceLemma, "ject")

        let projectIdx = try XCTUnwrap(detail.words.firstIndex(where: { $0.lemma == "project" }))
        appState.openRootCardBrowse(at: projectIdx)
        let savedProject = try XCTUnwrap(appState.setRootCardFamiliarity(.mastered))
        XCTAssertEqual(savedProject.originKind, .article, "Existing article origin must NOT be overwritten by Root Library")
        XCTAssertEqual(savedProject.originArticleId, article.id)
        XCTAssertEqual(savedProject.originFocusIndex, 1)

        let injectIdx = try XCTUnwrap(detail.words.firstIndex(where: { $0.lemma == "inject" }))
        appState.openRootCardBrowse(at: injectIdx)
        let savedInject = try XCTUnwrap(appState.setRootCardFamiliarity(.learning))
        XCTAssertEqual(savedInject.originKind, .manual, "Existing manual origin must NOT be overwritten by Root Library")

        // 3. VocabOriginFilter.root filters cleanly to root-origin entries only
        let rootFiltered = try appState.service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(originFilter: .root)
        )
        XCTAssertEqual(rootFiltered.items.map(\.lemma), ["reject"])
    }

    // MARK: - 2. Vocab <-> Root Library Bidirectional Return & Filter Preservation

    func testVocabToRootAndBackRestoresFiltersAndSelection() throws {
        let appState = try makeAppState()
        _ = try appState.service.setFamiliarity(lemma: "reject", familiarity: .learning, origin: .root(allomorphId: "ject"))
        appState.reloadAll()

        let snapshot = VocabLibraryReturnSnapshot(
            selectedFilter: .learning,
            searchQuery: "rej",
            formFilter: .word,
            originFilter: .root,
            articleFilter: .all,
            tagFilter: .all,
            selectedLemma: "reject",
            selectedIsProperNoun: false
        )

        appState.jumpFromVocabToRootLibrary(
            allomorphId: "ject",
            sourceLemma: "reject",
            vocabSnapshot: snapshot
        )

        XCTAssertEqual(appState.destination, .rootLibrary)
        XCTAssertEqual(appState.selectedRootAllomorphId, "ject")
        XCTAssertEqual(appState.rootLibraryHighlightedLemma, "reject")
        XCTAssertEqual(appState.rootLibraryHighlightBadge, "自單字庫定位")
        XCTAssertEqual(appState.activeCrossPageReturnEntry?.backButtonLabel, "← 返回單字庫：reject")

        // Pop return bar -> returns to Vocab Library with saved filters & selection target
        let popped = appState.popCrossPageReturn()
        XCTAssertNotNil(popped)
        XCTAssertEqual(appState.destination, .vocab)
        XCTAssertEqual(appState.pendingVocabRestoreSnapshot, snapshot)
        XCTAssertEqual(appState.pendingVocabTarget, PendingVocabTarget(lemma: "reject", isProperNoun: false))
        XCTAssertTrue(appState.crossPageReturnStack.isEmpty)
    }

    // MARK: - 3. Article Reader (Uncollected Word) <-> Root Library Without Forced Collection

    func testArticleUncollectedWordJumpsToRootLibraryAndReturnsToExactSentenceWithoutCollecting() throws {
        let appState = try makeAppState()
        let article = try appState.service.importArticle(
            title: "Critical thinking when agents do the work",
            rawBody: "First sentence here. We reject brittle assumptions."
        )
        appState.reloadAll()
        XCTAssertNil(try appState.service.vocabEntry(lemma: "reject", isProperNoun: false))

        // 0-based focusIndex 1 corresponds to the 2nd sentence ("We reject brittle assumptions.").
        appState.jumpFromArticleToRootLibrary(
            allomorphId: "ject",
            articleId: article.id,
            focusIndex: 1,
            lookupLemma: "reject"
        )

        XCTAssertEqual(appState.destination, .rootLibrary)
        XCTAssertEqual(appState.selectedRootAllomorphId, "ject")
        XCTAssertEqual(appState.rootLibraryHighlightedLemma, "reject")
        XCTAssertEqual(appState.rootLibraryHighlightBadge, "文章定位 · 未收錄")
        XCTAssertEqual(
            appState.activeCrossPageReturnEntry?.backButtonLabel,
            "← 返回文章：Critical thinking when agents do the work (第 2 句)"
        )
        XCTAssertEqual(
            appState.activeCrossPageReturnEntry?.contextHintText,
            "reject 維持未收錄狀態"
        )
        // Must NOT force-collect the word!
        XCTAssertNil(try appState.service.vocabEntry(lemma: "reject", isProperNoun: false))

        // Return to article -> restores exact article & 0-based sentence index, still uncollected
        _ = appState.popCrossPageReturn()
        XCTAssertEqual(appState.destination, .reader(articleId: article.id))
        XCTAssertEqual(appState.pendingReaderFocusIndex, 1)
        XCTAssertNil(try appState.service.vocabEntry(lemma: "reject", isProperNoun: false))

        // 0-based focusIndex 0 corresponds to the 1st sentence and must still display "(第 1 句)"
        appState.jumpFromArticleToRootLibrary(
            allomorphId: "ject",
            articleId: article.id,
            focusIndex: 0,
            lookupLemma: "reject"
        )
        XCTAssertEqual(
            appState.activeCrossPageReturnEntry?.backButtonLabel,
            "← 返回文章：Critical thinking when agents do the work (第 1 句)"
        )
        _ = appState.popCrossPageReturn()
        XCTAssertEqual(appState.pendingReaderFocusIndex, 0)
    }

    // MARK: - 4. Root Library <-> Vocab Detail Return Stack Preserves Exact Card Position & Origin

    func testRootLibraryToVocabDetailAndBackRestoresCardPositionAndPreservesOrigin() throws {
        let appState = try makeAppState()
        let article = try appState.service.importArticle(
            title: "Systems Design",
            rawBody: "This project is critical."
        )
        _ = try appState.service.collectActiveWord(
            lemma: "project",
            displayForm: "project",
            origin: .article(articleId: article.id, focusIndex: 1)
        )
        appState.reloadAll()

        appState.openRootLibrary(allomorphId: "ject")
        let detail = try XCTUnwrap(appState.rootDetailSnapshot)
        let projectIdx = try XCTUnwrap(detail.words.firstIndex(where: { $0.lemma == "project" }))
        appState.openRootCardBrowse(at: projectIdx)

        appState.jumpFromRootLibraryToVocabDetail(lemma: "project")
        XCTAssertEqual(appState.destination, .vocab)
        XCTAssertEqual(appState.pendingVocabTarget, PendingVocabTarget(lemma: "project", isProperNoun: false))
        XCTAssertEqual(appState.activeCrossPageReturnEntry?.backButtonLabel, "← 返回字根庫：ject")

        // Verify original article origin is untouched
        let entry = try XCTUnwrap(try appState.service.vocabEntry(lemma: "project", isProperNoun: false))
        XCTAssertEqual(entry.originKind, .article)
        XCTAssertEqual(entry.originArticleId, article.id)

        // Pop return bar -> returns to Root Library at the exact card index!
        _ = appState.popCrossPageReturn()
        XCTAssertEqual(appState.destination, .rootLibrary)
        XCTAssertEqual(appState.selectedRootAllomorphId, "ject")
        XCTAssertEqual(appState.rootLibraryMode, .cardBrowse(index: projectIdx))
    }
}
