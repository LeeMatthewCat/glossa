# ADR-0004：離線詞典資料庫採全開源多源整合

Status: accepted

## 決策與版權／授權排除清單

實際建置配方以 `tools/dict-builder/build_dict.py` 與 `verify_dict.py` 為準，禁用來源由 `ArchitectureGuardTests` 自動檢查；本紀錄保留法律與授權紅線：

- **禁止納入 Oxford 3000 / 5000 詞表**：牛津大學出版社專有版權，不可未授權打包進 App。
- **禁止以 ECDICT 作為主要中文詞典**：上游中文釋義與星級來源不明、以簡體為主且品質參差。
- **排除 CatVar**：資料過時且採 OSL 1.1 授權限制較多，改以 Open English Wordnet 為主。
- **授權邊界**：CC BY-SA 4.0 僅約束詞典資料檔本身，不約束 Swift App 程式碼；App 內須保留資料來源與授權鳴謝頁。
