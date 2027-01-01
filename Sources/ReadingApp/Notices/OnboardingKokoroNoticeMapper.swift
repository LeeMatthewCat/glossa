import Foundation
import ReadingCore

/// Phase 7-6 (#215): 共用 Kokoro-82M 下載狀態與 `SidebarNoticeItem` 的單一對應邏輯，
/// 消除導覽列小卡與主畫面接手追蹤兩處重複維護。
public enum OnboardingKokoroNoticeMapper {
    public enum ReadyMode {
        case onboardingQuiet(hint: String = "導覽結束後即可選擇聲線")
        case mainAppInteractive(
            primaryActionTitle: String = "選擇朗讀聲線 ›",
            onPrimaryAction: () -> Void
        )
    }

    public static let cancelConfirmSpec = GlossaConfirmModalSpec(
        title: "確定要取消下載 Kokoro-82M？",
        message: "取消後將中止背景下載並維持使用 macOS 系統朗讀；之後仍可隨時在「設定 → 朗讀與測驗」重新下載。",
        confirmTitle: "確認取消下載",
        cancelTitle: "繼續下載",
        role: .destructive
    )

    public static func makeEntry(
        state: OnboardingKokoroDownloadState,
        noticeId: String,
        readyMode: ReadyMode,
        waveToken: Int,
        shakeToken: Int,
        onCancelDownloading: @escaping () -> Void,
        onCancelFailed: @escaping () -> Void,
        onRetry: @escaping () -> Void
    ) -> (item: SidebarNoticeItem, handlers: SidebarNoticeActionHandlers)? {
        let totalMB = Int(Double(NeuralTTSModelState.expectedDownloadBytes) / (1024.0 * 1024.0))

        switch state {
        case .downloading(let progress, let received, let total):
            let denom = max(1, total)
            let receivedMB = Int((Double(received) / Double(denom) * Double(totalMB)).rounded())
            return (
                item: SidebarNoticeItem(
                    id: noticeId,
                    payload: .task(
                        title: "下載 Kokoro-82M",
                        state: .downloading(
                            progress: progress,
                            remainingText: "\(receivedMB)/\(totalMB) MB",
                            canPause: false
                        )
                    )
                ),
                handlers: SidebarNoticeActionHandlers(onCancel: onCancelDownloading)
            )

        case .compiling(let progress):
            return (
                item: SidebarNoticeItem(
                    id: noticeId,
                    payload: .task(
                        title: "下載 Kokoro-82M",
                        state: .downloading(
                            progress: progress,
                            remainingText: "最佳化編譯中…",
                            canPause: false
                        )
                    )
                ),
                handlers: SidebarNoticeActionHandlers(onCancel: onCancelDownloading)
            )

        case .failed(let message):
            return (
                item: SidebarNoticeItem(
                    id: noticeId,
                    payload: .task(
                        title: "下載 Kokoro-82M 失敗",
                        state: .failed(
                            message: message,
                            retryTitle: "重試",
                            shakeToken: shakeToken
                        )
                    )
                ),
                handlers: SidebarNoticeActionHandlers(
                    onCancel: onCancelFailed,
                    onRetry: onRetry
                )
            )

        case .ready(installedBeforeOnboarding: false):
            switch readyMode {
            case .onboardingQuiet(let hint):
                return (
                    item: SidebarNoticeItem(
                        id: noticeId,
                        payload: .task(
                            title: "Kokoro-82M 已就緒",
                            state: .completedQuiet(hint: hint, waveToken: waveToken)
                        )
                    ),
                    handlers: SidebarNoticeActionHandlers()
                )
            case .mainAppInteractive(let primaryActionTitle, let onPrimaryAction):
                return (
                    item: SidebarNoticeItem(
                        id: noticeId,
                        payload: .task(
                            title: "Kokoro-82M 已就緒",
                            state: .completed(
                                primaryActionTitle: primaryActionTitle,
                                waveToken: waveToken
                            )
                        )
                    ),
                    handlers: SidebarNoticeActionHandlers(onPrimaryAction: onPrimaryAction)
                )
            }

        case .ready(installedBeforeOnboarding: true), .notInstalled:
            return nil
        }
    }

    @MainActor
    public static func sync(
        state: OnboardingKokoroDownloadState,
        into queue: SidebarNoticeQueue,
        noticeId: String,
        readyMode: ReadyMode,
        waveToken: Int,
        shakeToken: Int,
        onCancelDownloading: @escaping () -> Void,
        onCancelFailed: @escaping () -> Void,
        onRetry: @escaping () -> Void
    ) {
        if let entry = makeEntry(
            state: state,
            noticeId: noticeId,
            readyMode: readyMode,
            waveToken: waveToken,
            shakeToken: shakeToken,
            onCancelDownloading: onCancelDownloading,
            onCancelFailed: onCancelFailed,
            onRetry: onRetry
        ) {
            queue.upsert(entry.item, handlers: entry.handlers, atFront: true)
        } else {
            queue.dismiss(id: noticeId, notify: false)
        }
    }
}
