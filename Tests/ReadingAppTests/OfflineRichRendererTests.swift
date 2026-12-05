import Foundation
import WebKit
import XCTest
@testable import ReadingApp
@testable import ReadingCore

final class OfflineRichRendererTests: XCTestCase {

    // MARK: - Bundled Offline Assets Verification

    func testBundledWebRendererAssetsAreCompleteAndOfflineOnly() throws {
        let assets = try XCTUnwrap(
            OfflineWebRendererAssets.locateDefault(),
            "Expected bundled WebRenderer assets to be locatable via Bundle.module"
        )
        XCTAssertTrue(assets.hasCompleteAssets)
        XCTAssertTrue(FileManager.default.fileExists(atPath: assets.katexJSURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: assets.katexCSSURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: assets.mermaidJSURL.path))
        XCTAssertGreaterThanOrEqual(assets.woff2FontURLs.count, 10)

        // Ensure bundled katex.min.css has zero external HTTP/HTTPS CDN references.
        let css = try String(contentsOf: assets.katexCSSURL, encoding: .utf8)
        XCTAssertFalse(css.contains("http://"))
        XCTAssertFalse(css.contains("https://"))

        // Ensure only woff2 font files are shipped in katex/fonts (no bloated .ttf/.woff duplicates).
        let fontFiles = try FileManager.default.contentsOfDirectory(
            at: assets.katexFontsDirectory,
            includingPropertiesForKeys: nil
        )
        XCTAssertTrue(fontFiles.allSatisfy { $0.pathExtension.lowercased() == "woff2" })

        // Verify safe asset resolution and directory traversal rejection.
        XCTAssertNotNil(assets.resolveAssetFile(relativePath: "/katex/katex.min.js"))
        XCTAssertNotNil(assets.resolveAssetFile(relativePath: "mermaid/mermaid.min.js"))
        XCTAssertNil(assets.resolveAssetFile(relativePath: "../Info.plist"))
        XCTAssertNil(assets.resolveAssetFile(relativePath: "katex/../../Package.swift"))
    }

