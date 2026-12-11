import Foundation
import XCTest
@testable import ReadingCore

final class MathAndMermaidTests: XCTestCase {

    // MARK: - Inline Math & Currency Boundary

    func testInlineMathParsesTightAndSpacedFormulasAndExemptsLookup() throws {
        let runs = InlineParser.parse("Euler's identity $e^{i\\pi} + 1 = 0$ and spaced $ x + y $ are famous.")
        let mathRuns = runs.filter { $0.kind == .math }
        XCTAssertEqual(mathRuns.map(\.text), ["e^{i\\pi} + 1 = 0", "x + y"])
        XCTAssertTrue(mathRuns.allSatisfy { $0.kind.isLookupExempt })

        let service = try TestFixtureBuilder.makeInMemoryService()
        let article = try service.importArticle(
            title: "Math Test",
            rawBody: "Compute $alpha + beta$ before checking results."
        )
        let unit = article.focusUnits[1]
        let wordTexts = service.tokenize(unit: unit).filter(\.isWord).map(\.text)
        XCTAssertEqual(wordTexts, ["Compute", "before", "checking", "results"])
        XCTAssertFalse(wordTexts.contains("alpha"))
        XCTAssertFalse(wordTexts.contains("beta"))
    }

    func testCurrencyAmountsAreNeverMistakenForInlineMath() {
        let samples = [
            "The ticket costs $100 today.",
            "Budget ranges from $100 to $200 per month.",
            "Price band $100-$200 works best.",
            "Save $5 and $6 at checkout."
        ]
        for sample in samples {
            let runs = InlineParser.parse(sample)
            XCTAssertFalse(
                runs.contains { $0.kind == .math },
                "Currency sample should not produce inline math: \(sample)"
            )
            XCTAssertEqual(runs.map(\.text).joined(), sample)
        }
    }

    func testCurrencyAndInlineMathCanCoexistInSameSentence() {
        let runs = InlineParser.parse("It costs $100, and the tax is $r \\times 100$ dollars.")
        let mathRuns = runs.filter { $0.kind == .math }
        XCTAssertEqual(mathRuns.map(\.text), ["r \\times 100"])
        XCTAssertTrue(runs.contains { $0.kind == .text && $0.text.contains("$100") })
    }

    func testInlineMathWithPunctuationDoesNotSplitSentence() {
        let blocks = MarkdownBlockParser.parse("Compute $n! = 120$ and check $x = 3.14$ carefully. Next sentence.")
        guard case .paragraph(let sentences)? = blocks.first else {
            return XCTFail("Expected paragraph block")
        }
        XCTAssertEqual(sentences.count, 2)
        XCTAssertEqual(sentences[0], "Compute $n! = 120$ and check $x = 3.14$ carefully.")
        XCTAssertEqual(sentences[1], "Next sentence.")
    }

    // MARK: - Block Math ($$ ... $$ & Fenced) and Mermaid Blocks

    func testDisplayMathAndMermaidBlocksParseAndSkipFocusNavigation() {
        let markdown = """
        Intro sentence before math.

        $$
        \\int_0^\\infty e^{-x^2}\\,dx = \\frac{\\sqrt{\\pi}}{2}
        $$

        Single line display math:

        $$E = mc^2$$

        ```mermaid
        flowchart TD
            A[Start] --> B[Parse]
            B --> C[Render]
        ```

        Closing sentence after diagram.
        """

        let blocks = MarkdownBlockParser.parse(markdown)
        XCTAssertEqual(blocks.count, 6)
        XCTAssertEqual(blocks[0], .paragraph(sentences: ["Intro sentence before math."]))
        XCTAssertEqual(blocks[1], .mathBlock(latex: "\\int_0^\\infty e^{-x^2}\\,dx = \\frac{\\sqrt{\\pi}}{2}"))
        XCTAssertEqual(blocks[2], .paragraph(sentences: ["Single line display math:"]))
        XCTAssertEqual(blocks[3], .mathBlock(latex: "E = mc^2"))
        XCTAssertEqual(blocks[4], .mermaidBlock(source: "flowchart TD\n    A[Start] --> B[Parse]\n    B --> C[Render]"))
        XCTAssertEqual(blocks[5], .paragraph(sentences: ["Closing sentence after diagram."]))

        XCTAssertFalse(blocks[1].isFocusable)
        XCTAssertFalse(blocks[3].isFocusable)
        XCTAssertFalse(blocks[4].isFocusable)

        // Focus units exclude display math & mermaid blocks (arrow up/down automatically skips them).
        let units = ArticleBlocks.focusUnits(title: "Visual Doc", blocks: blocks)
        XCTAssertEqual(
            units.map(\.text),
            ["Visual Doc", "Intro sentence before math.", "Single line display math:", "Closing sentence after diagram."]
        )
        XCTAssertEqual(ArticleBlocks.sentenceCount(blocks: blocks), 3)

        // Reader items interleave visual blocks between focus units without consuming focus indices.
        let article = Article(
            id: "math-mermaid-1",
            title: "Visual Doc",
            rawBody: markdown,
            paragraphs: ArticleBlocks.plainParagraphs(blocks: blocks),
            sentenceCount: 3,
            farthestFocusIndex: 0,
            lastFocusIndex: 0,
            createdAt: Date(),
            updatedAt: Date(),
            blocks: blocks
        )
        let layoutKinds = article.readerItems.map { item -> String in
            switch item {
            case .unit(let u): return "u\(u.index)"
            case .visual(_, .mathBlock): return "math"
            case .visual(_, .mermaidBlock): return "mermaid"
            case .visual: return "visual"
            }
        }
        XCTAssertEqual(layoutKinds, ["u0", "u1", "math", "u2", "math", "mermaid", "u3"])
    }

    func testHTMLInlineKaTeXStaysInsideSentenceParagraph() {
        let html = """
        <p>The famous relation <span class="katex"><annotation encoding="application/x-tex">E = mc^2</annotation></span> links energy and mass.</p>
        """
        let blocks = ArticlePreparer.blocks(fromPasted: html)
        XCTAssertEqual(blocks.count, 1)
        guard case .paragraph(let sentences) = blocks[0] else {
            return XCTFail("Expected a single paragraph containing inline math, got \(blocks)")
        }
        XCTAssertEqual(sentences.count, 1)
        XCTAssertTrue(sentences[0].contains("$E = mc^2$"))
        XCTAssertTrue(sentences[0].contains("The famous relation"))
        XCTAssertTrue(sentences[0].contains("links energy and mass."))
    }
}
