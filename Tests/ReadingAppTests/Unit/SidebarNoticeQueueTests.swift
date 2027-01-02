import AppKit
import Foundation
import ReadingCore
import SwiftUI
import XCTest
@testable import ReadingApp

@MainActor
final class SidebarNoticeQueueTests: XCTestCase {

    func testQueueCapsVisibleStackAtThreeLayersWithExactMotionTokens() {
        let queue = SidebarNoticeQueue()
        queue.enqueue(SidebarNoticeItem(
            id: "n1",
            payload: .promo(
                visual: .custom(id: UpdateFlatBookBannerGraphic.promoVisualId),
                title: "新版本 v0.1.0",
                description: "更新內容請見「設定 - 關於」。",
                primaryActionTitle: "↓ 下載更新"
            )
        ))
        queue.enqueue(SidebarNoticeItem(
            id: "n2",
            payload: .task(title: "下載模型", state: .downloading(progress: 0.4, remainingText: "剩餘 00:12", canPause: true))
        ))
        queue.enqueue(SidebarNoticeItem(
            id: "n3",
            payload: .toast(badge: .info, title: "已套用主題", description: "已切換為紙質外觀", action: nil, autoDismissSeconds: nil)
        ))
        queue.enqueue(SidebarNoticeItem(
            id: "n4",
            payload: .toast(badge: .success, title: "備份完成", description: "已匯出資料", action: nil, autoDismissSeconds: nil)
        ))

        XCTAssertEqual(queue.items.count, 4)
        let stack = queue.visibleStack
        XCTAssertEqual(stack.count, 3)

        XCTAssertEqual(stack[0].item.id, "n1")
        XCTAssertEqual(stack[0].depth, 0)
        XCTAssertEqual(stack[0].scale, 1.0, accuracy: 0.001)
        XCTAssertEqual(stack[0].yOffset, 0, accuracy: 0.001)
        XCTAssertEqual(stack[0].opacity, 1.0, accuracy: 0.001)
        XCTAssertEqual(stack[0].cornerRadius, 14, accuracy: 0.001)
        XCTAssertTrue(stack[0].isInteractive)

        XCTAssertEqual(stack[1].item.id, "n2")
        XCTAssertEqual(stack[1].depth, 1)
        XCTAssertEqual(stack[1].scale, 0.93, accuracy: 0.001)
        XCTAssertEqual(stack[1].yOffset, -10, accuracy: 0.001)
        XCTAssertEqual(stack[1].opacity, 0.76, accuracy: 0.001)
        XCTAssertEqual(stack[1].cornerRadius, 13, accuracy: 0.001)
        XCTAssertFalse(stack[1].isInteractive)

        XCTAssertEqual(stack[2].item.id, "n3")
        XCTAssertEqual(stack[2].depth, 2)
        XCTAssertEqual(stack[2].scale, 0.86, accuracy: 0.001)
        XCTAssertEqual(stack[2].yOffset, -19, accuracy: 0.001)
        XCTAssertEqual(stack[2].opacity, 0.54, accuracy: 0.001)
        XCTAssertEqual(stack[2].cornerRadius, 12, accuracy: 0.001)
        XCTAssertFalse(stack[2].isInteractive)

        XCTAssertEqual(queue.topPeekPadding, 19, accuracy: 0.001)
    }

    func testDismissingFrontCardPromotesQueuedCardsInOrder() {
        let queue = SidebarNoticeQueue()
        for idx in 1...4 {
            queue.enqueue(SidebarNoticeItem(
                id: "card-\(idx)",
                payload: .toast(badge: .info, title: "標題 \(idx)", description: "內容 \(idx)", action: nil, autoDismissSeconds: nil)
            ))
        }

        queue.dismissFront()
        XCTAssertEqual(queue.visibleStack.map(\.item.id), ["card-2", "card-3", "card-4"])
        XCTAssertEqual(queue.visibleStack[0].depth, 0)
        XCTAssertTrue(queue.visibleStack[0].isInteractive)
        XCTAssertEqual(queue.topPeekPadding, 19, accuracy: 0.001)

        queue.dismiss(id: "card-2")
        XCTAssertEqual(queue.visibleStack.map(\.item.id), ["card-3", "card-4"])
        XCTAssertEqual(queue.topPeekPadding, 10, accuracy: 0.001)

        queue.dismiss(id: "card-3")
        XCTAssertEqual(queue.visibleStack.map(\.item.id), ["card-4"])
        XCTAssertEqual(queue.topPeekPadding, 0, accuracy: 0.001)

        queue.dismiss(id: "card-4")
        XCTAssertTrue(queue.visibleStack.isEmpty)
        XCTAssertEqual(queue.topPeekPadding, 0, accuracy: 0.001)
    }

