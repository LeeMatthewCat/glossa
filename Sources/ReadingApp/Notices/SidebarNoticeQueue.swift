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

    public private(set) var items: [SidebarNoticeItem] = []

    @ObservationIgnored private var handlersById: [String: SidebarNoticeActionHandlers] = [:]
    @ObservationIgnored private var autoDismissCancelById: [String: () -> Void] = [:]
    @ObservationIgnored private let scheduleAutoDismiss: AutoDismissScheduler

    public init(scheduleAutoDismiss: AutoDismissScheduler? = nil) {
        self.scheduleAutoDismiss = scheduleAutoDismiss ?? Self.defaultAutoDismissScheduler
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

    public func enqueue(
        _ item: SidebarNoticeItem,
        handlers: SidebarNoticeActionHandlers = .init(),
        atFront: Bool = false
    ) {
        if let existingIndex = items.firstIndex(where: { $0.id == item.id }) {
            items[existingIndex] = item
            handlersById[item.id] = handlers
            rescheduleAutoDismissIfNeeded(for: item)
            return
        }
        if atFront {
            items.insert(item, at: 0)
        } else {
            items.append(item)
        }
        handlersById[item.id] = handlers
        rescheduleAutoDismissIfNeeded(for: item)
    }

    public func upsert(
        _ item: SidebarNoticeItem,
        handlers: SidebarNoticeActionHandlers? = nil,
        atFront: Bool = false
    ) {
        if let existingIndex = items.firstIndex(where: { $0.id == item.id }) {
            items[existingIndex] = item
            if let handlers {
                handlersById[item.id] = handlers
            }
            rescheduleAutoDismissIfNeeded(for: item)
        } else {
            enqueue(item, handlers: handlers ?? .init(), atFront: atFront)
        }
    }

    public func dismiss(id: String, notify: Bool = true) {
        cancelAutoDismiss(for: id)
        let onDismiss = notify ? handlersById[id]?.onDismiss : nil
        items.removeAll { $0.id == id }
        handlersById.removeValue(forKey: id)
        onDismiss?()
    }

    public func dismissFront() {
        guard let frontId = items.first?.id else { return }
        dismiss(id: frontId)
    }

    public func clear() {
        for cancel in autoDismissCancelById.values {
            cancel()
        }
        autoDismissCancelById.removeAll()
        handlersById.removeAll()
        items.removeAll()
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

    private func rescheduleAutoDismissIfNeeded(for item: SidebarNoticeItem) {
        cancelAutoDismiss(for: item.id)
        guard let seconds = item.autoDismissSeconds, seconds > 0 else { return }
        let id = item.id
        autoDismissCancelById[id] = scheduleAutoDismiss(id, seconds) { [weak self] in
            self?.autoDismissCancelById.removeValue(forKey: id)
            self?.dismiss(id: id)
        }
    }

    private func cancelAutoDismiss(for id: String) {
        if let cancel = autoDismissCancelById.removeValue(forKey: id) {
            cancel()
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
