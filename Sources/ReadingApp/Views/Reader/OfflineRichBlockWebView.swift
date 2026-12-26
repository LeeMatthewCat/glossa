import AppKit
import Foundation
import ReadingCore
import SwiftUI
import WebKit

// MARK: - Offline Bundled Assets Locator (#34)

public struct OfflineWebRendererAssets: Sendable, Equatable {
    public static let scheme = "reading-offline"
    public static let baseURL = URL(string: "reading-offline://renderer/")!

    public let rootDirectory: URL
    public let hasCompleteAssets: Bool

    public init(rootDirectory: URL) {
        self.rootDirectory = rootDirectory
        let fm = FileManager.default
        let katexJS = rootDirectory.appendingPathComponent("katex/katex.min.js")
        let katexCSS = rootDirectory.appendingPathComponent("katex/katex.min.css")
        let mermaidJS = rootDirectory.appendingPathComponent("mermaid/mermaid.min.js")
        let fontsDir = rootDirectory.appendingPathComponent("katex/fonts", isDirectory: true)
        let hasFonts = ((try? fm.contentsOfDirectory(at: fontsDir, includingPropertiesForKeys: nil)) ?? [])
            .contains { $0.pathExtension.lowercased() == "woff2" }
        self.hasCompleteAssets = fm.fileExists(atPath: katexJS.path)
            && fm.fileExists(atPath: katexCSS.path)
            && fm.fileExists(atPath: mermaidJS.path)
            && hasFonts
    }

    public var katexJSURL: URL { rootDirectory.appendingPathComponent("katex/katex.min.js") }
    public var katexCSSURL: URL { rootDirectory.appendingPathComponent("katex/katex.min.css") }
    public var katexFontsDirectory: URL { rootDirectory.appendingPathComponent("katex/fonts", isDirectory: true) }
    public var mermaidJSURL: URL { rootDirectory.appendingPathComponent("mermaid/mermaid.min.js") }

    public var woff2FontURLs: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: katexFontsDirectory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "woff2" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    public static let sharedDefault: OfflineWebRendererAssets? = locateDefault()

    /// Resolves the `WebRenderer` directory safely for both packaged `.app` bundles and SPM `swift test` / `swift run`.
    public static func locateDefault(
        mainResourceURL: URL? = Bundle.main.resourceURL,
        moduleBundleProvider: (() -> Bundle?)? = nil
    ) -> OfflineWebRendererAssets? {
        var candidates: [URL] = []

        if let resURL = mainResourceURL {
            candidates.append(resURL.appendingPathComponent("WebRenderer", isDirectory: true))
            candidates.append(
                resURL
                    .appendingPathComponent("ReadingApp_ReadingApp.bundle", isDirectory: true)
                    .appendingPathComponent("WebRenderer", isDirectory: true)
            )
        }

        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            candidates.append(
                execDir
                    .appendingPathComponent("ReadingApp_ReadingApp.bundle", isDirectory: true)
                    .appendingPathComponent("WebRenderer", isDirectory: true)
            )
        }

        for dir in candidates {
            let assets = OfflineWebRendererAssets(rootDirectory: dir)
            if assets.hasCompleteAssets {
                return assets
            }
        }

        let moduleBundle = moduleBundleProvider?() ?? safeModuleBundle()
        if let url = moduleBundle?.url(forResource: "WebRenderer", withExtension: nil) {
            let assets = OfflineWebRendererAssets(rootDirectory: url)
            if assets.hasCompleteAssets {
                return assets
            }
        }

        return nil
    }

    private static func safeModuleBundle() -> Bundle? {
        // Only touch Bundle.module when running outside a packaged .app or when the SPM bundle is present.
        let bundleName = "ReadingApp_ReadingApp.bundle"
        let searchParents: [URL?] = [
            Bundle.main.resourceURL,
            Bundle.main.bundleURL,
            Bundle.main.executableURL?.deletingLastPathComponent()
        ]
        for parent in searchParents.compactMap({ $0 }) {
            let candidate = parent.appendingPathComponent(bundleName)
            if let bundle = Bundle(url: candidate) {
                return bundle
            }
        }
        return Bundle.module
    }

    /// Resolves a relative path inside `WebRenderer` while rejecting directory traversal.
    public func resolveAssetFile(relativePath: String) -> URL? {
        let trimmed = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmed.isEmpty, !trimmed.contains("..") else { return nil }
        let rootStandardized = rootDirectory.standardizedFileURL
        let fileURL = rootStandardized.appendingPathComponent(trimmed).standardizedFileURL
        guard fileURL.path.hasPrefix(rootStandardized.path + "/") else { return nil }
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        return fileURL
    }
}

// MARK: - 3-Theme Synchronized CSS & Mermaid Palette (#34)

