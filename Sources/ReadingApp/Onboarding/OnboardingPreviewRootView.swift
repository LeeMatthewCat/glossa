import AppKit
import SwiftUI
import ReadingCore

private enum OnboardingKeyCode {
    static let returnKey: UInt16 = 36
    static let space: UInt16 = 49
    static let rightArrow: UInt16 = 124
    static let downArrow: UInt16 = 125
}

private struct OnboardingChoreographyTaskKey: Equatable {
    let isAttachedToWindow: Bool
    let phase: OnboardingPhase
    let generation: Int
}

private struct OnboardingVocabBeatTaskKey: Equatable {
    let isAttachedToWindow: Bool
    let phase: OnboardingPhase
    let beat: OnboardingVocabDemoBeat
    let generation: Int
}

private struct OnboardingIntroTaskKey: Equatable {
    let isAttachedToWindow: Bool
    let replayGeneration: Int
}

private struct OnboardingStepSkipTaskKey: Equatable {
    let isAttachedToWindow: Bool
    let target: OnboardingPhase?
}

/// Phase 4-1 ＋ Phase 4-2 ＋ Phase 4-3 獨立導覽展示 App 根視圖：
/// 整合 6 拍電影運鏡開場、左側動畫滑出設定欄、4-1 收尾結語句、4-2 第 1~4 句互動與電影運鏡、
/// 4-3 第 5~6 句專有名詞辨識與跨句指代釐清、未接 AI 右下角補接入口，以及方案 C「紙頁上浮＋柔光過渡」轉場。
public struct OnboardingPreviewRootView: View {
    @Bindable var controller: OnboardingController
    @Environment(\.interfaceScale) private var uiScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var introHasAppeared: Bool = false
    @State private var morphExpanded: Bool = false
    @State private var isAwaitingSidebarCursorHandoff: Bool = false
    @State private var isAttachedToWindow: Bool = false
    @State private var cursorTracker = SimulatedCursorPositionTracker()
    @State private var modalPresenter = GlossaWindowModalPresenter()

    public init(controller: OnboardingController) {
        self.controller = controller
    }

    private var palette: ThemePalette { controller.palette }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var shouldHideRealCursor: Bool {
        controller.isCursorHidden || isAwaitingSidebarCursorHandoff
    }

