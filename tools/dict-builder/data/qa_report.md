# Glossa 離線字根拆解品質抽檢報告

- 產生時間：2026-12-18 17:50 UTC
- 母表規模：1921 個字根、2798 個同源變體拼法、381 個前綴／後綴

## 1. 總覽統計

| 項目 | 筆數 | 佔比 |
| --- | ---: | ---: |
| 目標詞條數 | 50000 | 100.0% |
| 已掃描詞條數 | 28002 | 56.0% |
| 尚未掃描／待補齊 | 21998 | 44.0% |
| 可拆解（`decomposable`） | 4557 | 16.3% |
| 本身即字根（`free_root`） | 460 | 1.6% |
| 不拆（`opaque_or_atomic`） | 22985 | 82.1% |
| **有效收錄總計（可拆解＋本身即字根）** | **5017** | **17.9%** |

## 2. 台灣繁體中文品質完整率

| 檢核欄位 | 總筆數 | 非空率 | 無純英文率 | 無殘留簡體率 |
| --- | ---: | ---: | ---: | ---: |
| 拆解片段當下語境釋義（`segments[].meaning_zh`） | 12360 | 100.0% | 100.0% | 100.0% |
| 白話中文語意橋接（`bridge_zh`） | 5017 | 100.0% | 100.0% | 100.0% |

## 3. 母表參照完整性與孤立 ID 檢查

- 整體結論：**通過（0 筆孤立 ID）**

| 檢查項目 | 結果 |
| --- | ---: |
| 通過完整合約檢核詞條數 | 28002 / 28002（100.0%） |
| 孤立 `root_id` 數 | 0 |
| 孤立 `allomorph_id` 數 | 0 |
| 孤立 `affix_id` 數 | 0 |
| `allomorph_id` 與 `root_id` 不匹配數 | 0 |
| 其他結構或中文檢核錯誤數 | 0 |

## 4. 高頻字根 Top 20 統計

| 排名 | 字根 | 核心意思 | 同字根詞總數 | 同拼法分組明細 | 同源變體數（母表） | 代表詞條 |
| ---: | --- | --- | ---: | --- | ---: | --- |
| 1 | `fac` (`fac`) | 做、製造 | 82 | `fic`(51)、`fect`(16)、`fact`(13)、`fy`(1)、`fac`(1) | 5 | amplification, artifact, artificial, artificially, benefactor |
| 2 | `sist` (`sist`) | 站立、建立、持續 | 79 | `sist`(29)、`stat`(26)、`stit`(12)、`st`(9)、`sta`(3) | 5 | assist, assistance, assistant, coexist, consist |
| 3 | `cap` (`cap`) | 拿、抓取、容納 | 52 | `cept`(26)、`cip`(10)、`ceiv`(7)、`capt`(5)、`cap`(4) | 5 | accept, acceptable, acceptance, anticipation, capability |
| 4 | `vert` (`vert`) | 轉、翻轉 | 47 | `vers`(34)、`vert`(13) | 2 | adversary, adverse, adversely, adversity, advert |
| 5 | `vis` (`vis`) | 看、視覺 | 47 | `vis`(30)、`view`(10)、`vid`(7) | 3 | advisable, advise, adviser, advisor, advisory |
| 6 | `gen` (`gen`) | 出生、產生、種類 | 44 | `gen`(23)、`gener`(18)、`gn`(3) | 3 | antigen, congenital, degenerate, degeneration, degenerative |
| 7 | `act` (`act`) | 做、行動、驅動 | 43 | `act`(33)、`ag`(7)、`ig`(3) | 3 | act, action, actionable, activate, active |
| 8 | `leg` (`leg`) | 挑選、閱讀、收集；法律 | 43 | `leg`(20)、`lect`(20)、`lig`(3) | 3 | colleague, collect, collectible, collection, collective |
| 9 | `log` (`log`) | 言語、理性、學科 | 42 | `log`(29)、`logy`(7)、`logu`(6) | 3 | analog, analogous, analogue, analogy, anthropological |
| 10 | `graph` (`graph`) | 寫、畫、記錄 | 41 | `graph`(34)、`gram`(7) | 2 | autobiographical, autobiography, autograph, bibliography, biographer |
| 11 | `pos` (`pos`) | 放置、擺放 | 41 | `pose`(14)、`posit`(13)、`pos`(8)、`pon`(6) | 5 | component, compose, composer, composite, composition |
| 12 | `tain` (`tain`) | 握住、保持、容納 | 36 | `tain`(13)、`tin`(11)、`ten`(7)、`tent`(5) | 4 | abstain, abstinence, contain, container, containment |
| 13 | `duct` (`duct`) | 引導、帶領 | 35 | `duct`(24)、`duce`(7)、`duc`(4) | 3 | abduction, conducive, conduct, conductive, conductivity |
| 14 | `ven` (`ven`) | 來、到達 | 35 | `vent`(25)、`ven`(10) | 2 | advent, adventure, adventurer, adventurous, circumvent |
| 15 | `form` (`form`) | 形狀、構成 | 34 | `form`(34) | 1 | conform, conformity, deformation, form, formal |
| 16 | `mit` (`mit`) | 送出、派遣、放行 | 34 | `miss`(21)、`mit`(10)、`mitt`(3) | 3 | admission, admit, commission, commissioner, commit |
| 17 | `spect` (`spect`) | 看、觀察 | 34 | `spect`(27)、`spic`(5)、`spec`(2) | 3 | aspect, conspicuous, despicable, disrespect, disrespectful |
| 18 | `ced` (`ced`) | 走、移動、讓步 | 33 | `cess`(26)、`ced`(4)、`ceed`(3) | 3 | access, accessibility, accessible, accession, accessory |
| 19 | `tend` (`tend`) | 伸展、拉緊、趨向 | 33 | `tent`(12)、`tens`(11)、`tend`(10) | 3 | attend, attention, contend, contender, contention |
| 20 | `mob` (`mob`) | 移動、推動 | 31 | `mot`(18)、`mov`(8)、`mob`(5) | 3 | automobile, automotive, commotion, emotion, emotionally |

