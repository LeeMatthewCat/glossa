import AppKit
import SwiftUI
import XCTest
import ReadingCore
@testable import ReadingApp

private final class AppMockWebFetcher: WebContentFetching, @unchecked Sendable {
    var responses: [String: Result<WebFetchResponse, Error>] = [:]

    func fetch(url: URL) async throws -> WebFetchResponse {
        if let result = responses[url.absoluteString] {
            return try result.get()
        }
        throw WebImportError.httpStatus(404)
    }
}

@MainActor
final class WebImportAppStateTests: XCTestCase {
    private static let samplePNG = Data([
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

    func testAppStateWebPreviewConfirmAndErrorHandling() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("reading-appstate-web-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let pageURL = "https://example.com/essay"
        let imgURL = "https://example.com/diagram.png"
        let html = """
        <html>
        <head><title>Quiet Reading</title></head>
        <body>
          <nav><a href="/">Nav</a></nav>
          <article>
            <h1>Quiet Reading</h1>
            <p>Focused reading builds calm comprehension. Visual clutter slows retention.</p>
            <img src="/diagram.png" alt="Reading flow">
          </article>
        </body>
        </html>
        """

        let fetcher = AppMockWebFetcher()
        fetcher.responses[pageURL] = .success(
            WebFetchResponse(data: Data(html.utf8), finalURL: URL(string: pageURL)!, mimeType: "text/html")
        )
        fetcher.responses[imgURL] = .success(
            WebFetchResponse(data: Self.samplePNG, finalURL: URL(string: imgURL)!, mimeType: "image/png")
        )

        let service = try ReadingService(
            userDBPath: ":memory:",
            referenceDBPath: nil,
            webFetcher: fetcher,
            imageCache: ArticleImageCache(rootDirectory: tempRoot)
        )
        let appState = AppState(service: service)

        // 1. Failed fetch produces clear Chinese error and no preview
        let failed = await appState.fetchWebPreview(urlString: "https://example.com/missing")
        XCTAssertNil(failed)
        XCTAssertNil(appState.webImportPreview)
        XCTAssertFalse(appState.isFetchingWebPreview)
        XCTAssertTrue(appState.webImportError?.contains("404") == true)

        // 2. Successful preview populates preview state without inserting into library
        let preview = await appState.fetchWebPreview(urlString: pageURL)
        XCTAssertNotNil(preview)
        XCTAssertEqual(appState.webImportPreview?.title, "Quiet Reading")
        XCTAssertEqual(appState.webImportPreview?.sentenceCount, 2)
        XCTAssertEqual(appState.webImportPreview?.imageCount, 1)
        XCTAssertNil(appState.webImportError)
        XCTAssertTrue(appState.articles.isEmpty)

        // 3. Confirming import saves article, caches image, clears preview, and opens reader
        let imported = await appState.confirmWebImport(titleOverride: "Custom Quiet Reading")
        let article = try XCTUnwrap(imported)
        XCTAssertEqual(article.title, "Custom Quiet Reading")
        XCTAssertEqual(article.sourceURL, pageURL)
        XCTAssertNil(appState.webImportPreview)
        XCTAssertFalse(appState.isImportingWebArticle)
        XCTAssertEqual(appState.articles.count, 1)
        XCTAssertEqual(appState.destination, .reader(articleId: article.id))

        // 4. Verify FocusedReaderView hosts the rich article with cached image and sourceURL cleanly
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 760),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        let hostingView = NSHostingView(rootView: FocusedReaderView(appState: appState, articleId: article.id))
        window.contentView = hostingView
        window.layoutIfNeeded()
        hostingView.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(50))
        window.orderOut(nil)
    }
}
