import AppKit
import Foundation
import ReadingCore
import SwiftUI
import XCTest
@testable import ReadingApp

@MainActor
final class Phase71SoftwareUpdateFlowTests: XCTestCase {

    private func makeAppState(
        driver: FakeFlowUpdateDriver = FakeFlowUpdateDriver(),
        settingsStore: InMemoryUpdateSettingsStore = InMemoryUpdateSettingsStore()
    ) throws -> (AppState, FakeFlowUpdateDriver) {
        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(userDB: userDB, referenceDictionary: nil)
        let controller = AppUpdateController(
            driver: driver,
            settingsStore: settingsStore,
            periodicScheduler: { _, _ in {} }
        )
        let appState = AppState(
            service: service,
            speechService: FakeFlowSpeechSynthesizer(),
            updateController: controller
        )
        return (appState, driver)
    }

    private func sampleRelease() -> AppUpdateReleaseInfo {
        AppUpdateReleaseInfo(
            version: "0.1.0",
            fileSizeBytes: 21_810_380,
            releaseNotes: [
                "新增「設定 → 關於」分頁與 Sparkle 2 自動偵測更新通道",
                "改善離線詞典查詢效能與詞素庫篩選流暢度"
            ]
        )
    }

    func testFullUpdateLifecycleAcrossSidebarNoticeCardAndAboutTab() throws {
        let (appState, driver) = try makeAppState()
        let release = sampleRelease()

        // 1. 常態最新：無導覽列小卡、無側欄收合更新圖示
        XCTAssertTrue(appState.sidebarNotices.items.isEmpty)
        XCTAssertFalse(appState.shouldShowCollapsedSidebarUpdateIndicator)

        // 2. 偵測到新版本 -> 滑入橫幅通知型小卡（方案 A）：點說明跳轉「設定 → 關於」，點底部「↓ 下載更新」才開始下載
        driver.emit(.updateAvailable(release))
        XCTAssertTrue(appState.shouldShowCollapsedSidebarUpdateIndicator)
        XCTAssertEqual(appState.sidebarNotices.items.count, 1)
        let promoCard = try XCTUnwrap(appState.sidebarNotices.items.first)
        XCTAssertEqual(promoCard.id, AppState.appUpdateNoticeId)
        if case .promo(let visual, let title, let description, let primaryActionTitle) = promoCard.payload {
            XCTAssertEqual(visual, .custom(id: UpdateFlatBookBannerGraphic.promoVisualId))
            XCTAssertEqual(title, "新版本 v0.1.0")
            XCTAssertEqual(description, "更新內容請見「設定 - 關於」。")
            XCTAssertEqual(primaryActionTitle, "↓ 下載更新")
        } else {
            return XCTFail("預期橫幅通知型小卡")
        }

        // 點擊說明區導向「設定 → 關於」且不直接啟動下載
        appState.sidebarNotices.handlePromoTap(id: AppState.appUpdateNoticeId)
        XCTAssertEqual(appState.destination, .settings)
        XCTAssertEqual(appState.selectedSettingsTab, .about)
        XCTAssertEqual(driver.startDownloadCount, 0)

        // 點擊底部「↓ 下載更新」主按鈕開始下載
        appState.sidebarNotices.handlePrimaryAction(id: AppState.appUpdateNoticeId)
        XCTAssertEqual(driver.startDownloadCount, 1)

        // 3. 下載中 -> 切換為單行任務進度型，與「關於」分頁同步；取消退回發現新版本
        let progress = AppUpdateDownloadProgress(
            bytesReceived: 14_889_779,
            expectedBytes: 21_810_380,
            elapsedSeconds: 12,
            estimatedRemainingSeconds: 4
        )
        driver.emit(.downloadProgress(release: release, progress: progress, canPause: false))
        let dlCard = try XCTUnwrap(appState.sidebarNotices.items.first)
        XCTAssertEqual(dlCard.badgeKind, .download)
        XCTAssertTrue(dlCard.isDownloadBadgePulsing)

        // 從導覽列小卡點擊取消 -> 退回「發現新版本」態
        appState.sidebarNotices.handleCancel(id: AppState.appUpdateNoticeId)
        XCTAssertEqual(driver.cancelDownloadCount, 1)
        driver.emit(.downloadCancelled(returnToRelease: release))
        if case .promo = appState.sidebarNotices.items.first?.payload {
            // OK
        } else {
            return XCTFail("取消下載應退回橫幅通知型「發現新版本」小卡")
        }

        // 4. 失敗與重試 -> 左側轉紅驚嘆號＋震動 token 遞增；點擊重試轉回藍色下載
        appState.updateController.startDownload()
        driver.emit(.failed(release: release, message: "網路連線中斷", retryable: true))
        let failCard = try XCTUnwrap(appState.sidebarNotices.items.first)
        XCTAssertEqual(failCard.badgeKind, .error)
        if case .task(_, .failed(let msg, let retryTitle, let shakeToken)) = failCard.payload {
            XCTAssertEqual(msg, "網路連線中斷")
            XCTAssertEqual(retryTitle, "重新下載")
            XCTAssertEqual(shakeToken, 1)
        } else {
            return XCTFail("預期失敗態任務小卡")
        }

        appState.sidebarNotices.handleRetry(id: AppState.appUpdateNoticeId)
        XCTAssertEqual(driver.retryDownloadCount, 1)
        driver.emit(.downloadProgress(release: release, progress: progress, canPause: false))
        XCTAssertEqual(appState.sidebarNotices.items.first?.badgeKind, .download)

        // 5. 下載完成（自動重啟關閉）-> 綠波 token 遞增、綠勾徽章、展開「立即重啟」按鈕
        XCTAssertFalse(appState.updateController.autoRestartAfterDownload)
        driver.emit(.downloadVerifiedAndReady(release: release, totalElapsedSeconds: 18))
        let completeCard = try XCTUnwrap(appState.sidebarNotices.items.first)
        XCTAssertEqual(completeCard.badgeKind, .success)
        if case .task(_, .completed(let ctaTitle, let waveToken)) = completeCard.payload {
            XCTAssertEqual(ctaTitle, "立即重啟")
            XCTAssertEqual(waveToken, 1)
        } else {
            return XCTFail("預期完成態任務小卡")
        }
        XCTAssertEqual(driver.relaunchCount, 0)

        // 點擊「立即重啟」觸發重啟安裝
        appState.sidebarNotices.handlePrimaryAction(id: AppState.appUpdateNoticeId)
        XCTAssertEqual(driver.relaunchCount, 1)
    }

