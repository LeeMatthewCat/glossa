import Foundation
import XCTest
@testable import ReadingCore

/// 網頁 HTML 轉檔引擎壞資料與極端輸入防呆測試（#77 類別 1）。
final class HTMLConversionEdgeCaseTests: XCTestCase {
    private let baseURL = URL(string: "https://edgecase.example.com/posts/broken")!

    func testUnclosedTagsAndMalformedSyntaxDoNotCrashAndPreserveReadableContent() throws {
        let malformedHTML = """
        <!DOCTYPE html>
        <html>
        <head>
          <title>Resilient Parsing Guide</title>
        </head>
        <body>
          <article>
            <h1>Resilient Parsing Guide</h1>
            <div class="prose">
              <p>First paragraph never closes its tag and has <strong>unclosed bold emphasis.
              <p>Second paragraph contains an <a href="/docs">unclosed link and <em>nested italics.
              <ul>
                <li>Unclosed list item one.
                <li>Unclosed list item two with <span>stray span.
              </div></span></p></table>
              <p>Final readable sentence after broken markup.</p>
              <!-- unclosed comment at tail should never leak comment text
        """

        let parsed = HTMLParser.parse(malformedHTML)
        XCTAssertFalse(parsed.children.isEmpty)

        let markdown = HTMLToMarkdown.convert(malformedHTML, baseURL: baseURL)
        XCTAssertTrue(markdown.contains("First paragraph never closes its tag"))
        XCTAssertTrue(markdown.contains("Unclosed list item one."))
        XCTAssertTrue(markdown.contains("Final readable sentence after broken markup."))
        XCTAssertFalse(markdown.contains("unclosed comment at tail"), "未閉合 HTML 註解不應外洩成文章內容")

        let preview = try WebArticleExtractor.extract(html: malformedHTML, sourceURL: baseURL)
        XCTAssertEqual(preview.title, "Resilient Parsing Guide")
        XCTAssertGreaterThanOrEqual(preview.sentenceCount, 3)
        XCTAssertFalse(preview.rawBody.contains("unclosed comment at tail"))

        // 截斷在半途的開標籤、未閉合屬性引號與未閉合 script 也不應當機或外洩腳本
        let truncatedHTML = """
        <article>
          <p>Readable opening sentence before truncation.</p>
          <script>window.__secret = "LEAKED_UNCLOSED_SCRIPT";
          <div class="dangling-open-tag
        """
        let truncatedPreview = try WebArticleExtractor.extract(html: truncatedHTML, sourceURL: baseURL)
        XCTAssertTrue(truncatedPreview.rawBody.contains("Readable opening sentence before truncation."))
        XCTAssertFalse(truncatedPreview.rawBody.contains("LEAKED_UNCLOSED_SCRIPT"))
        XCTAssertFalse(truncatedPreview.rawBody.contains("dangling-open-tag"))

        let unterminatedQuoteHTML = #"<article><p>Safe intro before broken quote.</p><p title="unterminated>trailing text</p></article>"#
        let unterminatedPreview = try WebArticleExtractor.extract(html: unterminatedQuoteHTML, sourceURL: baseURL)
        XCTAssertTrue(unterminatedPreview.rawBody.contains("Safe intro before broken quote."))
    }

    func testUnclosedHeadTagShouldNotSwallowBodyContent() throws {
        // HTML5 規範允許省略 </head>，遇到 <body> 時應自動結束 <head>
        let htmlWithoutClosingHead = """
        <!DOCTYPE html>
        <html>
        <head>
          <title>Valid HTML5 Without Closing Head</title>
        <body>
          <article>
            <p>Body content should remain visible even when closing head tag is omitted.</p>
          </article>
        </body>
        </html>
        """

        let markdown = HTMLToMarkdown.convert(htmlWithoutClosingHead, baseURL: baseURL)

        XCTAssertTrue(
            markdown.contains("Body content should remain visible"),
            "省略 </head> 時不應吞掉 <body> 內文，實際輸出：\(markdown)"
        )
        XCTAssertFalse(
            markdown.contains("Valid HTML5 Without Closing Head"),
            "省略 </head> 時不應把 <head> 內標頭雜訊混入 Markdown 正文：\(markdown)"
        )
        let preview = try WebArticleExtractor.extract(html: htmlWithoutClosingHead, sourceURL: baseURL)
        XCTAssertEqual(preview.title, "Valid HTML5 Without Closing Head")
        XCTAssertTrue(preview.rawBody.contains("Body content should remain visible"))
    }