    public var body: some View {
        ZStack {
            palette.bgCanvas
                .ignoresSafeArea()

            // 主閱讀舞台／單字庫詞族展示 ＋ 左側滑出設定欄或主導覽列
            if shouldMountWorkspaceStage {
                OnboardingWorkspaceStageView(
                    controller: controller,
                    cursorTracker: cursorTracker,
                    keepTitleCursorForSidebarHandoff: isAwaitingSidebarCursorHandoff,
                    isAttachedToWindow: isAttachedToWindow
                )
                .offset(y: workspaceOutroLiftOffset)
                .opacity(workspaceStageOpacity)
                .scaleEffect(workspaceStageScale)
                .blur(radius: workspaceOutroBlur)
                .allowsHitTesting(controller.stepSkipBeat == .idle)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.78), value: morphExpanded)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.40), value: controller.phase)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.46), value: controller.outroBeat)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.44), value: controller.stepSkipBeat)
            }

            // 拍 1~4：平面分層向量圖標登場、字標滑出／收回、放大優雅過渡進真實閱讀頁
            if controller.phase == .iconReveal || controller.phase == .morphToReader {
                introIconAndMorphStage
            }

            // 4-3 收尾結尾頁：與開場同構的向量圖標＋「導覽結束！」字標滑出／收回
            if controller.isShowingOutroFarewell {
                outroFarewellBrandStage
                    .zIndex(15)
            }

            // 上浮柔光轉場層：用於 4-3 專有名詞／指代釐清略過跳步，以及收尾從英文 README 轉場至「導覽結束！」品牌頁
            if let activePaperGlowBeat {
                OnboardingPaperGlowVeilView(
                    beat: activePaperGlowBeat,
                    theme: controller.selectedTheme,
                    palette: palette
                )
                .allowsHitTesting(false)
                .zIndex(25)
            }

            // Phase 4-2 第 4 句 ／ Phase 4-3 右下角補接：AI 模型接入與四條安心條款詢問彈窗
            if controller.isAIPitchSheetPresented {
                aiPitchModalOverlay
                    .zIndex(20)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            // Phase 4-3 第 5~6 句：未接入 AI 時於右下角提供輕量補接小按鈕
            if controller.isLateAIConnectButtonVisible {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        OnboardingUnconnectedAIReminderButton(palette: palette) {
                            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.28)) {
                                controller.presentLateAIConnectSheet()
                            }
                        }
                    }
                }
                .padding(.trailing, s.pt(24))
                .padding(.bottom, s.pt(22))
                .zIndex(22)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // 右上角控制列：僅於專有名詞與指代釐清階段顯示「略過」按鈕
            OnboardingTopRightControlsView(
                controller: controller,
                onSkip: {
                    isAwaitingSidebarCursorHandoff = false
                    withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.44)) {
                        controller.skip()
                    }
                }
            )
            .zIndex(30)

            GlossaWindowModalHostView(presenter: modalPresenter)
                .zIndex(999)
        }
        .environment(\.glossaModalPresenter, modalPresenter)
        .glossaConfirmModal(
            isPresented: controller.isCancelKokoroConfirmPresented,
            spec: GlossaConfirmModalSpec(
                title: "確定要取消下載 Kokoro-82M？",
                message: "取消後將中止背景下載並維持使用 macOS 系統朗讀；之後仍可隨時在「設定 → 朗讀與測驗」重新下載。",
                confirmTitle: "確認取消下載",
                cancelTitle: "繼續下載",
                role: .destructive
            ),
            palette: palette,
            onCancel: {
                controller.dismissCancelKokoroConfirm()
            },
            onConfirm: {
                controller.confirmCancelKokoroDownload()
            }
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if controller.isCursorHidden {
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
        .background(OnboardingCursorHiderBridge(
            controller: controller,
            isAwaitingSidebarCursorHandoff: isAwaitingSidebarCursorHandoff
        ))
        .background(OnboardingKeyboardMonitor(onKeyDown: handleKeyDownEvent))
        .background(OnboardingVocabBeatDriverView(
            controller: controller,
            isAttachedToWindow: isAttachedToWindow,
            onRunBeat: runUnit8PostInteractionBeatIfNeeded
        ))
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
            guard isAttachedToWindow, controller.stepSkipBeat == .idle else { return }
            await runCurrentPhaseChoreography(
                phase: controller.phase,
                generation: controller.phase42Generation
            )
        }
        .task(id: OnboardingStepSkipTaskKey(
            isAttachedToWindow: isAttachedToWindow,
            target: controller.pendingStepSkipTarget
        )) {
            guard isAttachedToWindow, let target = controller.pendingStepSkipTarget else { return }
            await runStepSkipGlowChoreography(target: target)
        }
        .onDisappear {
            isAttachedToWindow = false
            isAwaitingSidebarCursorHandoff = false
            controller.handleWindowCloseOrDisappear()
        }
    }

    // MARK: - AI Pitch Modal Overlay (Unit 10)

    private var aiPitchModalOverlay: some View {
        ZStack {
            Color.black.opacity(palette.colorScheme == .dark ? 0.54 : 0.32)
                .ignoresSafeArea()

            GeometryReader { geo in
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
                    selectedStorageMode: controller.selectedAPIKeyStorageMode,
                    isVerifying: controller.isVerifyingAI,
                    errorMessage: controller.aiVerificationError,
                    clauses: OnboardingPhase42Fixtures.aiReassuranceClauses,
                    palette: palette,
                    availableSize: geo.size,
                    onSelectProvider: { provider in
                        controller.selectAIProvider(provider)
                    },
                    onSelectStorageMode: { mode in
                        controller.selectAPIKeyStorageMode(mode)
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
                .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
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

    private var shouldMountWorkspaceStage: Bool {
        if controller.phase == .iconReveal { return false }
        if controller.phase == .outroShowcase && controller.outroBeat >= .farewellIconCentered {
            return false
        }
        if controller.phase == .transitioningToMainApp && controller.isShowingOutroFarewell {
            return false
        }
        return true
    }

    private var workspaceStageOpacity: Double {
        if controller.phase == .morphToReader {
            return morphExpanded ? 1.0 : 0.0
        }
        if controller.stepSkipBeat != .idle {
            switch controller.stepSkipBeat {
            case .idle, .settlingFocus: return 1.0
            case .paperLifting: return 0.22
            case .glowRevealingApp: return 0.84
            }
        }
        if controller.phase == .outroShowcase {
            switch controller.outroBeat {
            case .idle, .glidingReadme: return 1.0
            case .liftingReaderToGlow: return 0.22
            case .revealingFarewellCard, .farewellIconCentered, .farewellWordmarkRevealed, .farewellWordmarkRetracted:
                return 0.0
            }
        }
        return 1.0
    }

    private var workspaceStageScale: CGFloat {
        if controller.phase == .morphToReader {
            return morphExpanded ? 1.0 : 0.92
        }
        if controller.stepSkipBeat != .idle, !reduceMotion {
            switch controller.stepSkipBeat {
            case .idle, .settlingFocus: return 1.0
            case .paperLifting: return 0.985
            case .glowRevealingApp: return 0.996
            }
        }
        if controller.phase == .outroShowcase && !reduceMotion && controller.outroBeat >= .liftingReaderToGlow {
            return 0.985
        }
        return 1.0
    }

    private var workspaceOutroLiftOffset: CGFloat {
        if controller.stepSkipBeat == .paperLifting && !reduceMotion {
            return -s.pt(28)
        }
        return (controller.phase == .outroShowcase && !reduceMotion && controller.outroBeat >= .liftingReaderToGlow) ? -s.pt(28) : 0
    }

    private var workspaceOutroBlur: CGFloat {
        if controller.stepSkipBeat != .idle {
            switch controller.stepSkipBeat {
            case .idle, .settlingFocus: return 0
            case .paperLifting: return 4.5
            case .glowRevealingApp: return 1.8
            }
        }
        return (controller.phase == .outroShowcase && controller.outroBeat >= .liftingReaderToGlow) ? 4.5 : 0
    }

    private var activePaperGlowBeat: OnboardingTransitionBeat? {
        if controller.stepSkipBeat != .idle {
            return controller.stepSkipBeat
        }
        guard controller.phase == .outroShowcase else { return nil }
        switch controller.outroBeat {
        case .liftingReaderToGlow: return .paperLifting
        case .revealingFarewellCard: return .glowRevealingApp
        case .farewellIconCentered: return .settlingFocus
        default: return nil
        }
    }

    private var outroFarewellBrandStage: some View {
        let isOutroPhase = controller.phase == .outroShowcase
        let beat = controller.outroBeat
        let isOpen = isOutroPhase && beat == .farewellWordmarkRevealed
        let isRetracted = beat == .farewellWordmarkRetracted
        let revealOpacity: Double = {
            guard isOutroPhase else { return 1.0 }
            switch beat {
            case .idle, .glidingReadme: return 0.0
            case .liftingReaderToGlow: return 0.24
            case .revealingFarewellCard: return 0.88
            case .farewellIconCentered, .farewellWordmarkRevealed, .farewellWordmarkRetracted:
                return 1.0
            }
        }()
        let revealScale: CGFloat = {
            guard isOutroPhase, !reduceMotion else { return 1.0 }
            switch beat {
            case .idle, .glidingReadme, .liftingReaderToGlow: return 0.985
            case .revealingFarewellCard: return 0.996
            case .farewellIconCentered, .farewellWordmarkRevealed, .farewellWordmarkRetracted:
                return 1.0
            }
        }()
        let revealBlur: CGFloat = {
            guard isOutroPhase else { return 0 }
            switch beat {
            case .idle, .glidingReadme, .liftingReaderToGlow: return 6.0
            case .revealingFarewellCard: return 1.5
            case .farewellIconCentered, .farewellWordmarkRevealed, .farewellWordmarkRetracted:
                return 0
            }
        }()

        return ZStack {
            HStack(spacing: 0) {
                OnboardingFlatIconView(
                    theme: controller.selectedTheme,
                    size: s.pt(124),
                    showSquircleTile: true
                )
                .shadow(color: palette.cardShadow.opacity(1.6), radius: s.pt(22), x: 0, y: s.pt(12))
                .scaleEffect(isRetracted ? 1.04 : 1.0)
                .zIndex(2)

                ZStack(alignment: .leading) {
                    Text(OnboardingPhase43Fixtures.outroFarewellWordmark)
                        .font(s.font(40, weight: .bold, design: .serif))
                        .tracking(1.0 * uiScale)
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize()
                        .offset(x: isOpen ? s.pt(30) : -s.pt(240))
                        .opacity(isOpen ? 1.0 : 0.0)
                }
                .frame(width: isOpen ? s.pt(260) : 0, height: s.pt(76), alignment: .leading)
                .clipped()
                .padding(.leading, isOpen ? -s.pt(14) : 0)
                .zIndex(1)
            }
            .animation(
                isRetracted
                    ? .timingCurve(0.4, 0, 0.2, 1, duration: 0.34)
                    : .timingCurve(0.22, 1, 0.36, 1, duration: 0.80),
                value: isOpen
            )
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34), value: isRetracted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(revealOpacity)
        .scaleEffect(revealScale)
        .blur(radius: revealBlur)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.48), value: beat)
        .allowsHitTesting(false)
    }

    private var introIconAndMorphStage: some View {
        ZStack {
            if isMorphing {
                OnboardingFlatIconView(
                    theme: controller.selectedTheme,
                    size: s.pt(168),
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
                    size: s.pt(124),
                    showSquircleTile: true
                )
                .shadow(color: palette.cardShadow.opacity(1.6), radius: s.pt(22), x: 0, y: s.pt(12))
                .scaleEffect(
                    isMorphing ? (morphExpanded ? 3.2 : 1.04)
                    : (isWordmarkRetracted ? 1.04 : (introHasAppeared ? 1.0 : 0.90))
                )
                .opacity(isMorphing ? (morphExpanded ? 0.0 : 0.92) : (introHasAppeared ? 1.0 : 0.0))
                .zIndex(2)

                ZStack(alignment: .leading) {
                    Text("Glossa")
                        .font(s.customFont("Georgia-Bold", size: 46))
                        .tracking(-0.9 * uiScale)
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize()
                        .offset(x: isWordmarkOpen ? s.pt(30) : -s.pt(170))
                        .opacity(isWordmarkOpen ? 1.0 : 0.0)
                }
                .frame(width: isWordmarkOpen ? s.pt(186) : 0, height: s.pt(76), alignment: .leading)
                .clipped()
                .padding(.leading, isWordmarkOpen ? -s.pt(14) : 0)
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

    // MARK: - Keyboard Event Handling (Safe with TextField / SecureField Focus)

    @MainActor
    private func handleKeyDownEvent(_ event: NSEvent) -> NSEvent? {
        if let firstResponder = NSApp.keyWindow?.firstResponder, firstResponder is NSTextView {
            return event
        }
        if controller.isAIPitchSheetPresented || controller.isCancelKokoroConfirmPresented || GlossaWindowModalPresenter.isAnyModalPresenting {
            return event
        }

        let disallowedModifiers = event.modifierFlags.intersection([.command, .control, .option])
        if !disallowedModifiers.isEmpty {
            return event
        }

        // 自動運鏡期間封鎖 Space 與 Return 快轉
        if controller.isCursorHidden && (event.keyCode == OnboardingKeyCode.space || event.keyCode == OnboardingKeyCode.returnKey) {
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

        // Phase 4-2 第 3 句（Unit 9）：親手按 → 多包一字成片語，展開後按 ↓ 繼續下一句
        if controller.phase == .manualPhraseExpandDemo {
            if event.keyCode == OnboardingKeyCode.rightArrow && controller.phraseDemoBeat == .awaitingUserExpandRight {
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.28)) {
                    controller.triggerInteractivePhraseExpandRight()
                }
                return nil
            }
            if event.keyCode == OnboardingKeyCode.downArrow {
                if controller.isPhraseExpandedToFigureOut {
                    withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36)) {
                        controller.advanceFromPhraseDemoToAIPitch()
                    }
                }
                return nil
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
        case .properNounDemo:
            await runUnit11ProperNounChoreography(generation: generation)
        case .coreferenceDemo:
            await runUnit12CoreferenceChoreography(generation: generation)
        case .outroShowcase:
            await runOutroShowcaseChoreography(generation: generation)
        case .transitioningToMainApp:
            await runPlanCTransitionChoreography(generation: generation)
        default:
            break
        }
    }

    @MainActor
    private func runIntroChoreographyIfNeeded() async {
        guard controller.phase == .iconReveal else { return }

        introHasAppeared = false
        morphExpanded = false

        // 拍 1：平面分層向量圖標於視窗正中央柔和登場（趁靜態等待期間預熱合圖與閱讀頁文字度量快取）
        _ = OnboardingFlatIconAssetLoader.compositedArtwork(isDark: controller.selectedTheme == .dark)
        OnboardingReaderStageView.prewarmDefaultMetrics(baseBodySize: s.fontSize(controller.selectedFontSize.bodyFontSize))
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

    /// Phase 4-2 第 2 句（Unit 8）：翻譯 → 點 critical → 顯示「+ 加入單字庫」並滑鼠點擊加入 → 1/2/3 三段熟悉度螢光筆 → 選不會 → 滑出主選單並交棒給使用者點擊「單字庫」。
    @MainActor
    private func runUnit8VocabAndLibraryChoreography(generation: Int) async {
        let timeline: [(OnboardingVocabDemoBeat, Int)] = [
            (.cursorApproachingTranslate, 560),
            (.cursorClickingTranslate, 320),
            (.translationExpanded, 750),
            (.cursorApproachingWord, 620),
            (.cursorClickingWord, 320),
            (.lookupOpened, 820),
            (.cursorApproachingAddVocab, 620),
            (.cursorClickingAddVocab, 360),
            (.familiarityUnknown1, 920),
            (.familiarityLearning2, 920),
            (.familiarityMastered3, 920),
            (.familiaritySavedAsUnknown, 1050),
            (.mainSidebarSlidingOut, 620)
        ]

        guard await sleepWhile(phase: .vocabLookupAndLibraryDemo, generation: generation, milliseconds: 520) else { return }

        for (beat, holdMs) in timeline {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                controller.applyVocabDemoBeat(beat)
            }
            guard await sleepWhile(phase: .vocabLookupAndLibraryDemo, generation: generation, milliseconds: holdMs) else { return }
        }

        // 左側主導覽列滑出到位後恢復真實鼠標，提示並等待使用者親手點擊「單字庫」
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
            controller.applyVocabDemoBeat(.awaitingVocabNavClick)
        }
    }

    /// Unit 8 使用者點擊「單字庫」與「文章庫」後的銜接節拍：
    /// - 進入單字庫後先點亮右側詞族，再隔 1 秒出現左側「點文章庫返回」提示，讓使用者先看詞族再決定何時返回；
    /// - 使用者親手點擊「文章庫」返回閱讀器後，平滑收起側邊欄並推進至第 3 句。
    @MainActor
    private func runUnit8PostInteractionBeatIfNeeded(beat: OnboardingVocabDemoBeat, generation: Int) async {
        switch beat {
        case .showingVocabLibrary:
            guard await sleepWhile(phase: .vocabLookupAndLibraryDemo, generation: generation, milliseconds: 520) else { return }
            guard controller.vocabDemoBeat == .showingVocabLibrary else { return }
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34)) {
                controller.applyVocabDemoBeat(.highlightingWordFamily)
            }

        case .returnedToReader:
            guard await sleepWhile(phase: .vocabLookupAndLibraryDemo, generation: generation, milliseconds: 420) else { return }
            guard controller.vocabDemoBeat == .returnedToReader else { return }
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.40)) {
                controller.advanceFromVocabDemoToPhraseDemo()
            }

        default:
            break
        }
    }

    /// Phase 4-2 第 3 句（Unit 9）：翻譯 → 點 figure（刻意未成片語）→ 原位交棒鼠標，等待使用者親手按 → 或點「多包一字 →」包起 figure out。
    @MainActor
    private func runUnit9PhraseExpandChoreography(generation: Int) async {
        let timeline: [(OnboardingPhraseDemoBeat, Int)] = [
            (.cursorApproachingTranslate, 560),
            (.cursorClickingTranslate, 320),
            (.translationExpanded, 800),
            (.cursorApproachingFirstWord, 620),
            (.cursorClickingFirstWord, 320),
            (.singleWordLookupOpened, 650)
        ]

        guard await sleepWhile(phase: .manualPhraseExpandDemo, generation: generation, milliseconds: 540) else { return }

        for (beat, holdMs) in timeline {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.30)) {
                controller.applyPhraseDemoBeat(beat)
            }
            guard await sleepWhile(phase: .manualPhraseExpandDemo, generation: generation, milliseconds: holdMs) else { return }
        }

        // 原位交棒：將真實系統鼠標精準定位於 figure 的模擬鼠標尖端，交由使用者親手操作「多包一字 →」或按 → 鍵
        cursorTracker.warpRealCursorToSimulatedTip(for: .unit9FigureWord)
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
            controller.applyPhraseDemoBeat(.awaitingUserExpandRight)
        }
    }

    /// Phase 4-2 第 4 句（Unit 10）：放緩節奏點擊翻譯 → 留足時間看清離線翻車譯文 → 顯示說明提示 → 原位交棒真實鼠標並彈出 AI 接入與四條安心條款畫面。
    @MainActor
    private func runUnit10AIPitchChoreography(generation: Int) async {
        // 先留白讓使用者讀清英文原句，更容易察覺後續直譯翻車
        guard await sleepWhile(phase: .aiTranslationPitchDemo, generation: generation, milliseconds: 1200) else { return }

        if controller.isReplayMode {
            let replayTimeline: [(OnboardingAIPitchBeat, Int)] = [
                (.cursorApproachingTranslate, 720),
                (.cursorClickingTranslate, 360),
                (.offlineBlunderRevealed, 2400)
            ]
            for (beat, holdMs) in replayTimeline {
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                    controller.applyAIPitchBeat(beat)
                }
                guard await sleepWhile(phase: .aiTranslationPitchDemo, generation: generation, milliseconds: holdMs) else { return }
            }
            guard await sleepWhile(phase: .aiTranslationPitchDemo, generation: generation, milliseconds: 1000) else { return }
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42)) {
                controller.advanceUnit10ReplaySkipToProperNoun()
            }
            return
        }

        let preSheetTimeline: [(OnboardingAIPitchBeat, Int)] = [
            (.cursorApproachingTranslate, 720),
            (.cursorClickingTranslate, 360),
            (.offlineBlunderRevealed, 3400),
            (.pitchPromptVisible, 1500)
        ]

        for (beat, holdMs) in preSheetTimeline {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                controller.applyAIPitchBeat(beat)
            }
            guard await sleepWhile(phase: .aiTranslationPitchDemo, generation: generation, milliseconds: holdMs) else { return }
        }

        // 原位交棒：將真實系統鼠標精準定位在假鼠標尖端，同步彈出 AI 接入畫面並恢復鼠標可見
        cursorTracker.warpRealCursorToSimulatedTip(for: .unit10TranslateButton)
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36)) {
            controller.applyAIPitchBeat(.presentingAISheet)
        }
    }

    /// Unit 10 選擇接入 AI 或維持離線後，讓使用者看清回文章頁的升級結果／安心提示，再跨過主題分隔線銜接 Phase 4-3 第 5 句。
    @MainActor
    private func runUnit10OutcomeShowcase(generation: Int) async {
        let holdMs: Int = controller.hasConnectedAI ? 2000 : 1800
        guard await sleepWhile(phase: .aiOutcomeShowcase, generation: generation, milliseconds: holdMs) else { return }
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42)) {
            controller.advanceFromPhase42ToPhase43()
        }
    }

    /// Phase 4-3 第 5 句（Unit 11）：翻譯 → 點 Transformer → 顯示專有名詞解釋與一般詞條對照 → 暖色說明卡，支援補接 AI 暫停與無縫續播。
    @MainActor
    private func runUnit11ProperNounChoreography(generation: Int) async {
        guard !controller.isPausedForLateAIConnect else { return }

        if controller.properNounDemoBeat == .focusArrived {
            guard await sleepWhile(phase: .properNounDemo, generation: generation, milliseconds: 560) else { return }
        }

        let timeline: [(OnboardingProperNounDemoBeat, Int)] = [
            (.cursorApproachingTranslate, 560),
            (.cursorClickingTranslate, 320),
            (.translationExpanded, 780),
            (.cursorApproachingProperNoun, 620),
            (.cursorClickingProperNoun, 340),
            (.properNounLookupOpened, 780),
            (.calloutRevealed, 4200)
        ]

        for (beat, holdMs) in timeline {
            if controller.properNounDemoBeat < beat {
                if beat == .properNounLookupOpened {
                    cursorTracker.warpRealCursorToSimulatedTip(for: .unit11ProperNounWord)
                }
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                    controller.applyProperNounDemoBeat(beat)
                }
                guard await sleepWhile(phase: .properNounDemo, generation: generation, milliseconds: holdMs) else { return }
            }
        }

        // 若是補接視窗關閉後從 calloutRevealed 恢復續播，給予短暫緩衝讓使用者看清右下角狀態變化再推進下一句
        if controller.properNounDemoBeat == .calloutRevealed {
            guard await sleepWhile(phase: .properNounDemo, generation: generation, milliseconds: 1100) else { return }
        }

        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42)) {
            controller.advanceFromProperNounDemoToCoreferenceDemo()
        }
    }

    /// Phase 4-3 第 6 句（Unit 12）：翻譯 → 點代名詞 It → 跨句連線指回第 5 句 Transformer ＋ 指代釐清卡 → 暖色說明卡 → 進入方案 C 轉場。
    @MainActor
    private func runUnit12CoreferenceChoreography(generation: Int) async {
        guard !controller.isPausedForLateAIConnect else { return }

        if controller.coreferenceDemoBeat == .focusArrived {
            guard await sleepWhile(phase: .coreferenceDemo, generation: generation, milliseconds: 560) else { return }
        }

        let timeline: [(OnboardingCoreferenceDemoBeat, Int)] = [
            (.cursorApproachingTranslate, 560),
            (.cursorClickingTranslate, 320),
            (.translationExpanded, 780),
            (.cursorApproachingPronoun, 600),
            (.cursorClickingPronoun, 340),
            (.coreferenceResolved, 920),
            (.calloutRevealed, 4400)
        ]

        for (beat, holdMs) in timeline {
            if controller.coreferenceDemoBeat < beat {
                if beat == .coreferenceResolved {
                    cursorTracker.warpRealCursorToSimulatedTip(for: .unit12PronounWord)
                }
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                    controller.applyCoreferenceDemoBeat(beat)
                }
                guard await sleepWhile(phase: .coreferenceDemo, generation: generation, milliseconds: holdMs) else { return }
            }
        }

        if controller.coreferenceDemoBeat == .calloutRevealed {
            guard await sleepWhile(phase: .coreferenceDemo, generation: generation, milliseconds: 1100) else { return }
        }

        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.40)) {
            controller.beginOutroShowcase()
        }
    }

    /// 4-3 收尾運鏡時間軸：
    /// ① 1 秒內快速滑過英文 README 純文字 → ② 第一次上浮柔光轉場進入結尾品牌頁 →
    /// ③ 圖標與「導覽結束！」滑出／收回 → ④ 進入第二次上浮柔光轉場回到主程式。
    @MainActor
    private func runOutroShowcaseChoreography(generation: Int) async {
        // 先稍待第 6 句展開卡收合，順勢露出 --- 與英文 README
        guard await sleepWhile(phase: .outroShowcase, generation: generation, milliseconds: OnboardingPhase43Fixtures.readmeGlideLeadInMs) else { return }

        // 1. 1 秒內快速滑過英文 README 全文
        for index in OnboardingPhase43Fixtures.readmeGlideWaypointIndices {
            controller.applyReadmeGlideAnchorIndex(index)
            guard await sleepWhile(phase: .outroShowcase, generation: generation, milliseconds: OnboardingPhase43Fixtures.readmeGlideStepIntervalMs) else { return }
        }
        guard await sleepWhile(phase: .outroShowcase, generation: generation, milliseconds: OnboardingPhase43Fixtures.readmeGlideSettleMs) else { return }

        // 2. 第一次上浮柔光轉場 → 浮現開場同構畫面（「導覽結束！」）
        let outroBeats: [(OnboardingOutroBeat, Int)] = [
            (.liftingReaderToGlow, 420),
            (.revealingFarewellCard, 520),
            (.farewellIconCentered, 380),
            (.farewellWordmarkRevealed, 1450),
            (.farewellWordmarkRetracted, 460)
        ]
        for (beat, holdMs) in outroBeats {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.46)) {
                controller.applyOutroBeat(beat)
            }
            guard await sleepWhile(phase: .outroShowcase, generation: generation, milliseconds: holdMs) else { return }
        }

        // 3. 第二次上浮柔光轉場 → 回到主應用程式
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.40)) {
            controller.beginTransitionToMainApp()
        }
    }

    /// 方案 C「紙頁上浮＋柔光過渡」三拍轉場時間軸：
    /// ① 導覽紙頁微幅上浮淡出並綻放暖紙柔光 → ② 柔光中浮現主程式側邊欄與空白文章庫輪廓 → ③ 光暈收束定格並交棒給主應用程式。
    @MainActor
    private func runPlanCTransitionChoreography(generation: Int) async {
        let beats: [(OnboardingTransitionBeat, Int)] = [
            (.paperLifting, 420),
            (.glowRevealingApp, 520),
            (.settlingFocus, 420)
        ]
        for (beat, holdMs) in beats {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.46)) {
                controller.applyTransitionBeat(beat)
            }
            guard await sleepWhile(phase: .transitioningToMainApp, generation: generation, milliseconds: holdMs) else { return }
        }
        withAnimation(.easeOut(duration: 0.24)) {
            controller.completeTransitionToMainApp()
        }
    }

    /// 專有名詞／指代釐清按「略過」後的上浮柔光三拍跳步轉場。
    @MainActor
    private func runStepSkipGlowChoreography(target: OnboardingPhase) async {
        try? await Task.sleep(for: .milliseconds(360))
        guard !Task.isCancelled, controller.pendingStepSkipTarget == target else { return }

        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.44)) {
            controller.commitPendingStepSkip()
        }
        try? await Task.sleep(for: .milliseconds(360))
        guard !Task.isCancelled, controller.pendingStepSkipTarget == target else { return }

        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36)) {
            controller.applyStepSkipBeat(.settlingFocus)
        }
        try? await Task.sleep(for: .milliseconds(260))
        guard !Task.isCancelled, controller.pendingStepSkipTarget == target else { return }

        controller.completeStepSkipTransition()
    }
}

