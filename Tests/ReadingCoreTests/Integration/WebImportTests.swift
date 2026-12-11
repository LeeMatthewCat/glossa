import Foundation
import XCTest
@testable import ReadingCore

final class MockWebFetcher: WebContentFetching, @unchecked Sendable {
    var responses: [String: Result<WebFetchResponse, Error>] = [:]
    private let requestedBox = LockedBox<[URL]>([])
    var requestedURLs: [URL] { requestedBox.value }

    func fetch(url: URL) async throws -> WebFetchResponse {
        requestedBox.withLock { $0.append(url) }
        if let result = responses[url.absoluteString] {
            return try result.get()
        }
        throw WebImportError.httpStatus(404)
    }
}

final class WebImportTests: XCTestCase {
    // Minimal valid 1x1 transparent PNG
    static let samplePNG = Data([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
        0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
        0x42, 0x60, 0x82
    ])

    static let sampleArticleHTML = """
    <!DOCTYPE html>
    <html>
    <head>
      <title>How Memory Works - Tech Blog</title>
      <meta property="og:title" content="How Memory Works">
      <style>body { color: black; }</style>
      <script>console.log("tracking noise");</script>
    </head>
    <body>
      <header class="site-header"><nav><a href="/">Home</a><a href="/about">About</a></nav></header>
      <aside class="sidebar"><h3>Subscribe</h3><p>Newsletter spam content here.</p></aside>
      <div class="ad-banner">Buy widgets now!</div>
      <main>
        <article>
          <h1>How Memory Works</h1>
          <p>Spaced repetition strengthens <strong>durable</strong> recall over weeks. Active retrieval beats passive rereading.</p>
          <h2>Core Principle</h2>
          <ul>
            <li>Review just before forgetting.</li>
            <li>Keep sessions short and focused.</li>
          </ul>
          <blockquote>Memory is the residue of thought.</blockquote>
          <figure>
            <img src="/images/curve.png" alt="Forgetting curve diagram">
          </figure>
          <pre><code class="language-swift">let stability = 2.5</code></pre>
          <p>Read the <a href="/paper">original study</a> for details.</p>
        </article>
      </main>
      <footer>Copyright 2026 Example</footer>
    </body>
    </html>
    """

    func testExtractorRemovesBoilerplateAndPreservesRichBlocks() throws {
        let sourceURL = URL(string: "https://example.com/posts/memory")!
        let preview = try WebArticleExtractor.extract(html: Self.sampleArticleHTML, sourceURL: sourceURL)

        XCTAssertEqual(preview.title, "How Memory Works")
        XCTAssertEqual(preview.sourceURL, "https://example.com/posts/memory")
        // Sentences: 2 in p1 + 1 h2 + 2 li + 1 quote + 1 p2 = 7
        XCTAssertEqual(preview.sentenceCount, 7)
        XCTAssertEqual(preview.imageCount, 1)
        XCTAssertEqual(preview.imageURLs, ["https://example.com/images/curve.png"])

        // Boilerplate must be gone
        XCTAssertFalse(preview.rawBody.contains("Newsletter spam"))
        XCTAssertFalse(preview.rawBody.contains("Buy widgets"))
        XCTAssertFalse(preview.rawBody.contains("Copyright 2026"))
        XCTAssertFalse(preview.rawBody.contains("tracking noise"))

        // Structured blocks preserved
        XCTAssertTrue(preview.blocks.contains(.heading(level: 2, text: "Core Principle")))
        XCTAssertTrue(preview.blocks.contains(.codeBlock(language: "swift", code: "let stability = 2.5")))
        XCTAssertTrue(preview.blocks.contains(.image(
            source: "https://example.com/images/curve.png",
            fileName: nil,
            caption: "Forgetting curve diagram"
        )))
    }

    func testExtractorFallsBackToHighestDensityContainerAndOGTitle() throws {
        let html = """
        <html>
        <head><meta property="og:title" content="Deep Focus Notes"></head>
        <body>
          <div class="navbar"><a href="/a">A</a> <a href="/b">B</a> <a href="/c">C</a></div>
          <div class="content-wrap">
            <p>Long-form reading improves comprehension across complex domains. Deliberate practice builds fluency steadily.</p>
            <p>Short paragraphs with clear structure reduce visual fatigue during evening study sessions.</p>
          </div>
          <div class="comments"><p>User comment noise.</p></div>
        </body>
        </html>
        """
        let preview = try WebArticleExtractor.extract(
            html: html,
            sourceURL: URL(string: "https://notes.example.org/focus")!
        )
        XCTAssertEqual(preview.title, "Deep Focus Notes")
        XCTAssertEqual(preview.sentenceCount, 3)
        XCTAssertFalse(preview.rawBody.contains("User comment noise"))
    }

    func testNormalizeURLValidation() throws {
        XCTAssertEqual(try WebArticleExtractor.normalizeURL("example.com/post").absoluteString, "https://example.com/post")
        XCTAssertEqual(try WebArticleExtractor.normalizeURL("https://example.com/a").absoluteString, "https://example.com/a")
        XCTAssertThrowsError(try WebArticleExtractor.normalizeURL("ftp://example.com/file")) { error in
            XCTAssertEqual(error as? WebImportError, .unsupportedScheme)
        }
        XCTAssertThrowsError(try WebArticleExtractor.normalizeURL("not a url")) { error in
            XCTAssertEqual(error as? WebImportError, .invalidURL)
        }
    }

