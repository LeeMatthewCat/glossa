import Foundation
import Observation

/// 全 App 共用的「導覽列小卡」狀態佇列（底邊錨定、多卡向上錯層堆疊、單一真相來源）。
@MainActor @Observable
public final class SidebarNoticeQueue {
    public typealias AutoDismissScheduler = (
        _ id: String,
        _ delay: TimeInterval,
        _ onFire: @escaping @MainActor () -> Void
    ) -> () -> Void

    public static let ephemeralToastNoticeId = "glossa.toast.ephemeral"

    private struct AutoDismissState {
        var remainingSeconds: TimeInterval
        var startedAt: Date?
        var isPausedByHover: Bool
        var cancelTimer: (() -> Void)?
        var activeTimerToken: Int
    }

    public private(set) var items: [SidebarNoticeItem] = []

    @ObservationIgnored private var handlersById: [String: SidebarNoticeActionHandlers] = [:]
    @ObservationIgnored private var autoDismissStatesById: [String: AutoDismissState] = [:]
    @ObservationIgnored private var nextTimerToken: Int = 0
    @ObservationIgnored private let scheduleAutoDismiss: AutoDismissScheduler
    @ObservationIgnored private let now: () -> Date

    public init(
        scheduleAutoDismiss: AutoDismissScheduler? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.scheduleAutoDismiss = scheduleAutoDismiss ?? Self.defaultAutoDismissScheduler
        self.now = now
    }

    public var visibleStack: [StackedNoticeCard] {
        let slice = items.prefix(SidebarNoticeMotionTokens.maxVisibleStackedCount)
        return slice.enumerated().map { depth, item in
            let spec = Self.stackLayerSpec(for: depth)
            return StackedNoticeCard(
                item: item,
                depth: depth,
                scale: spec.scale,
                yOffset: spec.yOffset,
                opacity: spec.opacity,
                cornerRadius: spec.cornerRadius
            )
        }
    }

    /// 供外層容器保留後方錯層卡片向上露出的空間，確保卡片一律向上增高不壓底。
    public var topPeekPadding: CGFloat {
        switch visibleStack.count {
        case 0, 1: return 0
        case 2: return 10
        default: return 19
        }
    }

    /// 以單一臨時槽位在最前方顯示自動消失型小卡，不覆蓋後方既有常駐卡，倒數結束後自動退場還原。
    public func presentEphemeralToast(
        id: String = SidebarNoticeQueue.ephemeralToastNoticeId,
        badge: SidebarNoticeBadgeKind,
        title: String,
        description: String,
        duration: SidebarNoticeAutoDismissDuration = .short,
        handlers: SidebarNoticeActionHandlers = .init()
    ) {
        let item = SidebarNoticeItem(
            id: id,
            payload: .toast(
                badge: badge,
                title: title,
                description: description,
                autoDismiss: duration
            )
        )
        upsert(item, handlers: handlers, atFront: true)
    }

    public func enqueue(
        _ item: SidebarNoticeItem,
        handlers: SidebarNoticeActionHandlers = .init(),
        atFront: Bool = false
    ) {
        upsertItem(item, handlers: handlers, replaceHandlers: true, atFront: atFront)
    }

    public func upsert(
        _ item: SidebarNoticeItem,
        handlers: SidebarNoticeActionHandlers? = nil,
        atFront: Bool = false
    ) {
        upsertItem(
            item,
            handlers: handlers ?? .init(),
            replaceHandlers: handlers != nil,
            atFront: atFront
        )
    }

    public func dismiss(id: String, notify: Bool = true) {
        cancelAndRemoveAutoDismissState(for: id)
        let onDismiss = notify ? handlersById[id]?.onDismiss : nil
        items.removeAll { $0.id == id }
        handlersById.removeValue(forKey: id)
        syncAutoDismissTimers()
        onDismiss?()
    }

    public func dismissFront() {
        guard let frontId = items.first?.id else { return }
        dismiss(id: frontId)
    }

