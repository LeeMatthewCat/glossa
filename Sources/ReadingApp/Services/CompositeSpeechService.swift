import AppKit
import Foundation
import Observation
import ReadingCore

/// 複合朗讀服務：統一實作 `SpeechSynthesizing`，整合「系統朗讀」與「本機離線 TTS 朗讀」，
/// 並管理 50 筆／25 MB 記憶體重播快取、3 分鐘閒置自動卸載、模型兩階段下載／編譯／刪除與聲線按需試聽清理。
@MainActor @Observable
public final class CompositeSpeechService: SpeechSynthesizing, OnboardingSystemVoiceProviding {
    public private(set) var isSpeaking: Bool = false
    public private(set) var currentText: String? = nil
    public var speechRate: SpeechRate = .standard {
        didSet {
            systemSpeech.speechRate = speechRate
        }
    }
    public var onSpeakingStateChanged: (@MainActor (Bool) -> Void)? = nil

    public let platformCapabilities: SpeechPlatformCapabilities
    public let systemSpeech: SystemSpeechService

    /// 偏好引擎（與 `AppPreferences.speechEngine` 同步）。
    public var preferredEngine: SpeechEngineKind = .system
    /// 系統朗讀所選聲線（與 `AppPreferences.systemSpeechVoiceId` 同步）。
    public var systemVoiceId: String? = nil {
        didSet {
            systemSpeech.selectedVoiceIdentifier = systemVoiceId
        }
    }
    /// TTS 朗讀所選聲線（與 `AppPreferences.neuralSpeechVoiceId` 同步，預設 `af_heart`）。
    public var neuralVoiceId: String = NeuralVoiceCatalog.defaultVoiceId

    /// 本機 TTS 模型生命週期狀態機。
    public private(set) var modelState: NeuralTTSModelState = .notDownloaded {
        didSet {
            onModelStateChanged?(modelState)
        }
    }
    /// 模型狀態變更回呼（供導覽背景下載橋接同步進度與完成狀態）。
    public var onModelStateChanged: (@MainActor (NeuralTTSModelState) -> Void)? = nil
    /// 本機磁碟上已下載的 TTS 聲線 ID（含預設 `af_heart`）。
    public private(set) var downloadedNeuralVoices: Set<String> = []
    /// 目前正在按需下載試聽的 TTS 聲線 ID（無則 nil）。
    public private(set) var downloadingVoiceId: String? = nil
    /// 目前正在按需下載的 TTS 聲線進度（0...1）。
    public private(set) var voiceDownloadProgress: Double = 0
    /// 聲線按需下載錯誤訊息（若有）。
    public private(set) var voiceDownloadError: String? = nil
    /// 最近一次按需下載失敗的聲線 ID（供浮層於該選項正下方顯示錯誤提示）。
    public private(set) var failedVoiceDownloadId: String? = nil
    /// 神經模型目前是否常駐於記憶體（閒置 3 分鐘自動卸載後為 false）。
    public private(set) var isNeuralModelLoadedInMemory: Bool = false
    /// 目前進行中的試聽聲線 ID（供設定頁顯示播放中狀態）。
    public private(set) var previewingVoiceId: String? = nil

    /// 外層純記憶體重播快取（50 筆上限、25 MB 總容量上限，不落磁碟）。
    public private(set) var audioCache: NeuralTTSAudioCache

    private let neuralBackend: any NeuralTTSBackend
    private let timerScheduler: any SpeechTimerScheduling
    private let idleUnloadTimeoutSeconds: TimeInterval

    private var playbackSessionId: UInt64 = 0
    private var modelOperationId: UInt64 = 0
    private var activeSpeechTask: Task<Void, Never>? = nil
    private var activeModelDownloadTask: Task<Void, Never>? = nil
    private var activeModelCleanupTask: Task<Void, Never>? = nil
    private var activeVoiceDownloadTask: Task<Void, Never>? = nil
    private var pendingPreviewTextAfterVoiceDownload: String? = nil
    private var idleUnloadTimer: (any SpeechCancellable)? = nil
    private var activeSynthesisCount: Int = 0
    @ObservationIgnored private nonisolated(unsafe) var didHideObserver: (any NSObjectProtocol)? = nil
    @ObservationIgnored private nonisolated(unsafe) var memoryPressureSource: (any DispatchSourceMemoryPressure)? = nil

