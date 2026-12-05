import Foundation

extension ReadingService {
    /// Builds a stored `Article` from normalised content (legacy `paragraphs` kept as plain sentences).
    func makeArticle(from prepared: PreparedArticle, id: String, now: Date) -> Article {
        Article(
            id: id,
            title: prepared.title,
            rawBody: prepared.rawBody,
            paragraphs: ArticleBlocks.plainParagraphs(blocks: prepared.blocks),
            sentenceCount: prepared.sentenceCount,
            farthestFocusIndex: 0,
            lastFocusIndex: 0,
            createdAt: now,
            updatedAt: now,
            lang: "en",
            blocks: prepared.blocks,
            sourceURL: prepared.sourceURL
        )
    }

    /// Fetches a public web page and returns a lightweight pre-import preview (no image downloads or DB writes yet).
    public func previewWebArticle(urlString: String) async throws -> ArticleImportPreview {
        let normalizedURL = try WebArticleExtractor.normalizeURL(urlString)
        guard let fetcher = webFetcher else {
            throw WebImportError.fetcherUnavailable
        }
        let (html, finalURL) = try await fetcher.fetchText(url: normalizedURL)
        return try WebArticleExtractor.extract(html: html, sourceURL: finalURL)
    }

    /// Confirms a web import preview: caches remote images locally, writes the article to SQLite, and returns it.
    @discardableResult
    public func importWebArticle(
        preview: ArticleImportPreview,
        titleOverride: String? = nil,
        now: Date = Date()
    ) async throws -> Article {
        let articleId = UUID().uuidString
        let blocksWithImages: [ArticleBlock]
        if let fetcher = webFetcher, preview.imageCount > 0 {
            blocksWithImages = await imageCache.cacheImages(
                for: preview.blocks,
                articleId: articleId,
                fetcher: fetcher
            )
        } else {
            blocksWithImages = preview.blocks
        }

        let resolvedTitle = (titleOverride ?? preview.title).trimmingCharacters(in: .whitespacesAndNewlines)
        let prepared = ArticlePreparer.prepare(
            title: resolvedTitle.isEmpty ? preview.title : resolvedTitle,
            rawBody: preview.rawBody,
            blocks: blocksWithImages,
            sourceURL: preview.sourceURL
        )
        let article = makeArticle(from: prepared, id: articleId, now: now)
        do {
            try insertPreparedArticle(article)
        } catch {
            try? imageCache.deleteImages(for: articleId)
            throw error
        }
        return article
    }

    /// Resolves a locally cached image file URL for an article image block.
    public func cachedImageURL(articleId: String, fileName: String) -> URL? {
        imageCache.imageFileURL(articleId: articleId, fileName: fileName)
    }
}
