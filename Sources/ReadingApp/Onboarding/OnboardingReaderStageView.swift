import AppKit
import CoreGraphics
import SwiftUI
import ReadingCore

/// 追蹤模擬鼠標尖端的實際視窗座標，於動畫結束、恢復真實鼠標當下將系統鼠標精準定位於同一像素，達成無縫接棒。
@MainActor
final class SimulatedCursorPositionTracker {
    private final class WeakNSViewBox {
        weak var view: NSView?
        init(_ view: NSView?) { self.view = view }
    }

    private var tipViews: [Target: WeakNSViewBox] = [:]

    func register(tipView: NSView?, for target: Target) {
        if let tipView {
            tipViews[target] = WeakNSViewBox(tipView)
        } else {
            tipViews.removeValue(forKey: target)
        }
    }

    /// 僅於視窗為前景鍵盤視窗且 App 處於啟用狀態時，將系統鼠標平滑接棒定位到目標錨點（與假鼠標尖端完全重合）。
    func warpRealCursorToSimulatedTip(for target: Target) {
        guard let tipView = tipViews[target]?.view,
              let window = tipView.window,
              window.isKeyWindow,
              NSApp.isActive,
              let primaryScreenHeight = NSScreen.screens.first?.frame.height else {
            return
        }

        let pointInWindow = tipView.convert(
            NSPoint(x: tipView.bounds.midX, y: tipView.bounds.midY),
            to: nil
        )
        let pointOnScreen = window.convertPoint(toScreen: pointInWindow)
        let quartzPoint = CGPoint(x: pointOnScreen.x, y: primaryScreenHeight - pointOnScreen.y)
        CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
        CGWarpMouseCursorPosition(quartzPoint)
    }

    enum Target: Hashable {
        case titleTranslateButton
        case closingTranslateButton
        case unit8TranslateButton
        case unit8CriticalWord
        case mainNavVocabRow
        case mainNavArticlesRow
        case unit9TranslateButton
        case unit9FigureWord
        case unit9ExpandRightButton
        case unit10TranslateButton
    }
}

/// 共用模擬鼠標覆蓋層（閱讀舞台按鈕、句中生字、查詞區「多包一字 →」、左側主導覽列共用）：
/// 直接使用 `NSCursor.arrow` 原生圖片與熱點對齊，並透過透明 1×1 AppKit 錨點支援 0px 誤差原位交棒。
struct OnboardingSimulatedCursorOverlay: View {
    let isMounted: Bool
    let hasArrived: Bool
    let isClicking: Bool
    let hasClicked: Bool
    let opacity: Double
    var approachOffset: CGSize = CGSize(width: 48, height: 38)
    let palette: ThemePalette
    let cursorTracker: SimulatedCursorPositionTracker
    let anchorTarget: SimulatedCursorPositionTracker.Target

    var body: some View {
        if isMounted {
            let arrowCursor = NSCursor.arrow
            let cursorSize = arrowCursor.image.size
            let hotSpot = arrowCursor.hotSpot
            // 計算偏移量，使系統原生鼠標圖的熱點（箭頭最尖端）在抵達後精準落在目標正中心 (0, 0)
            let tipAlignX = cursorSize.width / 2.0 - hotSpot.x
            let tipAlignY = cursorSize.height / 2.0 - hotSpot.y

            ZStack(alignment: .center) {
                // 無任何 SwiftUI .offset 的 AppKit 錨點，精準回報按鈕正中心螢幕座標，與箭頭熱點 0px 誤差
                CursorTipAnchorView(tracker: cursorTracker, target: anchorTarget)
                    .frame(width: 1, height: 1)

                // 點擊波紋（從箭頭尖端正中心擴散）
                Circle()
                    .stroke(palette.accent, lineWidth: 2)
                    .frame(width: 24, height: 24)
                    .scaleEffect(isClicking ? 1.55 : (hasClicked ? 1.85 : 0.4))
                    .opacity(isClicking ? 0.85 : 0.0)
                    .animation(.easeOut(duration: 0.34), value: isClicking)
                    .animation(.easeOut(duration: 0.34), value: hasClicked)

                // 直接使用 macOS 系統原生鼠標圖（大小、外觀、使用者輔助放大比例 100% 一致）
                SimulatedMacCursorView(image: arrowCursor.image, size: cursorSize)
                    .scaleEffect(
                        isClicking ? 0.88 : 1.0,
                        anchor: UnitPoint(
                            x: cursorSize.width > 0 ? hotSpot.x / cursorSize.width : 0,
                            y: cursorSize.height > 0 ? hotSpot.y / cursorSize.height : 0
                        )
                    )
                    .offset(
                        x: (hasArrived ? 0 : approachOffset.width) + tipAlignX,
                        y: (hasArrived ? 0 : approachOffset.height) + tipAlignY
                    )
                    .opacity(opacity)
                    .animation(.easeOut(duration: 0.14), value: isClicking)
                    .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.48), value: hasArrived)
                    .animation(.easeOut(duration: 0.20), value: opacity)
            }
            .allowsHitTesting(false)
        }
    }
}

/// 右側真實 Glossa 閱讀舞台：
/// 整合 Phase 4-1（Units 0~6）與 Phase 4-2（Units 7~10）完整聚焦卡片、句下查詞區、三段熟悉度螢光筆、多包一字片語與 AI 語境翻譯展示。
struct OnboardingReaderStageView: View {
    @Bindable var controller: OnboardingController
    let cursorTracker: SimulatedCursorPositionTracker
    let keepTitleCursorForSidebarHandoff: Bool
    var isWindowAttached: Bool = true
    @Namespace private var focusCardNamespace
    @State private var translateBreathPulse: Bool = false
    @State private var isHoveringUnit8NextPrompt: Bool = false

    private var palette: ThemePalette { controller.palette }
    private var baseBodySize: CGFloat { controller.selectedFontSize.bodyFontSize }
    private var focusedIndex: Int? { controller.focusedUnitIndex }

    private var cameraScale: CGFloat {
        if controller.phase == .focusTranslateDemo {
            switch controller.introBeat {
            case .zoomToTitle, .cursorApproaching, .cursorClickingTranslate:
                return 1.07
            case .titleTranslationExpanded:
                return 1.035
            default:
                return 1.0
            }
        }
        return 1.0
    }