    func testDismissingUpdatePromoHidesCardForCurrentSessionWhileAboutTabRemainsAvailable() throws {
        let (appState, driver) = try makeAppState()
        let release = sampleRelease()

        driver.emit(.updateAvailable(release))
        XCTAssertEqual(appState.sidebarNotices.items.count, 1)

        // 點擊 × 關閉目前工作階段的橫幅小卡
        appState.sidebarNotices.dismiss(id: AppState.appUpdateNoticeId)
        XCTAssertTrue(appState.sidebarNotices.items.isEmpty)
        XCTAssertEqual(appState.dismissedUpdatePromoVersion, "0.1.0")
        XCTAssertEqual(appState.updateController.state, .updateAvailable(release))

        // 同工作階段內再次同步（如切換設定開關）不應重新彈回已關閉的小卡
        appState.setAutoRestartAfterUpdateDownload(true)
        XCTAssertTrue(appState.sidebarNotices.items.isEmpty)

        // 仍可從「設定 → 關於」查看與觸發下載
        appState.updateController.startDownload()
        XCTAssertEqual(driver.startDownloadCount, 1)

        // 若有更新版本釋出，應重新顯示新版本橫幅小卡
        let newerRelease = AppUpdateReleaseInfo(version: "0.2.0", fileSizeBytes: 22_000_000)
        driver.emit(.updateAvailable(newerRelease))
        XCTAssertEqual(appState.sidebarNotices.items.count, 1)
    }

    func testAutoRestartEnabledTriggersRelaunchImmediatelyWithoutManualButton() throws {
        let (appState, driver) = try makeAppState()
        let release = sampleRelease()

        appState.setAutoRestartAfterUpdateDownload(true)
        XCTAssertTrue(appState.updateController.autoRestartAfterDownload)

        driver.emit(.downloadVerifiedAndReady(release: release, totalElapsedSeconds: 16))
        XCTAssertEqual(driver.relaunchCount, 1)

        if case .task(_, .completed(let ctaTitle, let waveToken)) = appState.sidebarNotices.items.first?.payload {
            XCTAssertNil(ctaTitle, "自動重啟開啟時不應等待手動「立即重啟」按鈕")
            XCTAssertEqual(waveToken, 1)
        } else {
            return XCTFail("預期完成態任務小卡")
        }
    }

    func testCollapsedSidebarIndicatorNavigatesToAboutTabAndRendersAcrossAllStatesAndThemes() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let (appState, driver) = try makeAppState()
        let release = sampleRelease()
        let progress = AppUpdateDownloadProgress(
            bytesReceived: 14_889_779,
            expectedBytes: 21_810_380,
            elapsedSeconds: 12,
            estimatedRemainingSeconds: 4
        )

