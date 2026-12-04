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
}
