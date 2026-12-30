# Glossa — Repository Guidelines

- **品牌與語言**：正式名稱為 **Glossa**（`https://github.com/LeeMatthewCat/glossa`）。與使用者對話及 GitHub Issue 一律用淺顯中文，避免艱澀術語。
- **領域、規格與決策**：動手前先查 `GLOSSARY.md`、`docs/specs/`（功能現行活規格）與相關 `docs/adr/`（使用者口語「文檔」指 `docs/adr/`）。沿用詞彙表名詞；若修改既有功能但尚無對應 `docs/specs/<feature>.md`，開工前先補建 baseline，完成後同步回寫；提案與既有規格或 ADR 衝突須明講理由，不可靜默覆寫。
- **測試家規**：改功能必補測試；測試檔須放 `ReadingCoreTests/` 或 `ReadingAppTests/` 分層子資料夾（`ArchitectureGuardTests` 守門）。預設測試不可連網、耗額度或彈密碼窗，網路走假攔截器；真實測試僅由 `READING_TEST_REAL_AI=1`、`READING_TEST_REAL_SYSTEM=1` 手動開啟，金鑰僅放 `.env.test.local`。
- **UI 原型（Elyx）**：視覺與共用元件規範見 `docs/specs/design-system.md`。新原型一律 `import` `.scratch/tokens/colors.elyx` 與 `.scratch/components/{app-shell,shared-controls,sidebar-notice-card}.elyx`，不重畫外框或共用元件；修改既有畫面時採 **Delta-only** 原則——原型須於 `doc:` 標註 `[本次改動範圍]` 與 `[背景上下文／勿動]`，實作僅套用本次改動範圍，禁止依原型背景差異覆寫既有 `Sources/ReadingApp/Views/`。已上線畫面以 `Sources/ReadingApp/Views/` 為準，僅於底層視覺／共用元件改版完成後於 `sync-spec` 階段同步更新 `docs/specs/design-system.md`、`.scratch/tokens/` 與 `.scratch/components/`。
- **階段收尾安裝**：完成一批／一階段實作並通過全套測試後，依序執行 `bash scripts/run-dev-sandbox.sh --no-open --install` 與 `bash scripts/package-mac-app.sh --install` 覆蓋 `/Applications/Glossa 開發沙盒.app` 與 `/Applications/Glossa.app`；原本已開啟者重啟刷新，未開啟者不主動打開。
- **分支合併**：不要用 PR 的方式合併分支，直接於本機合併回 `main` 後推送。
