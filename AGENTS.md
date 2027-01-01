# Glossa — Repository Guidelines

- **品牌與語言**：正式名稱為 **Glossa**（`https://github.com/LeeMatthewCat/glossa`）。與使用者對話及 GitHub Issue 一律用淺顯中文，避免艱澀術語。
- **領域、規格與決策**：動手前先查 `GLOSSARY.md`、`docs/specs/`（功能現行活規格）與相關 `docs/adr/`（使用者口語「文檔」指 `docs/adr/`）。沿用詞彙表名詞；修改既有功能若尚無 `docs/specs/<feature>.md`，開工前先補建 baseline，完成後同步回寫；提案與既有規格或 ADR 衝突須明講理由，不可靜默覆寫。
- **測試家規**：改功能必補測試；測試檔須放 `ReadingCoreTests/` 或 `ReadingAppTests/` 標準分層子資料夾（`ArchitectureGuardTests` 守門）。預設測試不可連網、耗額度或彈密碼窗，網路走假攔截器；真實測試僅由 `READING_TEST_REAL_AI=1`、`READING_TEST_REAL_SYSTEM=1` 手動開啟，金鑰僅放 `.env.test.local`。
- **UI 原型（Elyx）**：視覺系統、共用元件與 `.scratch/{tokens,components}/` 匯入路徑見 `docs/specs/design-system.md`。修改既有畫面採 **Delta-only** 原則（原型標註 `[本次改動範圍]` 與 `[背景上下文／勿動]`，禁止依原型背景覆寫既有 `Sources/ReadingApp/Views/`）；底層視覺／共用元件改版後於 `sync-spec` 同步回寫。
- **階段收尾安裝**：完成一批／一階段實作並通過全套測試後，依序執行 `bash scripts/run-dev-sandbox.sh --no-open --install` 與 `bash scripts/package-mac-app.sh --install` 覆蓋 `/Applications/Glossa 開發沙盒.app` 與 `/Applications/Glossa.app`；原本已開啟者重啟刷新，未開啟者不主動打開。
- **分支合併**：不要用 PR 合併分支，直接於本機合併回 `main` 後推送。
