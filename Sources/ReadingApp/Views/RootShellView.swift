import AppKit
import SwiftUI
import ReadingCore

public struct RootShellView: View {
    @Bindable var appState: AppState

    public init(appState: AppState) {
        self.appState = appState
    }

    public static func shouldHideSidebarForFocus(
        destination: MainDestination,
        isMorphemeQuizActive: Bool
    ) -> Bool {
        destination == .quiz && isMorphemeQuizActive
    }

    private var palette: ThemePalette { appState.palette }

    public var body: some View {
        RootShellContentView(appState: appState)
            .interfaceZoomEnvironment(appState.interfaceZoom)
            .background(palette.bgCanvas)
            .background(WindowThemeAccessor(palette: palette))
            .toolbarBackground(palette.windowTitlebarColor, for: .windowToolbar)
            .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
            .toolbarColorScheme(palette.colorScheme, for: .windowToolbar)
            .preferredColorScheme(palette.colorScheme)
    }
}

private struct RootShellContentView: View {
    @Bindable var appState: AppState
    @Environment(\.interfaceScale) private var uiScale
    @State private var modalPresenter = GlossaWindowModalPresenter()

    private var palette: ThemePalette { appState.palette }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var isDistractionFreeMorphemeQuiz: Bool {
        RootShellView.shouldHideSidebarForFocus(
            destination: appState.destination,
            isMorphemeQuizActive: appState.isMorphemeQuizActive
        )
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            HStack(spacing: 0) {
                if !appState.sidebarCollapsed && !isDistractionFreeMorphemeQuiz {
                    sidebarView
                        .frame(width: s.pt(216))
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }

                mainWorkspace
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(palette.bgCanvas)
            .animation(.easeOut(duration: 0.2), value: appState.sidebarCollapsed)
            .animation(.easeOut(duration: 0.2), value: isDistractionFreeMorphemeQuiz)
            .glossaBackdropModal(
                isPresented: appState.keychainDeniedFallbackContext != nil,
                palette: palette,
                onDismiss: {
                    appState.dismissKeychainDeniedFallbackModal()
                }
            ) {
                KeychainDeniedFallbackModalView(appState: appState, palette: palette)
                    .environment(\.interfaceScale, uiScale)
            }
            .glossaConfirmModal(
                isPresented: appState.isCancelKokoroDownloadConfirmPresented,
                spec: AppState.cancelKokoroDownloadConfirmSpec,
                palette: palette,
                onCancel: {
                    appState.dismissCancelKokoroDownloadConfirmFromMainApp()
                },
                onConfirm: {
                    appState.confirmCancelKokoroDownloadFromMainApp()
                }
            )

            // Phase 7-6 (#214): Delta-only Kokoro voice picker popover anchored beside sidebar notice card
            if appState.isKokoroVoicePickerPresented && !appState.sidebarCollapsed && !isDistractionFreeMorphemeQuiz {
                ZStack(alignment: .bottomLeading) {
                    Color.clear
                        .contentShape(Rectangle())
                        .ignoresSafeArea()
                        .onTapGesture {
                            appState.dismissKokoroVoicePicker()
                        }

                    KokoroVoicePickerPopoverView(appState: appState, palette: palette)
                        .padding(.leading, s.pt(228))
                        .padding(.bottom, s.pt(54))
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomLeading)))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .zIndex(900)
            }

            GlossaWindowModalHostView(presenter: modalPresenter)

            if appState.keychainSyncGuideState.isVisible {
                KeychainSyncGuideOverlayView(
                    theme: appState.preferences.theme,
                    palette: palette
                )
                .zIndex(998)
                .transition(.opacity)
            }
        }
        .environment(\.glossaModalPresenter, modalPresenter)
        .onChange(of: appState.sidebarCollapsed) { _, collapsed in
            if collapsed {
                appState.dismissKokoroVoicePicker()
            }
        }
        .onChange(of: isDistractionFreeMorphemeQuiz) { _, hidden in
            if hidden {
                appState.dismissKokoroVoicePicker()
            }
        }
        .animation(.easeOut(duration: 0.16), value: appState.isKokoroVoicePickerPresented)
        .animation(.easeOut(duration: 0.18), value: appState.keychainSyncGuideState.isVisible)
    }

    // MARK: - Left Sidebar

    private var sidebarView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: s.pt(9)) {
                OnboardingFlatIconView(
                    theme: appState.preferences.theme,
                    size: s.pt(26),
                    showSquircleTile: true
                )

                Text("Glossa")
                    .font(s.font(15, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)

                Spacer()

                Button {
                    withAnimation(.easeOut(duration: 0.2)) {
                        appState.sidebarCollapsed = true
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(s.icon(13, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: s.pt(26), height: s.pt(26))
                        .background(Color.clear, in: RoundedRectangle(cornerRadius: s.pt(6)))
                }
                .buttonStyle(.plain)
                .help("收合側邊欄")
            }
            .padding(.horizontal, s.pt(10))
            .padding(.top, s.pt(14))
            .padding(.bottom, s.pt(18))

            VStack(spacing: s.pt(3)) {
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
                    return AnyView(UpdateFlatBookBannerGraphic(palette: palette).padding(.top, s.pt(15)))
                }
            )

            Divider()
                .overlay(palette.borderHairline)
                .padding(.bottom, s.pt(10))

            sidebarNavButton(
                title: "設定",
                systemImage: "gearshape",
                count: nil,
                isActive: appState.destination == .settings
            ) {
                appState.requestNavigateFromSidebar(to: .settings)
            }
        }
        .padding(.horizontal, s.pt(12))
        .padding(.bottom, s.pt(14))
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
            HStack(spacing: s.pt(10)) {
                Image(systemName: systemImage)
                    .font(s.icon(14, weight: isActive ? .semibold : .medium))
                    .frame(width: s.pt(18))
                Text(title)
                    .font(s.font(14, weight: isActive ? .semibold : .medium))
                    .lineLimit(1)
                Spacer()
                if let count {
                    if isDueBadge {
                        Text("\(count)")
                            .font(s.font(11.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, s.pt(7))
                            .padding(.vertical, s.pt(2))
                            .background(palette.hlUnknownDot, in: Capsule())
                    } else {
                        Text(count.formatted())
                            .font(s.font(12.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(isActive ? palette.accent : palette.inkMuted)
                    }
                }
            }
            .foregroundStyle(isActive ? palette.accent : palette.inkSecondary)
            .padding(.horizontal, s.pt(10))
            .padding(.vertical, s.pt(8))
            .background(
                isActive ? palette.bgActive : Color.clear,
                in: RoundedRectangle(cornerRadius: s.pt(8))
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
                    .padding(.leading, s.pt(14))
                    .padding(.bottom, s.pt(14))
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
                            style: StrokeStyle(lineWidth: s.pt(2), lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .padding(s.pt(2))
                }

                SidebarNoticeBadgeView(
                    kind: presentation.badgeKind,
                    isPulsing: presentation.isDownloadBadgePulsing,
                    palette: palette
                )
            }
            .frame(width: s.pt(32), height: s.pt(32))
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
                .font(s.icon(14, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .frame(width: s.pt(30), height: s.pt(30))
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(7)))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(7))
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .padding(.top, s.pt(14))
        .padding(.leading, s.pt(14))
        .help("展開側邊欄")
    }
}