public struct OfflineRichRendererTheme: Sendable, Equatable {
    public let themeName: String
    public let isDark: Bool
    public let textPrimary: String
    public let textSecondary: String
    public let textMuted: String
    public let cardBackground: String
    public let surfaceSoft: String
    public let borderColor: String
    public let accentColor: String
    public let mermaidNodeBackground: String
    public let mermaidNodeBorder: String
    public let mermaidLineColor: String
    public let mermaidClusterBackground: String
    public let errorBackground: String
    public let errorBorder: String
    public let errorText: String

    public static func forTheme(_ theme: AppTheme) -> OfflineRichRendererTheme {
        switch theme {
        case .paper:
            return OfflineRichRendererTheme(
                themeName: "paper",
                isDark: false,
                textPrimary: "#231E1A",
                textSecondary: "#5B534B",
                textMuted: "#766D64",
                cardBackground: "#FFFFFF",
                surfaceSoft: "#F5EFE4",
                borderColor: "#D8D1C5",
                accentColor: "#8C4A27",
                mermaidNodeBackground: "#F5EFE4",
                mermaidNodeBorder: "#8C4A27",
                mermaidLineColor: "#5B534B",
                mermaidClusterBackground: "#FAF7F0",
                errorBackground: "#FBF0EE",
                errorBorder: "#D64545",
                errorText: "#9E2A2B"
            )
        case .light:
            return OfflineRichRendererTheme(
                themeName: "light",
                isDark: false,
                textPrimary: "#111827",
                textSecondary: "#4B5563",
                textMuted: "#6B7280",
                cardBackground: "#FFFFFF",
                surfaceSoft: "#F4F6F8",
                borderColor: "#CBD2DB",
                accentColor: "#1E293B",
                mermaidNodeBackground: "#F4F6F8",
                mermaidNodeBorder: "#1E293B",
                mermaidLineColor: "#4B5563",
                mermaidClusterBackground: "#F9FAFB",
                errorBackground: "#F8E8E8",
                errorBorder: "#B84242",
                errorText: "#8E2828"
            )
        case .dark:
            return OfflineRichRendererTheme(
                themeName: "dark",
                isDark: true,
                textPrimary: "#ECECEF",
                textSecondary: "#A8A8B3",
                textMuted: "#7C7C87",
                cardBackground: "#1E1E21",
                surfaceSoft: "#252529",
                borderColor: "#3E3E45",
                accentColor: "#7BA7E1",
                mermaidNodeBackground: "#252529",
                mermaidNodeBorder: "#7BA7E1",
                mermaidLineColor: "#A8A8B3",
                mermaidClusterBackground: "#18181A",
                errorBackground: "#382124",
                errorBorder: "#DF6B6B",
                errorText: "#F29999"
            )
        }
    }
}

// MARK: - Pure HTML & Fallback Builder (Testable)

public enum OfflineRichRenderMode: String, Sendable, Equatable {
    case mathBlock
    case inlineMath
    case mermaidBlock

    public var fallbackHeadlineZh: String {
        switch self {
        case .mathBlock, .inlineMath:
            return "公式語法有誤，已自動降級顯示原始碼"
        case .mermaidBlock:
            return "圖表語法有誤，已自動降級顯示原始碼"
        }
    }
}

public enum OfflineRichHTMLBuilder {
    public static let messageHandlerName = "rendererMetrics"

    /// Strict CSP ensuring zero external network or CDN requests.
    public static let contentSecurityPolicy =
        "default-src 'none'; script-src 'unsafe-inline' reading-offline:; style-src 'unsafe-inline' reading-offline:; font-src reading-offline: data:; img-src data: reading-offline:;"

    public static func buildHTML(
        mode: OfflineRichRenderMode,
        source: String,
        theme: AppTheme,
        fontSize: CGFloat
    ) -> String {
        let palette = OfflineRichRendererTheme.forTheme(theme)
        switch mode {
        case .mathBlock:
            return buildMathHTML(
                latex: source,
                displayMode: true,
                palette: palette,
                fontSize: max(15, fontSize * 0.96),
                fallbackTitle: mode.fallbackHeadlineZh
            )
        case .inlineMath:
            return buildMathHTML(
                latex: source,
                displayMode: false,
                palette: palette,
                fontSize: max(13, fontSize * 0.94),
                fallbackTitle: mode.fallbackHeadlineZh
            )
        case .mermaidBlock:
            return buildMermaidHTML(
                source: source,
                palette: palette,
                fontSize: max(13, fontSize * 0.78),
                fallbackTitle: mode.fallbackHeadlineZh
            )
        }
    }

    /// Pure fallback state descriptor when assets are unavailable or a syntax error is reported.
    public static func fallbackNotice(for mode: OfflineRichRenderMode, detail: String?) -> String {
        let cleaned = detail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if cleaned.isEmpty {
            return mode.fallbackHeadlineZh
        }
        return "\(mode.fallbackHeadlineZh)（\(cleaned)）"
    }

