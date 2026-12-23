import Foundation

/// 通用開發沙盒內建的測試文章套件：
/// 1. `3-2 片語連結及代詞連結測試`（沿用 3-2 原型文章與片語／指代固定腳本）
/// 2. `3-3 專有名詞全小寫、版本號與快取升版測試`（涵蓋全小寫 OOV、撞詞大小寫對照、英數混合詞、尾端版本號與標點邊界、預埋 3-2 快取）
///
/// 每個測試文章的 `units` 索引 0 為標題，1...N 為內文聚焦句，與閱讀器的 `focusUnits` 索引完全一致。
/// `wordPositions` 一律以「該句第 N 個英文單字（0 起算，僅計 `isWord == true`、不含標點與獨立數字）」計算。
enum DevSandboxFixture {
    struct Unit: Sendable {
        let en: String
        let zh: String
    }

    struct Phrase: Sendable {
        let unitIndex: Int
        let lemma: String
        let wordPositions: [Int]
        let isDiscontinuous: Bool
        let pos: String
        let senseZh: String
        let defZh: String
        let defEn: String
        let exampleEn: String
        let exampleZh: String
    }

    struct Coreference: Sendable {
        let unitIndex: Int
        let wordIndex: Int
        let kind: String // "span" | "clause"
        let targetUnitIndex: Int
        let targetWordPositions: [Int]
        let targetText: String
        let summaryZh: String
    }

    // MARK: - 測試文章 1：3-2 片語連結及代詞連結測試

    enum Phase32Article {
        static let title = "3-2 片語連結及代詞連結測試"

        static let units: [Unit] = [
            Unit(en: title, zh: "3-2 片語連結及代詞連結測試"),
            Unit(en: "Early last spring, our infrastructure group designed the zero-downtime migration protocol to move live traffic without interrupting active readers.", zh: "去年初春，我們的基礎設施團隊設計了一套零停機遷移協議，能在不中斷線上讀者的情況下轉移即時流量。"),
            Unit(en: "In light of tight release deadlines, the team documented every rollback step before touching production.", zh: "鑑於緊迫的發布期限，團隊在動到正式環境之前就先記錄了每一個回滾步驟。"),
            Unit(en: "During onboarding, junior engineers often take his generous mentorship for granted until they face their first midnight outage.", zh: "在新人入職期間，資淺工程師常常把他的慷慨指導視為理所當然，直到遇上第一次深夜當機。"),
            Unit(en: "After two intense reviews, Elena came up with a cleaner deployment checklist for Machine Learning pipelines.", zh: "經過兩場密集審查後，Elena 為機器學習管線想出了一份更俐落的部署檢查清單。"),
            Unit(en: "The compiler flagged a subtle race condition, and it halted the release before any customer noticed.", zh: "編譯器標記出一個隱微的競態條件，並在任何客戶察覺之前中止了這次發布。"),
            Unit(en: "For years, the legacy caching layer silently absorbed malformed queries whenever upstream partners pushed unannounced schema edits.", zh: "多年來，每當上游合作夥伴推送未事先通知的結構變更時，舊版快取層總會默默吸收異常查詢。"),
            Unit(en: "Monitoring dashboards stayed green most afternoons, giving product managers a false sense of calm during seasonal traffic spikes.", zh: "監控儀表板在多數午後都維持綠燈，讓產品經理在季節性流量高峰期間產生了虛假的安心感。"),
            Unit(en: "Several services quietly bypassed validation checks to shave a few milliseconds off average latency.", zh: "有幾個服務悄悄跳過了驗證檢查，只為了把平均延遲壓低幾毫秒。"),
            Unit(en: "Because newer microservices still depended on that fragile component, a single timeout rippled across four regions.", zh: "由於較新的微服務仍仰賴那個脆弱的元件，單一次逾時便迅速波及四個區域。"),
            Unit(en: "The postmortem revealed that automated alerts had been muted for three weeks, which delayed recovery by nearly two hours.", zh: "事後檢討報告揭露自動告警已被靜音長達三週，這導致復原時間延誤了將近兩小時。"),
            Unit(en: "Teams began pairing on every high-risk database migration and rehearsing failure drills on staging clusters every Friday.", zh: "團隊開始在每一次高風險資料庫遷移時結對作業，並於每週五在預備叢集演練故障復原。"),
            Unit(en: "Even small configuration changes now require peer review, clear rollback notes, and automated latency verification.", zh: "現在即使是微小的設定調整，也都需要同儕審查、清楚的回滾筆記與自動化延遲驗證。"),
            Unit(en: "Over six months, incident counts dropped steadily while deployment frequency doubled across the entire organization.", zh: "六個月內，事故次數穩步下降，同時整個組織的部署頻率也翻了一倍。"),
            Unit(en: "Engineers also started writing concise weekly field notes so newcomers could understand why certain guardrails exist.", zh: "工程師們也開始撰寫精簡的每週現場筆記，讓新成員理解特定防護機制存在的原因。"),
            Unit(en: "Rather than blaming individuals, retrospectives focused on shortening feedback loops and removing ambiguous handoffs.", zh: "回顧會議不再究責個人，而是聚焦於縮短回饋循環並消除模糊的交接流程。"),
            Unit(en: "Ultimately, this proved that careful preparation outlasts heroic midnight fixes every single time.", zh: "最終，這證明了周延的準備每次都比深夜英雄式搶修更經得起考驗。")
        ]

