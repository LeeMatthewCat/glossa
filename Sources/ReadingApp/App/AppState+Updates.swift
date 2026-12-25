import Foundation

extension AppState {
    public static let appUpdateNoticeId = "glossa.app.update"

    public var shouldShowCollapsedSidebarUpdateIndicator: Bool {
        updateController.state.presentation.showsCollapsedIndicator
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
        if destination == .quiz && hasUnfinishedActiveQuizProgress {
            pendingQuizExitSettingsTab = .about
            requestExitActiveQuiz(targetDestination: .settings)
            return
        }
        clearCrossPageReturnStack()
        stopSpeaking()
        selectedSettingsTab = .about
        destination = .settings
    }

    public func syncUpdateNoticeCard() {
        let presentation = updateController.state.presentation
        switch updateController.state {
        case .upToDate:
            dismissedUpdatePromoVersion = nil
            sidebarNotices.dismiss(id: Self.appUpdateNoticeId, notify: false)

        case .checking(let isManual):
            if isManual {
                dismissedUpdatePromoVersion = nil
            }
            sidebarNotices.dismiss(id: Self.appUpdateNoticeId, notify: false)

        case .updateAvailable(let release):
            if dismissedUpdatePromoVersion == release.version {
                sidebarNotices.dismiss(id: Self.appUpdateNoticeId, notify: false)
                return
            }
            let item = SidebarNoticeItem(
                id: Self.appUpdateNoticeId,
                payload: .promo(
                    visual: .custom(id: UpdateFlatBookBannerGraphic.promoVisualId),
                    title: "新版本 \(release.displayVersion)",
                    description: "更新內容請見「設定 - 關於」。",
                    primaryActionTitle: "↓ 下載更新"
                )
            )
            sidebarNotices.upsert(
                item,
                handlers: SidebarNoticeActionHandlers(
                    onTapPromo: { [weak self] in
                        self?.openAboutUpdateSettings()
                    },
                    onDismiss: { [weak self] in
                        self?.dismissedUpdatePromoVersion = release.version
                    },
                    onPrimaryAction: { [weak self] in
                        self?.updateController.startDownload()
                    }
                ),
                atFront: true
            )

        case .downloading(let release, let progress, let canPause):
            dismissedUpdatePromoVersion = nil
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

        case .failed(_, let message, let retryable):
            let item = SidebarNoticeItem(
                id: Self.appUpdateNoticeId,
                payload: .task(
                    title: presentation.failedNoticeTitle ?? "軟體更新失敗",
                    state: .failed(
                        message: message,
                        retryTitle: presentation.retryActionTitle ?? "重新檢查",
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
