import Foundation
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// #90 通用開發沙盒單元測試：驗證隔離路徑、3-2 與 3-3 雙測試文章、初始 `"3-2"` 快取預載、
/// 僅專有名詞自動升級至 `"3-3"`，以及重複啟動沙盒的冪等性（不重複塞文章也不重置使用者資料）。
@MainActor
final class DevSandboxTests: XCTestCase {
    private func makeSandboxEnvironment() throws -> (
        service: ReadingService,
        userDB: UserDatabase,
        transport: DevSandboxScriptedTransport,
        seeded: DevSandbox.SeededArticles
    ) {
        let userDB = try UserDatabase(path: ":memory:")
        let refDict = try makeSandboxReferenceDictionary()
        let transport = DevSandboxScriptedTransport(latencyNanoseconds: 0)
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: refDict,
            aiTransport: transport,
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "SANDBOX-FAKE-KEY"])
        )
        let seeded = try DevSandbox.seed(service: service, userDB: userDB)
        return (service, userDB, transport, seeded)
    }

    private func makeSandboxReferenceDictionary() throws -> ReferenceDictionary {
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
        let words = [
            "docker", "rust", "react", "transformer", "backend", "engineer", "behind", "storing",
            "state", "training", "model", "architecture", "smoothly", "electrical", "inside",
            "substation", "ordinary", "lowercase", "term", "like", "stay", "normal", "word",
            "unless", "mark", "manually", "product", "benchmark", "assistant", "across", "region",
            "classify", "technical", "noisy", "trailing", "pair", "truncate", "cleanly",
            "punctuation", "batch", "evaluator", "compare", "verify", "full", "version",
            "highlight", "click", "selection"
        ]
        for w in words {
            let defs = #"[{"pos":"名","zh":"詞義","en":"\#(w)"}]"#
            try db.execute(
                "INSERT INTO entries VALUES (?, '', '名', '詞義', ?, '[]', '[]', 5.0);",
                bindings: [.text(w), .text(defs)]
            )
        }
        let inflections: [(String, String, String)] = [
            ("engineers", "engineer", "複數"),
            ("models", "model", "複數"),
            ("architectures", "architecture", "複數"),
            ("terms", "term", "複數"),
            ("words", "word", "複數"),
            ("marked", "mark", "過去分詞"),
            ("assistants", "assistant", "複數"),
            ("regions", "region", "複數"),
            ("classifies", "classify", "第三人稱"),
            ("pairs", "pair", "複數"),
            ("truncates", "truncate", "第三人稱"),
            ("batches", "batch", "複數"),
            ("evaluators", "evaluator", "複數"),
            ("versioned", "version", "過去分詞"),
            ("highlighting", "highlight", "現在分詞")
        ]
        for (form, lemma, label) in inflections {
            try db.execute(
                "INSERT INTO inflections VALUES (?, ?, ?);",
                bindings: [.text(form), .text(lemma), .text(label)]
            )
        }
        return ReferenceDictionary(database: db)
    }

    func testSandboxIdentityAndIsolatedDirectoryDifferFromProductionApp() {
        XCTAssertEqual(DevSandbox.appDisplayName, "Glossa 開發沙盒")
        XCTAssertEqual(DevSandbox.windowTitle, "Glossa ・ 開發沙盒")
        XCTAssertEqual(DevSandbox.bundleIdentifier, "local.glossa.sandbox")
        XCTAssertEqual(DevSandbox.environmentKey, "READING_APP_SANDBOX")
        XCTAssertEqual(DevSandbox.environmentValue, "1")

        let sandboxPath = DevSandbox.directory.path
        XCTAssertTrue(sandboxPath.contains("Glossa-Sandbox"))
        XCTAssertFalse(sandboxPath.contains("Application Support/Glossa"))
        XCTAssertFalse(sandboxPath.contains("phase3-2"), "不應殘留 3-2 專屬目錄名稱")
    }

    func testSeedPreloadsBothArticlesAndIsIdempotentWithoutResettingUserData() async throws {
        let (service, userDB, _, seeded) = try makeSandboxEnvironment()

        XCTAssertEqual(seeded.phase32Article.title, "3-2 片語連結及代詞連結測試")
        XCTAssertEqual(seeded.phase33Article.title, "3-3 專有名詞全小寫、版本號與快取升版測試")
        XCTAssertEqual(seeded.phase32Article.focusUnits.count, DevSandboxFixture.Phase32Article.units.count)
        XCTAssertEqual(seeded.phase33Article.focusUnits.count, DevSandboxFixture.Phase33Article.units.count)

        // 使用者在沙盒內收藏單字並將 3-3 文章專有名詞升版為 "3-3"
        _ = try service.collectActiveWord(lemma: "docker", displayForm: "docker")
        _ = try await service.detectArticleProperNounsIfNeeded(articleId: seeded.phase33Article.id)
        XCTAssertEqual(try userDB.fetchProperNounDetectionCache(articleId: seeded.phase33Article.id)?.cacheVersion, "3-3")

        // 重複啟動呼叫 seed 不應產生重複文章、不應覆寫使用者收藏、不應把已升版的 "3-3" 重置回 "3-2"
        let reseeded = try DevSandbox.seed(service: service, userDB: userDB)
        XCTAssertEqual(reseeded.phase32Article.id, seeded.phase32Article.id)
        XCTAssertEqual(reseeded.phase33Article.id, seeded.phase33Article.id)
        XCTAssertEqual(try service.listArticles().count, 2)
        XCTAssertNotNil(try service.vocabEntry(lemma: "docker", isProperNoun: false))
        XCTAssertEqual(try userDB.fetchProperNounDetectionCache(articleId: seeded.phase33Article.id)?.cacheVersion, "3-3")
    }

    func testPhase32ArticlePhrasesCoreferenceAndProperNounMatchFixtures() async throws {
        let (service, _, _, seeded) = try makeSandboxEnvironment()
        let article = seeded.phase32Article

        let first = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 3)
        XCTAssertFalse(first.fromCache)
        let lemmas = Set(first.phrases.map(\.lemma))
        for expected in DevSandboxFixture.Phase32Article.phrases.map(\.lemma) {
            XCTAssertTrue(lemmas.contains(expected), "缺少片語 \(expected)")
        }

        for fixture in DevSandboxFixture.Phase32Article.coreferences {
            let outcome = try await service.resolveCoreferenceWithAI(
                articleId: article.id,
                focusIndex: fixture.unitIndex,
                wordIndex: fixture.wordIndex
            )
            let resolution = try XCTUnwrap(outcome.resolution)
            XCTAssertEqual(resolution.targetFocusIndex, fixture.targetUnitIndex)
            XCTAssertEqual(resolution.targetWordPositions, fixture.targetWordPositions)
        }

        let proper = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertTrue(proper.detected.contains { $0.lemma == "machine learning" })
    }

    func testPhase33ArticlePreseeds32CachesUpgradesOnlyProperNounsAndVerifiesOOVAndVersions() async throws {
        let (service, userDB, transport, seeded) = try makeSandboxEnvironment()
        let article = seeded.phase33Article

        // 1. 初始專有名詞與代詞快取預埋為 "3-2"，片語快取預埋為現行版本 "7-4"
        XCTAssertEqual(try userDB.fetchProperNounDetectionCache(articleId: article.id)?.cacheVersion, "3-2")
        XCTAssertEqual(try userDB.fetchPhraseScanChunk(articleId: article.id, coveringFocusIndex: 1)?.cacheVersion, AICacheVersion.phraseTarget)
        let seededCoref = DevSandboxFixture.Phase33Article.legacySeededCoreference
        XCTAssertEqual(
            try userDB.fetchCoreferenceResolution(articleId: article.id, focusIndex: seededCoref.unitIndex, tokenIndex: seededCoref.wordIndex)?.cacheVersion,
            "3-2"
        )

        // 2. 打開文章：僅專有名詞觸發 AI 並升級至 "3-3"，片語（"7-4"）與代詞（"3-2"）直接命中快取不呼叫 AI
        let properOutcome = try await service.detectArticleProperNounsIfNeeded(articleId: article.id)
        XCTAssertFalse(properOutcome.fromCache)
        XCTAssertEqual(try userDB.fetchProperNounDetectionCache(articleId: article.id)?.cacheVersion, "3-3")

        let detectedLemmas = Set(properOutcome.detected.map(\.lemma))
        for expected in ["kubernetes", "nginx", "sqlite", "pytorch", "transformer", "gpt-4o", "web3", "gemini decision 1", "llama 3", "claude 3.5"] {
            XCTAssertTrue(detectedLemmas.contains(expected), "3-3 測試文章應偵測到專有名詞 \(expected)")
        }

        let phraseOutcome = try await service.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertTrue(phraseOutcome.fromCache)

        let corefOutcome = try await service.resolveCoreferenceWithAI(
            articleId: article.id,
            focusIndex: seededCoref.unitIndex,
            wordIndex: seededCoref.wordIndex
        )
        XCTAssertTrue(corefOutcome.fromCache)
        XCTAssertEqual(corefOutcome.resolution?.targetText, "Gemini Decision 1")

        // 只發過專有名詞偵測請求，沒有發過 phrase-scan 或 coref 請求
        XCTAssertTrue(transport.requestLog.allSatisfy { $0 == "proper-noun-detect" })

        // 3. 驗證 3-3 文章內的 OOV 反白、撞詞大小寫對照與尾端版本號整組點擊
        var tokenGroups: [Int: [TextToken]] = [:]
        for unit in article.focusUnits {
            tokenGroups[unit.index] = service.tokenize(unit: unit)
        }
        let highlights = try service.highlightStylesByUnit(articleId: article.id, forTokenGroups: tokenGroups)

        // Unit 1: 全小寫 OOV
        for term in ["kubernetes", "nginx", "sqlite", "pytorch"] {
            let tok = try XCTUnwrap(tokenGroups[1]?.first { $0.text == term })
            XCTAssertEqual(highlights[1]?[tok.id], .properNoun)
        }
        // Unit 2: Transformer vs transformer
        let upperTransformer = try XCTUnwrap(tokenGroups[2]?.first { $0.text == "Transformer" })
        let lowerTransformer = try XCTUnwrap(tokenGroups[2]?.first { $0.text == "transformer" })
        XCTAssertEqual(highlights[2]?[upperTransformer.id], .properNoun)
        XCTAssertNil(highlights[2]?[lowerTransformer.id])

        // Unit 5: 點擊尾端數字 1 可整組選取 Gemini Decision 1
        let oneTok = try XCTUnwrap(tokenGroups[5]?.first { $0.text == "1" })
        XCTAssertEqual(highlights[5]?[oneTok.id], .properNoun)
        let tap = try service.resolveReadingTap(articleId: article.id, focusIndex: 5, tokens: tokenGroups[5]!, tappedTokenId: oneTok.id)
        XCTAssertEqual(tap.primaryMode, .properNoun)
        XCTAssertEqual(tap.selectedSpan.surfaceText, "Gemini Decision 1")
    }

    // MARK: - Phase 6-3.7 (#150): 開發沙盒詞素庫與詞素測驗預設情境

    private func locateSampleReferenceDBPath() throws -> String {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("data/sample_reference.sqlite")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate.path
            }
            dir.deleteLastPathComponent()
        }
        throw NSError(
            domain: "DevSandboxTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate data/sample_reference.sqlite"]
        )
    }

    func testPhase63MorphemeLibraryQuizAndOriginScenariosSeededIdempotently() throws {
        let userDB = try UserDatabase(path: ":memory:")
        let refDict = try ReferenceDictionary(path: try locateSampleReferenceDBPath())
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: refDict,
            aiTransport: DevSandboxScriptedTransport(latencyNanoseconds: 0),
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "SANDBOX-FAKE-KEY"])
        )

        _ = try DevSandbox.seed(service: service, userDB: userDB)
        let appState = AppState(service: service)

        // 1. Hub three pillars, independent FSRS states (mastered/learning/unknown), and Continue Learning shelf
        let hub = appState.morphemeHubSnapshot
        XCTAssertGreaterThan(hub.rootPillar.totalCount, 0)
        XCTAssertGreaterThan(hub.prefixPillar.totalCount, 0)
        XCTAssertGreaterThan(hub.suffixPillar.totalCount, 0)
        XCTAssertGreaterThan(hub.totalDueMorphemeCount, 0, "沙盒應預置今日到期詞素供立即驗收")
        XCTAssertFalse(hub.continueItems.isEmpty, "沙盒應預置「繼續學習」卡片")

        let states = try service.allMorphemeFSRSStates()
        let familiarities = Set(states.map(\.familiarity))
        XCTAssertTrue(familiarities.contains(.mastered))
        XCTAssertTrue(familiarities.contains(.learning))
        XCTAssertTrue(familiarities.contains(.unknown))

        // 2. Left sidebar Quiz red badge must remain completely isolated from morpheme due count
        XCTAssertEqual(appState.dueActiveQuizCount, 0, "詞素到期數絕不可計入左側「測驗」紅點")

        // 3. Unfinished Morpheme Quiz session is ready for instant resume & exit-confirm verification
        let activeSession = try XCTUnwrap(appState.morphemeQuizHomeSummary.activeSession)
        XCTAssertEqual(activeSession.answeredCount, 3)
        XCTAssertGreaterThan(activeSession.remainingCount, 0)

        // 4. Vocab entries include morpheme-origin ("詞素庫 · <拼法>") and article-origin entries
        let allVocab = try service.queryVocab(filter: .all).items
        let affixOriginEntries = allVocab.filter { entry in
            guard entry.originKind == .root,
                  let resolved = service.resolveMorphemeOrigin(entry.originSourceLemma),
                  case .affix = resolved.target else {
                return false
            }
            return true
        }
        XCTAssertFalse(affixOriginEntries.isEmpty, "沙盒應預置「詞素庫 · <拼法>」首次出處詞條")
        XCTAssertTrue(allVocab.contains { $0.originKind == .article }, "沙盒應同時保留文章出處詞條以供對照")

        // 5. Idempotent re-seed must NOT overwrite user mutations
        _ = try service.setMorphemeFamiliarity(kind: .prefix, morphemeId: "pre_re", familiarity: .unknown)
        let countBeforeReseed = try service.allMorphemeFSRSStates().count
        _ = try DevSandbox.seed(service: service, userDB: userDB)
        XCTAssertEqual(try service.allMorphemeFSRSStates().count, countBeforeReseed)
        XCTAssertEqual(try service.morphemeFSRSState(kind: .prefix, morphemeId: "pre_re")?.familiarity, .unknown)
    }
}
