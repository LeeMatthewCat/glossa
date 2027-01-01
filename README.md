<div align="center">
  <img src="assets/readme/hero.gif" alt="Glossa — 專為 macOS 打造的英文精讀與詞彙記憶工作台" width="920" />
</div>

<p align="center">
  <strong>Glossa</strong> 是一款以 Swift 6 與 SwiftUI 打造的原生 macOS 英文閱讀與詞彙記憶工作台。<br/>
  把「聚焦句精讀、零延遲離線查詞與字根拆解、獨立詞素庫、FSRS 間隔重複、本機神經語音與多模型 AI 輔助」收斂在同一個乾淨的本機視窗裡。
</p>

<p align="center">
  <strong>繁體中文</strong> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <a href="#實機畫面一覽">實機畫面</a> ·
  <a href="#核心特色">核心特色</a> ·
  <a href="#開始使用">開始使用</a> ·
  <a href="#架構與設計細節">架構與設計細節</a> ·
  <a href="#開源鳴謝">開源鳴謝</a> ·
  <a href="#授權條款">授權條款</a>
</p>

## 實機畫面一覽

以下皆為 Glossa 實機渲染畫面（暖紙主題，亦內建淺色與深色主題）：

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="assets/readme/screenshot-reader.png" alt="聚焦句閱讀器與單字標記" width="420" /><br/>
      <strong>聚焦句精讀與熟悉度標記</strong><br/>
      <sub>上下鍵逐句切換聚焦句、展開語境翻譯，並依單字熟悉度即時呈現色彩標記。</sub>
    </td>
    <td width="50%" align="center" valign="top">
      <img src="assets/readme/screenshot-coref.png" alt="代詞連結與指代釐清" width="420" /><br/>
      <strong>指代釐清與代詞連結</strong><br/>
      <sub>點擊句中代詞（如 <code>it</code>、<code>which</code>、<code>that</code>），自動畫出青色折線指向先行詞並展開語境說明。</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="assets/readme/screenshot-vocab.png" alt="單字庫、詞條標籤與關聯詞族" width="420" /><br/>
      <strong>單字庫、詞條標籤與關聯詞族</strong><br/>
      <sub>統一管理主動單字、<code>#期中考</code>／<code>#學測</code> 標籤與考前暫存，右側同步串連其他詞性、近義字與原句出處。</sub>
    </td>
    <td width="50%" align="center" valign="top">
      <img src="assets/readme/screenshot-quiz.png" alt="FSRS 字卡測驗與原句提示" width="420" /><br/>
      <strong>FSRS 字卡測驗</strong><br/>
      <sub>帶出文章原句與高亮目標詞提示記憶，依作答回饋動態排程下一次複習時間。</sub>
    </td>
  </tr>
</table>

## 核心特色

<p align="center">
  <img src="assets/readme/feature-01-read.svg" alt="01 讀得深：聚焦句精讀、網頁與 X 長文匯入、片語與指代釐清" width="920" />
</p>

- **聚焦句閱讀**：文章以「聚焦句」為單位推進，搭配鍵盤快捷鍵（方向鍵切換、`Space` 開關查詞、`T` 展開翻譯、`R` 朗讀、`1/2/3` 標記熟悉度）維持閱讀節奏，不需頻繁切出視窗。
- **多元匯入與富文本保留**：支援貼上純文字／Markdown、直接輸入網頁連結擷取正文與圖片，也支援匯入 **X（Twitter）貼文串與長文（Articles）**，保留標題、引述、清單、本機圖片快取，並內建離線 **KaTeX 數學公式**與 **Mermaid 圖表**渲染。
- **兩層片語偵測與指代釐清**：支援連續片語與拆分式片語（例如 `take ... for granted`），先由離線詞典與已收錄片語即時初篩，背景再由文字模型逐段複核並補強漏網片語（已收錄片語永不受覆蓋）。點擊單字依「專有名詞 > 最長片語 > 指代釐清 > 單字」順序仲裁；點擊代詞時以折線直接指向同句或跨句先行詞，若先行詞超出畫面則提供邊緣跳轉按鈕。
- **專有名詞辨識與獨立收錄**：自動偵測技術術語、縮寫與版本號（如 `SQLite`、`GPT-4o`、`Claude 3.5`），並可與同拼法的一般單字分開管理。

<p align="center">
  <img src="assets/readme/feature-02-lookup.svg" alt="02 查得快：零延遲離線詞庫、詞形還原與詞族延伸" width="920" />
</p>