    /// Encodes a Swift string into a safe JS string literal (escaping `<`, `>`, `&`, line separators).
    public static func jsStringLiteral(_ value: String) -> String {
        guard let data = try? JSONEncoder().encode(value),
              var json = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        json = json
            .replacingOccurrences(of: "<", with: "\\u003C")
            .replacingOccurrences(of: ">", with: "\\u003E")
            .replacingOccurrences(of: "&", with: "\\u0026")
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        return json
    }

    private static func buildMathHTML(
        latex: String,
        displayMode: Bool,
        palette: OfflineRichRendererTheme,
        fontSize: CGFloat,
        fallbackTitle: String
    ) -> String {
        let escapedSource = jsStringLiteral(latex)
        let escapedFallbackTitle = jsStringLiteral(fallbackTitle)
        let bgCSS = displayMode ? palette.cardBackground : "transparent"
        let paddingCSS = displayMode ? "16px 18px" : "2px 4px"
        let overflowCSS = displayMode ? "overflow-x: auto; overflow-y: hidden;" : "overflow: hidden;"
        let rootDisplayCSS = displayMode
            ? "display: block; width: 100%; text-align: center;"
            : "display: inline-flex; align-items: baseline; white-space: nowrap;"

        let extraCSS = """
            html, body { line-height: 1.45; \(overflowCSS) }
            #root { \(rootDisplayCSS) padding: \(paddingCSS); }
            .katex { color: var(--fg); font-size: 1.05em; }
            .katex-display { margin: 0.25em 0; overflow-x: auto; overflow-y: hidden; }
            .inline-fallback {
              display: inline-block; font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
              font-size: 0.88em; color: var(--err-fg); background: var(--err-bg);
              border: 1px solid var(--err-border); border-radius: 4px; padding: 1px 5px;
            }
            """
        let renderScript = """
            const displayMode = \(displayMode ? "true" : "false");
            function heightExpr(rect) { return Math.ceil(Math.max(rect.height, displayMode ? document.body.scrollHeight : rect.height)); }
            function showFallback(err) {
              root.innerHTML = "";
              const msg = (err && err.message) ? String(err.message) : "Syntax error";
              if (displayMode) { appendFallbackCard(); }
              else {
                const span = document.createElement('span');
                span.className = 'inline-fallback';
                span.textContent = source;
                root.appendChild(span);
              }
              report(true, msg);
            }
            try {
              if (typeof katex === 'undefined') { throw new Error('KaTeX engine unavailable'); }
              katex.render(source, root, { displayMode: displayMode, throwOnError: true, strict: 'ignore', trust: false });
              report(false, "");
            } catch (err) { showFallback(err); }
            """
        return buildHTMLShell(
            palette: palette,
            bgCSS: bgCSS,
            fontSize: fontSize,
            headExtra: #"<link rel="stylesheet" href="katex/katex.min.css">"#,
            extraCSS: extraCSS,
            scriptSrc: "katex/katex.min.js",
            escapedSource: escapedSource,
            escapedFallbackTitle: escapedFallbackTitle,
            waitFontsReady: true,
            renderBodyJS: renderScript
        )
    }

    private static func buildMermaidHTML(
        source: String,
        palette: OfflineRichRendererTheme,
        fontSize: CGFloat,
        fallbackTitle: String
    ) -> String {
        let escapedSource = jsStringLiteral(source)
        let escapedFallbackTitle = jsStringLiteral(fallbackTitle)
        let extraCSS = """
            html, body { font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; overflow-x: auto; overflow-y: hidden; }
            #root { padding: 16px 18px; width: 100%; display: flex; justify-content: center; align-items: center; }
            #root svg { max-width: 100%; height: auto; display: block; }
            .fallback-card { width: 100%; padding: 12px 14px; }
            .fallback-title { font-size: 12.5px; }
            .fallback-code { line-height: 1.5; }
            """
        let renderScript = """
            function heightExpr(rect) { return Math.ceil(Math.max(rect.height, document.body.scrollHeight, 60)); }
            function showFallback(err) {
              root.innerHTML = "";
              const msg = (err && err.message) ? String(err.message) : "Diagram syntax error";
              appendFallbackCard();
              report(true, msg);
            }
            async function renderDiagram() {
              try {
                if (typeof mermaid === 'undefined') { throw new Error('Mermaid engine unavailable'); }
                mermaid.initialize({
                  startOnLoad: false,
                  securityLevel: 'strict',
                  theme: 'base',
                  darkMode: \(palette.isDark ? "true" : "false"),
                  fontFamily: '-apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif',
                  themeVariables: {
                    darkMode: \(palette.isDark ? "true" : "false"),
                    background: '\(palette.cardBackground)',
                    primaryColor: '\(palette.mermaidNodeBackground)',
                    primaryTextColor: '\(palette.textPrimary)',
                    primaryBorderColor: '\(palette.mermaidNodeBorder)',
                    secondaryColor: '\(palette.surfaceSoft)',
                    secondaryTextColor: '\(palette.textPrimary)',
                    secondaryBorderColor: '\(palette.borderColor)',
                    tertiaryColor: '\(palette.mermaidClusterBackground)',
                    tertiaryTextColor: '\(palette.textPrimary)',
                    lineColor: '\(palette.mermaidLineColor)',
                    textColor: '\(palette.textPrimary)',
                    mainBkg: '\(palette.mermaidNodeBackground)',
                    nodeBorder: '\(palette.mermaidNodeBorder)',
                    clusterBkg: '\(palette.mermaidClusterBackground)',
                    clusterBorder: '\(palette.borderColor)',
                    edgeLabelBackground: '\(palette.cardBackground)',
                    actorBkg: '\(palette.mermaidNodeBackground)',
                    actorBorder: '\(palette.mermaidNodeBorder)',
                    actorTextColor: '\(palette.textPrimary)',
                    actorLineColor: '\(palette.mermaidLineColor)',
                    signalColor: '\(palette.mermaidLineColor)',
                    signalTextColor: '\(palette.textPrimary)',
                    noteBkgColor: '\(palette.surfaceSoft)',
                    noteTextColor: '\(palette.textPrimary)',
                    noteBorderColor: '\(palette.borderColor)',
                    labelTextColor: '\(palette.textPrimary)'
                  }
                });
                await mermaid.parse(source);
                const id = 'mmd-' + Math.random().toString(36).slice(2, 10);
                const result = await mermaid.render(id, source);
                root.innerHTML = result.svg;
                if (typeof result.bindFunctions === 'function') { result.bindFunctions(root); }
                report(false, "");
              } catch (err) { showFallback(err); }
            }
            renderDiagram();
            """
        return buildHTMLShell(
            palette: palette,
            bgCSS: palette.cardBackground,
            fontSize: fontSize,
            headExtra: "",
            extraCSS: extraCSS,
            scriptSrc: "mermaid/mermaid.min.js",
            escapedSource: escapedSource,
            escapedFallbackTitle: escapedFallbackTitle,
            waitFontsReady: false,
            renderBodyJS: renderScript
        )
    }

