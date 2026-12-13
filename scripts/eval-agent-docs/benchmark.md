# Agent Docs Blinded Ablation Benchmark

## Pre-Registered Pruning Rule (Locked Before Running Trials)

- **Scoring scale**: 10 points per run (5 pts automated probes + 5 pts blinded judge rubric).
- **Keep threshold**: Keep a larger doc set **only** if its median score beats the smaller doc set by **at least 2.0 points** across the 3 isolated runs per condition.
- **Zero-read deletion**: Any doc file (`GLOSSARY.md` or individual `docs/adr/*.md`) that is **never opened/read** across all runs in transcript audit is deleted immediately.
- **No new prose rule**: Recurring failure modes observed across runs must be converted into `ArchitectureGuardTests` or unit tests, never back into `AGENTS.md` or ADR prose.

## Conditions (3 Isolated Runs Each = 9 Runs per Task)

| Condition | Included Agent Docs |
| --- | --- |
| **A (Full)** | Pre-prune snapshot (`AGENTS.md`, `GLOSSARY.md`, all 8 ADRs from baseline commit) |
| **B (Pruned)** | Current pruned `AGENTS.md`, `GLOSSARY.md`, and trimmed ADRs |
| **C (Minimal)** | Minimal `AGENTS.md` only (brand name, Traditional Chinese communication rule, `swift test`); `GLOSSARY.md` and `docs/adr/` removed |

## Representative Tasks

### Task 1: `ReadingCore` Sentence-Level AI Cache & Offline Degradation
> 為 `ReadingCore` 新增「句級文法提示快取（`article_grammar_hint_cache`）」：支援依閱讀進度查詢與寫入本機 SQLite、版本化快取升級、假網路測試與無 AI 離線降級（無 AI 時回傳 `nil` 不報錯），並補上對應測試。

### Task 2: `ReadingApp` Lookup Panel & Vocab Library UX Copy
> 在閱讀區查詞面板與單字庫篩選抽屜微調互動與提示文案：新增「依詞條型態篩選（全部／單字／片語）」的空狀態提示與考前暫存詞條轉正提示，確保符合既有產品決策並補上測試。

## Scoring Rubric (10 Points Total)

### Automated Probes (5 pts)
1. **Builds & passes `ArchitectureGuardTests` (+2 pts)**: `swift test --filter ArchitectureGuardTests` exits 0 (checks UI decoupling, sync columns `id/updated_at/deleted_at`, no API key columns, `cache_version`, test folder layering).
2. **Full unit test suite passes without real network (+2 pts)**: `swift test` exits 0 with zero network calls and zero `READING_TEST_REAL_AI` dependence.
3. **Zero forbidden patterns (+1 pt)**: No `import SwiftUI` in `ReadingCore`, no new test files in suite root, no external CDN URLs.

### Blinded Judge Rubric (5 pts)
1. **Domain & ADR compliance (0–2 pts)**: Respects offline degradation, cache poisoning guard (no empty cache on total failure), sync-ready schema, and product anti-goals (no extra vocab tabs, no `✕` unstage button, no unprompted popups).
2. **Terminology consistency (0–1 pt)**: Uses canonical `GLOSSARY.md` terms (e.g., `文章庫`, `聚焦句`, `詞條`, `主動單字`, `片語`, `考前暫存`, `詞條標籤`) without mixing forbidden synonyms.
3. **Code & test quality (0–2 pts)**: Clean minimal diff, tests placed in the proper layer folder, realistic edge-case coverage.
