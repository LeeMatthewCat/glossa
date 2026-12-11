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
            if case .image(let source, _, _) = block, !source.isEmpty { return source }
            return nil
        }
    }
}

// MARK: - Public Web HTML Article Extractor (#33)

public enum WebArticleExtractor {
    private static let alwaysDropTags: Set<String> = [
        "head", "title", "nav", "footer", "aside", "form", "button", "dialog", "menu",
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

    private static let metaTitleRegexes: [NSRegularExpression] = [
        #"<meta\b[^>]*\b(?:property|name)\s*=\s*["']og:title["'][^>]*\bcontent\s*=\s*["']([^"']+)["'][^>]*>"#,
        #"<meta\b[^>]*\bcontent\s*=\s*["']([^"']+)["'][^>]*\b(?:property|name)\s*=\s*["']og:title["'][^>]*>"#,
        #"<meta\b[^>]*\b(?:property|name)\s*=\s*["']twitter:title["'][^>]*\bcontent\s*=\s*["']([^"']+)["'][^>]*>"#,
        #"<meta\b[^>]*\bcontent\s*=\s*["']([^"']+)["'][^>]*\b(?:property|name)\s*=\s*["']twitter:title["'][^>]*>"#
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    private static let docTitleRegex = try! NSRegularExpression(pattern: #"<title\b[^>]*>([\s\S]*?)</title>"#, options: [.caseInsensitive])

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
        guard scheme == "http" || scheme == "https" else { throw WebImportError.unsupportedScheme }
        return url
    }

    public static func extract(html: String, sourceURL: URL) throws -> ArticleImportPreview {
        let headSlice = extractHeadSlice(from: html)
        let metaTitle = extractMetaTitle(from: headSlice)
        let docTitle = extractDocumentTitle(from: headSlice)

        let root = HTMLParser.parse(html)
        pruneBoilerplate(in: root, insideArticle: false)

        let mainContainer = selectMainContainer(from: root)
        let h1Title = extractPrimaryHeading(from: mainContainer)

        let markdown = HTMLToMarkdown.convert(root: mainContainer, baseURL: sourceURL)
        let rawBlocks = MarkdownBlockParser.parse(markdown)

        let chosenTitle = [h1Title, metaTitle, docTitle]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty })
        let prepared = ArticlePreparer.prepare(
            title: chosenTitle, rawBody: markdown, blocks: rawBlocks, sourceURL: sourceURL.absoluteString
        )

        let focusableCount = prepared.sentenceCount
        let hasVisual = prepared.blocks.contains { !$0.isFocusable }
        guard focusableCount > 0 || (hasVisual && !prepared.title.isEmpty) else {
            throw WebImportError.emptyContent
        }

        return ArticleImportPreview(
            title: prepared.title, rawBody: prepared.rawBody, blocks: prepared.blocks,
            sourceURL: sourceURL.absoluteString, sentenceCount: focusableCount
        )
    }

    // MARK: - Title Extraction

    private static func extractHeadSlice(from html: String) -> String {
        if let closeHead = html.range(of: "</head>", options: [.caseInsensitive]) {
            return String(html[..<closeHead.upperBound])
        }
        return html.count > 32_768 ? String(html.prefix(32_768)) : html
    }

    private static func extractMetaTitle(from html: String) -> String? {
        for regex in metaTitleRegexes {
            if let value = firstCapture(regex: regex, in: html) {
                let decoded = cleanTitle(HTMLParser.decodeEntities(value))
                if !decoded.isEmpty { return decoded }
            }
        }
        return nil
    }

