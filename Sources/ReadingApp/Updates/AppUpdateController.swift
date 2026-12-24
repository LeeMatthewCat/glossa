import Foundation
import Observation

/// Phase 7-1 (#155 / ADR-0014): 軟體更新核心狀態機與靜音排程控制器。
/// - 啟動時檢查一次 ＋ 執行中每 2 小時背景檢查一次（僅偵測、絕不自動預先下載）。
/// - 使用者本機時間 `01:00–08:00` 靜音跳過自動背景檢查；手動點擊「檢查更新」不受限制。
/// - 「下載完成後自動重啟」預設關閉；開啟時於簽章驗證通過後直接觸發重啟安裝。
@MainActor @Observable
public final class AppUpdateController {
    public typealias PeriodicScheduler = (
        _ interval: TimeInterval,
        _ onTick: @escaping @MainActor () -> Void
    ) -> @Sendable () -> Void

    public private(set) var state: AppUpdateState = .upToDate
    public private(set) var skippedQuietHoursCheckCount: Int = 0
    public private(set) var completionWaveCount: Int = 0
    public private(set) var failureShakeCount: Int = 0

    public var autoCheckForUpdates: Bool {
        didSet {
            settingsStore.autoCheckForUpdates = autoCheckForUpdates
            if hasStartedLifecycle {
                if autoCheckForUpdates {
                    startPeriodicChecksIfNeeded()
                } else {
                    stopPeriodicChecks()
                }
            }
        }
    }

    public var autoRestartAfterDownload: Bool {
        didSet {
            settingsStore.autoRestartAfterDownload = autoRestartAfterDownload
        }
    }

    public var supportsPauseResume: Bool {
        driver.supportsPauseResume
    }

    @ObservationIgnored public var onStateChanged: (@MainActor (AppUpdateState) -> Void)?

    @ObservationIgnored private let driver: any AppUpdateDriving
    @ObservationIgnored private let settingsStore: any AppUpdateSettingsStoring
    @ObservationIgnored private let nowProvider: () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let policy: AppUpdateQuietHoursPolicy
    @ObservationIgnored private let periodicScheduler: PeriodicScheduler
    @ObservationIgnored private var cancelPeriodicChecks: (@Sendable () -> Void)?
    @ObservationIgnored private var hasStartedLifecycle: Bool = false

    public init(
        driver: any AppUpdateDriving,
        settingsStore: any AppUpdateSettingsStoring = UserDefaultsUpdateSettingsStore(),
        nowProvider: @escaping () -> Date = Date.init,
        calendar: Calendar = .current,
        policy: AppUpdateQuietHoursPolicy = AppUpdateQuietHoursPolicy(),
        periodicScheduler: PeriodicScheduler? = nil
    ) {
        self.driver = driver
        self.settingsStore = settingsStore
        self.nowProvider = nowProvider
        self.calendar = calendar
        self.policy = policy
        self.periodicScheduler = periodicScheduler ?? Self.defaultPeriodicScheduler
        self.autoCheckForUpdates = settingsStore.autoCheckForUpdates
        self.autoRestartAfterDownload = settingsStore.autoRestartAfterDownload

        self.driver.onEvent = { [weak self] event in
            self?.handleDriverEvent(event)
        }
    }

    deinit {
        cancelPeriodicChecks?()
    }

    // MARK: - Lifecycle & Scheduling

    public func startLifecycle() {
        guard !hasStartedLifecycle else { return }
        hasStartedLifecycle = true

        if autoCheckForUpdates {
            performScheduledCheck()
            startPeriodicChecksIfNeeded()
        }
    }

    public func stopLifecycle() {
        hasStartedLifecycle = false
        stopPeriodicChecks()
    }

    public func performScheduledCheck() {
        guard autoCheckForUpdates else { return }
        switch state {
        case .upToDate, .failed:
            break
        case .checking, .updateAvailable, .downloading, .paused, .readyToRelaunch, .relaunching:
            return
        }

        let now = nowProvider()
        if policy.isQuietHours(at: now, calendar: calendar) {
            skippedQuietHoursCheckCount += 1
            return
        }

        driver.checkForUpdates(isManual: false)
    }

    // MARK: - User Actions

    public func checkForUpdatesManually() {
        switch state {
        case .downloading, .paused, .relaunching:
            return
        case .upToDate, .checking, .updateAvailable, .readyToRelaunch, .failed:
            break
        }
        setState(.checking(isManual: true))
        driver.checkForUpdates(isManual: true)
    }

    public func startDownload() {
        guard case .updateAvailable = state else { return }
        driver.startDownload()
    }

    public func pauseDownload() {
        guard case .downloading(_, _, true) = state else { return }
        driver.pauseDownload()
    }

    public func resumeDownload() {
        guard case .paused = state else { return }
        driver.resumeDownload()
    }

    public func cancelDownload() {
        switch state {
        case .downloading, .paused:
            driver.cancelDownload()
        case .failed(let release, _, _):
            if let release {
                setState(.updateAvailable(release))
            } else {
                setState(.upToDate)
            }
        default:
            break
        }
    }

    public func retryDownload() {
        guard case .failed = state else { return }
        driver.retryDownload()
    }

    public func relaunchAndInstall() {
        guard case .readyToRelaunch(let release, _, _) = state else { return }
        setState(.relaunching(release: release))
        driver.relaunchAndInstall()
    }

    // MARK: - Driver Event Handling

    private func handleDriverEvent(_ event: AppUpdateDriverEvent) {
        switch event {
        case .checkStarted(let isManual):
            if isManual {
                setState(.checking(isManual: true))
            }
        case .upToDate:
            setState(.upToDate)
        case .updateAvailable(let release):
            setState(.updateAvailable(release))
        case .downloadProgress(let release, let progress, let canPause):
            setState(.downloading(release: release, progress: progress, canPause: canPause))
        case .downloadPaused(let release, let progress):
            setState(.paused(release: release, progress: progress))
        case .downloadCancelled(let returnToRelease):
            if let release = returnToRelease ?? state.activeRelease {
                setState(.updateAvailable(release))
            } else {
                setState(.upToDate)
            }
        case .downloadVerifiedAndReady(let release, let totalElapsedSeconds):
            completionWaveCount += 1
            setState(.readyToRelaunch(
                release: release,
                totalElapsedSeconds: totalElapsedSeconds,
                verifiedEdDSA: true
            ))
            if autoRestartAfterDownload {
                driver.relaunchAndInstall()
            }
        case .relaunchInitiated(let release):
            setState(.relaunching(release: release))
        case .failed(let release, let message, let retryable):
            failureShakeCount += 1
            setState(.failed(
                release: release ?? state.activeRelease,
                message: message,
                retryable: retryable
            ))
        }
    }

    private func setState(_ newState: AppUpdateState) {
        state = newState
        onStateChanged?(newState)
    }

    private func startPeriodicChecksIfNeeded() {
        guard cancelPeriodicChecks == nil else { return }
        cancelPeriodicChecks = periodicScheduler(policy.checkInterval) { [weak self] in
            self?.performScheduledCheck()
        }
    }

    private func stopPeriodicChecks() {
        cancelPeriodicChecks?()
        cancelPeriodicChecks = nil
    }

    private static let defaultPeriodicScheduler: PeriodicScheduler = { interval, onTick in
        let task = Task { @MainActor in
            let safeInterval = max(60.0, interval)
            let nanos = UInt64(safeInterval * 1_000_000_000)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: nanos)
                guard !Task.isCancelled else { break }
                onTick()
            }
        }
        return { task.cancel() }
    }
}
