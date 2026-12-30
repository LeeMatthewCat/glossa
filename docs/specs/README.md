# Feature Specs (`docs/specs/`)

本資料夾存放 **Glossa 各功能的現行活規格（Living Feature Specs）**，一個功能對應一份 `<feature>.md`。

- **定位**：記錄每個功能「目前實際的行為、資料流、邊界條件與不可破壞的規則」，與一次性的 GitHub Issue 施工單分開。
- **補建原則**：不需一次補齊全專案；下次規劃或修改既有功能時，若尚未建立對應檔案，先用 `feature-spec` 補建 baseline。
- **維護原則**：階段實作完成、合併回 `main` 前，透過 `sync-spec` 將經確認的行為變更回寫至對應檔案。
