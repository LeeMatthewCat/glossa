import Foundation
import ReadingCore

/// Phase 7-6 (#214): 主畫面精簡 Kokoro 聲線選擇浮層的口音篩選分段。
public enum KokoroVoiceAccentFilter: String, CaseIterable, Hashable, Sendable, Identifiable {
    case all
    case american
    case british

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "全部"
        case .american: return "美式"
        case .british: return "英式"
        }
    }
}

/// Phase 7-6 (#214): 精簡浮層中的 6 列精選 Kokoro 聲線（對齊 `#s18MainAppPersistentNotice`）。
public struct KokoroQuickVoiceOption: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let subtitle: String
    public let accent: KokoroVoiceAccentFilter
    public let isDefault: Bool

    public init(
        id: String,
        displayName: String,
        subtitle: String,
        accent: KokoroVoiceAccentFilter,
        isDefault: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.subtitle = subtitle
        self.accent = accent
        self.isDefault = isDefault
    }

    public static let curatedOptions: [KokoroQuickVoiceOption] = [
        KokoroQuickVoiceOption(id: "af_heart", displayName: "Heart", subtitle: "美式・自然溫潤", accent: .american, isDefault: true),
        KokoroQuickVoiceOption(id: "af_bella", displayName: "Bella", subtitle: "美式・清晰柔和", accent: .american),
        KokoroQuickVoiceOption(id: "am_adam", displayName: "Adam", subtitle: "美式・沉穩男聲", accent: .american),
        KokoroQuickVoiceOption(id: "bm_george", displayName: "George", subtitle: "英式・醇厚書房", accent: .british),
        KokoroQuickVoiceOption(id: "bf_emma", displayName: "Emma", subtitle: "英式・知性明快", accent: .british),
        KokoroQuickVoiceOption(id: "am_michael", displayName: "Michael", subtitle: "美式・俐落新聞", accent: .american)
    ]

    public static func filtered(by filter: KokoroVoiceAccentFilter) -> [KokoroQuickVoiceOption] {
        switch filter {
        case .all:
            return curatedOptions
        case .american, .british:
            return curatedOptions.filter { $0.accent == filter }
        }
    }
}

// MARK: - Main App Onboarding Kokoro Handoff & Voice Picker (#214)

extension AppState {
    public static let kokoroOnboardingNoticeId = "glossa.kokoro.onboardingDownload"

    public static let cancelKokoroDownloadConfirmSpec = GlossaConfirmModalSpec(
        title: "確定要取消下載 Kokoro-82M？",
        message: "取消後將中止背景下載並維持使用 macOS 系統朗讀；之後仍可隨時在「設定 → 朗讀與測驗」重新下載。",
        confirmTitle: "確認取消下載",
        cancelTitle: "繼續下載",
        role: .destructive
    )

    public var kokoroVoicePickerDownloadingVoiceId: String? {
        compositeSpeechService?.downloadingVoiceId
    }

    public var kokoroVoicePickerDownloadProgress: Double {
        compositeSpeechService?.voiceDownloadProgress ?? 0
    }

    public var kokoroVoicePickerFailedVoiceId: String? {
        compositeSpeechService?.failedVoiceDownloadId
    }

    public var kokoroVoicePickerErrorMessage: String? {
        compositeSpeechService?.voiceDownloadError
    }

    public var kokoroVoicePickerPreviewingVoiceId: String? {
        guard let composite = compositeSpeechService,
              composite.isSpeaking,
              composite.downloadingVoiceId == nil
        else {
            return nil
        }
        return composite.previewingVoiceId
    }

    public func isKokoroVoiceDownloaded(_ voiceId: String) -> Bool {
        if voiceId == NeuralVoiceCatalog.defaultVoiceId {
            return true
        }
        return compositeSpeechService?.downloadedNeuralVoices.contains(voiceId) ?? false
    }