- **零延遲離線查詞與當句語境整合**：內建本地 SQLite 詞典並串接 macOS 系統內建詞典與離線翻譯，無網路也能即時查詞與查例句。啟用 AI 時，會直接對照離線詞典釋義將最符合當句語境的解釋置頂標示（詞典未收錄的新義則平滑補上），並提供單鍵輪詢下一個備用模型重試；遇限流冷卻或當日額度用盡時，於查詞區原地顯示倒數或平滑退回離線詞典，不彈窗打斷閱讀。
- **自動詞形還原**：點擊動詞變化、複數或比較級時自動對應回原型（lemma），單字庫不產生重複詞條。
- **離線字根拆解與詞綴詳情**：閱讀查詞與單字庫詳情頁皆內建統一的原地展開字根抽屜，純離線呈現前綴／字根／後綴切分、當下語境字面意思與白話中文語意橋接；若單字本身即為自由字根（如 `port`、`act`），會標註「本身即字根」方便展開詞族。點擊拆解條中的字根或詞綴，可即時查看詞綴核心意義、詞性／分類標籤、依熟悉度排序的**同字根詞**，並切換瀏覽**同源變體**（如 `ject` ↔ `jac`、`jet`）。
- **其他詞性與關聯字延伸**：收錄一個主動單字時，系統自動帶入詞族中的其他詞性（如 `subtle` → `subtlety`、`subtly`）與常見近義／形似關聯字，在閱讀其他文章遇到時會以淡色提示，幫助自然累積詞彙網。
- **單字庫與原句回溯**：所有收錄詞條都能反查出現過的文章原句，點一下「回到該句」直接跳回閱讀器對應位置。

<p align="center">
  <img src="assets/readme/feature-03-memory.svg" alt="03 記得牢：FSRS 間隔重複與考前暫存標籤刷題雙軌" width="920" />
</p>

- **FSRS 間隔重複演算法**：字卡測驗以 FSRS（Free Spaced Repetition Scheduler）計算每張詞卡的穩定度、難度與下次複習時間，支援目標保留率微調、錯題收尾、熟詞陪考、同字根防連考（單輪至少間隔 8–10 題）與翻面同字根錨點提示，並可隨時回退上一題修正誤按。
- **獨立詞素庫與跨頁探索**：在文章閱讀之外提供第二條系統化收字路徑，涵蓋**字根**、**前綴**與**後綴**三種分區圖鑑——字根依狀態與 A–Z 瀏覽，進入字根主頁與滿版左右翻頁大字卡（含行內詞素切分與點擊展開、多詞性釋義、例句朗讀與三段熟悉度收錄）；前綴依語意、後綴依詞性分類，提供一頁式重點整理（多義、同化變體與代表例字，可一鍵收錄）。頂部脈絡返回條打通「文章閱讀頁 ↔ 詞素庫 ↔ 單字庫／測驗」，並保留詞條首次來源出處（如「詞素庫 · ject」）。
- **字根測驗與獨立詞素測驗**：瀏覽完該字根常用字即可解鎖**字根測驗**，支援「僅考單字庫」或「全部都考（未收錄詞可於翻面順手收錄）」，直接沿用既有單字庫 FSRS 排程並與每日字卡測驗維持**當日雙向去重**，未考完退出時自動保存進度並支援當日續考。另提供以字根、前綴與後綴本身出題的**詞素測驗**（四選一選擇題），採獨立於單字庫的詞素 FSRS 排程，不與每日單字測驗互相干擾。
- **詞條標籤與考前暫存**：支援多對多詞條標籤（如 `#期中考`、`#學測`）與批次匯入。考前批次匯入的單字會先進入中性灰的「考前暫存」，直接用標籤刷題高頻抽考，不會灌爆隔天的每日 FSRS 清單；既有主動單字在標籤刷題時仍會與 FSRS 連動，避免同一天重複考。
- **考後平滑接軌長期記憶**：考前暫存的標籤在 7 天後自動接軌（亦可手動提前轉入）長期複習池，每日僅少量帶入（預設至多 2 題），考完試也能無痛把重點字轉成長期記憶。

<p align="center">
  <img src="assets/readme/feature-04-ai.svg" alt="04 AI 與本機語音：文字與決策雙模型佇列、五大功能開關與 Apple Silicon 本機神經朗讀" width="920" />
</p>

