import AppKit
import SwiftUI
import ReadingCore

private enum OnboardingKeyCode {
    static let returnKey: UInt16 = 36
    static let space: UInt16 = 49
    static let downArrow: UInt16 = 125
}

private struct OnboardingChoreographyTaskKey: Equatable {
    let isAttachedToWindow: Bool
    let phase: OnboardingPhase
    let generation: Int
}

private struct OnboardingIntroTaskKey: Equatable {
    let isAttachedToWindow: Bool
    let replayGeneration: Int
}

/// Phase 4-1 ＋ Phase 4-2 獨立導覽展示 App 根視圖：
/// 整合 6 拍電影運鏡開場、左側動畫滑出設定欄、4-1 收尾結語句、4-2 第 1~4 句互動與電影運鏡（翻譯、查詞三段熟悉度、單字庫詞族、多包一字片語、離線翻車與 AI 接入彈窗），以及無縫原位鼠標交棒。
public struct OnboardingPreviewRootView: View {
    @Bindable var controller: OnboardingController
    @State private var introHasAppeared: Bool = false
    @State private var morphExpanded: Bool = false
    @State private var isAwaitingSidebarCursorHandoff: Bool = false
    @State private var isHoveringTopControls: Bool = false
    @State private var isAttachedToWindow: Bool = false
    @State private var cursorTracker = SimulatedCursorPositionTracker()

    public init(controller: OnboardingController) {
        self.controller = controller
    }

    private var palette: ThemePalette { controller.palette }

    private var shouldHideRealCursor: Bool {
        (controller.isCursorHidden || isAwaitingSidebarCursorHandoff) && !isHoveringTopControls
    }

    private var aiStatusSummaryLabel: String {
        switch controller.aiChoiceResult {
        case let .connected(outcome):
            return "AI 已接入（\(shortAIProviderName(outcome.provider))）"
        case .declinedOffline:
            return "離線翻譯"
        case .none:
            return "離線翻譯"
        }
    }

