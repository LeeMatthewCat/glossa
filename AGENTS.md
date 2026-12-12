# Glossa — Repository Guidelines

- **品牌與倉庫**：本專案正式品牌名稱為 **Glossa**（GitHub：`https://github.com/LeeMatthewCat/glossa`）。
- **溝通與 Issue 語言**：與使用者對話及建立／更新 GitHub Issue 一律使用淺顯中文，避免過多艱澀技術術語。
- **領域與決策對齊**：動手前先看 `GLOSSARY.md` 與相關的 `docs/adr/`。使用詞彙表定義的專有名詞，若提案與既有 ADR 衝突，須明確指出理由，不可靜默覆寫。
- **測試家規**：
  - 改任何功能，都要同步補上或更新對應的測試。
  - 測試檔一律放進 `Tests/ReadingCoreTests/` 或 `Tests/ReadingAppTests/` 底下的分類資料夾，不可直接放在最外層（架構守門員測試會報錯）：`Support/`（共用工具）、`Unit/`（單一模組）、`Integration/`（網路／系統接線）、`Flows/`（完整使用者流程）、`Concurrency/`（併發競態）、`EdgeCases/`（壞資料防呆）、`GuardsAndPerf/`（架構守門與效能）。
  - 預設跑測試不可連真實網路、不可消耗 API 額度、不可跳出系統密碼視窗；網路一律用 `Support/` 的假網路攔截器。真實 AI／Mac 系統冒煙測試只能由手動開關（`READING_TEST_REAL_AI=1`、`READING_TEST_REAL_SYSTEM=1`）開啟。
  - 真實 API 金鑰只能放在 `.env.test.local`，此檔已被 `.gitignore` 排除，絕對不可加入 Git 追蹤。
