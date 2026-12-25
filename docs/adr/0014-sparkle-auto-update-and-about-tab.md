# ADR-0014：Sparkle 2 自動偵測更新、「關於」分頁與單一版本來源

Status: accepted

## 決策與排除理由

元件樣式、動效參數與授權清單以 `Sources/ReadingApp/`、`.scratch/components/sidebar-notice-card.elyx`、`AboutTabAndLicensesGuardTests`（6 分頁＋19 項開源授權）與 `AppVersionSyncTests`（`VERSION` 單一來源）為準；macOS 頂部選單列「關於 Glossa」已於 ADR-0016 接管。本紀錄保留不可翻案的產品與架構判斷：

- **Sparkle 2 ＋免費 EdDSA 簽章＋ GitHub `appcast.xml`**：發版統一採單一 `.dmg` 並託管 `appcast.xml` 於 `main` 分支，以免費 `ed25519` 驗簽（私鑰僅存作者本機 Keychain、絕不進 Git），維持零自建伺服器與零付費開發者年費。排除僅開瀏覽器手動下載（喪失原生重啟體驗）與自建推播伺服器／APNs。
- **僅自動偵測、不背景預先下載**：開關預設「每次啟動＋每 2 小時檢查一次」，本機 `01:00–08:00` 靜音暫停背景檢查（手動檢查不受限）；絕不在使用者點擊前背景偷載安裝檔。另於「自動偵測新版本」前提供「下載完成後自動重啟」開關，讓使用者自選驗證後直接重啟或手動點「立即重啟」。
- **自訂「導覽列小卡」取代 Sparkle 預設彈窗**：避免打斷閱讀，統一收斂為左側「設定」分隔線上方底邊錨定、向上增高的共用卡片系統（最多露 2 層排隊頂邊）。生命週期以「有無右上角 `×`」區分：**常駐停留型（有 `×`）**用於含 CTA 或持續狀態／背景任務；**自動消失型（無 `×`）**用於單次即時回饋（高頻短句約 3 秒、較長說明或單次失敗約 5 秒，游標懸停暫停倒數，且絕不覆蓋既有的常駐卡）。
- **版本單一真相與 Protocol 隔離**：根目錄 `VERSION` 驅動 App 顯示與所有打包腳本（`AppVersionSyncTests` 守門）；Sparkle 透過 protocol 隔離，確保單元測試與 `--mock-update` 離線可測。
