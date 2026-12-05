# Repository Guidelines

## 溝通與語言規範

- 與使用者的對話內容要盡可能簡單、好懂，避免使用過多艱澀的技術術語。
- 建立或更新的 Issue（包含規格與票據內容）一律使用中文撰寫，並同樣保持淺顯易懂、避免過高的技術門檻。

## Agent skills

### Issue tracker

Issues and specs live as local markdown files under `.scratch/<feature>/` (written in Chinese, plain language). See `docs/agents/issue-tracker.md`.

### Triage labels

Uses the five default triage labels (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout (`GLOSSARY.md` and `docs/adr/` at the repo root). See `docs/agents/domain.md`.

## UI 截圖測試規範

- 互動邏輯、快捷鍵、篩選筆數、FSRS 排程與版面座標一律以無頭 `XCTest` 斷言驗證。
- UI 視覺截圖測試（Visual Capture）只針對本次異動的關鍵畫面與狀態，以 `@1x` 解析度將 PNG 存到本機 `.scratch/visual-checks/`（不進 git），供使用者自行開啟檢查。
- **除非使用者明確要求查看某張截圖或某個畫面部件，否則 Agent 不可主動讀取這些產出的圖片檔**，只需回報已生成的本機檔案路徑即可，以節省 token。

