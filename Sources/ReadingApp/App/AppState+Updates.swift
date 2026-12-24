import Foundation

extension AppState {
    public static let appUpdateNoticeId = "glossa.app.update"

    public var shouldShowCollapsedSidebarUpdateIndicator: Bool {
        switch updateController.state {
        case .upToDate, .checking:
            return false
        case .updateAvailable, .downloading, .paused, .readyToRelaunch, .relaunching, .failed:
            return true
        }
    }

    public func bindUpdateControllerToSidebarNotices() {
        updateController.onStateChanged = { [weak self] _ in
            self?.syncUpdateNoticeCard()
        }
        syncUpdateNoticeCard()
    }

    public func setAutoRestartAfterUpdateDownload(_ enabled: Bool) {
        updateController.autoRestartAfterDownload = enabled
        syncUpdateNoticeCard()
    }

    public func setAutoCheckForUpdates(_ enabled: Bool) {
        updateController.autoCheckForUpdates = enabled
    }

    public func openAboutUpdateSettings() {
        clearCrossPageReturnStack()
        stopSpeaking()
        selectedSettingsTab = .about
        destination = .settings
    }

    public func syncUpdateNoticeCard() {
        switch updateController.state {
        case .upToDate, .checking:
            sidebarNotices.dismiss(id: Self.appUpdateNoticeId)

        case .updateAvailable(let release):
            let item = SidebarNoticeItem(
                id: Self.appUpdateNoticeId,
                payload: .promo(
                    visual: .updateBook,
                    title: "新版本 \(release.displayVersion)",
                    description: "點擊直接下載並重啟套用，更新內容請見「關於」。"
                )
            )
            sidebarNotices.upsert(
                item,
                handlers: SidebarNoticeActionHandlers(
                    onTapPromo: { [weak self] in
                        self?.updateController.startDownload()
                    }
                ),
                atFront: true
            )

        case .downloading(let release, let progress, let canPause):
            let item = SidebarNoticeItem(
                id: Self.appUpdateNoticeId,
                payload: .task(
                    title: "下載 \(release.displayVersion) 更新",
                    state: .downloading(
                        progress: progress.fractionCompleted,
                        remainingText: progress.formattedRemainingTime,
                        canPause: canPause
                    )
                )
            )
            sidebarNotices.upsert(
                item,
                handlers: SidebarNoticeActionHandlers(
                    onPause: canPause ? { [weak self] in
                        self?.updateController.pauseDownload()
                    } : nil,
                    onCancel: { [weak self] in
                        self?.updateController.cancelDownload()
                    }
                ),
                atFront: true
            )

        case .paused(let release, let progress):
            let item = SidebarNoticeItem(
                id: Self.appUpdateNoticeId,
                payload: .task(
                    title: "下載 \(release.displayVersion) 更新",
                    state: .paused(
                        progress: progress.fractionCompleted,
                        remainingText: progress.formattedRemainingTime
                    )
                )
            )
            sidebarNotices.upsert(
                item,
                handlers: SidebarNoticeActionHandlers(
                    onResume: { [weak self] in
                        self?.updateController.resumeDownload()
                    },
                    onCancel: { [weak self] in
                        self?.updateController.cancelDownload()
                    }
                ),
                atFront: true
            )

        case .readyToRelaunch(let release, _, _):
            let ctaTitle: String? = updateController.autoRestartAfterDownload ? nil : "立即重啟"
            let item = SidebarNoticeItem(
                id: Self.appUpdateNoticeId,
                payload: .task(
                    title: "下載 \(release.displayVersion) 更新",
                    state: .completed(
                        primaryActionTitle: ctaTitle,
                        waveToken: updateController.completionWaveCount
                    )
                )
            )
            sidebarNotices.upsert(
                item,
                handlers: SidebarNoticeActionHandlers(
                    onPrimaryAction: { [weak self] in
                        self?.updateController.relaunchAndInstall()
                    }
                ),
                atFront: true
            )

        case .relaunching(let release):
            let item = SidebarNoticeItem(
                id: Self.appUpdateNoticeId,
                payload: .task(
                    title: "下載 \(release.displayVersion) 更新",
                    state: .completed(
                        primaryActionTitle: nil,
                        waveToken: updateController.completionWaveCount
                    )
                )
            )
            sidebarNotices.upsert(item, handlers: .init(), atFront: true)

        case .failed(let release, let message, let retryable):
            let title = release.map { "下載 \($0.displayVersion) 失敗" } ?? "軟體更新失敗"
            let item = SidebarNoticeItem(
                id: Self.appUpdateNoticeId,
                payload: .task(
                    title: title,
                    state: .failed(
                        message: message,
                        retryTitle: retryable ? "重新下載" : "重新檢查",
                        shakeToken: updateController.failureShakeCount
                    )
                )
            )
            sidebarNotices.upsert(
                item,
                handlers: SidebarNoticeActionHandlers(
                    onCancel: { [weak self] in
                        self?.updateController.cancelDownload()
                    },
                    onRetry: { [weak self] in
                        if retryable {
                            self?.updateController.retryDownload()
                        } else {
                            self?.updateController.checkForUpdatesManually()
                        }
                    }
                ),
                atFront: true
            )
        }
    }
}