    func testDeeplyNestedTablesAndListsConvertStably() throws {
        // 30 層巢狀清單
        let listDepth = 30
        let nestedListHTML =
            String(repeating: "<ul><li>Level item.", count: listDepth)
            + " Deepest list leaf."
            + String(repeating: "</li></ul>", count: listDepth)

        // 巢狀表格 + 欄數不齊 + 空列 + 管線字元
        let nestedTableHTML = """
        <table>
          <tr><th>Metric | Name</th><th>Value</th><th>Notes</th></tr>
          <tr></tr>
          <tr>
            <td>Latency</td>
            <td>
              <table>
                <tr><td>Inner A</td><td>Inner B</td></tr>
              </table>
            </td>
          </tr>
          <tr><td>Throughput</td><td>1200</td><td>Extra col 1</td><td>Extra col 2</td></tr>
        </table>
        """

        // 40 層巢狀 div 包裹內文
        let divDepth = 40
        let fullHTML = """
        <html>
        <head><title>Nested Structures</title></head>
        <body>
          <article>
            <h1>Nested Structures</h1>
            \(String(repeating: "<div>", count: divDepth))
              <p>Core prose survives deep wrapper nesting.</p>
              \(nestedListHTML)
              \(nestedTableHTML)
            \(String(repeating: "</div>", count: divDepth))
          </article>
        </body>
        </html>
        """

        let markdown = HTMLToMarkdown.convert(fullHTML, baseURL: baseURL)
        XCTAssertTrue(markdown.contains("Core prose survives deep wrapper nesting."))
        XCTAssertTrue(markdown.contains("Deepest list leaf."))
        XCTAssertTrue(markdown.contains("Metric \\| Name"), "表格內管線符號需跳脫以免破壞 Markdown 表格欄位")
        XCTAssertTrue(markdown.contains("Throughput"))

        let preview = try WebArticleExtractor.extract(html: fullHTML, sourceURL: baseURL)
        XCTAssertEqual(preview.title, "Nested Structures")
        XCTAssertGreaterThanOrEqual(preview.sentenceCount, 2)
        XCTAssertTrue(preview.blocks.contains { block in
            if case .table = block { return true }
            return false
        })
    }

