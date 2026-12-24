import Foundation
import Sparkle

/// 測試與非打包環境使用的離線空驅動（絕不觸發網路或 Sparkle 彈窗）。
@MainActor
public final class NoOpUpdateDriver: AppUpdateDriving {
    public var onEvent: (@MainActor (AppUpdateDriverEvent) -> Void)?
    public var supportsPauseResume: Bool { false }

    public init() {}

    public func checkForUpdates(isManual: Bool) {
        if isManual {
            onEvent?(.upToDate)
        }
    }

    public func startDownload() {}
    public func pauseDownload() {}
    public func resumeDownload() {}
    public func cancelDownload() {}
    public func retryDownload() {}
    public func relaunchAndInstall() {}
}

/// Phase 7-1 (#155 / ADR-0014): 封裝 Sparkle 2 `SPUUpdater` 與自訂 `SPUUserDriver` 的正式驅動層。
/// 全面攔截 Sparkle 預設 UI，將所有事件轉發給 `AppUpdateController` 由自訂 SwiftUI 介面呈現。
@MainActor
public final class SparkleUpdateDriver: NSObject, AppUpdateDriving {
    public var onEvent: (@MainActor (AppUpdateDriverEvent) -> Void)?
    public var supportsPauseResume: Bool { false }

    private var updater: SPUUpdater?
    private var startupErrorMessage: String?
    private var currentRelease: AppUpdateReleaseInfo?
    private var pendingUpdateChoiceReply: ((SPUUserUpdateChoice) -> Void)?
    private var pendingInstallReply: ((SPUUserUpdateChoice) -> Void)?
    private var activeDownloadCancellation: (() -> Void)?

    private var expectedDownloadBytes: Int64 = 0
    private var receivedDownloadBytes: Int64 = 0
    private var downloadStartedAt: Date?
    private var hasReceivedCancelRequest: Bool = false
    private var shouldAutoInstallNextFoundUpdate: Bool = false

    public static func makeProductionIfSupported(bundle: Bundle = .main) -> any AppUpdateDriving {
        guard bundle.bundleURL.pathExtension == "app",
              let feedURL = bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String,
              !feedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return NoOpUpdateDriver()
        }
        return SparkleUpdateDriver(bundle: bundle)
    }

    public init(bundle: Bundle = .main) {
        super.init()
        let updater = SPUUpdater(
            hostBundle: bundle,
            applicationBundle: bundle,
            userDriver: self,
            delegate: nil
        )
        // 交由 AppUpdateController 掌控啟動＋每 2 小時＋深夜 01:00–08:00 靜音排程，且絕不背景預先下載。
        updater.automaticallyChecksForUpdates = false
        updater.automaticallyDownloadsUpdates = false
        self.updater = updater
        do {
            try updater.start()
        } catch {
            self.updater = nil
            self.startupErrorMessage = error.localizedDescription
        }
    }

    public func checkForUpdates(isManual: Bool) {
        guard let updater else {
            if isManual {
                if let startupErrorMessage {
                    onEvent?(.failed(release: nil, message: startupErrorMessage, retryable: false))
                } else {
                    onEvent?(.upToDate)
                }
            }
            return
        }
        hasReceivedCancelRequest = false

        if isManual {
            // 若前一次檢查仍停留於等待選擇／安裝，先關閉舊 session 避免重查卡住
            if let reply = pendingUpdateChoiceReply {
                pendingUpdateChoiceReply = nil
                reply(.dismiss)
            }
            if let reply = pendingInstallReply {
                pendingInstallReply = nil
                reply(.dismiss)
            }
            onEvent?(.checkStarted(isManual: true))
            updater.checkForUpdates()
        } else if !updater.sessionInProgress {
            updater.checkForUpdatesInBackground()
        }
    }

    public func startDownload() {
        beginDownloadOrRestartSession()
    }

    public func pauseDownload() {
        // Sparkle 2 原生不提供暫停續傳，留空供協定相容
    }

    public func resumeDownload() {
        // Sparkle 2 原生不提供暫停續傳，留空供協定相容
    }

    public func cancelDownload() {
        hasReceivedCancelRequest = true
        shouldAutoInstallNextFoundUpdate = false
        let cancellation = activeDownloadCancellation
        activeDownloadCancellation = nil
        cancellation?()
        onEvent?(.downloadCancelled(returnToRelease: currentRelease))
    }

    public func retryDownload() {
        beginDownloadOrRestartSession()
    }

    private func beginDownloadOrRestartSession() {
        hasReceivedCancelRequest = false
        if let reply = pendingUpdateChoiceReply {
            pendingUpdateChoiceReply = nil
            reply(.install)
            return
        }
        // 若先前取消或錯誤已結束 Sparkle session，重新檢查並在找到版本時直接進入下載
        shouldAutoInstallNextFoundUpdate = true
        checkForUpdates(isManual: true)
    }

    public func relaunchAndInstall() {
        if let reply = pendingInstallReply {
            pendingInstallReply = nil
            if let release = currentRelease {
                onEvent?(.relaunchInitiated(release: release))
            }
            reply(.install)
        }
    }
}

