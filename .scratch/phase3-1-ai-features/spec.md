# 第三階段（3-1）：AI 閱讀輔助、專有名詞偵測與多供應商佇列規格書

**Status:** `ready-for-agent`
**Related ADR:** `docs/adr/0005-multi-provider-ai-fallback-and-offline-degradation.md`
**Domain Glossary:** `GLOSSARY.md`

## Problem Statement

前兩階段已完成離線逐句閱讀、離線詞典查詞與 FSRS 字卡測驗，但日常閱讀仍有四個體驗缺口：

- **整句翻譯偏生硬**：macOS 系統離線翻譯不看前後文，遇到長句、慣用語或領域術語常翻不準。
- **查詞需自行猜測詞義**：點開多義字時，離線詞典列出多個意思，學習者得自己比對目前這一句該取哪一個。
- **冷門詞／片語補全不足**：離線詞典查不到的詞靠系統字典或離線翻譯硬翻，常缺少詞性與清楚的繁中釋義。
- **專有名詞全靠手動標記**：閱讀新聞或技術文章時，須自己逐個手動標成**專有名詞**並寫筆記，且檢視同拼法一般詞條時看不到對應的專有名詞說明。

## Solution

在不破壞既有「零 AI 離線可用」體驗的前提下，加入一套不綁定單一廠商的多供應商 AI 調度引擎，並將四項閱讀輔助自然融入現有閱讀區、查詞區、單字庫與設定頁：

1. **設定頁多供應商優先佇列與動態模型探索**：支援 Google AI Studio（Gemini／Gemma／Gemini Decision 1）、OpenAI、Anthropic Claude、OpenRouter 與相容 OpenAI 本機／自訂端點；API Key 存於 macOS Keychain（絕不隨 `.sqlite` 備份匯出），點擊「讀取可用模型」即可動態取得模型清單與上下文上限，並由使用者自訂優先順序與選填 `RPM / TPM / RPD`。
2. **聚焦句語境整句翻譯**：按 `T` 於 0 秒先顯示系統離線翻譯＋轉圈動畫，AI 回傳後平滑替換並寫入本機 SQLite 快取，支援換下一個模型重翻。
3. **查詞區當句精準語境釋義**：點擊單字秒開離線詞典與系統快譯＋轉圈動畫，AI 回傳後於上方平滑顯示當句中文單字詞性（`名`／`動`／`形`／`副`）與繁中釋義並快取。
4. **離線詞典缺漏詞條按需補全**：僅在使用者主動點開缺漏詞條或其「其他詞性／關聯字」時，按需呼叫 AI 補齊釋義並存入本機快取。
5. **AI 輔助專有名詞偵測與單字庫雙向顯示**：開文時批次呼叫 1 次 `Gemini Decision 1` 辨識領域專有名詞（文章中以淡藍虛線底線標示）；讀到該**聚焦句**時自動收錄至**單字庫 → 專有名詞**（排除於**字卡測驗**外，測驗畫面不動）並即時生成繁中說明。檢視同拼法一般詞條時，於釋義列下方直接以**藍色 `專`** 對齊原本詞性列顯示該專有名詞說明。

## User Stories

