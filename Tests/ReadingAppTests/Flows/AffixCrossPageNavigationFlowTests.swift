import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 6-3.6 (#149): 6-1.5 詞綴抽屜「前往詞素庫查看」跨頁脈絡跳轉、
/// 「詞素庫 · <拼法>」首次出處反查跳轉與頂部脈絡返回條還原流程測試。
@MainActor
final class AffixCrossPageNavigationFlowTests: XCTestCase {
    private let baseNow = Date(timeIntervalSince1970: 1_767_300_000)

    private func locateSampleReferenceDBPath() throws -> String {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("data/sample_reference.sqlite")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate.path
            }
            dir.deleteLastPathComponent()
        }
        throw NSError(
            domain: "AffixCrossPageNavigationFlowTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate data/sample_reference.sqlite"]
        )
    }

    private func makeAppState() throws -> AppState {
        let refPath = try locateSampleReferenceDBPath()
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try ReferenceDictionary(path: refPath)
        )
        return AppState(service: service)
    }

    func testJumpFromArticleLookupAffixDrawerAndReturnRestoresFocusSentence() throws {
        let appState = try makeAppState()
        let article = try appState.service.importArticle(
            title: "Morphology Essay",
            rawBody: "First sentence sets context. Second sentence says we should reject bad ideas.",
            now: baseNow
        )
        appState.reloadAll(now: baseNow)
        appState.openArticle(id: article.id, focusIndex: 1)

        XCTAssertTrue(appState.service.isActiveMorphemeAffix(affixId: "pre_re"))
        XCTAssertFalse(appState.service.isActiveMorphemeAffix(affixId: "nonexistent_affix"))

        // Jump from Article Reader 6-1.5 affix drawer (`re-`) -> `#affixDetailPage`
        appState.jumpFromArticleToAffix(
            affixId: "pre_re",
            articleId: article.id,
            focusIndex: 1,
            lookupLemma: "reject",
            now: baseNow
        )

        XCTAssertEqual(appState.destination, .rootLibrary)
        XCTAssertEqual(appState.morphemeRoute, .affixDetail(affixId: "pre_re", kind: .prefix))
        XCTAssertEqual(appState.affixDetailSnapshot?.displayForm, "re-")
        let returnEntry = try XCTUnwrap(appState.activeCrossPageReturnEntry)
        XCTAssertEqual(returnEntry.backButtonLabel, "← 返回文章：Morphology Essay (第 2 句)")
        XCTAssertTrue(RootLibraryView.showsCrossPageReturnBar(for: returnEntry, route: appState.morphemeRoute))

        // Pop return bar -> restores exact article & focus sentence index 1
        _ = appState.popCrossPageReturn()
        XCTAssertEqual(appState.destination, .reader(articleId: article.id))
        XCTAssertEqual(appState.pendingReaderFocusIndex, 1)
        XCTAssertNil(appState.activeCrossPageReturnEntry)
    }

    func testJumpFromVocabDetailAndOriginBadgeToAffixDetailAndRestoreVocabSnapshot() throws {
        let appState = try makeAppState()

        // Collect a word from `pre_re` so its first-origin is `詞素庫 · re-`
        let detail = try XCTUnwrap(try appState.service.morphemeAffixDetail(forAffixId: "pre_re"))
        let lemma = try XCTUnwrap(detail.highFrequencyWords.first?.lemma)
        let saved = try XCTUnwrap(appState.collectWordFromAffixDetail(lemma: lemma, affixId: "pre_re", now: baseNow))

        // Verify origin resolves back to `.affix(kind: .prefix, affixId: "pre_re")`
        let resolved = try XCTUnwrap(appState.service.resolveMorphemeOrigin(saved.originSourceLemma))
        XCTAssertEqual(resolved.displaySpelling, "re-")
        XCTAssertEqual(resolved.target, .affix(kind: .prefix, affixId: "pre_re"))

        // Jump from Vocab Detail (either drawer or origin badge) with a return snapshot
        let snapshot = VocabLibraryReturnSnapshot(
            selectedFilter: .unknown,
            searchQuery: lemma,
            originFilter: .root,
            selectedLemma: lemma,
            selectedIsProperNoun: false
        )
        appState.jumpFromVocabToAffix(
            affixId: "pre_re",
            sourceLemma: lemma,
            isProperNoun: false,
            vocabSnapshot: snapshot,
            now: baseNow
        )

        XCTAssertEqual(appState.destination, .rootLibrary)
        XCTAssertEqual(appState.morphemeRoute, .affixDetail(affixId: "pre_re", kind: .prefix))
        XCTAssertEqual(appState.activeCrossPageReturnEntry?.backButtonLabel, "← 返回單字庫：\(lemma)")

        // Pop return bar -> restores exact Vocab filter/search/selection snapshot
        _ = appState.popCrossPageReturn()
        XCTAssertEqual(appState.destination, .vocab)
        XCTAssertEqual(appState.pendingVocabTarget, PendingVocabTarget(lemma: lemma, isProperNoun: false))
        XCTAssertEqual(appState.pendingVocabRestoreSnapshot, snapshot)
    }

    func testJumpFromRootWordCardAffixDrawerAndRestoreExactCardIndex() throws {
        let appState = try makeAppState()
        appState.openRootLibrary(allomorphId: "ject")
        let rootDetail = try XCTUnwrap(appState.rootDetailSnapshot)
        let rejectIdx = try XCTUnwrap(rootDetail.words.firstIndex { $0.lemma == "reject" })

        appState.openRootCardBrowse(at: rejectIdx, now: baseNow)
        XCTAssertEqual(appState.rootLibraryMode, .cardBrowse(index: rejectIdx))

        // Expand `re-` affix drawer on the root card, then jump to `#affixDetailPage`
        let reSeg = try XCTUnwrap(appState.currentRootCardWord?.breakdown?.segments.first { $0.kind == .prefix })
        appState.selectRootCardMorpheme(reSeg)
        XCTAssertNotNil(appState.rootCardAffixDetail)

        appState.jumpFromRootCardToAffix(affixId: reSeg.morphemeId, now: baseNow)
        XCTAssertEqual(appState.morphemeRoute, .affixDetail(affixId: reSeg.morphemeId, kind: .prefix))

        let returnEntry = try XCTUnwrap(appState.activeCrossPageReturnEntry)
        XCTAssertEqual(returnEntry.backButtonLabel, "← 返回詞素庫：ject")
        XCTAssertTrue(RootLibraryView.showsCrossPageReturnBar(for: returnEntry, route: appState.morphemeRoute))

        // Pop return bar -> lands directly back on exact root word card index!
        _ = appState.popCrossPageReturn()
        XCTAssertEqual(appState.destination, .rootLibrary)
        XCTAssertEqual(appState.morphemeRoute, .rootDetail(allomorphId: "ject"))
        XCTAssertEqual(appState.rootLibraryMode, .cardBrowse(index: rejectIdx))
        XCTAssertNil(appState.activeCrossPageReturnEntry)
    }

    func testJumpFromAffixDetailSavedWordToVocabAndReturnToAffixDetail() throws {
        let appState = try makeAppState()
        _ = appState.collectWordFromAffixDetail(lemma: "reject", affixId: "pre_re", now: baseNow)

        appState.openAffixDetail(affixId: "pre_re", returnOrigin: .prefixAtlas, now: baseNow)
        appState.jumpFromAffixDetailToVocabDetail(lemma: "reject")

        XCTAssertEqual(appState.destination, .vocab)
        XCTAssertEqual(appState.pendingVocabTarget, PendingVocabTarget(lemma: "reject", isProperNoun: false))
        XCTAssertEqual(appState.activeCrossPageReturnEntry?.backButtonLabel, "← 返回詞素庫：re-")

        _ = appState.popCrossPageReturn()
        XCTAssertEqual(appState.destination, .rootLibrary)
        XCTAssertEqual(appState.morphemeRoute, .affixDetail(affixId: "pre_re", kind: .prefix))
        XCTAssertEqual(appState.morphemeDetailReturnOrigin, .prefixAtlas)
    }

    func testLeavingJumpedDetailViaInternalReturnClearsStaleCrossPageReturnBar() throws {
        let appState = try makeAppState()
        let article = try appState.service.importArticle(
            title: "Context Leak Guard",
            rawBody: "We should reject stale state.",
            now: baseNow
        )
        appState.reloadAll(now: baseNow)
        appState.jumpFromArticleToAffix(
            affixId: "pre_re",
            articleId: article.id,
            focusIndex: 0,
            lookupLemma: "reject",
            now: baseNow
        )
        XCTAssertNotNil(appState.activeCrossPageReturnEntry)

        // Clicking internal "← 返回詞素庫 · 前綴" must clear stale cross-page return stack
        appState.returnFromMorphemeDetail(now: baseNow)
        XCTAssertNil(appState.activeCrossPageReturnEntry)
        XCTAssertEqual(appState.morphemeRoute, .prefixAtlas)

        // Navigating to an unrelated morpheme afterwards must NOT resurrect the stale article return bar
        appState.openRootDetailFromAtlas(allomorphId: "ject", returnOrigin: .rootAtlas, now: baseNow)
        XCTAssertNil(appState.activeCrossPageReturnEntry)
    }
}
