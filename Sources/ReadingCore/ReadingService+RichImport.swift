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

    /// Fetches a public web page or X / Twitter post (via FxTwitter API) and returns a lightweight pre-import preview.
    public func previewWebArticle(urlString: String) async throws -> ArticleImportPreview {
        let normalizedURL = try WebArticleExtractor.normalizeURL(urlString)
        if let xRoute = FxTwitterParser.match(url: normalizedURL) {
            return try await previewXPost(route: xRoute)
        }
        guard let fetcher = webFetcher else {
            throw WebImportError.fetcherUnavailable
        }
        let (html, finalURL) = try await fetcher.fetchText(url: normalizedURL)
        return try WebArticleExtractor.extract(html: html, sourceURL: finalURL)
    }

    private func previewXPost(route: FxTwitterRoute) async throws -> ArticleImportPreview {
        switch route {
        case .unsupportedArticleLink:
            throw WebImportError.xArticleBareLinkUnsupported
        case .unsupportedXURL:
            throw WebImportError.xUnsupportedURL
        case .status(_, _, let canonicalURL, let apiURL):
            guard let fetcher = webFetcher else {
                throw WebImportError.fetcherUnavailable
            }
            let response: WebFetchResponse
            do {
                response = try await fetcher.fetch(url: apiURL)
            } catch WebImportError.httpStatus(let code) where code == 401 || code == 403 || code == 404 {
                throw WebImportError.xPostUnavailable(code)
            } catch WebImportError.httpStatus(let code) {
                throw WebImportError.xServiceError("伺服器回應 HTTP \(code)")
            } catch WebImportError.networkFailure(let detail) {
                throw WebImportError.xServiceError(detail)
            } catch {
                throw WebImportError.xServiceError(error.localizedDescription)
            }
            return try FxTwitterParser.parse(jsonData: response.data, sourceURL: canonicalURL)
        }
    }

    /// Confirms a web import preview: caches remote images locally, writes the article to SQLite, and returns it.
    @discardableResult
    public func importWebArticle(
        preview: ArticleImportPreview,
        titleOverride: String? = nil,
        now: Date = Date()
    ) async throws -> Article {
        try Task.checkCancellation()
        let articleId = UUID().uuidString
        do {
            let blocksWithImages: [ArticleBlock]
            if let fetcher = webFetcher, preview.imageCount > 0 {
                blocksWithImages = try await imageCache.cacheImages(
                    for: preview.blocks,
                    articleId: articleId,
                    fetcher: fetcher
                )
            } else {
                blocksWithImages = preview.blocks
            }
            try Task.checkCancellation()

            let resolvedTitle = (titleOverride ?? preview.title).trimmingCharacters(in: .whitespacesAndNewlines)
            let prepared = ArticlePreparer.prepare(
                title: resolvedTitle.isEmpty ? preview.title : resolvedTitle,
                rawBody: preview.rawBody,
                blocks: blocksWithImages,
                sourceURL: preview.sourceURL
            )
            let article = makeArticle(from: prepared, id: articleId, now: now)
            try insertPreparedArticle(article)
            return article
        } catch {
            try? imageCache.deleteImages(for: articleId)
            throw error
        }
    }

    /// Resolves a locally cached image file URL for an article image block.
    public func cachedImageURL(articleId: String, fileName: String) -> URL? {
        imageCache.imageFileURL(articleId: articleId, fileName: fileName)
    }
}