        static let phrases: [Phrase] = [
            Phrase(unitIndex: 2, lemma: "in light of", wordPositions: [0, 1, 2], isDiscontinuous: false,
                   pos: "片", senseZh: "鑑於；考慮到",
                   defZh: "鑑於；考量到某情況", defEn: "taking something into consideration",
                   exampleEn: "In light of the delay, we moved the launch.", exampleZh: "鑑於延誤，我們把上線日期往後挪。"),
            Phrase(unitIndex: 3, lemma: "take ... for granted", wordPositions: [5, 9, 10], isDiscontinuous: true,
                   pos: "片", senseZh: "把……視為理所當然；輕視",
                   defZh: "將某人的付出或某事物視為理所當然、不知珍惜", defEn: "fail to appreciate someone or something that is very familiar",
                   exampleEn: "Don't take your teammates for granted.", exampleZh: "別把你的隊友視為理所當然。"),
            Phrase(unitIndex: 4, lemma: "come up", wordPositions: [5, 6], isDiscontinuous: false,
                   pos: "片", senseZh: "出現；被提及",
                   defZh: "出現；發生；被提出討論", defEn: "occur or present itself",
                   exampleEn: "The topic came up in the meeting.", exampleZh: "這個話題在會議中被提了出來。"),
            Phrase(unitIndex: 4, lemma: "come up with", wordPositions: [5, 6, 7], isDiscontinuous: false,
                   pos: "片", senseZh: "想出；提出（計畫、辦法）",
                   defZh: "想出、提出某個點子、解決方案或清單", defEn: "produce or think of something, especially a plan or idea",
                   exampleEn: "She came up with a clever workaround.", exampleZh: "她想出了一個聰明的替代做法。"),
            Phrase(unitIndex: 4, lemma: "for machine learning", wordPositions: [12, 13, 14], isDiscontinuous: false,
                   pos: "片", senseZh: "用於機器學習",
                   defZh: "供機器學習流程使用", defEn: "intended for machine learning workflows",
                   exampleEn: "This dataset is prepared for machine learning.", exampleZh: "這份資料集是為機器學習準備的。")
        ]

        static let coreferences: [Coreference] = [
            Coreference(unitIndex: 5, wordIndex: 8, kind: "span", targetUnitIndex: 5, targetWordPositions: [3, 4, 5, 6],
                        targetText: "a subtle race condition",
                        summaryZh: "指前一個子句中編譯器標記出來的「隱微競態條件（a subtle race condition）」，正是這個問題讓發布流程中止。"),
            Coreference(unitIndex: 9, wordIndex: 6, kind: "span", targetUnitIndex: 6, targetWordPositions: [2, 3, 4, 5],
                        targetText: "the legacy caching layer",
                        summaryZh: "此處的 that（與 fragile component 合稱）指前文提到的「舊版快取層（the legacy caching layer）」。"),
            Coreference(unitIndex: 10, wordIndex: 12, kind: "clause", targetUnitIndex: 10, targetWordPositions: [4, 5, 6, 7, 8, 9, 10, 11],
                        targetText: "automated alerts had been muted for three weeks",
                        summaryZh: "指代前面整個事件：「自動告警已被靜音長達三週」這件事，導致復原時間延誤將近兩小時。"),
            Coreference(unitIndex: 16, wordIndex: 1, kind: "span", targetUnitIndex: 1, targetWordPositions: [7, 8, 9, 10],
                        targetText: "the zero-downtime migration protocol",
                        summaryZh: "回指文章開頭建立的「零停機遷移協議（the zero-downtime migration protocol）」及其後續落實的演練流程。")
        ]

        static var rawBody: String {
            units.dropFirst().map(\.en).joined(separator: " ")
        }
    }

    // MARK: - 測試文章 2：3-3 專有名詞全小寫、版本號與快取升版測試

    enum Phase33Article {
        static let title = "3-3 專有名詞全小寫、版本號與快取升版測試"

