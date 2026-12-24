# ADR-0014：Sparkle 2 自動偵測更新、「關於」分頁與單一版本來源

Status: accepted

## 決策與理由

為替 `v0.0.0` 正式上線建立可長期維護的更新通道，同時維持 Glossa 零自建伺服器、離線優先與不打斷閱讀的體驗，Phase 7-1 決議如下：

- **導入 Sparkle 2 搭配免費 EdDSA 簽章與 GitHub 託管 `appcast.xml`**：於 `Package.swift` 引入 Sparkle 2，並由 `scripts/package-mac-app.sh` 負責嵌入 `Sparkle.framework` 與 rpath 設定。更新清單 `appcast.xml` 直接託管於 GitHub 倉庫主分支（`LeeMatthewCat/glossa` 的 `main/appcast.xml`），發版產物統一為單一 `.dmg`，防竄改採免費 EdDSA（`ed25519`）驗證（公鑰寫入 `Info.plist`，私鑰僅存於作者本機 Keychain、絕不進 Git），無需自建推播伺服器或年費 Apple Developer ID 即可運作。
- **「關於」分頁精簡身分卡、新增「下載完成後自動重啟」與完整 19 項開源授權**：設定頁新增第 6 個分頁「關於」。頂部「關於 Glossa」卡僅保留 App 圖示、名稱、簡介與目前版本（`v0.0.0`）；本專案作者（`LeeMatthewCat`）、授權條款（`GNU GPL v3`）與 GitHub 倉庫連結統一移入下方「開源授權」並列為**第一個專案（本專案）**。「開源授權」整合原位於「說明與教學」的條款並與 `THIRD-PARTY-NOTICES.md` 逐項對齊，實作時必須**完整列出全部 19 項（不得省略或合併）**：Glossa 本專案（1）、Sparkle 2（1）、本機 TTS 引擎與模型（5）、離線開源詞典與語料（8）、內建離線網頁渲染套件與演算法鳴謝（4：KaTeX、Mermaid、FSRS-6、FxTwitter）。「軟體更新」卡片內於「自動偵測新版本」**之前**新增「**下載完成後自動重啟**」開關：開啟時，下載完成並通過 EdDSA 簽章驗證後即直接重啟套用新版本，無需手動點擊**導覽列小卡**的「立即重啟」；關閉時則於完成態保留「立即重啟」按鈕由使用者決定時機。「自動偵測新版本」開關預設開啟，行為限定為**僅自動偵測新版本、不預先背景下載**；偵測頻率為「每次開啟 App 檢查一次 ＋ 執行中每 2 小時背景檢查一次」，並於使用者本機時間半夜 `01:00–08:00` 靜音暫停背景檢查（手動點擊「檢查更新」不受時段限制）。
- **共用「導覽列小卡」與全自訂 SwiftUI 介面**：全面採用自訂介面取代 Sparkle 預設彈窗，避免閱讀中斷，並將左側導覽列底部彈出通知固化為全 App 共用的**導覽列小卡**系統（共用元件與動效規格見 `.scratch/components/sidebar-notice-card.elyx`，完整流程見 `.scratch/phase7-1-about-and-update/about-and-update-complete-flow.elyx`）：
  - **底邊錨定與向上增高**：卡片容器永遠以最前主卡的底邊對齊「設定」分隔線上方 `10px`，無論因標題折行或展開行動按鈕使卡片高度變化，一律**向上**增高，絕不往下壓到分隔線或「設定」。
  - **統一視覺、原件與三類變體**：`192px` 寬、`14px` 圓角、無陰影、`bg-surface` 純白／表面底與 `border-hairline` 細框，100% 綁定 `c.colors.*` 自動適配 Paper／Light／Dark；統一 `22–24px` 圓形操作鈕（暫停／繼續／取消）、`6px` 圓角膠囊進度條與全寬 `30px` 主次按鈕，並整合 Phase 7-1 與 7-2 導入 5 種 `18×18` 左側圓形語意徽章（下載／進行中為藍色 `affix-bg`＋`proper-dot` `↓`、完成為綠色 `mastered-bg`＋`mastered-dot` `✓`、資訊為琥珀色 `learning-bg`＋`learning-dot` 鈴鐺、警告為琥珀色 `learning-bg`＋`learning-dot` `!`、失敗／錯誤為紅色 `unknown-bg`＋`unknown-dot` `!`）。任務進度卡一律採單行垂直置中標題列（不顯示「進行中／已暫停／已完成」等二級狀態副標）；Sparkle 2 更新任務原生提供取消鈕，暫停／繼續能力則保留於共用卡片介面供未來可續傳任務（如離線語音模型下載）使用。三類通用變體涵蓋「橫幅通知型（頂部 `bg-surface-soft` 視覺橫幅）」、「任務進度型（下載中／已暫停／完成／失敗）」與「輕量訊息型（完成／資訊／警告／錯誤／含行動鈕 5 種 Toast 變體）」，共用元件庫（`.scratch/components/sidebar-notice-card.elyx`）不含特定功能文案，Phase 7-1 專屬更新實例集中於 `.scratch/phase7-1-about-and-update/about-and-update-complete-flow.elyx`。側邊欄收合時改為精簡更新圖示；欲先看更新摘要者可至「設定 → 關於」檢視。
  - **多卡異高向上錯層堆疊**：最前主卡滿寬 100%，後方最多露 2 層排隊卡片頂邊（第 2 張 `93%` / `-10px` / 淡化 24%；第 3 張 `86%` / `-19px` / 淡化 46%）；排隊卡片依主卡高度裁切避免底部外露，前卡離開後平滑前移放大並展開自身實際高度。
  - **統一動效與圖示轉換規格**：進場 `380ms` `spring(0.38, bounce: 0.18)`、退場 `240ms` `easeIn`、高度過渡 `360ms` `easeOut`、堆疊補位 `380ms`；任務完成時播放 `860ms` 半透明 `mastered-dot` 綠波左→右局部微模糊扭曲掃過＋`640ms` 輕微彈性抖動，隨後回復原本 `bg-surface` 底色與細框並平滑展開「立即重啟」按鈕（失敗態則帶輕微水平震動提示並展開「重新下載」）。圖示轉換統一採 macOS 原生 **SF Replace** 風格：左側 `18×18` 語意徽章以 `.contentTransition(.symbolEffect(.replace.downUp.byLayer))` 搭配底色圓盤 `320ms` `easeInOut` 平滑切換（藍 `↓` → 綠 `✓`、藍 `↓` → 紅 `!`、重試紅 `!` → 藍 `↓`），下載進行中藍箭頭附細微向下脈動（暫停即定格）；右側暫停／繼續圓鈕以 `.symbolEffect(.replace)` 切換，完成態平滑淡出收合。
