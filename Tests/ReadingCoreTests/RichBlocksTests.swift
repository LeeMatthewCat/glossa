import Foundation
import XCTest
@testable import ReadingCore

final class RichBlocksTests: XCTestCase {

    // MARK: - Block parsing

    func testMarkdownBlocksCoverCommonSyntax() {
        let md = """
        # Main Title

        ## Section

        Plain paragraph one. Second sentence.

        - first item
        - second item

        1. one
        2. two

        > quoted line here.

        | A | B |
        |---|---|
        | 1 | 2 |

        ---

        ```swift
        let x = 1
        ```

        https://example.com/page
        """
        let blocks = MarkdownBlockParser.parse(md)
        XCTAssertEqual(blocks[0], .heading(level: 1, text: "Main Title"))
        XCTAssertEqual(blocks[1], .heading(level: 2, text: "Section"))
        XCTAssertEqual(blocks[2], .paragraph(sentences: ["Plain paragraph one.", "Second sentence."]))
        XCTAssertEqual(blocks[3], .list(ordered: false, items: [["first item"], ["second item"]]))
        XCTAssertEqual(blocks[4], .list(ordered: true, items: [["one"], ["two"]]))
        XCTAssertEqual(blocks[5], .blockquote(sentences: ["quoted line here."]))
        XCTAssertEqual(blocks[6], .table(header: ["A", "B"], rows: [["1", "2"]]))
        XCTAssertEqual(blocks[7], .thematicBreak)
        XCTAssertEqual(blocks[8], .codeBlock(language: "swift", code: "let x = 1"))
        XCTAssertEqual(blocks[9], .linkBlock(url: "https://example.com/page"))
    }

    func testBasicHTMLFragmentBecomesSameBlocks() {
        let html = "<h2>Title</h2><p>Hello <strong>bold</strong> and <a href=\"https://a.com\">link</a>.</p><ul><li>one</li><li>two</li></ul><pre><code class=\"language-py\">print(1)</code></pre>"
        let blocks = ArticlePreparer.blocks(fromPasted: html)
        XCTAssertEqual(blocks[0], .heading(level: 2, text: "Title"))
        XCTAssertEqual(blocks[1], .paragraph(sentences: ["Hello **bold** and [link](https://a.com)."]))
        XCTAssertEqual(blocks[2], .list(ordered: false, items: [["one"], ["two"]]))
        XCTAssertEqual(blocks[3], .codeBlock(language: "py", code: "print(1)"))
    }

    func testPlainTextStaysOneParagraphPerLine() {
        let blocks = ArticlePreparer.blocks(fromPasted: "Line one.\nLine two.")
        XCTAssertEqual(blocks, [.paragraph(sentences: ["Line one."]), .paragraph(sentences: ["Line two."])])
    }

    func testBlocksJSONRoundTrip() throws {
        let blocks: [ArticleBlock] = [
            .heading(level: 1, text: "T"), .list(ordered: true, items: [["a"]]),
            .image(source: "https://x/y.png", fileName: "y.png", caption: nil), .thematicBreak
        ]
        let data = try JSONEncoder().encode(blocks)
        XCTAssertEqual(try JSONDecoder().decode([ArticleBlock].self, from: data), blocks)
    }

    // MARK: - Inline

    func testInlineStylesAndExemptElements() {
        let runs = InlineParser.parse("A **bold** and *it* and ~~old~~ with `code()` and [site](https://s.io) at https://bare.io/x.")
        XCTAssertEqual(runs.map(\.text).joined(), "A bold and it and old with code() and site at https://bare.io/x.")
        XCTAssertTrue(runs.contains { $0.text == "bold" && $0.bold })
        XCTAssertTrue(runs.contains { $0.text == "it" && $0.italic })
        XCTAssertTrue(runs.contains { $0.text == "old" && $0.strike })
        XCTAssertTrue(runs.contains { $0.text == "code()" && $0.kind == .code })
        XCTAssertTrue(runs.contains { $0.text == "site" && $0.kind == .link("https://s.io") })
        XCTAssertTrue(runs.contains { $0.text == "https://bare.io/x" && $0.kind == .link("https://bare.io/x") })
    }

