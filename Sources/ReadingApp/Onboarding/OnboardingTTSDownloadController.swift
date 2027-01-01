import Foundation
import Observation
import ReadingCore

/// Phase 7-6 (#211): 導覽期間 Kokoro-82M 背景下載生命週期狀態（獨立於正式主畫面聲線浮層）。
public enum OnboardingKokoroDownloadState: Equatable, Sendable {
    case notInstalled
    case downloading(progress: Double, bytesReceived: Int64, bytesTotal: Int64)
    case compiling(progress: Double)
    case ready(installedBeforeOnboarding: Bool)
    case failed(message: String)

    public var isBusy: Bool {
        switch self {
        case .downloading, .compiling: return true
        case .notInstalled, .ready, .failed: return false
        }
    }

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    public var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }

    public var shouldDisplayInNoticeCard: Bool {
        switch self {
        case .downloading, .compiling, .failed:
            return true
        case .ready(let installedBeforeOnboarding):
            return !installedBeforeOnboarding
        case .notInstalled:
            return false
        }
    }

    public var progressFraction: Double {
        switch self {
        case .notInstalled: return 0
        case .downloading(let progress, _, _): return min(1.0, max(0.0, progress))
        case .compiling(let progress): return min(1.0, max(0.0, progress))
        case .ready: return 1.0
        case .failed: return 0
        }
    }
}

/// Phase 7-6 (#211): 導覽 Kokoro-82M 背景下載控制接縫，方便離線確定性單元測試與獨立預覽沙盒模擬劇本。
@MainActor
public protocol OnboardingTTSDownloadControlling: AnyObject {
    var downloadState: OnboardingKokoroDownloadState { get }
    var onDownloadStateChanged: (@MainActor (OnboardingKokoroDownloadState) -> Void)? { get set }
    func refreshInstalledState()
    func startDownload()
    func retryDownload()
    func cancelDownload()
}

/// 空白實作（未注入下載控制器或單元測試預設使用）。
@MainActor
public final class NoOpOnboardingTTSDownloadController: OnboardingTTSDownloadControlling {
    public var downloadState: OnboardingKokoroDownloadState = .notInstalled
    public var onDownloadStateChanged: (@MainActor (OnboardingKokoroDownloadState) -> Void)? = nil

    public init(initialState: OnboardingKokoroDownloadState = .notInstalled) {
        self.downloadState = initialState
    }

    public func refreshInstalledState() {}
    public func startDownload() {}
    public func retryDownload() {}
    public func cancelDownload() {}
}

/// 正式主 App 使用的真實 Kokoro-82M 背景下載橋接（包裝 `CompositeSpeechService`）。
/// 刻意傳入 `autoSwitchEngineOnReady: false`，確保導覽中途載完時不會偷切朗讀引擎。
@MainActor
public final class LiveOnboardingTTSDownloadController: OnboardingTTSDownloadControlling {
    public private(set) var downloadState: OnboardingKokoroDownloadState = .notInstalled
    public var onDownloadStateChanged: (@MainActor (OnboardingKokoroDownloadState) -> Void)? = nil

    private let speechService: CompositeSpeechService

    public init(speechService: CompositeSpeechService) {
        self.speechService = speechService
        refreshInstalledState()
        self.speechService.onModelStateChanged = { [weak self] modelState in
            self?.apply(modelState: modelState, isInitialInspection: false)
        }
    }

    public func refreshInstalledState() {
        apply(modelState: speechService.modelState, isInitialInspection: true)
    }

    public func startDownload() {
        guard speechService.platformCapabilities.supportsLocalNeuralTTS else { return }
        if speechService.modelState.isReady {
            emit(.ready(installedBeforeOnboarding: true))
            return
        }
        speechService.startModelDownload(autoSwitchEngineOnReady: false) {}
    }

    public func retryDownload() {
        startDownload()
    }

    public func cancelDownload() {
        speechService.cancelModelDownload()
        emit(.notInstalled)
    }

    private func apply(modelState: NeuralTTSModelState, isInitialInspection: Bool) {
        switch modelState {
        case .notDownloaded:
            emit(.notInstalled)
        case .downloading(let progress, let received, let total):
            emit(.downloading(progress: progress, bytesReceived: received, bytesTotal: total))
        case .compiling(let progress):
            emit(.compiling(progress: progress))
        case .ready:
            if case .ready(let installedBefore) = downloadState {
                emit(.ready(installedBeforeOnboarding: installedBefore))
            } else {
                emit(.ready(installedBeforeOnboarding: isInitialInspection))
            }
        case .failed(let message):
            emit(.failed(message: message))
        }
    }

