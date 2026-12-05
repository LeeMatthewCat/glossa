import Foundation

// MARK: - X / Twitter URL Routing (#35)

public enum FxTwitterRoute: Equatable, Sendable {
    case status(handle: String, tweetId: String, canonicalURL: URL, apiURL: URL)
    case unsupportedArticleLink(originalURL: URL)
    case unsupportedXURL(originalURL: URL)
}

// MARK: - FxTwitter API Parser (Public Posts & X Articles)

public enum FxTwitterParser {
    private static let xHosts: Set<String> = [
        "x.com", "www.x.com", "mobile.x.com", "m.x.com",
        "twitter.com", "www.twitter.com", "mobile.twitter.com", "m.twitter.com",
        "fxtwitter.com", "www.fxtwitter.com",
        "vxtwitter.com", "www.vxtwitter.com",
        "fixupx.com", "www.fixupx.com"
    ]

    /// Classifies an X / Twitter URL. Returns `nil` for non-X web URLs.
    public static func match(url: URL) -> FxTwitterRoute? {
        guard let host = url.host?.lowercased(), xHosts.contains(host) else {
            return nil
        }

        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }

        // Bare X Article links (`/i/article/:id` or `/:handle/article/:id`) require login and have no public FxTwitter endpoint.
        if parts.count >= 2, parts[1].lowercased() == "article" || parts[1].lowercased() == "articles" {
            return .unsupportedArticleLink(originalURL: url)
        }
        if parts.count >= 1, parts[0].lowercased() == "article" || parts[0].lowercased() == "articles" {
            return .unsupportedArticleLink(originalURL: url)
        }

        // `/i/web/status/:id`
        if parts.count >= 4,
           parts[0].lowercased() == "i",
           parts[1].lowercased() == "web",
           (parts[2].lowercased() == "status" || parts[2].lowercased() == "statuses"),
           isNumericId(parts[3]) {
            let tweetId = parts[3]
            let canonical = URL(string: "https://x.com/i/status/\(tweetId)")!
            let api = URL(string: "https://api.fxtwitter.com/i/status/\(tweetId)")!
            return .status(handle: "i", tweetId: tweetId, canonicalURL: canonical, apiURL: api)
        }

        // `/:handle/status/:id` or `/:handle/statuses/:id`
        if parts.count >= 3,
           (parts[1].lowercased() == "status" || parts[1].lowercased() == "statuses"),
           isNumericId(parts[2]) {
            let rawHandle = parts[0].hasPrefix("@") ? String(parts[0].dropFirst()) : parts[0]
            guard !rawHandle.isEmpty else { return .unsupportedXURL(originalURL: url) }
            let tweetId = parts[2]
            let encodedHandle = rawHandle.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? rawHandle
            let canonical = URL(string: "https://x.com/\(encodedHandle)/status/\(tweetId)")!
            let api = URL(string: "https://api.fxtwitter.com/\(encodedHandle)/status/\(tweetId)")!
            return .status(handle: rawHandle, tweetId: tweetId, canonicalURL: canonical, apiURL: api)
        }

