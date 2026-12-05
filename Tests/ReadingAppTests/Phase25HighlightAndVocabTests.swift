import XCTest
import SwiftUI
@testable import ReadingApp
@testable import ReadingCore

@MainActor
final class Phase25HighlightAndVocabTests: XCTestCase {

    func testSharedExampleHighlightRendererEnglishAndChineseConsistency() {
        let palette = ThemePalette.forTheme(.paper)
        let defs = [DictionaryDefinition(pos: "形", zh: "認知的、思考過程的", en: "cognitive")]

        // English highlight
        let enAttr = ExampleHighlightRenderer.englishAttributedString(
            "Short 20-card rounds keep cognitive load manageable.",
            lemma: "cognitive",
            font: .system(size: 15),
            highlightFont: .system(size: 15, weight: .semibold),
            baseColor: palette.inkPrimary,
            palette: palette
        )
        XCTAssertEqual(String(enAttr.characters), "Short 20-card rounds keep cognitive load manageable.")
        let enHighlightedRuns = enAttr.runs.filter { $0.backgroundColor != nil }
        XCTAssertEqual(enHighlightedRuns.count, 1)

        // Chinese highlight (shared between Quiz revealed, LookupTray, and VocabLibrary)
        let zhAttr = ExampleHighlightRenderer.chineseAttributedString(
            "每輪 20 題能讓認知負擔維持在可控範圍。",
            definitions: defs,
            zhBrief: "認知的",
            mode: .highlighted,
            font: .system(size: 13),
            highlightFont: .system(size: 13, weight: .semibold),
            baseColor: palette.inkMuted,
            palette: palette
        )
        XCTAssertEqual(String(zhAttr.characters), "每輪 20 題能讓認知負擔維持在可控範圍。")
        let zhHighlightedRuns = zhAttr.runs.filter { $0.backgroundColor != nil }
        XCTAssertEqual(zhHighlightedRuns.count, 1)

        // Idiomatic Chinese safe fallback: no background highlight applied
        let idiomaticAttr = ExampleHighlightRenderer.chineseAttributedString(
            "間隔字卡能讓記憶保持清晰。",
            definitions: [DictionaryDefinition(pos: "動", zh: "提神", en: "refresh")],
            zhBrief: "提神",
            mode: .highlighted,
            font: .system(size: 13),
            highlightFont: .system(size: 13, weight: .semibold),
            baseColor: palette.inkMuted,
            palette: palette
        )
        XCTAssertTrue(idiomaticAttr.runs.allSatisfy { $0.backgroundColor == nil })
    }

    func testMatchedEnglishTokenIdsForInteractiveLookupTray() {
        let sentence = "Sleep refreshes the body and refreshed the mind."
        let tokens = WordTokenizer.tokenize(sentence)
        let ids = ExampleHighlightHelper.matchedEnglishTokenIds(
            tokens: tokens,
            lemma: "refresh",
            inflections: ["refreshes", "refreshed"]
        )
        let matchedTexts = tokens.filter { ids.contains($0.id) }.map(\.text)
        XCTAssertEqual(matchedTexts, ["refreshes", "refreshed"])
    }
}
