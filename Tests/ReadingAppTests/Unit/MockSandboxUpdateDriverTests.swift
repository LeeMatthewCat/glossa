import Foundation
import XCTest
@testable import ReadingApp

@MainActor
final class MockSandboxUpdateDriverTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Unit
            .deletingLastPathComponent() // ReadingAppTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }

    func testMockUpdateFlagDetectionFromArgumentsAndEnvironment() throws {
        XCTAssertFalse(DevSandbox.isMockUpdateRequested(environment: [:], arguments: ["ReadingApp"]))
        XCTAssertTrue(DevSandbox.isMockUpdateRequested(
            environment: ["READING_SANDBOX_MOCK_UPDATE": "1"],
            arguments: ["ReadingApp"]
        ))
        XCTAssertTrue(DevSandbox.isMockUpdateRequested(
            environment: [:],
            arguments: ["ReadingApp", "--mock-update"]
        ))
        XCTAssertFalse(DevSandbox.isMockUpdateRequested(
            environment: ["READING_SANDBOX_MOCK_UPDATE": "0"],
            arguments: ["ReadingApp"]
        ))

        let script = try String(contentsOf: repoRoot.appendingPathComponent("scripts/run-dev-sandbox.sh"), encoding: .utf8)
        XCTAssertTrue(script.contains("--mock-update"))
        XCTAssertTrue(script.contains("READING_SANDBOX_MOCK_UPDATE=1"))
    }

    func testMockDriverFullFlowIncludesProgressFailureRetryAndSafeRelaunch() async throws {
        let driver = MockSandboxUpdateDriver(
            stepDelayNanoseconds: 0,
            failFirstDownloadAttempt: true
        )
        let controller = AppUpdateController(
            driver: driver,
            settingsStore: InMemoryUpdateSettingsStore(),
            policy: AppUpdateQuietHoursPolicy(startHour: 0, endHour: 0),
            periodicScheduler: { _, _ in {} }
        )

        var relaunchedVersions: [String] = []
        driver.onMockRelaunch = { release in
            relaunchedVersions.append(release.version)
        }

        // 1. Check finds mock v0.1.0 offline
        controller.startLifecycle()
        XCTAssertEqual(controller.state, .updateAvailable(MockSandboxUpdateDriver.defaultMockRelease))

        // 2. First download attempt simulates failure cleanly
        controller.startDownload()
        for _ in 0..<40 {
            if case .failed = controller.state { break }
            await Task.yield()
        }
        guard case .failed(_, _, true) = controller.state else {
            return XCTFail("預期首次模擬下載觸發可重試失敗，實際為 \(controller.state)")
        }

        // 3. Retry completes download to readyToRelaunch
        controller.retryDownload()
        for _ in 0..<80 {
            if case .readyToRelaunch = controller.state { break }
            await Task.yield()
        }
        guard case .readyToRelaunch(let release, _, true) = controller.state else {
            return XCTFail("預期重試後進入待重啟完成態，實際為 \(controller.state)")
        }
        XCTAssertEqual(release.version, "0.1.0")
        XCTAssertEqual(driver.completedDownloadCount, 1)

        // 4. Relaunch invokes mock callback without terminating or touching real binaries
        controller.relaunchAndInstall()
        XCTAssertEqual(driver.mockRelaunchCount, 1)
        XCTAssertEqual(relaunchedVersions, ["0.1.0"])
    }

    func testMockDriverPauseResumeAndCancelReturnToUpdateAvailable() async throws {
        let driver = MockSandboxUpdateDriver(
            stepDelayNanoseconds: 50_000_000,
            failFirstDownloadAttempt: false
        )
        let controller = AppUpdateController(
            driver: driver,
            settingsStore: InMemoryUpdateSettingsStore(),
            policy: AppUpdateQuietHoursPolicy(startHour: 0, endHour: 0),
            periodicScheduler: { _, _ in {} }
        )

        controller.checkForUpdatesManually()
        controller.startDownload()

        for _ in 0..<20 {
            if case .downloading = controller.state { break }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        guard case .downloading(_, _, true) = controller.state else {
            return XCTFail("預期進入可暫停下載態，實際為 \(controller.state)")
        }

        controller.pauseDownload()
        guard case .paused = controller.state else {
            return XCTFail("預期進入已暫停態，實際為 \(controller.state)")
        }

        controller.cancelDownload()
        XCTAssertEqual(controller.state, .updateAvailable(MockSandboxUpdateDriver.defaultMockRelease))
    }
}