extension SparkleUpdateDriver: SPUUserDriver {
    public func show(
        _ request: SPUUpdatePermissionRequest,
        reply: @escaping (SUUpdatePermissionResponse) -> Void
    ) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false))
    }

    public func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        onEvent?(.checkStarted(isManual: true))
    }

    public func showUpdateFound(
        with appcastItem: SUAppcastItem,
        state: SPUUserUpdateState,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        let version = appcastItem.displayVersionString.isEmpty
            ? appcastItem.versionString
            : appcastItem.displayVersionString
        let sizeBytes: Int64? = appcastItem.contentLength > 0 ? Int64(appcastItem.contentLength) : nil
        let notes = AppUpdateReleaseInfo.parseReleaseNotes(from: appcastItem.itemDescription)
        let release = AppUpdateReleaseInfo(
            version: version,
            fileSizeBytes: sizeBytes,
            releaseNotes: notes,
            downloadURL: appcastItem.fileURL
        )
        currentRelease = release

        if shouldAutoInstallNextFoundUpdate {
            shouldAutoInstallNextFoundUpdate = false
            reply(.install)
            return
        }

        pendingUpdateChoiceReply = reply
        onEvent?(.updateAvailable(release))
    }

    public func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
        guard let release = currentRelease,
              let text = String(data: downloadData.data, encoding: .utf8) else { return }
        let parsed = AppUpdateReleaseInfo.parseReleaseNotes(from: text)
        guard !parsed.isEmpty else { return }
        let updated = AppUpdateReleaseInfo(
            version: release.version,
            fileSizeBytes: release.fileSizeBytes,
            releaseNotes: parsed,
            downloadURL: release.downloadURL
        )
        currentRelease = updated
        onEvent?(.updateAvailable(updated))
    }

    public func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {
        // 忽略外部更新日誌載入失敗，不阻斷主更新流程
    }

    public func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        shouldAutoInstallNextFoundUpdate = false
        acknowledgement()
        onEvent?(.upToDate)
    }

    public func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        shouldAutoInstallNextFoundUpdate = false
        activeDownloadCancellation = nil
        acknowledgement()
        if hasReceivedCancelRequest {
            hasReceivedCancelRequest = false
            onEvent?(.downloadCancelled(returnToRelease: currentRelease))
            return
        }
        onEvent?(.failed(
            release: currentRelease,
            message: error.localizedDescription,
            retryable: true
        ))
    }

    public func showDownloadInitiated(cancellation: @escaping () -> Void) {
        activeDownloadCancellation = cancellation
        downloadStartedAt = Date()
        receivedDownloadBytes = 0
        expectedDownloadBytes = currentRelease?.fileSizeBytes ?? 0
        if let release = currentRelease {
            let progress = AppUpdateDownloadProgress(
                bytesReceived: 0,
                expectedBytes: expectedDownloadBytes,
                elapsedSeconds: 0,
                estimatedRemainingSeconds: nil
            )
            onEvent?(.downloadProgress(release: release, progress: progress, canPause: false))
        }
    }

    public func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        expectedDownloadBytes = Int64(clamping: expectedContentLength)
        emitCurrentDownloadProgress()
    }

    public func showDownloadDidReceiveData(ofLength length: UInt64) {
        receivedDownloadBytes += Int64(clamping: length)
        emitCurrentDownloadProgress()
    }

    public func showDownloadDidStartExtractingUpdate() {
        activeDownloadCancellation = nil
        emitCurrentDownloadProgress(forceFraction: 0.96)
    }

    public func showExtractionReceivedProgress(_ progress: Double) {
        let clamped = min(1.0, max(0.0, progress))
        emitCurrentDownloadProgress(forceFraction: 0.96 + clamped * 0.04)
    }

    public func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        activeDownloadCancellation = nil
        pendingInstallReply = reply
        let elapsed = downloadStartedAt.map { Date().timeIntervalSince($0) } ?? 0
        if let release = currentRelease {
            onEvent?(.downloadVerifiedAndReady(release: release, totalElapsedSeconds: elapsed))
        }
    }

    public func showInstallingUpdate(
        withApplicationTerminated applicationTerminated: Bool,
        retryTerminatingApplication: @escaping () -> Void
    ) {
        if let release = currentRelease {
            onEvent?(.relaunchInitiated(release: release))
        }
    }

    public func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    public func dismissUpdateInstallation() {
        activeDownloadCancellation = nil
        pendingUpdateChoiceReply = nil
        pendingInstallReply = nil
        shouldAutoInstallNextFoundUpdate = false
    }

    private func emitCurrentDownloadProgress(forceFraction: Double? = nil) {
        guard let release = currentRelease else { return }
        let elapsed = downloadStartedAt.map { max(0.1, Date().timeIntervalSince($0)) } ?? 0.1
        let expected = max(expectedDownloadBytes, release.fileSizeBytes ?? 0)
        let received: Int64
        if let forceFraction, expected > 0 {
            received = Int64(Double(expected) * min(1.0, max(0.0, forceFraction)))
        } else {
            received = min(receivedDownloadBytes, expected > 0 ? expected : receivedDownloadBytes)
        }
        let remaining: TimeInterval?
        if expected > 0, received > 0, received < expected {
            let rate = Double(received) / elapsed
            remaining = rate > 0 ? Double(expected - received) / rate : nil
        } else if received >= expected && expected > 0 {
            remaining = 0
        } else {
            remaining = nil
        }
        let progress = AppUpdateDownloadProgress(
            bytesReceived: received,
            expectedBytes: expected,
            elapsedSeconds: elapsed,
            estimatedRemainingSeconds: remaining
        )
        onEvent?(.downloadProgress(release: release, progress: progress, canPause: false))
    }
}