    private func emit(_ next: OnboardingKokoroDownloadState) {
        guard downloadState != next else { return }
        downloadState = next
        onDownloadStateChanged?(next)
    }
}

/// Phase 7-6 (#211) 獨立「Glossa 導覽預覽」沙盒確定性模擬下載劇本：
/// - 絕不發起真實網路請求、絕不寫入磁碟 425 MB 模型檔。
/// - 首次點擊下載：花 **2.0 秒** 模擬進度至 **50%** 後轉為下載失敗（模擬斷網）。
/// - 點擊「重試」後：再花 **4.0 秒** 模擬下載與編譯至 **100%** 成功。
@MainActor @Observable
public final class MockSandboxOnboardingTTSDownloadController: OnboardingTTSDownloadControlling {
    public private(set) var downloadState: OnboardingKokoroDownloadState = .notInstalled
    public var onDownloadStateChanged: (@MainActor (OnboardingKokoroDownloadState) -> Void)? = nil

    public private(set) var hasFailedFirstAttempt: Bool = false
    private let totalBytes: Int64 = NeuralTTSModelState.expectedDownloadBytes
    private let sleepNanoseconds: @Sendable (UInt64) async throws -> Void
    private var activeTask: Task<Void, Never>? = nil
    private var operationId: UInt64 = 0

    public init(
        sleepNanoseconds: @escaping @Sendable (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) }
    ) {
        self.sleepNanoseconds = sleepNanoseconds
    }

    public func refreshInstalledState() {}

    public func startDownload() {
        guard !downloadState.isBusy, !downloadState.isReady else { return }
        if hasFailedFirstAttempt {
            runSuccessfulRetryScript()
        } else {
            runInitialFailureScript()
        }
    }

    public func retryDownload() {
        guard !downloadState.isBusy, !downloadState.isReady else { return }
        runSuccessfulRetryScript()
    }

    public func cancelDownload() {
        operationId &+= 1
        activeTask?.cancel()
        activeTask = nil
        emit(.notInstalled)
    }

    private func runInitialFailureScript() {
        operationId &+= 1
        let opId = operationId
        activeTask?.cancel()
        emit(.downloading(progress: 0.0, bytesReceived: 0, bytesTotal: totalBytes))

        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let steps = 20 // 20 x 100ms = 2.0s -> 50%
            for step in 1...steps {
                do {
                    try await self.sleepNanoseconds(100_000_000)
                } catch {
                    return
                }
                guard !Task.isCancelled, self.operationId == opId else { return }
                let progress = (Double(step) / Double(steps)) * 0.50
                let bytes = Int64((Double(self.totalBytes) * progress).rounded())
                self.emit(.downloading(progress: progress, bytesReceived: bytes, bytesTotal: self.totalBytes))
            }
            guard !Task.isCancelled, self.operationId == opId else { return }
            self.hasFailedFirstAttempt = true
            self.activeTask = nil
            self.emit(.failed(message: "連線中斷，已自動退回系統朗讀。"))
        }
    }

    private func runSuccessfulRetryScript() {
        operationId &+= 1
        let opId = operationId
        activeTask?.cancel()
        emit(.downloading(progress: 0.0, bytesReceived: 0, bytesTotal: totalBytes))

        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let downloadSteps = 34 // 34 x 100ms = 3.4s -> 90%
            for step in 1...downloadSteps {
                do {
                    try await self.sleepNanoseconds(100_000_000)
                } catch {
                    return
                }
                guard !Task.isCancelled, self.operationId == opId else { return }
                let progress = (Double(step) / Double(downloadSteps)) * 0.90
                let bytes = Int64((Double(self.totalBytes) * progress).rounded())
                self.emit(.downloading(progress: progress, bytesReceived: bytes, bytesTotal: self.totalBytes))
            }
            let compileSteps = 6 // 6 x 100ms = 0.6s -> 100% (total 4.0s)
            for step in 1...compileSteps {
                do {
                    try await self.sleepNanoseconds(100_000_000)
                } catch {
                    return
                }
                guard !Task.isCancelled, self.operationId == opId else { return }
                let progress = 0.90 + (Double(step) / Double(compileSteps)) * 0.10
                self.emit(.compiling(progress: progress))
            }
            guard !Task.isCancelled, self.operationId == opId else { return }
            self.activeTask = nil
            self.emit(.ready(installedBeforeOnboarding: false))
        }
    }

    private func emit(_ next: OnboardingKokoroDownloadState) {
        downloadState = next
        onDownloadStateChanged?(next)
    }
}