/// 隔離右上角「略過」按鈕（僅於專有名詞與指代釐清階段顯示）。
private struct OnboardingTopRightControlsView: View {
    @Environment(\.interfaceScale) private var uiScale

    let controller: OnboardingController
    let onSkip: () -> Void

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        let palette = controller.palette

        VStack {
            HStack {
                Spacer()
                Button(action: onSkip) {
                    Text("略過")
                        .font(s.font(13, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .padding(.horizontal, s.pt(10))
                        .padding(.vertical, s.pt(5))
                        .background(palette.bgCanvas.opacity(0.78), in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()
                .opacity(controller.isSkipAvailable ? 1.0 : 0.0)
                .allowsHitTesting(controller.isSkipAvailable)
                .animation(.easeOut(duration: 0.32), value: controller.isSkipAvailable)
            }
            .padding(.top, s.pt(12))
            .padding(.trailing, s.pt(18))
            Spacer()
        }
    }
}

/// 隔離鼠標隱藏橋接器，避免 `isCursorHidden` 變化時重繪整個根視圖。
private struct OnboardingCursorHiderBridge: View {
    let controller: OnboardingController
    let isAwaitingSidebarCursorHandoff: Bool

    var body: some View {
        IntroCursorHider(shouldHide: controller.isCursorHidden || isAwaitingSidebarCursorHandoff)
    }
}

/// 隔離 Unit 8 互動後節拍 `.task` 觀察，不讓 `vocabDemoBeat` 變化觸發根視圖重繪。
private struct OnboardingVocabBeatDriverView: View {
    let controller: OnboardingController
    let isAttachedToWindow: Bool
    let onRunBeat: @MainActor (OnboardingVocabDemoBeat, Int) async -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .task(id: OnboardingVocabBeatTaskKey(
                isAttachedToWindow: isAttachedToWindow,
                phase: controller.phase,
                beat: controller.vocabDemoBeat,
                generation: controller.phase42Generation
            )) {
                guard isAttachedToWindow, controller.phase == .vocabLookupAndLibraryDemo else { return }
                await onRunBeat(controller.vocabDemoBeat, controller.phase42Generation)
            }
    }
}

/// 隔離主舞台與側邊欄的觀察範圍，避免 `vocabDemoBeat` 推進時重繪閱讀舞台或根視圖；
/// 進入單字庫展示頁時保留閱讀舞台掛載，往返切換零重建、零掉捲動位置。
private struct OnboardingWorkspaceStageView: View {
    let controller: OnboardingController
    let cursorTracker: SimulatedCursorPositionTracker
    let keepTitleCursorForSidebarHandoff: Bool
    let isAttachedToWindow: Bool

    var body: some View {
        let mode = controller.workspaceMode
        let isCoveringReader = mode != .reader

        HStack(spacing: 0) {
            if controller.isLeftSidebarVisible {
                OnboardingSidebarView(controller: controller)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            } else if controller.isMainNavSidebarVisible {
                OnboardingActiveMainNavSidebarHost(
                    controller: controller,
                    isAttachedToWindow: isAttachedToWindow
                )
                .zIndex(20)
                .transition(.move(edge: .leading).combined(with: .opacity))
            }

            ZStack {
                OnboardingReaderStageView(
                    controller: controller,
                    cursorTracker: cursorTracker,
                    keepTitleCursorForSidebarHandoff: keepTitleCursorForSidebarHandoff,
                    isWindowAttached: isAttachedToWindow
                )
                .opacity(isCoveringReader ? 0.0 : 1.0)
                .allowsHitTesting(!isCoveringReader)

                switch mode {
                case .vocabLibrary:
                    OnboardingVocabShowcaseHost(controller: controller)
                        .transition(.opacity)
                case .morphemeLibraryHome:
                    OnboardingMorphemeLibraryHomeView(
                        palette: controller.palette,
                        onBackToVocab: {
                            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.28)) {
                                controller.returnToVocabFromMorphemeHome()
                            }
                        },
                        onOpenCardBrowse: {
                            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.28)) {
                                controller.openMorphemeCardBrowseFromHome()
                            }
                        }
                    )
                    .transition(.opacity)
                case .morphemeCardBrowse:
                    OnboardingMorphemeCardBrowseView(
                        selectedTile: controller.selectedMorphemeBrowseTile,
                        palette: controller.palette,
                        onSelectTile: { tile in
                            controller.selectMorphemeBrowseTile(tile)
                        },
                        onBackToMorphemeHome: {
                            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.28)) {
                                controller.returnToMorphemeHomeFromCardBrowse()
                            }
                        },
                        onReturnToReaderUnit9: {
                            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34)) {
                                controller.returnToReaderFromMorphemeTour()
                            }
                        }
                    )
                    .transition(.opacity)
                case .reader:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.30), value: controller.workspaceMode)
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42), value: controller.isLeftSidebarVisible)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42), value: controller.isMainNavSidebarVisible)
        .overlay(alignment: .bottomLeading) {
            OnboardingKokoroNoticeOverlay(controller: controller)
                .zIndex(45)
        }
    }
}