- **文字與決策雙 AI 優先佇列**：支援 Google Gemini、OpenAI、Anthropic、OpenRouter 與 Ollama／LM Studio 等本機端點，並將模型拆分為兩條獨立佇列——**文字模型**專責整句翻譯、語境詞義補全、背景片語複核與指代釐清，遇 HTTP `429` 限流自動冷卻並無縫切換下一順位；**決策模型**專責大量候選詞批次分類掃描（如自動偵測專有名詞，支援 Google 原生 `Decisions API` 零輸出 Token 判定或 JSON 分類），且清單為空時**絕不跨列退回文字模型**，避免批次掃描意外消耗文字額度。
- **五大 AI 閱讀輔助獨立開關**：AI 整句翻譯、AI 查詞與詞典補全、自動偵測專有名詞、自動偵測片語、指代釐清皆可各自獨立啟閉；關閉或未配置對應模型時自動平滑降級回離線能力（例如關閉 AI 翻譯即退回 macOS 系統離線翻譯）。
- **本機神經語音朗讀（TTS）與雙引擎降級**：Apple Silicon（M1 以上）機型內建透過 `FluidAudio` 驅動的本機離線 **Kokoro-82M（ANE-v3）**，模型採按需下載不佔打包體積，提供 **28 組英美聲線**、5 段語速、即時試聽、3 分鐘閒置自動卸載與記憶體重播快取；未下載模型前或 Intel Mac 則自動降級為 **macOS 系統朗讀**（同樣支援完整英文聲線挑選）。
- **雙模式金鑰安全與零 AI 完整運作**：支援 **macOS 鑰匙圈**與**本機加密檔**二選一儲存 API 金鑰——預設使用安全性最高的 macOS 鑰匙圈（所有供應商金鑰合併存為單一項目，因開源版本未經付費 Apple 簽章，版本更新後系統會再次要求鑰匙圈存取許可，點選一次**「永遠允許」**即可，App 亦會同步顯示授權引導）；若希望更新後不再跳出鑰匙圈授權視窗，也可於「設定 → 資料與安全」切換為本機加密檔（獨立加密並排除系統備份，換機時需重新填入）。無論哪種模式，匯出 SQLite 資料庫備份時絕不包含金鑰；未設定任何 AI 金鑰時，離線詞典、系統離線翻譯、本機／系統語音朗讀與 FSRS 測驗仍全部正常運作。

## 開始使用

<p align="center">
  <img src="assets/readme/section-quickstart.svg" alt="開始使用：區分一般下載安裝與開發者從原始碼打包" width="920" />
</p>

### 方式一：下載安裝版（一般使用者）

- **系統需求**：**macOS 15.0（Sequoia）或以上版本**（不需要安裝 Xcode 或任何開發工具）。
  - **Apple Silicon（M1 及以上）**：完整支援本機離線 `Kokoro-82M` 神經語音朗讀（於設定頁或初次導覽按需下載，約 425 MB）。
  - **Intel Mac**：完整支援所有閱讀、離線詞典、AI 與測驗功能；語音朗讀自動使用 macOS 系統語音（避免無 ANE 晶片的純 CPU 推論延遲與發熱）。