    func testImageCacheSavesAndDeletesPerArticleDirectory() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("reading-img-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let cache = ArticleImageCache(rootDirectory: tempRoot)
        let fetcher = MockWebFetcher()
        let imgURL = "https://example.com/images/curve.png"
        fetcher.responses[imgURL] = .success(
            WebFetchResponse(data: Self.samplePNG, finalURL: URL(string: imgURL)!, mimeType: "image/png")
        )

        let blocks: [ArticleBlock] = [
            .paragraph(sentences: ["Intro sentence."]),
            .image(source: imgURL, fileName: nil, caption: "Diagram")
        ]
        let cachedBlocks = try await cache.cacheImages(for: blocks, articleId: "art-1", fetcher: fetcher)

        guard case .image(let src, let fileName?, let caption) = cachedBlocks[1] else {
            XCTFail("Expected cached fileName on image block")
            return
        }
        XCTAssertEqual(src, imgURL)
        XCTAssertEqual(caption, "Diagram")
        XCTAssertTrue(fileName.hasSuffix(".png"))

        let storedURL = cache.imageFileURL(articleId: "art-1", fileName: fileName)
        XCTAssertNotNil(storedURL)
        XCTAssertEqual(try Data(contentsOf: storedURL!), Self.samplePNG)

        try cache.deleteImages(for: "art-1")
        XCTAssertNil(cache.imageFileURL(articleId: "art-1", fileName: fileName))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.articleDirectory(for: "art-1").path))
    }

    func testServicePreviewConfirmCachesImageAndDeleteCleansFolder() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("reading-svc-web-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let pageURL = "https://example.com/posts/memory"
        let imgURL = "https://example.com/images/curve.png"
        let fetcher = MockWebFetcher()
        fetcher.responses[pageURL] = .success(
            WebFetchResponse(
                data: Data(Self.sampleArticleHTML.utf8),
                finalURL: URL(string: pageURL)!,
                mimeType: "text/html",
                textEncodingName: "utf-8"
            )
        )
        fetcher.responses[imgURL] = .success(
            WebFetchResponse(
                data: Self.samplePNG,
                finalURL: URL(string: imgURL)!,
                mimeType: "image/png"
            )
        )

        let cache = ArticleImageCache(rootDirectory: tempRoot)
        let service = try ReadingService(
            userDBPath: ":memory:",
            referenceDBPath: nil,
            webFetcher: fetcher,
            imageCache: cache
        )

        // 1. Preview only fetches HTML, never downloads images or saves article
        let preview = try await service.previewWebArticle(urlString: pageURL)
        XCTAssertEqual(preview.title, "How Memory Works")
        XCTAssertEqual(preview.sentenceCount, 7)
        XCTAssertEqual(preview.imageCount, 1)
        XCTAssertEqual(fetcher.requestedURLs.map(\.absoluteString), [pageURL])
        XCTAssertTrue(try service.listArticles().isEmpty)

        // 2. Confirm downloads image, stores article with edited title and sourceURL
        let imported = try await service.importWebArticle(
            preview: preview,
            titleOverride: "Edited: How Memory Works"
        )
        XCTAssertEqual(imported.title, "Edited: How Memory Works")
        XCTAssertEqual(imported.sourceURL, pageURL)
        XCTAssertEqual(imported.sentenceCount, 7)
        XCTAssertEqual(fetcher.requestedURLs.map(\.absoluteString), [pageURL, imgURL])

        let fetched = try XCTUnwrap(try service.getArticle(id: imported.id))
        XCTAssertEqual(fetched.sourceURL, pageURL)
        let imageBlock = fetched.blocks.first { if case .image = $0 { return true }; return false }
        guard case .image(let src, let fileName?, let caption)? = imageBlock else {
            XCTFail("Expected stored image block with cached fileName")
            return
        }
        XCTAssertEqual(src, imgURL)
        XCTAssertEqual(caption, "Forgetting curve diagram")

        let cachedFile = try XCTUnwrap(service.cachedImageURL(articleId: imported.id, fileName: fileName))
        XCTAssertEqual(try Data(contentsOf: cachedFile), Self.samplePNG)

        // 3. Deleting article cleans up the per-article image cache folder
        try service.deleteArticle(id: imported.id)
        XCTAssertNil(try service.getArticle(id: imported.id))
        XCTAssertNil(service.cachedImageURL(articleId: imported.id, fileName: fileName))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.articleDirectory(for: imported.id).path))
    }

    func testServiceImportDegradesGracefullyWhenImageFetchFails() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("reading-svc-imgfail-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let pageURL = "https://example.com/posts/memory"
        let fetcher = MockWebFetcher()
        fetcher.responses[pageURL] = .success(
            WebFetchResponse(
                data: Data(Self.sampleArticleHTML.utf8),
                finalURL: URL(string: pageURL)!,
                mimeType: "text/html"
            )
        )
        // Image URL deliberately missing (404)

        let service = try ReadingService(
            userDBPath: ":memory:",
            referenceDBPath: nil,
            webFetcher: fetcher,
            imageCache: ArticleImageCache(rootDirectory: tempRoot)
        )
        let preview = try await service.previewWebArticle(urlString: pageURL)
        let imported = try await service.importWebArticle(preview: preview)

        let imageBlock = imported.blocks.first { if case .image = $0 { return true }; return false }
        guard case .image(_, let fileName, _)? = imageBlock else {
            XCTFail("Expected image block to be preserved")
            return
        }
        XCTAssertNil(fileName)
    }
}
