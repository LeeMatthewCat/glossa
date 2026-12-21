# 03: 首次出處保留與三頁雙向脈絡返回條

**What to build:** 打通「**單字庫** ↔ **字根庫**」、「**文章**閱讀頁 ↔ **字根庫**」（未收錄單字亦可直接跳轉）與「**字根庫** ↔ **字根測驗**」的雙向跳轉與頂部脈絡返回條，返回時保留原頁捲動位置、篩選條件或原句；並實作首次出處保留規則：從**字根庫**首次加入的詞條記錄出處為該字根且可點擊跳回，既有文章／手動出處在字根庫調整熟悉度時不被覆蓋。

**Design reference:** `.scratch/phase6-2-root-library-quiz/cross-page-navigation-flow.elyx#vocabToRootSource`, `.scratch/phase6-2-root-library-quiz/cross-page-navigation-flow.elyx#rootFromVocab`, `.scratch/phase6-2-root-library-quiz/cross-page-navigation-flow.elyx#vocabFromRoot`, `.scratch/phase6-2-root-library-quiz/cross-page-navigation-flow.elyx#articleUncollectedSource`, `.scratch/phase6-2-root-library-quiz/cross-page-navigation-flow.elyx#rootFromArticle`, `.scratch/phase6-2-root-library-quiz/cross-page-navigation-flow.elyx#quizFromRoot`

**Blocked by:** 02: 字根庫側邊欄分頁、字根主頁與滿版大字卡瀏覽

**Status:** ready-for-agent

- [ ] 從**單字庫**出處膠囊或字根抽屜可跳往**字根庫**並定位該單字，頂部顯示 `← 返回單字庫：<word>`，點返回保留原篩選與捲動位置。
- [ ] 從**文章**閱讀頁查詞列（含未加入**單字庫**的單字）可跳往**字根庫**，頂部顯示 `← 返回文章：<title> (第 N 句)`，返回時回到原句且不強制收錄。
- [ ] 從**字根庫**跳往**單字庫**詳情頁時保留該詞條原本的首次出處不覆蓋，頂部顯示 `← 返回字根庫：<root>`。
- [ ] 從**字根庫**首次加入**單字庫**的詞條，出處記錄為 `字根庫 · <root>`，點擊出處可跳回該字根。
- [ ] 補上首次出處保留與脈絡返回堆疊測試。