- **取得方式**：前往本倉庫的 [GitHub Releases](https://github.com/LeeMatthewCat/glossa/releases/latest) 下載最新版 `.dmg` 安裝檔（目前為 `v0.1.0` 公開預覽版），雙擊掛載後將 **Glossa** 拖入 `Applications` 資料夾即可。

> **首次開啟說明（未公證開源 App）**：Glossa 為免費開源專案，未購買付費 Apple 開發者證書進行公證。首次開啟時若 macOS 顯示「無法打開『Glossa』，因為 Apple 無法檢查其是否包含惡意軟體」，請開啟 **系統設定 → 隱私權與安全性**，拉到最下方點擊**「強制打開」**並輸入密碼即可；之後開啟皆不會再受阻擋。

### 方式二：從原始碼自行建置與打包（開發者）

如果你希望直接編譯最新版本或參與開發，才需要安裝開發工具鏈：

- **建置需求**：macOS 15.0+ 與 **Swift 6.0 工具鏈**（安裝 Xcode 或 Apple Command Line Tools：`xcode-select --install`）。

```bash
# 1. 取得原始碼
git clone https://github.com/LeeMatthewCat/glossa.git
cd glossa

# 2. 編譯並封裝為標準 macOS App（產出位於 dist/Glossa.app）
bash scripts/package-mac-app.sh

# 3. 開啟應用程式
open dist/Glossa.app
```

> **離線詞典說明**：`data/reference.sqlite`（約 46 MB）因檔案體積較大未直接納入 Git 追蹤，倉庫內附有輕量範例詞典 `data/sample_reference.sqlite` 供快速體驗與開發使用。

#### 開發者沙盒與導覽預覽

若想在不影響正式資料、不連網的情況下體驗完整片語／指代釐清流程或初次啟動導覽，可直接執行：

```bash
# 啟動隔離開發沙盒（內建範例文章與腳本化假 AI，資料獨立存放於 ~/Library/Caches/Glossa-Sandbox/）
bash scripts/run-dev-sandbox.sh

# 預覽初次啟動導覽流程
bash scripts/run-onboarding-preview.sh
```

## 架構與設計細節

Glossa 採用純 Swift 6 雙模組設計，將資料模型、排程演算法與系統介面清楚切分：`ReadingCore` 維持零外部套件依賴，直接連結系統內建 `sqlite3`；`ReadingApp` 透過 Apple 原生框架建構介面，並引入 `FluidAudio` 支援 Apple Silicon 本機神經語音朗讀、`Sparkle 2` 支援原生簽章更新，以及內嵌離線版 `KaTeX` 與 `Mermaid` 進行富文本渲染。

### 模組分層

| 模組 | 路徑 | 職責 |
| --- | --- | --- |
| **`ReadingCore`** | `Sources/ReadingCore/` | 純資料與業務邏輯層：SQLite 資料庫讀寫、文章分句與富文本區塊解析、離線詞典／詞形還原與詞素查詢、FSRS 演算法、字根與詞素測驗排程、標籤與考前暫存雙軌邏輯、多模型 AI 佇列排程與版本化快取。 |
| **`ReadingApp`** | `Sources/ReadingApp/` | macOS 原生 SwiftUI 介面層：閱讀器聚焦句排版與連線疊層（`ReaderConnectorOverlayCanvas`）、查詞語境整合與字根拆解抽屜、獨立詞素庫（字根大字卡與詞綴整理頁）、跨頁脈絡返回條、單字庫與四維篩選、字卡／字根／詞素測驗、雙引擎本機／系統語音朗讀（`CompositeSpeechService`）、Sparkle 2 原生自動更新、6 分頁設定介面、互動式初次啟動導覽、三套主題（淺色／暖紙／深色）、雙模式金鑰儲存與開發沙盒。 |

### 核心工程設計

1. **三層資料隔離與安全備份**
   - **唯讀參考詞典（`reference.sqlite`）**：隨 App 封裝，負責零延遲查詞、詞形還原、詞族關聯與離線字根／詞綴查詢（由開源母表搭配一次性離線批次對齊建置，執行期純離線查表、零 AI 延遲）。
   - **個人資料庫（`user.sqlite`）**：保存文章庫、閱讀進度、單字熟悉度與 FSRS 狀態、詞素庫瀏覽進度與續考紀錄、詞素測驗排程、詞條標籤及各項 AI 分析快取，支援單檔匯出／匯入備份。
   - **安全憑證與圖片快取**：所有 AI 供應商 API 金鑰依使用者選擇獨立存放於 macOS 鑰匙圈或本機加密檔，絕不寫入 SQLite 或個人備份檔；網頁與 X 長文圖片快取於本機獨立目錄，刪除文章時同步清理。

2. **統一富文本管線與點擊仲裁**
   - 不論輸入來源為純文字、Markdown、網頁正文或 X 貼文串／長文（`FxTwitterParser`），都會先正規化為統一的 `ArticleBlock` 結構，再切分為帶格式標記的聚焦句（`FocusUnit`）。
   - 閱讀器點擊任意詞彙時，依固定優先序 **`專有名詞 > 最長片語 > 指代釐清 > 單字`** 進行仲裁，並在下方查詞抽屜提供模式切換與左右擴展選取（支援手動框選多詞片語）。
   - 一般閱讀模式下不對片語加底線，避免滿頁線條干擾視線；點擊拆分式片語或代詞時才動態計算幾何座標並繪製非重疊連線。

3. **FSRS 記憶引擎、雙軌詞素測驗與考前暫存隔離**
   - 每個主動單字維護完整的 FSRS 狀態（`stability`、`difficulty`、`dueAt`、`reps`、`lapses`、`lastReviewAt`），並透過當日去重機制確保同一主動單字在每日測驗、字根測驗與標籤刷題之間不會同日重複升級或重複出題。
   - 每日字卡測驗內建同字根防連考（至少間隔 8–10 題）；字根測驗提供未完成中斷保護與跨午夜 1 小時續考緩衝；詞素測驗則維護完全獨立的詞素 FSRS 排程。
   - 考前暫存（`cramStaged`）與長期複習池分離，只有在標籤超過 7 天未刷題或使用者手動轉入後，才以每日上限控制的方式逐步併入 FSRS 排程。

4. **雙佇列 AI 排程、兩層片語審核與獨立快取升版**
   - 文字模型與決策模型採兩條獨立優先順序佇列：決策模型專責大量候選詞批次分類掃描（如專有名詞自動偵測，支援 Google 原生 `Decisions API` 零輸出 Token 判定），清單為空或全數冷卻時絕不跨列退回文字模型，避免意外消耗文字額度。
   - 片語偵測採「離線詞典與已收錄片語 0 ms 初篩 ＋ 背景每 5 句交由文字模型兩層複核」；送往 AI 的句子翻譯、語境詞義與指代釐清皆採用有界滑動視窗（`AIContextWindow`：文章標題＋聚焦句＋前後最多各 2 句），並依模型的 `inputTokenLimit` 自動縮減視窗，兼顧品質與 Token 成本。
   - 專有名詞偵測、片語掃描與指代釐清各自維護獨立的 `cache_version`，演算法或提示詞升級時僅針對異動的項目重新計算，不會讓其他已快取結果整批失效。

5. **本機神經 TTS 與記憶體資源控管**
   - Apple Silicon 機型於下載並完成首次 CoreML / ANE 編譯後自動清理原始 `.mlpackage` 以節省空間，閒置 3 分鐘自動卸載神經模型釋放記憶體，外層並維護 50 筆／25 MB 記憶體 LRU 重播快取，重播同句／同字免喚醒模型；透過編譯期架構分流（`arm64` vs. `x86_64`），Intel Mac 自動沿用輕量流暢的系統朗讀。
   - 介面層採圖片降採樣快取、閱讀器惰性捲動渲染、零配置單字搜尋與視窗隱藏 45 秒自動釋放快取，兼顧流暢度與低 GPU／RAM 佔用。

6. **原生視覺細節與隔離開發工具**
   - 打包腳本自動配置雙軌圖示：在 macOS 15 呈現平面圖示（`AppIcon.icns`），於 macOS 26+ 自動啟用 Liquid Glass 圖示（`Assets.car`）。
   - 內建獨立沙盒腳本（`scripts/run-dev-sandbox.sh` 與 `scripts/run-onboarding-preview.sh`），以獨立 Bundle ID、隔離資料夾與腳本化假 AI 傳輸層運行，不影響本機正式資料也不消耗真實 API 額度。

## 開源鳴謝

Glossa 的離線詞典、本機語音朗讀、原生自動更新與富文本閱讀體驗建立在以下開源專案與資料集之上：

- **離線詞典語料與建置工具**：採用 [Kaikki.org（English / Chinese Wiktionary）](https://kaikki.org/dictionary/English/)（CC BY-SA 4.0）、[Open English Wordnet](https://en-word.net/)（CC BY 4.0）、[Chinese Open Wordnet](https://bond-lab.github.io/cow/)（Princeton WordNet License）與 [colingoldberg/morphemes](https://github.com/colingoldberg/morphemes)（MIT，字根、同源變體與詞綴母表），並搭配 [lemminflect](https://github.com/bjascob/lemminflect)、[wordfreq](https://github.com/rspeer/wordfreq) 與 [OpenCC](https://github.com/BYVoid/OpenCC) 建置。
- **本機神經語音（TTS）**：Apple Silicon 機型透過 [FluidAudio](https://github.com/FluidInference/FluidAudio)（Apache-2.0）於 CoreML / ANE 執行按需下載的 [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M)（Apache-2.0，CoreML 圖結構改編自 [kokoro-coreml](https://github.com/mattmireles/kokoro-coreml)，文字正規化原始碼公開於 [text-processing-rs](https://github.com/FluidInference/text-processing-rs)）。
- **原生自動更新**：採用 [Sparkle 2](https://github.com/sparkle-project/Sparkle)（MIT）進行 macOS 版本檢測、EdDSA 簽章驗證與下載重啟。
- **離線公式與圖表渲染**：內嵌 [KaTeX](https://github.com/KaTeX/KaTeX)（MIT）與 [Mermaid](https://github.com/mermaid-js/mermaid)（MIT）。
- **記憶排程與外部解析**：字卡排程採用 [FSRS（FSRS-6）](https://github.com/open-spaced-repetition/fsrs4anki) 演算法公式與預設權重；X（Twitter）貼文串與長文匯入使用公開的 [FxTwitter](https://github.com/FixTweet/FxTwitter) API。

完整的第三方授權條款、原始碼連結與 `NOTICE` 聲明請見 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)（亦收錄於 App「設定 → 關於」）。

## 授權條款

本專案採用 [GNU General Public License v3.0（GPL v3）](LICENSE) 授權釋出。
