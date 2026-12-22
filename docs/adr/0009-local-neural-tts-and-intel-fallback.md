# ADR-0009：Apple Silicon 本機 TTS 朗讀與 Intel 降級策略

Status: accepted

## 決策與排除理由

下載狀態機、聲線抽屜、快取上限與測試以 `NeuralTTSBackend.swift`、`CompositeSpeechService.swift` 與 `Phase52*Tests` 為準。本紀錄保留不可隨意翻案的產品與合規判斷：

- **Apple Silicon 採 `FluidAudio`（`Kokoro-82M` `ANE-v3`）走原生 ANE**：排除 Python／Docker 方案與授權衝突、過大或短句幻覺模型（Supertonic 3、Chatterbox、Qwen3-TTS、Orpheus 3B、Marvis）；實作須保留英式**聲線**（`bf_*` / `bm_*`）對應發音處理。
- **按需下載、設定頁集中管理與單聲道中斷**：權重絕不打包進 `.app`，未下載前預設**系統朗讀**；下載與**聲線**挑選集中於「設定 → 朗讀與測驗」，不彈窗打斷閱讀或更動導覽；離開設定頁自動清掉未選用試聽暫存**聲線**；切換**聲線**須嚴格中斷前一段播放與舊下載。
- **閒置自動卸載＋純記憶體重播快取**：為確保 8 GB 機型不搶記憶體、不發熱，閒置後卸載神經模型，外層重播快取僅駐留記憶體（絕不寫入硬碟）。
- **Intel Mac 直接降級回**系統朗讀****：macOS 15 最低支援至無 ANE 的 Intel 機型，純 CPU 推論易發熱卡頓；`ReadingCore` 維持零外部依賴且 `ReadingApp` 中 `import FluidAudio` 須以 `#if arch(arm64)` 隔離（`ArchitectureGuardTests` 守門）。
- **GPL-3.0 授權合規**：`FluidAudio` 及其相依元件（`NemoTextProcessing`／`text-processing-rs`、`Kokoro-82M`、`FastClusterWrapper`、`LuxTtsG2pResources`）皆與 GPL-3.0 相容；釋出須保留 `THIRD-PARTY-NOTICES.md` 與設定頁授權鳴謝（`Phase52LicenseAndComplianceGuardTests` 守門）。
