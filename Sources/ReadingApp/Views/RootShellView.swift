import SwiftUI
import ReadingCore

public struct RootShellView: View {
    @Bindable var appState: AppState

    public init(appState: AppState) {
        self.appState = appState
    }

    private var palette: ThemePalette { appState.palette }

    public static func shouldHideSidebarForFocus(
        destination: MainDestination,
        isMorphemeQuizActive: Bool
    ) -> Bool {
        destination == .quiz && isMorphemeQuizActive
    }

    private var isDistractionFreeMorphemeQuiz: Bool {
        Self.shouldHideSidebarForFocus(
            destination: appState.destination,
            isMorphemeQuizActive: appState.isMorphemeQuizActive
        )
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            HStack(spacing: 0) {
                if !appState.sidebarCollapsed && !isDistractionFreeMorphemeQuiz {
                    sidebarView
                        .frame(width: 216)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }

                mainWorkspace
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(palette.bgCanvas)
            .animation(.easeOut(duration: 0.2), value: appState.sidebarCollapsed)
            .animation(.easeOut(duration: 0.2), value: isDistractionFreeMorphemeQuiz)

            if let toast = appState.toastMessage {
                Text(toast)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(palette.inkPrimary.opacity(0.92), in: Capsule())
                    .shadow(color: Color.black.opacity(0.18), radius: 12, x: 0, y: 4)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: appState.toastMessage)
        .background(WindowThemeAccessor(palette: palette))
        .toolbarBackground(palette.windowTitlebarColor, for: .windowToolbar)
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        .toolbarColorScheme(palette.colorScheme, for: .windowToolbar)
        .preferredColorScheme(palette.colorScheme)
    }

    // MARK: - Left Sidebar

    private var sidebarView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                OnboardingFlatIconView(
                    theme: appState.preferences.theme,
                    size: 26,
                    showSquircleTile: true
                )

                Text("Glossa")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)

                Spacer()

