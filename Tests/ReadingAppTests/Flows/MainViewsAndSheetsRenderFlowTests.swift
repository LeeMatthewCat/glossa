import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// 主要視圖、彈窗與 3-2 狀態綁定之渲染驗證測試（對應 Issue #75 驗收條件 4）：
/// 覆蓋先前尚未納入畫面渲染測試的核心視圖與彈窗：
/// - `ArticleLibraryView`（空狀態、多篇文章列表與側邊欄收合狀態）
/// - `SettingsView` 與 `AISettingsSectionView`（多模型佇列、限速、無效金鑰警示、片語／專有名詞開關）
/// - `BatchImportSheetView`（批量匯入輸入表單與既有標籤建議）
/// - `QuickPreviewSheetView`（快速預覽卡片、四段控制項與首／末詞控制列）
/// - `VocabTagEditorView`（標準／緊湊模式、空標籤與多標籤膠囊）
/// - `VocabMiniCalendarView` 與 `VocabLibraryView`（日曆區間選取與多型態單字庫）
/// - `LookupTrayView`（3-2 連續／不連續片語膠囊切換與指代釐清載入／結果態）
/// - `RootShellView`（完整五大主頁切換與三主題渲染）
@MainActor
final class MainViewsAndSheetsRenderFlowTests: XCTestCase {

    // MARK: - Private Helpers