    func testLocateDefaultSupportsPackagedAppResourcesDirectory() throws {
        let tempResources = FileManager.default.temporaryDirectory
            .appendingPathComponent("app-res-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempResources) }

        let katexDir = tempResources.appendingPathComponent("WebRenderer/katex/fonts", isDirectory: true)
        let mermaidDir = tempResources.appendingPathComponent("WebRenderer/mermaid", isDirectory: true)
        try FileManager.default.createDirectory(at: katexDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: mermaidDir, withIntermediateDirectories: true)
        try Data("js".utf8).write(to: tempResources.appendingPathComponent("WebRenderer/katex/katex.min.js"))
        try Data("css".utf8).write(to: tempResources.appendingPathComponent("WebRenderer/katex/katex.min.css"))
        try Data("font".utf8).write(to: katexDir.appendingPathComponent("KaTeX_Main-Regular.woff2"))
        try Data("mmd".utf8).write(to: mermaidDir.appendingPathComponent("mermaid.min.js"))

        let located = OfflineWebRendererAssets.locateDefault(
            mainResourceURL: tempResources,
            moduleBundleProvider: { nil }
        )
        XCTAssertEqual(located?.rootDirectory.standardizedFileURL, tempResources.appendingPathComponent("WebRenderer").standardizedFileURL)
    }

    // MARK: - 3-Theme CSS & Mermaid Synchronization

    func testAllThreeThemesInjectDistinctHighContrastColorsAndNoCDNLinks() {
        let themes: [AppTheme] = [.paper, .light, .dark]
        var mathHTMLs: [AppTheme: String] = [:]
        var mermaidHTMLs: [AppTheme: String] = [:]

        for theme in themes {
            let palette = OfflineRichRendererTheme.forTheme(theme)
            let mathHTML = OfflineRichHTMLBuilder.buildHTML(
                mode: .mathBlock,
                source: "E = mc^2",
                theme: theme,
                fontSize: 20
            )
            let inlineHTML = OfflineRichHTMLBuilder.buildHTML(
                mode: .inlineMath,
                source: "x^2 + y^2",
                theme: theme,
                fontSize: 20
            )
            let mermaidHTML = OfflineRichHTMLBuilder.buildHTML(
                mode: .mermaidBlock,
                source: "flowchart LR\n  A --> B",
                theme: theme,
                fontSize: 20
            )

            for html in [mathHTML, inlineHTML, mermaidHTML] {
                XCTAssertFalse(html.contains("http://"), "Rendered HTML must never reference http:// CDN")
                XCTAssertFalse(html.contains("https://"), "Rendered HTML must never reference https:// CDN")
                XCTAssertTrue(html.contains("Content-Security-Policy"))
                XCTAssertTrue(html.contains("default-src 'none'"))
                XCTAssertTrue(html.contains("data-theme=\"\(palette.themeName)\""))
                XCTAssertTrue(html.contains(palette.textPrimary))
            }

            XCTAssertTrue(mathHTML.contains("katex/katex.min.css"))
            XCTAssertTrue(mathHTML.contains("katex/katex.min.js"))
            XCTAssertTrue(inlineHTML.contains("--bg: transparent;"))
            XCTAssertTrue(mermaidHTML.contains("mermaid/mermaid.min.js"))
            XCTAssertTrue(mermaidHTML.contains(palette.mermaidNodeBackground))
            XCTAssertTrue(mermaidHTML.contains(palette.mermaidNodeBorder))
            XCTAssertTrue(mermaidHTML.contains(palette.mermaidLineColor))
            XCTAssertTrue(mermaidHTML.contains("darkMode: \(palette.isDark ? "true" : "false")"))

            mathHTMLs[theme] = mathHTML
            mermaidHTMLs[theme] = mermaidHTML
        }

        // Paper, Light, and Dark palettes must each produce distinct styled output.
        XCTAssertNotEqual(mathHTMLs[.paper], mathHTMLs[.light])
        XCTAssertNotEqual(mathHTMLs[.paper], mathHTMLs[.dark])
        XCTAssertNotEqual(mathHTMLs[.light], mathHTMLs[.dark])
        XCTAssertNotEqual(mermaidHTMLs[.paper], mermaidHTMLs[.dark])
    }

    // MARK: - Syntax Error Fallback & Escaping

    func testHTMLBuilderSafelyEscapesScriptTagsAndIncludesFallbackHandling() {
        let maliciousLatex = "</script><script>alert(1)</script> \\invalidcommand{"
        let html = OfflineRichHTMLBuilder.buildHTML(
            mode: .mathBlock,
            source: maliciousLatex,
            theme: .paper,
            fontSize: 20
        )
        XCTAssertFalse(html.contains("</script><script>alert(1)</script>"))
        XCTAssertTrue(html.contains("showFallback"))
        XCTAssertTrue(html.contains("throwOnError: true"))
        XCTAssertTrue(html.contains(OfflineRichRenderMode.mathBlock.fallbackHeadlineZh))

        let mermaidHTML = OfflineRichHTMLBuilder.buildHTML(
            mode: .mermaidBlock,
            source: "graph INVALID >>>",
            theme: .dark,
            fontSize: 20
        )
        XCTAssertTrue(mermaidHTML.contains("mermaid.parse"))
        XCTAssertTrue(mermaidHTML.contains("showFallback"))
        XCTAssertTrue(mermaidHTML.contains(OfflineRichRenderMode.mermaidBlock.fallbackHeadlineZh))

        XCTAssertEqual(
            OfflineRichHTMLBuilder.fallbackNotice(for: .mathBlock, detail: nil),
            "公式語法有誤，已自動降級顯示原始碼"
        )
        XCTAssertEqual(
            OfflineRichHTMLBuilder.fallbackNotice(for: .mermaidBlock, detail: "Parse error"),
            "圖表語法有誤，已自動降級顯示原始碼（Parse error）"
        )
    }

    // MARK: - Live Headless WKWebView Offline Rendering & Error Degradation

    @MainActor
    func testLiveWKWebViewRendersOfflineKaTeXAndDegradesGracefullyOnInvalidSyntax() async throws {
        let assets = try XCTUnwrap(OfflineWebRendererAssets.locateDefault())

        let validResult = try await renderInWebView(
            assets: assets,
            mode: .mathBlock,
            source: "\\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}",
            theme: .paper
        )
        XCTAssertFalse(validResult.failed, "Valid LaTeX should render without error: \(validResult.errorMessage)")
        XCTAssertGreaterThan(validResult.height, 20)

        let inlineResult = try await renderInWebView(
            assets: assets,
            mode: .inlineMath,
            source: "e^{i\\pi} + 1 = 0",
            theme: .light
        )
        XCTAssertFalse(inlineResult.failed, "Valid inline LaTeX should render offline: \(inlineResult.errorMessage)")
        XCTAssertGreaterThan(inlineResult.width, 20)
        XCTAssertGreaterThan(inlineResult.height, 12)

        let invalidResult = try await renderInWebView(
            assets: assets,
            mode: .mathBlock,
            source: "\\begin{unknownEnv} 1 + 2",
            theme: .dark
        )
        XCTAssertTrue(invalidResult.failed, "Invalid LaTeX should trigger graceful fallback")
        XCTAssertGreaterThan(invalidResult.height, 20)
    }

    @MainActor
    func testLiveWKWebViewRendersOfflineMermaidAndDegradesGracefullyOnInvalidSyntax() async throws {
        let assets = try XCTUnwrap(OfflineWebRendererAssets.locateDefault())

        let validResult = try await renderInWebView(
            assets: assets,
            mode: .mermaidBlock,
            source: "flowchart LR\n  A[Read] --> B[Understand]",
            theme: .dark
        )
        XCTAssertFalse(validResult.failed, "Valid Mermaid diagram should render offline: \(validResult.errorMessage)")
        XCTAssertGreaterThan(validResult.height, 40)

        let invalidResult = try await renderInWebView(
            assets: assets,
            mode: .mermaidBlock,
            source: "flowchart LR\n  A --> --> --> ???",
            theme: .light
        )
        XCTAssertTrue(invalidResult.failed, "Invalid Mermaid syntax should trigger graceful fallback")
        XCTAssertGreaterThan(invalidResult.height, 40)
    }

    // MARK: - Helper

    private struct WebRenderProbeResult {
        let width: Double
        let height: Double
        let failed: Bool
        let errorMessage: String
    }

    @MainActor
    private func renderInWebView(
        assets: OfflineWebRendererAssets,
        mode: OfflineRichRenderMode,
        source: String,
        theme: AppTheme
    ) async throws -> WebRenderProbeResult {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(
            OfflineRendererURLSchemeHandler(assets: assets),
            forURLScheme: OfflineWebRendererAssets.scheme
        )

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 320), configuration: config)
        let html = OfflineRichHTMLBuilder.buildHTML(mode: mode, source: source, theme: theme, fontSize: 20)