    public var body: some View {
        ZStack {
            palette.bgCanvas
                .ignoresSafeArea()

            // 主閱讀舞台／單字庫詞族展示 ＋ 左側滑出設定欄或主導覽列
            if controller.phase != .iconReveal {
                workspaceStage
                    .opacity(controller.phase == .morphToReader ? (morphExpanded ? 1.0 : 0.0) : 1.0)
                    .scaleEffect(controller.phase == .morphToReader ? (morphExpanded ? 1.0 : 0.92) : 1.0)
                    .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.78), value: morphExpanded)
                    .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.40), value: controller.phase)
            }

            // 拍 1~4：平面分層向量圖標登場、字標滑出／收回、放大優雅過渡進真實閱讀頁
            if controller.phase == .iconReveal || controller.phase == .morphToReader {
                introIconAndMorphStage
            }

            // Phase 4-2 第 4 句：AI 模型接入與四條安心條款詢問彈窗
            if controller.isAIPitchSheetPresented {
                aiPitchModalOverlay
                    .zIndex(20)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            // 完成整個 Phase 4-2（或略過）後，於畫面底部呈現設定摘要、AI 狀態與重播控制列
            if controller.phase == .completed {
                VStack {
                    Spacer()
                    completedBottomBar
                        .padding(.bottom, 22)
                }
                .zIndex(25)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // 右上角控制列：預覽專用低調「從 4-2 開始」跳轉入口 ＋ 「略過」按鈕
            topRightControlsOverlay
                .zIndex(30)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if controller.phase.isAutomatedCinema {
                controller.handleIntroTapOrConfirmKey()
            }
        }
        .animation(.easeOut(duration: 0.26), value: controller.selectedTheme)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36), value: controller.phase)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32), value: controller.isAIPitchSheetPresented)
        .background(WindowThemeAccessor(palette: palette))
        .background(WindowCloseObserver(
            onWindowAttachmentChanged: { attached in
                isAttachedToWindow = attached
            },
            onWillClose: {
                isAttachedToWindow = false
                controller.handleWindowCloseOrDisappear()
            }
        ))
        .background(IntroCursorHider(shouldHide: shouldHideRealCursor))
        .background(OnboardingKeyboardMonitor(onKeyDown: handleKeyDownEvent))
        .toolbarBackground(palette.windowTitlebarColor, for: .windowToolbar)
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        .toolbarColorScheme(palette.colorScheme, for: .windowToolbar)
        .preferredColorScheme(palette.colorScheme)
        .task(id: OnboardingIntroTaskKey(isAttachedToWindow: isAttachedToWindow, replayGeneration: controller.replayGeneration)) {
            guard isAttachedToWindow else { return }
            await runIntroChoreographyIfNeeded()
        }
        .task(id: OnboardingChoreographyTaskKey(
            isAttachedToWindow: isAttachedToWindow,
            phase: controller.phase,
            generation: controller.phase42Generation
        )) {
            guard isAttachedToWindow else { return }
            await runCurrentPhaseChoreography(
                phase: controller.phase,
                generation: controller.phase42Generation
            )
        }
        .onDisappear {
            isAttachedToWindow = false
            isAwaitingSidebarCursorHandoff = false
            isHoveringTopControls = false
            controller.handleWindowCloseOrDisappear()
        }
    }

    // MARK: - Top-Right Preview Controls ("從 4-2 開始" + "略過")

    private var topRightControlsOverlay: some View {
        VStack {
            HStack {
                Spacer()
                HStack(spacing: 8) {
                    if !(controller.phase == .interactiveTranslatePrompt && !controller.isUnit7TranslationVisible) {
                        Button {
                            triggerJumpToPhase42Start()
                        } label: {
                            Text("從 4-2 開始")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(palette.inkMuted)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(palette.bgCanvas.opacity(0.78), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(palette.borderHairline.opacity(0.85), lineWidth: 1)
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .pointingHandHover()
                        .opacity(controller.phase.isIntroSequence ? 0.52 : 0.88)
                        .help("直接跳至 Phase 4-2 第 1 句預覽")
                    }

                    Button {
                        isAwaitingSidebarCursorHandoff = false
                        withAnimation(.easeOut(duration: 0.25)) {
                            controller.skip()
                        }
                    } label: {
                        Text("略過")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.inkMuted)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(palette.bgCanvas.opacity(0.78), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .pointingHandHover()
                    .opacity(controller.isSkipAvailable ? 1.0 : 0.0)
                    .allowsHitTesting(controller.isSkipAvailable)
                    .animation(.easeOut(duration: 0.32), value: controller.isSkipAvailable)
                }
                .onHover { hovering in
                    isHoveringTopControls = hovering
                }
            }
            .padding(.top, 12)
            .padding(.trailing, 18)
            Spacer()
        }
    }

    // MARK: - AI Pitch Modal Overlay (Unit 10)

    private var aiPitchModalOverlay: some View {
        ZStack {
            Color.black.opacity(palette.colorScheme == .dark ? 0.54 : 0.32)
                .ignoresSafeArea()

            GeometryReader { geo in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack {
                        Spacer(minLength: 24)
                        OnboardingAIPitchSheetView(
                            selectedProvider: controller.selectedAIProvider,
                            apiKeyDraft: Binding(
                                get: { controller.aiKeyDraft },
                                set: { controller.updateAIKeyDraft($0) }
                            ),
                            customBaseURLDraft: Binding(
                                get: { controller.aiCustomBaseURLDraft },
                                set: { controller.updateAICustomBaseURLDraft($0) }
                            ),
                            isVerifying: controller.isVerifyingAI,
                            errorMessage: controller.aiVerificationError,
                            clauses: OnboardingPhase42Fixtures.aiReassuranceClauses,
                            palette: palette,
                            onSelectProvider: { provider in
                                controller.selectAIProvider(provider)
                            },
                            onVerifyAndConnect: {
                                Task {
                                    await controller.confirmAIConnection()
                                }
                            },
                            onDeclineOffline: {
                                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34)) {
                                    controller.declineAIConnection()
                                }
                            }
                        )
                        .padding(.horizontal, 28)
                        Spacer(minLength: 24)
                    }
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
            }
        }
    }

    // MARK: - Beats 1~4: Flat Layered Vector Icon Reveal & Morph

    private var isWordmarkOpen: Bool {
        controller.phase == .iconReveal && controller.introBeat == .wordmarkRevealed
    }

    private var isWordmarkRetracted: Bool {
        controller.phase == .iconReveal && controller.introBeat == .wordmarkRetracted
    }

    private var isMorphing: Bool {
        controller.phase == .morphToReader
    }

    private var introIconAndMorphStage: some View {
        ZStack {
            if isMorphing {
                OnboardingFlatIconView(
                    theme: controller.selectedTheme,
                    size: 168,
                    showSquircleTile: false
                )
                .scaleEffect(morphExpanded ? 5.2 : 1.04)
                .opacity(morphExpanded ? 0.0 : 0.24)
                .blur(radius: morphExpanded ? 3.0 : 0.0)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.85), value: morphExpanded)
                .allowsHitTesting(false)
            }

            HStack(spacing: 0) {
                OnboardingFlatIconView(
                    theme: controller.selectedTheme,
                    size: 124,
                    showSquircleTile: true
                )
                .shadow(color: palette.cardShadow.opacity(1.6), radius: 22, x: 0, y: 12)
                .scaleEffect(
                    isMorphing ? (morphExpanded ? 3.2 : 1.04)
                    : (isWordmarkRetracted ? 1.04 : (introHasAppeared ? 1.0 : 0.90))
                )
                .opacity(isMorphing ? (morphExpanded ? 0.0 : 0.92) : (introHasAppeared ? 1.0 : 0.0))
                .zIndex(2)

                ZStack(alignment: .leading) {
                    Text("Glossa")
                        .font(.custom("Georgia-Bold", size: 46))
                        .tracking(-0.9)
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize()
                        .offset(x: isWordmarkOpen ? 30 : -170)
                        .opacity(isWordmarkOpen ? 1.0 : 0.0)
                }
                .frame(width: isWordmarkOpen ? 186 : 0, height: 76, alignment: .leading)
                .clipped()
                .padding(.leading, isWordmarkOpen ? -14 : 0)
                .zIndex(1)
            }
            .animation(
                isWordmarkRetracted
                    ? .timingCurve(0.4, 0, 0.2, 1, duration: 0.34)
                    : .timingCurve(0.22, 1, 0.36, 1, duration: 0.80),
                value: isWordmarkOpen
            )
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.55), value: introHasAppeared)
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.78), value: morphExpanded)
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Workspace Stage (Settings Sidebar / Main Nav Sidebar + Reader / Vocab Library)

    private var workspaceStage: some View {
        let vocabBeat = controller.vocabDemoBeat
        let isVocabCursorMounted = controller.phase == .vocabLookupAndLibraryDemo
            && vocabBeat >= .mainSidebarSlidingOut
            && vocabBeat <= .showingVocabLibrary
        let isArticlesCursorMounted = controller.phase == .vocabLookupAndLibraryDemo
            && vocabBeat >= .highlightingWordFamily
            && vocabBeat <= .returnedToReader

        return HStack(spacing: 0) {
            if controller.isLeftSidebarVisible {
                OnboardingSidebarView(controller: controller)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            } else if controller.isMainNavSidebarVisible {
                OnboardingMainNavSidebarView(
                    isVocabActive: controller.workspaceMode == .vocabLibrary,
                    vocabCount: controller.savedOnboardingVocabLemma == nil ? 0 : 1,
                    articlesCount: 1,
                    isVocabHighlighted: vocabBeat == .cursorApproachingVocabNav || vocabBeat == .cursorClickingVocabNav,
                    isArticlesHighlighted: vocabBeat == .cursorApproachingArticlesNav || vocabBeat == .cursorClickingArticlesNav,
                    palette: palette,
                    vocabNavOverlay: {
                        OnboardingSimulatedCursorOverlay(
                            isMounted: isVocabCursorMounted,
                            hasArrived: vocabBeat >= .cursorApproachingVocabNav,
                            isClicking: vocabBeat == .cursorClickingVocabNav,
                            hasClicked: vocabBeat >= .showingVocabLibrary,
                            opacity: (vocabBeat == .cursorApproachingVocabNav || vocabBeat == .cursorClickingVocabNav) ? 1.0 : 0.0,
                            approachOffset: CGSize(width: 68, height: 26),
                            palette: palette,
                            cursorTracker: cursorTracker,
                            anchorTarget: .mainNavVocabRow
                        )
                    },
                    articlesNavOverlay: {
                        OnboardingSimulatedCursorOverlay(
                            isMounted: isArticlesCursorMounted,
                            hasArrived: vocabBeat >= .cursorApproachingArticlesNav,
                            isClicking: vocabBeat == .cursorClickingArticlesNav,
                            hasClicked: vocabBeat >= .returnedToReader,
                            opacity: (vocabBeat == .cursorApproachingArticlesNav || vocabBeat == .cursorClickingArticlesNav) ? 1.0 : 0.0,
                            approachOffset: CGSize(width: 68, height: 26),
                            palette: palette,
                            cursorTracker: cursorTracker,
                            anchorTarget: .mainNavArticlesRow
                        )
                    }
                )
                .transition(.move(edge: .leading).combined(with: .opacity))
            }

            ZStack {
                switch controller.workspaceMode {
                case .reader:
                    OnboardingReaderStageView(
                        controller: controller,
                        cursorTracker: cursorTracker,
                        keepTitleCursorForSidebarHandoff: isAwaitingSidebarCursorHandoff,
                        isWindowAttached: isAttachedToWindow
                    )
                    .transition(.opacity)

                case .vocabLibrary:
                    OnboardingVocabLibraryShowcaseView(
                        spec: OnboardingPhase42Fixtures.criticalLookupSpec,
                        highlightWordFamily: vocabBeat >= .highlightingWordFamily,
                        calloutText: OnboardingPhase42Fixtures.vocabWordFamilyCallout,
                        palette: palette
                    )
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.30), value: controller.workspaceMode)
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42), value: controller.isLeftSidebarVisible)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42), value: controller.isMainNavSidebarVisible)
    }

    // MARK: - Completed Bottom Summary Pill

    private var completedBottomBar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                Circle()
                    .fill(palette.accent)
                    .frame(width: 7, height: 7)

                Text(controller.didSkip ? "已略過後續導覽" : "導覽已完成")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)

                Text("·")
                    .foregroundStyle(palette.inkMuted)

                Text("\(controller.selectedTheme.labelZh) / \(controller.selectedFontSize.labelZh) \(Int(controller.selectedFontSize.bodyFontSize))pt / \(controller.selectedSpeechRate.displayTitle) \(controller.selectedSpeechRate.onboardingMultiplierLabel) / \(aiStatusSummaryLabel)")
                    .font(.system(size: 12.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(1)
            }

            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: 1, height: 18)

            Button {
                withAnimation(.easeOut(duration: 0.28)) {
                    controller.returnToSettings()
                }
            } label: {
                Text("微調設定")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandHover()

            Button {
                introHasAppeared = false
                morphExpanded = false
                isAwaitingSidebarCursorHandoff = false
                controller.replayFromBeginning()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("重播導覽")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(palette.accentInk)
                .padding(.horizontal, 12)
                .padding(.vertical, 5.5)
                .background(palette.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandHover()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(palette.bgSurface, in: Capsule())
        .overlay(
            Capsule()
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(color: palette.cardShadow.opacity(1.8), radius: 18, x: 0, y: 8)
    }

    private func triggerJumpToPhase42Start() {
        introHasAppeared = true
        morphExpanded = true
        isAwaitingSidebarCursorHandoff = false
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
            controller.jumpToPhase42Start()
        }
    }

    private func shortAIProviderName(_ provider: AIProviderKind) -> String {
        switch provider {
        case .google: return "Google AI"
        case .openai: return "OpenAI"
        case .anthropic: return "Claude"
        case .openrouter: return "OpenRouter"
        case .openaiCompatible: return "本機模型"
        }
    }

    // MARK: - Keyboard Event Handling (Safe with TextField / SecureField Focus)

    @MainActor
    private func handleKeyDownEvent(_ event: NSEvent) -> NSEvent? {
        if let firstResponder = NSApp.keyWindow?.firstResponder, firstResponder is NSTextView {
            return event
        }
        if controller.isAIPitchSheetPresented {
            return event
        }

        let disallowedModifiers = event.modifierFlags.intersection([.command, .control, .option])
        if !disallowedModifiers.isEmpty {
            return event
        }

        // 自動運鏡期間封鎖 Space 與 Return 快轉
        if controller.phase.isAutomatedCinema && (event.keyCode == OnboardingKeyCode.space || event.keyCode == OnboardingKeyCode.returnKey) {
            controller.handleIntroTapOrConfirmKey()
            return nil
        }

        // Phase 4-2 第 1 句（Unit 7）：親手按 T 翻譯、R 朗讀、↓ 推進下一句
        if controller.phase == .interactiveTranslatePrompt {
            if event.keyCode == OnboardingKeyCode.downArrow {
                if controller.isUnit7TranslationVisible {
                    withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36)) {
                        controller.advanceFromInteractiveUnit7ToUnit8()
                    }
                }
                return nil
            }

            if let key = event.charactersIgnoringModifiers?.lowercased() {
                if key == "t" {
                    withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.26)) {
                        controller.triggerInteractiveUnit7Translation()
                    }
                    return nil
                }
                if key == "r" {
                    controller.toggleInteractiveUnit7Speech()
                    return nil
                }
            }
        }

        return event
    }

    // MARK: - Intro, Closing & Phase 4-2 Choreographies

    @MainActor
    private func sleepWhile(phase expected: OnboardingPhase, milliseconds: Int) async -> Bool {
        try? await Task.sleep(for: .milliseconds(milliseconds))
        return !Task.isCancelled && controller.phase == expected
    }

    @MainActor
    private func sleepWhile(phase expected: OnboardingPhase, generation: Int, milliseconds: Int) async -> Bool {
        try? await Task.sleep(for: .milliseconds(milliseconds))
        return !Task.isCancelled && controller.phase == expected && controller.phase42Generation == generation
    }

    @MainActor
    private func runCurrentPhaseChoreography(phase: OnboardingPhase, generation: Int) async {
        switch phase {
        case .closingNoteDemo:
            await runClosingChoreography(generation: generation)
        case .phase41CompletedHold:
            await runPhase41HoldToPhase42(generation: generation)
        case .vocabLookupAndLibraryDemo:
            await runUnit8VocabAndLibraryChoreography(generation: generation)
        case .manualPhraseExpandDemo:
            await runUnit9PhraseExpandChoreography(generation: generation)
        case .aiTranslationPitchDemo:
            await runUnit10AIPitchChoreography(generation: generation)
        case .aiOutcomeShowcase:
            await runUnit10OutcomeShowcase(generation: generation)
        default:
            break
        }
    }

    @MainActor
    private func runIntroChoreographyIfNeeded() async {
        guard controller.phase == .iconReveal else { return }

        introHasAppeared = false
        morphExpanded = false

        // 拍 1：平面分層向量圖標於視窗正中央柔和登場
        guard await sleepWhile(phase: .iconReveal, milliseconds: 120) else { return }
        introHasAppeared = true

        // 拍 2：圖標微向左移，Glossa 字標從圖標右側底下緩緩滑出
        guard await sleepWhile(phase: .iconReveal, milliseconds: 720) else { return }
        controller.applyIntroBeat(.wordmarkRevealed)

        // 拍 3：短暫停留後，Glossa 字標快速向左收回消失於圖標底下，圖標回正
        guard await sleepWhile(phase: .iconReveal, milliseconds: 1450) else { return }
        controller.applyIntroBeat(.wordmarkRetracted)

        // 拍 4：圖標優雅放大並過渡進真實閱讀頁面
        guard await sleepWhile(phase: .iconReveal, milliseconds: 480) else { return }
        controller.advanceIntroPhase() // -> .morphToReader
        guard await sleepWhile(phase: .morphToReader, milliseconds: 40) else { return }
        morphExpanded = true

        // 拍 5a：鏡頭平滑推近英文歡迎標題
        guard await sleepWhile(phase: .morphToReader, milliseconds: 860) else { return }
        controller.advanceIntroPhase() // -> .focusTranslateDemo (.zoomToTitle)

        // 拍 5b：模擬鼠標從右下平滑滑向標題右側「翻譯」鈕並停穩
        guard await sleepWhile(phase: .focusTranslateDemo, milliseconds: 620) else { return }
        controller.applyIntroBeat(.cursorApproaching)

        // 拍 5c：模擬鼠標抵達後特寫點擊「翻譯」鈕
        guard await sleepWhile(phase: .focusTranslateDemo, milliseconds: 580) else { return }
        controller.applyIntroBeat(.cursorClickingTranslate)

        // 拍 5d：略微拉開鏡頭，標題下方平滑展開中文歡迎詞（假鼠標持續停留在按鈕上）
        guard await sleepWhile(phase: .focusTranslateDemo, milliseconds: 360) else { return }
        controller.applyIntroBeat(.titleTranslationExpanded)

        // 拍 6a：鏡頭俐落拉回整頁視角
        guard await sleepWhile(phase: .focusTranslateDemo, milliseconds: 1200) else { return }
        controller.applyIntroBeat(.pullBackToFullPage)

        // 拍 6b：左側 280pt 設定欄滑出期間，假鼠標持續貼在「翻譯」鈕上跟著右移；等側邊欄到位後再無縫交棒給真實鼠標
        guard await sleepWhile(phase: .focusTranslateDemo, milliseconds: 520) else { return }
        isAwaitingSidebarCursorHandoff = true
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42)) {
            controller.advanceIntroPhase() // -> .themeSelection
        }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled, controller.phase == .themeSelection else {
            isAwaitingSidebarCursorHandoff = false
            return
        }
        cursorTracker.warpRealCursorToSimulatedTip(for: .titleTranslateButton)
        isAwaitingSidebarCursorHandoff = false
    }

    @MainActor
    private func runClosingChoreography(generation: Int) async {
        // 1. 等左側設定欄收合並藏起真實鼠標
        guard await sleepWhile(phase: .closingNoteDemo, generation: generation, milliseconds: 360) else { return }

        // 2. 白底聚焦卡片依序輕快滑過作者的 4 句小文章
        let glideBeats: [OnboardingClosingBeat] = [
            .glidingUnit2,
            .glidingUnit3,
            .glidingUnit4,
            .glidingUnit5
        ]
        for beat in glideBeats {
            controller.applyClosingBeat(beat)
            guard await sleepWhile(phase: .closingNoteDemo, generation: generation, milliseconds: 380) else { return }
        }

        // 3. 停在結語句（Second thoughts? You can always change these in Settings later!）
        controller.applyClosingBeat(.focusedClosingUnit)
        guard await sleepWhile(phase: .closingNoteDemo, generation: generation, milliseconds: 560) else { return }

        // 4. 模擬鼠標滑向結語句右側「翻譯」按鈕
        controller.applyClosingBeat(.cursorApproaching)
        guard await sleepWhile(phase: .closingNoteDemo, generation: generation, milliseconds: 560) else { return }

        // 5. 模擬鼠標按下「翻譯」鈕
        controller.applyClosingBeat(.cursorClickingTranslate)
        guard await sleepWhile(phase: .closingNoteDemo, generation: generation, milliseconds: 340) else { return }

        // 6. 展開中文「後悔了嗎？之後還可以到設定裡改喔！」（假鼠標持續停留在按鈕上）
        controller.applyClosingBeat(.translationExpanded)
        guard await sleepWhile(phase: .closingNoteDemo, generation: generation, milliseconds: 900) else { return }

        // 7. 將真實鼠標精準定位於假鼠標尖端並同步恢復鼠標＋淡入右上角「略過」按鈕，進入 4-1 -> 4-2 停留銜接
        cursorTracker.warpRealCursorToSimulatedTip(for: .closingTranslateButton)
        withAnimation(.easeOut(duration: 0.32)) {
            controller.completeClosingDemo()
        }
    }

    /// 4-1 結語句展開並交棒鼠標後停留約 1.5 秒，自動推進至 Phase 4-2 第 1 句（Unit 7）。
    @MainActor
    private func runPhase41HoldToPhase42(generation: Int) async {
        guard await sleepWhile(phase: .phase41CompletedHold, generation: generation, milliseconds: 1500) else { return }
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.44)) {
            controller.advanceFromPhase41HoldToPhase42()
        }
    }

    /// Phase 4-2 第 2 句（Unit 8）：翻譯 → 點 critical → 1/2/3 三段熟悉度螢光筆 → 選不會 → 滑出主選單進單字庫看詞族 → 回文章。
    @MainActor
    private func runUnit8VocabAndLibraryChoreography(generation: Int) async {
        let timeline: [(OnboardingVocabDemoBeat, Int)] = [
            (.cursorApproachingTranslate, 560),
            (.cursorClickingTranslate, 320),
            (.translationExpanded, 750),
            (.cursorApproachingWord, 620),
            (.cursorClickingWord, 320),
            (.lookupOpened, 950),
            (.familiarityUnknown1, 840),
            (.familiarityLearning2, 840),
            (.familiarityMastered3, 840),
            (.familiaritySavedAsUnknown, 920),
            (.mainSidebarSlidingOut, 560),
            (.cursorApproachingVocabNav, 560),
            (.cursorClickingVocabNav, 320),
            (.showingVocabLibrary, 900),
            (.highlightingWordFamily, 2300),
            (.cursorApproachingArticlesNav, 560),
            (.cursorClickingArticlesNav, 320),
            (.returnedToReader, 480)
        ]

        guard await sleepWhile(phase: .vocabLookupAndLibraryDemo, generation: generation, milliseconds: 520) else { return }

        for (beat, holdMs) in timeline {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                controller.applyVocabDemoBeat(beat)
            }
            guard await sleepWhile(phase: .vocabLookupAndLibraryDemo, generation: generation, milliseconds: holdMs) else { return }
        }

        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.40)) {
            controller.advanceFromVocabDemoToPhraseDemo()
        }
    }

    /// Phase 4-2 第 3 句（Unit 9）：翻譯 → 點 figure（刻意未成片語）→ 點「多包一字 →」＋ ←/→ 鍵帽 → 顯示 figure out 片語釋義 → 收合進第 4 句。
    @MainActor
    private func runUnit9PhraseExpandChoreography(generation: Int) async {
        let timeline: [(OnboardingPhraseDemoBeat, Int)] = [
            (.cursorApproachingTranslate, 560),
            (.cursorClickingTranslate, 320),
            (.translationExpanded, 750),
            (.cursorApproachingFirstWord, 620),
            (.cursorClickingFirstWord, 320),
            (.singleWordLookupOpened, 1600),
            (.cursorApproachingExpandRight, 780),
            (.cursorClickingExpandRight, 340),
            (.phraseExpanded, 1950),
            (.closingTray, 420)
        ]

        guard await sleepWhile(phase: .manualPhraseExpandDemo, generation: generation, milliseconds: 540) else { return }

        for (beat, holdMs) in timeline {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.30)) {
                controller.applyPhraseDemoBeat(beat)
            }
            guard await sleepWhile(phase: .manualPhraseExpandDemo, generation: generation, milliseconds: holdMs) else { return }
        }

        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.40)) {
            controller.advanceFromPhraseDemoToAIPitch()
        }
    }

    /// Phase 4-2 第 4 句（Unit 10）：點擊翻譯 → 呈現離線翻車版 → 顯示提示 → 原位交棒真實鼠標並彈出 AI 接入與四條安心條款畫面。
    @MainActor
    private func runUnit10AIPitchChoreography(generation: Int) async {
        guard await sleepWhile(phase: .aiTranslationPitchDemo, generation: generation, milliseconds: 540) else { return }

        let preSheetTimeline: [(OnboardingAIPitchBeat, Int)] = [
            (.cursorApproachingTranslate, 560),
            (.cursorClickingTranslate, 320),
            (.offlineBlunderRevealed, 1300),
            (.pitchPromptVisible, 1200)
        ]

        for (beat, holdMs) in preSheetTimeline {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.28)) {
                controller.applyAIPitchBeat(beat)
            }
            guard await sleepWhile(phase: .aiTranslationPitchDemo, generation: generation, milliseconds: holdMs) else { return }
        }

        // 原位交棒：將真實系統鼠標精準定位在假鼠標尖端，同步彈出 AI 接入畫面並恢復鼠標可見
        cursorTracker.warpRealCursorToSimulatedTip(for: .unit10TranslateButton)
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34)) {
            controller.applyAIPitchBeat(.presentingAISheet)
        }
    }

    /// Unit 10 選擇接入 AI 或維持離線後，讓使用者看清回文章頁的升級結果／安心提示，再浮現底部摘要膠囊進入 completed。
    @MainActor
    private func runUnit10OutcomeShowcase(generation: Int) async {
        let holdMs: Int = {
            if case .connected = controller.aiChoiceResult {
                return 1700
            }
            return 1400
        }()
        guard await sleepWhile(phase: .aiOutcomeShowcase, generation: generation, milliseconds: holdMs) else { return }
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.38)) {
            controller.completePhase42()
        }
    }
}

