# ADR-0011：離線字根拆解管線採開源母表＋一次性批次 AI 對齊

Status: accepted

## 決策與排除理由

資料表結構與拆解實作以 `tools/dict-builder/root_master.py`、`root_scanner.py` 與 `WordRootModels.swift` 為準；`colingoldberg/morphemes`（MIT）授權鳴謝由 `WordRootLicenseGuardTests` 與 `AboutTabAndLicensesGuardTests` 守門。本紀錄保留不可翻案的產品與合規判斷：

- **純離線查表，禁止執行期即時 AI 拆字**：建置期以 `colingoldberg/morphemes`（MIT）＋ Kaikki 詞源做一次性批次對齊編進 `reference.sqlite`；不於執行期呼叫文字模型拆字，避免破壞離線原則、拖慢查詞或造成字根命名分裂與偽詞源幻覺。
- **寧缺勿濫，但保留自由字根**：單詞素無衍生詞族（如 `cat`）或語意不透明／易誤導（如 `understand`、`carpet`）標為不拆並完全隱藏字根區塊；**本身即字根**（如 `port`、`act`）雖不拆段，仍保留展開**同字根詞**與**同源變體**入口。
- **同拼法預設分組＋同形異源隔離**：介面預設僅列同拼法**同字根詞**並提供切換**同源變體**（如 `ject` / `jac` / `jet`）；同形異源字根（如 `ped_foot` vs. `ped_child`）拆獨立 ID，避免張冠李戴。
- **排除來源**：排除 MorphoLex-en（CC BY-NC-SA 禁商用）、CELEX2／Etymonline／ECDICT（專有或版權爭議）、純 MorphyNet／OEWN（無法拆拉丁／希臘黏著字根）與 2.9 GB 多語完整 Wiktionary。
- **統一全寬同軸抽屜**：閱讀查詞與單字庫詳情頁共用預設收合的拆解條，無已收錄同字根詞時整列隱藏（不顯示空狀態文字）。
