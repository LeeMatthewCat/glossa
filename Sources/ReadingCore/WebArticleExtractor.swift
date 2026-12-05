import Foundation

// MARK: - Web Import Errors & Preview Model (#33)

public enum WebImportError: Error, LocalizedError, Equatable, Sendable {
    case invalidURL
    case unsupportedScheme
    case fetcherUnavailable
    case httpStatus(Int)
    case emptyContent
    case networkFailure(String)
    case xArticleBareLinkUnsupported
    case xUnsupportedURL
    case xPostUnavailable(Int?)
    case xServiceError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "請輸入有效的網址（需包含 http:// 或 https://）。"
        case .unsupportedScheme:
            return "目前只支援 http 或 https 公開網頁連結。"
        case .fetcherUnavailable:
            return "尚未設定網頁抓取元件，請改用「貼文字」分頁匯入。"
        case .httpStatus(let code):
            return "網頁回應錯誤（HTTP \(code)），可能無法公開存取，請改用「貼文字」分頁。"
        case .emptyContent:
            return "無法從這個網頁抽取出有效文章內容，可能是登入牆或純動態頁面，請改用「貼文字」分頁。"
        case .networkFailure(let detail):
            return "無法抓取網頁：\(detail)"
        case .xArticleBareLinkUnsupported:
            return "這個 X 長文章裸連結（/i/article/...）需要登入才能存取，無法透過公開 API 解析。請先在瀏覽器開啟並複製文章內容，改用「貼文字」分頁匯入。"
        case .xUnsupportedURL:
            return "目前僅支援 X / Twitter 公開貼文連結（例如 x.com/帳號/status/編號），請貼上完整貼文連結，或改用「貼文字」分頁匯入。"
        case .xPostUnavailable(let code):
            let suffix = code.map { "，HTTP \($0)" } ?? ""
            return "找不到這則 X 貼文，可能是私人帳號、貼文已刪除或限制存取（無法公開讀取\(suffix)），請改用「貼文字」分頁匯入。"
        case .xServiceError(let detail):
            return "X 貼文解析服務（FxTwitter API）暫時異常：\(detail)。請稍後再試，或改用「貼文字」分頁匯入。"
        }
    }
}

/// Preview generated from a fetched web page before downloading images and saving into the library.
public struct ArticleImportPreview: Sendable, Equatable {
    public var title: String
    public let rawBody: String
    public let blocks: [ArticleBlock]
    public let sourceURL: String
    public let sentenceCount: Int
    public let imageURLs: [String]

    public var imageCount: Int { imageURLs.count }

    public init(
        title: String,
        rawBody: String,
        blocks: [ArticleBlock],
        sourceURL: String,
        sentenceCount: Int? = nil,
        imageURLs: [String]? = nil
    ) {
        self.title = title
        self.rawBody = rawBody
        self.blocks = blocks
        self.sourceURL = sourceURL
        self.sentenceCount = sentenceCount ?? ArticleBlocks.sentenceCount(blocks: blocks)
        self.imageURLs = imageURLs ?? blocks.compactMap { block in
            if case .image(let source, _, _) = block, !source.isEmpty {
                return source
            }
            return nil
        }
    }
}

// MARK: - Public Web HTML Article Extractor (#33)

public enum WebArticleExtractor {
    private static let alwaysDropTags: Set<String> = [
        "nav", "footer", "aside", "form", "button", "dialog", "menu",
        "select", "textarea", "input", "canvas", "audio", "video", "object", "embed"
    ]

    private static let noiseRoles: Set<String> = [
        "navigation", "banner", "contentinfo", "complementary", "search", "dialog", "alertdialog", "menu", "menubar"
    ]

    private static let noiseTokens: [String] = [
        "sidebar", "side-bar", "navbar", "nav-bar", "topbar", "top-bar", "site-header", "site-footer",
        "page-footer", "global-nav", "breadcrumb", "breadcrumbs", "cookie", "consent", "newsletter",
        "subscribe", "signup", "sign-up", "promo", "promotion", "advert", "advertisement", "adsense",
        "ad-slot", "ad-banner", "ad-container", "ad-wrapper", "ad-box", "sponsored", "share-buttons",
        "social-share", "share-bar", "related-posts", "related-articles", "recommended", "comments",
        "comment-section", "disqus", "table-of-contents", "toc-container", "modal", "popup", "paywall",
        "widget", "masthead"
    ]

    private static let protectedContentTokens: [String] = [
        "article-body", "article-content", "post-content", "post-body",
        "entry-content", "markdown-body", "prose", "story-body", "main-content"
    ]

