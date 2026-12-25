import Foundation

public struct AppUpdateReleaseInfo: Equatable, Hashable, Sendable {
    public let version: String
    public let fileSizeBytes: Int64?
    public let releaseNotes: [String]
    public let downloadURL: URL?

    public init(
        version: String,
        fileSizeBytes: Int64? = nil,
        releaseNotes: [String] = [],
        downloadURL: URL? = nil
    ) {
        self.version = version.trimmingCharacters(in: .whitespacesAndNewlines)
        self.fileSizeBytes = fileSizeBytes
        self.releaseNotes = releaseNotes
        self.downloadURL = downloadURL
    }

    public var displayVersion: String {
        version.hasPrefix("v") ? version : "v\(version)"
    }

    public var formattedFileSize: String? {
        guard let fileSizeBytes, fileSizeBytes > 0 else { return nil }
        return Self.formatMegabytes(fileSizeBytes)
    }

    public static func formatMegabytes(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1_048_576.0
        return String(format: "%.1f MB", mb)
    }

    public static func parseReleaseNotes(from raw: String?) -> [String] {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return []
        }
        let normalized = raw
            .replacingOccurrences(of: "</li>", with: "\n")
            .replacingOccurrences(of: "</p>", with: "\n")
            .replacingOccurrences(of: "<br/>", with: "\n")
            .replacingOccurrences(of: "<br />", with: "\n")
            .replacingOccurrences(of: "<br>", with: "\n")
        let stripped = normalized.replacingOccurrences(
            of: "<[^>]+>",
            with: "",
            options: .regularExpression
        )
        return stripped
            .components(separatedBy: .newlines)
            .map { line in
                var cleaned = line.trimmingCharacters(in: .whitespacesAndNewlines)
                for prefix in ["•", "-", "*"] {
                    if cleaned.hasPrefix(prefix) {
                        cleaned = String(cleaned.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                return cleaned
            }
            .filter { !$0.isEmpty }
    }
}

public struct AppUpdateDownloadProgress: Equatable, Hashable, Sendable {
    public let bytesReceived: Int64
    public let expectedBytes: Int64
    public let elapsedSeconds: TimeInterval
    public let estimatedRemainingSeconds: TimeInterval?

    public init(
        bytesReceived: Int64,
        expectedBytes: Int64,
        elapsedSeconds: TimeInterval = 0,
        estimatedRemainingSeconds: TimeInterval? = nil
    ) {
        self.bytesReceived = max(0, bytesReceived)
        self.expectedBytes = max(0, expectedBytes)
        self.elapsedSeconds = max(0, elapsedSeconds)
        self.estimatedRemainingSeconds = estimatedRemainingSeconds.map { max(0, $0) }
    }

    public var fractionCompleted: Double {
        guard expectedBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(bytesReceived) / Double(expectedBytes)))
    }

    public var percentage: Int {
        Int((fractionCompleted * 100.0).rounded())
    }

    public var formattedRemainingTime: String {
        guard let remaining = estimatedRemainingSeconds else { return "計算中…" }
        return "剩餘 \(Self.formatClock(remaining))"
    }

    public var formattedElapsedAndSize: String {
        let elapsed = "已用 \(Self.formatClock(elapsedSeconds))"
        if expectedBytes > 0 {
            let receivedText = AppUpdateReleaseInfo.formatMegabytes(bytesReceived)
            let expectedText = AppUpdateReleaseInfo.formatMegabytes(expectedBytes)
            return "\(elapsed) · \(receivedText) / \(expectedText)"
        }
        return elapsed
    }

