import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// 端對端使用者流程測試（Journeys 4～6，對應 Issue #75）：
/// 4. 單字庫完整管理旅程（多條件篩選、日期日曆區間、搜尋、筆記編輯與詞條標籤增刪改跨元件狀態同步）
/// 5. 考前衝刺完整旅程（批量匯入考前暫存 → 快速預覽評分 → 貼上詞條標籤 → 標籤刷題完成整輪並重開 → 轉正進每日複習與配額同步）
/// 6. 每日字卡測驗與設定防災旅程（開題、翻面、例句遮罩、評分、按錯回退重評；三主題切換、語速調整、AI 優先佇列設定、斷網無縫降級、個人資料庫備份與還原完整回讀）
@MainActor
final class EndToEndVocabCramQuizAndSettingsFlowTests: XCTestCase {

    // MARK: - Private Helpers

    private struct TempWorkspace {
        let rootDir: URL
        let dbPath: String
        let backupURL: URL
        let imageCacheDir: URL

        init(prefix: String) throws {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
            let imageDir = root.appendingPathComponent("images", isDirectory: true)
            try FileManager.default.createDirectory(at: imageDir, withIntermediateDirectories: true)
            self.rootDir = root
            self.dbPath = root.appendingPathComponent("user.sqlite").path
            self.backupURL = root.appendingPathComponent("backup.sqlite")
            self.imageCacheDir = imageDir
        }

        func cleanup() {
            try? FileManager.default.removeItem(at: rootDir)
        }
    }

    private final class StubQuizTranslator: SentenceTranslating, @unchecked Sendable {
        func translateToTraditionalChinese(_ text: String) async throws -> String {
            if text.contains("___") {
                return "團隊在需求變動時會迅速___。"
            }
            return "團隊在需求變動時會迅速適應。"
        }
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

        let seedRows: [(String, String, String, String, String, String, Double)] = [
            (
                "adapt",
                "/əˈdæpt/",
                "動",
                "適應；調整",
                #"[{"pos":"動","zh":"適應；調整","en":"make suitable for a new purpose"}]"#,
                #"[{"en":"Teams adapt quickly when requirements shift.","zh":"團隊在需求變動時會迅速適應。"}]"#,
                5.1
            ),
            (
                "adaptation",
                "/ˌæd.æpˈteɪ.ʃən/",
                "名",
                "適應；改編",
                #"[{"pos":"名","zh":"適應；改編","en":"the process of adapting"}]"#,
                #"[{"en":"Adaptation takes deliberate practice.","zh":"適應需要刻意練習。"}]"#,
                4.5
            ),
            (
                "adopt",
                "/əˈdɒpt/",
                "動",
                "採用；收養",
                #"[{"pos":"動","zh":"採用；收養","en":"choose to take up or follow"}]"#,
                #"[{"en":"Teams adopt reliable defaults.","zh":"團隊採用可靠的預設值。"}]"#,
                5.2
            ),
            (
                "reshape",
                "/ˌriːˈʃeɪp/",
                "動",
                "重塑",
                #"[{"pos":"動","zh":"重塑","en":"shape again or differently"}]"#,
                #"[{"en":"Clear feedback can reshape daily habits.","zh":"清楚的回饋能重塑日常習慣。"}]"#,
                4.3
            ),
            (
                "pragmatic",
                "/præɡˈmæt.ɪk/",
                "形",
                "務實的",
                #"[{"pos":"形","zh":"務實的","en":"dealing with things sensibly"}]"#,
                #"[{"en":"A pragmatic plan ships on time.","zh":"務實的計畫能準時交付。"}]"#,
                4.6
            ),
            (
                "ubiquitous",
                "/juːˈbɪk.wɪ.təs/",
                "形",
                "無所不在的",
                #"[{"pos":"形","zh":"無所不在的","en":"present everywhere"}]"#,
                #"[{"en":"Local databases are ubiquitous on desktops.","zh":"本機資料庫在桌面端無所不在。"}]"#,
                4.1
            ),
            (
                "go",
                "/ɡoʊ/",
                "動",
                "去；進行",
                #"[{"pos":"動","zh":"去；進行","en":"move from one place to another"}]"#,
                #"[{"en":"They go through every checklist item.","zh":"他們逐項檢查清單。"}]"#,
                6.5
            ),
            (
                "model",
                "/ˈmɒd.əl/",
                "名",
                "模型",
                #"[{"pos":"名","zh":"模型","en":"a simplified representation"}]"#,
                #"[{"en":"The model runs completely offline.","zh":"此模型可完全離線執行。"}]"#,
                5.8
            ),
            (
                "give up",
                "",
                "片",
                "放棄",
                #"[{"pos":"片","zh":"放棄","en":"stop making an effort"}]"#,
                #"[{"en":"Never give up before checking the logs.","zh":"檢查日誌前絕不要放棄。"}]"#,
                5.0
            )
        ]

