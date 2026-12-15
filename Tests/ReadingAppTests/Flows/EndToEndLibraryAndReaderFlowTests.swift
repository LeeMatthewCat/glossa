import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// 端對端使用者流程測試（Journeys 1～3，對應 Issue #75）：
/// 1. 文章庫與多元匯入旅程（純文字、Markdown、網頁與 X 貼文 → 開啟閱讀 → 切換 → 刪除並驗證連動資料與圖片快取同步清理）
/// 2. 聚焦句閱讀與 3-2 片語／指代完整旅程（聚焦句切換 → 查詞 → 連續／不連續片語展開與頂部膠囊切換 → 代名詞指代釐清 → 閱讀區視覺圖層渲染不閃退）
/// 3. 3-2 不連續片語跨頁學習閉環（閱讀中收錄不連續片語 → 單字庫篩選「片語」型態找到詞條 → 字卡測驗雙段高亮＋中文挖空完成複習並驗證熟悉度與 FSRS 排程同步）
@MainActor
final class EndToEndLibraryAndReaderFlowTests: XCTestCase {

    // MARK: - Private Helpers

    nonisolated private static let samplePNG = Data([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
        0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
        0x42, 0x60, 0x82
    ])

    private struct TempWorkspace {
        let rootDir: URL
        let dbPath: String
        let imageCacheDir: URL

        init(prefix: String) throws {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            self.rootDir = root
            self.dbPath = root.appendingPathComponent("user.sqlite").path
            self.imageCacheDir = root.appendingPathComponent("images", isDirectory: true)
        }

        func cleanup() {
            try? FileManager.default.removeItem(at: rootDir)
        }
    }

    private final class StubSentenceTranslator: SentenceTranslating, @unchecked Sendable {
        let map: [String: String]

        init(map: [String: String]) {
            self.map = map
        }

        func translateToTraditionalChinese(_ text: String) async throws -> String {
            if let exact = map[text] {
                return exact
            }
            if text.contains("___") {
                return "工程師在生產環境絕不把他的低調指導___。"
            }
            return "工程師在生產環境絕不把他的低調指導視為理所當然。"
        }
    }