    private static func extractDocumentTitle(from html: String) -> String? {
        guard let raw = firstCapture(regex: docTitleRegex, in: html) else { return nil }
        let decoded = cleanTitle(HTMLParser.decodeEntities(raw))
        guard !decoded.isEmpty else { return nil }
        for sep in [" | ", " — ", " – ", " - "] {
            if let range = decoded.range(of: sep) {
                let prefix = decoded[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if prefix.count >= 8 { return String(prefix) }
            }
        }
        return decoded
    }

    private static func extractPrimaryHeading(from container: HTMLNode) -> String? {
        guard let h1 = container.first(tag: "h1") else { return nil }
        let text = cleanTitle(h1.textContent)
        return text.count >= 3 ? text : nil
    }

    private static func firstCapture(regex: NSRegularExpression, in text: String) -> String? {
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1, match.range(at: 1).location != NSNotFound else { return nil }
        return ns.substring(with: match.range(at: 1))
    }

    private static func cleanTitle(_ s: String) -> String {
        s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: - Boilerplate Pruning

    private static func pruneBoilerplate(in node: HTMLNode, insideArticle: Bool) {
        let nowInsideArticle = insideArticle || node.tag == "article" || node.tag == "main"
        node.children.removeAll { shouldDrop($0, insideArticle: nowInsideArticle) }
        for child in node.children { pruneBoilerplate(in: child, insideArticle: nowInsideArticle) }
    }

    private static func shouldDrop(_ node: HTMLNode, insideArticle: Bool) -> Bool {
        guard !node.isText else { return false }
        let tag = node.tag
        if tag == "html" || tag == "body" || tag == "#root" { return false }
        if alwaysDropTags.contains(tag) { return true }
        if tag == "header" { return !(insideArticle && node.first(tag: "h1") != nil) }
        if node.attrs["hidden"] != nil || node.attrs["aria-hidden"]?.lowercased() == "true" { return true }
        if let style = node.attrs["style"]?.lowercased().replacingOccurrences(of: " ", with: ""),
           style.contains("display:none") || style.contains("visibility:hidden") { return true }
        if let role = node.attrs["role"]?.lowercased(), noiseRoles.contains(role) { return true }
        if tag == "article" || tag == "main" { return false }

        let marker = ((node.attrs["class"] ?? "") + " " + (node.attrs["id"] ?? "")).lowercased()
        guard !marker.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if protectedContentTokens.contains(where: { marker.contains($0) }) { return false }

        let words = marker.split { ch in !(ch.isLetter || ch.isNumber || ch == "-" || ch == "_") }.map(String.init)
        for token in noiseTokens where words.contains(token) || marker.contains(token) { return true }
        return words.contains("ad") || words.contains("ads")
    }

    // MARK: - Single-Pass O(N) Main Content Selection

    private struct NodeStats {
        var textLen: Int = 0
        var pTextLen: Int = 0
        var pCount: Int = 0
        var linkChars: Int = 0
        var headings: Int = 0
        var codeOrList: Int = 0
        var childDivs: Int = 0

        var score: Double {
            guard textLen > 0 else { return 0 }
            let tl = Double(textLen)
            let linkDensity = min(1.0, Double(linkChars) / max(1.0, tl))
            var total = tl * 0.45 + Double(pTextLen) * 0.85 + Double(pCount) * 35.0
                + Double(headings) * 20.0 + Double(codeOrList) * 25.0
            if linkDensity > 0.45 { total *= max(0.15, 1.0 - linkDensity) }
            if childDivs > 4 { total *= 0.88 }
            return total
        }
    }

    private static func selectMainContainer(from root: HTMLNode) -> HTMLNode {
        var statsByNode: [ObjectIdentifier: NodeStats] = [:]
        var articles: [HTMLNode] = []
        var mains: [HTMLNode] = []
        var containers: [HTMLNode] = []

        @discardableResult
        func computeStats(_ node: HTMLNode) -> NodeStats {
            if node.isText {
                return NodeStats(textLen: collapsedLength(node.text))
            }
            var agg = NodeStats()
            for child in node.children {
                let cs = computeStats(child)
                agg.textLen += cs.textLen
                agg.pTextLen += cs.pTextLen
                agg.pCount += cs.pCount
                agg.linkChars += cs.linkChars
                agg.headings += cs.headings
                agg.codeOrList += cs.codeOrList
                if child.tag == "div" || child.tag == "section" { agg.childDivs += 1 }
                if child.tag == "p" { agg.pCount += 1; agg.pTextLen += cs.textLen }
                else if child.tag == "a" { agg.linkChars += cs.textLen }
                else if child.tag == "h1" || child.tag == "h2" || child.tag == "h3" { agg.headings += 1 }
                else if child.tag == "pre" || child.tag == "ul" || child.tag == "ol" || child.tag == "blockquote" || child.tag == "table" {
                    agg.codeOrList += 1
                }
            }
            statsByNode[ObjectIdentifier(node)] = agg
            if node.tag == "article" { articles.append(node) }
            else if node.tag == "main" || node.attrs["role"]?.lowercased() == "main" { mains.append(node) }
            else if node.tag == "div" || node.tag == "section" { containers.append(node) }
            return agg
        }

        computeStats(root)

        func best(from nodes: [HTMLNode]) -> (node: HTMLNode, stats: NodeStats)? {
            var winner: (HTMLNode, NodeStats)?
            var bestScore = -Double.infinity
            for node in nodes {
                let s = statsByNode[ObjectIdentifier(node)] ?? NodeStats()
                let sc = s.score
                if sc > bestScore { bestScore = sc; winner = (node, s) }
            }
            return winner
        }

        if let hit = best(from: articles), hit.stats.textLen >= 60 { return hit.node }
        if let hit = best(from: mains), hit.stats.textLen >= 60 { return hit.node }
        if let hit = best(from: containers), hit.stats.score >= 80 { return hit.node }
        return root.first(tag: "body") ?? root
    }

    private static func collapsedLength(_ s: String) -> Int {
        var count = 0
        var inSpace = true
        for scalar in s.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                if !inSpace { count += 1; inSpace = true }
            } else {
                count += 1; inSpace = false
            }
        }
        return (inSpace && count > 0) ? count - 1 : count
    }
}
