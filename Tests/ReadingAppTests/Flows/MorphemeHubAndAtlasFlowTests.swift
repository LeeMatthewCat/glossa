import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 6-3.2 (#145): 詞素庫主頁（方案 B）、移除 288pt 二級側欄與三種分區圖鑑（方案 C）介面流程測試。
@MainActor
final class MorphemeHubAndAtlasFlowTests: XCTestCase {
    private let baseNow = Date(timeIntervalSince1970: 1_767_100_000)

    private func locateFile(_ relativePath: String) throws -> String {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent(relativePath)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate.path
            }
            dir.deleteLastPathComponent()
        }
        throw NSError(
            domain: "MorphemeHubAndAtlasFlowTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate \(relativePath)"]
        )
    }

    private func makeAppState(referencePath: String = "data/sample_reference.sqlite") throws -> AppState {
        let refPath = try locateFile(referencePath)
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try ReferenceDictionary(path: refPath)
        )
        return AppState(service: service)
    }

    func testSidebarTotalCountAndHubThreePillarsAndDueBadgeIsolation() throws {
        let appState = try makeAppState()

        // Sidebar count equals roots + active prefixes + active suffixes
        let hub = appState.morphemeHubSnapshot
        XCTAssertEqual(
            appState.morphemeLibraryTotalCount,
            hub.rootPillar.totalCount + hub.prefixPillar.totalCount + hub.suffixPillar.totalCount
        )
        XCTAssertGreaterThan(hub.rootPillar.totalCount, 0)
        XCTAssertGreaterThan(hub.prefixPillar.totalCount, 0)
        XCTAssertGreaterThan(hub.suffixPillar.totalCount, 0)

        // Marking a morpheme as `.unknown` makes it immediately due in Morpheme Hub,
        // while leaving the left sidebar Quiz due badge (`dueActiveQuizCount`) at 0!
        _ = try appState.service.setMorphemeFamiliarity(kind: .prefix, morphemeId: "pre_re", familiarity: .unknown, now: baseNow)
        appState.refreshMorphemeHub(now: baseNow)
        appState.reloadVocabState(includeTags: false, includeQuizSummary: true, now: baseNow)

        XCTAssertEqual(appState.morphemeHubSnapshot.totalDueMorphemeCount, 1)
        XCTAssertEqual(appState.dueActiveQuizCount, 0, "Morpheme due count must NEVER affect the left Quiz red badge")

        // Opening Morpheme Library lands on Scheme B Hub (no permanent 288pt secondary sidebar)
        appState.openMorphemeLibrary(now: baseNow)
        XCTAssertEqual(appState.destination, .rootLibrary)
        XCTAssertEqual(appState.morphemeRoute, .hub)
        XCTAssertFalse(appState.morphemeHubSnapshot.continueItems.isEmpty)
    }

    func testGlobalSearchAndThreeAtlasSwitchingAndRootAZFiltering() throws {
        let appState = try makeAppState()
        appState.openMorphemeLibrary(now: baseNow)

        // 1. Global search locates roots, prefixes, and suffixes across spellings & examples
        appState.setMorphemeGlobalSearch("reject")
        XCTAssertTrue(appState.morphemeGlobalSearchSnapshot.roots.contains { $0.displayTitle.lowercased() == "ject" })
        XCTAssertTrue(appState.morphemeGlobalSearchSnapshot.prefixes.contains { $0.morphemeId == "pre_re" })
        appState.setMorphemeGlobalSearch("")
        XCTAssertTrue(appState.morphemeGlobalSearchSnapshot.isEmpty)

        // 2. Switch across Root Atlas -> Prefix Atlas -> Suffix Atlas -> Hub
        appState.openRootAtlas(now: baseNow)
        XCTAssertEqual(appState.morphemeRoute, .rootAtlas)
        XCTAssertFalse(appState.rootLibrarySnapshot.items.isEmpty)

        // Filter roots by A–Z letter and status
        appState.setRootLibraryLetterFilter("J")
        XCTAssertEqual(appState.rootLibraryLetterFilter, "J")
        XCTAssertTrue(appState.rootLibrarySnapshot.items.allSatisfy { $0.initialLetter == "J" })
        appState.setRootLibraryLetterFilter(nil)
        XCTAssertNil(appState.rootLibraryLetterFilter)

        appState.openAffixAtlas(.prefix, now: baseNow)
        XCTAssertEqual(appState.morphemeRoute, .prefixAtlas)
        XCTAssertFalse(appState.prefixAtlasSnapshot.groups.isEmpty)

        appState.openAffixAtlas(.suffix, now: baseNow)
        XCTAssertEqual(appState.morphemeRoute, .suffixAtlas)
        XCTAssertFalse(appState.suffixAtlasSnapshot.groups.isEmpty)

        // Drill into prefix detail and return to prefix atlas
        let firstPrefix = try XCTUnwrap(appState.prefixAtlasSnapshot.allItems.first)
        appState.openAffixDetail(affixId: firstPrefix.affixId, returnOrigin: .prefixAtlas, now: baseNow)
        XCTAssertEqual(appState.morphemeRoute, .affixDetail(affixId: firstPrefix.affixId, kind: .prefix))
        appState.returnFromMorphemeDetail(now: baseNow)
        XCTAssertEqual(appState.morphemeRoute, .prefixAtlas)
    }

    func testHubAndThreeAtlasViewsRenderCleanlyAcrossAllThemes() throws {
        let appState = try makeAppState()
        appState.openMorphemeLibrary(now: baseNow)
        _ = try appState.service.setMorphemeFamiliarity(kind: .prefix, morphemeId: "pre_re", familiarity: .learning, now: baseNow)
        appState.refreshMorphemeHub(now: baseNow)

        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }
            let host = NSHostingView(rootView: RootShellView(appState: appState))
            host.frame = NSRect(x: 0, y: 0, width: 1440, height: 900)

            appState.openMorphemeHub(now: baseNow)
            host.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(host.fittingSize.width, 0)

            appState.openRootAtlas(now: baseNow)
            host.layoutSubtreeIfNeeded()

            appState.openAffixAtlas(.prefix, now: baseNow)
            host.layoutSubtreeIfNeeded()

            appState.openAffixAtlas(.suffix, now: baseNow)
            host.layoutSubtreeIfNeeded()
        }
    }

    func testMorphemeMeaningWithCountPreservesTrailingCountOnLongTextAndNarrowCard() throws {
        XCTAssertEqual(MorphemeMeaningWithCountView.formattedCountText(449), "（449 字）")

        let longMeaning = "形容詞字尾：表示屬於……的、具有……性質的、與……相關聯且常構成衍生詞的"
        let countText = MorphemeMeaningWithCountView.formattedCountText(449)
        let expectedCountWidth = (countText as NSString).size(
            withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12.5 * 1.3, weight: .regular)]
        ).width

        for theme in AppTheme.allCases {
            let palette = ThemePalette.forTheme(theme)
            for scale in [0.8, 1.0, 1.3] as [CGFloat] {
                var measuredCountSize: CGSize = .zero
                let view = VStack(alignment: .leading, spacing: 6 * scale) {
                    HStack(alignment: .center, spacing: 6 * scale) {
                        Text("counter- / contra- / contro-")
                            .font(.system(size: 15 * scale, weight: .bold))
                            .foregroundStyle(palette.affixInk)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4 * scale)
                        Circle()
                            .fill(palette.hlLearningDot)
                            .frame(width: 7 * scale, height: 7 * scale)
                            .fixedSize()
                            .layoutPriority(1)
                    }

                    MorphemeMeaningWithCountView(
                        meaningZh: longMeaning,
                        totalWordCount: 449,
                        palette: palette,
                        onCountGeometryChange: { measuredCountSize = $0 }
                    )
                }
                .padding(.horizontal, 14 * scale)
                .padding(.vertical, 12 * scale)
                .frame(width: 180, alignment: .leading)
                .environment(\.interfaceScale, scale)

                let host = NSHostingView(rootView: view)
                host.frame = NSRect(x: 0, y: 0, width: 180, height: 140)
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()

                XCTAssertGreaterThan(host.fittingSize.width, 0)
                if scale == 1.3 {
                    XCTAssertGreaterThanOrEqual(
                        measuredCountSize.width,
                        expectedCountWidth - 4,
                        "超長後綴說明在 180pt 窄卡與 1.3x 縮放下，尾端單字數不得被截斷（theme: \(theme)）"
                    )
                    XCTAssertLessThanOrEqual(
                        measuredCountSize.height,
                        12.5 * 1.3 * 1.8,
                        "單字數文字應維持單行顯示不換行"
                    )
                }
            }
        }

        // 確認全域搜尋結果卡在三主題與 0.8x / 1.0x / 1.3x 下皆能穩定渲染
        let appState = try makeAppState()
        appState.openMorphemeLibrary(now: baseNow)
        appState.setMorphemeGlobalSearch("reject")
        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }
            for scale in [0.8, 1.0, 1.3] as [CGFloat] {
                let host = NSHostingView(
                    rootView: MorphemeHubHomeView(appState: appState)
                        .environment(\.interfaceScale, scale)
                )
                host.frame = NSRect(x: 0, y: 0, width: 1200, height: 800)
                host.layoutSubtreeIfNeeded()
                XCTAssertGreaterThan(host.fittingSize.height, 0)
            }
        }
    }
}
