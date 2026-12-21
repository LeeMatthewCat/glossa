# 04: 測驗首頁字根測驗區塊、直接 FSRS 與當日雙向去重

**What to build:** 在測驗首頁新增「**字根測驗**」區塊（顯示已解鎖字根、灰態未解鎖字根與未完成續考卡片），支援從字根庫（帶入已瀏覽的 `1..N` 範圍，`N >= 常用字數`）或測驗首頁開考。**字根測驗**直接沿用 FSRS（不設 2 天冷卻期），支援切換「僅考已加入單字庫／全部都考」，並與每日**字卡測驗**維持當日雙向去重；未到期詞條答對僅算練習不重複升級，答錯退回「不會」。

**Design reference:** `.scratch/phase6-2-root-library-quiz/root-quiz-complete-flow.elyx#quizHomeWithRoots`, `.scratch/phase6-2-root-library-quiz/root-quiz-complete-flow.elyx#quizCardFront`, `.scratch/phase6-2-root-library-quiz/root-quiz-complete-flow.elyx#quizCardBackCollected`

**Blocked by:** 01: 字根庫資料查詢、動態常用分界與瀏覽進度持久化, 02: 字根庫側邊欄分頁、字根主頁與滿版大字卡瀏覽

**Status:** ready-for-agent

- [ ] 測驗首頁依狀態呈現未完成續考、已解鎖可開考、未解鎖灰態提示（點擊可導向**字根庫**）。
- [ ] 測驗內可切換「僅考已加入單字庫／全部都考」；從**字根庫**瀏覽至第 N 字開考時預設涵蓋前 N 字。
- [ ] 同一日內在**字根測驗**考過的詞條不再出現於每日**字卡測驗**，反之亦然（雙向去重）。
- [ ] 已收錄且未到期的詞條在**字根測驗**答對不重複升級、答錯退回「不會」；所有新字直接進 FSRS 無冷卻期。
- [ ] 補上出題範圍、雙向去重與未到期防重複升級測試。
