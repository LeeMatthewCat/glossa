# Phase 6-2 規格：獨立字根庫、自主觸發字根測驗與跨頁脈絡跳轉

## Problem Statement

目前 Glossa 只能透過閱讀**文章**或手動查詢來接觸與收錄生字，使用者無法系統性地沿著**字根**批次認識同源詞族，也缺乏針對單一字根自主觸發的複習測驗。此外，在**單字庫**或**文章**閱讀頁看到**字根拆解**後，無法一鍵前往該字根脈絡探索再無縫返回原本的閱讀位置。

## Solution

新增獨立的**字根庫**分頁（6-2 階段不含**詞綴**），讓使用者先進入**字根主頁**掌握核心字義、統計數字與**同源變體**，再以滿版左右翻頁大字卡依詞頻瀏覽該字根的衍生詞（含行內詞素色塊切分、點擊詞素原地展開詳情抽屜、模型語意拆解翻譯與 `R` 鍵朗讀）。看完該字根全部常用字（動態切分、上限 25 字）後解鎖自主觸發的**字根測驗**，支援切換「僅考單字庫／全部都考」、未收錄單字翻面順手 3 階入庫定級（`reviewExtendedInitial`）、與每日**字卡測驗**當日雙向去重、中斷續考與跨午夜 1 小時緩衝，並以頂部脈絡返回條打通**單字庫**、**文章**閱讀頁、**字根庫**與**字根測驗**之間的雙向跳轉。

## Design Reference

- `.scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootHomeOverview` — **字根主頁**定案版面（統計卡「已解鎖測驗」旁直接提供「進入測驗 →」按鈕）。
- `.scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootCardBrowseB` — 滿版白底大字卡瀏覽（無右側目錄／錨點欄、行內詞素切分、模型語意翻譯、空心喇叭鈕、底部僅保留三段熟悉度）。
- `.scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootCardMorphemeDetail` — 點擊字卡上詞素後原地展開詳情抽屜的互動態。
- `.scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootHomeResume` — 讀到一半（例如 `10 / 15`）再次進入時的續看橫幅狀態。
- `.scratch/phase6-2-root-library-quiz/root-quiz-complete-flow.elyx#quizHomeWithRoots` — 測驗首頁新增「字根測驗」區塊（含未完成續考、已解鎖與灰態未解鎖）。
- `.scratch/phase6-2-root-library-quiz/root-quiz-complete-flow.elyx#quizCardFront` — **字根測驗**正面（出題範圍切換與純單字無劇透）。
- `.scratch/phase6-2-root-library-quiz/root-quiz-complete-flow.elyx#quizExitConfirm` — 未考完退出二次確認彈窗與跨午夜 +1 小時保護提示。
- `.scratch/phase6-2-root-library-quiz/root-quiz-complete-flow.elyx#quizCardBackCollected` — 已收錄詞條背面（字根拆解、已掌握同字根錨點、FSRS 雙鍵）。
- `.scratch/phase6-2-root-library-quiz/root-quiz-complete-flow.elyx#quizCardBackUncollected` — 未收錄單字背面（純練習雙鍵 + 順手 3 階入庫定級）。
- `.scratch/phase6-2-root-library-quiz/cross-page-navigation-flow.elyx` — 六張跨頁切換流程（`#vocabToRootSource`、`#rootFromVocab`、`#vocabFromRoot`、`#articleUncollectedSource`、`#rootFromArticle`、`#quizFromRoot`）。

（視覺尺寸、色彩與字級以 `.elyx` 為唯一真相；本文件僅記述資料、互動與邊界規則。）

## User Stories

