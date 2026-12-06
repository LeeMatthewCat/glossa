# ADR-0002：本機 SQLite 優先，預留 Google 雲端跨裝置同步

Status: accepted

## 決策與排除理由

- **排除 iCloud（CloudKit）**：無付費蘋果開發者帳號，無法開通官方 CloudKit 權限。
- **排除初期自建即時後端（Firebase / Supabase）**：增加登入、同步衝突與維運成本，拖慢離線核心體驗。
- **同步預留約束**：本機資料表維持同步預留欄位（`id`、`updated_at`、`deleted_at`，由 `ArchitectureGuardTests` 驗證），作為未來接入 Google Drive 跨裝置同步的基礎。
