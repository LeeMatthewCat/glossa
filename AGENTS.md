# Glossa — Repository Guidelines

- **品牌與語言**：正式名稱為 **Glossa**（`https://github.com/LeeMatthewCat/glossa`）。與使用者對話及 GitHub Issue 一律用淺顯中文，避免艱澀術語。
- **領域與決策**：動手前先查 `GLOSSARY.md` 與相關 `docs/adr/`（使用者口語「文檔」指 `docs/adr/`）。沿用詞彙表名詞；提案與既有 ADR 衝突須明講理由，不可靜默覆寫。
- **測試家規**：改功能必補測試；測試檔須放 `ReadingCoreTests/` 或 `ReadingAppTests/` 分層子資料夾（`ArchitectureGuardTests` 守門）。預設測試不可連網、耗額度或彈密碼窗，網路走假攔截器；真實測試僅由 `READING_TEST_REAL_AI=1`、`READING_TEST_REAL_SYSTEM=1` 手動開啟，金鑰僅放 `.env.test.local`。
- **UI 原型（Elyx）**：新原型一律 `import` `.scratch/tokens/colors.elyx` 與 `.scratch/components/{app-shell,shared-controls}.elyx`，不重畫外框或共用元件；已上線畫面以 `Sources/ReadingApp/Views/` 為準，僅於底層視覺／共用元件改版完成後同步更新 `.scratch/tokens/` 與 `.scratch/components/`。
- **階段收尾安裝**：完成一批／一階段實作並通過全套測試後，依序執行 `bash scripts/run-dev-sandbox.sh --no-open --install` 與 `bash scripts/package-mac-app.sh --install` 覆蓋 `/Applications/Glossa 開發沙盒.app` 與 `/Applications/Glossa.app`；原本已開啟者重啟刷新，未開啟者不主動打開。
- **分支合併**：不要用 PR 的方式合併分支，直接於本機合併回 `main` 後推送。