1. As a learner, I want an independent **字根庫** tab in the sidebar (excluding **詞綴** in 6-2), so that I can explore vocabulary systematically by word root outside article reading.
2. As a learner, I want roots sorted by high-frequency derived word count by default, so that I start with the most productive roots.
3. As a learner, I want a **字根主頁** showing the root's core meaning, etymology origin, total word count, collected count, mastered count, **同源變體**, and reading progress, so that I understand the root before flipping cards.
4. As a learner, I want an `進入測驗 →` button right beside `已解鎖測驗` on the **字根主頁**, so that I can jump straight into **字根測驗** without extra scrolling.
5. As a learner, I want to click **同源變體** chips (e.g., `jac`, `jet` under `ject`) to switch between cognate root spellings, so that I can connect related word families.
6. As a learner, I want a clean, near-full-window word card without a right-side directory or anchor rail, so that I can focus on one word's structure and meaning at a time.
7. As a learner, I want the card headword segmented inline into clickable colored morpheme blocks (e.g., `de | ject | ed`), so that I see its structure at a glance without hunting for a footnote.
8. As a learner, I want clicking any morpheme block on the card to expand its detail drawer inline (and collapse it again), so that I can inspect prefixes/suffixes/roots without leaving the card.
9. As a learner, I want the card to display multi-POS definitions, inflections, model semantic bridge translation, and example sentences with a hollow outline speaker button, so that the learning card matches the depth of **單字庫**.
10. As a learner, I want to press the `R` key to play pronunciation on the browse card and quiz card, so that I can review hands-free.
11. As a learner, I want the bottom of the browse card to show only the clean 3-tier familiarity control (`不會 / 不熟 / 已掌握`) without extra collected-status text or shortcut hints, so that the card stays uncluttered.
12. As a learner, I want words under each root sorted by frequency with a dynamic common/uncommon boundary (capped at 25 common words), so that each root has a sensible unlocking threshold.
13. As a learner, I want **字根測驗** to remain locked until I finish browsing all common words of that root, so that I don't test myself on unseen core vocabulary.
14. As a learner, I want to see a resume banner (`從第 11 個繼續看` / `從頭複習`) on the **字根主頁** if I stopped mid-way through common words (e.g., `10 / 15`), so that I can pick up right where I left off.
15. As a learner, I want words I browse beyond the common boundary (e.g., up to word #17) to dynamically be included when I start **字根測驗** from **字根庫**, so that I get tested on everything I just studied.
16. As a learner, I want words first collected from **字根庫** to record their origin as that root (e.g., `字根庫 · ject`) and allow clicking the origin chip to jump back to that root, so that I remember where I first learned the word.
17. As a learner, I want existing words that were originally collected from an article or manually to preserve their first-encounter origin when I adjust their familiarity in **字根庫**, so that my history is never overwritten.
18. As a learner, I want the quiz home page to show a **字根測驗** section with unfinished resume cards, unlocked roots, and grayed-out locked roots, so that I can manage root quizzes alongside daily review and tag cramming.
19. As a learner, I want to toggle between `僅考已加入單字庫` and `全部都考` inside **字根測驗**, so that I can either drill my saved deck or also preview uncollected words.
20. As a learner, I want uncollected words in **字根測驗** to stay out of **單字庫** and FSRS by default, while offering a 3-tier quick-collect control (`+ 不會 / + 不熟 / + 已掌握`) on the card back that replaces the 2-button grade using `reviewExtendedInitial`, so that I can collect useful words in one click without double-rating or flooding today's due queue.
21. As a learner, I want words collected from **字根庫** to enter FSRS directly with no artificial 2-day cooldown, so that scoring and scheduling stay simple and consistent.
22. As a learner, I want same-day bidirectional deduplication between **字根測驗** and daily **字卡測驗**, so that I never review the same word twice in one day across modes.
23. As a learner, I want uncollected-due words already in **單字庫** to count as practice (not double-upgrade) if answered right in **字根測驗**, and drop back to `不會` if answered wrong, so that FSRS intervals aren't artificially inflated.
24. As a learner, I want quiz fronts to show only the word (no root-breakdown spoilers), and quiz backs to reveal **字根拆解** plus mastered same-root anchor words, so that recall relies on memory first and reinforces links second.
25. As a learner, I want daily **字卡測驗** sessions to space out same-root words (minimum 8–10 cards apart), so that consecutive cards don't accidentally cue each other.
26. As a learner, I want a confirmation dialog when exiting an unfinished **字根測驗**, preserving answered items in FSRS immediately and saving remaining questions until end of day, so that I never lose progress accidentally.
27. As a learner, I want a midnight `+1h` grace period (`max(end_of_day, exit_time + 1h)`) when exiting an unfinished **字根測驗** less than an hour before midnight (e.g., exiting at `23:49` preserves until `00:49`), so that late-night sessions aren't wiped at midnight.
28. As a learner, I want contextual top return bars across **單字庫** ↔ **字根庫**, **文章** reading view ↔ **字根庫** (even for uncollected words), and **字根庫** ↔ **字根測驗**, so that I can explore deeply and return cleanly to my exact prior spot.

## Implementation Decisions

- **Data & Persistence**: Extend local SQLite schema for root browsing progress (last read index, common word boundary snapshot, unlocked state), unfinished **字根測驗** sessions (remaining queue, scope toggle, `expiresAt` with midnight `+1h` grace), and first-encounter origin metadata (`root:<spelling>`) without overwriting existing article/manual origins.
- **Dynamic Common Boundary**: Compute each root's common/uncommon split from frequency ranking with an upper bound of 25 common words; never hardcode 15.
- **FSRS Integration & Deduplication**:
  - Reuse existing FSRS scheduling directly without a 2-day cooldown.
  - Record review date per word by actual local calendar day so midnight `+1h` grace completions deduplicate against the day they are actually answered.
  - Enforce same-day bidirectional dedup between **字根測驗** and daily **字卡測驗**.
  - Uncollected quick-collect on quiz back reuses `reviewExtendedInitial` (`不會` due tomorrow, `不熟` 1–3 days, `已掌握` 30 days) and replaces the 2-button practice grade for that card.
- **Navigation Stack**: Implement a lightweight contextual return stack supporting **單字庫** ↔ **字根庫**, **文章** ↔ **字根庫** (including uncollected lookup tray entries), and **字根庫** ↔ **字根測驗**, preserving scroll/filter/sentence position on return.
- **Keyboard & Audio**: Use the existing hollow `speaker.wave.2` SF Symbol / outline style and bind pronunciation to the **`R`** key (matching **單字庫**).

## Testing Decisions

- **External-behavior tests only**: Test public store/service/ViewModel seams in `ReadingCoreTests/` and `ReadingAppTests/` subdirectories (respecting `ArchitectureGuardTests`).
- **Key test cases**:
  - Dynamic common/uncommon boundary calculation (capped at 25) and quiz unlock gating.
  - Resume banner trigger at `10 / 15` and dynamic range `1..N` (`N >= commonCount`).
  - First-encounter origin preservation (root origin set on first collect; article/manual origin preserved on familiarity change).
  - Bidirectional same-day deduplication between **字根測驗** and daily **字卡測驗**, including not-due-word practice-only vs demote-on-wrong behavior.
  - Uncollected 3-tier quick-collect (`reviewExtendedInitial`) replacing the 2-button grade without duplicating review logs.
  - Midnight `+1h` grace calculation (`max(end_of_day, exit_time + 1h)`) and actual-calendar-day dedup on resumed completion.
  - Anti-clustering spacing (8–10 card gap) for same-root words inside a daily quiz session.
  - Contextual return bar state preservation across **單字庫**, **文章**, **字根庫**, and **字根測驗**.

## Out of Scope

- Including **詞綴** browsing in the **字根庫** tab (handled by Phase 6-1.5).
- Extending the new quiz card style, unfinished exit reminder, and midnight `+1h` grace period to daily **字卡測驗** and **標籤刷題** (tracked in `docs/ROADMAP.md` Section 3).
- Applying the Swiss Ink & Slate / Graphite Studio palette overhaul to `ThemePalette.swift` (tracked in `docs/ROADMAP.md` Section 4).

## Further Notes

- Implementation order decision: implement **Phase 6-1.5** first, then **Phase 6-2** (sequential, because 6-2's inline morpheme detail drawer reuses 6-1.5's affix detail drawer and data layer).
- Recorded ADRs: `docs/adr/0011-offline-word-root-pipeline.md`, `docs/adr/0012-root-library-and-root-quiz.md`.
