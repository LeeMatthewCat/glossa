import AppKit
import CoreGraphics
import SwiftUI
import ReadingCore

/// 追蹤模擬鼠標尖端的實際視窗座標，於動畫結束、恢復真實鼠標當下將系統鼠標精準定位於同一像素，達成無縫接棒。
@MainActor
final class SimulatedCursorPositionTracker {
    private weak var titleCursorTipView: NSView?
    private weak var closingCursorTipView: NSView?

    func register(tipView: NSView?, for target: Target) {
        switch target {
        case .titleTranslateButton:
            titleCursorTipView = tipView
        case .closingTranslateButton:
            closingCursorTipView = tipView
        }
    }

    /// 僅於視窗為前景鍵盤視窗且 App 處於啟用狀態時，將系統鼠標平滑接棒定位到按鈕中心錨點（與假鼠標尖端完全重合）。
    func warpRealCursorToSimulatedTip(for target: Target) {
        let tipView: NSView?
        switch target {
        case .titleTranslateButton: tipView = titleCursorTipView
        case .closingTranslateButton: tipView = closingCursorTipView
        }
        guard let tipView,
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

    enum Target {
        case titleTranslateButton
        case closingTranslateButton
    }
}

/// 右側真實 Glossa 閱讀舞台：
/// 直接對齊主 App（FocusedReaderView）的動態寬度、白底聚焦卡片、翻譯／朗讀按鈕、分隔線譯文區與專有名詞虛線樣式。
struct OnboardingReaderStageView: View {
    @Bindable var controller: OnboardingController
    let cursorTracker: SimulatedCursorPositionTracker
    let keepTitleCursorForSidebarHandoff: Bool
    @Namespace private var focusCardNamespace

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

    // MARK: - Title Simulated Cursor State

    private var isTitleTranslateButtonHighlighted: Bool {
        controller.isTitleTranslationVisible
            || controller.introBeat == .cursorClickingTranslate
    }

    /// 假鼠標從推近標題起一路留到左側選單欄完全滑出到位為止（同步跟著按鈕右移），再無縫接棒給真實鼠標。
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

    private var titleSimCursorOpacity: Double {
        hasTitleCursorArrived ? 1.0 : 0.0
    }

    // MARK: - Closing Unit Simulated Cursor State

    private var isClosingTranslateButtonHighlighted: Bool {
        controller.isClosingTranslationVisible
            || controller.closingBeat == .cursorClickingTranslate
    }

    /// 收尾句假鼠標同樣一路維持顯示到譯文展開完成、無縫交棒給真實鼠標為止。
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