    func testCurrencyAndSnakeCaseAreNotMarkup() {
        XCTAssertEqual(InlineParser.plainText("It costs $5 and $6 today."), "It costs $5 and $6 today.")
        XCTAssertEqual(InlineParser.plainText("use snake_case_name here"), "use snake_case_name here")
        XCTAssertEqual(InlineParser.plainText("2 * 3 = 6"), "2 * 3 = 6")
    }

    func testBoldSpanningSentencesIsRebalanced() {
        let blocks = MarkdownBlockParser.parse("**First part. Second part.** Third.")
        guard case .paragraph(let s) = blocks[0] else { return XCTFail() }
        XCTAssertEqual(s, ["**First part.**", "**Second part.** Third."])
    }

    // MARK: - Focus sequence

    func testFocusUnitsSkipVisualBlocksAndKeepRoles() {
        let blocks = MarkdownBlockParser.parse("""
        ## Sub heading

        Body sentence.

        ```
        code
        ```

        ---

        - item one.

        > quote text.

        https://example.com

        | a | b |
        |---|---|
        | 1 | 2 |
        """)
        let units = ArticleBlocks.focusUnits(title: "T", blocks: blocks)
        XCTAssertEqual(units.map(\.text), ["T", "Sub heading", "Body sentence.", "item one.", "quote text."])
        XCTAssertEqual(units[1].kind, .heading(2))
        XCTAssertEqual(units[3].kind, .listItem)
        XCTAssertEqual(units[3].listMarker, "•")
        XCTAssertEqual(units[4].kind, .quote)
        XCTAssertEqual(ArticleBlocks.sentenceCount(blocks: blocks), 4)
    }

    // MARK: - Service integration

    func testServiceImportMarkdownCountsOnlyFocusableAndExemptsInline() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()
        let body = """
        # Rich Article

        Read `foo bar` and [Swift docs](https://swift.org) with **models** now.

        ```
        skipped code
        ```

        Last sentence here.
        """
        let article = try service.importArticle(title: nil, rawBody: body)
        XCTAssertEqual(article.title, "Rich Article") // H1 became the title and is not duplicated
        XCTAssertEqual(article.sentenceCount, 2)
        XCTAssertEqual(article.totalFocusUnits, 3)
        XCTAssertEqual(article.sourceURL, nil)

        let stored = try XCTUnwrap(try service.getArticle(id: article.id))
        XCTAssertEqual(stored.blocks, article.blocks)

        let unit = stored.focusUnits[1]
        XCTAssertEqual(unit.text, "Read foo bar and Swift docs with models now.")
        let words = service.tokenize(unit: unit).filter(\.isWord).map(\.text)
        XCTAssertEqual(words, ["Read", "and", "with", "models", "now"])

        // Reader layout keeps the code block between the two sentences but outside the focus sequence.
        let kinds = stored.readerItems.map { item -> String in
            switch item { case .unit(let u): return "u\(u.index)"; case .visual: return "v" }
        }
        XCTAssertEqual(kinds, ["u0", "u1", "v", "u2"])

