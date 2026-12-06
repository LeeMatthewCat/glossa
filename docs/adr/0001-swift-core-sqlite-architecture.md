# ADR-0001：純 Swift 核心、SwiftUI 介面、通用 SQLite 與 Python 離線建庫

Status: accepted

## 決策與排除理由

- **排除 Tauri / Flutter**：需維護非蘋果生態的工具鏈與打包環境，在 macOS 與未來 iOS 16（側載）的原生手感與系統朗讀／翻譯整合不如純 Swift。
- **排除 SwiftData / CoreData**：資料格式綁死蘋果生態，無法由 Python 離線腳本預先編譯詞典庫，也不利未來跨平台共用資料。
- **介面解耦約束**：商業邏輯獨立於 `ReadingCore`（不依賴 SwiftUI，由 `ArchitectureGuardTests` 自動驗證），以保留 iOS 16 與後續跨平台共用空間。
