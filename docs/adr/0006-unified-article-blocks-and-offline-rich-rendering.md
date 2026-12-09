# ADR-0006：統一結構化文章區塊與離線富文本渲染

Status: accepted

## 決策與排除理由

區塊型別與渲染實作以 `ArticleBlocks.swift`、`InlineMarkup.swift` 與 `OfflineRichBlockWebView.swift` 為準。本紀錄保留設計邊界：

- **不直接存／渲染原始網頁 HTML**：各網站標籤與樣式混亂，會破壞逐句聚焦閱讀、螢光筆上色與主題切換一致性。
- **不存純 Markdown 每次開文重解析**：切換聚焦句與反查出處時效能與索引穩定度不如匯入時一次正規化為 `blocks_json`。
- **禁止依賴外部圖片連結與 CDN 載入 KaTeX／Mermaid**：違背離線可用原則，圖片與渲染腳本一律打包或快取於本機（由 `ArchitectureGuardTests` 自動驗證）。