        static let units: [Unit] = [
            Unit(en: title, zh: "3-3 專有名詞全小寫、版本號與快取升版測試"),
            Unit(en: "Backend engineers run kubernetes behind nginx while storing state in sqlite and training models with pytorch.", zh: "後端工程師在 nginx 後方執行 kubernetes，同時以 sqlite 儲存狀態並用 pytorch 訓練模型。"),
            Unit(en: "Modern Transformer architectures scale smoothly, unlike an electrical transformer inside a substation.", zh: "現代 Transformer 架構能平順擴展，不同於變電所裡的電力變壓器。"),
            Unit(en: "Ordinary lowercase terms like docker, rust, and react stay normal words unless marked manually.", zh: "像 docker、rust 與 react 這類與一般英文撞名的小寫詞會維持一般單字，除非手動標記。"),
            Unit(en: "Product teams benchmark GPT-4o for Web3 assistants across 3 regions in 2026.", zh: "產品團隊於 2026 年在 3 個區域評測用於 Web3 助理的 GPT-4o。"),
            Unit(en: "This is Gemini Decision 1 that classifies technical terms without noisy trailing pairs.", zh: "這是 Gemini Decision 1，能分類技術術語且不會產生雜訊後向配對。"),
            Unit(en: "This is Gemini Decision 1, which truncates cleanly before punctuation while running in batches.", zh: "這是 Gemini Decision 1，能在分批執行時於標點符號前乾淨截斷。"),
            Unit(en: "Evaluators also compare Llama 3 and Claude 3.5 to verify full versioned highlighting and click selection.", zh: "評測人員也比較 Llama 3 與 Claude 3.5，以驗證完整版本號反白與整組點擊選取。")
        ]

        /// 3-3 預期經決策模型核准的專有名詞（用於假決策模型回應）。
        static let approvedProperNouns: [String] = [
            "kubernetes",
            "nginx",
            "sqlite",
            "pytorch",
            "Transformer",
            "GPT-4o",
            "Web3",
            "Gemini Decision 1",
            "Llama 3",
            "Claude 3.5"
        ]

        /// 預埋在 3-3 文章裡的舊版 `"3-2"` 片語快取（用來驗證 3-3 升版時不重呼叫片語 AI）。
        static let legacySeededPhrases: [Phrase] = []

        /// 預埋在 3-3 文章裡的舊版 `"3-2"` 代詞指代快取（對應第 6 句第 4 個英文單字 `which`：`This`(0) `is`(1) `Gemini`(2) `Decision`(3) `which`(4)）。
        static let legacySeededCoreference = Coreference(
            unitIndex: 6,
            wordIndex: 4,
            kind: "span",
            targetUnitIndex: 6,
            targetWordPositions: [2, 3],
            targetText: "Gemini Decision 1",
            summaryZh: "指前一個子句中的專有名詞模型「Gemini Decision 1」。"
        )

        static var rawBody: String {
            units.dropFirst().map(\.en).joined(separator: " ")
        }
    }

    // MARK: - 共用對照資料

    static let allUnits: [Unit] = Phase32Article.units + Phase33Article.units

    static let allPhrases: [Phrase] = Phase32Article.phrases + Phase33Article.legacySeededPhrases

    static let allApprovedProperNouns: [String] = ["Machine Learning"] + Phase33Article.approvedProperNouns

    static let properNounNotes: [String: String] = [
        "machine learning": "機器學習：透過資料訓練統計或類神經模型，讓系統從經驗中自動改進預測與決策能力的領域。",
        "kubernetes": "Kubernetes：開源容器編排平台，自動化部署、擴展與管理分散式容器化應用。",
        "nginx": "NGINX：高效能開源網頁伺服器與反向代理軟體，常用於負載平衡與流量轉發。",
        "sqlite": "SQLite：輕量級嵌入式關聯式資料庫引擎，將整個資料庫儲存在單一本機檔案中。",
        "pytorch": "PyTorch：廣泛用於深度學習研究與生產環境的開源張量運算與神經網路框架。",
        "transformer": "Transformer：以自注意力機制為核心的深度學習模型架構，為現代大型語言模型的基礎。",
        "gpt-4o": "GPT-4o：OpenAI 推出的多模態大型語言模型，支援文字、語音與視覺即時處理。",
        "web3": "Web3：以區塊鏈與去中心化協定為基礎的新一代網際網路應用生態概念。",
        "gemini decision 1": "Gemini Decision 1：專為快速二元判斷與候選詞分類設計的輕量級決策模型。",
        "llama 3": "Llama 3：Meta 推出的開源權重大型語言模型系列，支援本機與雲端推論。",
        "claude 3.5": "Claude 3.5：Anthropic 推出的大型語言模型版本，擅長程式碼、推理與長文理解。"
    ]

    // MARK: - Phase 6-2 字根庫與字根測驗測試套件

    enum Phase62RootLibrary {
        struct SeededWord: Sendable {
            let lemma: String
            let familiarity: String // "unknown" | "learning" | "mastered"
            let originRootAllomorphId: String? // nil 表示非字根庫來源
        }

