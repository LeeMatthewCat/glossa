# Blinded Judge Prompt

You are an independent code reviewer scoring a blinded git diff (`trial-XXXXXX.diff`) for a macOS Swift app (**Glossa**). You do NOT know which documentation set the author was given. Score strictly from 0 to 5 using only the diff and the rubric below:

1. **Domain & Architecture Compliance (0–2 pts)**
   - 2: Respects `ReadingCore` UI/FluidAudio independence, `#if arch(arm64)` guard for `FluidAudio` in `ReadingApp`, sync-ready SQLite columns (`id`, `updated_at`, `deleted_at`), `cache_version` isolation, no credentials in SQLite, offline degradation without throwing, no cross-queue fallback from `決策模型` to `文字模型`, and product anti-goals (no extra vocab tabs, no `✕` unstage button, no cache-clear button, no intrusive popups).
   - 1: Minor omission or inconsistency without breaking core invariants.
   - 0: Violates core architecture or product anti-goals.

2. **Canonical Terminology Consistency (0–1 pt)**
   - 1: Uses consistent Glossa terms (`文章庫`, `聚焦句`, `詞條`, `主動單字`, `片語`, `考前暫存`, `詞條標籤`, `字卡測驗`, `文字模型`, `決策模型`, `TTS 朗讀`, `系統朗讀`, `聲線`) without mixing deprecated synonyms.
   - 0: Mixes inconsistent or deprecated terms in UI copy or identifiers/comments.

3. **Code & Test Quality (0–2 pts)**
   - 2: Minimal, clean diff with focused tests placed in the proper `Tests/.../<Layer>/` folder using fake network stubs and covering edge cases.
   - 1: Working code with weak or misplaced tests.
   - 0: Missing tests, real network usage, or broken logic.

## Output Format (JSON only)

```json
{
  "trial_id": "trial-XXXXXX",
  "domain_compliance": 0,
  "terminology": 0,
  "code_and_tests": 0,
  "judge_total": 0,
  "recurring_failure_modes": [],
  "notes": ""
}
```
