import Foundation
import XCTest
@testable import ReadingCore

/// #89 含數字與尾端版本號專有名詞（GPT-4o、Web3、Gemini Decision 1、Llama 3、Claude 3.5）偵測、反白與整組點擊測試。
final class ProperNounVersionNumberTests: XCTestCase {
    func testAlphanumericMixedWordsDetectedHighlightedTappedAndLookedUp() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            return AIHTTPResponse(
                statusCode: 200,
                data: TestFixtureBuilder.googleDecisionsResponse(for: req, approvedTerms: ["GPT-4o", "Web3"])
            )
        }
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")]
        ))

        let article = try service.importArticle(
            title: "AI Products",
            rawBody: "Teams benchmark GPT-4o for Web3 analytics."
        )

        let candidates = service.extractProperNounCandidates(for: article)
        let candidateTerms = Set(candidates.map(\.term))
        XCTAssertTrue(candidateTerms.contains("GPT-4o"), "應納入英數混合詞 GPT-4o")
        XCTAssertTrue(candidateTerms.contains("Web3"), "應納入英數混合詞 Web3")

        let detected = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertEqual(Set(detected.detected.map(\.term)), Set(["GPT-4o", "Web3"]))

        let tokens = service.tokenize(unit: article.focusUnits[1])
        let highlights = try service.highlightStylesByUnit(articleId: article.id, forTokenGroups: [1: tokens])

        for term in ["GPT-4o", "Web3"] {
            let tok = try XCTUnwrap(tokens.first { $0.text == term })
            XCTAssertTrue(tok.isWord)
            XCTAssertEqual(highlights[1]?[tok.id], .properNoun)

            let tap = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: tokens, tappedTokenId: tok.id)
            XCTAssertEqual(tap.primaryMode, .properNoun)
            XCTAssertEqual(tap.selectedSpan.surfaceText, term)
            XCTAssertEqual(tap.selectedSpan.matchedLemma, term.lowercased())

            let lookup = try service.lookupWord(surfaceForm: tap.selectedSpan.surfaceText, preferProperNoun: true)
            XCTAssertTrue(lookup.showingProperNoun)
            XCTAssertEqual(lookup.lemma, term.lowercased())
        }
    }

    func testTrailingVersionNumberAttachmentHighlightAndTapOnAnyWordOrTrailingDigit() async throws {
        let transport = MockAIHTTPTransport { req, _ in
            return AIHTTPResponse(
                statusCode: 200,
                data: TestFixtureBuilder.googleDecisionsResponse(
                    for: req,
                    approvedTerms: ["Gemini Decision 1", "Llama 3", "Claude 3.5"]
                )
            )
        }
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try TestFixtureBuilder.makeSampleReferenceDictionary(),
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-valid"])
        )
        try service.saveAISettingsConfig(AISettingsConfig(
            decisionModels: [AIModelConfig(provider: .google, modelId: "gemini-decision-1")]
        ))

        let article = try service.importArticle(
            title: "Model Versions",
            rawBody: "This is Gemini Decision 1 that runs fast. Teams also evaluate Llama 3 and Claude 3.5."
        )

        let candidates = service.extractProperNounCandidates(for: article)
        let candidateTerms = Set(candidates.map(\.term))
        XCTAssertTrue(candidateTerms.contains("Gemini Decision 1"))
        XCTAssertTrue(candidateTerms.contains("Llama 3"))
        XCTAssertTrue(candidateTerms.contains("Claude 3.5"))
        XCTAssertFalse(candidateTerms.contains("1 that"), "絕不可產生數字開頭的後向配對雜訊 1 that")

        _ = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)

        // Unit 1: "This is Gemini Decision 1 that runs fast."
        let u1Tokens = service.tokenize(unit: article.focusUnits[1])
        let u2Tokens = service.tokenize(unit: article.focusUnits[2])
        let highlights = try service.highlightStylesByUnit(articleId: article.id, forTokenGroups: [1: u1Tokens, 2: u2Tokens])

        let geminiTok = try XCTUnwrap(u1Tokens.first { $0.text == "Gemini" })
        let decisionTok = try XCTUnwrap(u1Tokens.first { $0.text == "Decision" })
        let oneTok = try XCTUnwrap(u1Tokens.first { $0.text == "1" })
        XCTAssertTrue(oneTok.isNumeric)
        XCTAssertFalse(oneTok.isWord, "純數字不應改變 isWord 索引，避免破壞片語與代詞位置")

        // 整組包含尾端數字都要反白為 .properNoun
        XCTAssertEqual(highlights[1]?[geminiTok.id], .properNoun)
        XCTAssertEqual(highlights[1]?[decisionTok.id], .properNoun)
        XCTAssertEqual(highlights[1]?[oneTok.id], .properNoun)

        // 點擊 Gemini、Decision 或尾端數字 1，點擊仲裁皆回傳整組 "Gemini Decision 1"，且保留手動擴選能力
        for tapped in [geminiTok, decisionTok, oneTok] {
            let tap = try service.resolveReadingTap(articleId: article.id, focusIndex: 1, tokens: u1Tokens, tappedTokenId: tapped.id)
            XCTAssertEqual(tap.primaryMode, .properNoun, "點擊 \(tapped.text) 應判為專有名詞")
            XCTAssertEqual(tap.selectedSpan.surfaceText, "Gemini Decision 1")
            XCTAssertEqual(tap.selectedSpan.matchedLemma, "gemini decision 1")
            XCTAssertEqual(tap.selectedSpan.wordTokenIds, [geminiTok.id, decisionTok.id, oneTok.id])
            XCTAssertTrue(tap.canExpandLeft, "版本號專有名詞仍應保留向左多包一字的能力")
            XCTAssertTrue(tap.canExpandRight, "版本號專有名詞仍應保留向右多包一字的能力")
        }

        // Unit 2: "Teams also evaluate Llama 3 and Claude 3.5."
        let llamaTok = try XCTUnwrap(u2Tokens.first { $0.text == "Llama" })
        let threeTok = try XCTUnwrap(u2Tokens.first { $0.text == "3" })
        let claudeTok = try XCTUnwrap(u2Tokens.first { $0.text == "Claude" })
        let threeFiveTok = try XCTUnwrap(u2Tokens.first { $0.text == "3.5" })

        XCTAssertEqual(highlights[2]?[llamaTok.id], .properNoun)
        XCTAssertEqual(highlights[2]?[threeTok.id], .properNoun)
        XCTAssertEqual(highlights[2]?[claudeTok.id], .properNoun)
        XCTAssertEqual(highlights[2]?[threeFiveTok.id], .properNoun)

        let tapThree = try service.resolveReadingTap(articleId: article.id, focusIndex: 2, tokens: u2Tokens, tappedTokenId: threeTok.id)
        XCTAssertEqual(tapThree.primaryMode, .properNoun)
        XCTAssertEqual(tapThree.selectedSpan.surfaceText, "Llama 3")

        let tapThreeFive = try service.resolveReadingTap(articleId: article.id, focusIndex: 2, tokens: u2Tokens, tappedTokenId: threeFiveTok.id)
        XCTAssertEqual(tapThreeFive.primaryMode, .properNoun)
        XCTAssertEqual(tapThreeFive.selectedSpan.surfaceText, "Claude 3.5")
    }
}