    private var cameraOffsetY: CGFloat {
        if controller.phase == .focusTranslateDemo {
            switch controller.introBeat {
            case .zoomToTitle, .cursorApproaching, .cursorClickingTranslate:
                return 28
            case .titleTranslationExpanded:
                return 14
            default:
                return 0
            }
        }
        return 0
    }

    // MARK: - Title Simulated Cursor State (Unit 0)

    private var isTitleTranslateButtonHighlighted: Bool {
        controller.isTitleTranslationVisible
            || controller.introBeat == .cursorClickingTranslate
    }

    private var isTitleSimCursorMounted: Bool {
        if keepTitleCursorForSidebarHandoff {
            return true
        }
        return controller.phase == .focusTranslateDemo && (
            controller.introBeat == .zoomToTitle
                || controller.introBeat == .cursorApproaching
                || controller.introBeat == .cursorClickingTranslate
                || controller.introBeat == .titleTranslationExpanded
                || controller.introBeat == .pullBackToFullPage
        )
    }

    private var hasTitleCursorArrived: Bool {
        keepTitleCursorForSidebarHandoff
            || controller.introBeat == .cursorApproaching
            || controller.introBeat == .cursorClickingTranslate
            || controller.introBeat == .titleTranslationExpanded
            || controller.introBeat == .pullBackToFullPage
    }

    // MARK: - Closing Unit Simulated Cursor State (Unit 6)

    private var isClosingTranslateButtonHighlighted: Bool {
        controller.isClosingTranslationVisible
            || controller.closingBeat == .cursorClickingTranslate
    }

    private var isClosingSimCursorMounted: Bool {
        controller.phase == .closingNoteDemo && (
            controller.closingBeat == .focusedClosingUnit
                || controller.closingBeat == .cursorApproaching
                || controller.closingBeat == .cursorClickingTranslate
                || controller.closingBeat == .translationExpanded
        )
    }

    private var hasClosingCursorArrived: Bool {
        controller.closingBeat == .cursorApproaching
            || controller.closingBeat == .cursorClickingTranslate
            || controller.closingBeat == .translationExpanded
    }

    // MARK: - Phase 4-2 Derived Visual States

    private var isUnit8LookupVisible: Bool {
        controller.phase == .vocabLookupAndLibraryDemo
            && controller.vocabDemoBeat >= .lookupOpened
            && controller.vocabDemoBeat < .returnedToReader
    }

    private var activeUnit8FamiliarityKeycap: Int? {
        guard controller.phase == .vocabLookupAndLibraryDemo else { return nil }
        switch controller.vocabDemoBeat {
        case .familiarityUnknown1, .familiaritySavedAsUnknown:
            return 1
        case .familiarityLearning2:
            return 2
        case .familiarityMastered3:
            return 3
        default:
            return nil
        }
    }

    private var isUnit9LookupVisible: Bool {
        controller.phase == .manualPhraseExpandDemo
            && controller.phraseDemoBeat >= .singleWordLookupOpened
            && controller.phraseDemoBeat < .closingTray
    }

    private var connectedAIOutcome: OnboardingAIConnectionOutcome? {
        if case let .connected(outcome) = controller.aiChoiceResult {
            return outcome
        }
        return nil
    }

    private var isUnit10ContextualLookupVisible: Bool {
        guard connectedAIOutcome != nil else { return false }
        return controller.phase == .aiOutcomeShowcase || controller.phase == .completed
    }

    private var canClickUnit8ToAdvanceFromUnit7: Bool {
        controller.phase == .interactiveTranslatePrompt && controller.isUnit7TranslationVisible
    }

    private struct TrayScrollTrigger: Equatable {
        let unit8Lookup: Bool
        let unit9Lookup: Bool
        let phraseExpanded: Bool
        let unit10Lookup: Bool
        let unit10Translated: Bool
    }

    private var isAwaitingUnit7Translate: Bool {
        controller.phase == .interactiveTranslatePrompt && !controller.isUnit7TranslationVisible
    }

    private var shouldPulseUnit7Translate: Bool {
        isWindowAttached && isAwaitingUnit7Translate
    }

