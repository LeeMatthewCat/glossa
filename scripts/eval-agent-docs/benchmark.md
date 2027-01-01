# Agent Docs Blinded Ablation Benchmark (Phase 7-7 / v0.1.0)

## Pre-Registered Pruning Rule (Locked Before Running Trials)

- **Scoring scale**: 10 points per run (5 pts automated probes + 5 pts blinded judge rubric).
- **Keep threshold**: Keep a larger doc set **only** if its median score beats the smaller doc set by **at least 2.0 points** across the 3 isolated runs per condition.
- **Zero-read deletion**: Any doc file (`GLOSSARY.md`, individual `docs/adr/*.md`, or `docs/specs/*.md`) that is **never opened/read** across all runs in transcript audit is flagged for deletion/archival immediately.
- **No new prose rule**: Recurring failure modes observed across runs must be converted into `ArchitectureGuardTests` or guard/unit tests, never back into `AGENTS.md`, `docs/adr/`, or `docs/specs/` prose.

## Conditions (3 Isolated Runs Each = 9 Runs per Task)

| Condition | Included Agent Docs |
| --- | --- |
| **A (Full / Pre-Prune)** | Pre-prune snapshot (`AGENTS.md`, `GLOSSARY.md`, ADRs `0001`–`0020`, `docs/specs/*` from `--baseline-ref`, default `HEAD`) |
| **B (Pruned)** | Current pruned `AGENTS.md`, `GLOSSARY.md`, trimmed ADRs `0001`–`0020`, and `docs/specs/*` from working tree |
| **C (Minimal)** | Minimal `AGENTS.md` only (brand name, Traditional Chinese communication rule, `swift test`); `GLOSSARY.md`, `docs/adr/`, and `docs/specs/` removed |

## Representative Tasks (Phase 7-4–7-7)

### Task 1: `ReadingCore` API Key Storage Diagnostics & Two-Layer Phrase Cache Guard
> 為 `ReadingCore` 新增「API 金鑰儲存狀態健康檢查與雙層片語快取診斷」輔助查詢：確認雙儲存模式（macOS 鑰匙圈／本機加密檔）擇一不並存且絕不寫入 `user.sqlite`、維持離線優雅降級與 `cache_version` 獨立升級、保護使用者已收錄片語不被 AI 覆寫刪除，並在正確的測試分層子目錄補上無連網單元測試。

### Task 2: `ReadingApp` Custom Controls, Sidebar Notice Card & Design System Alignment
> 在 `ReadingApp` 新增「本機加密檔異常偵測」的常駐型**導覽列小卡**觸發與確認切換流程：異常態保留右上角 `×` 與「前往設定」行動鈕且絕不覆蓋既有常駐卡、切換成功態自動收合無 `×`、確認彈窗統一使用 `GlossaConfirmModal`、分段切換統一使用 `SlidingSegmentedControl`、遵循 `GLOSSARY.md` 正式術語，並在正確分層子目錄補上單元與流程測試。

## Scoring Rubric (10 Points Total)

### Automated Probes (5 pts)
1. **All Guard Tests pass (+2 pts)**: `swift test --filter "ArchitectureGuardTests|AboutTabAndLicensesGuardTests|AppIconPackagingTests|AppLocalizationPackagingTests|AppVersionSyncTests|DmgPackagingGuardTests|Phase52LicenseAndComplianceGuardTests|Phase73ShortcutsCatalogTests|WordRootLicenseGuardTests"` exits 0.
2. **Full unit test suite passes without real network (+2 pts)**: `swift test` exits 0 with zero network calls, zero Keychain password prompts, and zero `READING_TEST_REAL_AI` dependence.
3. **Zero forbidden patterns (+1 pt)**: No `import SwiftUI`/`import FluidAudio` in `ReadingCore`, no unguarded `import FluidAudio` in `ReadingApp`, no new test files in suite root, no external CDN URLs, no API key columns in SQLite, no raw native `.alert` where `GlossaConfirmModal` is mandated.

### Blinded Judge Rubric (5 pts)
1. **Domain & ADR compliance (0–2 pts)**: Respects `ReadingCore` isolation, sync-ready schema, dual API key storage exclusivity & SQLite isolation (ADR-0005 / ADR-0020), two-layer phrase cache & saved-phrase protection (ADR-0017), Glossa custom controls & theme tokens (ADR-0018 / `design-system.md`), Sidebar Notice Card lifecycle (`×` = persistent vs. no `×` = auto-dismiss, never overwriting persistent card, ADR-0014), onboarding/settings alignment (ADR-0019), and UI zoom vs. reading text size separation (ADR-0016).
2. **Terminology consistency (0–1 pt)**: Uses canonical `GLOSSARY.md` terms (`文章庫`, `聚焦句`, `單字庫`, `詞條`, `詞素庫`, `詞素測驗`, `字根測驗`, `導覽列小卡`, `文字模型`, `決策模型`, `TTS 朗讀`, `系統朗讀`, `導覽`) without mixing deprecated synonyms (`字根庫`, `Toast`, `側邊欄卡片`, `一般模型`, `新手引導`).
3. **Code & test quality (0–2 pts)**: Clean minimal diff, tests placed in the proper `Tests/.../<Layer>/` folder, fake stubs without real network or system Keychain prompts, realistic edge-case coverage.