## 5. 關鍵邊界詞驗證抽樣表

| 驗證項目 | 詞條 | 分類 | 字根拆解片段 | 主字根 / 同源變體 ID | 白話中文語意橋接 | 檢查結果 |
| --- | --- | --- | --- | --- | --- | --- |
| 同拼法同字根詞 | `reject` | 可拆解 | `re-`(向後) + `ject`(投擲、丟) | `ject` / `ject` | 往後丟出去 → 拒絕 | 通過（同拼法同字根詞） |
| 同拼法同字根詞 | `project` | 可拆解 | `pro-`(向前) + `ject`(投擲、推出) | `ject` / `ject` | 把構想向前拋出規劃 → 計畫、方案；投射 | 通過（同拼法同字根詞） |
| 同拼法同字根詞 | `inject` | 可拆解 | `in-`(向內) + `ject`(投擲、打入) | `ject` / `ject` | 把液體或想法往裡面打進去 → 注射、注入 | 通過（同拼法同字根詞） |
| 同拼法同字根詞 | `eject` | 可拆解 | `e-`(向外) + `ject`(投擲、拋出) | `ject` / `ject` | 用力向外拋擲出去 → 彈出、排除 | 通過（同拼法同字根詞） |
| 同源變體（與 ject 同家族） | `adjacent` | 可拆解 | `ad-`(朝向、靠近) + `jac`(投置、位於) + `-ent`(具有……性質的) | `ject` / `jac` | 被投置在靠近旁邊的位置 → 鄰近的、毗鄰的 | 通過（同源變體分流） |
| 同源變體（與 ject 同家族） | `jet` | 本身即字根 | `jet`(投擲、噴射) | `ject` / `jet` | 本身即為「投擲、噴射」字根（ject 的同源變體），可連結眾多同字根詞（如 reject、project、eject） | 通過（同源變體分流） |
| 多義前綴 re- 語境分流 | `return` | 可拆解 | `re-`(回到) + `turn`(轉向、轉回) | `turn` / `turn` | 轉身回到原處或原主手中 → 返回、回來 | 通過（re-：回到） |
| 多義前綴 re- 語境分流 | `reject` | 可拆解 | `re-`(向後) + `ject`(投擲、丟) | `ject` / `ject` | 往後丟出去 → 拒絕 | 通過（re-：向後） |
| 多義前綴 re- 語境分流 | `rewrite` | 可拆解 | `re-`(再次) + `write`(書寫) | `write` / `write` | 把文字再次書寫整理 → 重寫、改寫 | 通過（re-：再次） |
| 本身即字根（不拆段） | `port` | 本身即字根 | `port`(搬運、攜帶、港口) | `port` / `port` | 本身即為「搬運、攜帶、港口」字根，可連結眾多同字根詞（如 transport、export、import） | 通過（本身即字根） |
| 本身即字根（不拆段） | `act` | 本身即字根 | `act`(做、行動) | `act` / `act` | 本身即為「做、行動」字根，可連結眾多同字根詞（如 action、active、react） | 通過（本身即字根） |
| 本身即字根（不拆段） | `press` | 本身即字根 | `press`(壓、按壓) | `press` / `press` | 本身即為「壓、按壓」字根，可連結眾多同字根詞（如 express、compress、impress） | 通過（本身即字根） |
| 本身即字根（不拆段） | `form` | 本身即字根 | `form`(形狀、形態) | `form` / `form` | 本身即為「形狀、形態」字根，可連結眾多同字根詞（如 transform、inform、uniform） | 通過（本身即字根） |
| 多字根複合詞 | `autobiography` | 可拆解 | `auto`(自己) + `bio`(生命、生平) + `graph`(書寫、記錄) + `-y`(作品、行為（名詞）) | `graph` / `graph` | 由自己把生平故事書寫記錄下來 → 自傳 | 通過（含 3 個字根） |
| 多字根複合詞 | `manufacturer` | 可拆解 | `manu`(手、手工) + `fact`(做、製造) + `-ure`(行為、結果（名詞）) + `-er`(從事……的人或廠商) | `fac` / `fact` | 原指以手工製作物品的人，現指製造商品者 → 製造者、製造商 | 通過（含 2 個字根） |
| 同形異源隔離（腳 vs. 兒童） | `pedal` | 可拆解 | `ped`(腳、足) + `-al`(與……相關的物件) | `ped_foot` / `ped_foot` | 用腳踩踏操作的部件 → 踏板、腳踏板 | 通過（同形異源已隔離） |
| 同形異源隔離（腳 vs. 兒童） | `pediatric` | 可拆解 | `ped`(兒童) + `iatr`(治療、醫療) + `-ic`(與……有關的（形容詞）) | `ped_child` / `ped_child` | 專門針對兒童進行醫療照護的 → 兒科的、小兒科的 | 通過（同形異源已隔離） |
| 不拆詞條（防偽拆解） | `understand` | 不拆 | （不拆） | — | — | 通過（維持不拆） |
| 不拆詞條（防偽拆解） | `carpet` | 不拆 | （不拆） | — | — | 通過（維持不拆） |
| 不拆詞條（防偽拆解） | `cat` | 不拆 | （不拆） | — | — | 通過（維持不拆） |