        return .unsupportedXURL(originalURL: url)
    }

    /// Parses an FxTwitter API JSON response into a unified `ArticleImportPreview`.
    public static func parse(jsonData: Data, sourceURL: URL) throws -> ArticleImportPreview {
        let parsedObj: Any
        do {
            parsedObj = try JSONSerialization.jsonObject(with: jsonData, options: [])
        } catch {
            throw WebImportError.xServiceError("回傳的資料不是有效的 JSON 格式")
        }

        guard let root = parsedObj as? [String: Any] else {
            throw WebImportError.xServiceError("回傳資料結構不如預期")
        }

        let apiCode = intValue(root["code"])
        let apiMessage = (root["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

        if let code = apiCode, [401, 403, 404].contains(code) {
            throw WebImportError.xPostUnavailable(code)
        }
        if let msg = apiMessage?.uppercased(),
           msg.contains("NOT_FOUND") || msg.contains("PRIVATE") || msg.contains("PROTECTED") || msg.contains("SUSPENDED") {
            throw WebImportError.xPostUnavailable(apiCode)
        }

        guard let tweet = root["tweet"] as? [String: Any] else {
            if let code = apiCode, code != 200 {
                throw WebImportError.xServiceError(apiMessage ?? "HTTP \(code)")
            }
            throw WebImportError.xServiceError("回傳資料缺少貼文內容")
        }

        let canonicalSource = resolveCanonicalSourceURL(tweet: tweet, fallback: sourceURL)
        let author = extractAuthor(from: tweet)

        if let articleDict = tweet["article"] as? [String: Any] {
            return try parseXArticle(
                articleDict: articleDict,
                tweet: tweet,
                author: author,
                sourceURL: canonicalSource
            )
        }

        return try parseStandardTweet(
            tweet: tweet,
            author: author,
            sourceURL: canonicalSource
        )
    }

    // MARK: - X Article (Blue-Check Long-Form Article)

    private static func parseXArticle(
        articleDict: [String: Any],
        tweet: [String: Any],
        author: AuthorInfo,
        sourceURL: String
    ) throws -> ArticleImportPreview {
        let articleTitle = trimmedString(articleDict["title"])
        let mediaLookup = extractArticleMediaEntities(from: articleDict)

        var blocks: [ArticleBlock] = []
        var rawLines: [String] = []

        // Cover image
        if let coverMedia = articleDict["cover_media"] as? [String: Any],
           let coverImage = extractMediaImage(from: coverMedia) {
            blocks.append(.image(source: coverImage.url, fileName: nil, caption: coverImage.caption))
            rawLines.append("![\(coverImage.caption ?? "")](\(coverImage.url))")
        }

        // DraftJS content blocks
        if let content = articleDict["content"] as? [String: Any],
           let draftBlocks = content["blocks"] as? [[String: Any]],
           !draftBlocks.isEmpty {
            let entityMap = extractEntityMap(from: content["entityMap"])
            let converted = convertDraftJSBlocks(
                draftBlocks,
                entityMap: entityMap,
                mediaLookup: mediaLookup
            )
            blocks.append(contentsOf: converted.blocks)
            rawLines.append(contentsOf: converted.rawLines)
        }

        // Fallback to preview_text or tweet text if DraftJS content was absent/empty
        let hasTextualBlocks = blocks.contains { $0.isFocusable }
        if !hasTextualBlocks {
            let fallbackText = trimmedString(articleDict["preview_text"]) ?? extractTweetText(from: tweet)
            if let fallbackText, !fallbackText.isEmpty {
                let fallbackBlocks = MarkdownBlockParser.parse(fallbackText)
                blocks.append(contentsOf: fallbackBlocks)
                rawLines.append(fallbackText)
            }
        }

        let fallbackTitle = author.displayLabel.map { "\($0) — X Article" }
        let chosenTitle = articleTitle ?? fallbackTitle
        let rawBody = rawLines.joined(separator: "\n\n")
        let prepared = ArticlePreparer.prepare(
            title: chosenTitle,
            rawBody: rawBody,
            blocks: blocks,
            sourceURL: sourceURL
        )

        guard prepared.sentenceCount > 0 || prepared.imageCount > 0 else {
            throw WebImportError.emptyContent
        }

        return ArticleImportPreview(
            title: prepared.title,
            rawBody: prepared.rawBody,
            blocks: prepared.blocks,
            sourceURL: sourceURL,
            sentenceCount: prepared.sentenceCount
        )
    }

    // MARK: - Standard Public Tweet

    private static func parseStandardTweet(
        tweet: [String: Any],
        author: AuthorInfo,
        sourceURL: String
    ) throws -> ArticleImportPreview {
        let tweetText = extractTweetText(from: tweet) ?? ""
        let photos = extractTweetPhotos(from: tweet)

        var blocks: [ArticleBlock] = []
        var rawLines: [String] = []

        if !tweetText.isEmpty {
            let parsed = MarkdownBlockParser.parse(tweetText)
            blocks.append(contentsOf: parsed)
            rawLines.append(tweetText)
        }

        for photo in photos {
            blocks.append(.image(source: photo.url, fileName: nil, caption: photo.caption))
            rawLines.append("![\(photo.caption ?? "")](\(photo.url))")
        }

        // Quoted tweet -> blockquote (and any quoted photos)
        if let quote = tweet["quote"] as? [String: Any] {
            let quoteAuthor = extractAuthor(from: quote)
            let quoteText = extractTweetText(from: quote) ?? ""
            var quoteSentences: [String] = []

            if let label = quoteAuthor.displayLabel, !quoteText.isEmpty {
                let quoteLines = quoteText
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .components(separatedBy: "\n")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                for (idx, line) in quoteLines.enumerated() {
                    let prefixed = idx == 0 ? "\(label): \(line)" : line
                    quoteSentences.append(contentsOf: InlineSentenceSplitter.split(prefixed))
                }
            } else if !quoteText.isEmpty {
                let quoteLines = quoteText
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .components(separatedBy: "\n")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                for line in quoteLines {
                    quoteSentences.append(contentsOf: InlineSentenceSplitter.split(line))
                }
            }

            if !quoteSentences.isEmpty {
                blocks.append(.blockquote(sentences: quoteSentences))
                rawLines.append(quoteSentences.map { "> \($0)" }.joined(separator: "\n"))
            }

            for qPhoto in extractTweetPhotos(from: quote) {
                blocks.append(.image(source: qPhoto.url, fileName: nil, caption: qPhoto.caption))
                rawLines.append("![\(qPhoto.caption ?? "")](\(qPhoto.url))")
            }
        }

        let title = makeTweetTitle(author: author, blocks: blocks, rawText: tweetText)
        let rawBody = rawLines.joined(separator: "\n\n")
        let prepared = ArticlePreparer.prepare(
            title: title,
            rawBody: rawBody,
            blocks: blocks,
            sourceURL: sourceURL
        )

        guard prepared.sentenceCount > 0 || prepared.imageCount > 0 else {
            throw WebImportError.emptyContent
        }

        return ArticleImportPreview(
            title: prepared.title,
            rawBody: prepared.rawBody,
            blocks: prepared.blocks,
            sourceURL: sourceURL,
            sentenceCount: prepared.sentenceCount
        )
    }

    // MARK: - DraftJS Conversion

    struct DraftEntity {
        let type: String
        let data: [String: Any]
    }

    private struct MediaImageInfo {
        let url: String
        let caption: String?
    }

    private static func convertDraftJSBlocks(
        _ draftBlocks: [[String: Any]],
        entityMap: [String: DraftEntity],
        mediaLookup: [String: MediaImageInfo]
    ) -> (blocks: [ArticleBlock], rawLines: [String]) {
        var blocks: [ArticleBlock] = []
        var rawLines: [String] = []

        var pendingListOrdered: Bool? = nil
        var pendingListItems: [[String]] = []
        var pendingListRaw: [String] = []

        var pendingCodeLines: [String] = []
        var pendingCodeLang: String? = nil

        func flushList() {
            guard let ordered = pendingListOrdered, !pendingListItems.isEmpty else {
                pendingListOrdered = nil
                pendingListItems = []
                pendingListRaw = []
                return
            }
            blocks.append(.list(ordered: ordered, items: pendingListItems))
            rawLines.append(pendingListRaw.joined(separator: "\n"))
            pendingListOrdered = nil
            pendingListItems = []
            pendingListRaw = []
        }

        func flushCode() {
            guard !pendingCodeLines.isEmpty else { return }
            let code = pendingCodeLines.joined(separator: "\n")
            blocks.append(.codeBlock(language: pendingCodeLang, code: code))
            rawLines.append("```\(pendingCodeLang ?? "")\n\(code)\n```")
            pendingCodeLines = []
            pendingCodeLang = nil
        }

        for draft in draftBlocks {
            let type = (draft["type"] as? String ?? "unstyled").lowercased()
            let rawText = draft["text"] as? String ?? ""
            let styleRanges = draft["inlineStyleRanges"] as? [[String: Any]] ?? []
            let entityRanges = draft["entityRanges"] as? [[String: Any]] ?? []
            let blockData = draft["data"] as? [String: Any] ?? [:]

            if type != "unordered-list-item" && type != "ordered-list-item" {
                flushList()
            }
            if type != "code-block" {
                flushCode()
            }

            switch type {
            case "header-one", "header-two", "header-three":
                let styled = applyDraftInlineFormatting(
                    text: rawText,
                    styleRanges: styleRanges,
                    entityRanges: entityRanges,
                    entityMap: entityMap
                ).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !styled.isEmpty else { continue }
                let level = type == "header-one" ? 1 : (type == "header-two" ? 2 : 3)
                blocks.append(.heading(level: level, text: styled))
                rawLines.append("\(String(repeating: "#", count: level)) \(styled)")

            case "unordered-list-item", "ordered-list-item":
                let isOrdered = (type == "ordered-list-item")
                if let current = pendingListOrdered, current != isOrdered {
                    flushList()
                }
                pendingListOrdered = isOrdered
                let styled = applyDraftInlineFormatting(
                    text: rawText,
                    styleRanges: styleRanges,
                    entityRanges: entityRanges,
                    entityMap: entityMap
                ).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !styled.isEmpty else { continue }
                let sentences = InlineSentenceSplitter.split(styled)
                if !sentences.isEmpty {
                    pendingListItems.append(sentences)
                    let prefix = isOrdered ? "\(pendingListItems.count)." : "-"
                    pendingListRaw.append("\(prefix) \(styled)")
                }

            case "blockquote":
                let styled = applyDraftInlineFormatting(
                    text: rawText,
                    styleRanges: styleRanges,
                    entityRanges: entityRanges,
                    entityMap: entityMap
                ).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !styled.isEmpty else { continue }
                let sentences = InlineSentenceSplitter.split(styled)
                if !sentences.isEmpty {
                    blocks.append(.blockquote(sentences: sentences))
                    rawLines.append("> \(styled)")
                }

            case "code-block":
                if pendingCodeLang == nil {
                    pendingCodeLang = trimmedString(blockData["language"])
                }
                pendingCodeLines.append(rawText)

            case "atomic":
                let atomicBlocks = resolveAtomicBlocks(
                    entityRanges: entityRanges,
                    entityMap: entityMap,
                    mediaLookup: mediaLookup
                )
                for ab in atomicBlocks {
                    blocks.append(ab)
                    switch ab {
                    case .image(let src, _, let cap):
                        rawLines.append("![\(cap ?? "")](\(src))")
                    case .thematicBreak:
                        rawLines.append("---")
                    case .linkBlock(let url):
                        rawLines.append(url)
                    case .codeBlock(let lang, let code):
                        rawLines.append("```\(lang ?? "")\n\(code)\n```")
                    default:
                        break
                    }
                }

            default:
                let styled = applyDraftInlineFormatting(
                    text: rawText,
                    styleRanges: styleRanges,
                    entityRanges: entityRanges,
                    entityMap: entityMap
                ).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !styled.isEmpty else { continue }
                let sentences = InlineSentenceSplitter.split(styled)
                if !sentences.isEmpty {
                    blocks.append(.paragraph(sentences: sentences))
                    rawLines.append(styled)
                }
            }
        }

        flushList()
        flushCode()
        return (blocks, rawLines)
    }

    private static func resolveAtomicBlocks(
        entityRanges: [[String: Any]],
        entityMap: [String: DraftEntity],
        mediaLookup: [String: MediaImageInfo]
    ) -> [ArticleBlock] {
        var result: [ArticleBlock] = []
        for range in entityRanges {
            guard let key = stringKey(range["key"]), let entity = entityMap[key] else { continue }
            let entityType = entity.type.uppercased()
            let data = entity.data

            switch entityType {
            case "DIVIDER", "HORIZONTAL_RULE", "THEMATIC_BREAK":
                result.append(.thematicBreak)

            case "MEDIA", "IMAGE", "PHOTO":
                let caption = trimmedString(data["caption"])
                var foundAny = false
                if let mediaItems = data["mediaItems"] as? [[String: Any]] {
                    for item in mediaItems {
                        if let mediaId = stringKey(item["mediaId"]) ?? stringKey(item["media_id"]),
                           let resolved = mediaLookup[mediaId] {
                            result.append(.image(source: resolved.url, fileName: nil, caption: caption ?? resolved.caption))
                            foundAny = true
                        } else if let direct = extractMediaImage(from: item) {
                            result.append(.image(source: direct.url, fileName: nil, caption: caption ?? direct.caption))
                            foundAny = true
                        }
                    }
                }
                if !foundAny, let direct = extractMediaImage(from: data) {
                    result.append(.image(source: direct.url, fileName: nil, caption: caption ?? direct.caption))
                }

            case "MARKDOWN":
                if let md = trimmedString(data["markdown"]) {
                    result.append(contentsOf: MarkdownBlockParser.parse(md))
                }

            case "LINK", "TWEET", "EMBED":
                if let url = trimmedString(data["url"]), isHTTPURL(url) {
                    result.append(.linkBlock(url: url))
                }

            default:
                if let md = trimmedString(data["markdown"]) {
                    result.append(contentsOf: MarkdownBlockParser.parse(md))
                } else if let direct = extractMediaImage(from: data) {
                    result.append(.image(source: direct.url, fileName: nil, caption: direct.caption))
                }
            }
        }
        return result
    }

    /// Applies DraftJS `inlineStyleRanges` and `entityRanges` (UTF-16 offsets) to produce inline Markdown.
    static func applyDraftInlineFormatting(
        text: String,
        styleRanges: [[String: Any]],
        entityRanges: [[String: Any]],
        entityMap: [String: DraftEntity]
    ) -> String {
        let utf16 = Array(text.utf16)
        let total = utf16.count
        guard total > 0 else { return "" }
        if styleRanges.isEmpty && entityRanges.isEmpty {
            return text
        }

        struct SpanState: Equatable {
            var bold = false
            var italic = false
            var strike = false
            var code = false
            var linkURL: String? = nil
        }

        var states = Array(repeating: SpanState(), count: total)

        for range in styleRanges {
            guard let style = (range["style"] as? String)?.uppercased(),
                  let offset = intValue(range["offset"]),
                  let length = intValue(range["length"]),
                  length > 0 else { continue }
            let start = max(0, min(offset, total))
            let end = max(start, min(offset + length, total))
            for i in start..<end {
                switch style {
                case "BOLD": states[i].bold = true
                case "ITALIC": states[i].italic = true
                case "STRIKETHROUGH": states[i].strike = true
                case "CODE": states[i].code = true
                default: break
                }
            }
        }

        for range in entityRanges {
            guard let key = stringKey(range["key"]),
                  let entity = entityMap[key],
                  entity.type.uppercased() == "LINK",
                  let url = trimmedString(entity.data["url"]),
                  isHTTPURL(url),
                  let offset = intValue(range["offset"]),
                  let length = intValue(range["length"]),
                  length > 0 else { continue }
            let start = max(0, min(offset, total))
            let end = max(start, min(offset + length, total))
            for i in start..<end {
                states[i].linkURL = url
            }
        }

        // Partition into contiguous runs sharing the same SpanState.
        var output = ""
        var i = 0
        while i < total {
            let state = states[i]
            var j = i + 1
            while j < total && states[j] == state {
                j += 1
            }
            let slice = String(decoding: utf16[i..<j], as: UTF16.self)
            output += formatSlice(slice, bold: state.bold, italic: state.italic, strike: state.strike, code: state.code, linkURL: state.linkURL)
            i = j
        }
        return output
    }

    private static func formatSlice(
        _ slice: String,
        bold: Bool,
        italic: Bool,
        strike: Bool,
        code: Bool,
        linkURL: String?
    ) -> String {
        guard !slice.isEmpty else { return "" }
        if !bold && !italic && !strike && !code && linkURL == nil {
            return slice
        }

        // Keep leading/trailing whitespace outside emphasis markers so InlineParser matches cleanly.
        let leadingSpaces = String(slice.prefix(while: \.isWhitespace))
        let trailingSpaces = String(slice.reversed().prefix(while: \.isWhitespace).reversed())
        let core = slice.trimmingCharacters(in: .whitespaces)
        guard !core.isEmpty else { return slice }

        var formatted = core
        if code {
            let ticks = core.contains("`") ? "``" : "`"
            formatted = "\(ticks)\(core)\(ticks)"
        } else {
            if strike { formatted = "~~\(formatted)~~" }
            if italic { formatted = "*\(formatted)*" }
            if bold { formatted = "**\(formatted)**" }
        }

        if let linkURL {
            formatted = "[\(formatted)](\(linkURL))"
        }

        return leadingSpaces + formatted + trailingSpaces
    }

    // MARK: - Helpers

    private struct AuthorInfo {
        let name: String?
        let screenName: String?

        var displayLabel: String? {
            switch (name, screenName) {
            case (let n?, let s?) where !n.isEmpty && !s.isEmpty:
                return "\(n) (@\(s))"
            case (_, let s?) where !s.isEmpty:
                return "@\(s)"
            case (let n?, _) where !n.isEmpty:
                return n
            default:
                return nil
            }
        }
    }

    private static func extractAuthor(from tweet: [String: Any]) -> AuthorInfo {
        let author = tweet["author"] as? [String: Any]
        return AuthorInfo(
            name: trimmedString(author?["name"]),
            screenName: trimmedString(author?["screen_name"])
        )
    }

    private static func extractTweetText(from tweet: [String: Any]) -> String? {
        // Prefer `raw_text` with `facets` if available so t.co links expand cleanly.
        if let rawTextObj = tweet["raw_text"] as? [String: Any],
           let raw = rawTextObj["text"] as? String,
           !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let facets = rawTextObj["facets"] as? [[String: Any]], !facets.isEmpty {
                let expanded = applyRawTextFacets(raw, facets: facets)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !expanded.isEmpty { return expanded }
            }
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmedString(tweet["text"])
    }

    private static func applyRawTextFacets(_ text: String, facets: [[String: Any]]) -> String {
        let utf16 = Array(text.utf16)
        struct Replacement {
            let start: Int
            let end: Int
            let value: String
        }
        var replacements: [Replacement] = []
        for facet in facets {
            let type = (facet["type"] as? String)?.lowercased() ?? ""
            guard let indices = facet["indices"] as? [Any],
                  indices.count >= 2,
                  let start = intValue(indices[0]),
                  let end = intValue(indices[1]),
                  start >= 0, end > start, end <= utf16.count else { continue }

            if type == "url", let replacement = trimmedString(facet["replacement"]), isHTTPURL(replacement) {
                let display = trimmedString(facet["display"]) ?? replacement
                replacements.append(Replacement(start: start, end: end, value: "[\(display)](\(replacement))"))
            } else if type == "media" {
                // Drop redundant trailing t.co photo self-link since we render the image block directly.
                replacements.append(Replacement(start: start, end: end, value: ""))
            }
        }
        guard !replacements.isEmpty else { return text }

        // Apply from right to left so indices remain valid.
        let sorted = replacements.sorted { $0.start > $1.start }
        var units = utf16
        for rep in sorted {
            guard rep.start <= units.count, rep.end <= units.count else { continue }
            units.replaceSubrange(rep.start..<rep.end, with: Array(rep.value.utf16))
        }
        return String(decoding: units, as: UTF16.self)
    }

    private static func extractTweetPhotos(from tweet: [String: Any]) -> [MediaImageInfo] {
        guard let media = tweet["media"] as? [String: Any] else { return [] }
        var seen = Set<String>()
        var result: [MediaImageInfo] = []

        func add(_ item: [String: Any]) {
            guard let info = extractMediaImage(from: item),
                  !seen.contains(info.url) else { return }
            seen.insert(info.url)
            result.append(info)
        }

        if let photos = media["photos"] as? [[String: Any]] {
            for p in photos { add(p) }
        }
        if let all = media["all"] as? [[String: Any]] {
            for item in all {
                let type = (item["type"] as? String)?.lowercased() ?? ""
                if type == "photo" || type == "image" {
                    add(item)
                }
            }
        }
        return result
    }

    private static func extractArticleMediaEntities(from articleDict: [String: Any]) -> [String: MediaImageInfo] {
        var lookup: [String: MediaImageInfo] = [:]
        if let arr = articleDict["media_entities"] as? [[String: Any]] {
            for item in arr {
                if let id = stringKey(item["media_id"]) ?? stringKey(item["id"]),
                   let info = extractMediaImage(from: item) {
                    lookup[id] = info
                }
            }
        } else if let dict = articleDict["media_entities"] as? [String: Any] {
            for (k, v) in dict {
                if let item = v as? [String: Any], let info = extractMediaImage(from: item) {
                    let id = stringKey(item["media_id"]) ?? k
                    lookup[id] = info
                }
            }
        }
        return lookup
    }

    private static func extractEntityMap(from raw: Any?) -> [String: DraftEntity] {
        var map: [String: DraftEntity] = [:]
        if let dict = raw as? [String: Any] {
            for (key, value) in dict {
                if let obj = value as? [String: Any],
                   let type = trimmedString(obj["type"]) {
                    let data = obj["data"] as? [String: Any] ?? [:]
                    map[key] = DraftEntity(type: type, data: data)
                }
            }
        } else if let arr = raw as? [[String: Any]] {
            for entry in arr {
                if let key = stringKey(entry["key"]),
                   let value = entry["value"] as? [String: Any],
                   let type = trimmedString(value["type"]) {
                    let data = value["data"] as? [String: Any] ?? [:]
                    map[key] = DraftEntity(type: type, data: data)
                }
            }
        }
        return map
    }

    private static func extractMediaImage(from dict: [String: Any]) -> MediaImageInfo? {
        let mediaInfo = dict["media_info"] as? [String: Any]
        let candidates: [String?] = [
            trimmedString(mediaInfo?["original_img_url"]),
            trimmedString(mediaInfo?["url"]),
            trimmedString(dict["original_img_url"]),
            trimmedString(dict["url"]),
            trimmedString(dict["src"]),
            trimmedString(dict["media_url_https"])
        ]
        guard let url = candidates.compactMap({ $0 }).first(where: { isHTTPURL($0) }) else {
            return nil
        }
        let caption = trimmedString(dict["altText"])
            ?? trimmedString(dict["alt_text"])
            ?? trimmedString(dict["ext_alt_text"])
            ?? trimmedString(dict["caption"])
            ?? trimmedString(mediaInfo?["alt_text"])
        return MediaImageInfo(url: url, caption: caption)
    }

    private static func makeTweetTitle(author: AuthorInfo, blocks: [ArticleBlock], rawText: String) -> String {
        let firstPlain = blocks.compactMap { $0.plainSentences.first }.first
            ?? rawText.components(separatedBy: .newlines).first
            ?? ""
        let cleanedSnippet = firstPlain
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        let maxSnippetLen = 56
        let shortSnippet: String
        if cleanedSnippet.count > maxSnippetLen {
            shortSnippet = String(cleanedSnippet.prefix(maxSnippetLen)).trimmingCharacters(in: .whitespaces) + "…"
        } else {
            shortSnippet = cleanedSnippet
        }

        if let label = author.displayLabel {
            return shortSnippet.isEmpty ? "\(label) on X" : "\(label): \(shortSnippet)"
        }
        return shortSnippet.isEmpty ? "X Post" : shortSnippet
    }

    private static func resolveCanonicalSourceURL(tweet: [String: Any], fallback: URL) -> String {
        if let raw = trimmedString(tweet["url"]),
           let url = URL(string: raw),
           isHTTPURL(raw),
           let host = url.host?.lowercased(),
           xHosts.contains(host) {
            return raw
        }
        return fallback.absoluteString
    }

    private static func isNumericId(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy(\.isNumber)
    }

    private static func isHTTPURL(_ s: String) -> Bool {
        let lower = s.lowercased()
        return lower.hasPrefix("https://") || lower.hasPrefix("http://")
    }

    private static func trimmedString(_ value: Any?) -> String? {
        guard let str = value as? String else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String { return Int(s) }
        return nil
    }

    private static func stringKey(_ value: Any?) -> String? {
        if let s = value as? String, !s.isEmpty { return s }
        if let i = value as? Int { return String(i) }
        if let n = value as? NSNumber { return n.stringValue }
        return nil
    }
}