    func testUpsertUpdatesTaskStateInPlaceAndTracksSemanticBadges() {
        let queue = SidebarNoticeQueue()
        queue.enqueue(SidebarNoticeItem(
            id: "update",
            payload: .task(title: "下載 v0.1.0 更新", state: .downloading(progress: 0.2, remainingText: "剩餘 00:08", canPause: false))
        ))
        queue.enqueue(SidebarNoticeItem(
            id: "secondary",
            payload: .toast(badge: .warning, title: "提醒", description: "排隊中", action: nil, autoDismissSeconds: nil)
        ))

        XCTAssertEqual(queue.items[0].badgeKind, .download)
        XCTAssertTrue(queue.items[0].isDownloadBadgePulsing)

        // Pause -> freezes downward pulse while keeping blue download badge
        queue.upsert(SidebarNoticeItem(
            id: "update",
            payload: .task(title: "下載 v0.1.0 更新", state: .paused(progress: 0.68, remainingText: "剩餘 00:04"))
        ))
        XCTAssertEqual(queue.items.map(\.id), ["update", "secondary"])
        XCTAssertEqual(queue.items[0].badgeKind, .download)
        XCTAssertFalse(queue.items[0].isDownloadBadgePulsing)

        // Fail -> morphs badge to red error
        queue.upsert(SidebarNoticeItem(
            id: "update",
            payload: .task(title: "更新下載失敗", state: .failed(message: "連線中斷", retryTitle: "重新下載", shakeToken: 1))
        ))
        XCTAssertEqual(queue.items[0].badgeKind, .error)

        // Retry -> morphs back to blue download
        queue.upsert(SidebarNoticeItem(
            id: "update",
            payload: .task(title: "下載 v0.1.0 更新", state: .downloading(progress: 0.5, remainingText: "剩餘 00:05", canPause: false))
        ))
        XCTAssertEqual(queue.items[0].badgeKind, .download)

        // Complete -> morphs to green checkmark; supports optional CTA based on auto-relaunch
        queue.upsert(SidebarNoticeItem(
            id: "update",
            payload: .task(title: "下載 v0.1.0 更新", state: .completed(primaryActionTitle: "立即重啟", waveToken: 1))
        ))
        XCTAssertEqual(queue.items[0].badgeKind, .success)
        XCTAssertEqual(queue.items.map(\.id), ["update", "secondary"])
    }

    func testAllFiveSemanticBadgesAndToastActionVariantsAreSupported() {
        let badges: [SidebarNoticeBadgeKind] = [.download, .success, .info, .warning, .error]
        XCTAssertEqual(Set(badges).count, 5)
        XCTAssertEqual(SidebarNoticeBadgeKind.download.symbolName, "arrow.down")
        XCTAssertEqual(SidebarNoticeBadgeKind.success.symbolName, "checkmark")
        XCTAssertEqual(SidebarNoticeBadgeKind.info.symbolName, "bell.fill")
        XCTAssertEqual(SidebarNoticeBadgeKind.warning.symbolName, "exclamationmark")
        XCTAssertEqual(SidebarNoticeBadgeKind.error.symbolName, "exclamationmark")

        let actionToast = SidebarNoticeItem(
            id: "api-err",
            payload: .toast(
                badge: .error,
                title: "設定需要檢查",
                description: "偵測到憑證或設定失效，已暫停自動連線。",
                action: SidebarNoticeAction(id: "open-settings", title: "前往處理"),
                autoDismissSeconds: nil
            )
        )
        XCTAssertEqual(actionToast.badgeKind, .error)
    }

    func testActionCallbacksAndDismissHandlersFireThroughQueue() {
        let queue = SidebarNoticeQueue()
        var events: [String] = []

        queue.enqueue(
            SidebarNoticeItem(
                id: "task-1",
                payload: .task(title: "任務", state: .downloading(progress: 0.3, remainingText: "剩餘 00:10", canPause: true))
            ),
            handlers: SidebarNoticeActionHandlers(
                onPause: { events.append("pause") },
                onResume: { events.append("resume") },
                onCancel: { events.append("cancel") },
                onPrimaryAction: { events.append("primary") },
                onRetry: { events.append("retry") }
            )
        )

        queue.handlePause(id: "task-1")
        queue.handleResume(id: "task-1")
        queue.handleRetry(id: "task-1")
        queue.handlePrimaryAction(id: "task-1")
        queue.handleCancel(id: "task-1")

        XCTAssertEqual(events, ["pause", "resume", "retry", "primary", "cancel"])
    }

    func testAutoDismissSchedulerDismissesToastAndCancelsOnManualDismiss() {
        var scheduled: [(id: String, delay: TimeInterval, fire: @MainActor () -> Void)] = []
        var cancelledIds: [String] = []

        let queue = SidebarNoticeQueue(
            scheduleAutoDismiss: { id, delay, action in
                scheduled.append((id, delay, action))
                return { cancelledIds.append(id) }
            }
        )

        queue.enqueue(SidebarNoticeItem(
            id: "toast-auto",
            payload: .toast(badge: .success, title: "操作已完成", description: "已儲存變更", action: nil, autoDismissSeconds: 3.0)
        ))
        XCTAssertEqual(scheduled.count, 1)
        XCTAssertEqual(scheduled[0].id, "toast-auto")
        XCTAssertEqual(scheduled[0].delay, 3.0, accuracy: 0.001)

        // Fire scheduled dismiss
        scheduled[0].fire()
        XCTAssertTrue(queue.items.isEmpty)

        // Enqueue another and manually dismiss before timer fires
        queue.enqueue(SidebarNoticeItem(
            id: "toast-manual",
            payload: .toast(badge: .info, title: "狀態已更新", description: "已套用", action: nil, autoDismissSeconds: 4.0)
        ))
        queue.dismiss(id: "toast-manual")
        XCTAssertEqual(cancelledIds, ["toast-manual"])
        XCTAssertTrue(queue.items.isEmpty)
    }

    func testMotionTokenConstantsMatchElyxSpec() {
        XCTAssertEqual(SidebarNoticeMotionTokens.anchorBottomSpacing, 10, accuracy: 0.001)
        XCTAssertEqual(SidebarNoticeMotionTokens.enterDuration, 0.38, accuracy: 0.001)
        XCTAssertEqual(SidebarNoticeMotionTokens.enterBounce, 0.18, accuracy: 0.001)
        XCTAssertEqual(SidebarNoticeMotionTokens.exitDuration, 0.24, accuracy: 0.001)
        XCTAssertEqual(SidebarNoticeMotionTokens.heightMorphDuration, 0.36, accuracy: 0.001)
        XCTAssertEqual(SidebarNoticeMotionTokens.promoteDuration, 0.38, accuracy: 0.001)
        XCTAssertEqual(SidebarNoticeMotionTokens.completeWaveDuration, 0.86, accuracy: 0.001)
        XCTAssertEqual(SidebarNoticeMotionTokens.completeShakeDuration, 0.64, accuracy: 0.001)
        XCTAssertEqual(SidebarNoticeMotionTokens.badgeFillTransitionDuration, 0.32, accuracy: 0.001)
    }