/// 僅於附掛到真實 NSWindow 時安裝鍵盤事件監聽器，離窗或釋放時自動卸除，避免殘留監聽與無窗單元測試洩漏。
private struct OnboardingKeyboardMonitor: NSViewRepresentable {
    let onKeyDown: @MainActor (NSEvent) -> NSEvent?

    final class MonitorView: NSView {
        var onKeyDown: (@MainActor (NSEvent) -> NSEvent?)?
        private var monitorToken: Any?

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil {
                uninstall()
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            uninstall()
            guard window != nil else { return }
            monitorToken = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.window?.isKeyWindow == true else { return event }
                return self.onKeyDown?(event) ?? event
            }
        }

        func uninstall() {
            if let monitorToken {
                NSEvent.removeMonitor(monitorToken)
                self.monitorToken = nil
            }
        }
    }

    func makeNSView(context: Context) -> MonitorView {
        let view = MonitorView(frame: .zero)
        view.onKeyDown = onKeyDown
        return view
    }

    func updateNSView(_ nsView: MonitorView, context: Context) {
        nsView.onKeyDown = onKeyDown
    }

    static func dismantleNSView(_ nsView: MonitorView, coordinator: ()) {
        nsView.uninstall()
    }
}

/// 監聽視窗掛載與關閉事件：僅於附掛至真實 NSWindow 時啟動運鏡時間軸，離窗或關閉視窗時立即停止離線朗讀與背景節拍。
private struct WindowCloseObserver: NSViewRepresentable {
    let onWindowAttachmentChanged: @MainActor (Bool) -> Void
    let onWillClose: @MainActor () -> Void

