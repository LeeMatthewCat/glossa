import ReadingCore
import SwiftUI

// @elyx .scratch/phase7-1-about-and-update/about-and-update-complete-flow.elyx

struct AboutSettingsSectionView: View {
    let appState: AppState
    let palette: ThemePalette

    @State private var showLicenses: Bool = false
    @State private var loadedLicenses: [LicenseAttribution] = []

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
        VStack(alignment: .leading, spacing: 22) {
            appIdentityGroup
            softwareUpdateGroup
            openSourceLicensesGroup
        }
        .onAppear {
            if loadedLicenses.isEmpty {
                loadedLicenses = appState.service.dictionaryLicenses()
            }
        }
    }

    // MARK: - Group 1: 關於 Glossa (#aboutUpToDate)

    private var appIdentityGroup: some View {
        aboutGroup(title: "關於 Glossa") {
            HStack(alignment: .center, spacing: 14) {
                OnboardingFlatIconView(
                    theme: appState.preferences.theme,
                    size: 48
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text("Glossa")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                    Text("原生 macOS 英文精讀與詞彙記憶工作台")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)
                }

                Spacer(minLength: 12)

                Text("目前版本 \(currentVersion.displayString)")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(palette.inkSecondary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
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
            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("目前已是最新版本（\(currentVersion.displayString)）")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                    Text("目前尚無新版本釋出")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)
                }

                Spacer(minLength: 12)

                secondaryButton(title: "檢查更新") {
                    updateController.checkForUpdatesManually()
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 15)

        case .checking:
            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("正在檢查新版本…")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                    Text("正在確認是否有可用的軟體更新")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)
                }

                Spacer(minLength: 12)

                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("檢查中…")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkSecondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(palette.bgSurfaceSoft)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 15)

        case .updateAvailable(let release):
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 18) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("發現新版本 \(release.displayVersion)")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(palette.inkPrimary)
                        let sizeLabel = release.formattedFileSize.map { "尚未下載安裝檔（約 \($0)）" } ?? "尚未下載安裝檔"
                        Text(sizeLabel)
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.inkMuted)
                    }

                    Spacer(minLength: 12)

                    HStack(spacing: 8) {
                        secondaryButton(title: "重新檢查", horizontalPadding: 12) {
                            updateController.checkForUpdatesManually()
                        }
                        primaryButton(title: "下載並重啟更新") {
                            updateController.startDownload()
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 15)

                if !release.releaseNotes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(release.displayVersion) 更新內容")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(palette.inkSecondary)
                        ForEach(Array(release.releaseNotes.enumerated()), id: \.offset) { _, line in
                            Text("• \(line)")
                                .font(.system(size: 13))
                                .foregroundStyle(palette.inkPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 13)
                    .background(palette.bgSurfaceSoft)
                    .overlay(alignment: .top) {
                        rowDivider
                    }
                }
            }

        case .downloading(let release, let progress, let canPause):
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 18) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("正在下載 Glossa \(release.displayVersion)（\(progress.percentage)%）")
                            .font(.system(size: 14.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(palette.inkPrimary)
                        let tail = updateController.autoRestartAfterDownload
                            ? "下載完成並驗證 EdDSA 簽章後將自動重啟"
                            : "下載完成並驗證 EdDSA 簽章後可點擊重啟"
                        Text("\(progress.formattedElapsedAndSize) · \(tail)")
                            .font(.system(size: 12.5))
                            .monospacedDigit()
                            .foregroundStyle(palette.inkMuted)
                    }

                    Spacer(minLength: 12)

                    HStack(spacing: 8) {
                        if canPause {
                            secondaryButton(title: "暫停") {
                                updateController.pauseDownload()
                            }
                        }
                        secondaryButton(title: "取消") {
                            updateController.cancelDownload()
                        }
                    }
                }

                progressTrack(fraction: progress.fractionCompleted, fill: palette.accent)

                Text(
                    updateController.autoRestartAfterDownload
                        ? "下載期間仍可正常閱讀與查詞；若未取消，將於驗證完成後自動重新啟動 Glossa。"
                        : "下載期間仍可正常閱讀與查詞；下載完成後可隨時點擊立即重啟套用更新。"
                )
                .font(.system(size: 12.5))
                .foregroundStyle(palette.inkMuted)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)

        case .paused(let release, let progress):
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 18) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("已暫停下載 Glossa \(release.displayVersion)（\(progress.percentage)%）")
                            .font(.system(size: 14.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(palette.inkPrimary)
                        Text("\(progress.formattedElapsedAndSize) · 已暫停下載")
                            .font(.system(size: 12.5))
                            .monospacedDigit()
                            .foregroundStyle(palette.inkMuted)
                    }

                    Spacer(minLength: 12)

                    HStack(spacing: 8) {
                        primaryButton(title: "繼續下載") {
                            updateController.resumeDownload()
                        }
                        secondaryButton(title: "取消") {
                            updateController.cancelDownload()
                        }
                    }
                }

                progressTrack(fraction: progress.fractionCompleted, fill: palette.accent)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)

        case .readyToRelaunch(let release, let totalElapsed, _):
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 18) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Glossa \(release.displayVersion) 下載完成（100%）")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(palette.hlMasteredInk)
                        let sizeSegment = release.formattedFileSize.map { " · \($0)" } ?? ""
                        Text("總耗時 \(AppUpdateDownloadProgress.formatClock(totalElapsed))\(sizeSegment) · EdDSA 簽章驗證通過")
                            .font(.system(size: 12.5))
                            .monospacedDigit()
                            .foregroundStyle(palette.inkMuted)
                    }

                    Spacer(minLength: 12)

                    Button {
                        updateController.relaunchAndInstall()
                    } label: {
                        Text("立即重啟更新")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(palette.bgSurface)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(palette.hlMasteredDot)
                            )
                    }
                    .buttonStyle(.plain)
                    .pointingHandHover()
                }

                progressTrack(fraction: 1.0, fill: palette.hlMasteredDot)

                Text(
                    updateController.autoRestartAfterDownload
                        ? "即將自動重新啟動並套用 \(release.displayVersion)，或點擊右側按鈕立即重啟。"
                        : "已完成簽章驗證，點擊右側按鈕即可立即重新啟動並套用 \(release.displayVersion)。"
                )
                .font(.system(size: 12.5))
                .foregroundStyle(palette.inkMuted)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)

        case .relaunching(let release):
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("正在重新啟動並套用 Glossa \(release.displayVersion)…")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(palette.hlMasteredInk)
                    Text("EdDSA 簽章驗證通過，即將自動套用新版本")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)
                }
                progressTrack(fraction: 1.0, fill: palette.hlMasteredDot)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)

        case .failed(let release, let message, let retryable):
            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    let heading = release.map { "下載 Glossa \($0.displayVersion) 失敗" } ?? "檢查更新失敗"
                    Text(heading)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(palette.hlUnknownDot)
                    Text(message)
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 12)

                HStack(spacing: 8) {
                    if release != nil {
                        secondaryButton(title: "取消") {
                            updateController.cancelDownload()
                        }
                    }
                    secondaryButton(title: retryable ? "重新下載" : "重新檢查") {
                        if retryable {
                            updateController.retryDownload()
                        } else {
                            updateController.checkForUpdatesManually()
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 15)
        }
    }

    private func progressTrack(fraction: Double, fill: Color) -> some View {
        let clamped = min(1.0, max(0.0, fraction))
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.bgSurfaceSoft)
                Capsule()
                    .fill(fill)
                    .frame(width: max(clamped > 0 ? 6 : 0, geo.size.width * clamped))
                    .animation(.easeOut(duration: 0.25), value: clamped)
            }
        }
        .frame(height: 6)
    }

    private func primaryButton(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(palette.accentInk)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(palette.accent)
                )
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    private func secondaryButton(
        title: String,
        horizontalPadding: CGFloat = 14,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(palette.bgSurfaceSoft)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    private func toggleRow(title: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 18) {
            Text(title)
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(palette.inkPrimary)
            Spacer(minLength: 12)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(palette.accent)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    // MARK: - Group 3: 開源授權 (#aboutLicensesExpanded)

    private var openSourceLicensesGroup: some View {
        aboutGroup(title: "開源授權") {
            VStack(spacing: 0) {
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        showLicenses.toggle()
                    }
                } label: {
                    HStack(alignment: .center, spacing: 18) {
                        Text("查看開源授權條款（\(totalLicenseCount) 項）")
                            .font(.system(size: 14.5, weight: showLicenses ? .bold : .regular))
                            .foregroundStyle(palette.inkPrimary)

                        Spacer(minLength: 12)

                        Text(showLicenses ? "收合" : "展開")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(palette.accent)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()

                if showLicenses {
                    ForEach(licenseSections) { section in
                        rowDivider
                        licenseSectionView(section)
                    }
                }
            }
        }
    }

    private func licenseSectionView(_ section: AboutLicenseSection) -> some View {
        let isCompactSection = section.items.count <= 1
        return VStack(alignment: .leading, spacing: isCompactSection ? 8 : 10) {
            Text(section.title)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(palette.inkSecondary)

            ForEach(section.items) { item in
                VStack(alignment: .leading, spacing: isCompactSection ? 3 : 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.name)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(palette.inkPrimary)

                        Spacer(minLength: 8)

                        HStack(spacing: 6) {
                            Text(item.license)
                                .font(.system(size: 12, weight: item.isHighlightedLink ? .bold : .regular))
                                .foregroundStyle(palette.accent)

                            if let urlString = item.url, let url = URL(string: urlString) {
                                Text("·")
                                    .font(.system(size: 12, weight: item.isHighlightedLink ? .bold : .regular))
                                    .foregroundStyle(palette.accent)
                                Link(item.linkLabel, destination: url)
                                    .font(.system(size: 12, weight: item.isHighlightedLink ? .bold : .regular))
                                    .foregroundStyle(palette.accent)
                                    .pointingHandHover()
                            }
                        }
                    }

                    if let note = item.note, !note.isEmpty {
                        Text(note)
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    // MARK: - Helpers

    private func aboutGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(palette.inkSecondary)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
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