    private static func buildHTMLShell(
        palette: OfflineRichRendererTheme,
        bgCSS: String,
        fontSize: CGFloat,
        headExtra: String,
        extraCSS: String,
        scriptSrc: String,
        escapedSource: String,
        escapedFallbackTitle: String,
        waitFontsReady: Bool,
        renderBodyJS: String
    ) -> String {
        let rafHook = waitFontsReady
            ? "requestAnimationFrame(() => { send(); if (document.fonts && document.fonts.ready) { document.fonts.ready.then(send); } });"
            : "requestAnimationFrame(send);"
        return """
        <!DOCTYPE html>
        <html data-theme="\(palette.themeName)">
        <head>
          <meta charset="utf-8">
          <meta http-equiv="Content-Security-Policy" content="\(contentSecurityPolicy)">
          \(headExtra)
          <style>
            :root {
              --fg: \(palette.textPrimary); --fg-secondary: \(palette.textSecondary); --fg-muted: \(palette.textMuted);
              --bg: \(bgCSS); --surface-soft: \(palette.surfaceSoft); --border: \(palette.borderColor);
              --accent: \(palette.accentColor); --err-bg: \(palette.errorBackground);
              --err-border: \(palette.errorBorder); --err-fg: \(palette.errorText);
            }
            * { box-sizing: border-box; }
            html, body {
              margin: 0; padding: 0; background: var(--bg); color: var(--fg);
              font-size: \(String(format: "%.1f", fontSize))px; -webkit-font-smoothing: antialiased;
            }
            .fallback-card {
              text-align: left; background: var(--err-bg); border: 1px solid var(--err-border);
              border-radius: 8px; padding: 10px 12px; font-family: -apple-system, BlinkMacSystemFont, sans-serif;
            }
            .fallback-title { font-size: 12px; font-weight: 600; color: var(--err-fg); margin-bottom: 6px; }
            .fallback-code {
              margin: 0; white-space: pre-wrap; word-break: break-word;
              font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 13px; color: var(--fg);
            }
            \(extraCSS)
          </style>
        </head>
        <body>
          <div id="root"></div>
          <script src="\(scriptSrc)"></script>
          <script>
            (function() {
              const source = \(escapedSource);
              const fallbackTitle = \(escapedFallbackTitle);
              const root = document.getElementById('root');
              let lastFailed = false;
              let lastError = "";
              function report(failed, errorMessage) {
                lastFailed = !!failed;
                lastError = errorMessage || "";
                const send = () => {
                  const rect = root.getBoundingClientRect();
                  const height = heightExpr(rect);
                  const width = Math.ceil(Math.max(rect.width, root.scrollWidth));
                  if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(messageHandlerName)) {
                    window.webkit.messageHandlers.\(messageHandlerName).postMessage({
                      height: height, width: width, failed: lastFailed, errorMessage: lastError
                    });
                  }
                };
                setTimeout(send, 0);
                \(rafHook)
              }
              function appendFallbackCard() {
                const card = document.createElement('div'); card.className = 'fallback-card';
                const title = document.createElement('div'); title.className = 'fallback-title'; title.textContent = fallbackTitle;
                const pre = document.createElement('pre'); pre.className = 'fallback-code'; pre.textContent = source;
                card.appendChild(title); card.appendChild(pre); root.appendChild(card);
              }
              \(renderBodyJS)
              if (typeof ResizeObserver !== 'undefined') {
                new ResizeObserver(() => report(lastFailed, lastError)).observe(root);
              }
            })();
          </script>
        </body>
        </html>
        """
    }
}

