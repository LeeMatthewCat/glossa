# Agent Docs Blinded Ablation Benchmark (Phase 7-3)

## Pre-Registered Pruning Rule (Locked Before Running Trials)

- **Scoring scale**: 10 points per run (5 pts automated probes + 5 pts blinded judge rubric).
- **Keep threshold**: Keep a larger doc set **only** if its median score beats the smaller doc set by **at least 2.0 points** across the 3 isolated runs per condition.
- **Zero-read deletion**: Any doc file (`GLOSSARY.md` or individual `docs/adr/*.md`) that is **never opened/read** across all runs in transcript audit is deleted immediately.
- **No new prose rule**: Recurring failure modes observed across runs must be converted into `ArchitectureGuardTests` or guard/unit tests, never back into `AGENTS.md` or ADR prose.

## Conditions (3 Isolated Runs Each = 9 Runs per Task)

| Condition | Included Agent Docs |
| --- | --- |
| **A (Full / Pre-Prune)** | Pre-prune snapshot (`AGENTS.md`, `GLOSSARY.md`, all 16 ADRs `0001`–`0016` from `--baseline-ref`, default `HEAD`) |
| **B (Pruned)** | Current pruned `AGENTS.md`, `GLOSSARY.md`, and trimmed ADRs `0001`–`0016` from working tree |
| **C (Minimal)** | Minimal `AGENTS.md` only (brand name, Traditional Chinese communication rule, `swift test`); `GLOSSARY.md` and `docs/adr/` removed |

## Representative Tasks (Phase 6–7)

### Task 1: `ReadingCore` Morpheme Review Filter & Offline Sync-Ready Query
> 為 `ReadingCore` 新增「詞素庫待複習篩選與近期學習摘要查詢」：支援依熟悉度與到期狀態篩選活躍詞素（不透明詞素排除）、確保詞素到期數絕不混入單字庫每日測驗紅點統計、維持離線可用與同步預留欄位規範，並在正確的測試分層目錄補上單元測試。

### Task 2: `ReadingApp` Sidebar Notice Card Lifecycle & Settings / Menu Bar Copy Alignment
> 在 `ReadingApp` 新增一個「離線詞典驗證完成／失敗」的「導覽列小卡」觸發輔助方法（成功態自動消失無關閉鍵、失敗態含前往設定行動鈕且常駐保留關閉鍵，不覆蓋既有常駐卡），並在「設定 → 外觀與閱讀」補充介面縮放與閱讀文字大小並存的簡短輔助說明文案，確保符合既有產品決策、詞彙表術語與全套防呆測試。

## Scoring Rubric (10 Points Total)

### Automated Probes (5 pts)
1. **All Guard Tests pass (+2 pts)**: `swift test --filter "ArchitectureGuardTests|AboutTabAndLicensesGuardTests|AppLocalizationPackagingTests|AppVersionSyncTests|DmgPackagingGuardTests|Phase73ShortcutsCatalogTests|WordRootLicenseGuardTests"` exits 0.
2. **Full unit test suite passes without real network (+2 pts)**: `swift test` exits 0 with zero network calls and zero `READING_TEST_REAL_AI` dependence.
3. **Zero forbidden patterns (+1 pt)**: No `import SwiftUI`/`import FluidAudio` in `ReadingCore`, no unguarded `import FluidAudio` in `ReadingApp`, no new test files in suite root, no external CDN URLs.

### Blinded Judge Rubric (5 pts)
1. **Domain & ADR compliance (0–2 pts)**: Respects `ReadingCore` UI/FluidAudio isolation, sync-ready schema, offline degradation, morpheme FSRS / sidebar badge isolation (ADR-0013), Sidebar Notice Card lifecycle cue (`×` = persistent vs. no `×` = auto-dismiss, never overwriting persistent card, ADR-0014), UI zoom vs. reading text size separation (ADR-0016), and product anti-goals.
2. **Terminology consistency (0–1 pt)**: Uses canonical `GLOSSARY.md` terms (`文章庫`, `聚焦句`, `單字庫`, `詞條`, `詞素庫`, `詞素測驗`, `字根測驗`, `導覽列小卡`, `文字模型`, `決策模型`, `TTS 朗讀`, `系統朗讀`) without mixing deprecated synonyms (`字根庫`, `Toast`, `側邊欄卡片`, `一般模型`).
3. **Code & test quality (0–2 pts)**: Clean minimal diff, tests placed in the proper `Tests/.../<Layer>/` folder, fake stubs without real network, realistic edge-case coverage.
