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

    public init(rootDirectory: URL) {
        self.rootDirectory = rootDirectory
    }

    public var katexJSURL: URL {
        rootDirectory.appendingPathComponent("katex/katex.min.js")
    }

    public var katexCSSURL: URL {
        rootDirectory.appendingPathComponent("katex/katex.min.css")
    }

    public var katexFontsDirectory: URL {
        rootDirectory.appendingPathComponent("katex/fonts", isDirectory: true)
    }

    public var mermaidJSURL: URL {
        rootDirectory.appendingPathComponent("mermaid/mermaid.min.js")
    }

    public var woff2FontURLs: [URL] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: katexFontsDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return []
        }
        return entries
            .filter { $0.pathExtension.lowercased() == "woff2" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    public var hasCompleteAssets: Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: katexJSURL.path)
            && fm.fileExists(atPath: katexCSSURL.path)
            && fm.fileExists(atPath: mermaidJSURL.path)
            && !woff2FontURLs.isEmpty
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
                textPrimary: "#1D1D1F",
                textSecondary: "#515156",
                textMuted: "#6E6E73",
                cardBackground: "#FFFFFF",
                surfaceSoft: "#F7F7F9",
                borderColor: "#D6D8DE",
                accentColor: "#2563EB",
                mermaidNodeBackground: "#F1F5F9",
                mermaidNodeBorder: "#2563EB",
                mermaidLineColor: "#475569",
                mermaidClusterBackground: "#F8FAFC",
                errorBackground: "#FEF2F2",
                errorBorder: "#DC2626",
                errorText: "#B91C1C"
            )
        case .dark:
            return OfflineRichRendererTheme(
                themeName: "dark",
                isDark: true,
                textPrimary: "#ECEEF2",
                textSecondary: "#B7BDC9",
                textMuted: "#8E95A4",
                cardBackground: "#1F2229",
                surfaceSoft: "#252932",
                borderColor: "#3A404D",
                accentColor: "#60A5FA",
                mermaidNodeBackground: "#252932",
                mermaidNodeBorder: "#60A5FA",
                mermaidLineColor: "#B7BDC9",
                mermaidClusterBackground: "#181B21",
                errorBackground: "#2F1E22",
                errorBorder: "#F87171",
                errorText: "#FCA5A5"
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

        return """
        <!DOCTYPE html>
        <html data-theme="\(palette.themeName)">
        <head>
          <meta charset="utf-8">
          <meta http-equiv="Content-Security-Policy" content="\(contentSecurityPolicy)">
          <link rel="stylesheet" href="katex/katex.min.css">
          <style>
            :root {
              --fg: \(palette.textPrimary);
              --fg-secondary: \(palette.textSecondary);
              --fg-muted: \(palette.textMuted);
              --bg: \(bgCSS);
              --surface-soft: \(palette.surfaceSoft);
              --border: \(palette.borderColor);
              --err-bg: \(palette.errorBackground);
              --err-border: \(palette.errorBorder);
              --err-fg: \(palette.errorText);
            }
            * { box-sizing: border-box; }
            html, body {
              margin: 0;
              padding: 0;
              background: var(--bg);
              color: var(--fg);
              font-size: \(String(format: "%.1f", fontSize))px;
              line-height: 1.45;
              -webkit-font-smoothing: antialiased;
              \(overflowCSS)
            }
            #root {
              \(rootDisplayCSS)
              padding: \(paddingCSS);
            }
            .katex { color: var(--fg); font-size: 1.05em; }
            .katex-display { margin: 0.25em 0; overflow-x: auto; overflow-y: hidden; }
            .fallback-card {
              text-align: left;
              background: var(--err-bg);
              border: 1px solid var(--err-border);
              border-radius: 8px;
              padding: 10px 12px;
              font-family: -apple-system, BlinkMacSystemFont, sans-serif;
            }
            .fallback-title {
              font-size: 12px;
              font-weight: 600;
              color: var(--err-fg);
              margin-bottom: 6px;
            }
            .fallback-code {
              margin: 0;
              white-space: pre-wrap;
              word-break: break-word;
              font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
              font-size: 13px;
              color: var(--fg);
            }
            .inline-fallback {
              display: inline-block;
              font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
              font-size: 0.88em;
              color: var(--err-fg);
              background: var(--err-bg);
              border: 1px solid var(--err-border);
              border-radius: 4px;
              padding: 1px 5px;
            }
          </style>
        </head>
        <body>
          <div id="root"></div>
          <script src="katex/katex.min.js"></script>
          <script>
            (function() {
              const source = \(escapedSource);
              const displayMode = \(displayMode ? "true" : "false");
              const fallbackTitle = \(escapedFallbackTitle);
              const root = document.getElementById('root');
              let lastFailed = false;
              let lastError = "";

              function report(failed, errorMessage) {
                lastFailed = !!failed;
                lastError = errorMessage || "";
                const send = () => {
                  const rect = root.getBoundingClientRect();
                  const height = Math.ceil(Math.max(rect.height, displayMode ? document.body.scrollHeight : rect.height));
                  const width = Math.ceil(Math.max(rect.width, root.scrollWidth));
                  if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(messageHandlerName)) {
                    window.webkit.messageHandlers.\(messageHandlerName).postMessage({
                      height: height,
                      width: width,
                      failed: lastFailed,
                      errorMessage: lastError
                    });
                  }
                };
                setTimeout(send, 0);
                requestAnimationFrame(() => {
                  send();
                  if (document.fonts && document.fonts.ready) {
                    document.fonts.ready.then(send);
                  }
                });
              }

              function showFallback(err) {
                root.innerHTML = "";
                const msg = (err && err.message) ? String(err.message) : "Syntax error";
                if (displayMode) {
                  const card = document.createElement('div');
                  card.className = 'fallback-card';
                  const title = document.createElement('div');
                  title.className = 'fallback-title';
                  title.textContent = fallbackTitle;
                  const pre = document.createElement('pre');
                  pre.className = 'fallback-code';
                  pre.textContent = source;
                  card.appendChild(title);
                  card.appendChild(pre);
                  root.appendChild(card);
                } else {
                  const span = document.createElement('span');
                  span.className = 'inline-fallback';
                  span.textContent = source;
                  root.appendChild(span);
                }
                report(true, msg);
              }

              try {
                if (typeof katex === 'undefined') {
                  throw new Error('KaTeX engine unavailable');
                }
                katex.render(source, root, {
                  displayMode: displayMode,
                  throwOnError: true,
                  strict: 'ignore',
                  trust: false
                });
                report(false, "");
              } catch (err) {
                showFallback(err);
              }

              if (typeof ResizeObserver !== 'undefined') {
                new ResizeObserver(() => report(lastFailed, lastError)).observe(root);
              }
            })();
          </script>
        </body>
        </html>
        """
    }

    private static func buildMermaidHTML(
        source: String,
        palette: OfflineRichRendererTheme,
        fontSize: CGFloat,
        fallbackTitle: String
    ) -> String {
        let escapedSource = jsStringLiteral(source)
        let escapedFallbackTitle = jsStringLiteral(fallbackTitle)

        return """
        <!DOCTYPE html>
        <html data-theme="\(palette.themeName)">
        <head>
          <meta charset="utf-8">
          <meta http-equiv="Content-Security-Policy" content="\(contentSecurityPolicy)">
          <style>
            :root {
              --fg: \(palette.textPrimary);
              --fg-secondary: \(palette.textSecondary);
              --fg-muted: \(palette.textMuted);
              --bg: \(palette.cardBackground);
              --surface-soft: \(palette.surfaceSoft);
              --border: \(palette.borderColor);
              --accent: \(palette.accentColor);
              --err-bg: \(palette.errorBackground);
              --err-border: \(palette.errorBorder);
              --err-fg: \(palette.errorText);
            }
            * { box-sizing: border-box; }
            html, body {
              margin: 0;
              padding: 0;
              background: var(--bg);
              color: var(--fg);
              font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
              font-size: \(String(format: "%.1f", fontSize))px;
              overflow-x: auto;
              overflow-y: hidden;
              -webkit-font-smoothing: antialiased;
            }
            #root {
              padding: 16px 18px;
              width: 100%;
              display: flex;
              justify-content: center;
              align-items: center;
            }
            #root svg {
              max-width: 100%;
              height: auto;
              display: block;
            }
            .fallback-card {
              width: 100%;
              text-align: left;
              background: var(--err-bg);
              border: 1px solid var(--err-border);
              border-radius: 8px;
              padding: 12px 14px;
            }
            .fallback-title {
              font-size: 12.5px;
              font-weight: 600;
              color: var(--err-fg);
              margin-bottom: 6px;
            }
            .fallback-code {
              margin: 0;
              white-space: pre-wrap;
              word-break: break-word;
              font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
              font-size: 13px;
              line-height: 1.5;
              color: var(--fg);
            }
          </style>
        </head>
        <body>
          <div id="root"></div>
          <script src="mermaid/mermaid.min.js"></script>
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
                  const height = Math.ceil(Math.max(rect.height, document.body.scrollHeight, 60));
                  const width = Math.ceil(Math.max(rect.width, root.scrollWidth));
                  if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(messageHandlerName)) {
                    window.webkit.messageHandlers.\(messageHandlerName).postMessage({
                      height: height,
                      width: width,
                      failed: lastFailed,
                      errorMessage: lastError
                    });
                  }
                };
                setTimeout(send, 0);
                requestAnimationFrame(send);
              }

              function showFallback(err) {
                root.innerHTML = "";
                const msg = (err && err.message) ? String(err.message) : "Diagram syntax error";
                const card = document.createElement('div');
                card.className = 'fallback-card';
                const title = document.createElement('div');
                title.className = 'fallback-title';
                title.textContent = fallbackTitle;
                const pre = document.createElement('pre');
                pre.className = 'fallback-code';
                pre.textContent = source;
                card.appendChild(title);
                card.appendChild(pre);
                root.appendChild(card);
                report(true, msg);
              }

              async function renderDiagram() {
                try {
                  if (typeof mermaid === 'undefined') {
                    throw new Error('Mermaid engine unavailable');
                  }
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
                  if (typeof result.bindFunctions === 'function') {
                    result.bindFunctions(root);
                  }
                  report(false, "");
                } catch (err) {
                  showFallback(err);
                }
              }

              renderDiagram();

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

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              url.scheme == OfflineWebRendererAssets.scheme,
              let fileURL = assets.resolveAssetFile(relativePath: url.path),
              let data = try? Data(contentsOf: fileURL) else {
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

// MARK: - SwiftUI Representable for Offline KaTeX & Mermaid

private struct OfflineWebRendererRepresentable: NSViewRepresentable {
    let assets: OfflineWebRendererAssets
    let mode: OfflineRichRenderMode
    let source: String
    let theme: AppTheme
    let fontSize: CGFloat
    let onMetricsChange: (CGFloat, CGFloat, Bool) -> Void

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var lastRenderKey: String = ""
        var onMetricsChange: (CGFloat, CGFloat, Bool) -> Void

        init(onMetricsChange: @escaping (CGFloat, CGFloat, Bool) -> Void) {
            self.onMetricsChange = onMetricsChange
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == OfflineRichHTMLBuilder.messageHandlerName,
                  let body = message.body as? [String: Any] else {
                return
            }
            let height = (body["height"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
            let width = (body["width"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
            let failed = (body["failed"] as? Bool) ?? false
            if height > 0 {
                onMetricsChange(width, height, failed)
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
        Coordinator(onMetricsChange: onMetricsChange)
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
        loadIfNeeded(webView, coordinator: context.coordinator)
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        context.coordinator.onMetricsChange = onMetricsChange
        loadIfNeeded(nsView, coordinator: context.coordinator)
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(
            forName: OfflineRichHTMLBuilder.messageHandlerName
        )
    }

    private func loadIfNeeded(_ webView: WKWebView, coordinator: Coordinator) {
        let key = "\(mode.rawValue)|\(theme.rawValue)|\(Int(fontSize.rounded()))|\(source)"
        guard coordinator.lastRenderKey != key else { return }
        coordinator.lastRenderKey = key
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
    let mode: OfflineRichRenderMode
    let title: String
    let source: String
    let baseBodySize: CGFloat
    let theme: AppTheme
    let palette: ThemePalette

    @State private var renderedHeight: CGFloat
    @State private var renderFailed: Bool = false

    private let assets: OfflineWebRendererAssets?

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
        self._renderedHeight = State(initialValue: mode == .mermaidBlock ? 180 : 76)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(palette.inkMuted)
                Spacer()
                Text(renderFailed ? "語法降級 · 方向鍵自動跳過" : "方向鍵自動跳過")
                    .font(.system(size: 12))
                    .foregroundStyle(renderFailed ? palette.hlUnknownDot : palette.inkMuted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(palette.bgSurfaceSoft)
            .overlay(alignment: .bottom) {
                Rectangle().fill(palette.borderHairline).frame(height: 1)
            }

            if let assets, assets.hasCompleteAssets {
                OfflineWebRendererRepresentable(
                    assets: assets,
                    mode: mode,
                    source: source,
                    theme: theme,
                    fontSize: baseBodySize
                ) { _, height, failed in
                    let clamped = max(56, min(height + 4, 2400))
                    if abs(clamped - renderedHeight) > 1 {
                        renderedHeight = clamped
                    }
                    if renderFailed != failed {
                        renderFailed = failed
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: renderedHeight)
                .background(palette.bgSurface)
            } else {
                missingAssetsFallbackView
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .padding(.vertical, 16)
    }

    private var missingAssetsFallbackView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(OfflineRichHTMLBuilder.fallbackNotice(for: mode, detail: "找不到本機離線渲染資源"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.hlUnknownDot)
            Text(source)
                .font(.system(size: max(13, baseBodySize * 0.72), design: .monospaced))
                .foregroundStyle(palette.inkPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(palette.bgSurface)
    }
}

// MARK: - Inline Math View ($ ... $)

struct OfflineInlineMathWebView: View {
    let latex: String
    let fontSize: CGFloat
    let theme: AppTheme
    let palette: ThemePalette

    @State private var measuredWidth: CGFloat
    @State private var measuredHeight: CGFloat

    private let assets: OfflineWebRendererAssets?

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
        let estimatedW = max(24, min(CGFloat(latex.count) * fontSize * 0.56 + 16, 480))
        self._measuredWidth = State(initialValue: estimatedW)
        self._measuredHeight = State(initialValue: max(24, fontSize * 1.45))
    }

    var body: some View {
        if let assets, assets.hasCompleteAssets {
            OfflineWebRendererRepresentable(
                assets: assets,
                mode: .inlineMath,
                source: latex,
                theme: theme,
                fontSize: fontSize
            ) { width, height, _ in
                let clampedW = max(18, min(width + 4, 620))
                let clampedH = max(20, min(height + 2, 140))
                if abs(clampedW - measuredWidth) > 1 {
                    measuredWidth = clampedW
                }
                if abs(clampedH - measuredHeight) > 1 {
                    measuredHeight = clampedH
                }
            }
            .frame(width: measuredWidth, height: measuredHeight)
            .allowsHitTesting(false)
        } else {
            Text(latex)
                .font(.system(size: fontSize * 0.92, weight: .regular, design: .serif).italic())
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 5))
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
        }
    }
}
