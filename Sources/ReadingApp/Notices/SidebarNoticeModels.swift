import Foundation
import SwiftUI

// @elyx .scratch/components/sidebar-notice-card.elyx
// @elyx .scratch/phase7-2-toast-redesign/sidebar-toast-gallery.elyx#sidebarToastAllScenarios

/// 統一動效與堆疊參數（與 `.scratch/components/sidebar-notice-card.elyx#sidebarNoticeMotionTokens` 1:1 對齊）。
public enum SidebarNoticeMotionTokens {
    public static let cardWidth: CGFloat = 192
    public static let anchorBottomSpacing: CGFloat = 10
    public static let frontCornerRadius: CGFloat = 14
    public static let depth1CornerRadius: CGFloat = 13
    public static let depth2CornerRadius: CGFloat = 12

    public static let enterDuration: Double = 0.38
    public static let enterBounce: Double = 0.18
    public static let enterOffsetY: CGFloat = 14
    public static let enterScale: CGFloat = 0.94

    public static let exitDuration: Double = 0.24
    public static let exitOffsetY: CGFloat = 14
    public static let exitScale: CGFloat = 0.95

    public static let heightMorphDuration: Double = 0.36
    public static let promoteDuration: Double = 0.38

    public static let completeWaveDuration: Double = 0.86
    public static let completeShakeDuration: Double = 0.64
    public static let badgeFillTransitionDuration: Double = 0.32

    public static let maxVisibleStackedCount: Int = 3
}

/// 5 種 `18×18` 語意徽章（涵蓋 Phase 7-1 更新與 Phase 7-2 通知語意系統）。
public enum SidebarNoticeBadgeKind: String, CaseIterable, Equatable, Hashable, Sendable {
    case download
    case success
    case info
    case warning
    case error

    public var symbolName: String {
        switch self {
        case .download: return "arrow.down"
        case .success: return "checkmark"
        case .info: return "bell.fill"
        case .warning: return "exclamationmark"
        case .error: return "exclamationmark"
        }
    }

    public func backgroundColor(in palette: ThemePalette) -> Color {
        switch self {
        case .download: return palette.affixBg
        case .success: return palette.hlMasteredBg
        case .info: return palette.hlLearningBg
        case .warning: return palette.hlLearningBg
        case .error: return palette.hlUnknownBg
        }
    }

    public func foregroundColor(in palette: ThemePalette) -> Color {
        switch self {
        case .download: return palette.hlProperDot
        case .success: return palette.hlMasteredDot
        case .info: return palette.hlLearningDot
        case .warning: return palette.hlLearningDot
        case .error: return palette.hlUnknownDot
        }
    }
}

public enum SidebarNoticePromoVisual: Equatable, Hashable, Sendable {
    case custom(id: String)
    case genericSlot(label: String)
}

public enum SidebarNoticeTaskState: Equatable, Hashable, Sendable {
    case downloading(progress: Double, remainingText: String?, canPause: Bool)
    case paused(progress: Double, remainingText: String?)
    case completed(primaryActionTitle: String?, waveToken: Int)
    /// Phase 7-6 (#211): 導覽中途下載完成時的靜態提示態（綠勾 100% + 提示文字，不顯示 CTA 與 `×`）。
    case completedQuiet(hint: String, waveToken: Int)
    case failed(message: String, retryTitle: String, shakeToken: Int)
}

public struct SidebarNoticeAction: Equatable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let isPrimary: Bool

    public init(id: String, title: String, isPrimary: Bool = false) {
        self.id = id
        self.title = title
        self.isPrimary = isPrimary
    }
}

/// 自動消失型輕量訊息的停留秒數規格（與 ADR-0014「停留生命週期與關閉鍵規則」對齊）。
public enum SidebarNoticeAutoDismissDuration: TimeInterval, CaseIterable, Equatable, Hashable, Sendable {
    /// 高頻短句確認（約 3 秒）。
    case short = 3.0
    /// 較長說明或單次操作失敗（約 5 秒）。
    case long = 5.0

    public var seconds: TimeInterval { rawValue }
}

