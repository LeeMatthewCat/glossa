# ADR-0015：`.dmg` 安裝視窗視覺規範與全自動封裝腳本

Status: accepted

## 決策與排除理由

視窗幾何（`580 × 386 pt`）、圖示尺寸與座標、暖紙底色（`#FAF7F0`）、Retina 2x／HiDPI TIFF 繪製與 `UDZO` 封裝以 `scripts/package-dmg.sh`、`scripts/render-dmg-background.swift`、`.scratch/phase7-3-dmg-installer/dmg-installer-option-a.elyx` 及 `DmgPackagingGuardTests` 為準。本紀錄保留不可翻案的產品判斷：

- **採「暖紙聚焦句卡片＋指代釐清弧線」極簡雙圖示構圖**：排除深色藏書票、書桌書架與瑞士網格方案，在安裝瞬間直接傳達 Glossa 閱讀器語彙；僅放 `Glossa.app` 與 `Applications` 替身。
- **不另做深色版 `.dmg`**：macOS Finder 不支援依深淺模式動態切換 `.dmg` 背景，且自訂背景會將圖示檔名強制鎖為黑字；暖紙白底在系統深淺模式下皆具高可讀性。
- **不內附 `首次開啟說明.txt`**：避免破壞極簡雙圖示構圖；未公證 App 的首次開啟指引統一置於 GitHub Release 與 README。
- **全自動免人工封裝**：發版由 Agent 執行 `scripts/package-dmg.sh` 一鍵封裝；使用者僅首次安裝需拖曳一次，後續由 Sparkle 2 背景靜默解開同一 `.dmg` 更新。