    /// Normalises and validates a user-entered URL string (auto-prepends `https://` when scheme is omitted).
    public static func normalizeURL(_ raw: String) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw WebImportError.invalidURL }
        let candidate: String
        if trimmed.contains("://") {
            candidate = trimmed
        } else if trimmed.contains(".") && !trimmed.contains(where: \.isWhitespace) {
            candidate = "https://" + trimmed
        } else {
            throw WebImportError.invalidURL
        }
        guard let url = URL(string: candidate), let host = url.host, !host.isEmpty else {
            throw WebImportError.invalidURL
        }
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https" else {
            throw WebImportError.unsupportedScheme
        }
        return url
    }

    /// Extracts clean article title, structured blocks, and pending image URLs from public web HTML.
    public static func extract(html: String, sourceURL: URL) throws -> ArticleImportPreview {
        let metaTitle = extractMetaTitle(from: html)
        let docTitle = extractDocumentTitle(from: html)

        let root = HTMLParser.parse(html)
        pruneBoilerplate(in: root, insideArticle: false)

        let mainContainer = selectMainContainer(from: root)
        let h1Title = extractPrimaryHeading(from: mainContainer)

        let markdown = HTMLToMarkdown.convert(root: mainContainer, baseURL: sourceURL)
        let rawBlocks = MarkdownBlockParser.parse(markdown)

        let chosenTitle = firstNonEmpty([h1Title, metaTitle, docTitle])
        let prepared = ArticlePreparer.prepare(
            title: chosenTitle,
            rawBody: markdown,
            blocks: rawBlocks,
            sourceURL: sourceURL.absoluteString
        )

        let focusableCount = prepared.sentenceCount
        let hasVisual = prepared.blocks.contains { !$0.isFocusable }
        guard focusableCount > 0 || (hasVisual && !prepared.title.isEmpty) else {
            throw WebImportError.emptyContent
        }

        return ArticleImportPreview(
            title: prepared.title,
            rawBody: prepared.rawBody,
            blocks: prepared.blocks,
            sourceURL: sourceURL.absoluteString,
            sentenceCount: focusableCount
        )
    }

    // MARK: - Title Extraction

    private static func extractMetaTitle(from html: String) -> String? {
        let patterns = [
            #"<meta\b[^>]*\b(?:property|name)\s*=\s*["']og:title["'][^>]*\bcontent\s*=\s*["']([^"']+)["'][^>]*>"#,
            #"<meta\b[^>]*\bcontent\s*=\s*["']([^"']+)["'][^>]*\b(?:property|name)\s*=\s*["']og:title["'][^>]*>"#,
            #"<meta\b[^>]*\b(?:property|name)\s*=\s*["']twitter:title["'][^>]*\bcontent\s*=\s*["']([^"']+)["'][^>]*>"#,
            #"<meta\b[^>]*\bcontent\s*=\s*["']([^"']+)["'][^>]*\b(?:property|name)\s*=\s*["']twitter:title["'][^>]*>"#
        ]
        for pattern in patterns {
            if let value = firstCapture(pattern: pattern, in: html) {
                let decoded = cleanTitle(HTMLParser.decodeEntities(value))
                if !decoded.isEmpty { return decoded }
            }
        }
        return nil
    }

    private static func extractDocumentTitle(from html: String) -> String? {
        guard let raw = firstCapture(pattern: #"<title\b[^>]*>([\s\S]*?)</title>"#, in: html) else {
            return nil
        }
        let decoded = cleanTitle(HTMLParser.decodeEntities(raw))
        guard !decoded.isEmpty else { return nil }
        // Strip common " | Site Name" or " - Site Name" suffix when the leading part looks like a title.
        for sep in [" | ", " — ", " – ", " - "] {
            if let range = decoded.range(of: sep) {
                let prefix = decoded[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if prefix.count >= 8 {
                    return String(prefix)
                }
            }
        }
        return decoded
    }

    private static func extractPrimaryHeading(from container: HTMLNode) -> String? {
        guard let h1 = container.first(tag: "h1") else { return nil }
        let text = cleanTitle(h1.textContent)
        return text.count >= 3 ? text : nil
    }

    private static func firstCapture(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1,
              match.range(at: 1).location != NSNotFound else {
            return nil
        }
        return ns.substring(with: match.range(at: 1))
    }

    private static func cleanTitle(_ s: String) -> String {
        s.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func firstNonEmpty(_ candidates: [String?]) -> String? {
        for candidate in candidates {
            if let c = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty {
                return c
            }
        }
        return nil
    }

    // MARK: - Boilerplate Pruning

    private static func pruneBoilerplate(in node: HTMLNode, insideArticle: Bool) {
        let nowInsideArticle = insideArticle || node.tag == "article" || node.tag == "main"
        node.children.removeAll { child in
            shouldDrop(child, insideArticle: nowInsideArticle)
        }
        for child in node.children {
            pruneBoilerplate(in: child, insideArticle: nowInsideArticle)
        }
    }

    private static func shouldDrop(_ node: HTMLNode, insideArticle: Bool) -> Bool {
        guard !node.isText else { return false }
        let tag = node.tag
        if tag == "html" || tag == "body" || tag == "#root" { return false }
        if alwaysDropTags.contains(tag) { return true }

        // Keep `<header>` inside `<article>`/`<main>` if it carries the article headline (`<h1>`),
        // otherwise drop site chrome headers.
        if tag == "header" {
            if insideArticle && node.first(tag: "h1") != nil {
                return false
            }
            return true
        }

        if node.attrs["hidden"] != nil { return true }
        if node.attrs["aria-hidden"]?.lowercased() == "true" { return true }
        if let style = node.attrs["style"]?.lowercased().replacingOccurrences(of: " ", with: ""),
           style.contains("display:none") || style.contains("visibility:hidden") {
            return true
        }
        if let role = node.attrs["role"]?.lowercased(), noiseRoles.contains(role) {
            return true
        }

        // Never drop explicit main semantic containers solely by class heuristics.
        if tag == "article" || tag == "main" { return false }

        let marker = ((node.attrs["class"] ?? "") + " " + (node.attrs["id"] ?? "")).lowercased()
        guard !marker.trimmingCharacters(in: .whitespaces).isEmpty else { return false }

        if protectedContentTokens.contains(where: { marker.contains($0) }) {
            return false
        }

        let words = marker.split { ch in !(ch.isLetter || ch.isNumber || ch == "-" || ch == "_") }.map(String.init)
        for token in noiseTokens {
            if words.contains(token) || marker.contains(token) {
                return true
            }
        }
        if words.contains("ad") || words.contains("ads") {
            return true
        }
        return false
    }

    // MARK: - Main Content Selection

    private static func selectMainContainer(from root: HTMLNode) -> HTMLNode {
        let articles = root.descendants { $0.tag == "article" }
        if let bestArticle = bestScoredNode(from: articles), meaningfulTextLength(bestArticle) >= 60 {
            return bestArticle
        }

        let mains = root.descendants { $0.tag == "main" || $0.attrs["role"]?.lowercased() == "main" }
        if let bestMain = bestScoredNode(from: mains), meaningfulTextLength(bestMain) >= 60 {
            return bestMain
        }

        let containers = root.descendants { $0.tag == "div" || $0.tag == "section" }
        if let bestContainer = bestScoredNode(from: containers), score(bestContainer) >= 80 {
            return bestContainer
        }

        return root.first(tag: "body") ?? root
    }

    private static func bestScoredNode(from nodes: [HTMLNode]) -> HTMLNode? {
        var best: HTMLNode?
        var bestScore = -Double.infinity
        for node in nodes {
            let s = score(node)
            if s > bestScore {
                bestScore = s
                best = node
            }
        }
        return best
    }

    private static func score(_ node: HTMLNode) -> Double {
        let textLen = Double(meaningfulTextLength(node))
        guard textLen > 0 else { return 0 }
        let paragraphs = node.descendants { $0.tag == "p" }
        let pTextLen = Double(paragraphs.reduce(0) { $0 + meaningfulTextLength($1) })
        let linkChars = Double(node.descendants { $0.tag == "a" }.reduce(0) { $0 + meaningfulTextLength($1) })
        let linkDensity = min(1.0, linkChars / max(1.0, textLen))
        let headings = Double(node.descendants { ["h1", "h2", "h3"].contains($0.tag) }.count)
        let codeOrList = Double(node.descendants { ["pre", "ul", "ol", "blockquote", "table"].contains($0.tag) }.count)

        var total = textLen * 0.45 + pTextLen * 0.85 + Double(paragraphs.count) * 35.0 + headings * 20.0 + codeOrList * 25.0
        if linkDensity > 0.45 {
            total *= max(0.15, 1.0 - linkDensity)
        }
        // Slight preference for tighter containers over huge wrapper divs when content is similar.
        let childDivs = node.children.filter { $0.tag == "div" || $0.tag == "section" }.count
        if childDivs > 4 {
            total *= 0.88
        }
        return total
    }

    private static func meaningfulTextLength(_ node: HTMLNode) -> Int {
        node.textContent
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .count
    }
}
