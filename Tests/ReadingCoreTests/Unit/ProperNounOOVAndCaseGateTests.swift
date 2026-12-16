import Foundation
import XCTest
@testable import ReadingCore

/// #88 專有名詞全小寫未登錄詞（OOV）初篩與三邊統一大小寫閘門單元測試。
final class ProperNounOOVAndCaseGateTests: XCTestCase {
    private func makeTechReferenceDictionary() throws -> ReferenceDictionary {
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
            CREATE TABLE inflections (
                form TEXT NOT NULL,
                lemma TEXT NOT NULL,
                form_label TEXT NOT NULL,
                PRIMARY KEY (form, lemma)
            );
            CREATE TABLE relations (
                source_lemma TEXT NOT NULL,
                target_lemma TEXT NOT NULL,
                relation_type TEXT NOT NULL,
                rank INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (source_lemma, target_lemma, relation_type)
            );
            CREATE TABLE metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);
            """
        )
        let knownWords: [(String, String, String)] = [
            ("docker", "名", "碼頭工人"),
            ("rust", "名", "鐵鏽"),
            ("react", "動", "反應"),
            ("transformer", "名", "變壓器"),
            ("use", "動", "使用"),
            ("deploy", "動", "部署"),
            ("run", "動", "執行"),
            ("cluster", "名", "叢集"),
            ("electrical", "形", "電力的"),
            ("service", "名", "服務"),
            ("scale", "動", "擴展"),
            ("model", "名", "模型"),
            ("zero", "數", "零"),
            ("downtime", "名", "停機時間"),
            ("behind", "介", "在……後方"),
            ("with", "介", "以；搭配"),
            ("unlike", "介", "不同於"),
            ("power", "名", "電力")
        ]
        for (lemma, pos, zh) in knownWords {
            let defs = #"[{"pos":"\#(pos)","zh":"\#(zh)","en":"\#(lemma)"}]"#
            try db.execute(
                "INSERT INTO entries VALUES (?, '', ?, ?, ?, '[]', '[]', 5.0);",
                bindings: [.text(lemma), .text(pos), .text(zh), .text(defs)]
            )
        }
        let inflections: [(String, String, String)] = [
            ("clusters", "cluster", "複數"),
            ("models", "model", "複數"),
            ("services", "service", "複數"),
            ("deployed", "deploy", "過去式"),
            ("runs", "run", "第三人稱"),
            ("running", "run", "現在分詞"),
            ("transformers", "transformer", "複數")
        ]
        for (form, lemma, label) in inflections {
            try db.execute(
                "INSERT INTO inflections VALUES (?, ?, ?);",
                bindings: [.text(form), .text(lemma), .text(label)]
            )
        }
        return ReferenceDictionary(database: db)
    }

    func testLowercaseOOVTermsEnterCandidatesAndPassUnifiedGateAcrossHighlightTapAndLookup() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            return AIHTTPResponse(
                statusCode: 200,
                data: TestFixtureBuilder.googleDecisionsResponse(
                    for: req,
                    approvedTerms: ["kubernetes", "nginx", "sqlite", "pytorch"]
                )
            )
        }
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try makeTechReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")]
        ))

        let article = try service.importArticle(
            title: "Stack Notes",
            rawBody: "Teams deploy kubernetes behind nginx with sqlite and pytorch for zero-downtime services."
        )

        // 1. 初篩納入全小寫 OOV（kubernetes/nginx/sqlite/pytorch），排除一般詞典字與複合詞（zero-downtime）
        let candidates = service.extractProperNounCandidates(for: article)
        let candidateLemmas = Set(candidates.map(\.lemma))
        XCTAssertTrue(candidateLemmas.contains("kubernetes"))
        XCTAssertTrue(candidateLemmas.contains("nginx"))
        XCTAssertTrue(candidateLemmas.contains("sqlite"))
        XCTAssertTrue(candidateLemmas.contains("pytorch"))
        XCTAssertFalse(candidateLemmas.contains("deploy"))
        XCTAssertFalse(candidateLemmas.contains("services"))
        XCTAssertFalse(candidateLemmas.contains("zero-downtime"))

        // 2. 決策模型核准後，閱讀畫面反白為 .properNoun
        let detected = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertEqual(Set(detected.detected.map(\.lemma)), Set(["kubernetes", "nginx", "sqlite", "pytorch"]))

        let u1Tokens = service.tokenize(unit: article.focusUnits[1])
        let highlights = try service.highlightStylesByUnit(articleId: article.id, forTokenGroups: [1: u1Tokens])
        for term in ["kubernetes", "nginx", "sqlite", "pytorch"] {
            let tok = try XCTUnwrap(u1Tokens.first { $0.text == term })
            XCTAssertEqual(highlights[1]?[tok.id], .properNoun, "\(term) 應反白為專有名詞")

            // 3. 點擊仲裁判定為 .properNoun
            let tap = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: u1Tokens, tappedTokenId: tok.id)
            XCTAssertEqual(tap.primaryMode, .properNoun, "點擊 \(term) 應仲裁為專有名詞")
            XCTAssertEqual(tap.selectedSpan.matchedLemma, term)
        }

        // 4. 焦點抵達收錄後，查字預設顯示專有名詞狀態
        let collected = try service.collectProperNounsOnFocusArrival(articleId: article.id, focusIndex: 1)
        XCTAssertEqual(Set(collected.map(\.lemma)), Set(["kubernetes", "nginx", "sqlite", "pytorch"]))
        let lookup = try service.lookupWord(surfaceForm: "kubernetes")
        XCTAssertTrue(lookup.showingProperNoun)
        XCTAssertNotNil(lookup.properNounEntry)
    }

    func testLowercaseCollidingDictionaryWordsAreExcludedFromPrefilterAndProperNounHighlight() async throws {
        let transport = MockAIHTTPTransport { _, _ in
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"{\"proper_nouns\":[\"docker\",\"rust\",\"react\"]}"}]}}]}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try makeTechReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")]
        ))

        let article = try service.importArticle(
            title: "the",
            rawBody: "the docker and rust react with power models."
        )

        let candidates = service.extractProperNounCandidates(for: article)
        let candidateLemmas = Set(candidates.map(\.lemma))
        XCTAssertFalse(candidateLemmas.contains("docker"), "與詞典撞詞的小寫 docker 不得強掃")
        XCTAssertFalse(candidateLemmas.contains("rust"), "與詞典撞詞的小寫 rust 不得強掃")
        XCTAssertFalse(candidateLemmas.contains("react"), "與詞典撞詞的小寫 react 不得強掃")
        XCTAssertTrue(candidates.isEmpty)

        _ = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertTrue(transport.requests.isEmpty)

        let tokens = service.tokenize(unit: article.focusUnits[1])
        let highlights = try service.highlightStylesByUnit(articleId: article.id, forTokenGroups: [1: tokens])
        for term in ["docker", "rust", "react"] {
            let tok = try XCTUnwrap(tokens.first { $0.text == term })
            XCTAssertNil(highlights[1]?[tok.id])
        }
    }
}
