import Foundation

/// Phase 7-1.6 (#157): 開發沙盒專用的離線假更新驅動。
/// 全程不連外網、不修改本機執行檔，供開發者於沙盒內互動驗證：
/// 檢查更新 → 發現新版本 → 下載進度／暫停繼續／取消 → 失敗重試 → 綠波完成與重啟提示。
@MainActor
public final class MockSandboxUpdateDriver: AppUpdateDriving {
    public static let defaultMockRelease = AppUpdateReleaseInfo(
        version: "0.1.0",
        fileSizeBytes: 21_810_380,
        releaseNotes: [
            "新增「設定 → 關於」分頁與 Sparkle 2 自動偵測更新通道",
            "改善離線詞典查詢效能與詞素庫篩選流暢度",
            "修正部分長句聚焦捲動定位偏移問題"
        ],
        downloadURL: URL(string: "https://github.com/LeeMatthewCat/glossa/releases/tag/v0.1.0")
    )

    public var onEvent: (@MainActor (AppUpdateDriverEvent) -> Void)?
    public var onMockRelaunch: (@MainActor (AppUpdateReleaseInfo) -> Void)?
    public var supportsPauseResume: Bool { true }

    public private(set) var mockRelaunchCount: Int = 0
    public private(set) var completedDownloadCount: Int = 0

    private let release: AppUpdateReleaseInfo
    private let stepDelayNanoseconds: UInt64
    private var shouldFailNextDownloadOnce: Bool

    private var downloadTask: Task<Void, Never>?
    private var isPaused: Bool = false
    private var currentStepIndex: Int = 0
    private let progressSteps: [Double] = [0.14, 0.28, 0.46, 0.68, 0.84, 1.0]

    public init(
        release: AppUpdateReleaseInfo = MockSandboxUpdateDriver.defaultMockRelease,
        stepDelayNanoseconds: UInt64 = 320_000_000,
        failFirstDownloadAttempt: Bool = false
    ) {
        self.release = release
        self.stepDelayNanoseconds = stepDelayNanoseconds
        self.shouldFailNextDownloadOnce = failFirstDownloadAttempt
    }

    deinit {
        downloadTask?.cancel()
    }

    public func checkForUpdates(isManual: Bool) {
        cancelRunningTask()
        isPaused = false
        currentStepIndex = 0
        if isManual {
            onEvent?(.checkStarted(isManual: true))
        }
        onEvent?(.updateAvailable(release))
    }

    public func startDownload() {
        cancelRunningTask()
        isPaused = false
        currentStepIndex = 0
        runDownloadLoop(from: 0)
    }

    public func pauseDownload() {
        guard downloadTask != nil, !isPaused else { return }
        isPaused = true
        cancelRunningTask()
        let fraction = currentStepIndex < progressSteps.count ? progressSteps[currentStepIndex] : 0.5
        onEvent?(.downloadPaused(release: release, progress: makeProgress(fraction: fraction)))
    }

    public func resumeDownload() {
        guard isPaused else { return }
        isPaused = false
        let nextIndex = min(currentStepIndex + 1, progressSteps.count - 1)
        runDownloadLoop(from: nextIndex)
    }

    public func cancelDownload() {
        isPaused = false
        currentStepIndex = 0
        cancelRunningTask()
        onEvent?(.downloadCancelled(returnToRelease: release))
    }

    public func retryDownload() {
        startDownload()
    }

    public func relaunchAndInstall() {
        cancelRunningTask()
        mockRelaunchCount += 1
        onEvent?(.relaunchInitiated(release: release))
        onMockRelaunch?(release)
    }

    /// 供測試或沙盒主動模擬下載或簽章驗證失敗。
    public func simulateFailure(message: String = "模擬下載連線中斷或 EdDSA 簽章驗證失敗（開發沙盒）") {
        cancelRunningTask()
        isPaused = false
        onEvent?(.failed(release: release, message: message, retryable: true))
    }

    // MARK: - Private Scripted Progress

    private func runDownloadLoop(from startIndex: Int) {
        let totalSteps = progressSteps.count
        let delayNanos = stepDelayNanoseconds
        let releaseInfo = release

        downloadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for idx in startIndex..<totalSteps {
                guard !Task.isCancelled else { return }
                self.currentStepIndex = idx
                let fraction = self.progressSteps[idx]

                if self.shouldFailNextDownloadOnce && idx == 2 {
                    self.shouldFailNextDownloadOnce = false
                    self.downloadTask = nil
                    self.onEvent?(.failed(
                        release: releaseInfo,
                        message: "模擬連線中斷（開發沙盒測試，可點擊重新下載）",
                        retryable: true
                    ))
                    return
                }

                self.onEvent?(.downloadProgress(
                    release: releaseInfo,
                    progress: self.makeProgress(fraction: fraction),
                    canPause: true
                ))

                if idx < totalSteps - 1 {
                    if delayNanos > 0 {
                        try? await Task.sleep(nanoseconds: delayNanos)
                    } else {
                        await Task.yield()
                    }
                    guard !Task.isCancelled else { return }
                }
            }

            guard !Task.isCancelled else { return }
            self.downloadTask = nil
            self.completedDownloadCount += 1
            self.onEvent?(.downloadVerifiedAndReady(release: releaseInfo, totalElapsedSeconds: 18))
        }
    }

    private func makeProgress(fraction: Double) -> AppUpdateDownloadProgress {
        let expected = release.fileSizeBytes ?? 21_810_380
        let clamped = min(1.0, max(0.0, fraction))
        let received = Int64(Double(expected) * clamped)
        let totalSimulatedSeconds: TimeInterval = 18
        let elapsed = totalSimulatedSeconds * clamped
        let remaining = max(0, totalSimulatedSeconds - elapsed)
        return AppUpdateDownloadProgress(
            bytesReceived: received,
            expectedBytes: expected,
            elapsedSeconds: elapsed,
            estimatedRemainingSeconds: remaining
        )
    }

    private func cancelRunningTask() {
        downloadTask?.cancel()
        downloadTask = nil
    }
}
