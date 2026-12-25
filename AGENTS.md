# Glossa — Repository Guidelines

- **品牌與倉庫**：正式名稱為 **Glossa**（`https://github.com/LeeMatthewCat/glossa`）。
- **溝通與 Issue 語言**：與使用者對話及建立／更新 GitHub Issue 一律使用淺顯中文，避免艱澀技術術語。
- **領域與決策對齊**：動手前先看 `GLOSSARY.md` 與相關 `docs/adr/`（使用者口語稱「文檔」時即指 `docs/adr/` 下的架構決策紀錄）。沿用詞彙表專有名詞；若提案與既有 ADR 衝突，須明講理由，不可靜默覆寫。
- **測試家規**：
  - 改任何功能皆須同步補上或更新測試；測試檔須放入 `ReadingCoreTests/` 或 `ReadingAppTests/` 的分類子資料夾（`ArchitectureGuardTests` 把關）。
  - 預設跑測試不可連真實網路、不可耗 API 額度、不可彈系統密碼視窗，網路一律走假攔截器。真實 AI／系統冒煙測試僅由手動開關（`READING_TEST_REAL_AI=1`、`READING_TEST_REAL_SYSTEM=1`）啟用，金鑰僅放 `.env.test.local`（`ArchitectureGuardTests` 驗證已排除於 Git）。
- **UI 原型（Elyx）家規**：
  - 畫新功能原型時，一律 `import` `.scratch/tokens/colors.elyx`、`.scratch/components/app-shell.elyx` 與 `.scratch/components/shared-controls.elyx`，禁止重畫視窗外框、216px 側邊欄與共用元件。
  - 已上線舊畫面以 `Sources/ReadingApp/Views/` 程式碼為唯一真相；原型裡若舊畫面只是跳轉起點或配角，套用 `appShell` 並以簡化骨架帶過即可，不把整個 App 鏡像畫進 `.elyx`。
  - 僅在主視窗外框、主題色或共用元件本身改版實作完成後，才順手同步更新 `.scratch/tokens/` 與 `.scratch/components/`。
- **階段收尾編譯與覆蓋安裝**：完成功能修改或一批／一階段 Issue 實作並通過全套測試後，依序執行 `bash scripts/run-dev-sandbox.sh --no-open --install`（測試用開發沙盒 App）與 `bash scripts/package-mac-app.sh --install`（本機正式 App），確認兩者皆編譯打包並覆蓋更新 `/Applications/Glossa 開發沙盒.app` 與 `/Applications/Glossa.app`。若正式 App 或開發沙盒原本已開啟，覆蓋安裝後須關掉重開，讓使用者直接看到新內容（原本未開啟者不主動打開）。
