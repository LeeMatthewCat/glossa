import AppKit
import SwiftUI
import ReadingCore

public struct RootShellView: View {
    @Bindable var appState: AppState
    @State private var zoomKeyMonitor: Any? = nil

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

    public static func logicalViewportSize(
        containerSize: CGSize,
        zoom: InterfaceZoom
    ) -> CGSize {
        let scale = CGFloat(zoom.scaleFactor)
        let safeWidth = max(1, containerSize.width)
        let safeHeight = max(1, containerSize.height)
        return CGSize(width: safeWidth / scale, height: safeHeight / scale)
    }

    public var body: some View {
        let zoom = appState.preferences.interfaceZoom
        let scale = CGFloat(zoom.scaleFactor)

        GeometryReader { proxy in
            let safeWidth = max(1, proxy.size.width)
            let safeHeight = max(1, proxy.size.height)
            let logical = Self.logicalViewportSize(containerSize: proxy.size, zoom: zoom)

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
            }
            .frame(width: logical.width, height: logical.height, alignment: .topLeading)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: safeWidth, height: safeHeight, alignment: .topLeading)
            .clipped()
        }
        .background(palette.bgCanvas)
        .background(WindowThemeAccessor(palette: palette))
        .toolbarBackground(palette.windowTitlebarColor, for: .windowToolbar)
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        .toolbarColorScheme(palette.colorScheme, for: .windowToolbar)
        .preferredColorScheme(palette.colorScheme)
        .onAppear {
            installZoomKeyMonitorIfNeeded()
        }
        .onDisappear {
            removeZoomKeyMonitor()
        }
    }

    private func installZoomKeyMonitorIfNeeded() {
        guard zoomKeyMonitor == nil else { return }
        zoomKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard AppMenuCommandRouter.isUnshiftedZoomInKeyEquivalent(
                charactersIgnoringModifiers: event.charactersIgnoringModifiers,
                modifiers: event.modifierFlags
            ) else {
                return event
            }
            if appState.canZoomInInterface {
                appState.zoomInInterface()
            }
            return nil
        }
    }

    private func removeZoomKeyMonitor() {
        if let monitor = zoomKeyMonitor {
            NSEvent.removeMonitor(monitor)
            zoomKeyMonitor = nil
        }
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
                    appState.requestNavigateFromSidebar(to: .articles)
                }

                sidebarNavButton(
                    title: "單字庫",
                    systemImage: "book.closed",
                    count: appState.vocabCounts.all,
                    isActive: appState.destination == .vocab
                ) {
                    appState.requestNavigateFromSidebar(to: .vocab)
                }

                sidebarNavButton(
                    title: "詞素庫",
                    systemImage: "character.book.closed",
                    count: appState.morphemeLibraryTotalCount > 0 ? appState.morphemeLibraryTotalCount : nil,
                    isActive: appState.destination == .rootLibrary
                ) {
                    appState.requestNavigateFromSidebar(to: .rootLibrary)
                }

                sidebarNavButton(
                    title: "測驗",
                    systemImage: "rectangle.on.rectangle.angled",
                    count: appState.dueActiveQuizCount > 0 ? appState.dueActiveQuizCount : nil,
                    isDueBadge: true,
                    isActive: appState.destination == .quiz
                ) {
                    appState.requestNavigateFromSidebar(to: .quiz)
                }
            }

            Spacer()

            SidebarNoticeStackContainerView(
                queue: appState.sidebarNotices,
                palette: palette,
                promoVisualBuilder: { visualId, palette in
                    guard visualId == UpdateFlatBookBannerGraphic.promoVisualId else { return nil }
                    return AnyView(UpdateFlatBookBannerGraphic(palette: palette).padding(.top, 15))
                }
            )

            Divider()
                .overlay(palette.borderHairline)
                .padding(.bottom, 10)

            sidebarNavButton(
                title: "設定",
                systemImage: "gearshape",
                count: nil,
                isActive: appState.destination == .settings
            ) {
                appState.requestNavigateFromSidebar(to: .settings)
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
                            .foregroundStyle(palette.accentInk)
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
        let presentation = appState.updateController.state.presentation

        return Button {
            appState.openAboutUpdateSettings()
        } label: {
            ZStack {
                Circle()
                    .fill(palette.bgSurface)
                Circle()
                    .stroke(palette.borderHairline, lineWidth: 1)

                if let fraction = presentation.collapsedProgressFraction {
                    Circle()
                        .trim(from: 0, to: min(1.0, max(0.0, fraction)))
                        .stroke(
                            presentation.badgeKind == .success ? palette.hlMasteredDot : palette.accent,
                            style: StrokeStyle(lineWidth: 2, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .padding(2)
                }

                SidebarNoticeBadgeView(
                    kind: presentation.badgeKind,
                    isPulsing: presentation.isDownloadBadgePulsing,
                    palette: palette
                )
            }
            .frame(width: 32, height: 32)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
        .help(presentation.collapsedTooltip)
        .accessibilityLabel(presentation.collapsedTooltip)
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