    /// 導覽結束進入主畫面後，無縫接手導覽期間啟動的 Kokoro-82M 背景下載或已就緒提示小卡。
    public func beginOnboardingKokoroHandoff(
        downloadController: any OnboardingTTSDownloadControlling,
        onReadyForSandbox: (@MainActor () -> Void)? = nil
    ) {
        let currentState = downloadController.downloadState
        let shouldTrack: Bool = {
            switch currentState {
            case .downloading, .compiling, .failed:
                return true
            case .ready(let installedBeforeOnboarding):
                return !installedBeforeOnboarding
            case .notInstalled:
                return false
            }
        }()

        guard shouldTrack else {
            endOnboardingKokoroHandoff()
            return
        }

        kokoroHandoffDownloadController = downloadController
        onKokoroHandoffReadyForSandbox = onReadyForSandbox
        isTrackingOnboardingKokoroHandoff = true
        downloadController.onDownloadStateChanged = { [weak self] next in
            self?.handleOnboardingKokoroDownloadStateChanged(next)
        }
        handleOnboardingKokoroDownloadStateChanged(currentState, forceSync: true)
    }

    /// 結束主畫面 Kokoro 接手追蹤、關閉浮層與取消確認窗，並清除小卡。
    public func endOnboardingKokoroHandoff() {
        if isKokoroVoicePickerPresented {
            cleanupTemporaryNeuralVoices(stopActivePreview: true)
        }
        isKokoroVoicePickerPresented = false
        isCancelKokoroDownloadConfirmPresented = false
        isTrackingOnboardingKokoroHandoff = false
        kokoroHandoffDownloadState = .notInstalled
        kokoroHandoffDownloadController = nil
        onKokoroHandoffReadyForSandbox = nil
        sidebarNotices.dismiss(id: Self.kokoroOnboardingNoticeId, notify: false)
    }

    private func handleOnboardingKokoroDownloadStateChanged(
        _ nextState: OnboardingKokoroDownloadState,
        forceSync: Bool = false
    ) {
        guard isTrackingOnboardingKokoroHandoff else { return }

        let previousState = kokoroHandoffDownloadState
        if case .ready(installedBeforeOnboarding: false) = nextState {
            if forceSync || previousState != nextState {
                kokoroNoticeWaveToken += 1
            }
        } else if case .failed = nextState {
            let wasFailed = previousState.isFailed
            if forceSync || !wasFailed {
                kokoroNoticeShakeToken += 1
            }
        }

        kokoroHandoffDownloadState = nextState
        if !nextState.isBusy {
            isCancelKokoroDownloadConfirmPresented = false
        }
        if case .ready(installedBeforeOnboarding: false) = nextState {
            onKokoroHandoffReadyForSandbox?()
        }
        syncOnboardingKokoroNoticeCard()
    }

    /// 依目前接手的下載狀態同步左側欄左下角 `SidebarNoticeQueue` 卡片。
    public func syncOnboardingKokoroNoticeCard() {
        guard isTrackingOnboardingKokoroHandoff else { return }
        let totalMB = Int(Double(NeuralTTSModelState.expectedDownloadBytes) / (1024.0 * 1024.0))

        switch kokoroHandoffDownloadState {
        case .downloading(let progress, let received, let total):
            let denom = max(1, total)
            let receivedMB = Int((Double(received) / Double(denom) * Double(totalMB)).rounded())
            sidebarNotices.upsert(
                SidebarNoticeItem(
                    id: Self.kokoroOnboardingNoticeId,
                    payload: .task(
                        title: "下載 Kokoro-82M",
                        state: .downloading(
                            progress: progress,
                            remainingText: "\(receivedMB)/\(totalMB) MB",
                            canPause: false
                        )
                    )
                ),
                handlers: SidebarNoticeActionHandlers(
                    onCancel: { [weak self] in
                        self?.requestCancelKokoroDownloadFromMainApp()
                    }
                ),
                atFront: true
            )

        case .compiling(let progress):
            sidebarNotices.upsert(
                SidebarNoticeItem(
                    id: Self.kokoroOnboardingNoticeId,
                    payload: .task(
                        title: "下載 Kokoro-82M",
                        state: .downloading(
                            progress: progress,
                            remainingText: "最佳化編譯中…",
                            canPause: false
                        )
                    )
                ),
                handlers: SidebarNoticeActionHandlers(
                    onCancel: { [weak self] in
                        self?.requestCancelKokoroDownloadFromMainApp()
                    }
                ),
                atFront: true
            )

        case .failed(let message):
            sidebarNotices.upsert(
                SidebarNoticeItem(
                    id: Self.kokoroOnboardingNoticeId,
                    payload: .task(
                        title: "下載 Kokoro-82M 失敗",
                        state: .failed(
                            message: message,
                            retryTitle: "重試",
                            shakeToken: kokoroNoticeShakeToken
                        )
                    )
                ),
                handlers: SidebarNoticeActionHandlers(
                    onCancel: { [weak self] in
                        self?.confirmCancelKokoroDownloadFromMainApp()
                    },
                    onRetry: { [weak self] in
                        self?.retryKokoroDownloadFromMainApp()
                    }
                ),
                atFront: true
            )

        case .ready(installedBeforeOnboarding: false):
            sidebarNotices.upsert(
                SidebarNoticeItem(
                    id: Self.kokoroOnboardingNoticeId,
                    payload: .task(
                        title: "Kokoro-82M 已就緒",
                        state: .completed(
                            primaryActionTitle: "選擇朗讀聲線 ›",
                            waveToken: kokoroNoticeWaveToken
                        )
                    )
                ),
                handlers: SidebarNoticeActionHandlers(
                    onPrimaryAction: { [weak self] in
                        self?.openKokoroVoicePicker()
                    }
                ),
                atFront: true
            )

        case .ready(installedBeforeOnboarding: true), .notInstalled:
            endOnboardingKokoroHandoff()
        }
    }

