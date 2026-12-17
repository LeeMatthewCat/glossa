# ADR-0009：Apple Silicon 本機 TTS 朗讀與 Intel 降級策略

Status: accepted

## 決策與排除理由

- **Apple Silicon（M1 起跳）採用 `FluidAudio`（`v0.18.7+`）跑本機離線 `Kokoro-82M` `ANE-v3`**：透過原生 Swift 6 / CoreML 走 Apple Neural Engine（ANE），待命常駐僅約 60–91 MB、合成峰值約 310–526 MB、熱啟動合成約 20–76 ms，優於舊版 `Legacy`（峰值 ~881 MB、延遲 ~240–300 ms），也避免引入 Python 背景伺服器或 Docker 的額外記憶體與部署負擔。
- **主力模型選定 `Kokoro-82M`（Apache 2.0）**：在免費、GPL-3.0 相容且原生支援 Glossa 5 段 `SpeechRate`（`0.72x–1.22x`）的條件下，英文自然度與發音穩定度最均衡；排除停更或授權衝突模型（Supertonic 3、Chatterbox）、體積過大或高記憶體模型（Qwen3-TTS、Orpheus 3B），以及短句有幻覺風險的模型（Marvis）。實作時須留意 `KokoroAneManager` 預設載入美式詞庫，針對英式**聲線**（`bf_*` / `bm_*`）須妥善處理英式發音對應。
- **設定頁 UI 採方案 B（引擎雙卡 ＋ 內嵌展開抽屜）**：所有下載、進度條、取消／重試、刪除釋放空間與**聲線**挑選皆集中於「設定 → 朗讀與測驗」，不彈窗打斷閱讀、不更動導覽流程。雙引擎採並排卡片切換（**系統朗讀**／**TTS 朗讀**）；模型權重採按需下載不打包進 `.app`，未下載前預設沿用**系統朗讀**；下載時呈現兩階段進度（步驟 1/2 下載 ~425 MB 可隨時取消 → 步驟 2/2 首次一次性 CoreML / ANE 編譯初始化約 10–30 秒），編譯完成後清理可刪之原始 `.mlpackage` 以減半硬碟佔用，並自動切換至 **TTS 朗讀**，同時保留隨時手動切回**系統朗讀**與「刪除模型」的能力。
- **雙引擎完整聲線、試聽暫存自動清理與嚴格單聲道中斷**：
  - **TTS 朗讀**列出全部 28 組英美**聲線**（依美式女聲 11、美式男聲 9、英式女聲 4、英式男聲 4 分組，預設 `af_heart` 隨基礎模型就緒），其餘 27 組於選取或試聽時單獨按需下載（每組 ~0.5 MB，附迷你進度條）至暫存區以便在設定頁即時比較；收合**聲線**抽屜或離開設定頁／切換分頁時，自動刪除未選用的暫存**聲線**（僅保留目前啟用**聲線**與預設 `af_heart`）。
  - **系統朗讀**列出本機已安裝的所有英文（`en-*`）系統**聲線**並依口音分組（美式英文／英式英文／其他英語）。兩套引擎各自獨立記憶上次選擇的**聲線**。
  - **嚴格單聲道試聽中斷**：在任何情況下點擊第二個**聲線**（不論已下載或正在觸發按需下載），皆須立即切斷前一段朗讀並取消未完成的舊下載，不可同時重疊播放兩個聲音。
- **閒置 3 分鐘自動卸載＋外層記憶體重播快取**：朗讀閒置 3 分鐘後呼叫 `cleanup()` 釋放神經模型記憶體（確保 8 GB RAM 機型長時間閱讀不搶記憶體、不發熱，下次喚醒約 0.1–0.7 秒，無須重新編譯）；另於模型外層維護純記憶體重播快取（不寫入硬碟、關 App 清空），採 **50 筆上限且總容量 25 MB 上限**（16-bit 24 kHz 單聲道 PCM WAV 約 48 KB/s，LRU 淘汰），重播同句／同字免喚醒模型即可 0 延遲播放。
- **Intel Mac 直接跳過本機神經模型，降級回**系統朗讀**（`AVSpeechSynthesizer`）**：macOS 15 最低支援至 Intel 機型（無 ANE），純 CPU 硬算會造成延遲與發熱；依架構條件（`arch(arm64)` vs. `arch(x86_64)`）自動分流，Intel 機型隱藏 **TTS 朗讀**區塊，維持純**系統朗讀**（同樣支援完整已安裝英文**聲線**選擇）。
- **邊界與 GPL-3.0 授權合規（已查核通過）**：`FluidAudio` 僅連結於 `ReadingApp` 層並實作既有 `SpeechSynthesizing` protocol，`ReadingCore` 維持零外部依賴以符合 ADR-0001。實測查核 `FluidAudio v0.18.7`（`swift-tools-version: 6.0`，零外部 `.package` 依賴）唯一 `.binaryTarget`（`NemoTextProcessing.xcframework`）完整 Rust 原始碼公開於 `FluidInference/text-processing-rs`（Apache-2.0），模型權重、Misaki 詞庫、BART G2P、`FastClusterWrapper`（BSD-2-Clause）與 `LuxTtsG2pResources`（GPL-3.0-or-later / CC-BY-SA-4.0 / Unlicense）全數與 GPL-3.0 相容；釋出時於 `THIRD-PARTY-NOTICES` 與設定頁「說明與教學 → 授權鳴謝」完整保留聲明及 `text-processing-rs` 原始碼連結。