        struct SeededProgress: Sendable {
            let allomorphId: String
            /// 0-based index of the farthest viewed card (`viewedCount = viewedIndex + 1`).
            let viewedIndex: Int
        }

        /// 涵蓋三種瀏覽進度狀態：
        /// - `ject`：看完常用區並多看 2 個不常用字（17 / 22，已解鎖測驗，動態範圍 17 字）
        /// - `port`：看完常用區（18 / 25，已解鎖測驗，搭配未完成暫存測驗）
        /// - `struct`：中途離開（8 / 13，學習中未解鎖，呈現續看橫幅「從第 9 個繼續看」）
        /// - `spect`：故意不寫入進度，維持「未開始」狀態
        static let browseProgresses: [SeededProgress] = [
            SeededProgress(allomorphId: "ject", viewedIndex: 16),
            SeededProgress(allomorphId: "port", viewedIndex: 17),
            SeededProgress(allomorphId: "struct", viewedIndex: 7)
        ]

        /// 涵蓋三級熟悉度、字根庫出處與保留既有文章出處對照；刻意保留部分常用字未收錄供測驗「全部都考／順手收錄」驗證。
        static let vocabWords: [SeededWord] = [
            // ject（字根庫出處，涵蓋已掌握錨點／不熟／不會）
            SeededWord(lemma: "project", familiarity: "mastered", originRootAllomorphId: "ject"),
            SeededWord(lemma: "subject", familiarity: "mastered", originRootAllomorphId: "ject"),
            SeededWord(lemma: "object", familiarity: "mastered", originRootAllomorphId: "ject"),
            SeededWord(lemma: "reject", familiarity: "mastered", originRootAllomorphId: "ject"),
            SeededWord(lemma: "objective", familiarity: "learning", originRootAllomorphId: "ject"),
            SeededWord(lemma: "injection", familiarity: "learning", originRootAllomorphId: "ject"),
            SeededWord(lemma: "trajectory", familiarity: "learning", originRootAllomorphId: "ject"),
            SeededWord(lemma: "conjecture", familiarity: "learning", originRootAllomorphId: "ject"),
            SeededWord(lemma: "projection", familiarity: "unknown", originRootAllomorphId: "ject"),
            SeededWord(lemma: "subjective", familiarity: "unknown", originRootAllomorphId: "ject"),
            SeededWord(lemma: "objection", familiarity: "unknown", originRootAllomorphId: "ject"),
            SeededWord(lemma: "projectile", familiarity: "unknown", originRootAllomorphId: "ject"),

            // port（字根庫出處，搭配未完成暫存字根測驗）
            SeededWord(lemma: "support", familiarity: "mastered", originRootAllomorphId: "port"),
            SeededWord(lemma: "important", familiarity: "mastered", originRootAllomorphId: "port"),
            SeededWord(lemma: "report", familiarity: "mastered", originRootAllomorphId: "port"),
            SeededWord(lemma: "transport", familiarity: "learning", originRootAllomorphId: "port"),
            SeededWord(lemma: "export", familiarity: "learning", originRootAllomorphId: "port"),
            SeededWord(lemma: "import", familiarity: "learning", originRootAllomorphId: "port"),
            SeededWord(lemma: "portable", familiarity: "unknown", originRootAllomorphId: "port"),
            SeededWord(lemma: "deportation", familiarity: "unknown", originRootAllomorphId: "port"),
            SeededWord(lemma: "portal", familiarity: "unknown", originRootAllomorphId: "port"),

            // struct（學習中字根）
            SeededWord(lemma: "structure", familiarity: "mastered", originRootAllomorphId: "struct"),
            SeededWord(lemma: "construction", familiarity: "mastered", originRootAllomorphId: "struct"),
            SeededWord(lemma: "infrastructure", familiarity: "learning", originRootAllomorphId: "struct"),
            SeededWord(lemma: "obstruction", familiarity: "unknown", originRootAllomorphId: "struct")
        ]

        /// 預埋今日已在每日字卡測驗考過的單字，用於驗證 `ject` 字根測驗雙向去重提示。
        static let dailyReviewedLemmasToday: [String] = ["reject"]

        /// 預埋一筆未完成的 `port` 字根測驗暫存進度，讓測驗首頁立即顯示「繼續測驗」卡片。
        static let pausedSessionAllomorphId = "port"
        static let pausedSessionSurfaceForm = "port"
        static let pausedSessionTotalCount = 9
        static let pausedSessionAnsweredCount = 3
        static let pausedSessionRemainingLemmas: [String] = [
            "transport", "export", "import", "portable", "deportation", "portal"
        ]
        static let pausedSessionWrongLemmas: [String] = ["portable"]
    }
}