    func testEmbeddedScriptsStylesEventHandlersAndMalformedAttributesAreStripped() throws {
        let hostileHTML = """
        <!DOCTYPE html>
        <html>
        <head>
          <title>Safe Content Extraction</title>
          <STYLE type="text/css">body { background: url(javascript:alert(1)); } .evil { content: "CSS_GARBAGE"; }</STYLE>
          <SCRIPT LANGUAGE="JavaScript">
            var secret = "UPPERCASE_SCRIPT_GARBAGE";
            if (a < b && c > d) { document.write("<p>INJECTED_HTML</p>"); }
          </SCRIPT>
        </head>
        <body onload="alert('BODY_ONLOAD')">
          <noscript><p>NOSCRIPT_GARBAGE</p></noscript>
          <iframe src="https://evil.example/frame">IFRAME_GARBAGE</iframe>
          <svg><script>SVG_SCRIPT_GARBAGE()</script><text>SVG_TEXT</text></svg>
          <article>
            <h1>Safe Content Extraction</h1>
            <p onclick="stealCookies()" onmouseover="evilHover()" attr===broken =orphan>
              Clean English sentence stays intact after stripping handlers.
            </p>
            <p style="display: none;">HIDDEN_STYLE_GARBAGE</p>
            <p aria-hidden="true">ARIA_HIDDEN_GARBAGE</p>
            <p hidden>ATTR_HIDDEN_GARBAGE</p>
            <p>Visit <a href="javascript:alert('XSS_LINK')">clickable label</a> and <a href="https://safe.example/page">safe link</a>.</p>
            <img src="data:image/svg+xml;base64,PHN2Zz48L3N2Zz4=" onerror="alert('IMG_XSS')" alt="inline data img">
            <style>.inline-style { color: red; } /* INLINE_STYLE_GARBAGE */</style>
            <script type="module">console.log("INLINE_SCRIPT_GARBAGE");</script>
          </article>
        </body>
        </html>
        """

        let preview = try WebArticleExtractor.extract(html: hostileHTML, sourceURL: baseURL)
        let body = preview.rawBody

        XCTAssertTrue(body.contains("Clean English sentence stays intact after stripping handlers."))
        XCTAssertTrue(body.contains("clickable label"), "javascript: 連結應保留純文字，不可整個吞掉句子")
        XCTAssertTrue(body.contains("https://safe.example/page"))

        let forbiddenSnippets = [
            "CSS_GARBAGE",
            "UPPERCASE_SCRIPT_GARBAGE",
            "INJECTED_HTML",
            "BODY_ONLOAD",
            "NOSCRIPT_GARBAGE",
            "IFRAME_GARBAGE",
            "SVG_SCRIPT_GARBAGE",
            "stealCookies",
            "evilHover",
            "HIDDEN_STYLE_GARBAGE",
            "ARIA_HIDDEN_GARBAGE",
            "ATTR_HIDDEN_GARBAGE",
            "XSS_LINK",
            "javascript:",
            "IMG_XSS",
            "data:image",
            "INLINE_STYLE_GARBAGE",
            "INLINE_SCRIPT_GARBAGE"
        ]
        for snippet in forbiddenSnippets {
            XCTAssertFalse(body.contains(snippet), "轉檔結果不可殘留腳本或樣式垃圾：\(snippet)")
        }
        XCTAssertTrue(preview.imageURLs.isEmpty, "data: URI 內嵌圖片不應進入遠端圖片清單")
    }

    func testWhitespacePrefixedJavascriptHrefAndJavascriptImageSrcShouldBeSanitized() {
        let html = """
        <article>
          <p><a href="   \t\njavascript:alert(1)">Padded JS Link</a></p>
          <p><a href="  VbScript:msgbox(1)">VB Link</a></p>
          <p><a href=" \u{0007}data:text/html,<script>alert(3)</script>">Data Link</a></p>
          <img src="  javascript:alert(2)" alt="JS Image">
          <img src="\tvbscript:alert(4)" alt="VB Image">
          <img src="   data:image/svg+xml,<svg/>" alt="Data Image">
        </article>
        """
        let markdown = HTMLToMarkdown.convert(html, baseURL: baseURL)
        let lowered = markdown.lowercased()

        XCTAssertFalse(lowered.contains("javascript:"), "轉檔後的 Markdown 不應保留 javascript: 協定：\(markdown)")
        XCTAssertFalse(lowered.contains("vbscript:"), "轉檔後的 Markdown 不應保留 vbscript: 協定：\(markdown)")
        XCTAssertFalse(lowered.contains("data:"), "轉檔後的 Markdown 不應保留 data: 協定：\(markdown)")
        XCTAssertTrue(markdown.contains("Padded JS Link"), "危險連結應保留純文字標籤")
        XCTAssertTrue(markdown.contains("VB Link"), "vbscript 連結應保留純文字標籤")
        XCTAssertTrue(markdown.contains("Data Link"), "data 連結應保留純文字標籤")
        XCTAssertFalse(markdown.contains("JS Image"), "危險圖片來源應整張略過")
        XCTAssertFalse(markdown.contains("VB Image"), "vbscript 圖片來源應整張略過")
        XCTAssertFalse(markdown.contains("Data Image"), "data 圖片來源應整張略過")
    }

