import XCTest
@testable import ReadingCore

final class ExampleHighlightHelperTests: XCTestCase {

    func testEnglishMatchingCoversInflectionsAndRespectsWordBoundaries() {
        let sentence = "Sleep refreshes the body, and she refreshed the page while refreshing her mind."
        let ranges = ExampleHighlightHelper.matchEnglishTargetRanges(
            in: sentence,
            lemma: "refresh",
            inflections: ["refreshes", "refreshed", "refreshing"]
        )
        let matched = ranges.map { String(sentence[$0]) }
        XCTAssertEqual(matched, ["refreshes", "refreshed", "refreshing"])

        // Must NOT false-match unrelated derivative/prefix on short or distinct words
        let adaptSentence = "Adaptation differs from adapt and adapting."
        let adaptRanges = ExampleHighlightHelper.matchEnglishTargetRanges(in: adaptSentence, lemma: "adapt")
        XCTAssertEqual(adaptRanges.map { String(adaptSentence[$0]) }, ["adapt", "adapting"])

        // Trailing y -> ied heuristic
        let studySentence = "She studied linguistics after studying math."
        let studyRanges = ExampleHighlightHelper.matchEnglishTargetRanges(in: studySentence, lemma: "study")
        XCTAssertEqual(studyRanges.map { String(studySentence[$0]) }, ["studied", "studying"])
    }

    func testEnglishPhraseMatchingAndClozeMasking() {
        let sentence = "Never give up when things get hard; they gave up too soon."
        let ranges = ExampleHighlightHelper.matchEnglishTargetRanges(
            in: sentence,
            lemma: "give up",
            surfaceForms: ["gave up"]
        )
        XCTAssertEqual(ranges.map { String(sentence[$0]) }, ["give up", "gave up"])

        let masked = ExampleHighlightHelper.maskEnglishSentenceForCloze(sentence, ranges: ranges)
        XCTAssertEqual(masked, "Never ___ when things get hard; they ___ too soon.")
    }

    func testChineseLongestFirstMatchingAndParticleStemming() {
        let defs = [
            DictionaryDefinition(pos: "形", zh: "認知的、思考過程的", en: "cognitive")
        ]
        let zh = "每輪 20 題的短循環能讓認知負擔維持在可控範圍。"
        let ranges = ExampleHighlightHelper.matchChineseTargetRanges(in: zh, definitions: defs, zhBrief: "認知的")
        XCTAssertEqual(ranges.map { String(zh[$0]) }, ["認知"])

        // Longest-first: "連貫性" must beat "連貫"
        let cohDefs = [
            DictionaryDefinition(pos: "名", zh: "連貫；連貫性", en: "coherence")
        ]
        let cohZh = "段落間的連貫性有助於讀者掌握論點。"
        let cohRanges = ExampleHighlightHelper.matchChineseTargetRanges(in: cohZh, definitions: cohDefs, zhBrief: "連貫性")
        XCTAssertEqual(cohRanges.map { String(cohZh[$0]) }, ["連貫性"])
    }

    func testChineseClozeBlankVsHighlightedModesAndFallbackBlankDetection() {
        let defs = [DictionaryDefinition(pos: "動", zh: "採用；採納", en: "adopt")]
        let zh = "團隊採用統一區塊格式來維持乾淨渲染。"

        let clozeSegs = ExampleHighlightHelper.chineseSegments(in: zh, definitions: defs, zhBrief: "採用", mode: .clozeBlank)
        XCTAssertEqual(clozeSegs.map(\.text).joined(), "團隊___統一區塊格式來維持乾淨渲染。")
        XCTAssertTrue(clozeSegs.contains { $0.kind == .clozeBlank && $0.text == "___" })

        let revealedSegs = ExampleHighlightHelper.chineseSegments(in: zh, definitions: defs, zhBrief: "採用", mode: .highlighted)
        XCTAssertEqual(revealedSegs.map(\.text).joined(), zh)
        XCTAssertTrue(revealedSegs.contains { $0.kind == .highlighted && $0.text == "採用" })

        // Masked-English fallback translation already contains `___`
        let fallbackZh = "間隔字卡在記憶淡去前___印象。"
        let fallbackSegs = ExampleHighlightHelper.chineseSegments(
            in: fallbackZh,
            definitions: [DictionaryDefinition(pos: "動", zh: "提神", en: "refresh")],
            zhBrief: "提神",
            mode: .clozeBlank
        )
        XCTAssertTrue(fallbackSegs.contains { $0.kind == .clozeBlank && $0.text == "___" })
    }

    func testIdiomaticChineseTranslationSafelyFallsBackToPlainText() {
        let defs = [DictionaryDefinition(pos: "動", zh: "提神", en: "refresh")]
        let idiomaticZh = "間隔字卡在記憶淡去前重新喚醒印象。"

        let ranges = ExampleHighlightHelper.matchChineseTargetRanges(in: idiomaticZh, definitions: defs, zhBrief: "提神")
        XCTAssertTrue(ranges.isEmpty)

        let segments = ExampleHighlightHelper.chineseSegments(in: idiomaticZh, definitions: defs, zhBrief: "提神", mode: .highlighted)
        XCTAssertEqual(segments, [ExampleTextSegment(text: idiomaticZh, kind: .plain)])
    }
}