// @elyx .scratch/phase7-6-onboarding-redesign/phase7-6-onboarding-flow.elyx#s05bVoiceKokoroDownloading
/// 單一常駐的 Kokoro-82M 導覽列小卡：跨設定側欄（高）、全寬閱讀區（低）與主側欄（高）平滑位移，不閃爍不重建。
private struct OnboardingKokoroNoticeOverlay: View {
    @Environment(\.interfaceScale) private var uiScale
    @Bindable var controller: OnboardingController
    @State private var noticeQueue = SidebarNoticeQueue()
    @State private var waveToken: Int = 0
    @State private var shakeToken: Int = 0

    private static let noticeId = "onboarding.kokoro.download"
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var leadingPadding: CGFloat {
        switch controller.kokoroNoticePlacement {
        case .settingsSidebar: return s.pt(20)
        case .floatingBottomLeft: return s.pt(16)
        case .mainSidebar: return s.pt(12)
        }
    }

    private var bottomPadding: CGFloat {
        switch controller.kokoroNoticePlacement {
        case .settingsSidebar: return s.pt(68)
        case .floatingBottomLeft: return s.pt(16)
        case .mainSidebar: return s.pt(71)
        }
    }

    var body: some View {
        Group {
            if controller.isKokoroNoticeCardVisible {
                SidebarNoticeStackContainerView(
                    queue: noticeQueue,
                    palette: controller.palette
                )
                .frame(width: s.pt(SidebarNoticeMotionTokens.cardWidth))
                .padding(.leading, leadingPadding)
                .padding(.bottom, bottomPadding)
                .transition(.opacity.combined(with: .offset(y: s.pt(12))))
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: controller.kokoroNoticePlacement)
        .animation(.easeOut(duration: 0.22), value: controller.isKokoroNoticeCardVisible)
        .onAppear { syncNoticeCard(from: controller.kokoroDownloadState) }
        .onChange(of: controller.kokoroDownloadState) { _, next in
            syncNoticeCard(from: next)
        }
    }

    private func syncNoticeCard(from state: OnboardingKokoroDownloadState) {
        let totalMB = Int(Double(NeuralTTSModelState.expectedDownloadBytes) / (1024.0 * 1024.0))
        switch state {
        case .downloading(let progress, let received, let total):
            let denom = max(1, total)
            let receivedMB = Int((Double(received) / Double(denom) * Double(totalMB)).rounded())
            noticeQueue.upsert(
                SidebarNoticeItem(
                    id: Self.noticeId,
                    payload: .task(
                        title: "下載 Kokoro-82M",
                        state: .downloading(
                            progress: progress,
                            remainingText: "\(receivedMB)/\(totalMB) MB",
                            canPause: false
                        )
                    )
                ),
                handlers: SidebarNoticeActionHandlers(
                    onCancel: { controller.requestCancelKokoroDownload() }
                ),
                atFront: true
            )
        case .compiling(let progress):
            noticeQueue.upsert(
                SidebarNoticeItem(
                    id: Self.noticeId,
                    payload: .task(
                        title: "下載 Kokoro-82M",
                        state: .downloading(
                            progress: progress,
                            remainingText: "最佳化編譯中…",
                            canPause: false
                        )
                    )
                ),
                handlers: SidebarNoticeActionHandlers(
                    onCancel: { controller.requestCancelKokoroDownload() }
                ),
                atFront: true
            )
        case .failed(let message):
            shakeToken += 1
            noticeQueue.upsert(
                SidebarNoticeItem(
                    id: Self.noticeId,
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
                    onCancel: { controller.confirmCancelKokoroDownload() },
                    onRetry: { controller.retryKokoroDownload() }
                ),
                atFront: true
            )
        case .ready(let installedBeforeOnboarding):
            if installedBeforeOnboarding {
                noticeQueue.dismiss(id: Self.noticeId, notify: false)
            } else {
                waveToken += 1
                noticeQueue.upsert(
                    SidebarNoticeItem(
                        id: Self.noticeId,
                        payload: .task(
                            title: "Kokoro-82M 已就緒",
                            state: .completedQuiet(
                                hint: "導覽結束後即可選擇聲線",
                                waveToken: waveToken
                            )
                        )
                    ),
                    handlers: SidebarNoticeActionHandlers(),
                    atFront: true
                )
            }
        case .notInstalled:
            noticeQueue.dismiss(id: Self.noticeId, notify: false)
        }
    }
}

private struct OnboardingActiveMainNavSidebarHost: View {
    let controller: OnboardingController
    let isAttachedToWindow: Bool

