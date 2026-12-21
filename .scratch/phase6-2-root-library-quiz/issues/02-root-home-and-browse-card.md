# 02: 字根庫側邊欄分頁、字根主頁與滿版大字卡瀏覽

**What to build:** 在主視窗左側選單加入獨立**字根庫**分頁，點選字根先顯示**字根主頁**（核心字義、詞源、統計卡與「已解鎖測驗」旁的 `進入測驗 →` 按鈕、**同源變體**切換、未完成時的頂部續看橫幅），再進入無右側欄的滿版左右翻頁大字卡。字卡支援行內詞素色塊切分（點擊原地展開／收合 6-1.5 風格詞素詳情抽屜）、模型語意拆解翻譯、多詞性釋義、詞形變化、例句、空心喇叭鈕（快捷鍵 `R` 朗讀），以及底部純淨的「不會／不熟／已掌握」三段分級。

**Design reference:** `.scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootHomeOverview`, `.scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootCardBrowseB`, `.scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootCardMorphemeDetail`, `.scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootHomeResume`

**Blocked by:** 01: 字根庫資料查詢、動態常用分界與瀏覽進度持久化

**Status:** ready-for-agent

- [ ] 點進字根顯示**字根主頁**；若上次停在常用字中途（如 `10 / 15`），頂部顯示續看橫幅（`從第 11 個繼續看`／`從頭複習`）。
- [ ] **同源變體**膠囊可切換至對應拼法字根；已解鎖字根的統計卡直接提供 `進入測驗 →` 入口。
- [ ] 滿版大字卡不設右側目錄或錨點欄；主詞以行內詞素色塊呈現，點擊詞素可原地展開／收合詳情抽屜。
- [ ] 空心喇叭鈕與 `R` 鍵可朗讀單字與例句；底部僅顯示「不會／不熟／已掌握」三段分級（不顯示收錄狀態文字與快捷鍵提示）。
- [ ] 補上對應 ViewModel / UI 測試（放入 `ReadingAppTests/` 分類子資料夾）。
