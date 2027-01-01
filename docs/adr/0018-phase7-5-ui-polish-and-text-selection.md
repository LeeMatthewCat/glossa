# ADR-0018：Phase 7-5 全 App UI 精修、自訂互動元件統一與跨模組文字選取複製

Status: accepted

## 決策與排除理由

現行視覺色票與共用元件規格以 `docs/specs/design-system.md`、`Sources/ReadingApp/`、`ThemePalette` 與 `Phase75*Tests` 為準。本紀錄保留不可翻案的產品與介面判斷：

- **以 Glossa 主題元件全面取代系統原生選單與 `.alert`**：消除三套主題下的原生外觀割裂；自訂 Popover 選單採無框 `15px` SF Symbols 與語意色，且單字庫詳情頁與閱讀區查詞抽屜共用同一套詞條選單規則；危險／確認操作統一改用 `GlossaConfirmModal`（點擊外部 `backdropScrim` 遮罩可取消）。
- **橫向分段控制統一滑動動畫，展開改採原地裁切高度**：全 App 膠囊／分段切換一律使用 `SlidingSegmentedControl`（`matchedGeometryEffect` 連續滑移，單字**熟悉度**保留柔和語意色）；查詞抽屜與整句翻譯改由 `CollapsibleDrawer` 原地裁切高度展開，根治文字重疊與收合跳動。
- **設定頁與測驗頁精簡定案**：外觀主題採純底色圓點（方案 A）、**詞素測驗** 0 到期按鈕採中性靜音樣式（方案 A）；**TTS 朗讀**移除「本機模型已就緒」橫幅與「刪除模型」，下載改為左至右確定型百分比進度條；AI 加入模型彈窗固定 `220px` 骨架屏防跳動；快捷鍵改為 4 大場景 2×2 分組。
- **全 App 原生文字選取與複製（不加額外複製鈕）**：五大模組靜態文字全面開啟 `.textSelection(.enabled)`（含查詞抽屜中文釋義與例句）；**聚焦句**與英文例句採「短按查詞＋按住拖曳反白 `⌘C`／自訂右鍵複製選單」共存方案，並於 `ThemePalette` 維護三主題高對比選取色票以區隔熟悉度螢光筆。