    var body: some View {
        let vocabBeat = controller.vocabDemoBeat
        let isVocabPhase = controller.phase == .vocabLookupAndLibraryDemo
        let isVocabPromptActive = isVocabPhase && vocabBeat == .awaitingVocabNavClick
        let isArticlesPromptActive = isVocabPhase && vocabBeat == .awaitingArticlesNavClick
        let isArticlesClickable = isVocabPhase
            && (vocabBeat == .showingVocabLibrary
                || vocabBeat == .highlightingWordFamily
                || vocabBeat == .focusingRootDrawer
                || vocabBeat == .enteredMorphemeLibraryHome
                || vocabBeat == .enteredMorphemeCardBrowse
                || vocabBeat == .awaitingArticlesNavClick)
        let savedCount = controller.savedOnboardingVocabLemma == nil
            ? 0
            : (1 + OnboardingPhase42Fixtures.criticalLookupSpec.posFamily.count + OnboardingPhase42Fixtures.criticalLookupSpec.synonyms.count)
        let guideCopy: (String, String)? = {
            guard isVocabPhase else { return nil }
            switch vocabBeat {
            case .awaitingVocabNavClick:
                return ("已加入單字庫！", "點上方「單字庫」，看看剛存下的 critical 與詞根拆解。")
            case .showingVocabLibrary, .highlightingWordFamily:
                return ("步驟 ①：自動整理詞族", "先看右側高亮相近詞與衍生詞性，左側清單也會一併收錄。")
            case .focusingRootDrawer:
                return ("步驟 ②：跳轉詞素庫", "點擊字根抽屜的「在詞素庫查看 crit →」，縱向串聯整個同源詞族。")
            case .enteredMorphemeLibraryHome:
                return ("詞素庫導覽 ①：詞族總覽", "看完同源變體與常用字清單後，點 #1 critical 深入字卡拆解。")
            case .enteredMorphemeCardBrowse:
                return ("詞素庫導覽 ②：字卡拆解", "可點擊不同詞素方塊；看完後點下方返回閱讀區繼續導覽。")
            default:
                return nil
            }
        }()

        OnboardingMainNavSidebarView(
            isVocabActive: controller.workspaceMode == .vocabLibrary,
            isMorphemeActive: controller.workspaceMode == .morphemeLibraryHome || controller.workspaceMode == .morphemeCardBrowse,
            vocabCount: savedCount,
            articlesCount: controller.savedOnboardingVocabLemma == nil ? 1 : 0,
            selectedTheme: controller.selectedTheme,
            sidebarGuideTitle: guideCopy?.0,
            sidebarGuideDetail: guideCopy?.1,
            isVocabPromptActive: isVocabPromptActive,
            isArticlesPromptActive: isArticlesPromptActive,
            isArticlesClickable: isArticlesClickable,
            isWindowAttached: isAttachedToWindow,
            showsKokoroNoticeSlot: controller.isKokoroNoticeCardVisible,
            palette: controller.palette,
            onSelectVocab: {
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                    controller.openVocabLibraryFromSidebar()
                }
            },
            onSelectArticles: {
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                    controller.returnToReaderFromVocabLibrary()
                }
            }
        )
        .equatable()
    }
}

