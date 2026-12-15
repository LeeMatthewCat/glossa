# ADR-0009：Apple Silicon 本機神經朗讀與 Intel 降級策略

Status: accepted

## 決策與排除理由

- **Apple Silicon（M1 起跳）採用 `FluidAudio` 跑本機離線 `Kokoro-82M`**：透過原生 Swift 6 / CoreML 走 Apple Neural Engine（ANE），維持低延遲、省電且不發熱，避免引入 Python 背景伺服器或 Docker 的額外記憶體與部署負擔。
- **主力模型選定 `Kokoro-82M`（Apache 2.0）**：在免費、GPL-3.0 相容、體積輕量且原生支援 Glossa 5 段 `SpeechRate`（`0.72x–1.22x`）的條件下，英文自然度與發音穩定度最均衡；排除停更或授權衝突模型（Supertonic 3、Chatterbox）、體積過大或高記憶體模型（Qwen3-TTS、Orpheus 3B），以及短句有幻覺風險的模型（Marvis）。
- **模型權重採 App 內按需下載，不打包進 `.app`**：權重存放於使用者本機資料目錄，避免膨脹安裝包體積；未下載完成或離線初次使用前可平滑沿用系統朗讀。
- **內建閒置自動卸載機制**：朗讀閒置數分鐘後自動釋放神經模型記憶體，確保 8 GB RAM 的入門機型（如 M1 MacBook Air）長時間閱讀時不與其他應用搶記憶體、不卡頓也不發熱。
- **Intel Mac 直接跳過本機神經模型，降級回 macOS 內建 `AVSpeechSynthesizer`**：macOS 15 最低支援至 Intel 機型（無 ANE、不支援 MLX），純 CPU 硬算神經語音會導致明顯延遲與風扇狂轉；依架構條件（`arch(arm64)` vs. `arch(x86_64)`）自動分流，確保最低支援設備也能穩定不發熱。
- **邊界與授權約束**：`FluidAudio` 僅連結於 `ReadingApp` 層並實作既有 `SpeechSynthesizing` protocol，`ReadingCore` 維持零外部依賴以符合 ADR-0001；實際引入前須確認 `FluidAudio` 的 `Package.swift` 二進位目標皆具相容授權與對應原始碼，嚴格滿足 GPL-3.0 義務。