    public static func formatClock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

public struct AppUpdatePresentation: Equatable, Sendable {
    public let showsCollapsedIndicator: Bool
    public let badgeKind: SidebarNoticeBadgeKind
    public let isDownloadBadgePulsing: Bool
    public let collapsedTooltip: String
    public let collapsedProgressFraction: Double?
    public let failedNoticeTitle: String?
    public let failedAboutHeading: String?
    public let retryActionTitle: String?
}

public enum AppUpdateState: Equatable, Sendable {
    case upToDate
    case checking(isManual: Bool)
    case updateAvailable(AppUpdateReleaseInfo)
    case downloading(release: AppUpdateReleaseInfo, progress: AppUpdateDownloadProgress, canPause: Bool)
    case paused(release: AppUpdateReleaseInfo, progress: AppUpdateDownloadProgress)
    case readyToRelaunch(release: AppUpdateReleaseInfo, totalElapsedSeconds: TimeInterval, verifiedEdDSA: Bool)
    case relaunching(release: AppUpdateReleaseInfo)
    case failed(release: AppUpdateReleaseInfo?, message: String, retryable: Bool)

    public var activeRelease: AppUpdateReleaseInfo? {
        switch self {
        case .upToDate, .checking:
            return nil
        case .updateAvailable(let release),
             .downloading(let release, _, _),
             .paused(let release, _),
             .readyToRelaunch(let release, _, _),
             .relaunching(let release):
            return release
        case .failed(let release, _, _):
            return release
        }
    }

    /// 單一展示屬性真相來源：統一收斂側邊欄收合圖示、語意徽章、脈動狀態與重試／失敗文案。
    public var presentation: AppUpdatePresentation {
        switch self {
        case .upToDate:
            return AppUpdatePresentation(
                showsCollapsedIndicator: false,
                badgeKind: .info,
                isDownloadBadgePulsing: false,
                collapsedTooltip: "軟體更新",
                collapsedProgressFraction: nil,
                failedNoticeTitle: nil,
                failedAboutHeading: nil,
                retryActionTitle: nil
            )
        case .checking:
            return AppUpdatePresentation(
                showsCollapsedIndicator: false,
                badgeKind: .info,
                isDownloadBadgePulsing: false,
                collapsedTooltip: "正在檢查新版本…",
                collapsedProgressFraction: nil,
                failedNoticeTitle: nil,
                failedAboutHeading: nil,
                retryActionTitle: nil
            )
        case .updateAvailable(let release):
            return AppUpdatePresentation(
                showsCollapsedIndicator: true,
                badgeKind: .download,
                isDownloadBadgePulsing: false,
                collapsedTooltip: "發現新版本 \(release.displayVersion)，點擊前往「關於」檢視或更新",
                collapsedProgressFraction: nil,
                failedNoticeTitle: nil,
                failedAboutHeading: nil,
                retryActionTitle: nil
            )
        case .downloading(let release, let progress, _):
            return AppUpdatePresentation(
                showsCollapsedIndicator: true,
                badgeKind: .download,
                isDownloadBadgePulsing: true,
                collapsedTooltip: "正在下載 \(release.displayVersion)（\(progress.percentage)%）",
                collapsedProgressFraction: progress.fractionCompleted,
                failedNoticeTitle: nil,
                failedAboutHeading: nil,
                retryActionTitle: nil
            )
        case .paused(let release, let progress):
            return AppUpdatePresentation(
                showsCollapsedIndicator: true,
                badgeKind: .download,
                isDownloadBadgePulsing: false,
                collapsedTooltip: "已暫停下載 \(release.displayVersion)（\(progress.percentage)%）",
                collapsedProgressFraction: progress.fractionCompleted,
                failedNoticeTitle: nil,
                failedAboutHeading: nil,
                retryActionTitle: nil
            )
        case .readyToRelaunch(let release, _, _):
            return AppUpdatePresentation(
                showsCollapsedIndicator: true,
                badgeKind: .success,
                isDownloadBadgePulsing: false,
                collapsedTooltip: "\(release.displayVersion) 已下載完成，點擊前往「關於」立即重啟",
                collapsedProgressFraction: 1.0,
                failedNoticeTitle: nil,
                failedAboutHeading: nil,
                retryActionTitle: nil
            )
        case .relaunching(let release):
            return AppUpdatePresentation(
                showsCollapsedIndicator: true,
                badgeKind: .success,
                isDownloadBadgePulsing: false,
                collapsedTooltip: "正在重新啟動並套用 \(release.displayVersion)…",
                collapsedProgressFraction: 1.0,
                failedNoticeTitle: nil,
                failedAboutHeading: nil,
                retryActionTitle: nil
            )
        case .failed(let release, let message, let retryable):
            return AppUpdatePresentation(
                showsCollapsedIndicator: true,
                badgeKind: .error,
                isDownloadBadgePulsing: false,
                collapsedTooltip: "軟體更新失敗：\(message)",
                collapsedProgressFraction: nil,
                failedNoticeTitle: release.map { "下載 \($0.displayVersion) 失敗" } ?? "軟體更新失敗",
                failedAboutHeading: release.map { "下載 Glossa \($0.displayVersion) 失敗" } ?? "檢查更新失敗",
                retryActionTitle: retryable ? "重新下載" : "重新檢查"
            )
        }
    }
}

public enum AppUpdateDriverEvent: Equatable, Sendable {
    case checkStarted(isManual: Bool)
    case upToDate
    case updateAvailable(AppUpdateReleaseInfo)
    case downloadProgress(release: AppUpdateReleaseInfo, progress: AppUpdateDownloadProgress, canPause: Bool)
    case downloadPaused(release: AppUpdateReleaseInfo, progress: AppUpdateDownloadProgress)
    case downloadCancelled(returnToRelease: AppUpdateReleaseInfo?)
    case downloadVerifiedAndReady(release: AppUpdateReleaseInfo, totalElapsedSeconds: TimeInterval)
    case relaunchInitiated(release: AppUpdateReleaseInfo)
    case failed(release: AppUpdateReleaseInfo?, message: String, retryable: Bool)
}

@MainActor
public protocol AppUpdateDriving: AnyObject {
    var onEvent: (@MainActor (AppUpdateDriverEvent) -> Void)? { get set }
    var supportsPauseResume: Bool { get }
    func checkForUpdates(isManual: Bool)
    func startDownload()
    func pauseDownload()
    func resumeDownload()
    func cancelDownload()
    func retryDownload()
    func relaunchAndInstall()
}

@MainActor
public protocol AppUpdateSettingsStoring: AnyObject {
    var autoCheckForUpdates: Bool { get set }
    var autoRestartAfterDownload: Bool { get set }
}

@MainActor
public final class InMemoryUpdateSettingsStore: AppUpdateSettingsStoring {
    public var autoCheckForUpdates: Bool
    public var autoRestartAfterDownload: Bool