        // Progress covers only the focus units.
        let end = try service.updateFocus(articleId: article.id, focusIndex: 2)
        XCTAssertEqual(end.progressPercent, 100)
        XCTAssertEqual(end.blocks, article.blocks)
    }

    func testLegacyArticleWithoutBlocksJSONStillReads() throws {
        let path = NSTemporaryDirectory() + "legacy-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        // Phase-1 schema: no blocks_json / source_url columns.
        let raw = try SQLiteDatabase(path: path, readOnly: false)
        try raw.execute(
            """
            CREATE TABLE articles (
                id TEXT PRIMARY KEY, title TEXT NOT NULL, raw_body TEXT NOT NULL, paragraphs_json TEXT NOT NULL,
                sentence_count INTEGER NOT NULL, farthest_focus_index INTEGER NOT NULL DEFAULT 0,
                last_focus_index INTEGER NOT NULL DEFAULT 0, created_at REAL NOT NULL, updated_at REAL NOT NULL,
                deleted_at REAL, lang TEXT NOT NULL DEFAULT 'en'
            );
            INSERT INTO articles (id, title, raw_body, paragraphs_json, sentence_count, created_at, updated_at)
            VALUES ('legacy', 'Old', 'A. B.', '[["A.","B."]]', 2, 1, 1);
            """
        )
        let userDB = try UserDatabase(path: path) // migrates in place
        let fetched = try XCTUnwrap(try userDB.fetchArticle(id: "legacy"))
        XCTAssertEqual(fetched.blocks, [.paragraph(sentences: ["A.", "B."])])
        XCTAssertEqual(fetched.focusUnits.map(\.text), ["Old", "A.", "B."])
        XCTAssertEqual(fetched.focusUnits[2].paragraphIndex, 0)
        XCTAssertNil(fetched.sourceURL)
    }

    func testInlineFormattedWordsKeepHighlightsWhileCodeMathLinksStayExempt() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()
        _ = try service.collectActiveWord(lemma: "adapt")
        _ = try service.collectActiveWord(lemma: "model")

        let body = """
        # Deep **adapt** Study

        We **adapt** fast, *adapt* well, and ~~adapt~~ old habits; skip `adapt`, $adapt$, [adapt](https://adapt.example.com), and https://adapt.example.com/model today.
        """
        let article = try service.importArticle(title: nil, rawBody: body)
        XCTAssertEqual(article.title, "Deep adapt Study")

        let sentenceUnit = article.focusUnits[1]
        let tokens = service.tokenize(unit: sentenceUnit)
        let highlights = try service.highlightStyles(forTokens: tokens, showExtendedHighlights: true)

        // All 3 styled occurrences of "adapt" (bold, italic, strike) remain lookupable & highlighted.
        let highlightedAdapts = tokens.filter { $0.isWord && $0.normalizedWord == "adapt" && highlights[$0.id] == .unknown }
        XCTAssertEqual(highlightedAdapts.count, 3)

        // None of the exempt occurrences (inline code, inline math, link text, bare URL) are words or highlighted.
        let wordTexts = tokens.filter(\.isWord).map(\.text)
        XCTAssertFalse(wordTexts.contains("https"))
        XCTAssertFalse(wordTexts.contains("example"))
        XCTAssertFalse(wordTexts.contains("model"))

        // Source sentence reverse-lookup also ignores exempt inline occurrences of "model".
        let modelDetail = try service.vocabDetail(lemma: "model", isProperNoun: false)
        XCTAssertTrue(modelDetail.sourceSentences.isEmpty)
        let adaptDetail = try service.vocabDetail(lemma: "adapt", isProperNoun: false)
        XCTAssertFalse(adaptDetail.sourceSentences.isEmpty)
    }

    func testRichHTMLFragmentSupportsHeadingsListsQuotesTablesRulesAndInline() throws {
        let html = """
        <h1>Main</h1>
        <h3>Sub</h3>
        <p>Use <em>italic</em> and <del>old</del> with <code>run()</code>.</p>
        <ol><li>First.</li><li>Second.</li></ol>
        <blockquote><p>Quoted wisdom.</p></blockquote>
        <table><tr><th>Col</th><th>Val</th></tr><tr><td>X</td><td>1</td></tr></table>
        <hr/>
        """
        let service = try TestFixtureBuilder.makeInMemoryService()
        let article = try service.importArticle(title: nil, rawBody: html)
        XCTAssertEqual(article.title, "Main")
        XCTAssertTrue(article.blocks.contains(.heading(level: 3, text: "Sub")))
        XCTAssertTrue(article.blocks.contains(.list(ordered: true, items: [["First."], ["Second."]])))
        XCTAssertTrue(article.blocks.contains(.blockquote(sentences: ["Quoted wisdom."])))
        XCTAssertTrue(article.blocks.contains(.table(header: ["Col", "Val"], rows: [["X", "1"]])))
        XCTAssertTrue(article.blocks.contains(.thematicBreak))
        // Sentence count includes H3 + paragraph + 2 ordered list items + quote = 5; table and hr skipped.
        XCTAssertEqual(article.sentenceCount, 5)
        XCTAssertEqual(service.countSentences(rawBody: html), 6) // includes H1 before title extraction
    }
}