// MARK: - Offline WKURLSchemeHandler

final class OfflineRendererURLSchemeHandler: NSObject, WKURLSchemeHandler {
    private let assets: OfflineWebRendererAssets

    init(assets: OfflineWebRendererAssets) {
        self.assets = assets
    }

    private static func mappedData(for fileURL: URL) -> Data? {
        try? Data(contentsOf: fileURL, options: [.mappedIfSafe])
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              url.scheme == OfflineWebRendererAssets.scheme,
              let fileURL = assets.resolveAssetFile(relativePath: url.path),
              let data = Self.mappedData(for: fileURL) else {
            let error = NSError(
                domain: NSURLErrorDomain,
                code: NSURLErrorFileDoesNotExist,
                userInfo: [NSLocalizedDescriptionKey: "Offline renderer asset not found."]
            )
            urlSchemeTask.didFailWithError(error)
            return
        }

        let mimeType = Self.mimeType(for: fileURL.pathExtension)
        let response = URLResponse(
            url: url,
            mimeType: mimeType,
            expectedContentLength: data.count,
            textEncodingName: mimeType.hasPrefix("text/") || mimeType.contains("javascript") ? "utf-8" : nil
        )
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}

    static func mimeType(for pathExtension: String) -> String {
        switch pathExtension.lowercased() {
        case "js", "mjs": return "application/javascript"
        case "css": return "text/css"
        case "woff2": return "font/woff2"
        case "woff": return "font/woff"
        case "ttf": return "font/ttf"
        case "svg": return "image/svg+xml"
        case "html": return "text/html"
        default: return "application/octet-stream"
        }
    }
}

// MARK: - Non-Scrolling WKWebView & Weak Message Proxy

private final class NonScrollingOfflineWebView: WKWebView {
    override func scrollWheel(with event: NSEvent) {
        // Forward vertical scrolling to the outer SwiftUI ScrollView so the reader never traps scroll.
        if abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) {
            nextResponder?.scrollWheel(with: event)
            return
        }
        super.scrollWheel(with: event)
    }
}

@MainActor
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?

    init(_ target: any WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

// MARK: - Snapshot Cache & SwiftUI Representable for Offline KaTeX & Mermaid

@MainActor
private final class OfflineRichSnapshotEntry: NSObject {
    let image: NSImage
    let width: CGFloat
    let height: CGFloat

    init(image: NSImage, width: CGFloat, height: CGFloat) {
        self.image = image
        self.width = width
        self.height = height
    }
}

@MainActor
enum OfflineRichSnapshotCache {
    private static let cache: NSCache<NSString, OfflineRichSnapshotEntry> = {
        let c = NSCache<NSString, OfflineRichSnapshotEntry>()
        c.totalCostLimit = 20 * 1024 * 1024
        return c
    }()

    static func cacheKey(
        mode: OfflineRichRenderMode,
        theme: AppTheme,
        fontSize: CGFloat,
        pageZoom: CGFloat = 1.0,
        source: String
    ) -> String {
        "\(mode.rawValue)|\(theme.rawValue)|\(Int(fontSize.rounded()))|\(Int((pageZoom * 100).rounded()))|\(source)"
    }

    fileprivate static func entry(for key: String) -> OfflineRichSnapshotEntry? {
        cache.object(forKey: key as NSString)
    }

    fileprivate static func store(_ image: NSImage, width: CGFloat, height: CGFloat, for key: String) {
        let cost: Int
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            cost = max(1, cg.bytesPerRow * cg.height)
        } else {
            cost = max(1, Int(ceil(image.size.width * image.size.height * 4)))
        }
        cache.setObject(OfflineRichSnapshotEntry(image: image, width: width, height: height), forKey: key as NSString, cost: cost)
    }

    static func clear() {
        cache.removeAllObjects()
    }
}

private struct OfflineWebRendererRepresentable: NSViewRepresentable {
    let assets: OfflineWebRendererAssets
    let mode: OfflineRichRenderMode
    let source: String
    let theme: AppTheme
    let fontSize: CGFloat
    let pageZoom: CGFloat
    let onMetricsChange: (CGFloat, CGFloat, Bool) -> Void
    let onSnapshotReady: (NSImage, CGFloat, CGFloat) -> Void

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var lastRenderKey: String = ""
        var onMetricsChange: (CGFloat, CGFloat, Bool) -> Void
        var onSnapshotReady: (NSImage, CGFloat, CGFloat) -> Void
        var mode: OfflineRichRenderMode
        var pageZoom: CGFloat
        weak var webView: WKWebView?
        private var snapshotTask: Task<Void, Never>?