    private var scrollTrayTrigger: TrayScrollTrigger {
        TrayScrollTrigger(
            unit8Lookup: isUnit8LookupVisible,
            unit9Lookup: isUnit9LookupVisible,
            phraseExpanded: controller.isPhraseExpandedToFigureOut,
            unit10Lookup: isUnit10ContextualLookupVisible,
            unit10Translated: controller.unit10DisplayedTranslation != nil
        )
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    titleUnitCard
                        .id(0)

                    firstBodyUnitCard
                        .id(1)

                    thematicBreakDivider

                    authorUnitsSection

                    thematicBreakDivider

                    closingUnitCard
                        .id(6)

                    thematicBreakDivider

                    unit7InteractiveCard
                        .id(7)

                    unit8VocabLookupCard
                        .id(8)

                    unit9PhraseExpandCard
                        .id(9)

                    unit10AIPitchCard
                        .id(10)
                }
                .frame(maxWidth: 960, alignment: .leading)
                .padding(.horizontal, 68)
                .padding(.top, 32)
                .padding(.bottom, 220)
                .frame(maxWidth: .infinity)
                .scaleEffect(cameraScale, anchor: .top)
                .offset(y: cameraOffsetY)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.65), value: cameraScale)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.65), value: cameraOffsetY)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34), value: focusedIndex)
                .animation(.easeOut(duration: 0.22), value: controller.selectedFontSize)
            }
            .onAppear {
                if let current = focusedIndex, current > 0 {
                    DispatchQueue.main.async {
                        proxy.scrollTo(current, anchor: .center)
                    }
                }
            }
            .onChange(of: focusedIndex) { _, newIndex in
                guard let newIndex else { return }
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42)) {
                    proxy.scrollTo(newIndex, anchor: newIndex == 0 ? .top : .center)
                }
            }
            .onChange(of: scrollTrayTrigger) { _, _ in
                guard let current = focusedIndex, current >= 7 else { return }
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.38)) {
                    proxy.scrollTo(current, anchor: .center)
                }
            }
            .task(id: shouldPulseUnit7Translate) {
                syncUnit7TranslatePulse()
            }
        }
        .background(palette.bgCanvas)
    }

    private func syncUnit7TranslatePulse() {
        if shouldPulseUnit7Translate {
            translateBreathPulse = false
            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                translateBreathPulse = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                translateBreathPulse = false
            }
        }
    }

    private func defaultUnfocusedOpacity(for unitId: Int) -> Double {
        if controller.phase == .focusTranslateDemo && controller.introBeat != .pullBackToFullPage {
            return unitId == 1 ? 0.28 : 0.24
        }
        if controller.phase == .speechRateSelection && unitId > 1 {
            return 0.32
        }
        return RichFontMetrics.unfocusedOpacity(for: .paragraph)
    }

    // MARK: - Unit 0: Title Focus Card

    private var titleUnitCard: some View {
        let isFocused = focusedIndex == 0
        let fontSize = RichFontMetrics.fontSize(for: .title, baseBodySize: baseBodySize, isFocused: isFocused)
        let unfocusedOpacity = RichFontMetrics.unfocusedOpacity(for: .title)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                OnboardingTokenizedSentenceView(
                    unit: OnboardingArticleFixture.titleUnit,
                    fontSize: fontSize,
                    fontWeight: .bold,
                    palette: palette
                )
                .opacity(isFocused ? 1.0 : unfocusedOpacity)
                .frame(maxWidth: .infinity, alignment: .leading)

                if isFocused {
                    HStack(spacing: 4) {
                        readerActionPill(
                            systemImage: "character.book.closed",
                            title: "翻譯",
                            isActive: isTitleTranslateButtonHighlighted
                        )
                        .scaleEffect(controller.introBeat == .cursorClickingTranslate ? 0.94 : 1.0)
                        .animation(.easeOut(duration: 0.14), value: controller.introBeat)
                        .overlay(alignment: .center) {
                            OnboardingSimulatedCursorOverlay(
                                isMounted: isTitleSimCursorMounted,
                                hasArrived: hasTitleCursorArrived,
                                isClicking: controller.introBeat == .cursorClickingTranslate,
                                hasClicked: controller.introBeat == .titleTranslationExpanded || controller.introBeat == .pullBackToFullPage,
                                opacity: hasTitleCursorArrived ? 1.0 : 0.0,
                                palette: palette,
                                cursorTracker: cursorTracker,
                                anchorTarget: .titleTranslateButton
                            )
                        }

                        readerActionPill(
                            systemImage: "speaker.wave.2",
                            title: "朗讀",
                            isActive: false
                        )
                    }
                    .padding(.top, 6)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
                }
            }

            if controller.isTitleTranslationVisible {
                realStyleTranslationBlock(
                    text: OnboardingArticleFixture.titleTranslationZh,
                    isFocused: isFocused
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, isFocused ? 24 : 18)
        .padding(.vertical, isFocused ? 20 : 8)
        .background {
            if isFocused {
                focusCardSurface
            }
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34), value: isFocused)
        .animation(.easeOut(duration: 0.24), value: controller.isTitleTranslationVisible)
    }

    // MARK: - Unit 1: First Body Sentence (Speech Rate Audition Focus Card)

    private var firstBodyUnitCard: some View {
        let isFocused = focusedIndex == 1
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: baseBodySize, isFocused: isFocused)

        return HStack(alignment: .top, spacing: 14) {
            OnboardingTokenizedSentenceView(
                unit: OnboardingArticleFixture.firstBodyUnit,
                fontSize: fontSize,
                fontWeight: .regular,
                palette: palette
            )
            .opacity(isFocused ? 1.0 : defaultUnfocusedOpacity(for: 1))
            .frame(maxWidth: .infinity, alignment: .leading)

            if isFocused {
                HStack(spacing: 4) {
                    readerActionPill(
                        systemImage: "character.book.closed",
                        title: "翻譯",
                        isActive: false
                    )

                    Button {
                        controller.toggleSpeechAudition()
                    } label: {
                        readerActionPill(
                            systemImage: controller.isSpeaking ? "speaker.wave.2.fill" : "speaker.wave.2",
                            title: "朗讀",
                            isActive: controller.isSpeaking
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .pointingHandHover()
                    .help("朗讀此句 (R)")
                }
                .padding(.top, 3)
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
            }
        }
        .padding(.horizontal, isFocused ? 24 : 18)
        .padding(.vertical, isFocused ? 20 : 8)
        .background {
            if isFocused {
                focusCardSurface
            }
        }
        .padding(.top, 22)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34), value: isFocused)
    }

    // MARK: - Units 2~5: Author's Note

    private var authorUnitsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(OnboardingArticleFixture.authorUnits) { unit in
                authorUnitRow(unit: unit)
                    .id(unit.id)
            }
        }
    }

    private var thematicBreakDivider: some View {
        let opacity: Double = (controller.phase == .focusTranslateDemo && controller.introBeat != .pullBackToFullPage)
            ? 0.35
            : 1.0
        return Divider()
            .overlay(palette.borderStrong)
            .padding(.horizontal, 18)
            .padding(.vertical, 22)
            .opacity(opacity)
    }

    private func authorUnitRow(unit: OnboardingUnit) -> some View {
        let isFocused = focusedIndex == unit.id
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: baseBodySize, isFocused: isFocused)

        return HStack(alignment: .top, spacing: 14) {
            OnboardingTokenizedSentenceView(
                unit: unit,
                fontSize: fontSize,
                fontWeight: .regular,
                palette: palette
            )
            .opacity(isFocused ? 1.0 : defaultUnfocusedOpacity(for: unit.id))
            .frame(maxWidth: .infinity, alignment: .leading)

            if isFocused {
                HStack(spacing: 4) {
                    readerActionPill(systemImage: "character.book.closed", title: "翻譯", isActive: false)
                    readerActionPill(systemImage: "speaker.wave.2", title: "朗讀", isActive: false)
                }
                .padding(.top, 3)
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
            }
        }
        .padding(.horizontal, isFocused ? 24 : 18)
        .padding(.vertical, isFocused ? 20 : 8)
        .background {
            if isFocused {
                focusCardSurface
            }
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.30), value: isFocused)
    }

    // MARK: - Unit 6: Closing Settings Reminder Sentence

    private var closingUnitCard: some View {
        let isFocused = focusedIndex == 6
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: baseBodySize, isFocused: isFocused)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                OnboardingTokenizedSentenceView(
                    unit: OnboardingArticleFixture.closingUnit,
                    fontSize: fontSize,
                    fontWeight: .regular,
                    palette: palette
                )
                .opacity(isFocused ? 1.0 : defaultUnfocusedOpacity(for: 6))
                .frame(maxWidth: .infinity, alignment: .leading)

                if isFocused {
                    HStack(spacing: 4) {
                        readerActionPill(
                            systemImage: "character.book.closed",
                            title: "翻譯",
                            isActive: isClosingTranslateButtonHighlighted
                        )
                        .scaleEffect(controller.closingBeat == .cursorClickingTranslate ? 0.94 : 1.0)
                        .animation(.easeOut(duration: 0.14), value: controller.closingBeat)
                        .overlay(alignment: .center) {
                            OnboardingSimulatedCursorOverlay(
                                isMounted: isClosingSimCursorMounted,
                                hasArrived: hasClosingCursorArrived,
                                isClicking: controller.closingBeat == .cursorClickingTranslate,
                                hasClicked: controller.closingBeat == .translationExpanded,
                                opacity: hasClosingCursorArrived ? 1.0 : 0.0,
                                palette: palette,
                                cursorTracker: cursorTracker,
                                anchorTarget: .closingTranslateButton
                            )
                        }

                        readerActionPill(
                            systemImage: "speaker.wave.2",
                            title: "朗讀",
                            isActive: false
                        )
                    }
                    .padding(.top, 3)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
                }
            }

            if controller.isClosingTranslationVisible {
                realStyleTranslationBlock(
                    text: OnboardingArticleFixture.closingSentenceTranslationZh,
                    isFocused: isFocused
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, isFocused ? 24 : 18)
        .padding(.vertical, isFocused ? 20 : 8)
        .background {
            if isFocused {
                focusCardSurface
            }
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34), value: isFocused)
        .animation(.easeOut(duration: 0.24), value: controller.isClosingTranslationVisible)
    }

    // MARK: - Unit 7 (Phase 4-2 #1): Interactive Translate (T), Speech Hint (R), Next Sentence (↓)

    private var unit7InteractiveCard: some View {
        let isFocused = focusedIndex == 7
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: baseBodySize, isFocused: isFocused)
        let awaitingTranslate = isFocused && isAwaitingUnit7Translate

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                OnboardingTokenizedSentenceView(
                    unit: OnboardingArticleFixture.unit7,
                    fontSize: fontSize,
                    fontWeight: .regular,
                    palette: palette
                )
                .opacity(isFocused ? 1.0 : defaultUnfocusedOpacity(for: 7))
                .frame(maxWidth: .infinity, alignment: .leading)

                if isFocused {
                    HStack(spacing: 6) {
                        Button {
                            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.26)) {
                                controller.triggerInteractiveUnit7Translation()
                            }
                        } label: {
                            HStack(spacing: 5) {
                                readerActionPill(
                                    systemImage: "character.book.closed",
                                    title: "翻譯",
                                    isActive: controller.isUnit7TranslationVisible || awaitingTranslate
                                )
                                if awaitingTranslate {
                                    OnboardingKeycapBadge(label: "T", isHighlighted: true, palette: palette)
                                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                                }
                            }
                            .padding(.trailing, awaitingTranslate ? 5 : 0)
                            .background {
                                if awaitingTranslate {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(palette.accentSoft.opacity(translateBreathPulse ? 0.85 : 0.45))
                                }
                            }
                            .overlay {
                                if awaitingTranslate {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(
                                            palette.accent.opacity(translateBreathPulse ? 0.92 : 0.36),
                                            lineWidth: translateBreathPulse ? 2.0 : 1.2
                                        )
                                        .scaleEffect(translateBreathPulse ? 1.06 : 1.0)
                                }
                            }
                            .shadow(
                                color: awaitingTranslate ? palette.accent.opacity(translateBreathPulse ? 0.32 : 0.08) : Color.clear,
                                radius: translateBreathPulse ? 10 : 3,
                                x: 0,
                                y: 0
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .pointingHandHover()
                        .help("翻譯此句 (T)")

                        Button {
                            controller.toggleInteractiveUnit7Speech()
                        } label: {
                            readerActionPill(
                                systemImage: controller.isSpeaking ? "speaker.wave.2.fill" : "speaker.wave.2",
                                title: "朗讀",
                                isActive: controller.isSpeaking
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .pointingHandHover()
                        .help("朗讀此句 (R)")
                    }
                    .padding(.top, 3)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
                }
            }

            if awaitingTranslate {
                HStack(spacing: 8) {
                    OnboardingKeycapBadge(label: "T", caption: "親手點右側「翻譯」或按 T 鍵展開中文", isHighlighted: true, palette: palette)
                    Spacer(minLength: 0)
                }
                .padding(.top, 12)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if controller.isUnit7TranslationVisible {
                realStyleTranslationBlock(
                    text: OnboardingPhase42Fixtures.unit7Zh,
                    isFocused: isFocused
                )
                .transition(.opacity.combined(with: .move(edge: .top)))

                if isFocused {
                    HStack(spacing: 12) {
                        Button {
                            controller.toggleInteractiveUnit7Speech()
                        } label: {
                            OnboardingKeycapBadge(
                                label: "R",
                                caption: controller.isSpeaking ? "停止朗讀" : "朗讀此句",
                                isHighlighted: controller.isSpeaking,
                                palette: palette
                            )
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(palette.bgSurfaceSoft, in: Capsule())
                            .overlay(Capsule().stroke(palette.borderHairline, lineWidth: 1))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .pointingHandHover()

                        Spacer(minLength: 8)

                        Button {
                            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36)) {
                                controller.advanceFromInteractiveUnit7ToUnit8()
                            }
                        } label: {
                            HStack(spacing: 7) {
                                OnboardingKeycapBadge(label: "↓", isHighlighted: true, palette: palette)
                                Text("按 ↓ 或點下一句繼續")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(palette.accentSoft, in: Capsule())
                            .overlay(Capsule().stroke(palette.accent.opacity(0.35), lineWidth: 1))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .pointingHandHover()
                    }
                    .padding(.top, 12)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
        }
        .padding(.horizontal, isFocused ? 24 : 18)
        .padding(.vertical, isFocused ? 20 : 8)
        .background {
            if isFocused {
                focusCardSurface
            }
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34), value: isFocused)
        .animation(.easeOut(duration: 0.24), value: controller.isUnit7TranslationVisible)
    }

    // MARK: - Unit 8 (Phase 4-2 #2): Word Lookup, 1/2/3 Familiarity & Vocab Library

    private var unit8CriticalHighlightStyle: HighlightStyle {
        switch controller.criticalFamiliarity {
        case .unknown: return .unknown
        case .learning: return .learning
        case .mastered: return .mastered
        case nil: return .none
        }
    }

    private var unit8SelectedTerms: Set<String> {
        guard controller.phase == .vocabLookupAndLibraryDemo else { return [] }
        if controller.vocabDemoBeat >= .cursorClickingWord && controller.vocabDemoBeat < .returnedToReader {
            return ["critical"]
        }
        return []
    }

    private var isUnit8TranslateCursorMounted: Bool {
        controller.phase == .vocabLookupAndLibraryDemo && controller.vocabDemoBeat <= .translationExpanded
    }

    private var isUnit8WordCursorMounted: Bool {
        controller.phase == .vocabLookupAndLibraryDemo
            && controller.vocabDemoBeat >= .translationExpanded
            && controller.vocabDemoBeat <= .lookupOpened
    }

    private var unit8VocabLookupCard: some View {
        let isFocused = focusedIndex == 8
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: baseBodySize, isFocused: isFocused)
        let beat = controller.vocabDemoBeat
        let isTranslateActive = controller.isUnit8TranslationVisible
            || (controller.phase == .vocabLookupAndLibraryDemo && beat == .cursorClickingTranslate)
        let clickableToAdvance = canClickUnit8ToAdvanceFromUnit7

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                OnboardingTokenizedSentenceView(
                    unit: OnboardingArticleFixture.unit8,
                    fontSize: fontSize,
                    fontWeight: .regular,
                    palette: palette,
                    dynamicHighlightOverrides: unit8CriticalHighlightStyle == .none ? [:] : ["critical": unit8CriticalHighlightStyle],
                    selectedTerms: unit8SelectedTerms,
                    cursorOverlayTerm: "critical"
                ) {
                    OnboardingSimulatedCursorOverlay(
                        isMounted: isUnit8WordCursorMounted,
                        hasArrived: beat >= .cursorApproachingWord,
                        isClicking: beat == .cursorClickingWord,
                        hasClicked: beat >= .lookupOpened,
                        opacity: (beat == .cursorApproachingWord || beat == .cursorClickingWord || beat == .lookupOpened) ? 1.0 : 0.0,
                        approachOffset: CGSize(width: 56, height: 34),
                        palette: palette,
                        cursorTracker: cursorTracker,
                        anchorTarget: .unit8CriticalWord
                    )
                }
                .opacity(isFocused ? 1.0 : (clickableToAdvance && isHoveringUnit8NextPrompt ? 0.85 : defaultUnfocusedOpacity(for: 8)))
                .frame(maxWidth: .infinity, alignment: .leading)

                if isFocused {
                    HStack(spacing: 4) {
                        readerActionPill(
                            systemImage: "character.book.closed",
                            title: "翻譯",
                            isActive: isTranslateActive
                        )
                        .scaleEffect(controller.phase == .vocabLookupAndLibraryDemo && beat == .cursorClickingTranslate ? 0.94 : 1.0)
                        .animation(.easeOut(duration: 0.14), value: beat)
                        .overlay(alignment: .center) {
                            OnboardingSimulatedCursorOverlay(
                                isMounted: isUnit8TranslateCursorMounted,
                                hasArrived: beat >= .cursorApproachingTranslate,
                                isClicking: beat == .cursorClickingTranslate,
                                hasClicked: beat >= .translationExpanded,
                                opacity: (beat >= .cursorApproachingTranslate && beat <= .translationExpanded) ? 1.0 : 0.0,
                                palette: palette,
                                cursorTracker: cursorTracker,
                                anchorTarget: .unit8TranslateButton
                            )
                        }

                        readerActionPill(
                            systemImage: "speaker.wave.2",
                            title: "朗讀",
                            isActive: false
                        )
                    }
                    .padding(.top, 3)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
                }
            }

            if controller.isUnit8TranslationVisible {
                realStyleTranslationBlock(
                    text: OnboardingPhase42Fixtures.unit8Zh,
                    isFocused: isFocused
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if isUnit8LookupVisible {
                OnboardingInlineLookupTrayView(
                    spec: OnboardingPhase42Fixtures.criticalLookupSpec,
                    familiarity: controller.criticalFamiliarity,
                    showFamiliarityControl: true,
                    activeFamiliarityKeycap: activeUnit8FamiliarityKeycap,
                    palette: palette
                )
                .padding(.top, 14)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, isFocused ? 24 : 18)
        .padding(.vertical, isFocused ? 20 : 8)
        .background {
            if isFocused {
                focusCardSurface
            } else if clickableToAdvance && isHoveringUnit8NextPrompt {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(palette.bgHover.opacity(0.65))
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            isHoveringUnit8NextPrompt = clickableToAdvance && hovering
        }
        .onTapGesture {
            if clickableToAdvance {
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36)) {
                    controller.advanceFromInteractiveUnit7ToUnit8()
                }
            }
        }
        .padding(.top, 8)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34), value: isFocused)
        .animation(.easeOut(duration: 0.24), value: controller.isUnit8TranslationVisible)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.28), value: isUnit8LookupVisible)
        .animation(.easeOut(duration: 0.22), value: controller.criticalFamiliarity)
    }

    // MARK: - Unit 9 (Phase 4-2 #3): Manual "多包一字" Phrase Expansion (figure -> figure out)

    private var unit9SelectedSequence: [String] {
        guard controller.phase == .manualPhraseExpandDemo else { return [] }
        let beat = controller.phraseDemoBeat
        if beat >= .phraseExpanded && beat < .closingTray {
            return ["figure", "out"]
        }
        if beat >= .cursorClickingFirstWord && beat < .phraseExpanded {
            return ["figure"]
        }
        return []
    }

    private var unit9AccentSequence: [String] {
        if controller.phase == .manualPhraseExpandDemo && controller.phraseDemoBeat >= .phraseExpanded && controller.phraseDemoBeat < .closingTray {
            return ["figure", "out"]
        }
        return []
    }

    private var isUnit9TranslateCursorMounted: Bool {
        controller.phase == .manualPhraseExpandDemo && controller.phraseDemoBeat <= .translationExpanded
    }

    private var isUnit9WordCursorMounted: Bool {
        controller.phase == .manualPhraseExpandDemo
            && controller.phraseDemoBeat >= .translationExpanded
            && controller.phraseDemoBeat <= .singleWordLookupOpened
    }

    private var isUnit9ExpandCursorMounted: Bool {
        controller.phase == .manualPhraseExpandDemo
            && controller.phraseDemoBeat >= .singleWordLookupOpened
            && controller.phraseDemoBeat <= .cursorClickingExpandRight
    }

    private var unit9PhraseExpandCard: some View {
        let isFocused = focusedIndex == 9
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: baseBodySize, isFocused: isFocused)
        let beat = controller.phraseDemoBeat
        let isTranslateActive = controller.isUnit9TranslationVisible
            || (controller.phase == .manualPhraseExpandDemo && beat == .cursorClickingTranslate)
        let activeSpec = controller.isPhraseExpandedToFigureOut
            ? OnboardingPhase42Fixtures.figureOutPhraseLookupSpec
            : OnboardingPhase42Fixtures.figureSingleWordLookupSpec
        let showArrowKeycaps = controller.phase == .manualPhraseExpandDemo
            && beat >= .cursorApproachingExpandRight
            && beat <= .phraseExpanded
        let isExpandRightHighlighted = controller.phase == .manualPhraseExpandDemo
            && (beat == .cursorApproachingExpandRight || beat == .cursorClickingExpandRight)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                OnboardingTokenizedSentenceView(
                    unit: OnboardingArticleFixture.unit9,
                    fontSize: fontSize,
                    fontWeight: .regular,
                    palette: palette,
                    selectedPhraseSequence: unit9SelectedSequence,
                    accentPhraseSequence: unit9AccentSequence,
                    cursorOverlayTerm: "figure"
                ) {
                    OnboardingSimulatedCursorOverlay(
                        isMounted: isUnit9WordCursorMounted,
                        hasArrived: beat >= .cursorApproachingFirstWord,
                        isClicking: beat == .cursorClickingFirstWord,
                        hasClicked: beat >= .singleWordLookupOpened,
                        opacity: (beat == .cursorApproachingFirstWord || beat == .cursorClickingFirstWord) ? 1.0 : 0.0,
                        approachOffset: CGSize(width: 54, height: 32),
                        palette: palette,
                        cursorTracker: cursorTracker,
                        anchorTarget: .unit9FigureWord
                    )
                }
                .opacity(isFocused ? 1.0 : defaultUnfocusedOpacity(for: 9))
                .frame(maxWidth: .infinity, alignment: .leading)

                if isFocused {
                    HStack(spacing: 4) {
                        readerActionPill(
                            systemImage: "character.book.closed",
                            title: "翻譯",
                            isActive: isTranslateActive
                        )
                        .scaleEffect(controller.phase == .manualPhraseExpandDemo && beat == .cursorClickingTranslate ? 0.94 : 1.0)
                        .animation(.easeOut(duration: 0.14), value: beat)
                        .overlay(alignment: .center) {
                            OnboardingSimulatedCursorOverlay(
                                isMounted: isUnit9TranslateCursorMounted,
                                hasArrived: beat >= .cursorApproachingTranslate,
                                isClicking: beat == .cursorClickingTranslate,
                                hasClicked: beat >= .translationExpanded,
                                opacity: (beat >= .cursorApproachingTranslate && beat <= .translationExpanded) ? 1.0 : 0.0,
                                palette: palette,
                                cursorTracker: cursorTracker,
                                anchorTarget: .unit9TranslateButton
                            )
                        }

                        readerActionPill(
                            systemImage: "speaker.wave.2",
                            title: "朗讀",
                            isActive: false
                        )
                    }
                    .padding(.top, 3)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
                }
            }

            if controller.isUnit9TranslationVisible {
                realStyleTranslationBlock(
                    text: OnboardingPhase42Fixtures.unit9Zh,
                    isFocused: isFocused
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if isUnit9LookupVisible {
                OnboardingInlineLookupTrayView(
                    spec: activeSpec,
                    familiarity: nil,
                    showFamiliarityControl: false,
                    showArrowKeycapsHint: showArrowKeycaps,
                    isExpandRightHighlighted: isExpandRightHighlighted,
                    palette: palette
                ) {
                    OnboardingSimulatedCursorOverlay(
                        isMounted: isUnit9ExpandCursorMounted,
                        hasArrived: beat >= .cursorApproachingExpandRight,
                        isClicking: beat == .cursorClickingExpandRight,
                        hasClicked: beat >= .phraseExpanded,
                        opacity: (beat == .cursorApproachingExpandRight || beat == .cursorClickingExpandRight) ? 1.0 : 0.0,
                        approachOffset: CGSize(width: 42, height: 32),
                        palette: palette,
                        cursorTracker: cursorTracker,
                        anchorTarget: .unit9ExpandRightButton
                    )
                }
                .padding(.top, 14)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, isFocused ? 24 : 18)
        .padding(.vertical, isFocused ? 20 : 8)
        .background {
            if isFocused {
                focusCardSurface
            }
        }
        .padding(.top, 8)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34), value: isFocused)
        .animation(.easeOut(duration: 0.24), value: controller.isUnit9TranslationVisible)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.28), value: isUnit9LookupVisible)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24), value: controller.isPhraseExpandedToFigureOut)
    }

    // MARK: - Unit 10 (Phase 4-2 #4): Offline Blunder -> AI Contextual Upgrade or Warm Offline Reassurance

    private var isUnit10TranslateCursorMounted: Bool {
        controller.phase == .aiTranslationPitchDemo && !controller.isAIPitchSheetPresented
    }

    private var unit10AccentSequence: [String] {
        isUnit10ContextualLookupVisible ? ["between", "the", "lines"] : []
    }

    private var unit10AIPitchCard: some View {
        let isFocused = focusedIndex == 10
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: baseBodySize, isFocused: isFocused)
        let beat = controller.aiPitchBeat
        let isTranslateActive = controller.unit10DisplayedTranslation != nil
            || (controller.phase == .aiTranslationPitchDemo && beat == .cursorClickingTranslate)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                OnboardingTokenizedSentenceView(
                    unit: OnboardingArticleFixture.unit10,
                    fontSize: fontSize,
                    fontWeight: .regular,
                    palette: palette,
                    accentPhraseSequence: unit10AccentSequence
                )
                .opacity(isFocused ? 1.0 : defaultUnfocusedOpacity(for: 10))
                .frame(maxWidth: .infinity, alignment: .leading)

                if isFocused {
                    HStack(spacing: 4) {
                        readerActionPill(
                            systemImage: "character.book.closed",
                            title: "翻譯",
                            isActive: isTranslateActive
                        )
                        .scaleEffect(controller.phase == .aiTranslationPitchDemo && beat == .cursorClickingTranslate ? 0.94 : 1.0)
                        .animation(.easeOut(duration: 0.14), value: beat)
                        .overlay(alignment: .center) {
                            OnboardingSimulatedCursorOverlay(
                                isMounted: isUnit10TranslateCursorMounted,
                                hasArrived: beat >= .cursorApproachingTranslate,
                                isClicking: beat == .cursorClickingTranslate,
                                hasClicked: beat >= .offlineBlunderRevealed,
                                opacity: beat >= .cursorApproachingTranslate ? 1.0 : 0.0,
                                palette: palette,
                                cursorTracker: cursorTracker,
                                anchorTarget: .unit10TranslateButton
                            )
                        }

                        readerActionPill(
                            systemImage: "speaker.wave.2",
                            title: "朗讀",
                            isActive: false
                        )
                    }
                    .padding(.top, 3)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
                }
            }

            if let displayedText = controller.unit10DisplayedTranslation {
                unit10TranslationSection(text: displayedText, isFocused: isFocused)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if controller.phase == .aiTranslationPitchDemo && beat >= .pitchPromptVisible {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.accent)
                    Text(OnboardingPhase42Fixtures.unit10PitchPrompt)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(palette.accent.opacity(0.32), lineWidth: 1)
                )
                .padding(.top, 12)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if let outcome = connectedAIOutcome, isUnit10ContextualLookupVisible {
                OnboardingInlineLookupTrayView(
                    spec: OnboardingPhase42Fixtures.contextualBetweenTheLinesSpec(modelId: outcome.primaryModelId),
                    familiarity: nil,
                    showFamiliarityControl: false,
                    palette: palette
                )
                .padding(.top, 14)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, isFocused ? 24 : 18)
        .padding(.vertical, isFocused ? 20 : 8)
        .background {
            if isFocused {
                focusCardSurface
            }
        }
        .padding(.top, 8)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34), value: isFocused)
        .animation(.easeOut(duration: 0.26), value: controller.unit10DisplayedTranslation)
        .animation(.easeOut(duration: 0.24), value: controller.aiPitchBeat)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.30), value: isUnit10ContextualLookupVisible)
    }

    @ViewBuilder
    private func unit10TranslationSection(text: String, isFocused: Bool) -> some View {
        let transSize = isFocused ? max(15, baseBodySize * 0.80) : max(13, baseBodySize * 0.68)

        VStack(alignment: .leading, spacing: 8) {
            if isFocused {
                Divider()
                    .overlay(palette.borderHairline)
                    .padding(.top, 12)
                    .padding(.bottom, 2)
            }

            if controller.isUnit10BlunderStyle {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.hlLearningDot)
                        Text("離線直譯 · 缺少上下文")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(palette.hlLearningInk)
                    }

                    Text(text)
                        .font(.system(size: transSize, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(palette.hlLearningBg.opacity(0.65), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(palette.hlLearningDot.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                )
            } else if let outcome = connectedAIOutcome {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.accent)
                        Text("AI 語境翻譯 · \(outcome.primaryModelId)")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(palette.accent)
                    }

                    Text(text)
                        .font(.system(size: transSize, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if controller.aiChoiceResult == .declinedOffline {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.hlMasteredDot)
                        .padding(.top, 2)

                    Text(text)
                        .font(.system(size: max(14, transSize - 0.5), weight: .medium))
                        .foregroundStyle(palette.inkSecondary)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            } else {
                Text(text)
                    .font(.system(size: transSize))
                    .foregroundStyle(palette.inkSecondary)
                    .lineSpacing(4)
                    .opacity(isFocused ? 1.0 : 0.46)
                    .padding(.top, isFocused ? 2 : 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Shared Real-App Building Blocks

    private func readerActionPill(systemImage: String, title: String, isActive: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
        }
        .foregroundStyle(isActive ? palette.accent : palette.inkMuted)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            isActive ? palette.accentSoft : palette.bgHover,
            in: RoundedRectangle(cornerRadius: 7)
        )
    }

    /// 對齊真實主 App：白底卡片內以水平細線分隔，下方直接呈現中文譯文（不含模型標籤）。
    private func realStyleTranslationBlock(text: String, isFocused: Bool) -> some View {
        let transSize = isFocused ? max(15, baseBodySize * 0.80) : max(13, baseBodySize * 0.68)

        return VStack(alignment: .leading, spacing: 6) {
            if isFocused {
                Divider()
                    .overlay(palette.borderHairline)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
            }

            Text(text)
                .font(.system(size: transSize))
                .foregroundStyle(palette.inkSecondary)
                .lineSpacing(4)
                .opacity(isFocused ? 1.0 : 0.46)
                .padding(.top, isFocused ? 2 : 5)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var focusCardSurface: some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(palette.bgSurface)
            .shadow(color: palette.cardShadow, radius: 14, x: 0, y: 4)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .matchedGeometryEffect(id: "onboardingFocusCardSurface", in: focusCardNamespace)
    }
}

/// 釘在假鼠標箭頭尖端的透明 1×1 NSView，讓系統在交棒給真實鼠標時能讀到精準螢幕座標。
private struct CursorTipAnchorView: NSViewRepresentable {
    let tracker: SimulatedCursorPositionTracker
    let target: SimulatedCursorPositionTracker.Target

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        tracker.register(tipView: view, for: target)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        tracker.register(tipView: nsView, for: target)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: ()) {
        // weak reference cleans up automatically
    }
}

/// 直接複用真實主 App 的 `WordTokenView`、`TokenCluster` 與 `WrappingFlowLayout`，
/// 支援靜態螢光筆／專有名詞虛線、動態熟悉度覆寫、片語多字選取框以及精準掛載在目標單字正中心的模擬鼠標圖層。
private struct OnboardingTokenizedSentenceView<CursorOverlay: View>: View {
    let unit: OnboardingUnit
    let fontSize: CGFloat
    let fontWeight: Font.Weight
    let palette: ThemePalette
    let dynamicHighlightOverrides: [String: HighlightStyle]
    let selectedTerms: Set<String>
    let selectedPhraseSequence: [String]
    let accentPhraseSequence: [String]
    let cursorOverlayTerm: String?
    private let tokenCursorOverlay: () -> CursorOverlay

    init(
        unit: OnboardingUnit,
        fontSize: CGFloat,
        fontWeight: Font.Weight,
        palette: ThemePalette,
        dynamicHighlightOverrides: [String: HighlightStyle] = [:],
        selectedTerms: Set<String> = [],
        selectedPhraseSequence: [String] = [],
        accentPhraseSequence: [String] = [],
        cursorOverlayTerm: String? = nil,
        @ViewBuilder tokenCursorOverlay: @escaping () -> CursorOverlay
    ) {
        self.unit = unit
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.palette = palette
        self.dynamicHighlightOverrides = dynamicHighlightOverrides
        self.selectedTerms = selectedTerms
        self.selectedPhraseSequence = selectedPhraseSequence
        self.accentPhraseSequence = accentPhraseSequence
        self.cursorOverlayTerm = cursorOverlayTerm
        self.tokenCursorOverlay = tokenCursorOverlay
    }

    init(
        unit: OnboardingUnit,
        fontSize: CGFloat,
        fontWeight: Font.Weight,
        palette: ThemePalette,
        dynamicHighlightOverrides: [String: HighlightStyle] = [:],
        selectedTerms: Set<String> = [],
        selectedPhraseSequence: [String] = [],
        accentPhraseSequence: [String] = []
    ) where CursorOverlay == EmptyView {
        self.init(
            unit: unit,
            fontSize: fontSize,
            fontWeight: fontWeight,
            palette: palette,
            dynamicHighlightOverrides: dynamicHighlightOverrides,
            selectedTerms: selectedTerms,
            selectedPhraseSequence: selectedPhraseSequence,
            accentPhraseSequence: accentPhraseSequence,
            cursorOverlayTerm: nil,
            tokenCursorOverlay: { EmptyView() }
        )
    }

    private var tokens: [TextToken] {
        WordTokenizer.tokenize(unit.text)
    }

    private var clusters: [TokenCluster] {
        TokenCluster.build(from: tokens)
    }

    private var textFont: Font {
        .system(size: fontSize, weight: fontWeight, design: .serif)
    }

    private var highlightStyles: [Int: HighlightStyle] {
        var map: [Int: HighlightStyle] = [:]
        for highlight in unit.highlights {
            let target = highlight.term.lowercased()
            let style: HighlightStyle
            switch highlight.kind {
            case .unknown: style = .unknown
            case .learning: style = .learning
            case .properNoun: style = .properNoun
            }
            for token in tokens where token.isWord && token.text.lowercased() == target {
                map[token.id] = style
            }
        }
        if !dynamicHighlightOverrides.isEmpty {
            for (term, style) in dynamicHighlightOverrides {
                let lowered = term.lowercased()
                for token in tokens where token.isWord && token.text.lowercased() == lowered {
                    map[token.id] = style
                }
            }
        }
        return map
    }

    private func contiguousWordTokenIds(matching sequence: [String]) -> Set<Int> {
        let targets = sequence.map { $0.lowercased() }
        guard !targets.isEmpty else { return [] }
        let wordTokens = tokens.filter(\.isWord)
        guard wordTokens.count >= targets.count else { return [] }
        for startIndex in 0...(wordTokens.count - targets.count) {
            var matched = true
            for offset in 0..<targets.count {
                if wordTokens[startIndex + offset].text.lowercased() != targets[offset] {
                    matched = false
                    break
                }
            }
            if matched {
                return Set(wordTokens[startIndex..<(startIndex + targets.count)].map(\.id))
            }
        }
        return []
    }

    private var selectedTokenIds: Set<Int> {
        var ids = contiguousWordTokenIds(matching: selectedPhraseSequence)
        if !selectedTerms.isEmpty {
            let loweredSet = Set(selectedTerms.map { $0.lowercased() })
            ids.formUnion(tokens.filter { $0.isWord && loweredSet.contains($0.text.lowercased()) }.map(\.id))
        }
        return ids
    }

    private var accentTokenIds: Set<Int> {
        contiguousWordTokenIds(matching: accentPhraseSequence)
    }

    private var cursorTargetTokenId: Int? {
        guard let term = cursorOverlayTerm?.lowercased() else { return nil }
        return tokens.first(where: { $0.isWord && $0.text.lowercased() == term })?.id
    }

    var body: some View {
        let styles = highlightStyles
        let selectedIds = selectedTokenIds
        let accentIds = accentTokenIds
        let cursorTokenId = cursorTargetTokenId

        WrappingFlowLayout(
            horizontalSpacing: max(4, fontSize * 0.27),
            verticalSpacing: fontSize * 0.34
        ) {
            ForEach(clusters) { cluster in
                HStack(spacing: 0) {
                    ForEach(cluster.pieces) { piece in
                        switch piece {
                        case .word(let token):
                            WordTokenView(
                                token: token,
                                style: styles[token.id] ?? .none,
                                isSelected: selectedIds.contains(token.id),
                                isAccentHighlighted: accentIds.contains(token.id),
                                font: textFont,
                                palette: palette,
                                onTap: {}
                            )
                            .overlay(alignment: .center) {
                                if cursorTokenId == token.id {
                                    tokenCursorOverlay()
                                }
                            }
                        case .numeric(let token):
                            Text(token.text)
                                .font(textFont)
                                .foregroundStyle(palette.inkPrimary)
                        case .punctuation(_, let str):
                            Text(str)
                                .font(textFont)
                                .foregroundStyle(palette.inkPrimary)
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// 直接使用 macOS 系統原生箭頭鼠標圖片，確保接棒給真實鼠標時大小與外觀零落差。
private struct SimulatedMacCursorView: View {
    let image: NSImage
    let size: CGSize

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .frame(width: size.width, height: size.height)
    }
}
