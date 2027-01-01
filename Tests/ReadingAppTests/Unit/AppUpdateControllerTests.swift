import Foundation
import XCTest
@testable import ReadingApp

@MainActor
final class AppUpdateControllerTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Unit
            .deletingLastPathComponent() // ReadingAppTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }

    private func makeDate(hour: Int, minute: Int, timeZone: TimeZone = TimeZone(secondsFromGMT: 8 * 3600)!) -> (Date, Calendar) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let comps = DateComponents(year: 2026, month: 6, day: 15, hour: hour, minute: minute, second: 0)
        return (calendar.date(from: comps)!, calendar)
    }

    private func sampleRelease(version: String = "0.1.0") -> AppUpdateReleaseInfo {
        AppUpdateReleaseInfo(
            version: version,
            fileSizeBytes: 21_810_380,
            releaseNotes: [
                "新增「設定 → 關於」分頁與 Sparkle 2 自動偵測更新通道",
                "改善離線詞典查詢效能與詞素庫篩選流暢度"
            ],
            downloadURL: URL(string: "https://github.com/LeeMatthewCat/glossa/releases/download/v0.1.0/Glossa-0.1.0.dmg")
        )
    }

    func testQuietHoursPolicyCoversLocal0100To0800Only() {
        let policy = AppUpdateQuietHoursPolicy()
        XCTAssertEqual(policy.checkInterval, 7200, accuracy: 0.001)

        let cases: [(Int, Int, Bool)] = [
            (0, 0, false),
            (0, 59, false),
            (1, 0, true),
            (3, 30, true),
            (7, 59, true),
            (8, 0, false),
            (14, 15, false),
            (23, 59, false)
        ]

        for (hour, minute, expectedQuiet) in cases {
            let (date, calendar) = makeDate(hour: hour, minute: minute)
            XCTAssertEqual(
                policy.isQuietHours(at: date, calendar: calendar),
                expectedQuiet,
                String(format: "%02d:%02d 靜音判定錯誤", hour, minute)
            )
        }
    }

    func testDefaultsAutoCheckEnabledAndAutoRestartDisabledAndNeverAutoDownloads() {
        let driver = FakeUpdateDriver()
        let store = InMemoryUpdateSettingsStore()
        let (morningDate, calendar) = makeDate(hour: 10, minute: 0)

        var scheduledInterval: TimeInterval?
        var fireTick: (@MainActor () -> Void)?

        let controller = AppUpdateController(
            driver: driver,
            settingsStore: store,
            nowProvider: { morningDate },
            calendar: calendar,
            periodicScheduler: { interval, handler in
                scheduledInterval = interval
                fireTick = handler
                return {}
            }
        )

        XCTAssertTrue(controller.autoCheckForUpdates)
        XCTAssertFalse(controller.autoRestartAfterDownload)

        controller.startLifecycle()
        XCTAssertEqual(driver.checkCalls, [false], "啟動時應自動檢查一次（非手動）")
        XCTAssertEqual(scheduledInterval, 7200)

        // Driver finds update -> controller stays in .updateAvailable, NEVER auto-downloads
        let release = sampleRelease()
        driver.emit(.updateAvailable(release))
        XCTAssertEqual(controller.state, .updateAvailable(release))
        XCTAssertEqual(driver.startDownloadCount, 0, "自動偵測新版本絕不可自動在背景下載")

        // Periodic 2-hour tick while update is already discovered does not overwrite state
        fireTick?()
        XCTAssertEqual(driver.checkCalls.count, 1)
    }

    func testQuietHoursSkipsAutomaticChecksButManualCheckAlwaysBypasses() {
        let driver = FakeUpdateDriver()
        let store = InMemoryUpdateSettingsStore()
        var (currentDate, calendar) = makeDate(hour: 2, minute: 30)
        var fireTick: (@MainActor () -> Void)?

        let controller = AppUpdateController(
            driver: driver,
            settingsStore: store,
            nowProvider: { currentDate },
            calendar: calendar,
            periodicScheduler: { _, handler in
                fireTick = handler
                return {}
            }
        )

        // 02:30 -> launch auto-check skipped
        controller.startLifecycle()
        XCTAssertTrue(driver.checkCalls.isEmpty)
        XCTAssertEqual(controller.skippedQuietHoursCheckCount, 1)

        // 07:59 -> periodic 2h check still skipped
        currentDate = makeDate(hour: 7, minute: 59).0
        fireTick?()
        XCTAssertTrue(driver.checkCalls.isEmpty)
        XCTAssertEqual(controller.skippedQuietHoursCheckCount, 2)

        // Manual check at 03:00 bypasses quiet hours even if autoCheckForUpdates is OFF
        controller.autoCheckForUpdates = false
        currentDate = makeDate(hour: 3, minute: 0).0
        controller.checkForUpdatesManually()
        XCTAssertEqual(driver.checkCalls, [true])
        XCTAssertEqual(controller.state, .checking(isManual: true))

        driver.emit(.upToDate)
        XCTAssertEqual(controller.state, .upToDate)

        // Re-enable auto check at 08:00 -> next periodic tick runs normally
        currentDate = makeDate(hour: 8, minute: 0).0
        controller.autoCheckForUpdates = true
        fireTick?()
        XCTAssertEqual(driver.checkCalls, [true, false])
    }

    func testDownloadProgressCancelFailureRetryAndAutoRestartBranches() {
        let driver = FakeUpdateDriver()
        let store = InMemoryUpdateSettingsStore()
        let (noonDate, calendar) = makeDate(hour: 12, minute: 0)

        let controller = AppUpdateController(
            driver: driver,
            settingsStore: store,
            nowProvider: { noonDate },
            calendar: calendar,
            periodicScheduler: { _, _ in {} }
        )

        let release = sampleRelease()
        driver.emit(.updateAvailable(release))
        XCTAssertEqual(controller.state, .updateAvailable(release))

        // Start download
        controller.startDownload()
        XCTAssertEqual(driver.startDownloadCount, 1)

        let p1 = AppUpdateDownloadProgress(
            bytesReceived: 14_889_779,
            expectedBytes: 21_810_380,
            elapsedSeconds: 12,
            estimatedRemainingSeconds: 4
        )
        driver.emit(.downloadProgress(release: release, progress: p1, canPause: false))
        XCTAssertEqual(controller.state, .downloading(release: release, progress: p1, canPause: false))

        // Cancel returns cleanly to .updateAvailable
        controller.cancelDownload()
        XCTAssertEqual(driver.cancelDownloadCount, 1)
        driver.emit(.downloadCancelled(returnToRelease: release))
        XCTAssertEqual(controller.state, .updateAvailable(release))

        // Failure -> Retry
        controller.startDownload()
        driver.emit(.failed(release: release, message: "EdDSA 簽章驗證失敗", retryable: true))
        XCTAssertEqual(controller.state, .failed(release: release, message: "EdDSA 簽章驗證失敗", retryable: true))

        controller.retryDownload()
        XCTAssertEqual(driver.retryDownloadCount, 1)

        // Complete with autoRestartAfterDownload == false -> waits in .readyToRelaunch
        driver.emit(.downloadVerifiedAndReady(release: release, totalElapsedSeconds: 18))
        XCTAssertEqual(controller.state, .readyToRelaunch(release: release, totalElapsedSeconds: 18, verifiedEdDSA: true))
        XCTAssertEqual(driver.relaunchCount, 0)

        // Manual relaunch triggers driver
        controller.relaunchAndInstall()
        XCTAssertEqual(driver.relaunchCount, 1)

        // Complete with autoRestartAfterDownload == true -> auto-triggers relaunch immediately
        controller.autoRestartAfterDownload = true
        driver.emit(.downloadVerifiedAndReady(release: release, totalElapsedSeconds: 15))
        XCTAssertEqual(driver.relaunchCount, 2, "開啟「下載完成後自動重啟」時，通過簽章驗證應立即觸發重啟")
    }

    func testSparklePackagingAndAppcastConfigurationGuards() throws {
        let packageSwift = try String(contentsOf: repoRoot.appendingPathComponent("Package.swift"), encoding: .utf8)
        XCTAssertTrue(packageSwift.contains("sparkle-project/Sparkle"))
        XCTAssertTrue(packageSwift.contains(".product(name: \"Sparkle\", package: \"Sparkle\")"))

        let packageScript = try String(contentsOf: repoRoot.appendingPathComponent("scripts/package-mac-app.sh"), encoding: .utf8)
        XCTAssertTrue(packageScript.contains("embed-sparkle.sh"))
        XCTAssertTrue(packageScript.contains("codesign --force --sign -"))
        XCTAssertTrue(packageScript.contains("SUFeedURL"))
        XCTAssertTrue(packageScript.contains("LeeMatthewCat/glossa/main/appcast.xml"))
        XCTAssertTrue(packageScript.contains("SUPublicEDKey"))
        XCTAssertTrue(packageScript.contains("SUEnableAutomaticChecks"))
        XCTAssertTrue(packageScript.contains("SUAutomaticallyUpdate"))

        let sandboxScript = try String(contentsOf: repoRoot.appendingPathComponent("scripts/run-dev-sandbox.sh"), encoding: .utf8)
        XCTAssertTrue(sandboxScript.contains("embed-sparkle.sh"))

        let embedScript = try String(contentsOf: repoRoot.appendingPathComponent("scripts/embed-sparkle.sh"), encoding: .utf8)
        XCTAssertTrue(embedScript.contains("Sparkle.framework"))
        XCTAssertTrue(embedScript.contains("@executable_path/../Frameworks"))

        let appcastURL = repoRoot.appendingPathComponent("appcast.xml")
        XCTAssertTrue(FileManager.default.fileExists(atPath: appcastURL.path), "根目錄應包含 appcast.xml")
        let appcast = try String(contentsOf: appcastURL, encoding: .utf8)
        XCTAssertTrue(appcast.contains("http://www.andymatuschak.org/xml-namespaces/sparkle"))
    }

    func testSparklePublicEDKeyResourceIsValidEd25519PublicKey() throws {
        let keyURL = repoRoot.appendingPathComponent("Resources/SparklePublicEDKey.txt")
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: keyURL.path),
            "Resources/SparklePublicEDKey.txt 必須存在以提供正式版 Sparkle 2 驗票公鑰"
        )

        let trimmed = try String(contentsOf: keyURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertFalse(trimmed.isEmpty, "Sparkle 公鑰不可為空")
        XCTAssertFalse(trimmed.contains("\n"), "Sparkle 公鑰必須為單行純字串")
        XCTAssertFalse(trimmed.localizedCaseInsensitiveContains("PRIVATE"), "專案內不可包含私鑰文字")
        XCTAssertFalse(trimmed.contains("BEGIN"), "專案內不可包含 PEM 私鑰或標頭")
        XCTAssertFalse(trimmed.contains("<"), "Resources/SparklePublicEDKey.txt 不可包含 XML 標籤")

        let decoded = Data(base64Encoded: trimmed)
        XCTAssertNotNil(decoded, "Sparkle 公鑰必須為合法 Base64 字串")
        XCTAssertEqual(decoded?.count, 32, "Ed25519 公鑰解碼後長度應為 32 bytes")

        let packageScript = try String(contentsOf: repoRoot.appendingPathComponent("scripts/package-mac-app.sh"), encoding: .utf8)
        XCTAssertTrue(packageScript.contains("GLOSSA_SPARKLE_PUBLIC_ED_KEY"))
        XCTAssertTrue(packageScript.contains("Resources/SparklePublicEDKey.txt"))
    }

    func testAppUpdateStatePresentationCoversAllStatesConsistently() {
        let release = sampleRelease()
        let progress = AppUpdateDownloadProgress(
            bytesReceived: 10_000_000,
            expectedBytes: 20_000_000,
            elapsedSeconds: 5,
            estimatedRemainingSeconds: 5
        )

        let upToDate = AppUpdateState.upToDate.presentation
        XCTAssertFalse(upToDate.showsCollapsedIndicator)
        XCTAssertEqual(upToDate.badgeKind, .info)
        XCTAssertFalse(upToDate.isDownloadBadgePulsing)

        let checking = AppUpdateState.checking(isManual: true).presentation
        XCTAssertFalse(checking.showsCollapsedIndicator)
        XCTAssertEqual(checking.badgeKind, .info)

        let available = AppUpdateState.updateAvailable(release).presentation
        XCTAssertTrue(available.showsCollapsedIndicator)
        XCTAssertEqual(available.badgeKind, .download)
        XCTAssertFalse(available.isDownloadBadgePulsing)
        XCTAssertNil(available.collapsedProgressFraction)

        let downloading = AppUpdateState.downloading(release: release, progress: progress, canPause: false).presentation
        XCTAssertTrue(downloading.showsCollapsedIndicator)
        XCTAssertEqual(downloading.badgeKind, .download)
        XCTAssertTrue(downloading.isDownloadBadgePulsing)
        XCTAssertEqual(downloading.collapsedProgressFraction ?? -1, 0.5, accuracy: 0.001)

        let paused = AppUpdateState.paused(release: release, progress: progress).presentation
        XCTAssertTrue(paused.showsCollapsedIndicator)
        XCTAssertEqual(paused.badgeKind, .download)
        XCTAssertFalse(paused.isDownloadBadgePulsing)

        let ready = AppUpdateState.readyToRelaunch(release: release, totalElapsedSeconds: 10, verifiedEdDSA: true).presentation
        XCTAssertTrue(ready.showsCollapsedIndicator)
        XCTAssertEqual(ready.badgeKind, .success)
        XCTAssertEqual(ready.collapsedProgressFraction ?? -1, 1.0, accuracy: 0.001)

        let relaunching = AppUpdateState.relaunching(release: release).presentation
        XCTAssertTrue(relaunching.showsCollapsedIndicator)
        XCTAssertEqual(relaunching.badgeKind, .success)

        let retryableFail = AppUpdateState.failed(release: release, message: "網路中斷", retryable: true).presentation
        XCTAssertTrue(retryableFail.showsCollapsedIndicator)
        XCTAssertEqual(retryableFail.badgeKind, .error)
        XCTAssertEqual(retryableFail.retryActionTitle, "重新下載")
        XCTAssertEqual(retryableFail.failedNoticeTitle, "下載 v0.1.0 失敗")
        XCTAssertEqual(retryableFail.failedAboutHeading, "下載 Glossa v0.1.0 失敗")

        let checkFail = AppUpdateState.failed(release: nil, message: "無法連線", retryable: false).presentation
        XCTAssertEqual(checkFail.retryActionTitle, "重新檢查")
        XCTAssertEqual(checkFail.failedNoticeTitle, "軟體更新失敗")
        XCTAssertEqual(checkFail.failedAboutHeading, "檢查更新失敗")
    }
}

@MainActor
private final class FakeUpdateDriver: AppUpdateDriving {
    var onEvent: (@MainActor (AppUpdateDriverEvent) -> Void)?
    var supportsPauseResume: Bool = false

    var checkCalls: [Bool] = []
    var startDownloadCount: Int = 0
    var pauseDownloadCount: Int = 0
    var resumeDownloadCount: Int = 0
    var cancelDownloadCount: Int = 0
    var retryDownloadCount: Int = 0
    var relaunchCount: Int = 0

    func checkForUpdates(isManual: Bool) {
        checkCalls.append(isManual)
    }

    func startDownload() {
        startDownloadCount += 1
    }

    func pauseDownload() {
        pauseDownloadCount += 1
    }

    func resumeDownload() {
        resumeDownloadCount += 1
    }

    func cancelDownload() {
        cancelDownloadCount += 1
    }

    func retryDownload() {
        retryDownloadCount += 1
    }

    func relaunchAndInstall() {
        relaunchCount += 1
    }

    func emit(_ event: AppUpdateDriverEvent) {
        onEvent?(event)
    }
}