    public func clear() {
        for state in autoDismissStatesById.values {
            state.cancelTimer?()
        }
        autoDismissStatesById.removeAll()
        handlersById.removeAll()
        items.removeAll()
    }

    // MARK: - Hover Pause & Countdown Introspection

    public func setHovering(_ isHovering: Bool, id: String) {
        guard var state = autoDismissStatesById[id] else { return }
        if isHovering {
            guard items.first?.id == id, !state.isPausedByHover else { return }
            freezeTimer(for: id, setHoverPaused: true)
        } else {
            guard state.isPausedByHover else { return }
            state.isPausedByHover = false
            autoDismissStatesById[id] = state
            syncAutoDismissTimers()
        }
    }

    public func isHoverPaused(id: String) -> Bool {
        autoDismissStatesById[id]?.isPausedByHover ?? false
    }

    public func remainingAutoDismissSeconds(id: String) -> TimeInterval? {
        guard let state = autoDismissStatesById[id] else { return nil }
        if state.isPausedByHover {
            return state.remainingSeconds
        }
        if let startedAt = state.startedAt {
            let elapsed = max(0, now().timeIntervalSince(startedAt))
            return max(0, state.remainingSeconds - elapsed)
        }
        return state.remainingSeconds
    }

    // MARK: - Action Dispatch Seam

    public func handlePromoTap(id: String) {
        handlersById[id]?.onTapPromo?()
    }

    public func handlePause(id: String) {
        handlersById[id]?.onPause?()
    }

    public func handleResume(id: String) {
        handlersById[id]?.onResume?()
    }

    public func handleCancel(id: String) {
        if let handler = handlersById[id]?.onCancel {
            handler()
        } else {
            dismiss(id: id)
        }
    }

    public func handlePrimaryAction(id: String) {
        handlersById[id]?.onPrimaryAction?()
    }

    public func handleSecondaryAction(id: String) {
        handlersById[id]?.onSecondaryAction?()
    }

    public func handleRetry(id: String) {
        handlersById[id]?.onRetry?()
    }

    // MARK: - Private Helpers

    private var leadingEphemeralCount: Int {
        items.prefix(while: \.isAutoDismissing).count
    }

    private func upsertItem(
        _ item: SidebarNoticeItem,
        handlers: SidebarNoticeActionHandlers,
        replaceHandlers: Bool,
        atFront: Bool
    ) {
        if let existingIndex = items.firstIndex(where: { $0.id == item.id }) {
            let previousItem = items[existingIndex]
            items[existingIndex] = item
            if replaceHandlers {
                handlersById[item.id] = handlers
            }
            if item.isAutoDismissing {
                if atFront && existingIndex != 0 {
                    let moved = items.remove(at: existingIndex)
                    items.insert(moved, at: 0)
                } else if !previousItem.isAutoDismissing {
                    let targetIndex = leadingEphemeralCount
                    if existingIndex > targetIndex {
                        let moved = items.remove(at: existingIndex)
                        items.insert(moved, at: targetIndex)
                    }
                }
            } else if atFront {
                let targetIndex = leadingEphemeralCount
                if existingIndex > targetIndex {
                    let moved = items.remove(at: existingIndex)
                    items.insert(moved, at: targetIndex)
                }
            }
            resetAutoDismissState(for: item)
            syncAutoDismissTimers()
            return
        }

        let insertionIndex: Int
        if item.isAutoDismissing {
            insertionIndex = atFront ? 0 : leadingEphemeralCount
        } else if atFront {
            // 常駐卡遇到前方正顯示的短暫自動消失卡時，排在其後方首位，待短暫卡退場後自動接手最前。
            insertionIndex = leadingEphemeralCount
        } else {
            insertionIndex = items.endIndex
        }

        items.insert(item, at: insertionIndex)
        handlersById[item.id] = handlers
        resetAutoDismissState(for: item)
        syncAutoDismissTimers()
    }

    private func allocateTimerToken() -> Int {
        nextTimerToken += 1
        return nextTimerToken
    }

