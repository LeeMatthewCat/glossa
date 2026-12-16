import Foundation
import XCTest
@testable import ReadingCore

/// #87 / #88 邊界測試：2,000 詞上限優先保留順序、撞詞大小寫三邊隔離、手動一般單字不被 AI 覆蓋。
final class ProperNounCapAndCaseIsolationEdgeCaseTests: XCTestCase {
    private func makeMiniRefDict(words: [String]) throws -> ReferenceDictionary {
        let db = try SQLiteDatabase(path: ":memory:", readOnly: false)
        try db.execute(
            """
            CREATE TABLE entries (
                lemma TEXT PRIMARY KEY,
                ipa TEXT NOT NULL DEFAULT '',
                primary_pos TEXT NOT NULL,
                zh_brief TEXT NOT NULL,
                definitions_json TEXT NOT NULL,
                examples_json TEXT NOT NULL,
                inflections_json TEXT NOT NULL,
                word_freq REAL NOT NULL DEFAULT 0.0
            );
            CREATE TABLE inflections (form TEXT NOT NULL, lemma TEXT NOT NULL, form_label TEXT NOT NULL, PRIMARY KEY (form, lemma));
            CREATE TABLE relations (source_lemma TEXT NOT NULL, target_lemma TEXT NOT NULL, relation_type TEXT NOT NULL, rank INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (source_lemma, target_lemma, relation_type));
            CREATE TABLE metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);
            """
        )
        for word in words {
            let defs = #"[{"pos":"名","zh":"詞義","en":"\#(word)"}]"#
            try db.execute(
                "INSERT INTO entries VALUES (?, '', '名', '詞義', ?, '[]', '[]', 5.0);",
                bindings: [.text(word), .text(defs)]
            )
        }
        return ReferenceDictionary(database: db)
    }

    func testTransformerCaseCollisionEnforcesUnifiedGateAcrossHighlightTapAndLookup() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            return AIHTTPResponse(
                statusCode: 200,
                data: TestFixtureBuilder.googleDecisionsResponse(for: req, approvedTerms: ["Transformer"])
            )
        }
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try makeMiniRefDict(words: ["transformer", "model", "electrical", "scale", "unlike", "power"]),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")]
        ))

        let article = try service.importArticle(
            title: "Attention Architecture",
            rawBody: "Transformer models scale well. Unlike a power transformer in electrical grids."
        )

        _ = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        // 即使焦點抵達後 Transformer 已被收錄為 properNounEntry，且使用者尚未收錄一般單字 transformer
        _ = try service.collectProperNounsOnFocusArrival(articleId: article.id, focusIndex: 1)

        let u1Tokens = service.tokenize(unit: article.focusUnits[1])
        let u2Tokens = service.tokenize(unit: article.focusUnits[2])
        let highlights = try service.highlightStylesByUnit(articleId: article.id, forTokenGroups: [1: u1Tokens, 2: u2Tokens])

        let upperTok = try XCTUnwrap(u1Tokens.first { $0.text == "Transformer" })
        let lowerTok = try XCTUnwrap(u2Tokens.first { $0.text == "transformer" })

        // 1. 畫面反白：大寫反白為 .properNoun，小寫不反白
        XCTAssertEqual(highlights[1]?[upperTok.id], .properNoun)
        XCTAssertNil(highlights[2]?[lowerTok.id])

        // 2. 點擊仲裁：大寫判為 .properNoun，小寫判為 .word
        let upperTap = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: u1Tokens, tappedTokenId: upperTok.id)
        XCTAssertEqual(upperTap.primaryMode, .properNoun)
        let lowerTap = try service.resolveReadingTap(articleId: article.id, focusIndex: 2, tokens: u2Tokens, tappedTokenId: lowerTok.id)
        XCTAssertEqual(lowerTap.primaryMode, .word)

        // 3. 查字結果：大寫顯示專有名詞，小寫顯示一般英文單字
        let upperLookup = try service.lookupWord(surfaceForm: "Transformer")
        XCTAssertTrue(upperLookup.showingProperNoun)
        let lowerLookup = try service.lookupWord(surfaceForm: "transformer")
        XCTAssertFalse(lowerLookup.showingProperNoun)
        XCTAssertEqual(lowerLookup.counterpartInfo?.isProperNoun, true)
    }

    func testManualGeneralVocabForLowercaseOOVIsNeverOverriddenByAIDetection() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            return AIHTTPResponse(
                statusCode: 200,
                data: TestFixtureBuilder.googleDecisionsResponse(for: req, approvedTerms: ["kubernetes"])
            )
        }
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try makeMiniRefDict(words: ["deploy", "with"]),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")]
        ))

        // 使用者先手動將全小寫 kubernetes 收藏為一般單字
        _ = try service.collectActiveWord(lemma: "kubernetes", displayForm: "kubernetes")

        let article = try service.importArticle(
            title: "Ops",
            rawBody: "Teams deploy with kubernetes."
        )

        _ = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        let arrivalCollected = try service.collectProperNounsOnFocusArrival(articleId: article.id, focusIndex: 1)
        XCTAssertTrue(arrivalCollected.isEmpty, "焦點抵達不應替使用者已收藏的一般全小寫詞自動覆寫建立專有名詞")

        let u1Tokens = service.tokenize(unit: article.focusUnits[1])
        let k8sTok = try XCTUnwrap(u1Tokens.first { $0.text == "kubernetes" })
        let highlights = try service.highlightStylesByUnit(articleId: article.id, forTokenGroups: [1: u1Tokens])
        XCTAssertEqual(highlights[1]?[k8sTok.id], .unknown, "應維持使用者手動收藏的一般單字高亮樣式")

        let tap = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: u1Tokens, tappedTokenId: k8sTok.id)
        XCTAssertEqual(tap.primaryMode, .word, "點擊不應被 AI 覆蓋為專有名詞")

        let lookup = try service.lookupWord(surfaceForm: "kubernetes")
        XCTAssertFalse(lookup.showingProperNoun)
        XCTAssertEqual(lookup.generalEntry?.entryKind, .active)
    }

    func testCandidateCap2000PrioritizesCapitalizedAndCamelCaseOverLowercaseOOV() throws {
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try makeMiniRefDict(words: ["and"])
        )
        let letters = Array("abcdefghijklmnopqrstuvwxyz")
        func code(_ i: Int) -> String {
            let a = letters[(i / 676) % 26]
            let b = letters[(i / 26) % 26]
            let c = letters[i % 26]
            return "\(a)\(b)\(c)"
        }

        // 先放 1,500 個全小寫 OOV，再放 1,500 個大寫駝峰詞（總計 3,000 > 2,000 上限）
        let lowerOOVs = (0..<1500).map { "oovterm\(code($0))" }
        let upperCamel = (0..<1500).map { "CapTerm\(code($0).uppercased())" }
        let body = (lowerOOVs + upperCamel).joined(separator: " and ") + "."
        let article = try service.importArticle(title: "the", rawBody: body)

        let candidates = service.extractProperNounCandidates(for: article)
        XCTAssertEqual(candidates.count, 2_000)

        let selectedLemmas = Set(candidates.map(\.lemma))
        // 全部 1,500 個大寫／駝峰詞必須優先完整保留
        for term in upperCamel {
            XCTAssertTrue(selectedLemmas.contains(term.lowercased()), "大寫／駝峰候選詞 \(term) 必須優先保留")
        }
        // 剩餘 500 個名額由全小寫 OOV 依序補入
        let retainedLowerCount = lowerOOVs.filter { selectedLemmas.contains($0) }.count
        XCTAssertEqual(retainedLowerCount, 500)
    }
}
