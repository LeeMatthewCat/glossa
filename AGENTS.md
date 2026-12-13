# Glossa — Repository Guidelines

- **品牌與倉庫**：正式名稱為 **Glossa**（`https://github.com/LeeMatthewCat/glossa`）。
- **溝通與 Issue 語言**：與使用者對話及建立／更新 GitHub Issue 一律使用淺顯中文，避免艱澀技術術語。
- **領域與決策對齊**：動手前先看 `GLOSSARY.md` 與相關 `docs/adr/`。沿用詞彙表專有名詞；若提案與既有 ADR 衝突，須明講理由，不可靜默覆寫。
- **測試家規**：
  - 改任何功能皆須同步補上或更新測試；測試檔須放入 `ReadingCoreTests/` 或 `ReadingAppTests/` 的分類子資料夾（`ArchitectureGuardTests` 把關）。
  - 預設跑測試不可連真實網路、不可耗 API 額度、不可彈系統密碼視窗，網路一律走假攔截器。真實 AI／系統冒煙測試僅由手動開關（`READING_TEST_REAL_AI=1`、`READING_TEST_REAL_SYSTEM=1`）啟用，金鑰僅放 `.env.test.local`（`ArchitectureGuardTests` 驗證已排除於 Git）。
