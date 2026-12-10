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

    func testDiscontinuousPhraseDualSegmentHighlightingWithVerbInflectionsAndChineseCloze() {
        // 1. Discontinuous phrase with irregular past tense ("took ... for granted")
        let sentence = "Junior engineers often took his generous mentorship for granted until outage."
        let ranges = ExampleHighlightHelper.matchEnglishTargetRanges(
            in: sentence,
            lemma: "take ... for granted"
        )
        XCTAssertEqual(ranges.map { String(sentence[$0]) }, ["took", "for granted"])

        // English segments highlight both parts and NEVER blank English
        let enSegs = ExampleHighlightHelper.englishSegments(in: sentence, ranges: ranges)
        XCTAssertEqual(enSegs.map(\.text).joined(), sentence)
        XCTAssertEqual(enSegs.filter { $0.kind == .highlighted }.map(\.text), ["took", "for granted"])
        XCTAssertFalse(enSegs.contains { $0.kind == .clozeBlank })

        // Token ID matching highlights only constituent words, not bridge words
        let tokens = WordTokenizer.tokenize(sentence)
        let matchedIds = ExampleHighlightHelper.matchedEnglishTokenIds(tokens: tokens, lemma: "take ... for granted")
        let matchedTexts = tokens.filter { matchedIds.contains($0.id) }.map(\.text)
        XCTAssertEqual(matchedTexts, ["took", "for", "granted"])

        // 2. Discontinuous phrase with -ing inflection
        let ingSentence = "Stop taking every reliable tool for granted."
        let ingRanges = ExampleHighlightHelper.matchEnglishTargetRanges(in: ingSentence, lemma: "take ... for granted")
        XCTAssertEqual(ingRanges.map { String(ingSentence[$0]) }, ["taking", "for granted"])

        // 3. Continuous phrase with irregular past tense ("came up with")
        let contSentence = "Elena came up with a cleaner deployment checklist."
        let contRanges = ExampleHighlightHelper.matchEnglishTargetRanges(in: contSentence, lemma: "come up with")
        XCTAssertEqual(contRanges.map { String(contSentence[$0]) }, ["came up with"])

        // 4. Chinese translation cloze before flip & highlight after flip
        let zh = "資淺工程師常常把他的慷慨指導視為理所當然。"
        let defs = [DictionaryDefinition(pos: "片", zh: "把……視為理所當然；輕視", en: "fail to appreciate")]
        let zhCloze = ExampleHighlightHelper.chineseSegments(in: zh, definitions: defs, zhBrief: "視為理所當然", mode: .clozeBlank)
        XCTAssertTrue(zhCloze.contains { $0.kind == .clozeBlank && $0.text == "___" })
        let zhRevealed = ExampleHighlightHelper.chineseSegments(in: zh, definitions: defs, zhBrief: "視為理所當然", mode: .highlighted)
        XCTAssertTrue(zhRevealed.contains { $0.kind == .highlighted && $0.text == "視為理所當然" })
    }
}
