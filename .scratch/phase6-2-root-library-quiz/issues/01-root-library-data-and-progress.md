# 01: 字根庫資料查詢、動態常用分界與瀏覽進度持久化

**What to build:** 建立獨立**字根庫**所需的資料查詢與進度儲存能力：依高頻衍生詞數排序列出同拼法字根（不含**詞綴**）、查詢**同源變體**與單字統計（收錄數、已在**單字庫**數、已掌握數），依詞頻動態劃分常用／不常用分界（上限 25 字），並保存每個字根的已瀏覽位置與解鎖狀態（只有看完所有常用字才標記為可測驗）。

**Design reference:** `.scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootHomeOverview`, `.scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootHomeResume`

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] 預設回傳高頻排序的字根清單（不含**詞綴**），並支援搜尋字根、意思或單字與依狀態篩選（全部／可測驗／學習中／未開始）。
- [ ] 每個字根依詞頻動態計算常用／不常用分界，常用字數不超過 25 字；正確統計總收錄數、已在**單字庫**數與已掌握數。
- [ ] 儲存並讀回瀏覽進度（例如 `10 / 15`），未看完常用字前保持「尚未解鎖測驗」，看完最後一個常用字即自動解鎖。
- [ ] 補上對應單元測試（放入 `ReadingCoreTests/` 分類子資料夾）。
