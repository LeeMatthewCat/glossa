import ReadingCore
import SwiftUI

// @elyx .scratch/phase7-1-about-and-update/about-and-update-complete-flow.elyx

struct AboutSettingsSectionView: View {
    let appState: AppState
    let palette: ThemePalette

    @State private var showLicenses: Bool
    @State private var loadedLicenses: [LicenseAttribution] = []
    @Environment(\.interfaceScale) private var uiScale

    init(
        appState: AppState,
        palette: ThemePalette,
        initiallyExpandedLicenses: Bool = false
    ) {
        self.appState = appState
        self.palette = palette
        self._showLicenses = State(initialValue: initiallyExpandedLicenses)
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var currentVersion: AppVersion {
        AppVersion.resolveCurrent()
    }

    private var updateController: AppUpdateController {
        appState.updateController
    }

    private var licenseSections: [AboutLicenseSection] {
        AboutLicenseCatalog.sections(dictionaryLicenses: loadedLicenses)
    }

    private var totalLicenseCount: Int {
        licenseSections.reduce(0) { $0 + $1.items.count }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: s.pt(22)) {
            appIdentityGroup
            softwareUpdateGroup
            openSourceLicensesGroup
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            if loadedLicenses.isEmpty {
                loadedLicenses = appState.service.dictionaryLicenses()
            }
        }
    }

    // MARK: - Group 1: 關於 Glossa (#aboutUpToDate)