## 6. 隨機抽樣檢視表（每類最多 10 筆，種子=42）

### 6.1 可拆解詞條（`decomposable`）

| 詞條 | 字根拆解片段 | 主字根 / 變體 ID | 白話中文語意橋接 |
| --- | --- | --- | --- |
| `contraception` | `contra-`(反對、防止) + `cept`(拿、受孕) + `-ion`(行為、過程) | `cap` / `cept` | 防止受精懷孕的措施與方法即避孕 |
| `amplifier` | `ampl`(寬廣、充足、大) + `-ifier`(施事者、器具) | `ampl` / `ampl` | 能將微弱訊號放大增強的裝置，即為「放大器」。 |
| `information` | `in-`(向內、進入) + `form`(形狀、構成) + `-ation`(行為、結果) | `form` / `form` | 把想法放進（in-）具體的形狀（form）裡，引申為傳達出來的資訊與情報。 |
| `hindrance` | `hind`(後方、阻礙) + `-r`(名詞成分) + `-ance`(狀態、行為) | `hind` / `hind` | 從後方拉扯阻擋前進的事物，指障礙或妨礙 |
| `fraternity` | `fratern`(兄弟) + `-ity`(性質、狀態或能力) | `frater` / `frater` | 如「兄弟（fratern）」般緊密連結的「關係或團體（-ity）」，即為兄弟會、友愛。 |
| `demonic` | `demon`(惡魔、魔鬼) + `-ic`(具有……性質的) | `demon` / `demon` | 具有惡魔般邪惡特質的，即「惡魔的、魔鬼般的」。 |
| `consciousness` | `con-`(共同) + `sci`(知道、認知) + `-ous`(具有……特質的) + `-ness`(性質、狀態) | `sci` / `sci` | 對自身與周遭事物有所認知覺察的狀態，即意識。 |
| `venture` | `vent`(來、到達) + `-ure`(動作、結果) | `ven` / `vent` | 向前行進探索未知的行動，即為冒險事業。 |
| `compensate` | `com-`(共同、一起；完全、加強) + `pens`(懸掛、衡量、支付) + `-ate`(使成為、實行；具有……特徵的) | `pend` / `pens` | 用等值的物品「一起（com-）」「秤量平衡（pens）」損失，即為補償、報酬。 |
| `quieter` | `quiet`(平靜、靜止) + `-er`(做……的人或物) | `quies` / `quiet` | 使事物安靜下來的東西，即「消音器、使安靜者」。 |