    final class ObserverView: NSView {
        var onWindowAttachmentChanged: (@MainActor (Bool) -> Void)?
        var onWillClose: (@MainActor () -> Void)?
        private var token: NSObjectProtocol?

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil {
                removeObserver()
                onWindowAttachmentChanged?(false)
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeObserver()
            guard let window else {
                onWindowAttachmentChanged?(false)
                return
            }
            onWindowAttachmentChanged?(true)
            token = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.onWillClose?()
                }
            }
        }

        func removeObserver() {
            if let token {
                NotificationCenter.default.removeObserver(token)
                self.token = nil
            }
        }
    }

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView(frame: .zero)
        view.onWindowAttachmentChanged = onWindowAttachmentChanged
        view.onWillClose = onWillClose
        return view
    }

    func updateNSView(_ nsView: ObserverView, context: Context) {
        nsView.onWindowAttachmentChanged = onWindowAttachmentChanged
        nsView.onWillClose = onWillClose
    }

    static func dismantleNSView(_ nsView: ObserverView, coordinator: ()) {
        nsView.removeObserver()
    }
}

/// 自動運鏡期間僅在「導覽視窗範圍內」暫時隱藏系統鼠標；鼠標移出視窗、切換 App 或關閉視窗時立即恢復可見。
/// 嚴格成對呼叫 `NSCursor.hide()`／`unhide()`，絕不造成鼠標卡死隱藏。
private struct IntroCursorHider: NSViewRepresentable {
    let shouldHide: Bool

