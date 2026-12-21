# 05: 未收錄單字順手 3 階入庫定級、退出二次確認與跨午夜 1 小時緩衝

**What to build:** 補齊**字根測驗**的兩項關鍵體驗：
1. 未收錄單字翻面後除純練習雙鍵（不進 FSRS）外，提供 3 階順手入庫定級按鈕（`+ 不會 / + 不熟 / + 已掌握`），點選即取代當題評分並套用 `reviewExtendedInitial`（出處記為該字根）。
2. 未考完按返回時跳出二次確認彈窗；確認退出後，已作答題目即時寫入 FSRS，剩餘題目保留至當日結束；若退出時間距午夜不足 1 小時，自動延長保留至 `退出時間 + 1 小時`（例如 `23:49 → 00:49`），延長期內補考依實際作答日曆日計算去重。

**Design reference:** `.scratch/phase6-2-root-library-quiz/root-quiz-complete-flow.elyx#quizExitConfirm`, `.scratch/phase6-2-root-library-quiz/root-quiz-complete-flow.elyx#quizCardBackUncollected`

**Blocked by:** 04: 測驗首頁字根測驗區塊、直接 FSRS 與當日雙向去重

**Status:** ready-for-agent

- [ ] 未收錄單字點選純練習「不會／會」不會加入**單字庫**或寫入 FSRS。
- [ ] 點選「+ 不會／+ 不熟／+ 已掌握」即加入**單字庫**（首次出處記為 `字根庫 · <root>`）、直接套用 `reviewExtendedInitial` 並結束該題（無重複評分）。
- [ ] 未考完按返回必彈二次確認彈窗；確認後已作答題目即時生效，測驗首頁可接續剩餘題目。
- [ ] `23:49` 退出時保留期限正確計算為 `00:49`（`max(當日結束, 退出時間 + 1 小時)`），且延長期內補考依實際作答日曆日記錄去重。
- [ ] 補上 `reviewExtendedInitial` 單題取代評分與跨午夜時間邊界測試（使用可注入時鐘，不依賴真實系統時間）。