    /// 實際生效的朗讀引擎（Intel 或模型尚未就緒時自動維持系統朗讀）。
    public var effectiveEngine: SpeechEngineKind {
        guard platformCapabilities.supportsLocalNeuralTTS,
              preferredEngine == .localNeural,
              modelState.isReady
        else {
            return .system
        }
        return .localNeural
    }

    public var isSynthesizingOrSpeaking: Bool {
        isSpeaking || activeSynthesisCount > 0
    }

    public static func makeDefault(
        modelsDirectory: URL? = nil,
        platformCapabilities: SpeechPlatformCapabilities = .current
    ) -> CompositeSpeechService {
        let backend: any NeuralTTSBackend
        #if arch(arm64)
        if platformCapabilities.supportsLocalNeuralTTS {
            backend = FluidAudioKokoroBackend(
                modelsDirectory: modelsDirectory ?? FluidAudioKokoroBackend.defaultModelsDirectory()
            )
        } else {
            backend = UnsupportedNeuralTTSBackend()
        }
        #else
        backend = UnsupportedNeuralTTSBackend()
        #endif
        return CompositeSpeechService(
            systemSpeech: SystemSpeechService(),
            neuralBackend: backend,
            platformCapabilities: platformCapabilities
        )
    }

    public init(
        systemSpeech: SystemSpeechService = SystemSpeechService(),
        neuralBackend: any NeuralTTSBackend,
        platformCapabilities: SpeechPlatformCapabilities = .current,
        timerScheduler: any SpeechTimerScheduling = TaskSpeechTimerScheduler(),
        idleUnloadTimeoutSeconds: TimeInterval = 180,
        maxCacheEntries: Int = 50,
        maxCacheBytes: Int = 25 * 1024 * 1024
    ) {
        self.systemSpeech = systemSpeech
        self.neuralBackend = neuralBackend
        self.platformCapabilities = platformCapabilities
        self.timerScheduler = timerScheduler
        self.idleUnloadTimeoutSeconds = idleUnloadTimeoutSeconds
        self.audioCache = NeuralTTSAudioCache(maxEntries: maxCacheEntries, maxBytes: maxCacheBytes)

        if platformCapabilities.supportsLocalNeuralTTS {
            self.modelState = neuralBackend.inspectInitialModelState()
            self.downloadedNeuralVoices = neuralBackend.downloadedVoiceIds()
        } else {
            self.modelState = .notDownloaded
            self.downloadedNeuralVoices = []
        }

        systemSpeech.onSpeakingStateChanged = { [weak self] speaking in
            guard let self else { return }
            if !speaking, self.isSpeaking, self.activeSpeechTask == nil {
                self.finishSpeakingState()
            }
        }

        didHideObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didHideNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.releaseIdleResources(clearAudioCache: true)
            }
        }

        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        pressure.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                await self?.releaseIdleResources(clearAudioCache: true)
            }
        }
        pressure.resume()
        memoryPressureSource = pressure
    }

    deinit {
        if let observer = didHideObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        memoryPressureSource?.cancel()
    }

    public func releaseIdleResources(clearAudioCache: Bool = false) async {
        cancelIdleUnloadTimer()
        if clearAudioCache {
            audioCache.clear()
        } else {
            audioCache.trimToRecent(maxEntries: 4, maxBytes: 2 * 1024 * 1024)
        }
        guard isNeuralModelLoadedInMemory, !isSynthesizingOrSpeaking else { return }
        await neuralBackend.cleanupLoadedModels()
        if !isSynthesizingOrSpeaking {
            isNeuralModelLoadedInMemory = false
        }
    }

    /// 同步使用者偏好設定至複合朗讀服務。
    public func applyPreferences(_ prefs: AppPreferences) {
        speechRate = prefs.speechRate
        preferredEngine = platformCapabilities.supportsLocalNeuralTTS ? prefs.speechEngine : .system
        systemVoiceId = prefs.systemSpeechVoiceId
        neuralVoiceId = prefs.neuralSpeechVoiceId
    }

    public func availableSystemVoices() -> [SystemVoiceDescriptor] {
        systemSpeech.availableVoices()
    }

    public func availableOnboardingSystemVoices() -> [SystemVoiceDescriptor] {
        availableSystemVoices()
    }

    public var selectedSystemVoiceId: String? {
        get { systemVoiceId }
        set { systemVoiceId = newValue }
    }

    public func speakWithSystemVoice(_ text: String, voiceIdentifier: String?) {
        systemVoiceId = voiceIdentifier
        systemSpeech.speechRate = speechRate
        speakWithSystem(text: text.trimmingCharacters(in: .whitespacesAndNewlines), voiceOverride: voiceIdentifier, isVoicePreview: true)
    }

    public func resolvedSystemVoiceDescriptor() -> SystemVoiceDescriptor? {
        let voices = availableSystemVoices()
        guard let id = systemSpeech.resolvedVoiceIdentifier(preferred: systemVoiceId) else {
            return nil
        }
        return voices.first(where: { $0.id == id })
    }

    // MARK: - SpeechSynthesizing

    public func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if effectiveEngine == .localNeural {
            speakWithNeural(text: trimmed, voiceId: neuralVoiceId, isVoicePreview: false)
        } else {
            speakWithSystem(text: trimmed, voiceOverride: nil, isVoicePreview: false)
        }
    }

    public func toggleSpeak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if isSpeaking && currentText == trimmed {
            stop()
        } else {
            speak(trimmed)
        }
    }

    public func stop() {
        let wasActive = isSpeaking
            || currentText != nil
            || previewingVoiceId != nil
            || activeSpeechTask != nil
            || activeVoiceDownloadTask != nil
            || downloadingVoiceId != nil
        guard wasActive else { return }
        _ = beginNewPlaybackSession()
        if previewingVoiceId != nil {
            previewingVoiceId = nil
        }
        finishSpeakingState()
        scheduleIdleUnloadIfNeeded()
    }

    @discardableResult
    private func beginNewPlaybackSession() -> UInt64 {
        playbackSessionId &+= 1
        activeSpeechTask?.cancel()
        activeSpeechTask = nil
        cancelActiveVoiceDownload()
        systemSpeech.stop()
        neuralBackend.stopAudioPlayback()
        return playbackSessionId
    }

    // MARK: - Voice Preview & Strict Single-Channel Interruption (#124)

    public func previewSystemVoice(_ voiceId: String?, sampleText: String) {
        let trimmed = sampleText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        speakWithSystem(text: trimmed, voiceOverride: voiceId, isVoicePreview: true)
    }

    /// 嚴格單聲道試聽：切換任一 TTS 聲線時立即切斷前一段朗讀並取消未完成的舊聲線下載。
    public func selectAndPreviewNeuralVoice(
        _ voiceId: String,
        sampleText: String,
        onVoiceSelected: @escaping @MainActor (String) -> Void
    ) {
        guard platformCapabilities.supportsLocalNeuralTTS, modelState.isReady else { return }
        let trimmed = sampleText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // 立即切斷任何既有聲音與舊聲線下載（嚴格單聲道中斷）
        let session = beginNewPlaybackSession()
        voiceDownloadError = nil
        failedVoiceDownloadId = nil

        let needsDownload = voiceId != NeuralVoiceCatalog.defaultVoiceId && !downloadedNeuralVoices.contains(voiceId)
        if !needsDownload {
            neuralVoiceId = voiceId
            onVoiceSelected(voiceId)
            speakWithNeural(text: trimmed, voiceId: voiceId, isVoicePreview: true, reuseSession: session)
            return
        }

        downloadingVoiceId = voiceId
        voiceDownloadProgress = 0.05
        previewingVoiceId = voiceId
        currentText = trimmed
        isSpeaking = true
        onSpeakingStateChanged?(true)

        activeVoiceDownloadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.neuralBackend.ensureVoiceDownloaded(voiceId) { [weak self] progress in
                    guard let self, self.playbackSessionId == session else { return }
                    self.voiceDownloadProgress = min(1.0, max(0.0, progress))
                }
                guard !Task.isCancelled, self.playbackSessionId == session else { return }
                self.downloadedNeuralVoices.insert(voiceId)
                self.downloadingVoiceId = nil
                self.voiceDownloadProgress = 0
                self.activeVoiceDownloadTask = nil
                self.neuralVoiceId = voiceId
                onVoiceSelected(voiceId)
                self.speakWithNeural(text: trimmed, voiceId: voiceId, isVoicePreview: true, reuseSession: session)
            } catch is CancellationError {
                guard self.playbackSessionId == session else { return }
                self.downloadingVoiceId = nil
                self.voiceDownloadProgress = 0
                self.activeVoiceDownloadTask = nil
                self.previewingVoiceId = nil
                self.finishSpeakingState()
            } catch {
                guard self.playbackSessionId == session else { return }
                self.downloadingVoiceId = nil
                self.voiceDownloadProgress = 0
                self.activeVoiceDownloadTask = nil
                self.previewingVoiceId = nil
                self.failedVoiceDownloadId = voiceId
                self.voiceDownloadError = "無法下載聲線：\(Self.friendlyErrorMessage(for: error))"
                self.finishSpeakingState()
            }
        }
    }

    /// 清除先前按需下載聲線的錯誤訊息與失敗目標。
    public func clearVoiceDownloadError() {
        voiceDownloadError = nil
        failedVoiceDownloadId = nil
    }

    /// 僅供獨立「Glossa 導覽預覽」沙盒使用：於模擬劇本完成後同步模型就緒態，不碰真實磁碟或網路。
    public func applySimulatedModelReadyForSandbox(
        diskSizeBytes: Int64 = NeuralTTSModelState.expectedDownloadBytes
    ) {
        modelState = .ready(diskSizeBytes: diskSizeBytes)
        downloadedNeuralVoices = neuralBackend.downloadedVoiceIds().union([NeuralVoiceCatalog.defaultVoiceId])
    }

    /// 靜音選取聲線：若尚未下載則於背景抓取聲線小檔並回報進度，絕不自動發聲也不修改 `neuralVoiceId`。
    public func downloadNeuralVoiceSilently(_ voiceId: String) {
        guard platformCapabilities.supportsLocalNeuralTTS, modelState.isReady else { return }
        voiceDownloadError = nil
        failedVoiceDownloadId = nil

        if voiceId == NeuralVoiceCatalog.defaultVoiceId || downloadedNeuralVoices.contains(voiceId) {
            if downloadingVoiceId != nil && downloadingVoiceId != voiceId {
                cancelActiveVoiceDownload()
            }
            return
        }

        if downloadingVoiceId == voiceId && activeVoiceDownloadTask != nil {
            return
        }

        let session = beginNewPlaybackSession()
        previewingVoiceId = nil
        finishSpeakingState()
        downloadingVoiceId = voiceId
        voiceDownloadProgress = 0.05
        pendingPreviewTextAfterVoiceDownload = nil
        launchNeuralVoiceDownloadTask(voiceId: voiceId, session: session)
    }

    /// 獨立試聽指定聲線：不修改 `neuralVoiceId`；若該聲線正在靜音下載則原地升級為完成後播音，不重新下載。
    public func previewNeuralVoice(_ voiceId: String, sampleText: String) {
        guard platformCapabilities.supportsLocalNeuralTTS, modelState.isReady else { return }
        let trimmed = sampleText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if isSpeaking && previewingVoiceId == voiceId && downloadingVoiceId == nil {
            stop()
            return
        }

        if downloadingVoiceId == voiceId && activeVoiceDownloadTask != nil {
            voiceDownloadError = nil
            failedVoiceDownloadId = nil
            pendingPreviewTextAfterVoiceDownload = trimmed
            previewingVoiceId = voiceId
            return
        }

        let session = beginNewPlaybackSession()
        voiceDownloadError = nil
        failedVoiceDownloadId = nil
        pendingPreviewTextAfterVoiceDownload = nil

        let needsDownload = voiceId != NeuralVoiceCatalog.defaultVoiceId && !downloadedNeuralVoices.contains(voiceId)
        if !needsDownload {
            speakWithNeural(text: trimmed, voiceId: voiceId, isVoicePreview: true, reuseSession: session)
            return
        }

        downloadingVoiceId = voiceId
        voiceDownloadProgress = 0.05
        previewingVoiceId = voiceId
        pendingPreviewTextAfterVoiceDownload = trimmed
        currentText = trimmed
        isSpeaking = true
        onSpeakingStateChanged?(true)
        launchNeuralVoiceDownloadTask(voiceId: voiceId, session: session)
    }

    private func launchNeuralVoiceDownloadTask(voiceId: String, session: UInt64) {
        activeVoiceDownloadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.neuralBackend.ensureVoiceDownloaded(voiceId) { [weak self] progress in
                    guard let self, self.playbackSessionId == session else { return }
                    self.voiceDownloadProgress = min(1.0, max(0.0, progress))
                }
                guard !Task.isCancelled, self.playbackSessionId == session else { return }
                self.downloadedNeuralVoices.insert(voiceId)
                let pendingPreview = self.pendingPreviewTextAfterVoiceDownload
                self.downloadingVoiceId = nil
                self.voiceDownloadProgress = 0
                self.activeVoiceDownloadTask = nil
                self.pendingPreviewTextAfterVoiceDownload = nil
                if let sampleText = pendingPreview {
                    self.speakWithNeural(text: sampleText, voiceId: voiceId, isVoicePreview: true, reuseSession: session)
                } else {
                    self.scheduleIdleUnloadIfNeeded()
                }
            } catch is CancellationError {
                guard self.playbackSessionId == session else { return }
                self.downloadingVoiceId = nil
                self.voiceDownloadProgress = 0
                self.activeVoiceDownloadTask = nil
                self.pendingPreviewTextAfterVoiceDownload = nil
                self.previewingVoiceId = nil
                self.finishSpeakingState()
            } catch {
                guard self.playbackSessionId == session else { return }
                self.downloadingVoiceId = nil
                self.voiceDownloadProgress = 0
                self.activeVoiceDownloadTask = nil
                self.pendingPreviewTextAfterVoiceDownload = nil
                self.previewingVoiceId = nil
                self.failedVoiceDownloadId = voiceId
                self.voiceDownloadError = "無法下載聲線：\(Self.friendlyErrorMessage(for: error))"
                self.finishSpeakingState()
            }
        }
    }

    /// 收合聲線抽屜、切換設定分頁或離開設定頁時，自動清理未選用的暫存 TTS 聲線並停止進行中的試聽。
    public func cleanupTemporaryNeuralVoices(stopActivePreview: Bool = true) {
        failedVoiceDownloadId = nil
        if stopActivePreview && (previewingVoiceId != nil || activeVoiceDownloadTask != nil) {
            stop()
        } else {
            cancelActiveVoiceDownload()
        }
        guard platformCapabilities.supportsLocalNeuralTTS, modelState.isReady else { return }
        let kept: Set<String> = [NeuralVoiceCatalog.defaultVoiceId, neuralVoiceId]
        neuralBackend.cleanupUnusedVoices(keeping: kept)
        downloadedNeuralVoices = neuralBackend.downloadedVoiceIds()
    }

    // MARK: - Model Lifecycle (#123: Download -> Compile -> Ready / Cancel / Retry / Delete)

    public func startModelDownload(
        autoSwitchEngineOnReady: Bool = true,
        onReadyAutoSwitch: @escaping @MainActor () -> Void
    ) {
        guard platformCapabilities.supportsLocalNeuralTTS else { return }
        guard !modelState.isBusy else { return }

        voiceDownloadError = nil
        failedVoiceDownloadId = nil
        modelOperationId &+= 1
        let opId = modelOperationId
        activeModelDownloadTask?.cancel()
        let pendingCleanup = activeModelCleanupTask
        modelState = .downloading(
            progress: 0,
            bytesReceived: 0,
            bytesTotal: NeuralTTSModelState.expectedDownloadBytes
        )

        activeModelDownloadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if let pendingCleanup {
                await pendingCleanup.value
            }
            guard !Task.isCancelled, self.modelOperationId == opId else { return }

            do {
                let finalBytes = try await self.neuralBackend.downloadAndCompileBaseModel { [weak self] newState in
                    guard let self, !Task.isCancelled, self.modelOperationId == opId else { return }
                    self.modelState = newState
                }
                guard !Task.isCancelled, self.modelOperationId == opId else { return }
                self.modelState = .ready(diskSizeBytes: finalBytes)
                self.downloadedNeuralVoices = self.neuralBackend.downloadedVoiceIds()
                self.downloadedNeuralVoices.insert(NeuralVoiceCatalog.defaultVoiceId)
                self.isNeuralModelLoadedInMemory = true
                self.activeModelDownloadTask = nil
                if autoSwitchEngineOnReady {
                    self.preferredEngine = .localNeural
                }
                onReadyAutoSwitch()
                self.scheduleIdleUnloadIfNeeded()
            } catch is CancellationError {
                guard self.modelOperationId == opId else { return }
                self.modelState = .notDownloaded
                self.downloadedNeuralVoices = []
                self.isNeuralModelLoadedInMemory = false
                self.activeModelDownloadTask = nil
            } catch {
                guard self.modelOperationId == opId else { return }
                self.modelState = .failed(message: Self.friendlyErrorMessage(for: error))
                self.isNeuralModelLoadedInMemory = false
                self.activeModelDownloadTask = nil
            }
        }
    }

    public func cancelModelDownload() {
        guard activeModelDownloadTask != nil || modelState.isBusy else { return }
        modelOperationId &+= 1
        let previousDownload = activeModelDownloadTask
        activeModelDownloadTask = nil
        previousDownload?.cancel()
        modelState = .notDownloaded
        downloadedNeuralVoices = []
        failedVoiceDownloadId = nil
        isNeuralModelLoadedInMemory = false
        let priorCleanup = activeModelCleanupTask
        activeModelCleanupTask = Task { @MainActor [weak self] in
            if let priorCleanup { await priorCleanup.value }
            if let previousDownload { await previousDownload.value }
            guard let self else { return }
            try? await self.neuralBackend.deleteAllModelFiles()
        }
    }

    public func deleteDownloadedModel(
        onDeletedFallbackToSystem: @escaping @MainActor () -> Void
    ) {
        stop()
        modelOperationId &+= 1
        let previousDownload = activeModelDownloadTask
        activeModelDownloadTask = nil
        previousDownload?.cancel()
        cancelIdleUnloadTimer()
        audioCache.clear()
        isNeuralModelLoadedInMemory = false
        downloadedNeuralVoices = []
        failedVoiceDownloadId = nil
        modelState = .notDownloaded
        preferredEngine = .system
        onDeletedFallbackToSystem()

        let priorCleanup = activeModelCleanupTask
        activeModelCleanupTask = Task { @MainActor [weak self] in
            if let priorCleanup { await priorCleanup.value }
            if let previousDownload { await previousDownload.value }
            guard let self else { return }
            try? await self.neuralBackend.deleteAllModelFiles()
        }
    }

    // MARK: - Internal Routing & Lifecycle

    private func speakWithSystem(text: String, voiceOverride: String?, isVoicePreview: Bool) {
        let session = beginNewPlaybackSession()

        previewingVoiceId = isVoicePreview ? (voiceOverride ?? systemVoiceId ?? "system_default") : nil
        currentText = text
        isSpeaking = true
        onSpeakingStateChanged?(true)

        systemSpeech.onSpeakingStateChanged = { [weak self] speaking in
            guard let self, self.playbackSessionId == session else { return }
            if !speaking {
                self.previewingVoiceId = nil
                self.finishSpeakingState()
                self.scheduleIdleUnloadIfNeeded()
            }
        }
        systemSpeech.speak(text, voiceOverride: voiceOverride)
    }

    private func speakWithNeural(
        text: String,
        voiceId: String,
        isVoicePreview: Bool,
        reuseSession: UInt64? = nil
    ) {
        let session = reuseSession ?? beginNewPlaybackSession()

        cancelIdleUnloadTimer()
        previewingVoiceId = isVoicePreview ? voiceId : nil
        currentText = text
        isSpeaking = true
        onSpeakingStateChanged?(true)

        let rate = speechRate
        let cacheKey = NeuralTTSAudioCache.Key(text: text, voiceId: voiceId, speechRate: rate)

        // 命中外層記憶體重播快取：0 延遲直接播放，不觸發模型合成亦不喚醒已卸載的神經模型！
        if let cachedWAV = audioCache.get(cacheKey) {
            playNeuralWAV(cachedWAV, session: session, fallbackText: text)
            return
        }

        let speedMultiplier = rate.rateMultiplier
        activeSynthesisCount += 1
        activeSpeechTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.activeSynthesisCount = max(0, self.activeSynthesisCount - 1)
                if self.playbackSessionId == session {
                    self.activeSpeechTask = nil
                }
            }
            do {
                let wavData = try await self.neuralBackend.synthesizeWAV(
                    text: text,
                    voiceId: voiceId,
                    speed: speedMultiplier
                )
                guard !Task.isCancelled, self.playbackSessionId == session else { return }
                self.isNeuralModelLoadedInMemory = true
                self.audioCache.insert(wavData, for: cacheKey)
                self.playNeuralWAV(wavData, session: session, fallbackText: text)
            } catch is CancellationError {
                guard self.playbackSessionId == session else { return }
                self.previewingVoiceId = nil
                self.finishSpeakingState()
                self.scheduleIdleUnloadIfNeeded()
            } catch {
                guard self.playbackSessionId == session else { return }
                // 安全降級回系統朗讀，確保不靜音也不卡死播放按鈕
                self.speakWithSystem(text: text, voiceOverride: nil, isVoicePreview: isVoicePreview)
            }
        }
    }

    private func playNeuralWAV(_ wavData: Data, session: UInt64, fallbackText: String) {
        do {
            try neuralBackend.playWAV(wavData) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.playbackSessionId == session else { return }
                    self.previewingVoiceId = nil
                    self.finishSpeakingState()
                    self.scheduleIdleUnloadIfNeeded()
                }
            }
        } catch {
            // 播放器異常時安全降級回系統朗讀
            speakWithSystem(text: fallbackText, voiceOverride: nil, isVoicePreview: previewingVoiceId != nil)
        }
    }

    private func finishSpeakingState() {
        let wasSpeaking = isSpeaking || currentText != nil
        isSpeaking = false
        currentText = nil
        if wasSpeaking {
            onSpeakingStateChanged?(false)
        }
    }

    private func cancelActiveVoiceDownload() {
        activeVoiceDownloadTask?.cancel()
        activeVoiceDownloadTask = nil
        pendingPreviewTextAfterVoiceDownload = nil
        if downloadingVoiceId != nil {
            downloadingVoiceId = nil
        }
        if voiceDownloadProgress != 0 {
            voiceDownloadProgress = 0
        }
    }

    private func cancelIdleUnloadTimer() {
        idleUnloadTimer?.cancel()
        idleUnloadTimer = nil
    }

    private func scheduleIdleUnloadIfNeeded() {
        cancelIdleUnloadTimer()
        guard platformCapabilities.supportsLocalNeuralTTS,
              modelState.isReady,
              isNeuralModelLoadedInMemory,
              !isSynthesizingOrSpeaking
        else {
            return
        }
        idleUnloadTimer = timerScheduler.schedule(after: idleUnloadTimeoutSeconds) { [weak self] in
            guard let self else { return }
            self.idleUnloadTimer = nil
            guard self.isNeuralModelLoadedInMemory, !self.isSynthesizingOrSpeaking else { return }
            Task { @MainActor [weak self] in
                guard let self, !self.isSynthesizingOrSpeaking else { return }
                await self.releaseIdleResources(clearAudioCache: false)
            }
        }
    }

    private static func friendlyErrorMessage(for error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            switch nsError.code {
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
                return "無法連線至網路，請確認網路連線後重試（期間仍可正常使用系統朗讀）。"
            case NSURLErrorTimedOut:
                return "下載連線逾時，請稍後點擊重試。"
            default:
                return "下載語音模型時發生網路錯誤，請稍後重試。"
            }
        }
        let raw = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            return "下載或最佳化模型時發生異常，請稍後重試。"
        }
        return raw
    }
}
