# 採用純 Swift 核心、SwiftUI 介面、通用 SQLite 與 Python 離線資料工具

---
Status: accepted
---

本專案決定以 **SwiftUI** 打造 macOS 與未來 iOS 16.0+（透過 TrollStore 側載）的原生介面，將核心商業邏輯抽離為不綁定介面的**純 Swift 核心層**，所有本機資料與詞典參考庫統一存放在**通用 SQLite 資料庫**，並以 **Python 離線工具**預先將開源詞典與詞彙關聯整理打包進 SQLite。

## 考量過的選項

- **Tauri / Flutter（跨平台單一程式碼）**：可同時涵蓋 Windows，但需要額外引入非蘋果生態的開發與打包環境，且在 macOS 與 iOS 16 原生整合度與現有工具鏈順暢度不如純 Swift。
- **SwiftData / CoreData（蘋果專屬資料層）**：整合最省事，但資料格式綁死蘋果生態，且不利於由 Python 腳本離線預先建置詞典資料庫或未來跨平台共用資料。

## 影響

- 第一階段能直接用現有 Xcode 與 Swift 環境快速開發，並享有最佳的 macOS／iOS 16.0 原生手感與內建朗讀能力。
- 透過通用 SQLite 與獨立的純 Swift 核心層，詞典建置與測試皆可獨立驗證；若未來決定支援 Windows，資料庫結構與開源詞典庫可直接共用，不需重做資料層。