        for (lemma, ipa, pos, zh, defsJSON, exJSON, freq) in seedRows {
            try db.execute(
                """
                INSERT INTO entries (lemma, ipa, primary_pos, zh_brief, definitions_json, examples_json, inflections_json, word_freq)
                VALUES (?, ?, ?, ?, ?, ?, '[]', ?);
                """,
                bindings: [.text(lemma), .text(ipa), .text(pos), .text(zh), .text(defsJSON), .text(exJSON), .real(freq)]
            )
        }
        try db.execute("INSERT INTO relations VALUES ('adapt', 'adaptation', 'pos_family', 1);")
        try db.execute("INSERT INTO relations VALUES ('adapt', 'adopt', 'confusable', 1);")
        return ReferenceDictionary(database: db)
    }

    // MARK: - Journey 4: 單字庫完整管理旅程

    func testJourney4VocabLibraryMultiFiltersCalendarSearchNoteEditAndTagSync() throws {
        let workspace = try TempWorkspace(prefix: "e2e-j4-vocab")
        defer { workspace.cleanup() }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let today = cal.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!
        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!
        let fiveDaysAgo = cal.date(byAdding: .day, value: -5, to: today)!
        let tenDaysAgo = cal.date(byAdding: .day, value: -10, to: today)!

        let userDB = try UserDatabase(path: workspace.dbPath)
        let richService = ReadingService(
            userDB: userDB,
            referenceDictionary: try Self.makeMiniRefDict(),
            imageCache: ArticleImageCache(rootDirectory: workspace.imageCacheDir)
        )
        let appState = AppState(service: richService)

        // 建立兩篇文章作為「出現文章」篩選條件
        let articleA = try richService.importArticle(
            title: "Systems Design",
            rawBody: "Teams adapt quickly and never give up on Transformer reliability.",
            now: tenDaysAgo
        )
        let articleB = try richService.importArticle(
            title: "Pragmatic Habits",
            rawBody: "A pragmatic engineer ships small verified changes.",
            now: today
        )

        // 依不同日期、來源、型態收錄多筆詞條
        // 1. `adapt`：10 天前、文章 A 加入（連帶延伸帶入 adaptation / adopt）
        _ = try richService.collectActiveWord(
            lemma: "adapt",
            displayForm: "adapt",
            origin: .article(articleId: articleA.id, focusIndex: 1),
            now: tenDaysAgo
        )
        // 2. `give up`：5 天前、文章 A 加入、片語型態
        _ = try richService.collectActiveWord(
            lemma: "give up",
            displayForm: "give up",
            origin: .article(articleId: articleA.id, focusIndex: 1),
            now: fiveDaysAgo
        )
        // 3. `pragmatic`：昨天、手動加入、不熟
        _ = try richService.collectActiveWord(lemma: "pragmatic", displayForm: "pragmatic", origin: .manual, now: yesterday)
        _ = try richService.setFamiliarity(lemma: "pragmatic", familiarity: .learning, now: yesterday)
        // 4. `ubiquitous`：今天、手動加入、未出現於任何文章
        _ = try richService.collectActiveWord(lemma: "ubiquitous", displayForm: "ubiquitous", origin: .manual, now: today)
        // 5. `Transformer`：今天、專有名詞（附筆記）
        _ = try richService.markAsProperNoun(
            lemma: "transformer",
            displayForm: "Transformer",
            note: "自注意力架構",
            origin: .article(articleId: articleA.id, focusIndex: 1),
            now: today
        )
        appState.reloadAll(now: today)

        // 1. 多條件篩選：型態（片語）、出處（文章加入／延伸帶入／手動加入）、出現文章（articleA／未出現於任何文章）
        let phraseSnap = try richService.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(formFilter: .phrase),
            now: today,
            calendar: cal
        )
        XCTAssertEqual(phraseSnap.items.map(\.lemma), ["give up"])