    final class CursorHostView: NSView {
        var shouldHide: Bool = false {
            didSet { syncCursorVisibility() }
        }
        private var isHiddenBySelf: Bool = false
        private var isMouseInsideWindow: Bool = false
        private var trackingArea: NSTrackingArea?
        private var tokens: [NSObjectProtocol] = []

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let trackingArea {
                removeTrackingArea(trackingArea)
            }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingArea = area
            refreshMouseInsideState()
            syncCursorVisibility()
        }

        override func mouseEntered(with event: NSEvent) {
            isMouseInsideWindow = true
            syncCursorVisibility()
        }

        override func mouseExited(with event: NSEvent) {
            isMouseInsideWindow = false
            unhideIfNeeded()
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil {
                isMouseInsideWindow = false
                unhideIfNeeded()
                removeObservers()
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeObservers()
            guard let window else {
                isMouseInsideWindow = false
                unhideIfNeeded()
                return
            }

            let center = NotificationCenter.default
            tokens = [
                center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        self?.refreshMouseInsideState()
                        self?.syncCursorVisibility()
                    }
                },
                center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        self?.isMouseInsideWindow = false
                        self?.unhideIfNeeded()
                    }
                },
                center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        self?.isMouseInsideWindow = false
                        self?.unhideIfNeeded()
                    }
                },
                center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        self?.refreshMouseInsideState()
                        self?.syncCursorVisibility()
                    }
                },
                center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        self?.isMouseInsideWindow = false
                        self?.unhideIfNeeded()
                    }
                }
            ]
            refreshMouseInsideState()
            syncCursorVisibility()
        }

        @MainActor
        private func refreshMouseInsideState() {
            guard let window else {
                isMouseInsideWindow = false
                return
            }
            let mouseInWindow = window.mouseLocationOutsideOfEventStream
            let mouseInView = convert(mouseInWindow, from: nil)
            isMouseInsideWindow = bounds.contains(mouseInView)
        }

        @MainActor
        func syncCursorVisibility() {
            refreshMouseInsideState()
            let canHide = shouldHide && isMouseInsideWindow && (window?.isKeyWindow == true) && NSApp.isActive
            if canHide {
                if !isHiddenBySelf {
                    NSCursor.hide()
                    isHiddenBySelf = true
                }
            } else {
                unhideIfNeeded()
            }
        }

        @MainActor
        func unhideIfNeeded() {
            guard isHiddenBySelf else { return }
            NSCursor.unhide()
            isHiddenBySelf = false
        }

        @MainActor
        func removeObservers() {
            for token in tokens {
                NotificationCenter.default.removeObserver(token)
            }
            tokens.removeAll()
        }
    }

    func makeNSView(context: Context) -> CursorHostView {
        let view = CursorHostView(frame: .zero)
        view.shouldHide = shouldHide
        return view
    }

    func updateNSView(_ nsView: CursorHostView, context: Context) {
        nsView.shouldHide = shouldHide
    }

    static func dismantleNSView(_ nsView: CursorHostView, coordinator: ()) {
        nsView.unhideIfNeeded()
        nsView.removeObservers()
    }
}