private struct OnboardingVocabShowcaseHost: View {
    let controller: OnboardingController

    var body: some View {
        OnboardingVocabLibraryShowcaseView(
            spec: OnboardingPhase42Fixtures.criticalLookupSpec,
            sourceArticleTitle: OnboardingArticleFixture.titleEnglish,
            sourceSentenceText: OnboardingPhase42Fixtures.unit8English,
            highlightWordFamily: controller.vocabDemoBeat >= .highlightingWordFamily,
            focusRootDrawer: controller.vocabDemoBeat == .focusingRootDrawer,
            calloutText: OnboardingPhase42Fixtures.vocabWordFamilyCallout,
            palette: controller.palette,
            onNextToRootDrawer: {
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.30)) {
                    controller.advanceVocabShowcaseToRootDrawer()
                }
            },
            onOpenMorphemeLibrary: {
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.30)) {
                    controller.openMorphemeLibraryFromVocabRootDrawer()
                }
            },
            onReturnToSourceSentence: {
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                    controller.returnToReaderFromVocabLibrary()
                }
            }
        )
        .equatable()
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
            didSet {
                guard shouldHide != oldValue else { return }
                syncCursorVisibility()
            }
        }
        private var isHiddenBySelf: Bool = false
        private var isMouseInsideWindow: Bool = false
        private var trackingArea: NSTrackingArea?
        private var tokens: [NSObjectProtocol] = []

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            // `.inVisibleRect` 會自動跟隨視圖尺寸變化，只需建立一次，避免視窗／側欄縮放動畫每幀重建 tracking area。
            if trackingArea == nil {
                let area = NSTrackingArea(
                    rect: .zero,
                    options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                    owner: self,
                    userInfo: nil
                )
                addTrackingArea(area)
                trackingArea = area
            }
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
            NSCursor.arrow.set()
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