    private static func makeApp() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
    }

    private static func hostAndAssertRenders<V: View>(
        _ view: V,
        size: NSSize = NSSize(width: 1080, height: 740),
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> CGSize {
        makeApp()
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()
        hosting.displayIfNeeded()
        let fitting = hosting.fittingSize
        XCTAssertGreaterThan(fitting.width, 0, "視圖應成功佈局並具備有效寬度", file: file, line: line)
        XCTAssertGreaterThan(fitting.height, 0, "視圖應成功佈局並具備有效高度", file: file, line: line)
        return fitting
    }

    private static func makeTempService(
        prefix: String,
        aiTransport: (any AIHTTPTransport)? = nil,
        apiKeyStore: any APIKeyStoring = InMemoryAPIKeyStore()
    ) throws -> (rootDir: URL, service: ReadingService) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let dbPath = root.appendingPathComponent("user.sqlite").path
        let userDB = try UserDatabase(path: dbPath)
        let refDict = try makeMiniRefDict()
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: refDict,
            aiTransport: aiTransport,
            apiKeyStore: apiKeyStore
        )
        return (root, service)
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
        let rows: [(String, String, String, String, String, String, Double)] = [
            (
                "adapt",
                "/əˈdæpt/",
                "動",
                "適應；調整",
                #"[{"pos":"動","zh":"適應；調整","en":"make suitable"}]"#,
                #"[{"en":"Species adapt quickly to change.","zh":"物種迅速適應變化。"}]"#,
                5.2
            ),
            (
                "take ... for granted",
                "",
                "片",
                "視為理所當然",
                #"[{"pos":"片","zh":"視為理所當然","en":"fail to appreciate"}]"#,
                #"[{"en":"Never take mentorship for granted.","zh":"絕不要把指導視為理所當然。"}]"#,
                3.8
            ),
            (
                "resilient",
                "/rɪˈzɪl.jənt/",
                "形",
                "有韌性的",
                #"[{"pos":"形","zh":"有韌性的","en":"able to recover quickly"}]"#,
                #"[{"en":"Resilient systems recover gracefully.","zh":"有韌性的系統能優雅恢復。"}]"#,
                4.9
            )
        ]
        for (lemma, ipa, pos, zh, defsJSON, exJSON, freq) in rows {
            try db.execute(
                """
                INSERT INTO entries (lemma, ipa, primary_pos, zh_brief, definitions_json, examples_json, inflections_json, word_freq)
                VALUES (?, ?, ?, ?, ?, ?, '[]', ?);
                """,
                bindings: [.text(lemma), .text(ipa), .text(pos), .text(zh), .text(defsJSON), .text(exJSON), .real(freq)]
            )
        }
        return ReferenceDictionary(database: db)
    }

    // MARK: - 1. ArticleLibraryView（空狀態＋多文章列表＋側邊欄收合）

    func testArticleLibraryViewRendersEmptyPopulatedAndCollapsedSidebarAcrossThemes() throws {
        let (rootDir, service) = try Self.makeTempService(prefix: "view-article-lib")
        defer { try? FileManager.default.removeItem(at: rootDir) }

        let appState = AppState(service: service)

        // 空文章庫＋收合側邊欄
        appState.sidebarCollapsed = true
        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }
            _ = Self.hostAndAssertRenders(
                ArticleLibraryView(appState: appState)
                    .preferredColorScheme(appState.palette.colorScheme)
            )
        }

        // 匯入多篇不同型態文章並更新閱讀進度後渲染列表
        let a1 = try service.importArticle(title: "Plain Focus", rawBody: "Sentence one. Sentence two.")
        _ = try service.updateFocus(articleId: a1.id, focusIndex: 1)
        _ = try service.importArticle(title: "Markdown Notes", rawBody: "# Heading\n\n- Bullet one.\n- Bullet two.")
        appState.sidebarCollapsed = false
        appState.reloadAll()
        XCTAssertEqual(appState.articles.count, 2)

        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }
            _ = Self.hostAndAssertRenders(
                ArticleLibraryView(appState: appState)
                    .preferredColorScheme(appState.palette.colorScheme)
            )
        }
    }

    // MARK: - 2. SettingsView & AISettingsSectionView（多模型佇列＋無效金鑰警示態）

    func testSettingsViewAndAISettingsSectionRenderQueueInvalidKeyAndAllThemes() async throws {
        let invalidKeyNet = FakeNetwork { _ in
            .http(status: 403, headers: ["Content-Type": "application/json"], body: Data(#"{"error":{"message":"API_KEY_INVALID"}}"#.utf8))
        }
        defer { invalidKeyNet.invalidate() }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-bad-key", .openai: "sk-test"])
        let (rootDir, service) = try Self.makeTempService(
            prefix: "view-settings-ai",
            aiTransport: URLSessionAITransport(session: invalidKeyNet.session),
            apiKeyStore: keyStore
        )
        defer { try? FileManager.default.removeItem(at: rootDir) }

        let appState = AppState(service: service)
        let article = try service.importArticle(title: "AI Settings Check", rawBody: "Models switch cleanly when one provider fails.")

        // 空佇列狀態渲染
        _ = Self.hostAndAssertRenders(
            AISettingsSectionView(appState: appState, palette: appState.palette)
                .frame(width: 720),
            size: NSSize(width: 720, height: 680)
        )

        // 加入多筆 AI 模型與配額，並觸發一次 403 讓 Google 進入「金鑰無效」警示態
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemma-4-31b-it", inputTokenLimit: 131_072))
        appState.addModelToAIQueue(AIModelConfig(provider: .openai, modelId: "gpt-4o-mini", inputTokenLimit: 128_000))
        appState.addModelToAIQueue(AIModelConfig(provider: .openaiCompatible, modelId: "llama3.2", inputTokenLimit: 64_000))
        appState.updateAIModelLimits(modelConfigId: appState.aiSettings.queue[0].id, rpmLimit: 30, tpmLimit: 100_000, rpdLimit: 1500)
        appState.setPhraseDetectionEnabled(false)
        appState.setProperNounDetectionMode(.disabled)

        _ = await appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 1)
        XCTAssertTrue(service.isProviderAuthInvalid(.google))

        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }
            _ = Self.hostAndAssertRenders(
                SettingsView(appState: appState)
                    .preferredColorScheme(appState.palette.colorScheme),
                size: NSSize(width: 960, height: 820)
            )
            _ = Self.hostAndAssertRenders(
                AISettingsSectionView(appState: appState, palette: appState.palette)
                    .frame(width: 720)
                    .preferredColorScheme(appState.palette.colorScheme),
                size: NSSize(width: 720, height: 760)
            )
        }
    }

    // MARK: - 3. BatchImportSheetView & QuickPreviewSheetView（批量匯入與快速預覽彈窗）

    func testBatchImportSheetAndQuickPreviewSheetRenderAcrossStatesAndThemes() throws {
        let (rootDir, service) = try Self.makeTempService(prefix: "view-batch-preview")
        defer { try? FileManager.default.removeItem(at: rootDir) }

        let now = Date(timeIntervalSince1970: 1_765_300_000)
        let appState = AppState(service: service)
        _ = try service.collectActiveWord(lemma: "resilient", now: now)
        _ = appState.addTag("既有標籤", toLemma: "resilient", now: now)

        // BatchImportSheetView 在有既有建議標籤下的三主題渲染
        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }
            _ = Self.hostAndAssertRenders(
                BatchImportSheetView(
                    appState: appState,
                    onOpenVocabWithTag: { _ in },
                    onStartQuickPreview: { _ in },
                    onDismiss: {}
                ),
                size: NSSize(width: 560, height: 560)
            )
        }

        // 建立批量匯入結果並進入 QuickPreviewSheetView（驗證首詞、四段狀態切換與末詞「完成／開始刷題」控制列）
        let imported = try XCTUnwrap(
            appState.batchImportCramWords(rawText: "adapt\ntake ... for granted", tagName: "期末考", now: now)
        )
        appState.startQuickPreview(from: imported)
        XCTAssertEqual(appState.quickPreviewSession?.currentIndex, 0)
        XCTAssertTrue(appState.quickPreviewSession?.canGoNext == true)

        for stage in [VocabStatusStage.cramStaged, .unknown, .learning, .mastered] {
            appState.setQuickPreviewStage(stage, now: now)
            XCTAssertEqual(appState.quickPreviewSession?.currentItem?.stage, stage)
            _ = Self.hostAndAssertRenders(
                QuickPreviewSheetView(
                    appState: appState,
                    onFinish: { _ in },
                    onStartTagCram: { _ in }
                ),
                size: NSSize(width: 560, height: 500)
            )
        }

        // 切至最後一詞（不連續片語），驗證三主題渲染末詞按鈕（「完成」與「開始刷題」）
        appState.quickPreviewNext()
        XCTAssertFalse(appState.quickPreviewSession?.canGoNext ?? true)
        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }
            _ = Self.hostAndAssertRenders(
                QuickPreviewSheetView(
                    appState: appState,
                    onFinish: { _ in },
                    onStartTagCram: { _ in }
                ),
                size: NSSize(width: 560, height: 500)
            )
        }
    }

    // MARK: - 4. VocabTagEditorView & VocabMiniCalendarView（詞條標籤編輯器與迷你日曆）

    func testVocabTagEditorAndMiniCalendarRenderAcrossCompactFullAndSelectionStates() throws {
        let now = Date(timeIntervalSince1970: 1_765_400_000)
        let allTags = [
            VocabTagSummary(id: "t1", name: "第一課", entryCount: 12, cramCount: 3, lastCrammedAt: nil, handedOffAt: nil),
            VocabTagSummary(id: "t2", name: "期中考", entryCount: 8, cramCount: 5, lastCrammedAt: now, handedOffAt: nil),
            VocabTagSummary(id: "t3", name: "系統設計", entryCount: 4, cramCount: 0, lastCrammedAt: nil, handedOffAt: now)
        ]

        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            let palette = ThemePalette.forTheme(theme)

            // 空標籤＋標準模式
            _ = Self.hostAndAssertRenders(
                VocabTagEditorView(
                    tags: [],
                    allTags: allTags,
                    palette: palette,
                    compact: false,
                    onAddTag: { _ in },
                    onRemoveTag: { _ in }
                )
                .frame(width: 380)
                .preferredColorScheme(palette.colorScheme),
                size: NSSize(width: 380, height: 120)
            )

            // 多標籤＋緊湊模式（用於閱讀查詞區）
            _ = Self.hostAndAssertRenders(
                VocabTagEditorView(
                    tags: ["第一課", "期中考"],
                    allTags: allTags,
                    palette: palette,
                    compact: true,
                    onAddTag: { _ in },
                    onRemoveTag: { _ in }
                )
                .frame(width: 320)
                .preferredColorScheme(palette.colorScheme),
                size: NSSize(width: 320, height: 120)
            )

            // 迷你日曆：已完成區間與選取起點進行中兩種狀態
            let start = now.addingTimeInterval(-4 * 86_400)
            _ = Self.hostAndAssertRenders(
                VocabMiniCalendarView(
                    palette: palette,
                    startDate: .constant(start),
                    endDate: .constant(now),
                    pickingStart: .constant(nil),
                    displayedYear: .constant(2025),
                    displayedMonth: .constant(12),
                    today: now
                )
                .frame(width: 248)
                .preferredColorScheme(palette.colorScheme),
                size: NSSize(width: 248, height: 260)
            )

            _ = Self.hostAndAssertRenders(
                VocabMiniCalendarView(
                    palette: palette,
                    startDate: .constant(start),
                    endDate: .constant(now),
                    pickingStart: .constant(start),
                    displayedYear: .constant(2025),
                    displayedMonth: .constant(12),
                    today: now
                )
                .frame(width: 248)
                .preferredColorScheme(palette.colorScheme),
                size: NSSize(width: 248, height: 260)
            )
        }
    }

    // MARK: - 5. LookupTrayView (3-2 片語與指代態) & RootShellView 五大主頁切換

    func testLookupTrayPhase32ModesAndRootShellAllDestinationsRenderCleanly() throws {
        let (rootDir, service) = try Self.makeTempService(prefix: "view-shell-all")
        defer { try? FileManager.default.removeItem(at: rootDir) }

        let now = Date(timeIntervalSince1970: 1_765_500_000)
        let article = try service.importArticle(
            title: "End-to-End Shell Verification",
            rawBody: "Teams never take good documentation for granted, and it protects onboarding velocity.",
            now: now
        )
        _ = try service.collectActiveWord(lemma: "take ... for granted", displayForm: "take ... for granted", origin: .article(articleId: article.id, focusIndex: 1), now: now)
        _ = try service.collectActiveWord(lemma: "adapt", now: now)
        _ = try service.markAsProperNoun(lemma: "sqlite", displayForm: "SQLite", note: "輕量本機關聯式資料庫", now: now)

        let appState = AppState(service: service)
        _ = appState.addTag("核心片語", toLemma: "take ... for granted", now: now)
        appState.reloadAll(now: now)
        appState.showSidebarToast(badge: .info, title: "測試訊息提示", description: "測試導覽列小卡呈現。")

        // LookupTrayView: 不連續片語模式（含頂部切換膠囊）
        let phraseLookup = try service.lookupWord(surfaceForm: "take ... for granted", preferProperNoun: false)
        let detectedDiscPhrase = DetectedPhrase(
            focusIndex: 1,
            lemma: "take ... for granted",
            displayForm: "take ... for granted",
            isDiscontinuous: true,
            wordPositions: [2, 5, 6],
            provider: "google",
            modelId: "gemini-2.5-flash"
        )
        _ = Self.hostAndAssertRenders(
            LookupTrayView(
                appState: appState,
                result: phraseLookup,
                history: LookupHistory(entries: [LookupItem(surfaceForm: "take ... for granted", lemma: "take ... for granted")]),
                selectionMode: .phrase,
                matchedPhrase: detectedDiscPhrase,
                clickedWordText: "granted",
                sourceArticleId: article.id,
                sourceFocusIndex: 1,
                availableWidth: 820,
                onSelectHistoryIndex: { _ in },
                onGoBack: {},
                onLookupChained: { _ in },
                onRefreshLookup: { _ in },
                onSwitchSelectionMode: { _ in },
                onClose: {}
            )
            .frame(width: 820),
            size: NSSize(width: 820, height: 420)
        )

        // LookupTrayView: 指代釐清模式（載入中＋已解析帶回跳按鈕）
        let pronounLookup = try service.lookupWord(surfaceForm: "it", preferProperNoun: false)
        let resolvedCoref = CoreferenceResolution(
            articleId: article.id,
            focusIndex: 1,
            tokenIndex: 8,
            pronounWord: "it",
            kind: .span,
            targetFocusIndex: 1,
            targetWordPositions: [3, 4],
            targetText: "good documentation",
            summaryZh: "指前文提到的良好文件。",
            provider: "google",
            modelId: "gemini-2.5-flash"
        )
        for isLoading in [true, false] {
            _ = Self.hostAndAssertRenders(
                LookupTrayView(
                    appState: appState,
                    result: pronounLookup,
                    history: LookupHistory(entries: [LookupItem(surfaceForm: "it", lemma: "it")]),
                    selectionMode: .coreference,
                    coreferenceResolution: isLoading ? nil : resolvedCoref,
                    isCoreferenceLoading: isLoading,
                    sourceArticleId: article.id,
                    sourceFocusIndex: 1,
                    availableWidth: 820,
                    onSelectHistoryIndex: { _ in },
                    onGoBack: {},
                    onLookupChained: { _ in },
                    onRefreshLookup: { _ in },
                    onJumpToCoreferenceTarget: {},
                    onClose: {}
                )
                .frame(width: 820),
                size: NSSize(width: 820, height: 360)
            )
        }

        // RootShellView 切遍全部六大主頁（文章庫 / 閱讀區 / 單字庫 / 字根庫 / 字卡測驗 / 設定）與三主題
        let destinations: [MainDestination] = [
            .articles,
            .reader(articleId: article.id),
            .vocab,
            .rootLibrary,
            .quiz,
            .settings
        ]
        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }
            for destination in destinations {
                appState.destination = destination
                _ = Self.hostAndAssertRenders(
                    RootShellView(appState: appState),
                    size: NSSize(width: 1160, height: 760)
                )
            }
        }
    }
}