    private var closingSimCursorOpacity: Double {
        hasClosingCursorArrived ? 1.0 : 0.0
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
                }
                .frame(maxWidth: 960, alignment: .leading)
                .padding(.horizontal, 68)
                .padding(.top, 32)
                .padding(.bottom, 140)
                .frame(maxWidth: .infinity)
                .scaleEffect(cameraScale, anchor: .top)
                .offset(y: cameraOffsetY)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.65), value: cameraScale)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.65), value: cameraOffsetY)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34), value: focusedIndex)
                .animation(.easeOut(duration: 0.22), value: controller.selectedFontSize)
            }
            .onChange(of: focusedIndex) { _, newIndex in
                guard let newIndex else { return }
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42)) {
                    proxy.scrollTo(newIndex, anchor: newIndex == 0 ? .top : .center)
                }
            }
        }
        .background(palette.bgCanvas)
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
                            simulatedCursorOverlay(
                                isMounted: isTitleSimCursorMounted,
                                hasArrived: hasTitleCursorArrived,
                                isClicking: controller.introBeat == .cursorClickingTranslate,
                                hasClicked: controller.introBeat == .titleTranslationExpanded || controller.introBeat == .pullBackToFullPage,
                                opacity: titleSimCursorOpacity,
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
        let unfocusedOpacity: Double = controller.phase == .focusTranslateDemo && controller.introBeat != .pullBackToFullPage
            ? 0.28
            : RichFontMetrics.unfocusedOpacity(for: .paragraph)

        return HStack(alignment: .top, spacing: 14) {
            OnboardingTokenizedSentenceView(
                unit: OnboardingArticleFixture.firstBodyUnit,
                fontSize: fontSize,
                fontWeight: .regular,
                palette: palette
            )
            .opacity(isFocused ? 1.0 : unfocusedOpacity)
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

    // MARK: - Units 2~5: Author's Note (White Focus Card Glides Through Here Before Closing Unit)

    private var authorUnitsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(OnboardingArticleFixture.authorUnits) { unit in
                authorUnitRow(unit: unit)
                    .id(unit.id)
            }
        }
    }

    /// 對齊正式版主畫面 Markdown `---`（thematicBreak）橫線分隔樣式。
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
        let unfocusedOpacity: Double = {
            if controller.phase == .focusTranslateDemo && controller.introBeat != .pullBackToFullPage {
                return 0.24
            }
            if controller.phase == .speechRateSelection {
                return 0.32
            }
            return RichFontMetrics.unfocusedOpacity(for: .paragraph)
        }()

        return HStack(alignment: .top, spacing: 14) {
            OnboardingTokenizedSentenceView(
                unit: unit,
                fontSize: fontSize,
                fontWeight: .regular,
                palette: palette
            )
            .opacity(isFocused ? 1.0 : unfocusedOpacity)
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

    // MARK: - Unit 6: Closing Settings Reminder Sentence ("Second thoughts? ...")

    private var closingUnitCard: some View {
        let isFocused = focusedIndex == 6
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: baseBodySize, isFocused: isFocused)
        let unfocusedOpacity: Double = {
            if controller.phase == .focusTranslateDemo && controller.introBeat != .pullBackToFullPage {
                return 0.24
            }
            if controller.phase == .speechRateSelection {
                return 0.32
            }
            return RichFontMetrics.unfocusedOpacity(for: .paragraph)
        }()

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                OnboardingTokenizedSentenceView(
                    unit: OnboardingArticleFixture.closingUnit,
                    fontSize: fontSize,
                    fontWeight: .regular,
                    palette: palette
                )
                .opacity(isFocused ? 1.0 : unfocusedOpacity)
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
                            simulatedCursorOverlay(
                                isMounted: isClosingSimCursorMounted,
                                hasArrived: hasClosingCursorArrived,
                                isClicking: controller.closingBeat == .cursorClickingTranslate,
                                hasClicked: controller.closingBeat == .translationExpanded,
                                opacity: closingSimCursorOpacity,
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

    /// 對齊真實主 App（圖四）：白底卡片內以水平細線分隔，下方直接呈現中文譯文（不含模型標籤）。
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

    @ViewBuilder
    private func simulatedCursorOverlay(
        isMounted: Bool,
        hasArrived: Bool,
        isClicking: Bool,
        hasClicked: Bool,
        opacity: Double,
        anchorTarget: SimulatedCursorPositionTracker.Target
    ) -> some View {
        if isMounted {
            let arrowCursor = NSCursor.arrow
            let cursorSize = arrowCursor.image.size
            let hotSpot = arrowCursor.hotSpot
            // 計算偏移量，使系統原生鼠標圖的熱點（箭頭最尖端）在抵達後精準落在按鈕正中心 (0, 0)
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
                        x: (hasArrived ? 0 : 48) + tipAlignX,
                        y: (hasArrived ? 0 : 38) + tipAlignY
                    )
                    .opacity(opacity)
                    .animation(.easeOut(duration: 0.14), value: isClicking)
                    .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.48), value: hasArrived)
                    .animation(.easeOut(duration: 0.20), value: opacity)
            }
            .allowsHitTesting(false)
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

/// 直接複用真實主 App 的 `InteractiveSentenceTokensView` 與 `WordTokenView`，
/// 確保專有名詞藍色虛線（`DashedUnderlineShape` 1.6pt `[4, 2.5]`）、圓角螢光筆底色與系統襯線字體與主 App 完全一致。
private struct OnboardingTokenizedSentenceView: View {
    let unit: OnboardingUnit
    let fontSize: CGFloat
    let fontWeight: Font.Weight
    let palette: ThemePalette

    private var tokens: [TextToken] {
        WordTokenizer.tokenize(unit.text)
    }

    private var clusters: [TokenCluster] {
        TokenCluster.build(from: tokens)
    }

    private var highlightStyles: [Int: HighlightStyle] {
        guard !unit.highlights.isEmpty else { return [:] }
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
        return map
    }

    var body: some View {
        InteractiveSentenceTokensView(
            clusters: clusters,
            highlightStyles: highlightStyles,
            selectedTokenIds: [],
            fontSize: fontSize,
            fontWeight: fontWeight,
            isSerif: true,
            palette: palette,
            onTapWord: { _ in }
        )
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
