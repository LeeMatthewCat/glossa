# ADR-0015：`.dmg` 安裝視窗視覺規範與全自動封裝腳本

Status: accepted

## 決策與理由

為配合 `ADR-0014` 統一以單一 `.dmg` 作為首次安裝與 Sparkle 2 更新產物，同時讓首次下載的使用者在安裝瞬間就能感受到 Glossa 的產品辨識度，Phase 7-3 第一部分決議如下：

- **採用「暖紙聚焦句卡片」安裝視窗視覺（定案原型見 `.scratch/phase7-3-dmg-installer/dmg-installer-option-a.elyx`）**：
  - 視窗尺寸固定為 `580 × 386 pt`（含系統標題列；內容區 `580 × 354 pt`），底色採 Glossa 招牌暖紙白（`#FAF7F0`），不放額外說明檔或裝飾性頁尾，僅保留 `Glossa.app` 與 `Applications` 替身兩個大圖示（`96 × 96 pt`）。
  - 上方完整還原 Glossa 閱讀區「選取**聚焦句**」時的純白圓角卡片（`#FFFFFF` 底、細框與極淡陰影）：以 Georgia 襯線呈現英文引導句 `Drag Glossa into Applications to start your reading journey.`，套用三色熟悉度柔和螢光筆（`Glossa` 暖黃、`Applications` 淡粉、`reading` 淺綠）與 `start` 粉紅虛線底線，右上角保留「翻譯（啟用態）／朗讀」按鈕作為視覺彩蛋，下方接 `1px` 分隔線與繁中翻譯「將 Glossa 拖曳至右側「應用程式」資料夾，即可開始你的英文閱讀旅程。」。
  - 兩個圖示之間採用 Glossa **指代釐清**風格的青色虛線弧線（10 段等長虛線、平緩 `12.5°` 末端切線，左側圓點與右側 `>` 箭頭上下邊界光學水平對齊且兩端留乾淨間距不重疊）。
- **接受 macOS Finder 單一靜態背景限制，不另做深色版 `.dmg`**：macOS Finder 不支援依系統深／淺色模式動態切換 `.dmg` 背景圖，且只要設有自訂背景圖，Finder 會將圖示檔名一律鎖定為黑字。暖紙白底在系統深色模式下搭配深色系統標題列仍維持高可讀性與乾淨對比，故單一暖紙版本即可涵蓋所有使用者。
- **建立免人工、供 Agent 執行的自動化 `.dmg` 封裝腳本（`scripts/package-dmg.sh`）**：發版時由 Agent 透過單一腳本指令自動產出 2x Retina 背景圖、套用固定視窗大小與圖示座標、設定 Glossa 磁碟映像檔圖示並封裝最終 `.dmg`。使用者僅於首次安裝時需手動拖曳一次；後續版本更新由 Sparkle 2 在背景靜默解開同一份 `.dmg` 覆蓋並重啟，不顯示拖曳視窗。

## 排除方案

- **深色精裝藏書票風（`optionBBookplate`）、書桌書架隱喻風（`optionCBookshelf`）、瑞士網格極簡風（`optionDSwissEditorial`）**：經 Elyx 並排比較後，深色背景受限於 Finder 強制黑字與整體風格偏離紙感閱讀器；書架與瑞士風則不如「聚焦句＋指代釐清弧線」能直接傳達 Glossa 獨一無二的產品語彙。
- **在 `.dmg` 內額外放置 `首次開啟說明.txt`**：會破壞極簡雙圖示構圖；未公證 App 的首次開啟指引統一留於 GitHub Release 與 README 說明。
