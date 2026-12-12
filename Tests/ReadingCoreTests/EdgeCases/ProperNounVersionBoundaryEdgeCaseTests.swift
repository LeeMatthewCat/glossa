import Foundation
import XCTest
@testable import ReadingCore

/// #89 邊界測試：版本號遇逗號／句號／冒號截斷、不產生 `1 that` 雜訊、純獨立數字不被誤納入候選詞。
final class ProperNounVersionBoundaryEdgeCaseTests: XCTestCase {
    func testVersionNumberTruncatesAtPunctuationAndExcludesStandaloneNumbers() throws {
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary()
        )

        let article = try service.importArticle(
            title: "Boundary Checks",
            rawBody: """
            This is Gemini Decision 1, which runs locally.
            In 2026, teams bought 3 apples and tested 42 cases.
            Consider Gemini Decision 1: Next Phase.
            """
        )

        let candidates = service.extractProperNounCandidates(for: article)
        let terms = Set(candidates.map(\.term))
        let lemmas = Set(candidates.map(\.lemma))

        // 逗號與冒號前皆正確截斷為 Gemini Decision 1
        XCTAssertTrue(terms.contains("Gemini Decision 1"))
        XCTAssertFalse(terms.contains(where: { $0.contains("1") && ($0.contains(",") || $0.contains(":") || $0.contains("which") || $0.contains("Next")) }),
                       "不可跨逗號或冒號黏附後續詞彙：\(terms)")

        // 純獨立數字與計數絕不可納入候選詞
        XCTAssertFalse(lemmas.contains("2026"))
        XCTAssertFalse(lemmas.contains("3"))
        XCTAssertFalse(lemmas.contains("42"))
        XCTAssertFalse(lemmas.contains("3 apples"))
        XCTAssertFalse(lemmas.contains("1 which"))
    }
}