    public init(
        autoCheckForUpdates: Bool = true,
        autoRestartAfterDownload: Bool = false
    ) {
        self.autoCheckForUpdates = autoCheckForUpdates
        self.autoRestartAfterDownload = autoRestartAfterDownload
    }
}

@MainActor
public final class UserDefaultsUpdateSettingsStore: AppUpdateSettingsStoring {
    private static let autoCheckKey = "glossa.update.autoCheckForUpdates"
    private static let autoRestartKey = "glossa.update.autoRestartAfterDownload"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var autoCheckForUpdates: Bool {
        get {
            if defaults.object(forKey: Self.autoCheckKey) == nil {
                return true
            }
            return defaults.bool(forKey: Self.autoCheckKey)
        }
        set {
            defaults.set(newValue, forKey: Self.autoCheckKey)
        }
    }

    public var autoRestartAfterDownload: Bool {
        get {
            if defaults.object(forKey: Self.autoRestartKey) == nil {
                return false
            }
            return defaults.bool(forKey: Self.autoRestartKey)
        }
        set {
            defaults.set(newValue, forKey: Self.autoRestartKey)
        }
    }
}

/// 本機深夜靜音時段（01:00–08:00）與每 2 小時背景自動偵測策略（ADR-0014）。
public struct AppUpdateQuietHoursPolicy: Equatable, Sendable {
    public let startHour: Int
    public let endHour: Int
    public let checkInterval: TimeInterval

    public init(
        startHour: Int = 1,
        endHour: Int = 8,
        checkInterval: TimeInterval = 2 * 60 * 60
    ) {
        self.startHour = startHour
        self.endHour = endHour
        self.checkInterval = checkInterval
    }

    public func isQuietHours(at date: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        if startHour <= endHour {
            return hour >= startHour && hour < endHour
        }
        return hour >= startHour || hour < endHour
    }
}
