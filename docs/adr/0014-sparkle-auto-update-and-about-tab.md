# ADR-0014：Sparkle 2 自動偵測更新、「關於」分頁與單一版本來源

Status: accepted

## 決策與理由

為替 `v0.0.0` 正式上線建立可長期維護的更新通道，同時維持 Glossa 零自建伺服器、離線優先與不打斷閱讀的體驗，Phase 7-1 決議如下：

- **導入 Sparkle 2 搭配免費 EdDSA 簽章與 GitHub 託管 `appcast.xml`**：於 `Package.swift` 引入 Sparkle 2，並由 `scripts/package-mac-app.sh` 負責嵌入 `Sparkle.framework` 與 rpath 設定。更新清單 `appcast.xml` 直接託管於 GitHub 倉庫主分支（`LeeMatthewCat/glossa` 的 `main/appcast.xml`），發版產物統一為單一 `.dmg`，防竄改採免費 EdDSA（`ed25519`）驗證（公鑰寫入 `Info.plist`，私鑰僅存於作者本機 Keychain、絕不進 Git），無需自建推播伺服器或年費 Apple Developer ID 即可運作。
- **「自動更新」採純自動偵測＋使用者點擊觸發下載與重啟**：設定頁新增第 6 個分頁「關於」（集中顯示版本號、作者 `LeeMatthewCat`、GNU GPL v3 授權、GitHub 連結與原位於「說明與教學」的開源鳴謝）。「自動更新」開關預設開啟，行為限定為**僅自動偵測新版本、不預先背景下載**；偵測頻率為「每次開啟 App 檢查一次 ＋ 執行中每 2 小時背景檢查一次」，並於使用者本機時間半夜 `01:00–08:00` 靜音暫停背景檢查（手動點擊「檢查更新」不受時段限制）。
- **側邊欄直達更新入口與全自訂 SwiftUI 介面**：全面採用自訂介面取代 Sparkle 預設彈窗，避免閱讀中斷。偵測到新版時，於左側導覽列「設定」按鈕上方顯示 `新版本 vX.X.X` 按鈕（側邊欄收合時改為精簡更新圖示），點擊即直接下載並於完成後重啟套用；欲先檢視更新內容摘要的使用者可進入「設定 → 關於」檢視並操作。
- **單一版本真相來源與開發沙盒隔離**：於專案根目錄維護 `VERSION` 檔（初始值 `0.0.0`），同步驅動 App 介面顯示（`v0.0.0`）、`scripts/package-mac-app.sh` 與 `scripts/run-dev-sandbox.sh` 的 `Info.plist`（同時寫入 `CFBundleShortVersionString` 與 `CFBundleVersion`）。透過 protocol 抽象隔離 Sparkle，使單元測試與 `scripts/run-dev-sandbox.sh --mock-update` 能在不更動本機執行檔的前提下完整預覽「檢查 → 偵測新版 → 下載進度 → 準備重啟」流程。

## 排除方案

- **僅呼叫 GitHub Releases API 並開啟瀏覽器手動下載**：雖零外部相依，但無法達成使用者點擊後即自動下載與重啟替換的原生體驗；若自行手寫下載覆蓋與權限／quarantine 處理則風險過高且等同重造 Sparkle。
- **背景靜默預先下載並於關閉 App 時套用**：使用者明確偏好由自己按下更新按鈕才開始下載流量與重啟，避免未經點擊就在背景下載大型安裝檔。
- **發版後由遠端推播主動觸發所有用戶端更新**：需維護常駐伺服器或付費 APNs 憑證，與 Glossa 零伺服器架構背道而馳；每 2 小時讀取數 KB `appcast.xml` 已足夠接近即時。
- **同步接管 macOS 頂部選單列「關於 Glossa」**：留待後續階段評估，本階段聚焦於 App 內「設定 → 關於」與側邊欄更新體驗。