    private static func makeApp() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
    }

    private static func renderView<V: View>(_ view: V, size: NSSize = NSSize(width: 1080, height: 740)) {
        makeApp()
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()
        hosting.displayIfNeeded()
        XCTAssertGreaterThan(hosting.fittingSize.width, 0)
    }

    nonisolated private static func geminiSuccessBody(_ text: String) -> Data {
        let escaped = (try? JSONEncoder().encode(text)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
        return Data(#"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}]}"#.utf8)
    }

    nonisolated private static func readRequestBody(_ req: URLRequest) -> String {
        if let body = req.httpBody, let text = String(data: body, encoding: .utf8) {
            return text
        }
        guard let stream = req.httpBodyStream else { return "" }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func makeMiniRefDict() throws -> ReferenceDictionary {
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
            CREATE TABLE metadata (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );
            """
        )

        let entries: [(String, String, String, String, String, String, Double)] = [
            (
                "resilient",
                "/rɪˈzɪl.jənt/",
                "形",
                "有韌性的；能迅速恢復的",
                #"[{"pos":"形","zh":"有韌性的；能迅速恢復的","en":"able to recover quickly"}]"#,
                #"[{"en":"Resilient systems recover cleanly after failure.","zh":"有韌性的系統在故障後能平穩恢復。"}]"#,
                4.8
            ),
            (
                "take ... for granted",
                "",
                "片",
                "視為理所當然",
                #"[{"pos":"片","zh":"視為理所當然","en":"fail to appreciate someone or something"}]"#,
                #"[{"en":"Teams should never take reliability for granted.","zh":"團隊絕不該把可靠性視為理所當然。"}]"#,
                3.6
            ),
            (
                "granted",
                "/ˈɡræn.tɪd/",
                "動",
                "授予；同意",
                #"[{"pos":"動","zh":"授予；同意","en":"agree to give or allow"}]"#,
                #"[{"en":"Access was granted immediately.","zh":"權限已立即核准。"}]"#,
                5.4
            ),
            (
                "up",
                "/ʌp/",
                "副",
                "向上；完成",
                #"[{"pos":"副","zh":"向上；完成","en":"toward a higher place"}]"#,
                #"[{"en":"Look up at the sky.","zh":"抬頭看天空。"}]"#,
                6.8
            ),
            (
                "come up with",
                "",
                "片",
                "想出；提出",
                #"[{"pos":"片","zh":"想出；提出","en":"produce an idea or plan"}]"#,
                #"[{"en":"Elena came up with a practical checklist.","zh":"艾琳娜想出了一份實用的檢查清單。"}]"#,
                4.9
            )
        ]

        for (lemma, ipa, pos, zh, defsJSON, exJSON, freq) in entries {
            try db.execute(
                """
                INSERT INTO entries (lemma, ipa, primary_pos, zh_brief, definitions_json, examples_json, inflections_json, word_freq)
                VALUES (?, ?, ?, ?, ?, ?, '[]', ?);
                """,
                bindings: [.text(lemma), .text(ipa), .text(pos), .text(zh), .text(defsJSON), .text(exJSON), .real(freq)]
            )
        }
        try db.execute("INSERT INTO inflections VALUES ('took', 'take', '過去式');")
        try db.execute("INSERT INTO inflections VALUES ('came', 'come', '過去式');")
        return ReferenceDictionary(database: db)
    }

    // MARK: - Journey 1: 文章庫與多元匯入旅程

    func testJourney1MultiFormatImportOpenSwitchAndDeleteCleansLinkedDataAndImageCache() async throws {
        let workspace = try TempWorkspace(prefix: "e2e-j1-library")
        defer { workspace.cleanup() }

        let webPageURL = "https://reading.example.com/calm-systems"
        let webImgURL = "https://reading.example.com/assets/diagram.png"
        let xTweetURL = "https://x.com/karpathy/status/1901234567890"
        let xAPIURL = "https://api.fxtwitter.com/karpathy/status/1901234567890"
        let xPhotoURL = "https://pbs.twimg.com/media/e2e_photo.png"

        let webHTML = """
        <html>
        <head><title>Calm Reading Architecture</title></head>
        <body>
          <article>
            <h1>Calm Reading Architecture</h1>
            <p>Resilient systems reduce cognitive friction during long reading sessions. Local storage keeps annotations fast.</p>
            <img src="/assets/diagram.png" alt="Architecture Overview">
          </article>
        </body>
        </html>
        """

        let xTweetJSON = """
        {
          "code": 200,
          "message": "OK",
          "tweet": {
            "url": "\(xTweetURL)",
            "id": "1901234567890",
            "text": "Deep focus compounds over months. Offline tools stay reliable.",
            "author": {
              "name": "Andrej Karpathy",
              "screen_name": "karpathy"
            },
            "media": {
              "photos": [
                {
                  "type": "photo",
                  "url": "\(xPhotoURL)",
                  "altText": "Focus loop"
                }
              ],
              "all": [
                {
                  "type": "photo",
                  "url": "\(xPhotoURL)",
                  "altText": "Focus loop"
                }
              ]
            },
            "quote": {
              "text": "Small daily reading habits build lasting clarity.",
              "author": {
                "name": "Paul Graham",
                "screen_name": "paulg"
              }
            }
          }
        }
        """

        let fakeNetwork = FakeNetwork { req in
            switch req.url?.absoluteString {
            case webPageURL:
                return .http(status: 200, headers: ["Content-Type": "text/html; charset=utf-8"], body: Data(webHTML.utf8))
            case webImgURL:
                return .http(status: 200, headers: ["Content-Type": "image/png"], body: Self.samplePNG)
            case xAPIURL:
                return .http(status: 200, headers: ["Content-Type": "application/json"], body: Data(xTweetJSON.utf8))
            case xPhotoURL:
                return .http(status: 200, headers: ["Content-Type": "image/png"], body: Self.samplePNG)
            default:
                return .http(status: 404, body: Data())
            }
        }
        defer { fakeNetwork.invalidate() }

        let imageCache = ArticleImageCache(rootDirectory: workspace.imageCacheDir)
        let userDB = try UserDatabase(path: workspace.dbPath)
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: try Self.makeMiniRefDict(),
            webFetcher: URLSessionWebFetcher(session: fakeNetwork.session),
            imageCache: imageCache
        )
        let appState = AppState(service: service)
        XCTAssertTrue(appState.articles.isEmpty)

        // 1. 純文字匯入
        let plainArticle = try service.importArticle(
            title: "Plain Note",
            rawBody: "Simple prose encourages steady focus. Every sentence deserves patience."
        )
        appState.reloadAll()
        XCTAssertEqual(appState.articles.count, 1)

        // 2. Markdown 匯入（含標題、引言、列表與程式碼區塊）
        let markdownBody = """
        # Structured Markdown

        Focused reading clarifies complex ideas.

        > Calm tools protect attention.

        - First principle is offline durability.
        - Second principle is fast lookup.

        ```swift
        let calm = true
        ```
        """
        let markdownArticle = try service.importArticle(title: "Markdown Essay", rawBody: markdownBody)
        appState.reloadAll()
        XCTAssertEqual(appState.articles.count, 2)
        XCTAssertTrue(markdownArticle.blocks.contains(where: {
            if case .heading = $0 { return true }; return false
        }))
        XCTAssertTrue(markdownArticle.blocks.contains(where: {
            if case .codeBlock = $0 { return true }; return false
        }))

        // 3. 網頁匯入（含本機圖片快取）
        let webPreview = await appState.fetchWebPreview(urlString: webPageURL)
        XCTAssertEqual(webPreview?.title, "Calm Reading Architecture")
        XCTAssertEqual(webPreview?.imageCount, 1)
        XCTAssertEqual(appState.articles.count, 2, "預覽階段不可提前寫入文章庫")

        let confirmedWeb = await appState.confirmWebImport(titleOverride: "Calm Web Essay")
        let webArticle = try XCTUnwrap(confirmedWeb)
        XCTAssertEqual(webArticle.sourceURL, webPageURL)
        XCTAssertEqual(appState.articles.count, 3)
        XCTAssertEqual(appState.destination, .reader(articleId: webArticle.id))

        let webCachedImageName = webArticle.blocks.compactMap { block -> String? in
            if case .image(_, let fileName, _) = block { return fileName }
            return nil
        }.first
        let webImageFile = try XCTUnwrap(webCachedImageName.flatMap { service.cachedImageURL(articleId: webArticle.id, fileName: $0) })
        XCTAssertTrue(FileManager.default.fileExists(atPath: webImageFile.path), "網頁圖片應已快取至本機")

        // 4. X 貼文匯入（透過 FxTwitter API 並快取附圖＋保留轉推引文）
        let xPreview = await appState.fetchWebPreview(urlString: xTweetURL)
        XCTAssertNotNil(xPreview)
        XCTAssertEqual(xPreview?.imageCount, 1)
        let confirmedX = await appState.confirmWebImport()
        let xArticle = try XCTUnwrap(confirmedX)
        XCTAssertEqual(xArticle.sourceURL, xTweetURL)
        XCTAssertEqual(appState.articles.count, 4)
        XCTAssertEqual(appState.destination, .reader(articleId: xArticle.id))
        XCTAssertTrue(xArticle.rawBody.contains("Deep focus compounds"))

        let xImageName = xArticle.blocks.compactMap { block -> String? in
            if case .image(_, let fileName, _) = block { return fileName }
            return nil
        }.first
        let xImageFile = try XCTUnwrap(xImageName.flatMap { service.cachedImageURL(articleId: xArticle.id, fileName: $0) })
        XCTAssertTrue(FileManager.default.fileExists(atPath: xImageFile.path), "X 貼文附圖應已快取至本機")

        // 5. 開啟閱讀與切換文章並推進聚焦進度
        appState.openArticle(id: plainArticle.id, focusIndex: 1)
        XCTAssertEqual(appState.destination, .reader(articleId: plainArticle.id))
        XCTAssertEqual(appState.pendingReaderFocusIndex, 1)
        let updatedPlain = try service.updateFocus(articleId: plainArticle.id, focusIndex: 1)
        XCTAssertGreaterThan(updatedPlain.progressPercent, 0)

        appState.openArticle(id: markdownArticle.id, focusIndex: 2)
        XCTAssertEqual(appState.destination, .reader(articleId: markdownArticle.id))
        Self.renderView(FocusedReaderView(appState: appState, articleId: markdownArticle.id))

        appState.openArticle(id: webArticle.id, focusIndex: 1)
        Self.renderView(FocusedReaderView(appState: appState, articleId: webArticle.id))

        // 6. 在網頁文章上建立全部 5 種連動快取＋收錄 1 個主動單字，再刪除文章確認連動清理與單字保留
        _ = try service.saveTranslation(articleId: webArticle.id, focusIndex: 1, translatedZh: "有韌性的系統能降低認知阻力。")
        _ = try userDB.upsertContextualWordSense(ContextualWordSense(
            articleId: webArticle.id,
            focusIndex: 1,
            lemma: "resilient",
            pos: "形",
            senseZh: "具韌性的",
            provider: "google",
            modelId: "gemini-2.5-flash"
        ))
        _ = try userDB.upsertProperNounDetectionCache(ArticleProperNounDetectionCache(
            articleId: webArticle.id,
            decisionModel: "gemini-decision-1",
            detected: [DetectedProperNoun(term: "SQLite", lemma: "sqlite", unitIndices: [1])]
        ))
        _ = try userDB.upsertPhraseScanChunk(ArticlePhraseScanChunk(
            articleId: webArticle.id,
            chunkStartIndex: 0,
            chunkEndIndex: 2,
            phrases: [DetectedPhrase(focusIndex: 1, lemma: "cognitive friction", wordPositions: [3, 4], provider: "google", modelId: "gemini-2.5-flash")],
            provider: "google",
            modelId: "gemini-2.5-flash"
        ))
        _ = try userDB.upsertCoreferenceResolution(CoreferenceResolution(
            articleId: webArticle.id,
            focusIndex: 1,
            tokenIndex: 0,
            pronounWord: "it",
            kind: .span,
            targetFocusIndex: 1,
            targetWordPositions: [0, 1],
            targetText: "Resilient systems",
            summaryZh: "指前文所述具韌性的系統。",
            provider: "google",
            modelId: "gemini-2.5-flash"
        ))
        _ = try service.collectActiveWord(
            lemma: "resilient",
            displayForm: "Resilient",
            origin: .article(articleId: webArticle.id, focusIndex: 1)
        )
        appState.reloadAll()

        // 刪除網頁文章與 X 貼文
        try service.deleteArticle(id: webArticle.id)
        try service.deleteArticle(id: xArticle.id)
        appState.reloadAll()

        XCTAssertEqual(appState.articles.count, 2)
        XCTAssertNil(try service.getArticle(id: webArticle.id))
        XCTAssertNil(try service.getArticle(id: xArticle.id))

        // 驗證 5 種連動快取全數清理
        XCTAssertTrue(try service.cachedTranslations(articleId: webArticle.id).isEmpty)
        XCTAssertNil(try userDB.fetchContextualWordSense(articleId: webArticle.id, focusIndex: 1, lemma: "resilient"))
        XCTAssertNil(try userDB.fetchProperNounDetectionCache(articleId: webArticle.id))
        XCTAssertTrue(try service.cachedPhrases(articleId: webArticle.id, focusIndex: 1).isEmpty)
        XCTAssertNil(try service.cachedCoreferenceResolution(articleId: webArticle.id, focusIndex: 1, wordIndex: 0))

        // 驗證圖片快取目錄同步清除
        XCTAssertFalse(FileManager.default.fileExists(atPath: webImageFile.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: imageCache.articleDirectory(for: webArticle.id).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: xImageFile.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: imageCache.articleDirectory(for: xArticle.id).path))

        // 驗證已收錄的主動單字不受刪文影響
        let keptVocab = try service.vocabEntry(lemma: "resilient")
        XCTAssertNotNil(keptVocab)
        XCTAssertEqual(keptVocab?.entryKind, .active)
    }

    // MARK: - Journey 2: 聚焦句閱讀與 3-2 片語／指代完整旅程與視覺圖層渲染

    func testJourney2FocusReadingPhrasesCapsuleSwitchCoreferenceAndOverlayLayersRender() async throws {
        let workspace = try TempWorkspace(prefix: "e2e-j2-reader-p32")
        defer { workspace.cleanup() }

        let fakeNetwork = FakeNetwork { req in
            let body = Self.readRequestBody(req)
            if body.contains("Target Pronoun:") {
                let isFarThis = body.contains("Target Pronoun: this")
                let payload: String
                if isFarThis {
                    payload = #"{"kind":"span","target_focus_index":1,"target_word_positions":[3,4,5],"target_text":"a subtle race","summary_zh":"指前文第一句提到的微妙競態條件。"}"#
                } else {
                    payload = #"{"kind":"span","target_focus_index":1,"target_word_positions":[3,4,5],"target_text":"a subtle race","summary_zh":"指同句稍早提到的微妙競態條件。"}"#
                }
                return .http(status: 200, headers: ["Content-Type": "application/json"], body: Self.geminiSuccessBody(payload))
            }
            // Phrase scan chunk response
            let phrasePayload = """
            {"phrases":[
              {"focus_index":2,"lemma":"take ... for granted","display_form":"take ... for granted","is_discontinuous":true,"word_positions":[2,6,7]},
              {"focus_index":3,"lemma":"come up","display_form":"come up","is_discontinuous":false,"word_positions":[1,2]},
              {"focus_index":3,"lemma":"come up with","display_form":"come up with","is_discontinuous":false,"word_positions":[1,2,3]}
            ]}
            """
            return .http(status: 200, headers: ["Content-Type": "application/json"], body: Self.geminiSuccessBody(phrasePayload))
        }
        defer { fakeNetwork.invalidate() }

        let userDB = try UserDatabase(path: workspace.dbPath)
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-e2e-test"])
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: try Self.makeMiniRefDict(),
            aiTransport: URLSessionAITransport(session: fakeNetwork.session),
            apiKeyStore: keyStore
        )
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash", inputTokenLimit: 128_000))

        let article = try service.importArticle(
            title: "Resilient Concurrency",
            rawBody: """
            The verifier caught a subtle race, and it stopped deployment immediately.
            Junior engineers take his generous mentorship for granted.
            Elena came up with a resilient checklist for reviews.
            Logs remained clean throughout the nightly rollout.
            Metrics stayed flat across every regional cluster.
            Ultimately this saved the entire release window.
            """
        )
        appState.reloadAll()
        appState.openArticle(id: article.id, focusIndex: 1)

        // 1. 切換聚焦句並觸發 3-2 惰性片語掃描
        _ = try service.updateFocus(articleId: article.id, focusIndex: 2)
        let scanned = await appState.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 2)
        XCTAssertEqual(scanned.count, 3)

        // 2. 點擊一般單字查詞
        let u3Tokens = service.tokenize(unit: article.focusUnits[3])
        let resilientTok = try XCTUnwrap(u3Tokens.first(where: { $0.normalizedWord == "resilient" }))
        let wordSel = appState.selectReaderToken(articleId: article.id, focusIndex: 3, tokens: u3Tokens, tokenId: resilientTok.id)
        XCTAssertEqual(wordSel?.mode, .word)
        let wordLookup = try service.lookupWord(surfaceForm: resilientTok.text)
        XCTAssertEqual(wordLookup.dictionaryEntry?.zhBrief, "有韌性的；能迅速恢復的")

        // 3. 點擊連續片語（最長片語優先）並用頂部膠囊切回查單字再切回片語（不觸發多餘網路請求）
        let upTok = try XCTUnwrap(u3Tokens.first(where: { $0.normalizedWord == "up" }))
        let contPhraseSel = appState.selectReaderToken(articleId: article.id, focusIndex: 3, tokens: u3Tokens, tokenId: upTok.id)
        XCTAssertEqual(contPhraseSel?.mode, .phrase)
        XCTAssertEqual(contPhraseSel?.matchedPhrase?.lemma, "come up with")
        XCTAssertFalse(contPhraseSel?.matchedPhrase?.isDiscontinuous ?? true)

        let reqsBeforeCapsuleSwitch = fakeNetwork.requests.count
        appState.switchReaderSelectionMode(to: .word)
        XCTAssertEqual(appState.readerSelection?.mode, .word)
        XCTAssertEqual(appState.readerSelection?.selectedTokenIds, [upTok.id])
        XCTAssertEqual(fakeNetwork.requests.count, reqsBeforeCapsuleSwitch)
        appState.switchReaderSelectionMode(to: .phrase)
        XCTAssertEqual(appState.readerSelection?.mode, .phrase)
        XCTAssertEqual(appState.readerSelection?.selectedTokenIds.count, 3)

        // 4. 點擊不連續片語並驗證中間夾字 bridge tokens 與頂部膠囊切換
        let u2Tokens = service.tokenize(unit: article.focusUnits[2])
        let grantedTok = try XCTUnwrap(u2Tokens.first(where: { $0.normalizedWord == "granted" }))
        let discPhraseSel = appState.selectReaderToken(articleId: article.id, focusIndex: 2, tokens: u2Tokens, tokenId: grantedTok.id)
        XCTAssertEqual(discPhraseSel?.mode, .phrase)
        XCTAssertEqual(discPhraseSel?.matchedPhrase?.lemma, "take ... for granted")
        XCTAssertTrue(discPhraseSel?.matchedPhrase?.isDiscontinuous == true)
        XCTAssertEqual(discPhraseSel?.activeBridgeTokenIds.count, 3, "his / generous / mentorship 應標記為中間夾字")

        appState.switchReaderSelectionMode(to: .word)
        XCTAssertEqual(appState.readerSelection?.mode, .word)
        XCTAssertTrue(appState.readerSelection?.activeBridgeTokenIds.isEmpty == true)
        appState.switchReaderSelectionMode(to: .phrase)
        XCTAssertEqual(appState.readerSelection?.activeBridgeTokenIds.count, 3)

        // 5. 點擊同句代名詞 "it" 與遠距跨句代名詞 "this" 觸發指代釐清與 SQLite 快取命中
        let u1Tokens = service.tokenize(unit: article.focusUnits[1])
        let itTok = try XCTUnwrap(u1Tokens.first(where: { $0.normalizedWord == "it" }))
        let sameSentenceCorefSel = appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: u1Tokens, tokenId: itTok.id)
        XCTAssertEqual(sameSentenceCorefSel?.mode, .coreference)
        let resolvedIt = await appState.resolveActiveCoreference(
            articleId: article.id,
            focusIndex: 1,
            wordIndex: try XCTUnwrap(sameSentenceCorefSel?.tappedWordIndex)
        )
        XCTAssertEqual(resolvedIt?.targetText, "a subtle race")
        XCTAssertEqual(appState.readerSelection?.coreferenceResolution?.targetFocusIndex, 1)

        let reqsAfterFirstCoref = fakeNetwork.requests.count
        let cachedIt = await appState.resolveActiveCoreference(
            articleId: article.id,
            focusIndex: 1,
            wordIndex: try XCTUnwrap(sameSentenceCorefSel?.tappedWordIndex)
        )
        XCTAssertEqual(cachedIt?.targetText, "a subtle race")
        XCTAssertEqual(fakeNetwork.requests.count, reqsAfterFirstCoref, "第二次查同一代名詞應命中 SQLite 快取")

        let u6Tokens = service.tokenize(unit: article.focusUnits[6])
        let thisTok = try XCTUnwrap(u6Tokens.first(where: { $0.normalizedWord == "this" }))
        let farCorefSel = appState.selectReaderToken(articleId: article.id, focusIndex: 6, tokens: u6Tokens, tokenId: thisTok.id)
        XCTAssertEqual(farCorefSel?.mode, .coreference)
        let resolvedThis = await appState.resolveActiveCoreference(
            articleId: article.id,
            focusIndex: 6,
            wordIndex: try XCTUnwrap(farCorefSel?.tappedWordIndex)
        )
        XCTAssertEqual(resolvedThis?.targetFocusIndex, 1)

        // 6. 驗證閱讀區 3-2 視覺圖層（合併底色膠囊、琥珀不連續連線、青色指代折線／虛線／雙向邊緣箭頭按鈕）在三主題下皆可正常渲染不閃退
        let sampleTokenRects: [Int: CGRect] = [
            1: CGRect(x: 40, y: 20, width: 44, height: 24),
            2: CGRect(x: 92, y: 20, width: 58, height: 24),
            3: CGRect(x: 158, y: 20, width: 38, height: 24),
            4: CGRect(x: 204, y: 20, width: 66, height: 24),
            5: CGRect(x: 40, y: 58, width: 52, height: 24),
            6: CGRect(x: 100, y: 58, width: 32, height: 24)
        ]
        let mergedSpec = SentenceSpanHighlightSpec(
            phraseSegmentGroups: [[1], [3, 4]],
            bridgeTokenIds: [2],
            manualSpanTokenIds: [5, 6],
            properSelectedTokenIds: [],
            corefPronounTokenId: 6,
            corefAntecedentTokenIds: [1, 2],
            isCorefClause: false,
            isCorefFlashing: true
        )

        let phraseSameLine = DiscontinuousPhraseConnectorPlanner.plan(
            leftRect: CGRect(x: 180, y: 120, width: 42, height: 24),
            rightRect: CGRect(x: 340, y: 120, width: 92, height: 24)
        )
        let phraseWrapped = DiscontinuousPhraseConnectorPlanner.plan(
            leftRect: CGRect(x: 520, y: 120, width: 42, height: 24),
            rightRect: CGRect(x: 180, y: 160, width: 92, height: 24)
        )
        let corefBothVisible = CoreferenceOverlayPlanner.plan(
            pronounRect: CGRect(x: 420, y: 220, width: 26, height: 24),
            targetFirstLineRect: CGRect(x: 220, y: 220, width: 130, height: 24),
            targetBoundingRect: CGRect(x: 220, y: 220, width: 130, height: 24),
            isSingleLineTarget: true,
            sameUnit: true,
            stageHeight: 620,
            leftGutterX: 160,
            pronounWord: "it",
            targetText: "a subtle race"
        )
        let corefBothOffscreen = CoreferenceOverlayPlanner.plan(
            pronounRect: CGRect(x: 240, y: 840, width: 34, height: 24),
            targetFirstLineRect: CGRect(x: 240, y: -220, width: 140, height: 24),
            targetBoundingRect: CGRect(x: 240, y: -220, width: 140, height: 24),
            isSingleLineTarget: true,
            sameUnit: false,
            stageHeight: 620,
            leftGutterX: 160,
            pronounWord: "this",
            targetText: "a subtle race"
        )
        let corefPronounOnlyNarrow = CoreferenceOverlayPlanner.plan(
            pronounRect: CGRect(x: 110, y: 360, width: 34, height: 24),
            targetFirstLineRect: CGRect(x: 110, y: -180, width: 140, height: 24),
            targetBoundingRect: CGRect(x: 110, y: -180, width: 140, height: 24),
            isSingleLineTarget: true,
            sameUnit: false,
            stageHeight: 620,
            leftGutterX: 56,
            pronounWord: "this",
            targetText: "a subtle race"
        )
        let topEdgeModel = try XCTUnwrap(corefBothOffscreen.topEdgeButton)
        let bottomEdgeModel = try XCTUnwrap(corefBothOffscreen.bottomEdgeButton)
        let narrowTopEdgeModel = try XCTUnwrap(corefPronounOnlyNarrow.topEdgeButton)

        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }
            let palette = appState.palette

            Self.renderView(
                ZStack {
                    MergedSpanPillsBackground(tokenRects: sampleTokenRects, spec: mergedSpec, palette: palette)
                    ReaderConnectorOverlayCanvas(phrasePlan: phraseSameLine, corefPlan: corefBothVisible, palette: palette)
                    ReaderConnectorOverlayCanvas(phrasePlan: phraseWrapped, corefPlan: corefBothOffscreen, palette: palette)
                    VStack(spacing: 12) {
                        ReaderCorefEdgeArrowButton(model: topEdgeModel, palette: palette, onTap: {})
                        ReaderCorefEdgeArrowButton(model: bottomEdgeModel, palette: palette, onTap: {})
                        ReaderCorefEdgeArrowButton(model: narrowTopEdgeModel, palette: palette, onTap: {})
                    }
                }
                .frame(width: 720, height: 620)
                .preferredColorScheme(palette.colorScheme),
                size: NSSize(width: 720, height: 620)
            )
        }

        // 完整 FocusedReaderView 帶入已選中的指代狀態渲染驗證
        Self.renderView(FocusedReaderView(appState: appState, articleId: article.id))
    }

    // MARK: - Journey 3: 3-2 不連續片語跨頁學習閉環

    func testJourney3DiscontinuousPhraseCrossPageLoopReaderToVocabFilterToQuizReview() async throws {
        let workspace = try TempWorkspace(prefix: "e2e-j3-phrase-loop")
        defer { workspace.cleanup() }

        let baseNow = Date(timeIntervalSince1970: 1_765_000_000)
        let userDB = try UserDatabase(path: workspace.dbPath)
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: try Self.makeMiniRefDict()
        )
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash"), queue: .text)

        // 1. 閱讀階段：匯入含不連續片語的文章，並建立片語快取
        let article = try service.importArticle(
            title: "Engineering Mentorship",
            rawBody: "Engineers never take his quiet mentorship for granted in production. Resilient teams review habits weekly.",
            now: baseNow
        )
        _ = try userDB.upsertPhraseScanChunk(ArticlePhraseScanChunk(
            articleId: article.id,
            chunkStartIndex: 0,
            chunkEndIndex: 2,
            phrases: [
                DetectedPhrase(
                    focusIndex: 1,
                    lemma: "take ... for granted",
                    displayForm: "take ... for granted",
                    isDiscontinuous: true,
                    wordPositions: [2, 6, 7],
                    provider: "google",
                    modelId: "gemini-2.5-flash"
                )
            ],
            provider: "google",
            modelId: "gemini-2.5-flash"
        ))
        appState.reloadAll(now: baseNow)
        appState.openArticle(id: article.id, focusIndex: 1)

        // 點擊不連續片語中的 "granted" → 觸發片語選取並查詞
        let u1Tokens = service.tokenize(unit: article.focusUnits[1])
        let grantedTok = try XCTUnwrap(u1Tokens.first(where: { $0.normalizedWord == "granted" }))
        let sel = try XCTUnwrap(appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: u1Tokens, tokenId: grantedTok.id))
        XCTAssertEqual(sel.mode, .phrase)
        XCTAssertEqual(sel.activeSpan.matchedLemma, "take ... for granted")
        XCTAssertEqual(sel.activeBridgeTokenIds.count, 3)

        let phraseLookup = try service.lookupWord(surfaceForm: sel.activeSpan.surfaceText, preferProperNoun: false)
        XCTAssertEqual(phraseLookup.lemma, "take ... for granted")
        XCTAssertEqual(phraseLookup.dictionaryEntry?.zhBrief, "視為理所當然")

        // 收錄不連續片語為主動單字（不會），並順手收錄一筆一般單字（設為已掌握）做對照
        let collectedPhraseLookup = try XCTUnwrap(appState.applyLookupFamiliarityShortcut(
            .unknown,
            for: phraseLookup,
            articleId: article.id,
            focusIndex: 1,
            now: baseNow
        ))
        let phraseEntry = try XCTUnwrap(collectedPhraseLookup.generalEntry)
        XCTAssertEqual(phraseEntry.lemma, "take ... for granted")
        XCTAssertEqual(phraseEntry.entryKind, .active)
        XCTAssertEqual(phraseEntry.entryForm, .phrase)
        XCTAssertEqual(phraseEntry.familiarity, .unknown)

        _ = try service.collectActiveWord(lemma: "resilient", displayForm: "Resilient", origin: .article(articleId: article.id, focusIndex: 2), now: baseNow)
        _ = try service.setFamiliarity(lemma: "resilient", familiarity: .mastered, now: baseNow)
        appState.reloadAll(now: baseNow)

        // 2. 切換至單字庫：透過篩選抽屜切換「全部 / 單字 / 片語」型態精準找到該不連續片語
        appState.openVocabLibrary()
        XCTAssertEqual(appState.destination, .vocab)

        let allSnapshot = try service.queryVocab(filter: .all, criteria: VocabListCriteria(formFilter: .all), now: baseNow)
        XCTAssertEqual(Set(allSnapshot.items.map(\.lemma)), Set(["take ... for granted", "resilient"]))

        let wordOnlySnapshot = try service.queryVocab(filter: .all, criteria: VocabListCriteria(formFilter: .word), now: baseNow)
        XCTAssertEqual(wordOnlySnapshot.items.map(\.lemma), ["resilient"])

        let phraseOnlySnapshot = try service.queryVocab(filter: .all, criteria: VocabListCriteria(formFilter: .phrase), now: baseNow)
        XCTAssertEqual(phraseOnlySnapshot.items.map(\.lemma), ["take ... for granted"])
        XCTAssertEqual(phraseOnlySnapshot.items.first?.entryForm, .phrase)
        XCTAssertEqual(phraseOnlySnapshot.items.first?.familiarity, .unknown)
        XCTAssertEqual(phraseOnlySnapshot.items.first?.originKind, .article)

        // 確認單字庫畫面可正常渲染此不連續片語
        Self.renderView(VocabLibraryView(appState: appState))

        // 3. 進入字卡測驗完成一輪複習（含雙段高亮與中文挖空），驗證熟悉度與 FSRS 排程同步更新
        appState.destination = .quiz
        appState.refreshQuizSummary(now: baseNow)
        XCTAssertEqual(appState.dueActiveQuizCount, 1, "resilient 已掌握排在未來，只有不連續片語今日到期")

        appState.startQuiz(now: baseNow)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertEqual(appState.quizRoundCards.count, 1)

        let card = try XCTUnwrap(appState.currentQuizCard)
        XCTAssertEqual(card.lemma, "take ... for granted")
        let hint = try XCTUnwrap(card.hintSentence)
        XCTAssertTrue(hint.isFromArticle)
        XCTAssertTrue(hint.sentence.contains("take his quiet mentorship for granted"))

        // 驗證不連續片語在英文例句為「雙段同步高亮且英文不挖空」
        let enRanges = ExampleHighlightHelper.matchEnglishTargetRanges(
            in: hint.sentence,
            lemma: card.lemma,
            surfaceForms: hint.matchedSurfaceForms + [card.displayWord],
            inflections: card.dictionaryEntry?.inflections.map(\.form) ?? [],
            resolveLemma: { service.resolveLemma(for: $0).lemma }
        )
        XCTAssertEqual(enRanges.count, 2, "不連續片語應在英文例句中產生兩段獨立高亮區間")
        let highlightedFragments = enRanges.map { String(hint.sentence[$0]).lowercased() }
        XCTAssertEqual(highlightedFragments, ["take", "for granted"])

        let enSegments = ExampleHighlightHelper.englishSegments(in: hint.sentence, ranges: enRanges)
        XCTAssertEqual(enSegments.map(\.text).joined(), hint.sentence, "ADR-0008：字卡測驗英文例句不可挖空")
        XCTAssertFalse(enSegments.contains(where: { $0.kind == .clozeBlank }))

        // 展開例句提示並透過離線假翻譯器取得中文挖空翻譯（`___`）
        appState.toggleQuizHint()
        XCTAssertTrue(appState.quizShowHint)
        let stubTranslator = StubSentenceTranslator(map: [
            hint.sentence: "工程師在生產環境絕不把他的低調指導視為理所當然。"
        ])
        await appState.resolveQuizHintTranslation(using: stubTranslator)
        XCTAssertEqual(appState.quizHintFullTranslation, "工程師在生產環境絕不把他的低調指導視為理所當然。")

        let zhClozeSegments = ExampleHighlightHelper.chineseSegments(
            in: try XCTUnwrap(appState.quizHintFullTranslation),
            definitions: card.definitions,
            zhBrief: card.dictionaryEntry?.zhBrief ?? "",
            mode: .clozeBlank
        )
        let hasBlank = zhClozeSegments.contains(where: { $0.kind == .clozeBlank && $0.text == "___" })
        XCTAssertTrue(hasBlank, "翻面前中文翻譯應挖空為 ___")

        // 渲染翻面前（含雙段高亮例句與中文挖空）與翻面後字卡
        Self.renderView(QuizView(appState: appState, referenceDate: baseNow))
        appState.revealQuizAnswer()
        XCTAssertTrue(appState.quizFlipped)
        Self.renderView(QuizView(appState: appState, referenceDate: baseNow))

        // 評分「記得 (.good)」完成此輪複習
        let feedback = try XCTUnwrap(appState.rateCurrentQuizCard(.good, now: baseNow))
        XCTAssertEqual(feedback.lemma, "take ... for granted")
        XCTAssertEqual(feedback.updatedEntry?.familiarity, .learning)
        XCTAssertEqual(appState.quizStage, .checkpoint)
        XCTAssertEqual(appState.dueActiveQuizCount, 0)

        // 驗證熟悉度與 FSRS 排程同步寫入真實 SQLite，重開 AppState 後狀態完全一致
        let persisted = try XCTUnwrap(try service.vocabEntry(lemma: "take ... for granted"))
        XCTAssertEqual(persisted.familiarity, .learning)
        XCTAssertEqual(persisted.fsrsReps, 1)
        XCTAssertGreaterThan(persisted.fsrsStability, 0)
        let nextDue = try XCTUnwrap(persisted.fsrsDueAt)
        XCTAssertGreaterThan(nextDue, baseNow)

        let reopenedService = try ReadingService(userDBPath: workspace.dbPath, referenceDBPath: nil)
        let reopenedAppState = AppState(service: reopenedService)
        reopenedAppState.refreshQuizSummary(now: baseNow)
        XCTAssertEqual(reopenedAppState.dueActiveQuizCount, 0)
        let reopenedPhrases = try reopenedService.queryVocab(filter: .learning, criteria: VocabListCriteria(formFilter: .phrase), now: baseNow)
        XCTAssertEqual(reopenedPhrases.items.map(\.lemma), ["take ... for granted"])
        XCTAssertEqual(reopenedPhrases.items.first?.familiarity, .learning)
    }
}
