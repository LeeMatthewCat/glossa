import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 6-3.3 (#146): 滿版字根主頁（對齊 #141 + 右上 3 段詞素熟悉度 + 返回列）與詞綴滿版重點整理主頁測試。
@MainActor
final class MorphemeDetailPagesFlowTests: XCTestCase {
    private let baseNow = Date(timeIntervalSince1970: 1_767_200_000)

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
            domain: "MorphemeDetailPagesFlowTests",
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

    func testRootDetailFamiliarityUpdatesIndependentFSRSAndPreservesAtlasReturn() throws {
        let appState = try makeAppState()
        appState.openRootAtlas(now: baseNow)
        appState.setRootLibraryLetterFilter("J")
        appState.openRootDetailFromAtlas(allomorphId: "ject", returnOrigin: .rootAtlas, now: baseNow)

        XCTAssertEqual(appState.morphemeRoute, .rootDetail(allomorphId: "ject"))
        XCTAssertEqual(appState.morphemeDetailBackButtonLabel(for: .root), "← 返回詞素庫 · 字根")
        XCTAssertNil(appState.rootDetailSnapshot?.morphemeFSRSState)

        // Toggle 3-tier familiarity on Root Detail Page -> writes independent morpheme FSRS
        let updated = try XCTUnwrap(
            appState.setMorphemeFamiliarity(kind: .root, morphemeId: "ject", familiarity: .mastered, now: baseNow)
        )
        XCTAssertEqual(updated.familiarity, .mastered)
        XCTAssertEqual(appState.rootDetailSnapshot?.morphemeFSRSState?.familiarity, .mastered)
        XCTAssertEqual(appState.morphemeHubSnapshot.rootPillar.masteredCount, 1)
        XCTAssertEqual(appState.dueActiveQuizCount, 0, "Root familiarity must not affect daily vocab quiz badge")

        // Return to Root Atlas preserves letter filter ("J") and reflects mastered dot
        appState.returnFromMorphemeDetail(now: baseNow)
        XCTAssertEqual(appState.morphemeRoute, .rootAtlas)
        XCTAssertEqual(appState.rootLibraryLetterFilter, "J")
        let jectItem = try XCTUnwrap(appState.rootLibrarySnapshot.items.first { $0.allomorphId == "ject" })
        XCTAssertEqual(jectItem.morphemeFamiliarity, .mastered)
    }

    func testAffixDetailFamiliarityQuickCollectAndOriginPreservation() throws {
        let appState = try makeAppState()

        // Pre-collect "reject" from an article to confirm existing origin is preserved
        let article = try appState.service.importArticle(
            title: "Architecture",
            rawBody: "Never reject clean abstractions.",
            now: baseNow
        )
        _ = try appState.service.collectActiveWord(
            lemma: "reject",
            displayForm: "reject",
            origin: .article(articleId: article.id, focusIndex: 1),
            now: baseNow
        )

        appState.openAffixAtlas(.prefix, now: baseNow)
        appState.openAffixDetail(affixId: "pre_re", returnOrigin: .prefixAtlas, now: baseNow)

        let detail = try XCTUnwrap(appState.affixDetailSnapshot)
        XCTAssertEqual(detail.displayForm, "re-")
        XCTAssertFalse(detail.meaningCards.isEmpty)
        XCTAssertTrue(detail.savedWords.contains { $0.lemma == "reject" })

        // Mark affix familiarity -> reflects in atlas and hub
        _ = appState.setMorphemeFamiliarity(kind: .prefix, morphemeId: "pre_re", familiarity: .learning, now: baseNow)
        XCTAssertEqual(appState.affixDetailSnapshot?.familiarity, .learning)
        XCTAssertEqual(appState.morphemeHubSnapshot.prefixPillar.learningCount, 1)
        XCTAssertEqual(
            appState.prefixAtlasSnapshot.allItems.first(where: { $0.affixId == "pre_re" })?.familiarity,
            .learning
        )

        // Click `+` on an uncollected high-frequency word -> saved with `詞素庫 · re-` origin
        let candidate = try XCTUnwrap(detail.highFrequencyWords.first)
        let collected = try XCTUnwrap(
            appState.collectWordFromAffixDetail(lemma: candidate.lemma, affixId: "pre_re", now: baseNow)
        )
        XCTAssertEqual(collected.originKind, .root)
        XCTAssertEqual(collected.originKind.displayTitle, "詞素庫")
        let resolved = try XCTUnwrap(appState.service.resolveMorphemeOrigin(collected.originSourceLemma))
        XCTAssertEqual(resolved.displaySpelling, "re-")
        XCTAssertEqual(resolved.target, .affix(kind: .prefix, affixId: "pre_re"))

        // Existing article word keeps `.article` origin even if collected again
        let recollected = try XCTUnwrap(
            appState.collectWordFromAffixDetail(lemma: "reject", affixId: "pre_re", now: baseNow)
        )
        XCTAssertEqual(recollected.originKind, .article)
        XCTAssertEqual(recollected.originArticleId, article.id)
    }

    func testDetailPagesRenderCleanlyAcrossAllThemes() throws {
        let appState = try makeAppState()
        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }
            let host = NSHostingView(rootView: RootShellView(appState: appState))
            host.frame = NSRect(x: 0, y: 0, width: 1440, height: 900)

            appState.openRootDetailFromAtlas(allomorphId: "ject", returnOrigin: .rootAtlas, now: baseNow)
            host.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(host.fittingSize.width, 0)

            appState.openAffixDetail(affixId: "pre_re", returnOrigin: .prefixAtlas, now: baseNow)
            host.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(host.fittingSize.width, 0)
        }
    }
}
