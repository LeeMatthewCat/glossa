# 英文閱讀學習 App「單字庫邏輯」研究沉澱

> **核心結論**：最有效的閱讀型單字庫，應以「**詞形原型＋多字片語**」為核心單位，底層由現代開源 **FSRS 記憶演算法** 驅動「不會／不熟／已掌握」與高難度溫習，並用**離線難度滑桿**解決空白單字庫的冷啟動問題（不把簡單字塞進單字庫）。同時，語言學習科學實證「剛學新字就立刻一起背同義字或形似字」會造成交叉記憶干擾，因此延伸關聯字應採「**收錄於關聯網絡但不混入初期測驗、待記憶穩固或閱讀誤認時再對比提醒**」的策略。

---

## 一、成熟閱讀學習 App 的借鏡與避雷

| 產品 | 值得借鏡的做法 | 必須避開的坑 |
| :--- | :--- | :--- |
| **LingQ** | 支援拖曳收錄多字片語（上限約 8～9 字，不跨句號）。 | 不做原型歸納（`walk/walked/walking` 拆成多筆）；整片藍字造成視覺疲勞；「翻頁自動標已知」常因略讀污染單字庫。 |
| **Lute v3**（[官方手冊](https://luteorg.github.io/lute-manual/)） | 父子原型連結（預設同步狀態，並允許特例解除綁定）；原生支援多字片語與重疊詞彙處理；獨立的「已忽略（Ignored）」狀態。 | 缺乏開箱即用的難度冷啟動分級。 |
| **Readlang** | 零視覺雜訊（只標記使用者真正互動過的詞）；複習排序考量詞頻實用度。 | 不主動提醒高難度生字，讀者容易滑過「假熟悉」的形似字。 |
| **Migaku** | 輕量底線降低壓迫感；字卡記憶間隔達標自動晉升為已知。 | 自動斷詞偶爾把連字號複合詞（如 `self-attention`）拆碎。 |
| **Kindle Word Wise** | **不往個人資料庫塞簡單字**，只靠一條難度滑桿即時調整高難度詞的提示密度。 | 無個人學習追蹤與字卡複習。 |

### 綜合後的單字狀態結構
- **4 個互斥核心狀態**：
  1. **未知（不在單字庫）**：低於起始難度滑桿視為已知（無色）；高於門檻時可開關極淡的推測螢光提示。
  2. **主動學習（不會 → 不熟 → 已掌握）**：底層由 FSRS 記錄記憶狀態，畫面以淺色螢光筆區分（已掌握預設無色）。
  3. **已知略過清單**：使用者點過「我已知道」的詞條，不進單字庫也不再提示。
  4. **已忽略**：人名、代碼、亂碼等雜訊，不上色也不進統計。
- **2 個獨立屬性**：
  - **詞條分類**：一般單字／多字片語／專有名詞（專有名詞獨立分類並可與一般詞條雙向連結）。
  - **延伸單字（待學關聯網）**：由系統自動從開源資料庫帶出的親戚詞（其他詞性、近義、形似），預設不進入每日字卡測驗，等閱讀遇見或主動探索時再收錄。

---

## 二、語言學習科學與記憶演算法依據

### 1. 詞條單位：詞形原型歸納＋衍生字獨立追蹤
- **McLean (2018)**（[*Applied Linguistics*](https://academic.oup.com/applij/article-abstract/39/6/823/2968111)）與 **Gardner & Davies (2014)**（[*VLI* 綜述](https://www.castledown.com/journals/vli/article/view/vli.v07.1.brown/426)）證實：同字詞形變化（`run / runs / ran / running`）適合歸在同一原型詞條，但不同詞性的衍生字（如 `ordinary` vs `extraordinary`、`economy` vs `economics`）常有語意偏移，不能假設會了字根就會衍生字，應各自獨立追蹤狀態、以雙向關聯連結。
- 保留 Lute v3 式的「特例解除綁定」逃生門，處理少數變形後語意大變的詞（如 `fine` vs `fined`）。

### 2. 避開同義字與形似字的「交叉記憶干擾」
- **Tinkham (1993, 1997)**、**Waring (1997)**（[ERIC 綜述](https://files.eric.ed.gov/fulltext/EJ1111893.pdf)）與 **Nakata & Suzuki (2019)**（[*SSLA*](https://www.cambridge.org/core/journals/studies-in-second-language-acquisition/article/effects-of-massing-and-spacing-on-the-learning-of-semantically-related-and-unrelated-words/F58BA8D70385603B9C42E408BFCB8A10)）實證：初學新詞時同時背誦同義字或形似字，會造成顯著記憶干擾。
- **Batia Laufer (1988, 1990)**（[ERIC ED299825](https://files.eric.ed.gov/fulltext/ED299825.pdf)）指出閱讀中的「假熟悉感（把 `adopt` 誤看成已學的 `adapt`）」是主要理解錯誤來源；而鞏固階段的「刻意對比」（[Frontiers in Psychology 2021](https://www.frontiersin.org/journals/psychology/articles/10.3389/fpsyg.2021.688160/full)）最能強化辨識力。
- **落地規則**：
  1. 點字小卡片預設將近義／形似字收在可展開的折疊區，不干擾初學。
  2. 字卡測驗錯開同詞族與形似字，避免同批混淆。
  3. 當閱讀文章遇到已學詞條的形似字時，主動顯示「易混淆對比提醒」。

### 3. FSRS 記憶排程與閱讀不對稱連動
- 採用開源 **FSRS（Free Spaced Repetition Scheduler）**（[ABC of FSRS](https://github.com/open-spaced-repetition/awesome-fsrs/wiki/ABC-of-FSRS)；[Anki 文件](https://docs.ankiweb.net/faqs/what-spaced-repetition-algorithm)），將每個主動詞條拆為獨立的「記憶穩定度（Stability）」與「內在難度（Difficulty）」：
  - 畫面依穩定度自動呈現「不會／不熟／已掌握」三段螢光筆。
  - 高難度詞即使達「已掌握」，仍會自然在數月後偶爾回到字卡溫習；簡單詞則快速拉長至數年不打擾。
- **閱讀與字卡不對稱連動**：
  - 閱讀重查已掌握詞條 → 提供「忘了意思（降級溫習）」與「這是新意思（補充多義，不誤罰原意）」兩個選項。
  - 閱讀順暢略過未點擊 → 只紀錄閱讀遇見次數作為統計與優先排序參考，絕不自動將詞條跳級為已掌握（避開 LingQ 略讀污染問題）。

### 4. 多字片語與重疊詞彙規則
- 單字（1 字）與多字片語／多字專有名詞（2～8 字，不跨句號）共用同一套詞條結構，以原型序列比對（收錄 `give up` 可認出 `gave up`）。
- 詞條重疊時（如 `Large Language Model` 內含 `Model`），文章以「最長已收錄詞條」優先標示，點開卡片可切換查看組成單字；片語與組成單字的熟悉度完全獨立。
- 第一階段優先支援相鄰多字片語，跨字可分離片語（如 `give it up`）留待後續迭代。

---

## 三、免費開源離線資料庫配方（Python 編譯 → 通用 SQLite）

| 用途 | 採用開源資料來源 | 授權 | 備註 |
| :--- | :--- | :--- | :--- |
| 核心詞條、音標、中文釋義 | [Kaikki.org（英文維基詞典）](https://kaikki.org/dictionary/English/) ＋ [Open English Wordnet (OEWN)](https://github.com/globalwordnet/english-wordnet) | CC BY-SA 4.0 / CC BY 4.0 | 精選約 45,000 核心原型（覆蓋 99.5%+ 日常與論文文本），以 OpenCC 轉台灣繁體；避開授權來源不明的 ECDICT。 |
| 例句 | Kaikki 內建例句 ＋ [Tatoeba](https://tatoeba.org/en/downloads) | CC BY-SA 4.0 / CC BY 2.0 (含 CC0) | 過濾過短口語句，每詞保留 1～3 句。 |
| 詞形變化（三態／進行式／複數） | [`lemminflect`](https://github.com/bjascob/LemmInflect) ＋ Kaikki 變形表 | MIT / CC BY-SA 4.0 | 產出完整詞形展示與反查索引。 |
| 不同詞性衍生字（詞族） | [OEWN `derivation`](https://github.com/globalwordnet/english-wordnet) ＋ [MorphyNet](https://github.com/kbatsuren/MorphyNet) | CC BY 4.0 / CC BY-SA 3.0 | 兼具人工校對精準度與完整詞綴覆蓋；避開過時且授權不便的 CatVar。 |
| 客觀難度分級（含學術論文） | [CEFR-J](https://github.com/openlanguageprofiles/olp-en-cefrj) ＋ [NGSL & NAWL](https://www.newgeneralservicelist.com/) ＋ [`wordfreq`](https://github.com/rspeer/wordfreq) | 免費可商用(需註明出處) / CC BY-SA 4.0 | CEFR-J 涵蓋 A1–B2；NAWL 專標 960 個學術論文高頻詞；`wordfreq` 連續詞頻補齊 C1/C2 與專業詞。避開具專有版權的 Oxford 3000/5000。 |
| 形似字（拼法＋發音像） | Lexkite 易混淆詞表（82 組）＋ [CMUdict](https://github.com/cmusphinx/cmudict) ＋ Python 離線計算 | CC BY 4.0 / BSD | 以 Damerau-Levenshtein（含相鄰字母對調）＋ CMUdict 音標距離評分，排除同詞族並用詞頻濾除冷門字，每詞留前 3 名。 |

- **預估體積**：完整離線 SQLite 檔約 **33～50 MB**（壓縮打包進 App 約 **12～20 MB**）。
- **授權合規**：CC BY-SA 4.0 僅約束編譯後的詞典資料檔本身，不影響 App 程式碼；於 App 內「關於／資料來源」頁面列出各資料集鳴謝即可。
- **已知待觀察點**：Kaikki 部分冷門次要字義可能缺少中文翻譯，建庫時須量測缺漏率，缺口可於點字時透過內建離線翻譯或 AI 補充並寫入本機快取。