    func testAllCardVariantsAndStackRenderAcrossPaperLightAndDarkThemes() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let queue = SidebarNoticeQueue()
        queue.enqueue(SidebarNoticeItem(
            id: "promo",
            payload: .promo(
                visual: .custom(id: UpdateFlatBookBannerGraphic.promoVisualId),
                title: "新版本 v0.1.0",
                description: "更新內容請見「設定 - 關於」。",
                primaryActionTitle: "↓ 下載更新"
            )
        ))
        queue.enqueue(SidebarNoticeItem(
            id: "task",
            payload: .task(
                title: "下載 v0.1.0 更新",
                state: .downloading(progress: 0.68, remainingText: "剩餘 00:04", canPause: true)
            )
        ))
        queue.enqueue(SidebarNoticeItem(
            id: "toast",
            payload: .toast(
                badge: .error,
                title: "設定需要檢查",
                description: "偵測到憑證失效",
                action: SidebarNoticeAction(id: "go", title: "前往處理"),
                autoDismissSeconds: nil
            )
        ))

        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            let palette = ThemePalette.forTheme(theme)
            let hosting = NSHostingView(
                rootView: SidebarNoticeStackContainerView(
                    queue: queue,
                    palette: palette,
                    promoVisualBuilder: { visualId, palette in
                        guard visualId == UpdateFlatBookBannerGraphic.promoVisualId else { return nil }
                        return AnyView(UpdateFlatBookBannerGraphic(palette: palette).padding(.top, 15))
                    }
                )
                    .frame(width: 192)
                    .preferredColorScheme(palette.colorScheme)
            )
            hosting.frame = NSRect(origin: .zero, size: NSSize(width: 192, height: 260))
            hosting.layoutSubtreeIfNeeded()
            hosting.displayIfNeeded()
            XCTAssertGreaterThan(hosting.fittingSize.width, 0)
            XCTAssertGreaterThan(hosting.fittingSize.height, 0)
        }
    }

    func testMotionControllerCancelsTasksOnRetriggerAndDisappearWithoutResidualState() async {
        let controller = SidebarNoticeCardMotionController(sleep: { _ in
            try await Task.sleep(nanoseconds: 5_000_000_000)
        })

        // 啟動完成綠波後立即退場取消：不應殘留波浪、位移或活動 Task
        controller.triggerCompletionWave(reduceMotion: false)
        XCTAssertTrue(controller.isWaveActive)
        XCTAssertFalse(controller.hasSettledCompletionCTA)
        XCTAssertTrue(controller.hasActiveTasks)

        await Task.yield()
        controller.cancelAll()
        await Task.yield()

        XCTAssertFalse(controller.isWaveActive)
        XCTAssertTrue(controller.hasSettledCompletionCTA)
        XCTAssertEqual(controller.elasticShakeOffset, 0, accuracy: 0.001)
        XCTAssertEqual(controller.failShakeOffset, 0, accuracy: 0.001)
        XCTAssertFalse(controller.hasActiveTasks)

        // 連續重觸發失敗震動再取消：位移歸零、舊 Task 不覆寫
        controller.triggerFailureShake(reduceMotion: false)
        await Task.yield()
        controller.triggerFailureShake(reduceMotion: false)
        await Task.yield()
        controller.cancelFailureShake(resetOffset: true)
        await Task.yield()

        XCTAssertEqual(controller.failShakeOffset, 0, accuracy: 0.001)
        XCTAssertFalse(controller.hasActiveTasks)
    }

    func testMixedHeightStackHidesBackCardsUntilFrontHeightIsMeasured() {
        let queue = SidebarNoticeQueue()
        // 前方較矮任務卡、後方較高橫幅卡
        queue.enqueue(SidebarNoticeItem(
            id: "front-task",
            payload: .task(title: "下載中", state: .downloading(progress: 0.5, remainingText: "剩餘 00:05", canPause: false))
        ))
        queue.enqueue(SidebarNoticeItem(
            id: "back-promo",
            payload: .promo(
                visual: .genericSlot(label: "橫幅"),
                title: "較高橫幅卡",
                description: "更新內容請見「設定 - 關於」。",
                primaryActionTitle: "↓ 下載更新"
            )
        ))

        let stack = queue.visibleStack
        XCTAssertEqual(stack.count, 2)

        // 首幀尚未量得前卡高度（0）-> 前卡可見、後方卡片隱藏且裁切高度為 0，絕不露底
        let frontUnmeasured = SidebarNoticeStackContainerView.backCardLayout(for: stack[0], frontCardHeight: 0)
        let backUnmeasured = SidebarNoticeStackContainerView.backCardLayout(for: stack[1], frontCardHeight: 0)
        XCTAssertTrue(frontUnmeasured.isVisible)
        XCTAssertFalse(backUnmeasured.isVisible)
        XCTAssertEqual(backUnmeasured.clippedHeight, 0, accuracy: 0.001)

        // 量得前卡高度後 -> 後方卡片顯示並嚴格裁切至前卡高度
        let backMeasured = SidebarNoticeStackContainerView.backCardLayout(for: stack[1], frontCardHeight: 84)
        XCTAssertTrue(backMeasured.isVisible)
        XCTAssertEqual(backMeasured.clippedHeight, 84, accuracy: 0.001)
    }

    func testNoticesDirectoryDoesNotContainPhase71UpdateGraphic() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Unit
            .deletingLastPathComponent() // ReadingAppTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
        let noticesDir = repoRoot.appendingPathComponent("Sources/ReadingApp/Notices", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: noticesDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let content = try String(contentsOf: file, encoding: .utf8)
            XCTAssertFalse(
                content.contains("UpdateFlatBookBannerGraphic"),
                "\(file.lastPathComponent) 不得夾帶 Phase 7-1 專屬插畫 UpdateFlatBookBannerGraphic"
            )
        }
        let graphicURL = repoRoot.appendingPathComponent("Sources/ReadingApp/Updates/UpdateFlatBookBannerGraphic.swift")
        XCTAssertTrue(FileManager.default.fileExists(atPath: graphicURL.path))
    }

    // MARK: - Phase 7-2.4 (#162): 生命週期、關閉鍵規則、懸停暫停與常駐優先權

    func testLifecycleAndCloseButtonRuleAcrossAllCardTypes() {
        XCTAssertEqual(SidebarNoticeAutoDismissDuration.short.seconds, 3.0, accuracy: 0.001)
        XCTAssertEqual(SidebarNoticeAutoDismissDuration.long.seconds, 5.0, accuracy: 0.001)

        // 自動消失型（3s / 5s、無行動鈕）：isAutoDismissing == true、showsCloseButton == false
        let shortToast = SidebarNoticeItem(
            id: "toast-short",
            payload: .toast(badge: .success, title: "已加入單字庫", description: "ephemeral", autoDismiss: .short)
        )
        XCTAssertTrue(shortToast.isAutoDismissing)
        XCTAssertFalse(shortToast.isPersistent)
        XCTAssertFalse(shortToast.showsCloseButton)
        XCTAssertEqual(shortToast.autoDismissSeconds ?? -1, 3.0, accuracy: 0.001)

        let longToast = SidebarNoticeItem(
            id: "toast-long",
            payload: .toast(badge: .info, title: "文字大小已套用", description: "已更新為 16pt 閱讀字級", autoDismiss: .long)
        )
        XCTAssertTrue(longToast.isAutoDismissing)
        XCTAssertFalse(longToast.isPersistent)
        XCTAssertFalse(longToast.showsCloseButton)
        XCTAssertEqual(longToast.autoDismissSeconds ?? -1, 5.0, accuracy: 0.001)

        // 常駐輕量卡（無自動消失秒數或附帶 CTA 行動鈕）：isAutoDismissing == false、showsCloseButton == true
        let persistentToast = SidebarNoticeItem(
            id: "toast-persistent",
            payload: .toast(badge: .warning, title: "提示", description: "需手動關閉", action: nil, autoDismissSeconds: nil)
        )
        XCTAssertFalse(persistentToast.isAutoDismissing)
        XCTAssertTrue(persistentToast.isPersistent)
        XCTAssertTrue(persistentToast.showsCloseButton)

        let zeroSecondToast = SidebarNoticeItem(
            id: "toast-zero",
            payload: .toast(badge: .warning, title: "提示", description: "0 秒視為常駐", action: nil, autoDismissSeconds: 0)
        )
        XCTAssertFalse(zeroSecondToast.isAutoDismissing)
        XCTAssertTrue(zeroSecondToast.isPersistent)
        XCTAssertTrue(zeroSecondToast.showsCloseButton)
        XCTAssertNil(zeroSecondToast.autoDismissSeconds)

        let ctaToast = SidebarNoticeItem(
            id: "toast-cta",
            payload: .toast(
                badge: .error,
                title: "API 金鑰無效",
                description: "偵測到目前 API 金鑰無法通過驗證。",
                action: SidebarNoticeAction(id: "open-ai", title: "前往設定"),
                autoDismissSeconds: nil
            )
        )
        XCTAssertFalse(ctaToast.isAutoDismissing)
        XCTAssertTrue(ctaToast.isPersistent)
        XCTAssertTrue(ctaToast.showsCloseButton)

        // 即使呼叫端誤傳 autoDismissSeconds，只要帶有 CTA 行動鈕就強制常駐並顯示 ×
        let ctaWithTimerToast = SidebarNoticeItem(
            id: "toast-cta-guard",
            payload: .toast(
                badge: .error,
                title: "API 金鑰無效",
                description: "請更新金鑰。",
                action: SidebarNoticeAction(id: "open-ai", title: "前往設定"),
                autoDismissSeconds: 3.0
            )
        )
        XCTAssertFalse(ctaWithTimerToast.isAutoDismissing)
        XCTAssertTrue(ctaWithTimerToast.isPersistent)
        XCTAssertTrue(ctaWithTimerToast.showsCloseButton)
        XCTAssertNil(ctaWithTimerToast.autoDismissSeconds)

        // Promo 與各 Task 狀態的關閉鍵規則
        let promo = SidebarNoticeItem(
            id: "promo",
            payload: .promo(visual: .genericSlot(label: "更新"), title: "新版本", description: "說明")
        )
        XCTAssertFalse(promo.isAutoDismissing)
        XCTAssertTrue(promo.isPersistent)
        XCTAssertTrue(promo.showsCloseButton)

        let downloading = SidebarNoticeItem(
            id: "t-dl",
            payload: .task(title: "下載中", state: .downloading(progress: 0.4, remainingText: nil, canPause: true))
        )
        let paused = SidebarNoticeItem(
            id: "t-paused",
            payload: .task(title: "已暫停", state: .paused(progress: 0.4, remainingText: nil))
        )
        let failed = SidebarNoticeItem(
            id: "t-fail",
            payload: .task(title: "下載失敗", state: .failed(message: "連線中斷", retryTitle: "重試", shakeToken: 1))
        )
        let completed = SidebarNoticeItem(
            id: "t-done",
            payload: .task(title: "下載完成", state: .completed(primaryActionTitle: "立即重啟", waveToken: 1))
        )
        XCTAssertTrue(downloading.isPersistent)
        XCTAssertTrue(downloading.showsCloseButton)
        XCTAssertTrue(paused.isPersistent)
        XCTAssertTrue(paused.showsCloseButton)
        XCTAssertTrue(failed.isPersistent)
        XCTAssertTrue(failed.showsCloseButton)
        XCTAssertTrue(completed.isPersistent)
        XCTAssertFalse(completed.showsCloseButton)
    }

    func testHoverPausePreservesRemainingSecondsAndReschedulesOnUnhover() {
        var now = Date(timeIntervalSince1970: 1_000)
        var scheduled: [(id: String, delay: TimeInterval, fire: @MainActor () -> Void)] = []
        var cancelledTokens: [Int] = []

        let queue = SidebarNoticeQueue(
            scheduleAutoDismiss: { id, delay, action in
                let token = scheduled.count
                scheduled.append((id, delay, action))
                return { cancelledTokens.append(token) }
            },
            now: { now }
        )

        let toastId = SidebarNoticeQueue.ephemeralToastNoticeId
        queue.presentEphemeralToast(
            badge: .success,
            title: "已加入單字庫",
            description: "已收錄 ubiquity 為主動單字",
            duration: .short
        )

        XCTAssertEqual(scheduled.count, 1)
        XCTAssertEqual(scheduled[0].delay, 3.0, accuracy: 0.001)
        XCTAssertFalse(queue.isHoverPaused(id: toastId))
        XCTAssertEqual(queue.remainingAutoDismissSeconds(id: toastId) ?? -1, 3.0, accuracy: 0.001)

        // 過了 1.2 秒後游標移入：取消原本計時器並保留剩餘 1.8 秒
        now = now.addingTimeInterval(1.2)
        queue.setHovering(true, id: toastId)

        XCTAssertEqual(cancelledTokens, [0])
        XCTAssertTrue(queue.isHoverPaused(id: toastId))
        XCTAssertEqual(queue.remainingAutoDismissSeconds(id: toastId) ?? -1, 1.8, accuracy: 0.001)

        // 懸停期間經過 10 秒且舊計時器誤觸皆不可收合小卡
        now = now.addingTimeInterval(10.0)
        scheduled[0].fire()
        XCTAssertEqual(queue.items.map(\.id), [toastId])
        XCTAssertEqual(queue.remainingAutoDismissSeconds(id: toastId) ?? -1, 1.8, accuracy: 0.001)

        // 游標移開：以保留的 1.8 秒重新排程
        queue.setHovering(false, id: toastId)
        XCTAssertFalse(queue.isHoverPaused(id: toastId))
        XCTAssertEqual(scheduled.count, 2)
        XCTAssertEqual(scheduled[1].id, toastId)
        XCTAssertEqual(scheduled[1].delay, 1.8, accuracy: 0.001)

        // 再次懸停於 0.8 秒後：保留 1.0 秒，移開後以 1.0 秒重排
        now = now.addingTimeInterval(0.8)
        queue.setHovering(true, id: toastId)
        XCTAssertEqual(cancelledTokens, [0, 1])
        XCTAssertEqual(queue.remainingAutoDismissSeconds(id: toastId) ?? -1, 1.0, accuracy: 0.001)

        queue.setHovering(false, id: toastId)
        XCTAssertEqual(scheduled.count, 3)
        XCTAssertEqual(scheduled[2].delay, 1.0, accuracy: 0.001)

        // 倒數完成：自動收合並清理懸停與倒數狀態
        scheduled[2].fire()
        XCTAssertTrue(queue.items.isEmpty)
        XCTAssertFalse(queue.isHoverPaused(id: toastId))
        XCTAssertNil(queue.remainingAutoDismissSeconds(id: toastId))
    }

    func testPersistentPriorityKeepsUnderlyingCardsIntactAcrossEphemeralToastAndUpdates() {
        var now = Date(timeIntervalSince1970: 2_000)
        var scheduled: [(id: String, delay: TimeInterval, fire: @MainActor () -> Void)] = []
        var cancelledCount = 0

        let queue = SidebarNoticeQueue(
            scheduleAutoDismiss: { id, delay, action in
                scheduled.append((id, delay, action))
                return { cancelledCount += 1 }
            },
            now: { now }
        )

        // 底部已有常駐更新卡與 API 金鑰無效 CTA 卡
        let promoCard = SidebarNoticeItem(
            id: "glossa.app.update",
            payload: .promo(
                visual: .genericSlot(label: "新版本"),
                title: "新版本 v0.2.0",
                description: "更新內容請見「設定 - 關於」。",
                primaryActionTitle: "↓ 下載更新"
            )
        )
        let apiInvalidCard = SidebarNoticeItem(
            id: "glossa.ai.invalidKey",
            payload: .toast(
                badge: .error,
                title: "API 金鑰無效",
                description: "請前往設定檢查金鑰。",
                action: SidebarNoticeAction(id: "open-settings", title: "前往設定"),
                autoDismissSeconds: nil
            )
        )
        queue.enqueue(promoCard)
        queue.enqueue(apiInvalidCard)
        XCTAssertTrue(scheduled.isEmpty)

        // 臨時彈出自動消失卡：佔據最前（depth 0），兩張常駐卡平滑後移至 depth 1 / 2 且不被覆蓋
        queue.presentEphemeralToast(
            badge: .info,
            title: "已套用文字大小",
            description: "閱讀文字已更新為大",
            duration: .short
        )
        XCTAssertEqual(
            queue.visibleStack.map(\.item.id),
            [SidebarNoticeQueue.ephemeralToastNoticeId, "glossa.app.update", "glossa.ai.invalidKey"]
        )
        XCTAssertEqual(queue.visibleStack[0].depth, 0)
        XCTAssertEqual(queue.visibleStack[1].depth, 1)
        XCTAssertEqual(queue.visibleStack[2].depth, 2)
        XCTAssertEqual(scheduled.count, 1)

        // 既有常駐卡原地進度更新（atFront: true）：留在短暫卡後方原地更新，且不中斷短暫卡倒數
        now = now.addingTimeInterval(1.0)
        let updatedTask = SidebarNoticeItem(
            id: "glossa.app.update",
            payload: .task(
                title: "下載 v0.2.0 更新",
                state: .downloading(progress: 0.45, remainingText: "剩餘 00:08", canPause: false)
            )
        )
        queue.upsert(updatedTask, atFront: true)
        XCTAssertEqual(
            queue.items.map(\.id),
            [SidebarNoticeQueue.ephemeralToastNoticeId, "glossa.app.update", "glossa.ai.invalidKey"]
        )
        XCTAssertEqual(cancelledCount, 0)
        XCTAssertEqual(scheduled.count, 1)

        // 新常駐卡以 atFront: true 到達時：緊接在前方短暫卡之後，排在舊常駐卡之前
        let newPersistentCard = SidebarNoticeItem(
            id: "glossa.tts.download",
            payload: .task(
                title: "下載本機語音模型",
                state: .downloading(progress: 0.1, remainingText: "剩餘 00:30", canPause: true)
            )
        )
        queue.upsert(newPersistentCard, atFront: true)
        XCTAssertEqual(
            queue.items.map(\.id),
            [SidebarNoticeQueue.ephemeralToastNoticeId, "glossa.tts.download", "glossa.app.update", "glossa.ai.invalidKey"]
        )
        XCTAssertEqual(cancelledCount, 0)

        // 短暫卡倒數結束自動退場 -> 新常駐卡與原有常駐卡完好遞補回最前，且不會自動消失
        scheduled[0].fire()
        XCTAssertEqual(
            queue.items.map(\.id),
            ["glossa.tts.download", "glossa.app.update", "glossa.ai.invalidKey"]
        )
        XCTAssertEqual(queue.items[1], updatedTask)
        XCTAssertEqual(scheduled.count, 1)
        XCTAssertNil(queue.remainingAutoDismissSeconds(id: "glossa.tts.download"))
        XCTAssertNil(queue.remainingAutoDismissSeconds(id: "glossa.app.update"))
        XCTAssertNil(queue.remainingAutoDismissSeconds(id: "glossa.ai.invalidKey"))
    }

    func testRapidEphemeralReplacementAndQueuedEphemeralToastsPreservePersistentCards() {
        var now = Date(timeIntervalSince1970: 3_000)
        var scheduled: [(id: String, delay: TimeInterval, fire: @MainActor () -> Void)] = []
        var cancelledTokens: [Int] = []

        let queue = SidebarNoticeQueue(
            scheduleAutoDismiss: { id, delay, action in
                let token = scheduled.count
                scheduled.append((id, delay, action))
                return { cancelledTokens.append(token) }
            },
            now: { now }
        )

        let persistent = SidebarNoticeItem(
            id: "persistent-card",
            payload: .toast(
                badge: .error,
                title: "API 金鑰無效",
                description: "請檢查 API 設定。",
                action: SidebarNoticeAction(id: "go", title: "前往設定"),
                autoDismissSeconds: nil
            )
        )
        queue.enqueue(persistent)

        // 1. 連續呼叫 presentEphemeralToast（共用槽位）：原地替換並重置倒數，不影響後方常駐卡
        queue.presentEphemeralToast(
            badge: .success,
            title: "已加入單字庫",
            description: "ephemeral",
            duration: .short
        )
        XCTAssertEqual(scheduled.count, 1)
        XCTAssertEqual(scheduled[0].delay, 3.0, accuracy: 0.001)

        now = now.addingTimeInterval(1.5)
        queue.presentEphemeralToast(
            badge: .warning,
            title: "尚未解鎖測驗",
            description: "請先累積至少 3 個主動單字再開始字卡測驗。",
            duration: .long
        )
        XCTAssertEqual(cancelledTokens, [0])
        XCTAssertEqual(scheduled.count, 2)
        XCTAssertEqual(scheduled[1].delay, 5.0, accuracy: 0.001)
        XCTAssertEqual(queue.items.map(\.id), [SidebarNoticeQueue.ephemeralToastNoticeId, "persistent-card"])

        // 舊計時器誤觸不應移除新替換的小卡
        scheduled[0].fire()
        XCTAssertEqual(queue.items.map(\.id), [SidebarNoticeQueue.ephemeralToastNoticeId, "persistent-card"])

        // 2. 再排入另一張不同 id 的自動消失卡（atFront: false）：排在第一張短暫卡之後、常駐卡之前，且尚未開始倒數
        queue.enqueue(SidebarNoticeItem(
            id: "ephemeral-second",
            payload: .toast(badge: .info, title: "備份完成", description: "已匯出學習資料", autoDismiss: .short)
        ))
        XCTAssertEqual(
            queue.items.map(\.id),
            [SidebarNoticeQueue.ephemeralToastNoticeId, "ephemeral-second", "persistent-card"]
        )
        XCTAssertEqual(scheduled.count, 2, "排在後方的自動消失卡尚未升至最前時不得提前開始倒數")
        XCTAssertEqual(queue.remainingAutoDismissSeconds(id: "ephemeral-second") ?? -1, 3.0, accuracy: 0.001)

        // 第一張短暫卡到期退場 -> 第二張升至最前並以完整 3 秒啟動倒數
        scheduled[1].fire()
        XCTAssertEqual(queue.items.map(\.id), ["ephemeral-second", "persistent-card"])
        XCTAssertEqual(scheduled.count, 3)
        XCTAssertEqual(scheduled[2].id, "ephemeral-second")
        XCTAssertEqual(scheduled[2].delay, 3.0, accuracy: 0.001)

        // 第二張到期退場 -> 常駐卡完好遞補回最前
        scheduled[2].fire()
        XCTAssertEqual(queue.items.map(\.id), ["persistent-card"])

        // 3. 若有另一張不同 id 短暫卡插隊至最前（atFront: true），原本最前短暫卡應暫停保留剩餘秒數，待前卡退場後自動續跑
        queue.presentEphemeralToast(
            id: "ephemeral-a",
            badge: .success,
            title: "第一張短暫卡",
            description: "停留 3 秒",
            duration: .short
        )
        XCTAssertEqual(scheduled.count, 4)
        XCTAssertEqual(scheduled[3].id, "ephemeral-a")
        XCTAssertEqual(scheduled[3].delay, 3.0, accuracy: 0.001)

        now = now.addingTimeInterval(1.0)
        queue.presentEphemeralToast(
            id: "ephemeral-b",
            badge: .info,
            title: "插隊短暫卡",
            description: "停留 5 秒",
            duration: .long
        )
        XCTAssertEqual(queue.items.map(\.id), ["ephemeral-b", "ephemeral-a", "persistent-card"])
        XCTAssertEqual(queue.remainingAutoDismissSeconds(id: "ephemeral-a") ?? -1, 2.0, accuracy: 0.001)
        XCTAssertEqual(scheduled.count, 5)
        XCTAssertEqual(scheduled[4].id, "ephemeral-b")
        XCTAssertEqual(scheduled[4].delay, 5.0, accuracy: 0.001)

        // 插隊短暫卡退場後，ephemeral-a 自動以剩餘 2.0 秒續跑，退場後還原常駐卡
        scheduled[4].fire()
        XCTAssertEqual(queue.items.map(\.id), ["ephemeral-a", "persistent-card"])
        XCTAssertEqual(scheduled.count, 6)
        XCTAssertEqual(scheduled[5].id, "ephemeral-a")
        XCTAssertEqual(scheduled[5].delay, 2.0, accuracy: 0.001)

        scheduled[5].fire()
        XCTAssertEqual(queue.items.map(\.id), ["persistent-card"])
    }

    func testAutoDismissAndPersistentToastCardsRenderAcrossPaperLightAndDarkThemes() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let autoDismissQueue = SidebarNoticeQueue(scheduleAutoDismiss: { _, _, _ in {} })
        autoDismissQueue.presentEphemeralToast(
            badge: .info,
            title: "已切換閱讀字級",
            description: "目前套用 16pt 字級設定。",
            duration: .short
        )
        XCTAssertEqual(autoDismissQueue.items.first?.showsCloseButton, false)

        let persistentQueue = SidebarNoticeQueue(scheduleAutoDismiss: { _, _, _ in {} })
        persistentQueue.enqueue(SidebarNoticeItem(
            id: "api-invalid",
            payload: .toast(
                badge: .error,
                title: "API 金鑰無效",
                description: "請前往設定檢查金鑰並重新測試連線。",
                action: SidebarNoticeAction(id: "open-ai", title: "前往設定"),
                autoDismissSeconds: nil
            )
        ))
        XCTAssertEqual(persistentQueue.items.first?.showsCloseButton, true)

        let stackedQueue = SidebarNoticeQueue(scheduleAutoDismiss: { _, _, _ in {} })
        stackedQueue.enqueue(SidebarNoticeItem(
            id: "api-invalid-back",
            payload: .toast(
                badge: .error,
                title: "API 金鑰無效",
                description: "請前往設定檢查金鑰。",
                action: SidebarNoticeAction(id: "open-ai", title: "前往設定"),
                autoDismissSeconds: nil
            )
        ))
        stackedQueue.presentEphemeralToast(
            badge: .success,
            title: "已加入單字庫",
            description: "已收錄 resilience 為主動單字。",
            duration: .long
        )

        for queue in [autoDismissQueue, persistentQueue, stackedQueue] {
            for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
                let palette = ThemePalette.forTheme(theme)
                let hosting = NSHostingView(
                    rootView: SidebarNoticeStackContainerView(
                        queue: queue,
                        palette: palette
                    )
                    .frame(width: SidebarNoticeMotionTokens.cardWidth)
                    .preferredColorScheme(palette.colorScheme)
                )
                hosting.frame = NSRect(origin: .zero, size: NSSize(width: SidebarNoticeMotionTokens.cardWidth, height: 220))
                hosting.layoutSubtreeIfNeeded()
                hosting.displayIfNeeded()
                XCTAssertGreaterThan(hosting.fittingSize.width, 0)
                XCTAssertGreaterThan(hosting.fittingSize.height, 0)
            }
        }
    }

    func testUpsertingExistingPersistentCardAtFrontPromotesAboveOtherPersistentCardsWithoutCoveringEphemeral() {
        let queue = SidebarNoticeQueue(scheduleAutoDismiss: { _, _, _ in {} })
        let persistentA = SidebarNoticeItem(
            id: "persistent.a",
            payload: .toast(badge: .error, title: "A", description: "a", action: SidebarNoticeAction(id: "a", title: "Go"))
        )
        let persistentB = SidebarNoticeItem(
            id: "persistent.b",
            payload: .task(title: "下載更新", state: .downloading(progress: 0.2, remainingText: "00:10", canPause: false))
        )

        queue.enqueue(persistentA)
        queue.enqueue(persistentB)
        queue.presentEphemeralToast(badge: .success, title: "短暫提示", description: "3 秒", duration: .short)
        XCTAssertEqual(queue.items.map(\.id), [SidebarNoticeQueue.ephemeralToastNoticeId, "persistent.a", "persistent.b"])

        // Upserting persistent.b with atFront: true promotes it ahead of persistent.a while staying behind the ephemeral card
        queue.upsert(
            SidebarNoticeItem(
                id: "persistent.b",
                payload: .task(title: "下載更新", state: .downloading(progress: 0.6, remainingText: "00:05", canPause: false))
            ),
            atFront: true
        )
        XCTAssertEqual(queue.items.map(\.id), [SidebarNoticeQueue.ephemeralToastNoticeId, "persistent.b", "persistent.a"])
    }

    func testRapidFrontCardReplacementCancelsMotionAndStabilizesRenderedSize() async throws {
        let controller = SidebarNoticeCardMotionController(sleep: { _ in
            try await Task.sleep(nanoseconds: 5_000_000_000)
        })
        controller.lastWaveToken = 1
        controller.lastShakeToken = 2
        controller.triggerCompletionWave(reduceMotion: false)
        XCTAssertTrue(controller.isWaveActive)
        XCTAssertTrue(controller.hasActiveTasks)

        await Task.yield()
        controller.resetForNewItem()
        await Task.yield()

        XCTAssertFalse(controller.isWaveActive)
        XCTAssertTrue(controller.hasSettledCompletionCTA)
        XCTAssertEqual(controller.elasticShakeOffset, 0, accuracy: 0.001)
        XCTAssertEqual(controller.failShakeOffset, 0, accuracy: 0.001)
        XCTAssertFalse(controller.hasActiveTasks)
        XCTAssertEqual(controller.lastWaveToken, -1)
        XCTAssertEqual(controller.lastShakeToken, -1)

        // 重置後若新卡片帶有相同 token，仍可重新觸發完成綠波而不被舊紀錄吞掉
        controller.lastWaveToken = 1
        controller.triggerCompletionWave(reduceMotion: false)
        XCTAssertTrue(controller.isWaveActive)
        controller.cancelAll()

        // 模擬更新「立即重啟」：同步 dismiss(appUpdateNoticeId) + presentEphemeralToast（保留背景常駐卡）
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let queue = SidebarNoticeQueue(scheduleAutoDismiss: { _, _, _ in {} })
        queue.enqueue(SidebarNoticeItem(
            id: AppState.appUpdateNoticeId,
            payload: .task(
                title: "下載 v0.1.0 更新",
                state: .completed(primaryActionTitle: "立即重啟", waveToken: 1)
            )
        ))
        queue.enqueue(SidebarNoticeItem(
            id: "bg-persistent",
            payload: .toast(
                badge: .warning,
                title: "背景提醒",
                description: "排隊中的常駐提醒",
                action: SidebarNoticeAction(id: "view", title: "查看"),
                autoDismissSeconds: nil
            )
        ))

        for theme in AppTheme.allCases {
            let palette = ThemePalette.forTheme(theme)
            for scale in [0.8, 1.0, 1.3] as [CGFloat] {
                let host = NSHostingView(
                    rootView: SidebarNoticeStackContainerView(queue: queue, palette: palette)
                        .environment(\.interfaceScale, scale)
                        .frame(width: SidebarNoticeMotionTokens.cardWidth * scale)
                        .preferredColorScheme(palette.colorScheme)
                )
                host.frame = NSRect(origin: .zero, size: NSSize(width: SidebarNoticeMotionTokens.cardWidth * scale, height: 280))
                host.layoutSubtreeIfNeeded()
                let beforeSize = host.fittingSize
                XCTAssertGreaterThan(beforeSize.height, 0)

                // 同步替換前卡並連續切換多種狀態
                queue.dismiss(id: AppState.appUpdateNoticeId)
                queue.presentEphemeralToast(
                    badge: .info,
                    title: "沙盒模擬重啟",
                    description: "（沙盒模擬）v0.1.0 驗證通過並已模擬重啟。",
                    duration: .long
                )
                host.layoutSubtreeIfNeeded()
                XCTAssertEqual(queue.visibleStack.count, 2)
                XCTAssertEqual(queue.visibleStack[0].item.id, SidebarNoticeQueue.ephemeralToastNoticeId)
                XCTAssertEqual(queue.visibleStack[1].item.id, "bg-persistent")
                XCTAssertGreaterThan(host.fittingSize.width, 0)
                XCTAssertGreaterThan(host.fittingSize.height, 0)

                // 還原以便下一輪主題／縮放測試
                queue.dismiss(id: SidebarNoticeQueue.ephemeralToastNoticeId)
                queue.upsert(SidebarNoticeItem(
                    id: AppState.appUpdateNoticeId,
                    payload: .task(
                        title: "下載 v0.1.0 更新",
                        state: .completed(primaryActionTitle: "立即重啟", waveToken: 1)
                    )
                ), atFront: true)
            }
        }
    }
}