### 6.2 本身即字根詞條（`free_root`）

| 詞條 | 字根 / 變體 ID | 當下核心意思 | 白話中文語意說明 |
| --- | --- | --- | --- |
| `arid` | `arid` / `arid` | 乾燥、乾旱 | 本身即為表示「乾燥、乾旱（arid）」的字根。 |
| `argue` | `argu` / `argu` | 證明、主張、指控 | 本身即為表示「證明、主張（argu）」的字根，指提出理由辯論或爭辯。 |
| `cert` | `cert` / `cert` | 確定的、已決定的 | 本身即為「確定」字根，指「確定的事、必定」。 |
| `familiar` | `famil` / `familiar` | 家庭、家族、熟悉 | 由同一家族般親近引申，指熟悉的或常見的 |
| `fibre` | `fibro` / `fibre` | 纖維、線狀的 | 本身即為「纖維、線狀物」字根變體，指纖維質或光纖。 |
| `organ` | `organ` / `organ` | 器官；工具；樂器 | 本身即為器官與工具字根，指執行特定機能的器官或樂器。 |
| `quaint` | `quaint` / `quaint` | 知曉、認識 | 原指精巧熟練，後指古雅奇特的 |
| `aqua` | `aqu` / `aqu` | 水 | 源自拉丁語的水或水藍色之意 |
| `pont` | `pont` / `pont` | 橋樑 | 直接保留「橋樑（pont）」的字根原意。 |
| `east` | `east` / `east` | 東方、向東 | 直接保留「東方（east）」的核心字義，指太陽升起的方向。 |

### 6.3 不拆詞條（`opaque_or_atomic`）

| 詞條 | 詞性 | 簡要中文釋義 | 備註 |
| --- | --- | --- | --- |
| `ultra-processed` | 形 | 超加工 | 單一基礎詞或語意不透明，維持不拆 |
| `zodiac` | 名 | 黃道帶 | 單一基礎詞或語意不透明，維持不拆 |
| `sharp-toothed` | 形 |  | 單一基礎詞或語意不透明，維持不拆 |
| `out-chorus` | 名 |  | 單一基礎詞或語意不透明，維持不拆 |
| `fly-by-night` | 名 |  | 單一基礎詞或語意不透明，維持不拆 |
| `point-instant` | 名 |  | 單一基礎詞或語意不透明，維持不拆 |
| `stench` | 名 | 惡臭；臭 | 單一基礎詞或語意不透明，維持不拆 |
| `hem` | 感 | 褶縫；褶邊 | 單一基礎詞或語意不透明，維持不拆 |
| `after-tax` | 形 |  | 單一基礎詞或語意不透明，維持不拆 |
| `double-hearted` | 形 |  | 單一基礎詞或語意不透明，維持不拆 |