    private var appIdentityGroup: some View {
        aboutGroup(title: "關於 Glossa") {
            HStack(alignment: .center, spacing: s.pt(14)) {
                OnboardingFlatIconView(
                    theme: appState.preferences.theme,
                    size: s.pt(48)
                )

                VStack(alignment: .leading, spacing: s.pt(3)) {
                    Text("Glossa")
                        .font(s.font(18, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                    Text("原生 macOS 英文精讀與詞彙記憶工作台")
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                }

                Spacer(minLength: s.pt(12))

                Text("目前版本 \(currentVersion.displayString)")
                    .font(s.font(13.5, weight: .bold))
                    .foregroundStyle(palette.inkSecondary)
            }
            .padding(.horizontal, s.pt(18))
            .padding(.vertical, s.pt(16))
        }
    }

    // MARK: - Group 2: 軟體更新 (#aboutUpToDate, #aboutUpdateAvailable, #aboutDownloading, #aboutDownloadComplete)

    private var softwareUpdateGroup: some View {
        let autoRestartBinding = Binding<Bool>(
            get: { updateController.autoRestartAfterDownload },
            set: { appState.setAutoRestartAfterUpdateDownload($0) }
        )
        let autoCheckBinding = Binding<Bool>(
            get: { updateController.autoCheckForUpdates },
            set: { appState.setAutoCheckForUpdates($0) }
        )

        return aboutGroup(title: "軟體更新") {
            VStack(spacing: 0) {
                updateTopArea

                rowDivider

                toggleRow(title: "下載完成後自動重啟", isOn: autoRestartBinding)

                rowDivider

                toggleRow(title: "自動偵測新版本", isOn: autoCheckBinding)
            }
        }
    }

    @ViewBuilder
    private var updateTopArea: some View {
        switch updateController.state {
        case .upToDate:
            HStack(alignment: .center, spacing: s.pt(18)) {
                VStack(alignment: .leading, spacing: s.pt(3)) {
                    Text("目前已是最新版本（\(currentVersion.displayString)）")
                        .font(s.font(14.5, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                    Text("目前尚無新版本釋出")
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                }

                Spacer(minLength: s.pt(12))

                ThemedActionButton(title: "檢查更新", role: .secondary, palette: palette) {
                    updateController.checkForUpdatesManually()
                }
            }
            .padding(.horizontal, s.pt(18))
            .padding(.vertical, s.pt(15))

        case .checking:
            HStack(alignment: .center, spacing: s.pt(18)) {
                VStack(alignment: .leading, spacing: s.pt(3)) {
                    Text("正在檢查新版本…")
                        .font(s.font(14.5, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                    Text("正在確認是否有可用的軟體更新")
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                }

                Spacer(minLength: s.pt(12))

                HStack(spacing: s.pt(6)) {
                    ProgressView()
                        .controlSize(.small)
                    Text("檢查中…")
                        .font(s.font(13))
                        .foregroundStyle(palette.inkSecondary)
                }
                .padding(.horizontal, s.pt(14))
                .padding(.vertical, s.pt(7))
                .background(
                    RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                        .fill(palette.bgSurfaceSoft)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }
            .padding(.horizontal, s.pt(18))
            .padding(.vertical, s.pt(15))

        case .updateAvailable(let release):
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: s.pt(18)) {
                    VStack(alignment: .leading, spacing: s.pt(3)) {
                        Text("發現新版本 \(release.displayVersion)")
                            .font(s.font(14.5, weight: .bold))
                            .foregroundStyle(palette.inkPrimary)
                        let sizeLabel = release.formattedFileSize.map { "尚未下載安裝檔（約 \($0)）" } ?? "尚未下載安裝檔"
                        Text(sizeLabel)
                            .font(s.font(12.5))
                            .foregroundStyle(palette.inkMuted)
                    }

                    Spacer(minLength: s.pt(12))

                    HStack(spacing: s.pt(8)) {
                        ThemedActionButton(
                            title: "重新檢查",
                            role: .secondary,
                            layout: .inline(horizontalPadding: 12),
                            palette: palette
                        ) {
                            updateController.checkForUpdatesManually()
                        }
                        ThemedActionButton(title: "下載並重啟更新", role: .primary, palette: palette) {
                            updateController.startDownload()
                        }
                    }
                }
                .padding(.horizontal, s.pt(18))
                .padding(.vertical, s.pt(15))

                if !release.releaseNotes.isEmpty {
                    VStack(alignment: .leading, spacing: s.pt(6)) {
                        Text("\(release.displayVersion) 更新內容")
                            .font(s.font(12.5, weight: .bold))
                            .foregroundStyle(palette.inkSecondary)
                        ForEach(Array(release.releaseNotes.enumerated()), id: \.offset) { _, line in
                            Text("• \(line)")
                                .font(s.font(13))
                                .foregroundStyle(palette.inkPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, s.pt(18))
                    .padding(.vertical, s.pt(13))
                    .background(palette.bgSurfaceSoft)
                    .overlay(alignment: .top) {
                        rowDivider
                    }
                }
            }

        case .downloading(let release, let progress, let canPause):
            VStack(alignment: .leading, spacing: s.pt(12)) {
                HStack(alignment: .center, spacing: s.pt(18)) {
                    VStack(alignment: .leading, spacing: s.pt(3)) {
                        Text("正在下載 Glossa \(release.displayVersion)（\(progress.percentage)%）")
                            .font(s.font(14.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(palette.inkPrimary)
                        let tail = updateController.autoRestartAfterDownload
                            ? "下載完成並驗證 EdDSA 簽章後將自動重啟"
                            : "下載完成並驗證 EdDSA 簽章後可點擊重啟"
                        Text("\(progress.formattedElapsedAndSize) · \(tail)")
                            .font(s.font(12.5))
                            .monospacedDigit()
                            .foregroundStyle(palette.inkMuted)
                    }

                    Spacer(minLength: s.pt(12))

                    HStack(spacing: s.pt(8)) {
                        if canPause {
                            ThemedActionButton(title: "暫停", role: .secondary, palette: palette) {
                                updateController.pauseDownload()
                            }
                        }
                        ThemedActionButton(title: "取消", role: .secondary, palette: palette) {
                            updateController.cancelDownload()
                        }
                    }
                }

                CapsuleProgressBar(fraction: progress.fractionCompleted, fill: palette.accent, palette: palette)

                Text(
                    updateController.autoRestartAfterDownload
                        ? "下載期間仍可正常閱讀與查詞；若未取消，將於驗證完成後自動重新啟動 Glossa。"
                        : "下載期間仍可正常閱讀與查詞；下載完成後可隨時點擊立即重啟套用更新。"
                )
                .font(s.font(12.5))
                .foregroundStyle(palette.inkMuted)
            }
            .padding(.horizontal, s.pt(18))
            .padding(.vertical, s.pt(16))

        case .paused(let release, let progress):
            VStack(alignment: .leading, spacing: s.pt(12)) {
                HStack(alignment: .center, spacing: s.pt(18)) {
                    VStack(alignment: .leading, spacing: s.pt(3)) {
                        Text("已暫停下載 Glossa \(release.displayVersion)（\(progress.percentage)%）")
                            .font(s.font(14.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(palette.inkPrimary)
                        Text("\(progress.formattedElapsedAndSize) · 已暫停下載")
                            .font(s.font(12.5))
                            .monospacedDigit()
                            .foregroundStyle(palette.inkMuted)
                    }

                    Spacer(minLength: s.pt(12))

                    HStack(spacing: s.pt(8)) {
                        ThemedActionButton(title: "繼續下載", role: .primary, palette: palette) {
                            updateController.resumeDownload()
                        }
                        ThemedActionButton(title: "取消", role: .secondary, palette: palette) {
                            updateController.cancelDownload()
                        }
                    }
                }

                CapsuleProgressBar(fraction: progress.fractionCompleted, fill: palette.accent, palette: palette)
            }
            .padding(.horizontal, s.pt(18))
            .padding(.vertical, s.pt(16))

        case .readyToRelaunch(let release, let totalElapsed, _):
            VStack(alignment: .leading, spacing: s.pt(12)) {
                HStack(alignment: .center, spacing: s.pt(18)) {
                    VStack(alignment: .leading, spacing: s.pt(3)) {
                        Text("Glossa \(release.displayVersion) 下載完成（100%）")
                            .font(s.font(14.5, weight: .bold))
                            .foregroundStyle(palette.hlMasteredInk)
                        let sizeSegment = release.formattedFileSize.map { " · \($0)" } ?? ""
                        Text("總耗時 \(AppUpdateDownloadProgress.formatClock(totalElapsed))\(sizeSegment) · EdDSA 簽章驗證通過")
                            .font(s.font(12.5))
                            .monospacedDigit()
                            .foregroundStyle(palette.inkMuted)
                    }

                    Spacer(minLength: s.pt(12))

                    ThemedActionButton(title: "立即重啟更新", role: .success, palette: palette) {
                        updateController.relaunchAndInstall()
                    }
                }

                CapsuleProgressBar(fraction: 1.0, fill: palette.hlMasteredDot, palette: palette)

                Text(
                    updateController.autoRestartAfterDownload
                        ? "即將自動重新啟動並套用 \(release.displayVersion)，或點擊右側按鈕立即重啟。"
                        : "已完成簽章驗證，點擊右側按鈕即可立即重新啟動並套用 \(release.displayVersion)。"
                )
                .font(s.font(12.5))
                .foregroundStyle(palette.inkMuted)
            }
            .padding(.horizontal, s.pt(18))
            .padding(.vertical, s.pt(16))

        case .relaunching(let release):
            VStack(alignment: .leading, spacing: s.pt(12)) {
                VStack(alignment: .leading, spacing: s.pt(3)) {
                    Text("正在重新啟動並套用 Glossa \(release.displayVersion)…")
                        .font(s.font(14.5, weight: .bold))
                        .foregroundStyle(palette.hlMasteredInk)
                    Text("EdDSA 簽章驗證通過，即將自動套用新版本")
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                }
                CapsuleProgressBar(fraction: 1.0, fill: palette.hlMasteredDot, palette: palette)
            }
            .padding(.horizontal, s.pt(18))
            .padding(.vertical, s.pt(16))

        case .failed(let release, let message, let retryable):
            let presentation = updateController.state.presentation
            HStack(alignment: .center, spacing: s.pt(18)) {
                VStack(alignment: .leading, spacing: s.pt(3)) {
                    Text(presentation.failedAboutHeading ?? "檢查更新失敗")
                        .font(s.font(14.5, weight: .bold))
                        .foregroundStyle(palette.hlUnknownDot)
                    Text(message)
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: s.pt(12))

                HStack(spacing: s.pt(8)) {
                    if release != nil {
                        ThemedActionButton(title: "取消", role: .secondary, palette: palette) {
                            updateController.cancelDownload()
                        }
                    }
                    ThemedActionButton(
                        title: presentation.retryActionTitle ?? "重新檢查",
                        role: .secondary,
                        palette: palette
                    ) {
                        if retryable {
                            updateController.retryDownload()
                        } else {
                            updateController.checkForUpdatesManually()
                        }
                    }
                }
            }
            .padding(.horizontal, s.pt(18))
            .padding(.vertical, s.pt(15))
        }
    }

    private func toggleRow(title: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: s.pt(18)) {
            Text(title)
                .font(s.font(14.5, weight: .bold))
                .foregroundStyle(palette.inkPrimary)
            Spacer(minLength: s.pt(12))
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(palette.accent)
        }
        .padding(.horizontal, s.pt(18))
        .padding(.vertical, s.pt(14))
    }

    // MARK: - Group 3: 開源授權 (#aboutLicensesExpanded, #181 / Item 5)

    // @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item05LicenseCollapsed
    // @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item05LicenseExpanded
    private var openSourceLicensesGroup: some View {
        aboutGroup(title: "開源授權") {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    showLicenses.toggle()
                } label: {
                    HStack(alignment: .center, spacing: s.pt(18)) {
                        Text("查看開源授權條款（\(totalLicenseCount) 項）")
                            .font(s.font(14.5, weight: .bold))
                            .foregroundStyle(palette.inkPrimary)

                        Spacer(minLength: s.pt(12))

                        Text(showLicenses ? "收合" : "展開")
                            .font(s.font(13, weight: .bold))
                            .foregroundStyle(palette.accent)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, s.pt(18))
                    .padding(.vertical, s.pt(14))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()

                CollapsibleDrawer(
                    isExpanded: showLicenses,
                    openDuration: 0.22,
                    closeDuration: 0.18,
                    driftDistance: 6
                ) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(licenseSections) { section in
                            rowDivider
                            licenseSectionView(section)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func licenseSectionView(_ section: AboutLicenseSection) -> some View {
        let isCompactSection = section.items.count <= 1
        return VStack(alignment: .leading, spacing: s.pt(isCompactSection ? 8 : 10)) {
            Text(section.title)
                .font(s.font(12, weight: .bold))
                .foregroundStyle(palette.inkSecondary)

            ForEach(section.items) { item in
                VStack(alignment: .leading, spacing: s.pt(isCompactSection ? 3 : 2)) {
                    HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                        Text(item.name)
                            .font(s.font(13.5, weight: .bold))
                            .foregroundStyle(palette.inkPrimary)

                        Spacer(minLength: s.pt(8))

                        HStack(spacing: s.pt(6)) {
                            Text(item.license)
                                .font(s.font(12, weight: item.isHighlightedLink ? .bold : .regular))
                                .foregroundStyle(palette.accent)

                            if let urlString = item.url, let url = URL(string: urlString) {
                                Text("·")
                                    .font(s.font(12, weight: item.isHighlightedLink ? .bold : .regular))
                                    .foregroundStyle(palette.accent)
                                Link(item.linkLabel, destination: url)
                                    .font(s.font(12, weight: item.isHighlightedLink ? .bold : .regular))
                                    .foregroundStyle(palette.accent)
                                    .pointingHandHover()
                            }
                        }
                    }

                    if let note = item.note, !note.isEmpty {
                        Text(note)
                            .font(s.font(12.5))
                            .foregroundStyle(palette.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.horizontal, s.pt(18))
        .padding(.vertical, s.pt(14))
    }

    // MARK: - Helpers

    private func aboutGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            Text(title)
                .font(s.font(13.5, weight: .bold))
                .foregroundStyle(palette.inkSecondary)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(11), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
        }
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(palette.borderHairline)
            .frame(height: 1)
    }
}