/// Phase 7-6 (#214): 獨立「Glossa 導覽預覽」沙盒專用純記憶體假神經語音後端，
/// 支援模擬聲線小檔按需下載與非阻塞試聽結束，絕不連網、不寫硬碟也不觸碰 CoreML。
@MainActor
public final class MockSandboxNeuralTTSBackend: NeuralTTSBackend {
    private var downloadedVoices: Set<String> = [NeuralVoiceCatalog.defaultVoiceId]
    private var simulatedModelState: NeuralTTSModelState = .notDownloaded
    private let sleepNanoseconds: @Sendable (UInt64) async throws -> Void
    private var activePlaybackTask: Task<Void, Never>? = nil

    public init(
        sleepNanoseconds: @escaping @Sendable (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) }
    ) {
        self.sleepNanoseconds = sleepNanoseconds
    }

    public func inspectInitialModelState() -> NeuralTTSModelState {
        simulatedModelState
    }

    public func downloadedVoiceIds() -> Set<String> {
        downloadedVoices
    }

    public func downloadAndCompileBaseModel(
        onStateChange: @escaping @MainActor (NeuralTTSModelState) -> Void
    ) async throws -> Int64 {
        let total = NeuralTTSModelState.expectedDownloadBytes
        simulatedModelState = .ready(diskSizeBytes: total)
        downloadedVoices.insert(NeuralVoiceCatalog.defaultVoiceId)
        onStateChange(simulatedModelState)
        return total
    }

    public func deleteAllModelFiles() async throws {
        simulatedModelState = .notDownloaded
        downloadedVoices = [NeuralVoiceCatalog.defaultVoiceId]
    }

    public func ensureVoiceDownloaded(
        _ voiceId: String,
        onProgress: @escaping @MainActor (Double) -> Void
    ) async throws {
        if downloadedVoices.contains(voiceId) {
            onProgress(1.0)
            return
        }
        let steps = 5
        for step in 1...steps {
            try Task.checkCancellation()
            try await sleepNanoseconds(80_000_000)
            try Task.checkCancellation()
            onProgress(Double(step) / Double(steps))
        }
        downloadedVoices.insert(voiceId)
    }

    public func cleanupUnusedVoices(keeping keptVoiceIds: Set<String>) {
        var protected = keptVoiceIds
        protected.insert(NeuralVoiceCatalog.defaultVoiceId)
        downloadedVoices = downloadedVoices.intersection(protected)
    }

    public func synthesizeWAV(text: String, voiceId: String, speed: Float) async throws -> Data {
        try Task.checkCancellation()
        return Self.makeSilentWAVData()
    }

    public func cleanupLoadedModels() async {}

    public func playWAV(_ data: Data, onFinish: @escaping @Sendable () -> Void) throws {
        activePlaybackTask?.cancel()
        activePlaybackTask = Task { @MainActor [weak self] in
            do {
                try await self?.sleepNanoseconds(250_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.activePlaybackTask = nil
            onFinish()
        }
    }

    public func stopAudioPlayback() {
        activePlaybackTask?.cancel()
        activePlaybackTask = nil
    }

    private static func makeSilentWAVData() -> Data {
        let sampleRate: UInt32 = 16_000
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let sampleCount: UInt32 = 160
        let dataSize: UInt32 = sampleCount * UInt32(channels) * UInt32(bitsPerSample / 8)
        let byteRate: UInt32 = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign: UInt16 = channels * (bitsPerSample / 8)
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        var chunkSize = (36 + dataSize).littleEndian
        withUnsafeBytes(of: &chunkSize) { data.append(contentsOf: $0) }
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        var subchunk1Size = UInt32(16).littleEndian
        withUnsafeBytes(of: &subchunk1Size) { data.append(contentsOf: $0) }
        var audioFormat = UInt16(1).littleEndian
        withUnsafeBytes(of: &audioFormat) { data.append(contentsOf: $0) }
        var numChannels = channels.littleEndian
        withUnsafeBytes(of: &numChannels) { data.append(contentsOf: $0) }
        var sr = sampleRate.littleEndian
        withUnsafeBytes(of: &sr) { data.append(contentsOf: $0) }
        var br = byteRate.littleEndian
        withUnsafeBytes(of: &br) { data.append(contentsOf: $0) }
        var ba = blockAlign.littleEndian
        withUnsafeBytes(of: &ba) { data.append(contentsOf: $0) }
        var bps = bitsPerSample.littleEndian
        withUnsafeBytes(of: &bps) { data.append(contentsOf: $0) }
        data.append(contentsOf: Array("data".utf8))
        var ds = dataSize.littleEndian
        withUnsafeBytes(of: &ds) { data.append(contentsOf: $0) }
        data.append(Data(count: Int(dataSize)))
        return data
    }
}