- **單一版本真相來源與開發沙盒隔離**：於專案根目錄維護 `VERSION` 檔（初始值 `0.0.0`），同步驅動 App 介面顯示（`v0.0.0`）、`scripts/package-mac-app.sh` 與 `scripts/run-dev-sandbox.sh` 的 `Info.plist`（同時寫入 `CFBundleShortVersionString` 與 `CFBundleVersion`）。透過 protocol 抽象隔離 Sparkle，使單元測試與 `scripts/run-dev-sandbox.sh --mock-update` 能在不更動本機執行檔的前提下完整預覽「檢查 → 偵測新版 → 下載進度 → 準備重啟」流程。

## 排除方案

- **僅呼叫 GitHub Releases API 並開啟瀏覽器手動下載**：雖零外部相依，但無法達成使用者點擊後即自動下載與重啟替換的原生體驗；若自行手寫下載覆蓋與權限／quarantine 處理則風險過高且等同重造 Sparkle。
- **背景靜默預先下載並於關閉 App 時套用**：使用者明確偏好由自己按下更新按鈕才開始下載流量與重啟，避免未經點擊就在背景下載大型安裝檔。
- **發版後由遠端推播主動觸發所有用戶端更新**：需維護常駐伺服器或付費 APNs 憑證，與 Glossa 零伺服器架構背道而馳；每 2 小時讀取數 KB `appcast.xml` 已足夠接近即時。
- **同步接管 macOS 頂部選單列「關於 Glossa」**：留待後續階段評估，本階段聚焦於 App 內「設定 → 關於」與**導覽列小卡**更新體驗。