    public func requestCancelKokoroDownloadFromMainApp() {
        guard kokoroHandoffDownloadState.isBusy else { return }
        isCancelKokoroDownloadConfirmPresented = true
    }

    public func dismissCancelKokoroDownloadConfirmFromMainApp() {
        isCancelKokoroDownloadConfirmPresented = false
    }

    public func confirmCancelKokoroDownloadFromMainApp() {
        isCancelKokoroDownloadConfirmPresented = false
        let controller = kokoroHandoffDownloadController
        endOnboardingKokoroHandoff()
        controller?.cancelDownload()
    }

    public func retryKokoroDownloadFromMainApp() {
        guard isTrackingOnboardingKokoroHandoff, !kokoroHandoffDownloadState.isBusy else { return }
        kokoroHandoffDownloadController?.retryDownload()
    }

    // MARK: - Voice Picker Popover Actions

    public func openKokoroVoicePicker() {
        kokoroVoicePickerFilter = .all
        if KokoroQuickVoiceOption.curatedOptions.contains(where: { $0.id == preferences.neuralSpeechVoiceId }) {
            kokoroVoicePickerSelectedVoiceId = preferences.neuralSpeechVoiceId
        } else {
            kokoroVoicePickerSelectedVoiceId = NeuralVoiceCatalog.defaultVoiceId
        }
        compositeSpeechService?.clearVoiceDownloadError()
        isKokoroVoicePickerPresented = true
    }

    public func selectKokoroVoicePickerFilter(_ filter: KokoroVoiceAccentFilter) {
        kokoroVoicePickerFilter = filter
    }

    public func selectKokoroVoicePickerOption(_ voiceId: String) {
        kokoroVoicePickerSelectedVoiceId = voiceId
        compositeSpeechService?.downloadNeuralVoiceSilently(voiceId)
    }

    public func previewKokoroVoicePickerOption(
        _ voiceId: String,
        sampleText: String? = nil
    ) {
        compositeSpeechService?.previewNeuralVoice(
            voiceId,
            sampleText: sampleText ?? SettingsView.speechPreviewSentence
        )
    }

    public func dismissKokoroVoicePicker() {
        guard isKokoroVoicePickerPresented else { return }
        isKokoroVoicePickerPresented = false
        cleanupTemporaryNeuralVoices(stopActivePreview: true)
    }

    public func confirmKokoroVoicePicker() {
        let chosenVoiceId = kokoroVoicePickerSelectedVoiceId
        let shouldEnableLocalNeural = supportsLocalNeuralTTS
            && (neuralTTSModelState.isReady || kokoroHandoffDownloadState.isReady)

        // 先更新偏好讓 composite.neuralVoiceId 對齊最終選擇，再清理未選用的暫存聲線。
        updatePreferences { prefs in
            prefs.neuralSpeechVoiceId = chosenVoiceId
            if shouldEnableLocalNeural {
                prefs.speechEngine = .localNeural
            }
        }
        cleanupTemporaryNeuralVoices(stopActivePreview: true)
        endOnboardingKokoroHandoff()
    }
}