                Button {
                    withAnimation(.easeOut(duration: 0.2)) {
                        appState.sidebarCollapsed = true
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: 26, height: 26)
                        .background(Color.clear, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help("收合側邊欄")
            }
            .padding(.horizontal, 10)
            .padding(.top, 14)
            .padding(.bottom, 18)

            VStack(spacing: 3) {
                sidebarNavButton(
                    title: "文章庫",
                    systemImage: "doc.text",
                    count: appState.articles.count,
                    isActive: isArticlesActive
                ) {
                    appState.clearCrossPageReturnStack()
                    appState.stopSpeaking()
                    appState.destination = .articles
                }

                sidebarNavButton(
                    title: "單字庫",
                    systemImage: "book.closed",
                    count: appState.vocabCounts.all,
                    isActive: appState.destination == .vocab
                ) {
                    appState.clearCrossPageReturnStack()
                    appState.openVocabLibrary()
                }

                sidebarNavButton(
                    title: "詞素庫",
                    systemImage: "character.book.closed",
                    count: appState.morphemeLibraryTotalCount > 0 ? appState.morphemeLibraryTotalCount : nil,
                    isActive: appState.destination == .rootLibrary
                ) {
                    appState.clearCrossPageReturnStack()
                    appState.openMorphemeLibrary()
                }

                sidebarNavButton(
                    title: "測驗",
                    systemImage: "rectangle.on.rectangle.angled",
                    count: appState.dueActiveQuizCount > 0 ? appState.dueActiveQuizCount : nil,
                    isDueBadge: true,
                    isActive: appState.destination == .quiz
                ) {
                    appState.clearCrossPageReturnStack()
                    appState.stopSpeaking()
                    if appState.quizStage == .done {
                        appState.returnToQuizHome()
                    } else if appState.destination == .quiz {
                        appState.refreshQuizSummary()
                    }
                    appState.destination = .quiz
                }
            }

            Spacer()

            SidebarNoticeStackContainerView(queue: appState.sidebarNotices, palette: palette)

            Divider()
                .overlay(palette.borderHairline)
                .padding(.bottom, 10)

            sidebarNavButton(
                title: "設定",
                systemImage: "gearshape",
                count: nil,
                isActive: appState.destination == .settings
            ) {
                appState.clearCrossPageReturnStack()
                appState.stopSpeaking()
                appState.destination = .settings
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 14)
        .frame(maxHeight: .infinity)
        .background(palette.bgSidebar)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: 1)
        }
    }

    private var isArticlesActive: Bool {
        switch appState.destination {
        case .articles, .reader: return true
        case .vocab, .rootLibrary, .quiz, .settings: return false
        }
    }

    private func sidebarNavButton(
        title: String,
        systemImage: String,
        count: Int?,
        isDueBadge: Bool = false,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: isActive ? .semibold : .medium))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 14, weight: isActive ? .semibold : .medium))
                Spacer()
                if let count {
                    if isDueBadge {
                        Text("\(count)")
                            .font(.system(size: 11.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(palette.hlUnknownDot, in: Capsule())
                    } else {
                        Text(count.formatted())
                            .font(.system(size: 12.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(isActive ? palette.accent : palette.inkMuted)
                    }
                }
            }
            .foregroundStyle(isActive ? palette.accent : palette.inkSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                isActive ? palette.bgActive : Color.clear,
                in: RoundedRectangle(cornerRadius: 8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Main Workspace

    private var showFloatingSidebarRestore: Bool {
        guard appState.sidebarCollapsed, !isDistractionFreeMorphemeQuiz else { return false }
        switch appState.destination {
        case .vocab, .rootLibrary, .quiz, .settings: return true
        case .articles, .reader: return false
        }
    }

    private var mainWorkspace: some View {
        ZStack(alignment: .topLeading) {
            switch appState.destination {
            case .articles:
                ArticleLibraryView(appState: appState)
            case .reader(let articleId):
                FocusedReaderView(appState: appState, articleId: articleId)
                    .id(articleId)
            case .vocab:
                VocabLibraryView(appState: appState)
            case .rootLibrary:
                RootLibraryView(appState: appState)
            case .quiz:
                QuizView(appState: appState)
            case .settings:
                SettingsView(appState: appState)
            }
            if showFloatingSidebarRestore {
                floatingSidebarRestoreButton
            }
        }
        .overlay(alignment: .bottomLeading) {
            if appState.sidebarCollapsed && !isDistractionFreeMorphemeQuiz && appState.shouldShowCollapsedSidebarUpdateIndicator {
                collapsedSidebarUpdateIndicator
                    .padding(.leading, 14)
                    .padding(.bottom, 14)
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: appState.shouldShowCollapsedSidebarUpdateIndicator)
    }

    private var collapsedSidebarUpdateIndicator: some View {
        let badgeKind: SidebarNoticeBadgeKind
        let tooltip: String
        let downloadFraction: Double?

        switch appState.updateController.state {
        case .updateAvailable(let release):
            badgeKind = .download
            tooltip = "發現新版本 \(release.displayVersion)，點擊前往「關於」檢視或更新"
            downloadFraction = nil
        case .downloading(let release, let progress, _):
            badgeKind = .download
            tooltip = "正在下載 \(release.displayVersion)（\(progress.percentage)%）"
            downloadFraction = progress.fractionCompleted
        case .paused(let release, let progress):
            badgeKind = .download
            tooltip = "已暫停下載 \(release.displayVersion)（\(progress.percentage)%）"
            downloadFraction = progress.fractionCompleted
        case .readyToRelaunch(let release, _, _), .relaunching(let release):
            badgeKind = .success
            tooltip = "\(release.displayVersion) 已下載完成，點擊前往「關於」立即重啟"
            downloadFraction = 1.0
        case .failed(_, let message, _):
            badgeKind = .error
            tooltip = "軟體更新失敗：\(message)"
            downloadFraction = nil
        case .upToDate, .checking:
            badgeKind = .info
            tooltip = "軟體更新"
            downloadFraction = nil
        }

        let isPulsing: Bool = {
            if case .downloading = appState.updateController.state { return true }
            return false
        }()

        return Button {
            appState.openAboutUpdateSettings()
        } label: {
            ZStack {
                Circle()
                    .fill(palette.bgSurface)
                Circle()
                    .stroke(palette.borderHairline, lineWidth: 1)

                if let fraction = downloadFraction {
                    Circle()
                        .trim(from: 0, to: min(1.0, max(0.0, fraction)))
                        .stroke(
                            badgeKind == .success ? palette.hlMasteredDot : palette.accent,
                            style: StrokeStyle(lineWidth: 2, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .padding(2)
                }

                SidebarNoticeBadgeView(
                    kind: badgeKind,
                    isPulsing: isPulsing,
                    palette: palette
                )
            }
            .frame(width: 32, height: 32)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
        .help(tooltip)
        .accessibilityLabel(tooltip)
    }

    private var floatingSidebarRestoreButton: some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) {
                appState.sidebarCollapsed = false
            }
        } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .frame(width: 30, height: 30)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .padding(.top, 14)
        .padding(.leading, 14)
        .help("展開側邊欄")
    }
}