    private func resetAutoDismissState(for item: SidebarNoticeItem) {
        guard let seconds = item.autoDismissSeconds else {
            cancelAndRemoveAutoDismissState(for: item.id)
            return
        }
        let previous = autoDismissStatesById[item.id]
        previous?.cancelTimer?()
        autoDismissStatesById[item.id] = AutoDismissState(
            remainingSeconds: seconds,
            startedAt: nil,
            isPausedByHover: previous?.isPausedByHover ?? false,
            cancelTimer: nil,
            activeTimerToken: allocateTimerToken()
        )
    }

    private func cancelAndRemoveAutoDismissState(for id: String) {
        if let state = autoDismissStatesById.removeValue(forKey: id) {
            state.cancelTimer?()
        }
    }

    private func freezeTimer(for id: String, setHoverPaused: Bool) {
        guard var state = autoDismissStatesById[id] else { return }
        if let startedAt = state.startedAt {
            let elapsed = max(0, now().timeIntervalSince(startedAt))
            state.remainingSeconds = max(0.05, state.remainingSeconds - elapsed)
            state.startedAt = nil
        }
        let cancel = state.cancelTimer
        state.cancelTimer = nil
        state.isPausedByHover = setHoverPaused
        state.activeTimerToken = allocateTimerToken()
        autoDismissStatesById[id] = state
        cancel?()
    }

    /// 僅最前（depth 0）且未被游標懸停暫停的自動消失卡啟動倒數；後方排隊卡片暫停保存剩餘秒數。
    private func syncAutoDismissTimers() {
        let validIds = Set(items.map(\.id))
        let frontId = items.first?.id

        for id in Array(autoDismissStatesById.keys) where !validIds.contains(id) {
            cancelAndRemoveAutoDismissState(for: id)
        }

        for id in Array(autoDismissStatesById.keys) where id != frontId {
            guard let state = autoDismissStatesById[id] else { continue }
            if state.isPausedByHover || state.startedAt != nil || state.cancelTimer != nil {
                freezeTimer(for: id, setHoverPaused: false)
            }
        }

        guard let frontId, var frontState = autoDismissStatesById[frontId] else { return }
        guard !frontState.isPausedByHover, frontState.cancelTimer == nil else { return }

        let token = allocateTimerToken()
        let delay = max(0.05, frontState.remainingSeconds)
        frontState.remainingSeconds = delay
        frontState.startedAt = now()
        frontState.activeTimerToken = token
        autoDismissStatesById[frontId] = frontState

        let cancel = scheduleAutoDismiss(frontId, delay) { [weak self] in
            self?.handleAutoDismissFired(id: frontId, token: token)
        }
        // 排程器若同步觸發回呼，狀態可能已被移除，故需先檢查 token 再保存取消 handle。
        if var latest = autoDismissStatesById[frontId], latest.activeTimerToken == token {
            latest.cancelTimer = cancel
            autoDismissStatesById[frontId] = latest
        } else {
            cancel()
        }
    }

    private func handleAutoDismissFired(id: String, token: Int) {
        guard let state = autoDismissStatesById[id],
              state.activeTimerToken == token,
              !state.isPausedByHover,
              items.first?.id == id
        else {
            return
        }
        autoDismissStatesById.removeValue(forKey: id)
        dismiss(id: id)
    }

    private static func stackLayerSpec(for depth: Int) -> (scale: CGFloat, yOffset: CGFloat, opacity: Double, cornerRadius: CGFloat) {
        switch depth {
        case 0:
            return (1.00, 0, 1.00, SidebarNoticeMotionTokens.frontCornerRadius)
        case 1:
            return (0.93, -10, 0.76, SidebarNoticeMotionTokens.depth1CornerRadius)
        default:
            return (0.86, -19, 0.54, SidebarNoticeMotionTokens.depth2CornerRadius)
        }
    }

    private static let defaultAutoDismissScheduler: AutoDismissScheduler = { _, delay, onFire in
        let task = Task { @MainActor in
            let nanos = UInt64(max(0.05, delay) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            onFire()
        }
        return { task.cancel() }
    }
}