public enum SidebarNoticePayload: Equatable, Hashable, Sendable {
    case promo(
        visual: SidebarNoticePromoVisual,
        title: String,
        description: String,
        primaryActionTitle: String = "立即查看"
    )
    case task(title: String, state: SidebarNoticeTaskState)
    case toast(
        badge: SidebarNoticeBadgeKind,
        title: String,
        description: String,
        action: SidebarNoticeAction? = nil,
        autoDismissSeconds: TimeInterval? = nil
    )

    /// 便利工廠：建立未附行動鈕、依規範秒數自動消失的輕量訊息（不顯示右上角 `×`）。
    public static func toast(
        badge: SidebarNoticeBadgeKind,
        title: String,
        description: String,
        autoDismiss: SidebarNoticeAutoDismissDuration
    ) -> SidebarNoticePayload {
        .toast(
            badge: badge,
            title: title,
            description: description,
            action: nil,
            autoDismissSeconds: autoDismiss.seconds
        )
    }
}

public struct SidebarNoticeItem: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public var payload: SidebarNoticePayload

    public init(id: String, payload: SidebarNoticePayload) {
        self.id = id
        self.payload = payload
    }

    public var badgeKind: SidebarNoticeBadgeKind? {
        switch payload {
        case .promo:
            return nil
        case .task(_, let state):
            switch state {
            case .downloading, .paused:
                return .download
            case .completed, .completedQuiet:
                return .success
            case .failed:
                return .error
            }
        case .toast(let badge, _, _, _, _):
            return badge
        }
    }

    public var isDownloadBadgePulsing: Bool {
        if case .task(_, .downloading) = payload {
            return true
        }
        return false
    }

    /// 僅未附行動鈕且具正秒數的 `.toast` 屬自動消失型；附行動鈕或 `nil` 秒數一律常駐停留。
    public var autoDismissSeconds: TimeInterval? {
        guard case .toast(_, _, _, let action, let seconds) = payload,
              action == nil,
              let seconds,
              seconds > 0
        else {
            return nil
        }
        return seconds
    }

    public var isAutoDismissing: Bool {
        autoDismissSeconds != nil
    }

    public var isPersistent: Bool {
        !isAutoDismissing
    }

    /// 以有無右上角 `×` 作為生命週期視覺暗號：自動消失型隱藏 `×`，常駐停留／含 CTA 型顯示 `×`。
    public var showsCloseButton: Bool {
        switch payload {
        case .promo:
            return true
        case .task(_, let state):
            switch state {
            case .completed, .completedQuiet:
                return false
            case .downloading, .paused, .failed:
                return true
            }
        case .toast:
            return !isAutoDismissing
        }
    }
}

public struct SidebarNoticeActionHandlers {
    public var onTapPromo: (() -> Void)?
    public var onPause: (() -> Void)?
    public var onResume: (() -> Void)?
    public var onCancel: (() -> Void)?
    public var onDismiss: (() -> Void)?
    public var onPrimaryAction: (() -> Void)?
    public var onSecondaryAction: (() -> Void)?
    public var onRetry: (() -> Void)?

    public init(
        onTapPromo: (() -> Void)? = nil,
        onPause: (() -> Void)? = nil,
        onResume: (() -> Void)? = nil,
        onCancel: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil,
        onPrimaryAction: (() -> Void)? = nil,
        onSecondaryAction: (() -> Void)? = nil,
        onRetry: (() -> Void)? = nil
    ) {
        self.onTapPromo = onTapPromo
        self.onPause = onPause
        self.onResume = onResume
        self.onCancel = onCancel
        self.onDismiss = onDismiss
        self.onPrimaryAction = onPrimaryAction
        self.onSecondaryAction = onSecondaryAction
        self.onRetry = onRetry
    }
}

public struct StackedNoticeCard: Identifiable, Equatable, Sendable {
    public let item: SidebarNoticeItem
    public let depth: Int
    public let scale: CGFloat
    public let yOffset: CGFloat
    public let opacity: Double
    public let cornerRadius: CGFloat

    public var id: String { item.id }
    public var isInteractive: Bool { depth == 0 }
}