1. As a reader, I want to enter API keys for Google AI Studio, OpenAI, Anthropic Claude, OpenRouter, or an OpenAI-compatible endpoint in Settings, so that I am never locked into one AI vendor.
2. As a reader, I want my API keys stored exclusively in macOS Keychain and excluded from `.sqlite` database backups, so that I can back up or share my study data without leaking credentials.
3. As a reader, I want to click "讀取可用模型" to dynamically fetch available models and their context limits from my provider (with a manual Model ID fallback), so that the app adapts automatically when providers add or retire models.
4. As a reader, I want immediate, clear Chinese feedback in Settings if the API key I entered is invalid when fetching models, so that I can fix it without losing my input.
5. As a reader, I want to reorder my configured models into a priority queue and optionally set per-model `RPM`, `TPM`, and `RPD` caps (blank = unlimited, with `RPD` resetting at Pacific Time midnight), so that I control cost and free-tier usage myself.
6. As a reader, I want rate-limited (`429`) models to enter a temporary cooldown and seamlessly fall back to the next model in my queue, so that my reading flow is never interrupted.
7. As a reader, I want a revoked or invalid API key discovered during reading to pause only that provider, immediately fall back to the next valid provider, or degrade quietly to offline mode with at most one non-intrusive toast notification per provider, so that I am not spammed with errors on every sentence.
8. As a reader, I want Settings to clearly mark any provider/model whose API key has become invalid, and automatically resume it once I update the key, so that I always know which key needs attention.
9. As a reader, I want pressing `T` (or clicking 翻譯) on a **聚焦句** to show macOS offline translation immediately at 0 ms with a loading indicator, and smoothly transition into the AI contextual translation once ready, so that I never stare at a blank box.
10. As a reader, I want AI translations to send only the article title, the current **聚焦句**, and 2 surrounding sentences on each side (auto-shrinking for smaller context windows) using the lowest thinking level, so that responses are fast and token-efficient.
11. As a reader, I want AI sentence translations cached in local SQLite, so that revisiting the same sentence loads instantly without spending quota again.
12. As a reader, I want a "換個模型重翻" action on AI translations and contextual word lookups, so that I can re-run with the next eligible model in my queue and overwrite the cache whenever a phrasing feels off.
13. As a reader, I want clicking a word in the article or title to open the offline dictionary immediately and smoothly update the top "當句語境" block with the exact single-character POS (`名`／`動`／`形`／`副`) and Traditional Chinese meaning for that sentence, so that I do not have to guess among polysemous senses.
14. As a reader, I want contextual word senses cached per `(article, focus_unit, lemma)`, so that checking the same word in the same sentence is instant on repeat lookups.
15. As a reader, I want words missing from the offline dictionary to be backfilled on demand by text AI only when I actively open them (or inspect their **其他詞性** / **關聯字**), and cached in `fallback_dictionary_cache`, so that the app never burns quota scanning my whole **單字庫** in the background.
16. As a reader, I want opening an article to run a single batched detection call (up to 1,000 locally pre-filtered candidates) via `Gemini Decision 1` (with an option in Settings to disable it), so that domain **專有名詞** are spotted automatically while person names and noise stay ignorable.
17. As a reader, I want all **專有名詞** in the article (AI-detected or manually marked) to share a consistent light-blue dashed underline, matching the visual language of **其他詞性** and **關聯字**.
18. As a reader, I want a detected **專有名詞** to be auto-collected into **單字庫 → 專有名詞** only when my **聚焦句** actually reaches that sentence, immediately generating and caching its Traditional Chinese explanation, so that unread parts of an article do not clutter my library.
19. As a reader, I want **專有名詞** to be excluded from **字卡測驗** (without changing any Quiz UI), so that daily FSRS review stays focused on learnable vocabulary.
20. As a reader, I want general words that share a spelling with a **專有名詞** (e.g., `transformer` and `Transformer`) to display the proper noun's explanation directly beneath the general definitions using a blue `專` POS label aligned with `名`／`動`／`形`／`副`, regardless of which entry was added first.
21. As a reader, I want a **專有名詞** detail page (and reader lookup view) to display its explanation cleanly under「釋義」without repeating the `專` label and allow seamless inline editing with auto-save, matching the calm editorial style of the rest of the app.
22. As a reader, I want every reading, lookup, pronunciation, and translation feature to continue working offline via local dictionary and macOS system translation when no AI is configured or when offline.

## Implementation Decisions

- **多供應商調度與金鑰隔離（依 ADR-0005）**：
  - 支援供應商：Google AI Studio（文字模型與 `Gemini Decision 1`）、OpenAI、Anthropic Claude、OpenRouter、相容 OpenAI 本機／自訂端點；**不實作 TypeSafe Jev**。
  - 設定頁「AI 模型」區塊**不放置外部額度限制網址**；所有 API Key 透過 `APIKeyStoring` 存入 macOS Keychain，資料庫匯出／匯入完全不碰金鑰。
  - 動態讀取模型清單（如 Gemini `GET /v1beta/models`、OpenAI 相容 `GET /v1/models`）取得可用模型 ID 與 `inputTokenLimit`，並保留手動輸入 Model ID。
  - 優先佇列支援排序與每模型選填 `RPM / TPM / RPD`（留空＝不設硬上限；本機累計並以太平洋時間 `00:00` 重置 `RPD`）。
  - 錯誤處理分流：
    - `429` 限流：該模型進入短暫冷卻並自動遞補佇列下一個可用模型。
    - `401 / 403 / API_KEY_INVALID`：在設定頁讀取模型時直接於欄位下方提示中文錯誤並保留輸入；在閱讀期間觸發時，將該供應商標記為「金鑰無效（暫停呼叫）」、跳過該供應商底下所有模型並遞補至下一個有效供應商；若全體無可用模型則安靜降級離線並顯示**單次**輕量 Toast（該供應商於更新金鑰前不重複提示）；更新金鑰後自動解除暫停。
