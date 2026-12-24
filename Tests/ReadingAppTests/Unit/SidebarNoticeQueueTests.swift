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
            payload: .promo(visual: .updateBook, title: "新版本 v0.1.0", description: "點擊下載")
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
                visual: .updateBook,
                title: "新版本 v0.1.0",
                description: "點擊直接下載並重啟套用，更新內容請見「關於」。"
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
                rootView: SidebarNoticeStackContainerView(queue: queue, palette: palette)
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
}