        appState.sidebarCollapsed = true
        driver.emit(.updateAvailable(release))
        XCTAssertTrue(appState.shouldShowCollapsedSidebarUpdateIndicator)

        appState.openAboutUpdateSettings()
        XCTAssertEqual(appState.destination, .settings)
        XCTAssertEqual(appState.selectedSettingsTab, .about)

        let stateEvents: [AppUpdateDriverEvent] = [
            .upToDate,
            .updateAvailable(release),
            .downloadProgress(release: release, progress: progress, canPause: true),
            .downloadPaused(release: release, progress: progress),
            .failed(release: release, message: "簽章驗證失敗", retryable: true),
            .downloadVerifiedAndReady(release: release, totalElapsedSeconds: 18)
        ]

        for collapsed in [false, true] {
            appState.sidebarCollapsed = collapsed
            for event in stateEvents {
                driver.emit(event)
                for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
                    appState.updatePreferences { $0.theme = theme }
                    let hosting = NSHostingView(
                        rootView: RootShellView(appState: appState)
                    )
                    hosting.frame = NSRect(origin: .zero, size: NSSize(width: 1200, height: 800))
                    hosting.layoutSubtreeIfNeeded()
                    hosting.displayIfNeeded()
                    XCTAssertGreaterThan(hosting.fittingSize.width, 0)
                    XCTAssertGreaterThan(hosting.fittingSize.height, 0)
                }
            }
        }
    }

    func testMockRelaunchTransitionFromCompletedCardToToastRendersCleanlyAcrossThemesAndScales() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let (appState, driver) = try makeAppState()
        let release = sampleRelease()

        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }
            for scale in [0.8, 1.0, 1.3] as [CGFloat] {
                driver.emit(.downloadVerifiedAndReady(release: release, totalElapsedSeconds: 18))
                XCTAssertEqual(appState.sidebarNotices.visibleStack.first?.item.id, AppState.appUpdateNoticeId)

                let host = NSHostingView(
                    rootView: RootShellView(appState: appState)
                        .environment(\.interfaceScale, scale)
                )
                host.frame = NSRect(origin: .zero, size: NSSize(width: 1200, height: 800))
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()
                XCTAssertGreaterThan(host.fittingSize.height, 0)

                // 模擬點擊「立即重啟」：同步移除更新完成卡並插入模擬重啟 Toast
                appState.sidebarNotices.dismiss(id: AppState.appUpdateNoticeId)
                appState.showSidebarToast(
                    badge: .info,
                    title: "沙盒模擬重啟",
                    description: "（沙盒模擬）\(release.displayVersion) 驗證通過並已模擬重啟，未改動本機執行檔。",
                    duration: .long
                )
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()

                XCTAssertEqual(appState.sidebarNotices.visibleStack.count, 1)
                XCTAssertEqual(
                    appState.sidebarNotices.visibleStack[0].item.id,
                    SidebarNoticeQueue.ephemeralToastNoticeId
                )
                XCTAssertGreaterThan(host.fittingSize.width, 0)
                XCTAssertGreaterThan(host.fittingSize.height, 0)
                appState.sidebarNotices.dismiss(id: SidebarNoticeQueue.ephemeralToastNoticeId)
            }
        }
    }
}

@MainActor
private final class FakeFlowUpdateDriver: AppUpdateDriving {
    var onEvent: (@MainActor (AppUpdateDriverEvent) -> Void)?
    var supportsPauseResume: Bool = true
    var startDownloadCount: Int = 0
    var cancelDownloadCount: Int = 0
    var retryDownloadCount: Int = 0
    var relaunchCount: Int = 0

    func checkForUpdates(isManual: Bool) {}
    func startDownload() { startDownloadCount += 1 }
    func pauseDownload() {}
    func resumeDownload() {}
    func cancelDownload() { cancelDownloadCount += 1 }
    func retryDownload() { retryDownloadCount += 1 }
    func relaunchAndInstall() { relaunchCount += 1 }

    func emit(_ event: AppUpdateDriverEvent) {
        onEvent?(event)
    }
}

@MainActor
private final class FakeFlowSpeechSynthesizer: SpeechSynthesizing {
    var isSpeaking: Bool = false
    var currentText: String? = nil
    var speechRate: SpeechRate = .standard
    var onSpeakingStateChanged: (@MainActor (Bool) -> Void)? = nil

    func speak(_ text: String) {}
    func toggleSpeak(_ text: String) {}
    func stop() {}
}