        init(
            mode: OfflineRichRenderMode,
            pageZoom: CGFloat,
            onMetricsChange: @escaping (CGFloat, CGFloat, Bool) -> Void,
            onSnapshotReady: @escaping (NSImage, CGFloat, CGFloat) -> Void
        ) {
            self.mode = mode
            self.pageZoom = max(0.5, pageZoom)
            self.onMetricsChange = onMetricsChange
            self.onSnapshotReady = onSnapshotReady
        }

        func cancelSnapshot() {
            snapshotTask?.cancel()
            snapshotTask = nil
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == OfflineRichHTMLBuilder.messageHandlerName,
                  let body = message.body as? [String: Any] else {
                return
            }
            let rawHeight = (body["height"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
            let rawWidth = (body["width"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
            let failed = (body["failed"] as? Bool) ?? false
            if rawHeight > 0 {
                let zoom = max(0.5, pageZoom)
                let scaledWidth = ceil(rawWidth * zoom)
                let scaledHeight = ceil(rawHeight * zoom)
                onMetricsChange(scaledWidth, scaledHeight, failed)
                scheduleSnapshotIfEligible(scaledWidth: scaledWidth, scaledHeight: scaledHeight, failed: failed)
            }
        }

        private func scheduleSnapshotIfEligible(scaledWidth: CGFloat, scaledHeight: CGFloat, failed: Bool) {
            guard !failed else { return }
            let renderKey = lastRenderKey
            let isInline = (mode == .inlineMath)
            snapshotTask?.cancel()
            snapshotTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled,
                      let self,
                      self.lastRenderKey == renderKey,
                      let webView = self.webView,
                      webView.window != nil else { return }
                let canSnapshot = isInline || (scaledWidth <= max(webView.bounds.width, 1) + 4)
                guard canSnapshot else { return }
                webView.takeSnapshot(with: nil) { [weak self] image, error in
                    guard error == nil,
                          let self,
                          self.lastRenderKey == renderKey,
                          let image,
                          image.size.width >= 4,
                          image.size.height >= 4 else { return }
                    OfflineRichSnapshotCache.store(image, width: scaledWidth, height: scaledHeight, for: renderKey)
                    self.onSnapshotReady(image, scaledWidth, scaledHeight)
                }
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            // Allow only initial local HTML load; never navigate out to external URLs.
            if let url = navigationAction.request.url,
               url.scheme == OfflineWebRendererAssets.scheme || url.absoluteString == "about:blank" {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(mode: mode, pageZoom: pageZoom, onMetricsChange: onMetricsChange, onSnapshotReady: onSnapshotReady)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(
            OfflineRendererURLSchemeHandler(assets: assets),
            forURLScheme: OfflineWebRendererAssets.scheme
        )
        config.userContentController.add(
            WeakScriptMessageHandler(context.coordinator),
            name: OfflineRichHTMLBuilder.messageHandlerName
        )

        let webView = NonScrollingOfflineWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.pageZoom = max(0.5, pageZoom)
        context.coordinator.webView = webView
        loadIfNeeded(webView, coordinator: context.coordinator)
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        let clampedZoom = max(0.5, pageZoom)
        context.coordinator.mode = mode
        context.coordinator.pageZoom = clampedZoom
        context.coordinator.onMetricsChange = onMetricsChange
        context.coordinator.onSnapshotReady = onSnapshotReady
        context.coordinator.webView = nsView
        if abs(nsView.pageZoom - clampedZoom) > 0.001 {
            nsView.pageZoom = clampedZoom
        }
        loadIfNeeded(nsView, coordinator: context.coordinator)
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        coordinator.cancelSnapshot()
        nsView.configuration.userContentController.removeScriptMessageHandler(
            forName: OfflineRichHTMLBuilder.messageHandlerName
        )
    }

    private func loadIfNeeded(_ webView: WKWebView, coordinator: Coordinator) {
        let clampedZoom = max(0.5, pageZoom)
        let key = OfflineRichSnapshotCache.cacheKey(
            mode: mode,
            theme: theme,
            fontSize: fontSize,
            pageZoom: clampedZoom,
            source: source
        )
        guard coordinator.lastRenderKey != key else { return }
        coordinator.cancelSnapshot()
        coordinator.lastRenderKey = key
        if abs(webView.pageZoom - clampedZoom) > 0.001 {
            webView.pageZoom = clampedZoom
        }
        let html = OfflineRichHTMLBuilder.buildHTML(
            mode: mode,
            source: source,
            theme: theme,
            fontSize: fontSize
        )
        webView.loadHTMLString(html, baseURL: OfflineWebRendererAssets.baseURL)
    }
}

// MARK: - Block View (Math Block & Mermaid Block)

struct OfflineRichBlockWebView: View {
    @Environment(\.interfaceScale) private var uiScale

    let mode: OfflineRichRenderMode
    let title: String
    let source: String
    let baseBodySize: CGFloat
    let theme: AppTheme
    let palette: ThemePalette

    @State private var renderedHeight: CGFloat
    @State private var renderedKey: String
    @State private var renderFailed: Bool = false
    @State private var snapshotImage: NSImage? = nil
    @State private var snapshotKey: String = ""

    private let assets: OfflineWebRendererAssets?
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    init(
        mode: OfflineRichRenderMode,
        title: String,
        source: String,
        baseBodySize: CGFloat,
        theme: AppTheme,
        palette: ThemePalette,
        assets: OfflineWebRendererAssets? = OfflineWebRendererAssets.sharedDefault
    ) {
        self.mode = mode
        self.title = title
        self.source = source
        self.baseBodySize = baseBodySize
        self.theme = theme
        self.palette = palette
        self.assets = assets
        let key = OfflineRichSnapshotCache.cacheKey(mode: mode, theme: theme, fontSize: baseBodySize, source: source)
        let cached = OfflineRichSnapshotCache.entry(for: key)
        self._renderedHeight = State(initialValue: cached.map { max(56, min($0.height + 4, 2400)) } ?? (mode == .mermaidBlock ? 180 : 76))
        self._renderedKey = State(initialValue: cached == nil ? "" : key)
        self._snapshotImage = State(initialValue: cached?.image)
        self._snapshotKey = State(initialValue: cached == nil ? "" : key)
    }

    var body: some View {
        let currentKey = OfflineRichSnapshotCache.cacheKey(
            mode: mode,
            theme: theme,
            fontSize: baseBodySize,
            pageZoom: uiScale,
            source: source
        )
        let cachedEntry = OfflineRichSnapshotCache.entry(for: currentKey)
        let cachedImage: NSImage? = (snapshotKey == currentKey ? snapshotImage : nil) ?? cachedEntry?.image
        let minHeight = s.pt(56)
        let heightPad = s.pt(4)
        let maxHeight = max(2400, s.pt(2400))
        let displayHeight: CGFloat = {
            if let cachedEntry {
                return max(minHeight, min(cachedEntry.height + heightPad, maxHeight))
            }
            if renderedKey == currentKey {
                return renderedHeight
            }
            return s.pt(mode == .mermaidBlock ? 180 : 76)
        }()
        let effectiveRenderFailed = (cachedImage == nil) && (renderedKey == currentKey) && renderFailed

        SkippedVisualBlockContainer(
            title: title,
            statusText: effectiveRenderFailed ? "語法降級 · 方向鍵自動跳過" : "方向鍵自動跳過",
            isErrorStatus: effectiveRenderFailed,
            palette: palette
        ) {
            if let assets, assets.hasCompleteAssets {
                if let cachedImage {
                    Image(nsImage: cachedImage)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .frame(height: displayHeight)
                        .background(palette.bgSurface)
                } else {
                    OfflineWebRendererRepresentable(
                        assets: assets,
                        mode: mode,
                        source: source,
                        theme: theme,
                        fontSize: baseBodySize,
                        pageZoom: uiScale,
                        onMetricsChange: { _, height, failed in
                            let clamped = max(minHeight, min(height + heightPad, maxHeight))
                            if renderedKey != currentKey || abs(clamped - renderedHeight) > 1 {
                                renderedKey = currentKey
                                renderedHeight = clamped
                            }
                            if renderFailed != failed { renderFailed = failed }
                        },
                        onSnapshotReady: { image, _, height in
                            let clamped = max(minHeight, min(height + heightPad, maxHeight))
                            if renderedKey != currentKey || abs(clamped - renderedHeight) > 1 {
                                renderedKey = currentKey
                                renderedHeight = clamped
                            }
                            snapshotKey = currentKey
                            snapshotImage = image
                        }
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: displayHeight)
                    .background(palette.bgSurface)
                }
            } else {
                missingAssetsFallbackView
            }
        }
    }

    private var missingAssetsFallbackView: some View {
        VStack(alignment: .leading, spacing: s.pt(6)) {
            Text(OfflineRichHTMLBuilder.fallbackNotice(for: mode, detail: "找不到本機離線渲染資源"))
                .font(s.font(12, weight: .medium))
                .foregroundStyle(palette.hlUnknownInk)
            Text(source)
                .font(s.font(max(13, baseBodySize * 0.72), design: .monospaced))
                .foregroundStyle(palette.inkPrimary)
                .glossaTextSelection()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, s.pt(16))
        .padding(.vertical, s.pt(14))
        .background(palette.bgSurface)
    }
}

// MARK: - Inline Math View ($ ... $)

struct OfflineInlineMathWebView: View {
    @Environment(\.interfaceScale) private var uiScale

    let latex: String
    let fontSize: CGFloat
    let theme: AppTheme
    let palette: ThemePalette

    @State private var measuredWidth: CGFloat
    @State private var measuredHeight: CGFloat
    @State private var measuredKey: String
    @State private var snapshotImage: NSImage? = nil
    @State private var snapshotKey: String = ""

    private let assets: OfflineWebRendererAssets?
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    init(
        latex: String,
        fontSize: CGFloat,
        theme: AppTheme,
        palette: ThemePalette,
        assets: OfflineWebRendererAssets? = OfflineWebRendererAssets.sharedDefault
    ) {
        self.latex = latex
        self.fontSize = fontSize
        self.theme = theme
        self.palette = palette
        self.assets = assets
        let key = OfflineRichSnapshotCache.cacheKey(mode: .inlineMath, theme: theme, fontSize: fontSize, source: latex)
        let cached = OfflineRichSnapshotCache.entry(for: key)
        let estimatedW = max(24, min(CGFloat(latex.count) * fontSize * 0.56 + 16, 480))
        self._measuredWidth = State(initialValue: cached.map { max(18, min($0.width + 4, 620)) } ?? estimatedW)
        self._measuredHeight = State(initialValue: cached.map { max(20, min($0.height + 2, 140)) } ?? max(24, fontSize * 1.45))
        self._measuredKey = State(initialValue: cached == nil ? "" : key)
        self._snapshotImage = State(initialValue: cached?.image)
        self._snapshotKey = State(initialValue: cached == nil ? "" : key)
    }

    var body: some View {
        let currentKey = OfflineRichSnapshotCache.cacheKey(
            mode: .inlineMath,
            theme: theme,
            fontSize: fontSize,
            pageZoom: uiScale,
            source: latex
        )
        let cachedEntry = OfflineRichSnapshotCache.entry(for: currentKey)
        let cachedImage: NSImage? = (snapshotKey == currentKey ? snapshotImage : nil) ?? cachedEntry?.image
        let minWidth = s.pt(18)
        let maxWidth = max(620, s.pt(620))
        let widthPad = s.pt(4)
        let minHeight = s.pt(20)
        let maxHeight = max(140, s.pt(140))
        let heightPad = s.pt(2)
        let scaledFontSize = s.fontSize(fontSize)
        let estimatedW = max(s.pt(24), min(CGFloat(latex.count) * scaledFontSize * 0.56 + s.pt(16), s.pt(480)))
        let estimatedH = max(s.pt(24), scaledFontSize * 1.45)
        let displayWidth: CGFloat = {
            if let cachedEntry {
                return max(minWidth, min(cachedEntry.width + widthPad, maxWidth))
            }
            if measuredKey == currentKey {
                return measuredWidth
            }
            return estimatedW
        }()
        let displayHeight: CGFloat = {
            if let cachedEntry {
                return max(minHeight, min(cachedEntry.height + heightPad, maxHeight))
            }
            if measuredKey == currentKey {
                return measuredHeight
            }
            return estimatedH
        }()

        if let assets, assets.hasCompleteAssets {
            if let cachedImage {
                Image(nsImage: cachedImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: displayWidth, height: displayHeight)
                    .allowsHitTesting(false)
            } else {
                OfflineWebRendererRepresentable(
                    assets: assets,
                    mode: .inlineMath,
                    source: latex,
                    theme: theme,
                    fontSize: fontSize,
                    pageZoom: uiScale,
                    onMetricsChange: { width, height, _ in
                        let clampedW = max(minWidth, min(width + widthPad, maxWidth))
                        let clampedH = max(minHeight, min(height + heightPad, maxHeight))
                        if measuredKey != currentKey || abs(clampedW - measuredWidth) > 1 {
                            measuredWidth = clampedW
                        }
                        if measuredKey != currentKey || abs(clampedH - measuredHeight) > 1 {
                            measuredHeight = clampedH
                        }
                        if measuredKey != currentKey {
                            measuredKey = currentKey
                        }
                    },
                    onSnapshotReady: { image, width, height in
                        let clampedW = max(minWidth, min(width + widthPad, maxWidth))
                        let clampedH = max(minHeight, min(height + heightPad, maxHeight))
                        if measuredKey != currentKey || abs(clampedW - measuredWidth) > 1 {
                            measuredWidth = clampedW
                        }
                        if measuredKey != currentKey || abs(clampedH - measuredHeight) > 1 {
                            measuredHeight = clampedH
                        }
                        measuredKey = currentKey
                        snapshotKey = currentKey
                        snapshotImage = image
                    }
                )
                .frame(width: displayWidth, height: displayHeight)
                .allowsHitTesting(false)
            }
        } else {
            Text(latex)
                .font(.system(size: scaledFontSize * 0.92, weight: .regular, design: .serif).italic())
                .foregroundStyle(palette.inkPrimary)
                .glossaTextSelection(hitSlop: EdgeInsets(top: 3, leading: 4, bottom: 3, trailing: 4))
                .padding(.horizontal, s.pt(6))
                .padding(.vertical, s.pt(1))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(5)))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(5))
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
        }
    }
}
