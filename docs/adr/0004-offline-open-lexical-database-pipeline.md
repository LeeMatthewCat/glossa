# 離線詞彙參考資料庫採全開源多源整合配方

---
Status: accepted
---

Python 離線建庫工具決定整合 **Kaikki.org（英文維基詞典）、Open English Wordnet (OEWN)、Tatoeba、`lemminflect`、MorphyNet、CEFR-J、NGSL/NAWL、`wordfreq`、CMUdict 與 Lexkite**，編譯為單一通用 SQLite 參考資料庫（約 45,000 個核心原型，打包約 33～50 MB，壓縮後 12～20 MB）。詳見研究紀錄 [vocab-system-design.md](../research/vocab-system-design.md)。

## 考量過的選項

- **Oxford 3000 / 5000 詞表**：屬於牛津大學出版社專有版權，不可未授權打包進 App，予以排除。
- **ECDICT 作為唯一中文詞典**：雖然專案外殼標示 MIT，但上游中文釋義與星級標記版權來源不明、以簡體為主且品質參差，不作為主要核心來源。
- **CatVar 作為詞族資料**：資料過時且採 OSL 1.1 授權限制較多，改採 OEWN 加上 MorphyNet 互補。

## 影響

- 透過 NAWL（學術核心詞表）與 `wordfreq` 連續詞頻，能準確應對學術論文與一般新聞的難度分級，零 AI 額度消耗。
- CC BY-SA 4.0 授權僅適用於詞典資料本身，不約束 Swift App 程式碼；App 內需保留資料來源與授權鳴謝頁。
- 若 Kaikki 少數冷門釋義缺繁體中文翻譯，將於執行期依賴翻譯服務或 AI 補齊並快取於本機。
