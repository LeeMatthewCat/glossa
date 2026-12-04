import Foundation

/// Normalised, not-yet-stored article content (shared by paste, web and X imports).
public struct PreparedArticle: Sendable {
    public var title: String
    public var rawBody: String
    public var blocks: [ArticleBlock]
    public var sourceURL: String?

    public var sentenceCount: Int { ArticleBlocks.sentenceCount(blocks: blocks) }
    public var imageCount: Int { ArticleBlocks.imageCount(blocks: blocks) }
}

public enum ArticlePreparer {
    /// Pasted text may be plain text, Markdown or a basic HTML fragment.
    public static func blocks(fromPasted raw: String) -> [ArticleBlock] {
        let text = looksLikeHTML(raw) ? HTMLToMarkdown.convert(raw) : raw
        return MarkdownBlockParser.parse(text)
    }

    public static func looksLikeHTML(_ raw: String) -> Bool {
        var outsideFences = ""
        var inFence = false
        for line in raw.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { inFence.toggle(); continue }
            if !inFence { outsideFences += line + "\n" }
        }
        let pattern = #"<(p|div|h[1-6]|ul|ol|li|blockquote|pre|table|img|a|br|strong|em|b|i|code|hr|span|figure)(\s[^>]*)?/?>"#
        return outsideFences.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Resolves the title (blank → first H1 or first sentence) and drops an H1 that merely repeats the title.
    public static func prepare(
        title: String?,
        rawBody: String,
        blocks: [ArticleBlock],
        sourceURL: String? = nil
    ) -> PreparedArticle {
        var blocks = blocks
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var resolved = trimmedTitle

        if resolved.isEmpty {
            if case .heading(1, let text)? = blocks.first, !InlineParser.plainText(text).isEmpty {
                resolved = InlineParser.plainText(text)
                blocks.removeFirst()
            } else {
                let paragraphs = ArticleBlocks.plainParagraphs(blocks: blocks)
                resolved = ArticleSplitter.extractTitle(from: rawBody, paragraphs: paragraphs)
            }
        } else if case .heading(1, let text)? = blocks.first,
                  InlineParser.plainText(text).caseInsensitiveCompare(resolved) == .orderedSame {
            blocks.removeFirst()
        }
        return PreparedArticle(title: resolved, rawBody: rawBody, blocks: blocks, sourceURL: sourceURL)
    }
}