- **上下文視窗與最低思考等級**：
  - 預設組裝「文章標題 ＋ 目前聚焦句 ＋ 前後各 2 句」，當模型上下文上限較小時自動縮減為前後 1 句或僅目標句；嚴禁將整篇文章塞入提示詞。
  - 思考等級（Thinking Level）統一鎖定為該模型支援的最低檔位（如 `minimal`／`low`），不另增設定開關。
- **本地 SQLite 快取與既有詞條模型擴充**：
  - 新增本機快取表保存：聚焦句 AI 翻譯快取（含來源模型，重翻時覆蓋）、當句查詞語境快取（鍵值 `(article_id, focus_index, lemma)`）、文章專有名詞偵測批次快取；離線詞典缺漏補全寫入既有 `fallback_dictionary_cache`。
  - 確保 **字卡測驗** 候選查詢在資料層排除 **專有名詞**，本次完全不修改測驗 UI。
- **UI 一致性定案（來自互動原型驗證）**：
  - 全 App 詞性維持單字繁中簡稱（`名`／`動`／`形`／`副`）。
  - 一般詞條與同拼法專有名詞雙向連結（順序無關）：檢視一般詞條時，在釋義列下方以**藍色 `專`** 對齊原本詞性列直接顯示專有名詞解釋；右側對照 chip 使用中性底色＋藍色圓點。
  - 專有名詞獨立詳情頁與查詞區：於「釋義」下方直接呈現無框行內可編輯、自動儲存的解釋文字，不重複顯示 `專`，也不使用突兀的藍色卡片外框。

## Testing Decisions

- **測試原則**：只驗證對外行為（服務回傳值、SQLite 狀態、降級行為與 AppState 狀態轉換），不鎖死內部實作細節或私有 helper。
- **沿用既有高層接縫**：
  - `ReadingService`＋暫存 SQLite 資料庫（比照 `ReadingCoreTests`、`QuizTests`、`VocabTagsAndCramTests`）。
  - `AppState`（比照 `Phase25HighlightAndVocabTests`、`VocabTagsAndCramAppStateTests`）。
  - `SentenceTranslating`、`SystemDictionaryLookingUp`（驗證零 AI 離線降級）。
- **新增 3 個最薄外部邊界接縫**：
  1. `AIHTTPTransport`（比照 `WebContentFetching`，只模擬 `URLRequest -> (Data, HTTPURLResponse)`，讓供應商編解碼、動態拉模型、佇列遞補、`429` 冷卻、無效 Key 暫停與上下文組裝皆以真實邏輯測試）。
  2. `APIKeyStoring`（測試時改為記憶體實作，不碰本機 Keychain，並驗證 `.sqlite` 備份絕不外洩金鑰）。
  3. `now: () -> Date` 時鐘注入（比照 `FSRSEngine` 測試，確定性驗證 RPM 視窗、`429` 冷卻到期與太平洋時間午夜 RPD 歸零）。

## Out of Scope

- TypeSafe Jev 供應商與決策模型串接
- 設定頁外部額度限制連結
- 字卡測驗畫面改動
- 文法拆解與**文法地圖／文法點**系統
- Gemini 4 Live／Live Translate 即時語音與口說功能
- Antigravity 模型串接
- 整篇文章重點摘要
- Google Cloud 傳統翻譯 API 串接

## Further Notes

- 已驗證互動原型位於 `.scratch/phase3-1-ai-features/`（`ui-prototype.html`、`prototype.css`、`prototype.js`），可作為實作時的視覺與互動對照參考。