        return try await withCheckedThrowingContinuation { continuation in
            @MainActor
            final class ProbeHandler: NSObject, WKScriptMessageHandler {
                var continuation: CheckedContinuation<WebRenderProbeResult, Error>?
                var timeoutWorkItem: DispatchWorkItem?
                var webView: WKWebView?

                func finish(with result: Result<WebRenderProbeResult, Error>) {
                    timeoutWorkItem?.cancel()
                    timeoutWorkItem = nil
                    webView?.configuration.userContentController.removeScriptMessageHandler(
                        forName: OfflineRichHTMLBuilder.messageHandlerName
                    )
                    webView = nil
                    guard let cont = continuation else { return }
                    continuation = nil
                    cont.resume(with: result)
                }

                func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
                    guard let body = message.body as? [String: Any] else { return }
                    let result = WebRenderProbeResult(
                        width: (body["width"] as? NSNumber)?.doubleValue ?? 0,
                        height: (body["height"] as? NSNumber)?.doubleValue ?? 0,
                        failed: (body["failed"] as? Bool) ?? false,
                        errorMessage: (body["errorMessage"] as? String) ?? ""
                    )
                    finish(with: .success(result))
                }
            }

            let handler = ProbeHandler()
            handler.continuation = continuation
            handler.webView = webView
            let timeout = DispatchWorkItem {
                MainActor.assumeIsolated {
                    handler.finish(with: .failure(NSError(
                        domain: "OfflineRichRendererTests",
                        code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "Timed out waiting for offline WKWebView metrics for \(mode.rawValue)"]
                    )))
                }
            }
            handler.timeoutWorkItem = timeout
            DispatchQueue.main.asyncAfter(deadline: .now() + 8.0, execute: timeout)

            config.userContentController.add(handler, name: OfflineRichHTMLBuilder.messageHandlerName)
            webView.loadHTMLString(html, baseURL: OfflineWebRendererAssets.baseURL)
        }
    }
}