        let extendedSnap = try richService.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(originFilter: .extended),
            now: today,
            calendar: cal
        )
        XCTAssertEqual(Set(extendedSnap.items.map(\.lemma)), Set(["adaptation", "adopt"]))

        let articleASnap = try richService.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(articleFilter: .article(id: articleA.id)),
            now: today,
            calendar: cal
        )
        XCTAssertEqual(Set(articleASnap.items.map(\.lemma)), Set(["adapt", "give up", "transformer"]))

        let noArticleSnap = try richService.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(articleFilter: .none),
            now: today,
            calendar: cal
        )
        XCTAssertTrue(noArticleSnap.items.contains(where: { $0.lemma == "ubiquitous" }))
        XCTAssertFalse(noArticleSnap.items.contains(where: { $0.lemma == "pragmatic" }))

        // 2. 日期預設與自訂日曆區間（透過 VocabMiniCalendarModel 模擬兩次點擊並反向選取自動排序）
        let monthCells = VocabMiniCalendarModel.monthCells(year: 2026, month: 6, calendar: cal)
        XCTAssertTrue(monthCells.count == 35 || monthCells.count == 42)
        let shifted = VocabMiniCalendarModel.shiftMonth(year: 2026, month: 6, delta: -1, calendar: cal)
        XCTAssertEqual(shifted.year, 2026)
        XCTAssertEqual(shifted.month, 5)

        let click1 = VocabMiniCalendarModel.handleDayClick(
            yesterday,
            rangeStart: tenDaysAgo,
            rangeEnd: today,
            pickingStart: nil,
            calendar: cal
        )
        XCTAssertFalse(click1.didCompleteRange)
        XCTAssertNotNil(click1.pickingStart)

        let click2 = VocabMiniCalendarModel.handleDayClick(
            fiveDaysAgo,
            rangeStart: click1.rangeStart,
            rangeEnd: click1.rangeEnd,
            pickingStart: click1.pickingStart,
            calendar: cal
        )
        XCTAssertTrue(click2.didCompleteRange)
        XCTAssertNil(click2.pickingStart)
        XCTAssertLessThan(click2.rangeStart, click2.rangeEnd)

        let customRangeSnap = try richService.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(dateFilter: .custom(from: click2.rangeStart, to: click2.rangeEnd)),
            now: today,
            calendar: cal
        )
        XCTAssertEqual(Set(customRangeSnap.items.map(\.lemma)), Set(["give up", "pragmatic"]))

        let olderSnap = try richService.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(dateFilter: .olderThan7Days),
            now: today,
            calendar: cal
        )
        XCTAssertTrue(olderSnap.items.contains(where: { $0.lemma == "adapt" }))
        XCTAssertFalse(olderSnap.items.contains(where: { $0.lemma == "ubiquitous" }))

        // 3. 搜尋（英文原型、中文釋義、專有名詞筆記）與筆記編輯持久化
        let zhSearch = try richService.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(searchQuery: "無所不在"),
            now: today,
            calendar: cal
        )
        XCTAssertEqual(zhSearch.items.map(\.lemma), ["ubiquitous"])

        _ = try richService.updateProperNounNote(lemma: "transformer", note: "現代大型語言模型核心架構", now: today)
        appState.reloadVocabState(now: today)
        let noteDetail = try richService.vocabDetail(lemma: "transformer", isProperNoun: true)
        XCTAssertEqual(noteDetail.entry?.properNote, "現代大型語言模型核心架構")

        let noteSearch = try richService.queryVocab(
            filter: .properNoun,
            criteria: VocabListCriteria(searchQuery: "大型語言模型"),
            now: today,
            calendar: cal
        )
        XCTAssertEqual(noteSearch.items.map(\.lemma), ["transformer"])

        // 4. 詞條標籤增刪改與跨元件（單字庫／測驗首頁／複合篩選）狀態同步
        _ = appState.addTag("第一課", toLemma: "adapt", now: today)
        _ = appState.addTag("第一課", toLemma: "give up", now: today)
        _ = appState.addTag("第一課", toLemma: "pragmatic", now: today)
        XCTAssertEqual(appState.vocabTags.first(where: { $0.name == "第一課" })?.entryCount, 3)

        // 複合篩選：標籤「第一課」＋文章 A＋片語型態 → 精準只剩 `give up`
        let compoundSnap = try richService.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(
                originFilter: .article,
                articleFilter: .article(id: articleA.id),
                tagFilter: .tag(name: "第一課"),
                formFilter: .phrase
            ),
            now: today,
            calendar: cal
        )
        XCTAssertEqual(compoundSnap.items.map(\.lemma), ["give up"])

        // 改名「第一課」→「Unit 1」並驗證測驗首頁與單字庫同步
        appState.renameTag(from: "第一課", to: "Unit 1", now: today)
        XCTAssertEqual(appState.vocabTags.map(\.name), ["Unit 1"])
        appState.refreshQuizSummary(now: today)
        XCTAssertEqual(appState.vocabTags.first?.entryCount, 3)

        // 移除 `pragmatic` 的標籤 → 計數同步減 1，且 `pragmatic` 出現在「未貼標籤」篩選
        _ = appState.removeTag("Unit 1", fromLemma: "pragmatic")
        XCTAssertEqual(appState.vocabTags.first(where: { $0.name == "Unit 1" })?.entryCount, 2)
        let untaggedSnap = try richService.queryVocab(
            filter: .learning,
            criteria: VocabListCriteria(tagFilter: .untagged),
            now: today,
            calendar: cal
        )
        XCTAssertEqual(untaggedSnap.items.map(\.lemma), ["pragmatic"])

        // 刪除標籤不刪除詞條，且跨重啟持久化筆記與文章 B
        appState.deleteTag(named: "Unit 1")
        XCTAssertTrue(appState.vocabTags.isEmpty)
        XCTAssertNotNil(try richService.vocabEntry(lemma: "adapt"))
        XCTAssertEqual(articleB.title, "Pragmatic Habits")

        let reopenedService = try ReadingService(userDBPath: workspace.dbPath, referenceDBPath: nil)
        let reopenedDetail = try reopenedService.vocabDetail(lemma: "transformer", isProperNoun: true)
        XCTAssertEqual(reopenedDetail.entry?.properNote, "現代大型語言模型核心架構")
        XCTAssertTrue(try reopenedService.listTagsWithCounts().isEmpty)
    }

    // MARK: - Journey 5: 考前衝刺完整旅程

    func testJourney5CramBatchImportQuickPreviewTaggingTagCramAndDailyHandoffQuotaSync() throws {
        let workspace = try TempWorkspace(prefix: "e2e-j5-cram")
        defer { workspace.cleanup() }

        let baseNow = Date(timeIntervalSince1970: 1_765_100_000)
        let userDB = try UserDatabase(path: workspace.dbPath)
        let service = ReadingService(userDB: userDB, referenceDictionary: try Self.makeMiniRefDict())
        let appState = AppState(service: service)

        // 1. 批量匯入 4 個單字進「考前暫存」並貼上「期中考」標籤
        let rawList = "1. adapt\n2. reshape\n3. pragmatic\n4. ubiquitous"
        let preview = try service.previewBatchImport(rawText: rawList)
        XCTAssertEqual(preview.totalCount, 4)
        XCTAssertEqual(preview.newCount, 4)

        let imported = try XCTUnwrap(appState.batchImportCramWords(rawText: rawList, tagName: "期中考", now: baseNow))
        XCTAssertEqual(imported.newEntries.count, 4)
        XCTAssertEqual(appState.vocabCounts.cramStaged, 4)
        XCTAssertEqual(appState.dueActiveQuizCount, 0, "考前暫存不可灌爆每日待複習紅點")
        XCTAssertEqual(appState.vocabTags.first(where: { $0.name == "期中考" })?.cramCount, 4)

        // 2. 快速預覽逐詞查看、四段評分與退回修改
        appState.startQuickPreview(from: imported)
        XCTAssertEqual(appState.quickPreviewSession?.items.count, 4)
        XCTAssertEqual(appState.quickPreviewSession?.currentItem?.lemma, "adapt")

        // Card 1 (`adapt`) 保持暫存 → 前往 Card 2 (`reshape`)
        appState.quickPreviewNext()
        XCTAssertEqual(appState.quickPreviewSession?.currentItem?.lemma, "reshape")
        appState.setQuickPreviewStage(.unknown, now: baseNow)
        XCTAssertEqual(appState.dueActiveQuizCount, 0, "轉正「不會」排明天 (+1d)，今日紅點維持 0")

        // Card 3 (`pragmatic`) 轉正為「已掌握」(+30d)
        appState.quickPreviewNext()
        XCTAssertEqual(appState.quickPreviewSession?.currentItem?.lemma, "pragmatic")
        appState.setQuickPreviewStage(.mastered, now: baseNow)

        // 退回 Card 2 (`reshape`) 並改回「考前暫存」
        appState.quickPreviewPrevious()
        XCTAssertEqual(appState.quickPreviewSession?.currentItem?.lemma, "reshape")
        appState.setQuickPreviewStage(.cramStaged, now: baseNow)
        XCTAssertEqual(try service.vocabEntry(lemma: "reshape")?.entryKind, .cramStaged)
        XCTAssertNil(try service.vocabEntry(lemma: "reshape")?.fsrsDueAt)

        appState.finishQuickPreview()
        XCTAssertNil(appState.quickPreviewSession)
        XCTAssertEqual(appState.vocabCounts.cramStaged, 3)
        XCTAssertEqual(appState.vocabCounts.mastered, 1)

        // 3. 補貼第二組詞條標籤「高頻必考」並進標籤刷題完成整輪＋重開
        _ = appState.addTag("高頻必考", toLemma: "adapt", now: baseNow)
        _ = appState.addTag("高頻必考", toLemma: "reshape", now: baseNow)
        XCTAssertEqual(appState.vocabTags.first(where: { $0.name == "高頻必考" })?.entryCount, 2)

        appState.startTagCramQuiz(tagName: "高頻必考", now: baseNow)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertTrue(appState.isTagCramMode)
        XCTAssertEqual(appState.quizRoundCards.count, 2)

        // 第一題答錯 → 排回本輪隊尾且維持考前暫存
        let wrongLemma = try XCTUnwrap(appState.currentQuizCard?.lemma)
        _ = appState.rateCurrentQuizCard(.again, now: baseNow)
        XCTAssertEqual(appState.quizRoundCards.count, 3)
        XCTAssertEqual(appState.quizRoundCards.last?.lemma, wrongLemma)
        XCTAssertEqual(try service.vocabEntry(lemma: wrongLemma)?.entryKind, .cramStaged)

        // 其餘兩題答對 → 本輪完成 (.done)
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        XCTAssertEqual(appState.quizStage, .done)

        // 重開新一輪標籤刷題，確認題數與標籤名稱完整保留
        appState.restartQuizFromDone(now: baseNow)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertEqual(appState.quizActiveTagName, "高頻必考")
        XCTAssertEqual(appState.quizRoundCards.count, 2)
        appState.returnToQuizHome(now: baseNow)
        XCTAssertNil(appState.quizActiveTagName)

        // 4. 轉正進每日複習並驗證每輪最多 2 題配額與紅點同步（ADR-0007）
        // 此時「期中考」有 3 個考前暫存詞：adapt, reshape, ubiquitous
        appState.handOffTagToLongTermReview(tagName: "期中考", now: baseNow)
        XCTAssertEqual(appState.dueActiveQuizCount, 2, "單輪交棒配額上限為 2 題")
        XCTAssertEqual(appState.quizHomeSummary.handedOffCramCount, 2)
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 2)

        appState.destination = .quiz
        appState.startQuiz(now: baseNow)
        XCTAssertEqual(appState.quizRoundCards.count, 2)
        XCTAssertTrue(appState.currentQuizCard?.usesThreeKeyInitialRating == true)

        let promotedFirst = try XCTUnwrap(appState.currentQuizCard?.lemma)
        _ = appState.rateCurrentExtendedQuizCard(.unknown, now: baseNow)
        XCTAssertEqual(try service.vocabEntry(lemma: promotedFirst)?.entryKind, .active)
        XCTAssertEqual(try service.vocabEntry(lemma: promotedFirst)?.familiarity, .unknown)

        let promotedSecond = try XCTUnwrap(appState.currentQuizCard?.lemma)
        _ = appState.rateCurrentExtendedQuizCard(.learning, now: baseNow)
        XCTAssertEqual(try service.vocabEntry(lemma: promotedSecond)?.entryKind, .active)
        XCTAssertEqual(try service.vocabEntry(lemma: promotedSecond)?.familiarity, .learning)

        XCTAssertEqual(appState.quizStage, .checkpoint)
        XCTAssertEqual(appState.dueActiveQuizCount, 1, "期中考尚餘 1 個已交棒暫存詞留待下一場測驗")

        // 同場續考第 2 輪不可把第 3 個暫存詞再拉進來
        let round2Plan = appState.previewNextQuizRoundPlan(now: baseNow)
        XCTAssertFalse(round2Plan.cards.contains(where: { $0.entry.entryKind == .cramStaged }))

        // 切回單字庫確認標籤暫存數立即同步為 1（僅剩 1 個考前暫存詞）
        appState.openVocabLibrary()
        XCTAssertEqual(appState.vocabTags.first(where: { $0.name == "期中考" })?.cramCount, 1)

        // 手動將最後 1 個暫存詞以四段控制項轉正，確認 cramCount 與 dueActiveQuizCount 皆歸 0
        let remainingCram = try XCTUnwrap(
            ["adapt", "reshape", "ubiquitous"].first(where: { (try? service.vocabEntry(lemma: $0)?.entryKind) == .cramStaged })
        )
        _ = appState.setVocabStatusStage(lemma: remainingCram, stage: .learning, now: baseNow)
        XCTAssertEqual(appState.vocabCounts.cramStaged, 0)
        XCTAssertEqual(appState.vocabTags.first(where: { $0.name == "期中考" })?.cramCount, 0)
        XCTAssertEqual(appState.dueActiveQuizCount, 0)
    }

    // MARK: - Journey 6: 每日字卡測驗與設定防災旅程

    func testJourney6DailyQuizRewindSettingsThemesSpeechAIQueueOfflineDegradeAndBackupRestore() async throws {
        let workspace = try TempWorkspace(prefix: "e2e-j6-quiz-settings")
        defer { workspace.cleanup() }

        let baseNow = Date(timeIntervalSince1970: 1_765_200_000)

        // 模擬全面斷網的假網路層
        let offlineNetwork = FakeNetwork { _ in .failure(.notConnectedToInternet) }
        defer { offlineNetwork.invalidate() }

        let keyStore = InMemoryAPIKeyStore()
        let userDB = try UserDatabase(path: workspace.dbPath)
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: try Self.makeMiniRefDict(),
            webFetcher: URLSessionWebFetcher(session: offlineNetwork.session),
            aiTransport: URLSessionAITransport(session: offlineNetwork.session),
            apiKeyStore: keyStore,
            imageCache: ArticleImageCache(rootDirectory: workspace.imageCacheDir)
        )
        let appState = AppState(service: service)

        // 建立文章與 3 個每日到期主動單字
        let article = try service.importArticle(
            title: "Offline Readiness",
            rawBody: "Teams adapt quickly when requirements shift. They go through every checklist item. The model runs completely offline.",
            now: baseNow
        )
        _ = try service.updateFocus(articleId: article.id, focusIndex: 2, now: baseNow)
        _ = try service.collectActiveWord(lemma: "adapt", origin: .article(articleId: article.id, focusIndex: 1), now: baseNow)
        _ = try service.collectActiveWord(lemma: "go", origin: .article(articleId: article.id, focusIndex: 2), now: baseNow)
        _ = try service.collectActiveWord(lemma: "model", origin: .article(articleId: article.id, focusIndex: 3), now: baseNow)
        _ = appState.addTag("核心字彙", toLemma: "adapt", now: baseNow)
        appState.reloadAll(now: baseNow)

        // 1. 每日字卡測驗：開題、例句遮罩 (E+T)、翻面、評分與按錯回退重評
        appState.destination = .quiz
        appState.startQuiz(now: baseNow)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertEqual(appState.quizRoundCards.map(\.lemma), ["go", "model", "adapt"])

        // 驗證快捷鍵路由（翻面前 E / T / Space / 1 / 2）
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 14, charactersIgnoringModifiers: "e", modifiers: [], stage: .card, isFlipped: false, hasCurrentCard: true),
            .toggleHint
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 17, charactersIgnoringModifiers: "t", modifiers: [], stage: .card, isFlipped: false, hasCurrentCard: true, isHintVisible: true),
            .toggleHintTranslation
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 49, charactersIgnoringModifiers: " ", modifiers: [], stage: .card, isFlipped: false, hasCurrentCard: true),
            .revealAnswer
        )

        // Slot 0 (`go`) 誤按 Again；Slot 1 (`model`) 翻面後按 Good
        _ = appState.rateCurrentQuizCard(.again, now: baseNow)
        appState.revealQuizAnswer()
        XCTAssertTrue(appState.quizFlipped)
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)

        // 按 ← 回退兩格到 Slot 0 (`go`) 改評 Good → 驗證快照回滾不重複計次
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 123, charactersIgnoringModifiers: nil, modifiers: [], stage: .card, isFlipped: false, hasCurrentCard: true, canRewind: true),
            .goPreviousCard
        )
        appState.goToPreviousQuizCard()
        appState.goToPreviousQuizCard()
        XCTAssertTrue(appState.isRevisingQuizCard)
        XCTAssertEqual(appState.currentQuizCard?.lemma, "go")

        _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        let revisedGo = try XCTUnwrap(try service.vocabEntry(lemma: "go"))
        XCTAssertEqual(revisedGo.fsrsReps, 1, "回退改評不得重複累加 reps")
        XCTAssertEqual(revisedGo.fsrsLapses, 0, "回退改評應清除誤按的 lapse")
        XCTAssertEqual(revisedGo.familiarity, .learning)
        XCTAssertFalse(appState.quizAccumulatedWrongLemmas.contains("go"))

        // 按 → 跳回最新題 Slot 2 (`adapt`)，展開例句提示與中文遮罩挖空，再翻面評 Good 完成測驗
        appState.jumpToActiveQuizCard()
        XCTAssertEqual(appState.currentQuizCard?.lemma, "adapt")
        appState.toggleQuizHint()
        await appState.resolveQuizHintTranslation(using: StubQuizTranslator())
        XCTAssertEqual(appState.quizHintFullTranslation, "團隊在需求變動時會迅速適應。")
        let clozeSegs = ExampleHighlightHelper.chineseSegments(
            in: try XCTUnwrap(appState.quizHintFullTranslation),
            definitions: appState.currentQuizCard?.definitions ?? [],
            zhBrief: appState.currentQuizCard?.dictionaryEntry?.zhBrief ?? "",
            mode: .clozeBlank
        )
        XCTAssertTrue(clozeSegs.contains(where: { $0.kind == .clozeBlank }))

        appState.revealQuizAnswer()
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        XCTAssertEqual(appState.quizStage, .checkpoint)
        appState.stopAndWrapupQuiz(now: baseNow)
        XCTAssertEqual(appState.quizStage, .done)
        XCTAssertEqual(appState.dueActiveQuizCount, 0)

        // 2. 設定頁：切換三種主題、調整朗讀語速、調整 AI 優先佇列設定
        for theme in [AppTheme.light, AppTheme.dark, AppTheme.paper] {
            appState.updatePreferences { $0.theme = theme }
            XCTAssertEqual(appState.preferences.theme, theme)
            XCTAssertEqual(appState.palette.colorScheme, theme == .dark ? .dark : .light)
        }
        appState.updatePreferences {
            $0.theme = .dark
            $0.speechRate = .fast
            $0.desiredRetention = 0.90
        }
        XCTAssertEqual(appState.speechService.speechRate, .fast)

        appState.saveAPIKey("AIza-offline-resilience-test", for: .google)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemma-4-31b-it", inputTokenLimit: 131_072))
        appState.addModelToAIQueue(AIModelConfig(provider: .openai, modelId: "gpt-4o-mini", inputTokenLimit: 128_000))
        appState.moveAIModel(from: 1, by: -1)
        XCTAssertEqual(appState.aiSettings.queue.map(\.modelId), ["gpt-4o-mini", "gemma-4-31b-it"])
        appState.moveAIModel(from: 1, by: -1)
        appState.updateAIModelLimits(modelConfigId: appState.aiSettings.queue[0].id, rpmLimit: 25, tpmLimit: 80_000, rpdLimit: 1200)
        appState.setProperNounDetectionMode(.geminiDecision1)
        appState.setPhraseDetectionEnabled(true)

        // 3. 模擬斷網無縫降級（並發驗證所有 AI 動作皆靜默降級且不誤判金鑰無效；本機離線詞典照常可用；網頁抓取顯示友善中文提示）
        appState.sidebarNotices.clear()
        async let offlineTransTask = appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 1)
        async let offlineSenseTask = appState.lookupContextualWordSenseWithAI(articleId: article.id, focusIndex: 1, surfaceForm: "adapt", lemma: "adapt")
        async let offlinePhrasesTask = appState.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        async let offlineCorefTask = appState.resolveActiveCoreference(articleId: article.id, focusIndex: 1, wordIndex: 0)
        async let offlineProperTask = appState.detectArticleProperNounsIfNeeded(articleId: article.id)
        async let offlineBackfillMissingTask = appState.backfillDictionaryEntryWithAI(lemma: "quantization")

        let (offlineTrans, offlineSense, offlinePhrases, offlineCoref, offlineProper, offlineBackfillMissing) = await (
            offlineTransTask,
            offlineSenseTask,
            offlinePhrasesTask,
            offlineCorefTask,
            offlineProperTask,
            offlineBackfillMissingTask
        )
        XCTAssertNil(offlineTrans)
        XCTAssertNil(offlineSense)
        XCTAssertTrue(offlinePhrases.isEmpty)
        XCTAssertNil(offlineCoref)
        XCTAssertTrue(offlineProper.isEmpty)
        XCTAssertFalse(offlineBackfillMissing, "缺詞在斷網下應靜默降級回傳 false")
        let offlineLocalDictHit = await appState.backfillDictionaryEntryWithAI(lemma: "adapt")
        XCTAssertTrue(offlineLocalDictHit, "離線詞典既有詞條即使斷網仍可直接回傳")
        XCTAssertFalse(service.isProviderAuthInvalid(.google), "斷網屬於暫時性網路錯誤，不可誤判 API 金鑰無效")
        XCTAssertTrue(appState.sidebarNotices.items.isEmpty, "斷網降級應靜默退回離線模式而不彈金鑰錯誤提示")

        let offlineWebPreview = await appState.fetchWebPreview(urlString: "https://example.com/offline-article")
        XCTAssertNil(offlineWebPreview)
        XCTAssertTrue(appState.webImportError?.contains("網路") == true, "斷網抓取網頁應顯示清楚中文提示")

        // 4. 個人資料庫備份與還原完整回讀
        try service.exportBackup(to: workspace.backupURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: workspace.backupURL.path))

        // 模擬災難／清空資料：刪除文章、刪除單字、刪除標籤、重置主題／語速與移除 AI 佇列
        try service.deleteArticle(id: article.id)
        try service.removeGeneralEntry(lemma: "model")
        appState.deleteTag(named: "核心字彙")
        appState.updatePreferences {
            $0.theme = .light
            $0.speechRate = .slow
            $0.desiredRetention = 0.80
        }
        appState.setProperNounDetectionMode(.disabled)
        while !appState.aiSettings.queue.isEmpty {
            appState.removeAIModel(at: 0)
        }
        appState.reloadAll(now: baseNow)

        XCTAssertTrue(appState.articles.isEmpty)
        XCTAssertNil(try service.vocabEntry(lemma: "model"))
        XCTAssertTrue(appState.vocabTags.isEmpty)
        XCTAssertEqual(appState.preferences.theme, .light)
        XCTAssertEqual(appState.preferences.speechRate, .slow)
        XCTAssertTrue(appState.aiSettings.queue.isEmpty)

        // 執行還原並驗證全部資料完整回讀
        try service.importBackup(from: workspace.backupURL)
        appState.reloadAll(now: baseNow)

        XCTAssertEqual(appState.articles.count, 1)
        XCTAssertEqual(appState.articles.first?.title, "Offline Readiness")
        XCTAssertEqual(appState.articles.first?.lastFocusIndex, 2)
        XCTAssertEqual(try service.vocabEntry(lemma: "go")?.familiarity, .learning)
        XCTAssertEqual(try service.vocabEntry(lemma: "go")?.fsrsReps, 1)
        XCTAssertEqual(try service.vocabEntry(lemma: "model")?.familiarity, .learning)
        XCTAssertEqual(appState.vocabTags.map(\.name), ["核心字彙"])
        XCTAssertEqual(appState.preferences.theme, .dark)
        XCTAssertEqual(appState.preferences.speechRate, .fast)
        XCTAssertEqual(appState.speechService.speechRate, .fast)
        XCTAssertEqual(appState.preferences.desiredRetention, 0.90, accuracy: 1e-6)
        XCTAssertEqual(appState.aiSettings.queue.map(\.modelId), ["gemma-4-31b-it", "gpt-4o-mini"])
        XCTAssertEqual(appState.aiSettings.queue.first?.rpmLimit, 25)
        XCTAssertEqual(appState.aiSettings.queue.first?.rpdLimit, 1200)
        XCTAssertEqual(appState.aiSettings.properNounDetectionMode, .geminiDecision1)

        // 重啟全新 AppState 驗證還原後的磁碟 SQLite 狀態完全一致
        let reopenedService = try ReadingService(userDBPath: workspace.dbPath, referenceDBPath: nil)
        let reopenedAppState = AppState(service: reopenedService)
        XCTAssertEqual(reopenedAppState.articles.first?.title, "Offline Readiness")
        XCTAssertEqual(reopenedAppState.preferences.theme, .dark)
        XCTAssertEqual(reopenedAppState.preferences.speechRate, .fast)
        XCTAssertEqual(reopenedAppState.vocabTags.map(\.name), ["核心字彙"])
        XCTAssertEqual(reopenedAppState.aiSettings.queue.map(\.modelId), ["gemma-4-31b-it", "gpt-4o-mini"])
    }
}