    func testWhitespaceOnlyCommentOnlyAndBoilerplateOnlyPagesThrowEmptyContent() {
        let emptyInputs = [
            "",
            "   \t\n\r\n   ",
            "<!-- only a comment --><!-- and another comment -->",
            """
            <!DOCTYPE html>
            <html>
            <head><script>var x = 1;</script><style>p { color: red; }</style></head>
            <body>
              <!-- nothing visible -->
              <nav><a href="/">Home</a><a href="/about">About</a></nav>
              <aside class="sidebar"><p>Subscribe now</p></aside>
              <div class="ad-banner">Buy stuff</div>
              <footer>Copyright 2026</footer>
            </body>
            </html>
            """
        ]

        for (index, html) in emptyInputs.enumerated() {
            if index < 3 {
                XCTAssertEqual(HTMLToMarkdown.convert(html, baseURL: baseURL), "", "純空白或純註解 HTML 應轉成空字串 (case \(index))")
            }
            XCTAssertThrowsError(
                try WebArticleExtractor.extract(html: html, sourceURL: baseURL),
                "無正文內容的網頁應拋出 emptyContent (case \(index))"
            ) { error in
                XCTAssertEqual(error as? WebImportError, .emptyContent)
            }
        }
    }

    func testEncodingAnomaliesAndSpecialOrBrokenHTMLEntities() throws {
        // 1. 常見命名實體、十進位／十六進位數值實體、與各種殘缺／越界實體
        let entityInput = "AT&amp;T &mdash; &#8212; &#x1F680; &nbsp;&ldquo;Hi&rdquo; &amp &&& &; &#; &#x; &unknownEntity; &#999999999; &#x110000; &#xD800;"
        let decoded = HTMLParser.decodeEntities(entityInput)
        XCTAssertTrue(decoded.contains("AT&T"))
        XCTAssertTrue(decoded.contains("—"))
        XCTAssertTrue(decoded.contains("🚀"))
        XCTAssertTrue(decoded.contains("“Hi”"))
        XCTAssertTrue(decoded.contains("&unknownEntity;"), "未知實體應原樣保留且不當機")
        XCTAssertTrue(decoded.contains("&#999999999;"), "超出 Unicode 範圍的數值實體應原樣保留且不當機")
        XCTAssertTrue(decoded.contains("&#xD800;"), "無效 surrogate 數值實體應原樣保留且不當機")

        // 2. 編碼異常：無效 UTF-8 位元組搭配 UTF-8 或未知 charset 宣告，WebFetchResponse 應優雅降級解碼不當機
        let brokenUTF8Bytes = Data([0x3C, 0x70, 0x3E]) // "<p>"
            + Data("Broken bytes ".utf8)
            + Data([0xFF, 0xFE, 0x80, 0xC3, 0x28])
            + Data(" still readable.</p>".utf8)
        let badUTF8Response = WebFetchResponse(
            data: brokenUTF8Bytes,
            finalURL: baseURL,
            mimeType: "text/html",
            textEncodingName: "utf-8"
        )
        let fallbackText = try XCTUnwrap(badUTF8Response.decodedText(), "無效 UTF-8 位元組應降級解碼為 ISO-Latin-1 而不回傳 nil")
        XCTAssertTrue(fallbackText.contains("Broken bytes"))
        XCTAssertTrue(fallbackText.contains("still readable."))

        let bogusCharsetResponse = WebFetchResponse(
            data: Data("<article><p>Caf\u{00E9} notes survive unknown charset.</p></article>".utf8),
            finalURL: baseURL,
            mimeType: "text/html",
            textEncodingName: "x-completely-unknown-encoding-999"
        )
        let bogusDecoded = try XCTUnwrap(bogusCharsetResponse.decodedText())
        let preview = try WebArticleExtractor.extract(html: bogusDecoded, sourceURL: baseURL)
        XCTAssertTrue(preview.rawBody.contains("Café notes survive unknown charset."))

        // 3. ISO-8859-1 編碼的網頁位元組
        let latin1Data = try XCTUnwrap("<article><p>Résumé and naïve ideas.</p></article>".data(using: .isoLatin1))
        let latin1Response = WebFetchResponse(
            data: latin1Data,
            finalURL: baseURL,
            mimeType: "text/html",
            textEncodingName: "iso-8859-1"
        )
        let latin1Text = try XCTUnwrap(latin1Response.decodedText())
        let latin1Preview = try WebArticleExtractor.extract(html: latin1Text, sourceURL: baseURL)
        XCTAssertTrue(latin1Preview.rawBody.contains("Résumé and naïve ideas."))
    }
}
