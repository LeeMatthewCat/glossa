# 01: AI 模型設定頁、Keychain 金鑰管理與多供應商優先佇列

**What to build:** 在設定頁加入「AI 模型」區塊，並建立多供應商 AI 調度核心與金鑰安全存取。使用者可為 Google AI Studio、OpenAI、Anthropic Claude、OpenRouter 或相容 OpenAI 自訂端點輸入 API Key（僅存於 macOS Keychain，絕不隨 `.sqlite` 備份匯出），點擊「讀取可用模型」動態拉取模型清單與上下文上限（或手動輸入 Model ID），自由排序優先順序並為各模型選填 `RPM / TPM / RPD`（預設留空＝不限，RPD 於太平洋時間午夜歸零）。核心引擎須處理 `429` 限流冷卻自動遞補，以及無效 API Key 的雙情境反應（設定頁即時顯示中文錯誤；閱讀期間暫停該供應商、遞補下一個有效供應商，全體不可用時安靜降級離線並顯示單次 Toast，且在設定頁標示「金鑰無效」直到更新）。

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] 設定頁新增「AI 模型」群組（對齊現有設定頁單欄卡片風格，不包含外部額度連結，不包含 TypeSafe Jev）
- [ ] API Key 透過 `APIKeyStoring` 存於 macOS Keychain；匯出／還原 `.sqlite` 個人資料庫備份時絕不包含任何金鑰
- [ ] 點擊「讀取可用模型」可向對應供應商模型清單 API 取得可用模型與上下文上限並加入佇列；亦支援手動輸入 Model ID
- [ ] 設定頁輸入無效 API Key 點擊「讀取可用模型」時，保留輸入內容並於欄位下方顯示明確中文錯誤提示
- [ ] 支援佇列上下調整優先順序、移除模型，以及選填 `RPM / TPM / RPD` 上限（留空代表不設硬上限；RPD 對齊太平洋時間 `00:00` 歸零）
- [ ] 實作 `AIHTTPTransport`、`APIKeyStoring` 與 `now: () -> Date` 三個測試接縫，並以測試驗證：`429` 冷卻自動遞補、無效 Key 暫停同供應商並遞補其他供應商、全體不可用時單次 Toast 降級與更新 Key 後自動恢復
