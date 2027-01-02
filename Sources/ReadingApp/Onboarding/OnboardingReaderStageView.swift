import AppKit
import CoreGraphics
import ReadingCore
import SwiftUI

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
            if tipViews[target]?.view === tipView { return }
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
        NSCursor.arrow.set()
    }

    enum Target: Hashable {
        case titleTranslateButton
        case closingTranslateButton
        case unit8TranslateButton
        case unit8CriticalWord
        case unit8AddVocabButton
        case unit9TranslateButton
        case unit9FigureWord
        case unit10TranslateButton
        case unit11TranslateButton
        case unit11ProperNounWord
        case unit12TranslateButton
        case unit12PronounWord
    }
}

/// 共用模擬鼠標覆蓋層（閱讀舞台按鈕、句中生字、查詞區「多包一字 →」、左側主導覽列共用）：
/// 直接使用 `NSCursor.arrow` 原生圖片與熱點對齊，並透過透明 1×1 AppKit 錨點支援 0px 誤差原位交棒。
struct OnboardingSimulatedCursorOverlay: View {
    @Environment(\.interfaceScale) private var uiScale

    let isMounted: Bool
    let hasArrived: Bool
    let isClicking: Bool
    let hasClicked: Bool
    let opacity: Double
    var approachOffset: CGSize = CGSize(width: 48, height: 38)
    let palette: ThemePalette
    let cursorTracker: SimulatedCursorPositionTracker
    let anchorTarget: SimulatedCursorPositionTracker.Target

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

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
                    .frame(width: s.pt(24), height: s.pt(24))
                    .scaleEffect(isClicking ? 1.55 : (hasClicked ? 1.85 : 0.4))
                    .opacity(isClicking ? 0.85 : 0.0)
                    .animation(.easeOut(duration: 0.34), value: isClicking)
                    .animation(.easeOut(duration: 0.34), value: hasClicked)

                // 直接使用 macOS 系統原生鼠標圖（大小、外觀、使用者輔助放大比例 100% 一致）
                Image(nsImage: arrowCursor.image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: cursorSize.width, height: cursorSize.height)
                    .scaleEffect(
                        isClicking ? 0.88 : 1.0,
                        anchor: UnitPoint(
                            x: cursorSize.width > 0 ? hotSpot.x / cursorSize.width : 0,
                            y: cursorSize.height > 0 ? hotSpot.y / cursorSize.height : 0
                        )
                    )
                    .offset(
                        x: (hasArrived ? 0 : s.pt(approachOffset.width)) + tipAlignX,
                        y: (hasArrived ? 0 : s.pt(approachOffset.height)) + tipAlignY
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

enum OnboardingUnit12LayoutSection: Hashable, Sendable {
    case sentence
    case translation
    case tray
}

struct OnboardingUnit12SectionFramesPreferenceKey: PreferenceKey {
    static var defaultValue: [OnboardingUnit12LayoutSection: CGRect] { [:] }

    static func reduce(value: inout [OnboardingUnit12LayoutSection: CGRect], nextValue: () -> [OnboardingUnit12LayoutSection: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// 右側真實 Glossa 閱讀舞台：
/// 整合 Phase 4-1（Units 0~6）、Phase 4-2（Units 7~10）與 Phase 4-3（Units 11~12 專有名詞辨識與跨句指代釐清）。
/// 各句卡片皆拆分為獨立子視圖，藉由 `@Observable` 欄位級追蹤，任一節拍或互動只更新目標單句，其餘句子零重算。
// @elyx .scratch/phase7-6-onboarding-redesign/phase7-6-onboarding-flow.elyx#s06Unit7Translate
struct OnboardingReaderStageView: View {
    static let contentCoordinateSpaceName = "onboardingReaderContent"
    static let mountsContinuousReadmeFromStart = true
    static func readmeBlockScrollID(_ index: Int) -> String { "onboarding-readme-\(index)" }

    @Environment(\.interfaceScale) private var uiScale

    let controller: OnboardingController
    let cursorTracker: SimulatedCursorPositionTracker
    let keepTitleCursorForSidebarHandoff: Bool
    var isWindowAttached: Bool = true
    @Namespace private var focusCardNamespace
    @State private var corefAnchors: [OnboardingCorefGeomAnchor: CGRect] = [:]

    private var palette: ThemePalette { controller.palette }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }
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
                return s.pt(28)
            case .titleTranslationExpanded:
                return s.pt(14)
            default:
                return 0
            }
        }
        return 0
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollViewReader { scrollProxy in
                ZStack(alignment: .topLeading) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            OnboardingUnit0Card(
                                controller: controller,
                                cursorTracker: cursorTracker,
                                keepTitleCursorForSidebarHandoff: keepTitleCursorForSidebarHandoff,
                                focusCardNamespace: focusCardNamespace
                            )
                            .id(0)

                            OnboardingUnit1Card(
                                controller: controller,
                                focusCardNamespace: focusCardNamespace
                            )
                            .id(1)

                            OnboardingThematicBreakDivider(controller: controller)

                            VStack(alignment: .leading, spacing: s.pt(4)) {
                                ForEach(OnboardingArticleFixture.authorUnits) { unit in
                                    OnboardingAuthorUnitCard(
                                        unit: unit,
                                        controller: controller,
                                        focusCardNamespace: focusCardNamespace
                                    )
                                    .id(unit.id)
                                }
                            }

                            OnboardingThematicBreakDivider(controller: controller)

                            OnboardingUnit6Card(
                                controller: controller,
                                cursorTracker: cursorTracker,
                                focusCardNamespace: focusCardNamespace
                            )
                            .id(6)

                            OnboardingThematicBreakDivider(controller: controller)

                            OnboardingUnit7Card(
                                controller: controller,
                                isWindowAttached: isWindowAttached,
                                focusCardNamespace: focusCardNamespace
                            )
                            .id(7)

                            OnboardingUnit8Card(
                                controller: controller,
                                cursorTracker: cursorTracker,
                                focusCardNamespace: focusCardNamespace
                            )
                            .id(8)

                            OnboardingUnit9Card(
                                controller: controller,
                                cursorTracker: cursorTracker,
                                isWindowAttached: isWindowAttached,
                                focusCardNamespace: focusCardNamespace
                            )
                            .id(9)

                            OnboardingUnit10Card(
                                controller: controller,
                                cursorTracker: cursorTracker,
                                isWindowAttached: isWindowAttached,
                                focusCardNamespace: focusCardNamespace
                            )
                            .id(10)
                            .zIndex(controller.isUnit10BlunderStyle ? 30 : 1)

                            OnboardingThematicBreakDivider(controller: controller)

                            OnboardingUnit11Card(
                                controller: controller,
                                cursorTracker: cursorTracker,
                                focusCardNamespace: focusCardNamespace
                            )
                            .id(11)

                            OnboardingUnit12Card(
                                controller: controller,
                                cursorTracker: cursorTracker,
                                focusCardNamespace: focusCardNamespace
                            )
                            .id(12)

                            OnboardingThematicBreakDivider(controller: controller)

                            OnboardingReadmeAppendixView(
                                selectedTheme: controller.selectedTheme,
                                baseBodySize: controller.selectedFontSize.bodyFontSize,
                                isGliding: controller.phase == .outroShowcase,
                                palette: controller.palette
                            )
                            .equatable()
                        }
                        .background {
                            if controller.phase == .coreferenceDemo {
                                GeometryReader { geo in
                                    Color.clear.preference(
                                        key: OnboardingCorefGeomPreferenceKey.self,
                                        value: [.columnFrame: geo.frame(in: .named(Self.contentCoordinateSpaceName))]
                                    )
                                }
                            }
                        }
                        .frame(maxWidth: s.pt(960), alignment: .leading)
                        .padding(.horizontal, s.pt(68))
                        .padding(.top, s.pt(32))
                        .padding(.bottom, s.pt(220))
                        .frame(maxWidth: .infinity)
                        .scaleEffect(cameraScale, anchor: .top)
                        .offset(y: cameraOffsetY)
                        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.65), value: cameraScale)
                        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.65), value: cameraOffsetY)
                        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34), value: focusedIndex)
                    }
                    .background(OnboardingScrollSyncView(controller: controller, proxy: scrollProxy))

                    OnboardingCoreferenceConnectorOverlay(
                        anchors: corefAnchors,
                        stageHeight: proxy.size.height,
                        isVisible: controller.phase == .coreferenceDemo && controller.coreferenceDemoBeat >= .coreferenceResolved,
                        palette: palette
                    )
                    .frame(width: proxy.size.width, height: proxy.size.height)
                }
                .coordinateSpace(name: Self.contentCoordinateSpaceName)
                .onPreferenceChange(OnboardingCorefGeomPreferenceKey.self) { updated in
                    if updated != corefAnchors {
                        corefAnchors = updated
                    }
                }
                .onChange(of: controller.phase) { _, newPhase in
                    if newPhase != .coreferenceDemo && !corefAnchors.isEmpty {
                        corefAnchors = [:]
                    }
                }
            }
        }
        .background(palette.bgCanvas)
    }

    /// 於開場第 1 拍閒置期間預熱預設字級之 11 句斷詞與 CoreText 度量快取，消除第 4 拍進入閱讀頁時的冷啟動卡頓。
    @MainActor
    static func prewarmDefaultMetrics(baseBodySize: CGFloat = ReaderFontSize.standard.bodyFontSize) {
        for unit in OnboardingArticleFixture.allUnits {
            let precomputed = OnboardingPrecomputedSentence.forUnit(unit)
            let isTitle = unit.isTitle
            let kind: FocusUnitKind = isTitle ? .title : .paragraph
            let weight: Font.Weight = isTitle ? .bold : .regular
            let fontSize = RichFontMetrics.fontSize(for: kind, baseBodySize: baseBodySize, isFocused: unit.id == 0)
            _ = OnboardingMeasuredSentence.build(
                unitId: unit.id,
                precomputed: precomputed,
                fontSize: fontSize,
                fontWeight: weight,
                accentIds: [],
                highlightStyles: precomputed.baseHighlights
            )
        }
    }
}

/// 獨立捲動同步觀察器：隔離 `vocabDemoBeat`、`phraseDemoBeat`、`aiPitchBeat` 變更，不讓捲動監聽觸發整頁卡片重繪。
private struct OnboardingScrollSyncView: View {
    let controller: OnboardingController
    let proxy: ScrollViewProxy

    private struct TrayScrollTrigger: Equatable {
        let unit8Lookup: Bool
        let unit9Lookup: Bool
        let phraseExpanded: Bool
        let unit10Lookup: Bool
        let unit10Translated: Bool
        let unit10PitchPrompt: Bool
        let unit11Lookup: Bool
        let unit11Callout: Bool
        let unit12Coref: Bool
        let unit12Callout: Bool
    }

    private var focusedIndex: Int? { controller.focusedUnitIndex }

    private var scrollTrayTrigger: TrayScrollTrigger {
        let isUnit8Lookup = controller.phase == .vocabLookupAndLibraryDemo
            && controller.vocabDemoBeat >= .lookupOpened
            && controller.vocabDemoBeat < .returnedToReader
        let isUnit9Lookup = controller.phase == .manualPhraseExpandDemo
            && controller.phraseDemoBeat >= .singleWordLookupOpened
        let isUnit10Lookup = controller.hasConnectedAI && controller.phase == .aiOutcomeShowcase
        let isUnit11Lookup = controller.phase == .properNounDemo
            && controller.properNounDemoBeat >= .properNounLookupOpened
        let isUnit11Callout = controller.phase == .properNounDemo
            && controller.properNounDemoBeat >= .calloutRevealed
        let isUnit12Coref = controller.phase == .coreferenceDemo
            && controller.coreferenceDemoBeat >= .coreferenceResolved
        let isUnit12Callout = controller.phase == .coreferenceDemo
            && controller.coreferenceDemoBeat >= .calloutRevealed
        return TrayScrollTrigger(
            unit8Lookup: isUnit8Lookup,
            unit9Lookup: isUnit9Lookup,
            phraseExpanded: controller.isPhraseExpandedToFigureOut,
            unit10Lookup: isUnit10Lookup,
            unit10Translated: controller.unit10DisplayedTranslation != nil,
            unit10PitchPrompt: controller.phase == .aiTranslationPitchDemo && controller.aiPitchBeat >= .pitchPromptVisible,
            unit11Lookup: isUnit11Lookup,
            unit11Callout: isUnit11Callout,
            unit12Coref: isUnit12Coref,
            unit12Callout: isUnit12Callout
        )
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear {
                if let current = focusedIndex, current > 0 {
                    DispatchQueue.main.async {
                        proxy.scrollTo(current, anchor: .center)
                    }
                }
            }
            .onChange(of: focusedIndex) { _, newIndex in
                guard let newIndex else { return }
                let anchor: UnitPoint = {
                    if newIndex == 0 { return .top }
                    if newIndex == 12 { return UnitPoint(x: 0.5, y: 0.62) }
                    return .center
                }()
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42)) {
                    proxy.scrollTo(newIndex, anchor: anchor)
                }
            }
            .onChange(of: scrollTrayTrigger) { _, _ in
                guard let current = focusedIndex, current >= 7 else { return }
                let anchor: UnitPoint = (current == 12) ? UnitPoint(x: 0.5, y: 0.72) : .center
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.38)) {
                    proxy.scrollTo(current, anchor: anchor)
                }
            }
            .onChange(of: controller.readmeGlideAnchorIndex) { _, newIndex in
                guard let newIndex else { return }
                let lastIndex = OnboardingPhase43Fixtures.readmeAppendixBlocks.count - 1
                let anchor: UnitPoint = (newIndex >= lastIndex) ? .bottom : .center
                withAnimation(.timingCurve(0.25, 0.1, 0.25, 1.0, duration: 0.15)) {
                    proxy.scrollTo(OnboardingReaderStageView.readmeBlockScrollID(newIndex), anchor: anchor)
                }
            }
    }
}

// MARK: - Shared Stage Helpers & Card Chrome

@MainActor
private func onboardingDefaultUnfocusedOpacity(for unitId: Int, controller: OnboardingController) -> Double {
    if controller.phase == .focusTranslateDemo && controller.introBeat != .pullBackToFullPage {
        return unitId == 1 ? 0.28 : 0.24
    }
    if controller.phase == .voiceSelection && unitId > 1 {
        return 0.32
    }
    return RichFontMetrics.unfocusedOpacity(for: .paragraph)
}

private func onboardingReaderActionPill(
    systemImage: String,
    title: String,
    isActive: Bool,
    palette: ThemePalette,
    s: InterfaceScaler
) -> some View {
    HStack(spacing: s.pt(4)) {
        Image(systemName: systemImage)
            .font(s.icon(13, weight: .medium))
        Text(title)
            .font(s.font(12.5, weight: .medium))
    }
    .foregroundStyle(isActive ? palette.accent : palette.inkMuted)
    .padding(.horizontal, s.pt(8))
    .padding(.vertical, s.pt(6))
    .background(
        isActive ? palette.accentSoft : palette.bgHover,
        in: RoundedRectangle(cornerRadius: s.pt(7))
    )
}

private func onboardingRealStyleTranslationBlock(
    text: String,
    isFocused: Bool,
    baseBodySize: CGFloat,
    palette: ThemePalette,
    s: InterfaceScaler
) -> some View {
    let baseTransSize = isFocused ? max(15, baseBodySize * 0.80) : max(13, baseBodySize * 0.68)
    return VStack(alignment: .leading, spacing: s.pt(6)) {
        if isFocused {
            Divider()
                .overlay(palette.borderHairline)
                .padding(.top, s.pt(12))
                .padding(.bottom, s.pt(4))
        }

        Text(text)
            .font(s.font(baseTransSize))
            .foregroundStyle(palette.inkSecondary)
            .lineSpacing(s.pt(4))
            .opacity(isFocused ? 1.0 : 0.46)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, s.pt(isFocused ? 2 : 5))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
private func onboardingNextSentencePillButton(
    palette: ThemePalette,
    s: InterfaceScaler,
    action: @escaping () -> Void
) -> some View {
    Button(action: action) {
        HStack(spacing: s.pt(7)) {
            OnboardingKeycapBadge(label: "↓", isHighlighted: true, palette: palette)
                .equatable()
            Text("按 ↓ 換下一句，繼續體驗")
                .font(s.font(12.5, weight: .semibold))
                .foregroundStyle(palette.accent)
        }
        .padding(.horizontal, s.pt(12))
        .padding(.vertical, s.pt(6))
        .background(palette.accentSoft, in: Capsule())
        .overlay(Capsule().stroke(palette.accent.opacity(0.35), lineWidth: 1))
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .pointingHandHover()
}

/// 統一所有聚焦句卡片的內距、白底聚焦卡片背景（含 `matchedGeometryEffect`）、未聚焦可點預告懸停底色與聚焦動畫。
private extension View {
    func onboardingUnitCardChrome(
        isFocused: Bool,
        isHoverHighlighted: Bool = false,
        palette: ThemePalette,
        namespace: Namespace.ID,
        s: InterfaceScaler,
        topPadding: CGFloat = 0,
        focusAnimationDuration: Double = 0.34
    ) -> some View {
        self
            .padding(.horizontal, s.pt(isFocused ? 24 : 18))
            .padding(.vertical, s.pt(isFocused ? 20 : 8))
            .background {
                if isFocused {
                    RoundedRectangle(cornerRadius: s.pt(14))
                        .fill(palette.bgSurface)
                        .shadow(color: palette.cardShadow, radius: s.pt(14), x: 0, y: s.pt(4))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(14))
                                .stroke(palette.borderHairline, lineWidth: 1)
                        )
                        .matchedGeometryEffect(id: "onboardingFocusCardSurface", in: namespace)
                } else if isHoverHighlighted {
                    RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                        .fill(palette.bgHover.opacity(0.65))
                }
            }
            .padding(.top, s.pt(topPadding))
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: focusAnimationDuration), value: isFocused)
    }
}

/// 共用「翻譯＋朗讀」右側操作膠囊與模擬鼠標覆蓋層（Units 0 / 6 / 8 / 9 / 10 共用）。
private struct OnboardingSimulatedTranslateActionPills: View {
    @Environment(\.interfaceScale) private var uiScale

    let isTranslateActive: Bool
    let isClickingTranslate: Bool
    let isCursorMounted: Bool
    let hasCursorArrived: Bool
    let hasCursorClicked: Bool
    let cursorOpacity: Double
    var topPadding: CGFloat = 3
    let palette: ThemePalette
    let cursorTracker: SimulatedCursorPositionTracker
    let anchorTarget: SimulatedCursorPositionTracker.Target

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        HStack(spacing: s.pt(4)) {
            onboardingReaderActionPill(
                systemImage: "character.book.closed",
                title: "翻譯",
                isActive: isTranslateActive,
                palette: palette,
                s: s
            )
            .scaleEffect(isClickingTranslate ? 0.94 : 1.0)
            .animation(.easeOut(duration: 0.14), value: isClickingTranslate)
            .overlay(alignment: .center) {
                OnboardingSimulatedCursorOverlay(
                    isMounted: isCursorMounted,
                    hasArrived: hasCursorArrived,
                    isClicking: isClickingTranslate,
                    hasClicked: hasCursorClicked,
                    opacity: cursorOpacity,
                    palette: palette,
                    cursorTracker: cursorTracker,
                    anchorTarget: anchorTarget
                )
            }

            onboardingReaderActionPill(
                systemImage: "speaker.wave.2",
                title: "朗讀",
                isActive: false,
                palette: palette,
                s: s
            )
        }
        .fixedSize()
        .padding(.top, s.pt(topPadding))
        .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
    }
}

private struct OnboardingThematicBreakDivider: View {
    @Environment(\.interfaceScale) private var uiScale

    let controller: OnboardingController

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        let palette = controller.palette
        let opacity: Double = (controller.phase == .focusTranslateDemo && controller.introBeat != .pullBackToFullPage)
            ? 0.35
            : 1.0
        Divider()
            .overlay(palette.borderStrong)
            .padding(.horizontal, s.pt(18))
            .padding(.vertical, s.pt(22))
            .opacity(opacity)
    }
}

// MARK: - Unit 0: Title Focus Card

private struct OnboardingUnit0Card: View {
    @Environment(\.interfaceScale) private var uiScale

    let controller: OnboardingController
    let cursorTracker: SimulatedCursorPositionTracker
    let keepTitleCursorForSidebarHandoff: Bool
    let focusCardNamespace: Namespace.ID

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        let palette = controller.palette
        let baseBodySize = controller.selectedFontSize.bodyFontSize
        let isFocused = controller.focusedUnitIndex == 0
        let fontSize = RichFontMetrics.fontSize(for: .title, baseBodySize: s.fontSize(baseBodySize), isFocused: isFocused)
        let introBeat = controller.introBeat
        let isSimCursorMounted = keepTitleCursorForSidebarHandoff || (
            controller.phase == .focusTranslateDemo && (
                introBeat == .zoomToTitle
                    || introBeat == .cursorApproaching
                    || introBeat == .cursorClickingTranslate
                    || introBeat == .titleTranslationExpanded
                    || introBeat == .pullBackToFullPage
            )
        )
        let hasCursorArrived = keepTitleCursorForSidebarHandoff
            || introBeat == .cursorApproaching
            || introBeat == .cursorClickingTranslate
            || introBeat == .titleTranslationExpanded
            || introBeat == .pullBackToFullPage

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: s.pt(14)) {
                OnboardingTokenizedSentenceView(
                    unit: OnboardingArticleFixture.titleUnit,
                    fontSize: fontSize,
                    fontWeight: .bold,
                    theme: controller.selectedTheme,
                    palette: palette
                )
                .equatable()
                .opacity(isFocused ? 1.0 : RichFontMetrics.unfocusedOpacity(for: .title))
                .frame(maxWidth: .infinity, alignment: .leading)

                if isFocused {
                    OnboardingSimulatedTranslateActionPills(
                        isTranslateActive: controller.isTitleTranslationVisible || introBeat == .cursorClickingTranslate,
                        isClickingTranslate: introBeat == .cursorClickingTranslate,
                        isCursorMounted: isSimCursorMounted,
                        hasCursorArrived: hasCursorArrived,
                        hasCursorClicked: introBeat == .titleTranslationExpanded || introBeat == .pullBackToFullPage,
                        cursorOpacity: hasCursorArrived ? 1.0 : 0.0,
                        topPadding: 6,
                        palette: palette,
                        cursorTracker: cursorTracker,
                        anchorTarget: .titleTranslateButton
                    )
                }
            }

            if controller.isTitleTranslationVisible {
                onboardingRealStyleTranslationBlock(
                    text: OnboardingArticleFixture.titleTranslationZh,
                    isFocused: isFocused,
                    baseBodySize: baseBodySize,
                    palette: palette,
                    s: s
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onboardingUnitCardChrome(isFocused: isFocused, palette: palette, namespace: focusCardNamespace, s: s)
        .animation(.easeOut(duration: 0.24), value: controller.isTitleTranslationVisible)
    }
}

// MARK: - Unit 1: First Body Sentence (Speech Rate Audition Focus Card)

private struct OnboardingUnit1Card: View {
    @Environment(\.interfaceScale) private var uiScale

    let controller: OnboardingController
    let focusCardNamespace: Namespace.ID

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        let palette = controller.palette
        let baseBodySize = controller.selectedFontSize.bodyFontSize
        let isFocused = controller.focusedUnitIndex == 1
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: s.fontSize(baseBodySize), isFocused: isFocused)

        HStack(alignment: .top, spacing: s.pt(14)) {
            OnboardingTokenizedSentenceView(
                unit: OnboardingArticleFixture.firstBodyUnit,
                fontSize: fontSize,
                fontWeight: .regular,
                theme: controller.selectedTheme,
                palette: palette
            )
            .equatable()
            .opacity(isFocused ? 1.0 : onboardingDefaultUnfocusedOpacity(for: 1, controller: controller))
            .frame(maxWidth: .infinity, alignment: .leading)

            if isFocused {
                HStack(spacing: s.pt(4)) {
                    onboardingReaderActionPill(systemImage: "character.book.closed", title: "翻譯", isActive: false, palette: palette, s: s)

                    Button {
                        controller.toggleSpeechAudition()
                    } label: {
                        onboardingReaderActionPill(
                            systemImage: controller.isSpeaking ? "speaker.wave.2.fill" : "speaker.wave.2",
                            title: "朗讀",
                            isActive: controller.isSpeaking,
                            palette: palette,
                            s: s
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .pointingHandHover()
                    .help("朗讀此句 (R)")
                }
                .padding(.top, s.pt(3))
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
            }
        }
        .onboardingUnitCardChrome(isFocused: isFocused, palette: palette, namespace: focusCardNamespace, s: s, topPadding: 22)
    }
}

// MARK: - Units 2~5: Author's Note

private struct OnboardingAuthorUnitCard: View {
    @Environment(\.interfaceScale) private var uiScale

    let unit: OnboardingUnit
    let controller: OnboardingController
    let focusCardNamespace: Namespace.ID

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        let palette = controller.palette
        let baseBodySize = controller.selectedFontSize.bodyFontSize
        let isFocused = controller.focusedUnitIndex == unit.id
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: s.fontSize(baseBodySize), isFocused: isFocused)

        HStack(alignment: .top, spacing: s.pt(14)) {
            OnboardingTokenizedSentenceView(
                unit: unit,
                fontSize: fontSize,
                fontWeight: .regular,
                theme: controller.selectedTheme,
                palette: palette
            )
            .equatable()
            .opacity(isFocused ? 1.0 : onboardingDefaultUnfocusedOpacity(for: unit.id, controller: controller))
            .frame(maxWidth: .infinity, alignment: .leading)

            if isFocused {
                HStack(spacing: s.pt(4)) {
                    onboardingReaderActionPill(systemImage: "character.book.closed", title: "翻譯", isActive: false, palette: palette, s: s)
                    onboardingReaderActionPill(systemImage: "speaker.wave.2", title: "朗讀", isActive: false, palette: palette, s: s)
                }
                .padding(.top, s.pt(3))
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
            }
        }
        .onboardingUnitCardChrome(isFocused: isFocused, palette: palette, namespace: focusCardNamespace, s: s, focusAnimationDuration: 0.30)
    }
}

// MARK: - Unit 6: Closing Settings Reminder Sentence

private struct OnboardingUnit6Card: View {
    @Environment(\.interfaceScale) private var uiScale

    let controller: OnboardingController
    let cursorTracker: SimulatedCursorPositionTracker
    let focusCardNamespace: Namespace.ID

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        let palette = controller.palette
        let baseBodySize = controller.selectedFontSize.bodyFontSize
        let isFocused = controller.focusedUnitIndex == 6
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: s.fontSize(baseBodySize), isFocused: isFocused)
        let closingBeat = controller.closingBeat
        let isSimCursorMounted = controller.phase == .closingNoteDemo && (
            closingBeat == .focusedClosingUnit
                || closingBeat == .cursorApproaching
                || closingBeat == .cursorClickingTranslate
                || closingBeat == .translationExpanded
        )
        let hasCursorArrived = closingBeat == .cursorApproaching
            || closingBeat == .cursorClickingTranslate
            || closingBeat == .translationExpanded

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: s.pt(14)) {
                OnboardingTokenizedSentenceView(
                    unit: OnboardingArticleFixture.closingUnit,
                    fontSize: fontSize,
                    fontWeight: .regular,
                    theme: controller.selectedTheme,
                    palette: palette
                )
                .equatable()
                .opacity(isFocused ? 1.0 : onboardingDefaultUnfocusedOpacity(for: 6, controller: controller))
                .frame(maxWidth: .infinity, alignment: .leading)

                if isFocused {
                    OnboardingSimulatedTranslateActionPills(
                        isTranslateActive: controller.isClosingTranslationVisible || closingBeat == .cursorClickingTranslate,
                        isClickingTranslate: closingBeat == .cursorClickingTranslate,
                        isCursorMounted: isSimCursorMounted,
                        hasCursorArrived: hasCursorArrived,
                        hasCursorClicked: closingBeat == .translationExpanded,
                        cursorOpacity: hasCursorArrived ? 1.0 : 0.0,
                        palette: palette,
                        cursorTracker: cursorTracker,
                        anchorTarget: .closingTranslateButton
                    )
                }
            }

            if controller.isClosingTranslationVisible {
                onboardingRealStyleTranslationBlock(
                    text: OnboardingArticleFixture.closingSentenceTranslationZh,
                    isFocused: isFocused,
                    baseBodySize: baseBodySize,
                    palette: palette,
                    s: s
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onboardingUnitCardChrome(isFocused: isFocused, palette: palette, namespace: focusCardNamespace, s: s)
        .animation(.easeOut(duration: 0.24), value: controller.isClosingTranslationVisible)
    }
}

// MARK: - Unit 7 (Phase 4-2 #1): Interactive Translate (T), Speech Hint (R), Next Sentence (↓)

/// 獨立葉節點呼吸按鈕：將重複脈動動畫完全隔離在此按鈕內，不讓呼吸動畫重繪整張閱讀舞台。
private struct OnboardingUnit7TranslateButton: View {
    @Environment(\.interfaceScale) private var uiScale

    let isTranslationVisible: Bool
    let awaitingTranslate: Bool
    let isWindowAttached: Bool
    let palette: ThemePalette
    let onTrigger: () -> Void

    @State private var translateBreathPulse: Bool = false

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var shouldPulse: Bool {
        isWindowAttached && awaitingTranslate
    }

    var body: some View {
        Button(action: onTrigger) {
            HStack(spacing: s.pt(5)) {
                onboardingReaderActionPill(
                    systemImage: "character.book.closed",
                    title: "翻譯",
                    isActive: isTranslationVisible || awaitingTranslate,
                    palette: palette,
                    s: s
                )
                if awaitingTranslate {
                    OnboardingKeycapBadge(label: "T", isHighlighted: true, palette: palette)
                        .equatable()
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .padding(.trailing, awaitingTranslate ? s.pt(5) : 0)
            .background {
                if awaitingTranslate {
                    RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                        .fill(palette.accentSoft.opacity(translateBreathPulse ? 0.85 : 0.45))
                }
            }
            .overlay {
                if awaitingTranslate {
                    RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                        .stroke(
                            palette.accent.opacity(translateBreathPulse ? 0.92 : 0.36),
                            lineWidth: translateBreathPulse ? 2.0 : 1.2
                        )
                        .scaleEffect(translateBreathPulse ? 1.06 : 1.0)
                }
            }
            .shadow(
                color: awaitingTranslate ? palette.accent.opacity(translateBreathPulse ? 0.32 : 0.08) : Color.clear,
                radius: s.pt(6),
                x: 0,
                y: 0
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
        .help("翻譯此句 (T)")
        .task(id: shouldPulse) {
            if shouldPulse {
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
    }
}

private struct OnboardingUnit7Card: View {
    @Environment(\.interfaceScale) private var uiScale

    let controller: OnboardingController
    let isWindowAttached: Bool
    let focusCardNamespace: Namespace.ID

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        let palette = controller.palette
        let baseBodySize = controller.selectedFontSize.bodyFontSize
        let isFocused = controller.focusedUnitIndex == 7
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: s.fontSize(baseBodySize), isFocused: isFocused)
        let awaitingTranslate = isFocused && controller.phase == .interactiveTranslatePrompt && !controller.isUnit7TranslationVisible

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: s.pt(14)) {
                OnboardingTokenizedSentenceView(
                    unit: OnboardingArticleFixture.unit7,
                    fontSize: fontSize,
                    fontWeight: .regular,
                    theme: controller.selectedTheme,
                    palette: palette
                )
                .equatable()
                .opacity(isFocused ? 1.0 : onboardingDefaultUnfocusedOpacity(for: 7, controller: controller))
                .frame(maxWidth: .infinity, alignment: .leading)

                if isFocused {
                    HStack(spacing: s.pt(4)) {
                        OnboardingUnit7TranslateButton(
                            isTranslationVisible: controller.isUnit7TranslationVisible,
                            awaitingTranslate: awaitingTranslate,
                            isWindowAttached: isWindowAttached,
                            palette: palette
                        ) {
                            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.26)) {
                                controller.triggerInteractiveUnit7Translation()
                            }
                        }

                        Button {
                            controller.toggleInteractiveUnit7Speech()
                        } label: {
                            onboardingReaderActionPill(
                                systemImage: controller.isSpeaking ? "speaker.wave.2.fill" : "speaker.wave.2",
                                title: "朗讀",
                                isActive: controller.isSpeaking,
                                palette: palette,
                                s: s
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .pointingHandHover()
                        .help("朗讀此句 (R)")
                    }
                    .padding(.top, s.pt(3))
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
                }
            }

            if awaitingTranslate {
                HStack(spacing: s.pt(8)) {
                    OnboardingKeycapBadge(label: "T", caption: "親手點右側「翻譯」或按 T 鍵展開中文", isHighlighted: true, palette: palette)
                        .equatable()
                    Spacer(minLength: 0)
                }
                .padding(.top, s.pt(12))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if controller.isUnit7TranslationVisible {
                onboardingRealStyleTranslationBlock(
                    text: OnboardingPhase42Fixtures.unit7Zh,
                    isFocused: isFocused,
                    baseBodySize: baseBodySize,
                    palette: palette,
                    s: s
                )
                .transition(.opacity.combined(with: .move(edge: .top)))

                if isFocused {
                    HStack(spacing: s.pt(12)) {
                        Button {
                            controller.toggleInteractiveUnit7Speech()
                        } label: {
                            OnboardingKeycapBadge(
                                label: "R",
                                caption: controller.isSpeaking ? "停止朗讀" : "朗讀此句",
                                isHighlighted: controller.isSpeaking,
                                palette: palette
                            )
                            .equatable()
                            .padding(.horizontal, s.pt(9))
                            .padding(.vertical, s.pt(5))
                            .background(palette.bgSurfaceSoft, in: Capsule())
                            .overlay(Capsule().stroke(palette.borderHairline, lineWidth: 1))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .pointingHandHover()

                        Spacer(minLength: s.pt(8))

                        onboardingNextSentencePillButton(palette: palette, s: s) {
                            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36)) {
                                controller.advanceFromInteractiveUnit7ToUnit8()
                            }
                        }
                    }
                    .padding(.top, s.pt(12))
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
        }
        .onboardingUnitCardChrome(isFocused: isFocused, palette: palette, namespace: focusCardNamespace, s: s)
        .animation(.easeOut(duration: 0.24), value: controller.isUnit7TranslationVisible)
    }
}

// MARK: - Unit 8 (Phase 4-2 #2): Word Lookup, 1/2/3 Familiarity & Vocab Library

private struct OnboardingUnit8Card: View {
    @Environment(\.interfaceScale) private var uiScale

    let controller: OnboardingController
    let cursorTracker: SimulatedCursorPositionTracker
    let focusCardNamespace: Namespace.ID
    @State private var isHoveringNextPrompt: Bool = false

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var criticalHighlightStyle: HighlightStyle {
        switch controller.criticalFamiliarity {
        case .unknown: return .unknown
        case .learning: return .learning
        case .mastered: return .mastered
        case nil: return .none
        }
    }

    private var activeFamiliarityKeycap: Int? {
        guard controller.phase == .vocabLookupAndLibraryDemo else { return nil }
        switch controller.vocabDemoBeat {
        case .familiarityUnknown1, .familiaritySavedAsUnknown: return 1
        case .familiarityLearning2: return 2
        case .familiarityMastered3: return 3
        default: return nil
        }
    }

    var body: some View {
        let palette = controller.palette
        let baseBodySize = controller.selectedFontSize.bodyFontSize
        let isFocused = controller.focusedUnitIndex == 8
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: s.fontSize(baseBodySize), isFocused: isFocused)
        let isVocabPhase = controller.phase == .vocabLookupAndLibraryDemo
        let beat = controller.vocabDemoBeat
        let clickableToAdvance = controller.phase == .interactiveTranslatePrompt && controller.isUnit7TranslationVisible
        let isLookupVisible = isVocabPhase && beat >= .lookupOpened && beat < .returnedToReader
        let showFamiliarityControl = controller.criticalFamiliarity != nil || beat >= .familiarityUnknown1
        let selectedTerms: Set<String> = (isVocabPhase && beat >= .cursorClickingWord && beat < .returnedToReader) ? ["critical"] : []
        let isWordCursorMounted = isVocabPhase && beat >= .translationExpanded && beat <= .cursorApproachingAddVocab
        let wordCursorSpec: OnboardingWordCursorSpec? = isWordCursorMounted
            ? OnboardingWordCursorSpec(
                term: "critical",
                isMounted: true,
                hasArrived: beat >= .cursorApproachingWord,
                isClicking: beat == .cursorClickingWord,
                hasClicked: beat >= .lookupOpened,
                opacity: (beat == .cursorApproachingWord || beat == .cursorClickingWord || beat == .lookupOpened) ? 1.0 : 0.0,
                approachOffset: CGSize(width: 56, height: 34),
                anchorTarget: .unit8CriticalWord
            )
            : nil
        let isAddVocabCursorMounted = isVocabPhase && beat >= .lookupOpened && beat <= .cursorClickingAddVocab
        let addVocabCursorSpec: OnboardingAddVocabCursorSpec? = isAddVocabCursorMounted
            ? OnboardingAddVocabCursorSpec(
                isMounted: true,
                hasArrived: beat >= .cursorApproachingAddVocab,
                isClicking: beat == .cursorClickingAddVocab,
                hasClicked: beat >= .familiarityUnknown1,
                opacity: (beat == .cursorApproachingAddVocab || beat == .cursorClickingAddVocab) ? 1.0 : 0.0,
                approachOffset: CGSize(width: -92, height: -52),
                anchorTarget: .unit8AddVocabButton
            )
            : nil

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: s.pt(14)) {
                OnboardingTokenizedSentenceView(
                    unit: OnboardingArticleFixture.unit8,
                    fontSize: fontSize,
                    fontWeight: .regular,
                    theme: controller.selectedTheme,
                    palette: palette,
                    dynamicHighlightOverrides: criticalHighlightStyle == .none ? [:] : ["critical": criticalHighlightStyle],
                    selectedTerms: selectedTerms,
                    cursorSpec: wordCursorSpec,
                    cursorTracker: cursorTracker
                )
                .equatable()
                .opacity(isFocused ? 1.0 : (clickableToAdvance && isHoveringNextPrompt ? 0.85 : onboardingDefaultUnfocusedOpacity(for: 8, controller: controller)))
                .frame(maxWidth: .infinity, alignment: .leading)

                if isFocused {
                    OnboardingSimulatedTranslateActionPills(
                        isTranslateActive: controller.isUnit8TranslationVisible || (isVocabPhase && beat == .cursorClickingTranslate),
                        isClickingTranslate: isVocabPhase && beat == .cursorClickingTranslate,
                        isCursorMounted: isVocabPhase && beat <= .cursorApproachingWord,
                        hasCursorArrived: beat >= .cursorApproachingTranslate,
                        hasCursorClicked: beat >= .translationExpanded,
                        cursorOpacity: (beat >= .cursorApproachingTranslate && beat <= .translationExpanded) ? 1.0 : 0.0,
                        palette: palette,
                        cursorTracker: cursorTracker,
                        anchorTarget: .unit8TranslateButton
                    )
                }
            }
            .zIndex(10)

            if controller.isUnit8TranslationVisible {
                onboardingRealStyleTranslationBlock(
                    text: OnboardingPhase42Fixtures.unit8Zh,
                    isFocused: isFocused,
                    baseBodySize: baseBodySize,
                    palette: palette,
                    s: s
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if isLookupVisible {
                OnboardingInlineLookupTrayView(
                    spec: OnboardingPhase42Fixtures.criticalLookupSpec,
                    familiarity: controller.criticalFamiliarity,
                    showFamiliarityControl: showFamiliarityControl,
                    activeFamiliarityKeycap: activeFamiliarityKeycap,
                    addVocabCursor: addVocabCursorSpec,
                    cursorTracker: cursorTracker,
                    palette: palette
                )
                .equatable()
                .padding(.top, s.pt(14))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onboardingUnitCardChrome(
            isFocused: isFocused,
            isHoverHighlighted: clickableToAdvance && isHoveringNextPrompt,
            palette: palette,
            namespace: focusCardNamespace,
            s: s
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHoveringNextPrompt = clickableToAdvance && hovering
        }
        .onTapGesture {
            if clickableToAdvance {
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36)) {
                    controller.advanceFromInteractiveUnit7ToUnit8()
                }
            }
        }
        .padding(.top, s.pt(8))
        .animation(.easeOut(duration: 0.24), value: controller.isUnit8TranslationVisible)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.28), value: isLookupVisible)
        .animation(.easeOut(duration: 0.22), value: controller.criticalFamiliarity)
    }
}

// MARK: - Unit 9 (Phase 4-2 #3): Manual "多包一字" Phrase Expansion (figure -> figure out)

private struct OnboardingUnit9Card: View {
    @Environment(\.interfaceScale) private var uiScale

    let controller: OnboardingController
    let cursorTracker: SimulatedCursorPositionTracker
    let isWindowAttached: Bool
    let focusCardNamespace: Namespace.ID

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        let palette = controller.palette
        let baseBodySize = controller.selectedFontSize.bodyFontSize
        let isFocused = controller.focusedUnitIndex == 9
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: s.fontSize(baseBodySize), isFocused: isFocused)
        let isPhrasePhase = controller.phase == .manualPhraseExpandDemo
        let beat = controller.phraseDemoBeat
        let isLookupVisible = isPhrasePhase && beat >= .singleWordLookupOpened
        let activeSpec = controller.isPhraseExpandedToFigureOut
            ? OnboardingPhase42Fixtures.figureOutPhraseLookupSpec
            : OnboardingPhase42Fixtures.figureSingleWordLookupSpec
        let isAwaitingUserExpand = isPhrasePhase && beat == .awaitingUserExpandRight

        let selectedSequence: [String] = {
            guard isPhrasePhase else { return [] }
            if beat >= .phraseExpanded { return ["figure", "out"] }
            if beat >= .cursorClickingFirstWord { return ["figure"] }
            return []
        }()
        let accentSequence: [String] = (isPhrasePhase && beat >= .phraseExpanded) ? ["figure", "out"] : []
        let isWordCursorMounted = isPhrasePhase && beat >= .translationExpanded && beat <= .singleWordLookupOpened
        let wordCursorSpec: OnboardingWordCursorSpec? = isWordCursorMounted
            ? OnboardingWordCursorSpec(
                term: "figure",
                isMounted: true,
                hasArrived: beat >= .cursorApproachingFirstWord,
                isClicking: beat == .cursorClickingFirstWord,
                hasClicked: beat >= .singleWordLookupOpened,
                opacity: (beat == .cursorApproachingFirstWord || beat == .cursorClickingFirstWord || beat == .singleWordLookupOpened) ? 1.0 : 0.0,
                approachOffset: CGSize(width: 54, height: 32),
                anchorTarget: .unit9FigureWord
            )
            : nil

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: s.pt(14)) {
                OnboardingTokenizedSentenceView(
                    unit: OnboardingArticleFixture.unit9,
                    fontSize: fontSize,
                    fontWeight: .regular,
                    theme: controller.selectedTheme,
                    palette: palette,
                    selectedPhraseSequence: selectedSequence,
                    accentPhraseSequence: accentSequence,
                    cursorSpec: wordCursorSpec,
                    cursorTracker: cursorTracker
                )
                .equatable()
                .opacity(isFocused ? 1.0 : onboardingDefaultUnfocusedOpacity(for: 9, controller: controller))
                .frame(maxWidth: .infinity, alignment: .leading)

                if isFocused {
                    OnboardingSimulatedTranslateActionPills(
                        isTranslateActive: controller.isUnit9TranslationVisible || (isPhrasePhase && beat == .cursorClickingTranslate),
                        isClickingTranslate: isPhrasePhase && beat == .cursorClickingTranslate,
                        isCursorMounted: isPhrasePhase && beat <= .cursorApproachingFirstWord,
                        hasCursorArrived: beat >= .cursorApproachingTranslate,
                        hasCursorClicked: beat >= .translationExpanded,
                        cursorOpacity: (beat >= .cursorApproachingTranslate && beat <= .translationExpanded) ? 1.0 : 0.0,
                        palette: palette,
                        cursorTracker: cursorTracker,
                        anchorTarget: .unit9TranslateButton
                    )
                }
            }
            .zIndex(10)

            if controller.isUnit9TranslationVisible {
                onboardingRealStyleTranslationBlock(
                    text: OnboardingPhase42Fixtures.unit9Zh,
                    isFocused: isFocused,
                    baseBodySize: baseBodySize,
                    palette: palette,
                    s: s
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if isLookupVisible {
                OnboardingInlineLookupTrayView(
                    spec: activeSpec,
                    familiarity: nil,
                    showFamiliarityControl: false,
                    showArrowKeycapsHint: isAwaitingUserExpand,
                    isExpandRightInteractive: isAwaitingUserExpand,
                    isWindowAttached: isWindowAttached,
                    palette: palette,
                    onExpandRight: {
                        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.28)) {
                            controller.triggerInteractivePhraseExpandRight()
                        }
                    }
                )
                .equatable()
                .padding(.top, s.pt(14))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if isFocused && isLookupVisible && !controller.isPhraseExpandedToFigureOut {
                HStack {
                    Spacer(minLength: 0)
                    Text("點擊上方「片語：figure out」或按 → 展開完整片語釋義")
                        .font(s.font(11.5, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, s.pt(12))
                        .padding(.vertical, s.pt(6))
                        .background(palette.accentSoft, in: Capsule())
                        .overlay(Capsule().stroke(palette.accent, lineWidth: 1))
                }
                .padding(.top, s.pt(12))
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            if isFocused && controller.isPhraseExpandedToFigureOut {
                HStack(spacing: s.pt(12)) {
                    HStack(spacing: s.pt(6)) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(s.icon(13, weight: .semibold))
                            .foregroundStyle(palette.hlMasteredDot)
                        Text("已手動包成片語「figure out」")
                            .font(s.font(12.5, weight: .medium))
                            .foregroundStyle(palette.inkSecondary)
                    }

                    Spacer(minLength: s.pt(8))

                    Button {
                        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36)) {
                            controller.advanceFromPhraseDemoToAIPitch()
                        }
                    } label: {
                        Text("按 ↓ 進入下一個挑戰")
                            .font(s.font(11.5, weight: .bold))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, s.pt(12))
                            .padding(.vertical, s.pt(6))
                            .background(palette.accentSoft, in: Capsule())
                            .overlay(Capsule().stroke(palette.accent, lineWidth: 1))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .pointingHandHover()
                }
                .padding(.top, s.pt(12))
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .onboardingUnitCardChrome(isFocused: isFocused, palette: palette, namespace: focusCardNamespace, s: s, topPadding: 8)
        .animation(.easeOut(duration: 0.24), value: controller.isUnit9TranslationVisible)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.28), value: isLookupVisible)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24), value: controller.isPhraseExpandedToFigureOut)
    }
}

// MARK: - Unit 10 (Phase 4-2 #4): Offline Blunder -> AI Contextual Upgrade or Warm Offline Reassurance

private struct OnboardingUnit10Card: View {
    @Environment(\.interfaceScale) private var uiScale

    let controller: OnboardingController
    let cursorTracker: SimulatedCursorPositionTracker
    let isWindowAttached: Bool
    let focusCardNamespace: Namespace.ID
    @State private var isHoveringNextPrompt: Bool = false

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var connectedAIOutcome: OnboardingAIConnectionOutcome? {
        if case let .connected(outcome) = controller.aiChoiceResult {
            return outcome
        }
        return nil
    }

    var body: some View {
        let palette = controller.palette
        let baseBodySize = controller.selectedFontSize.bodyFontSize
        let isFocused = controller.focusedUnitIndex == 10
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: s.fontSize(baseBodySize), isFocused: isFocused)
        let isPitchPhase = controller.phase == .aiTranslationPitchDemo
        let beat = controller.aiPitchBeat
        let clickableToAdvance = controller.phase == .manualPhraseExpandDemo && controller.isPhraseExpandedToFigureOut
        let outcome = connectedAIOutcome
        let isContextualLookupVisible = outcome != nil && controller.phase == .aiOutcomeShowcase
        let accentSequence: [String] = isContextualLookupVisible ? ["between", "the", "lines"] : []

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: s.pt(14)) {
                OnboardingTokenizedSentenceView(
                    unit: OnboardingArticleFixture.unit10,
                    fontSize: fontSize,
                    fontWeight: .regular,
                    theme: controller.selectedTheme,
                    palette: palette,
                    accentPhraseSequence: accentSequence
                )
                .equatable()
                .opacity(isFocused ? 1.0 : (clickableToAdvance && isHoveringNextPrompt ? 0.85 : onboardingDefaultUnfocusedOpacity(for: 10, controller: controller)))
                .frame(maxWidth: .infinity, alignment: .leading)

                if isFocused {
                    OnboardingSimulatedTranslateActionPills(
                        isTranslateActive: controller.unit10DisplayedTranslation != nil || (isPitchPhase && beat == .cursorClickingTranslate),
                        isClickingTranslate: isPitchPhase && beat == .cursorClickingTranslate,
                        isCursorMounted: isPitchPhase && !controller.isAIPitchSheetPresented,
                        hasCursorArrived: beat >= .cursorApproachingTranslate,
                        hasCursorClicked: beat >= .offlineBlunderRevealed,
                        cursorOpacity: beat >= .cursorApproachingTranslate ? 1.0 : 0.0,
                        palette: palette,
                        cursorTracker: cursorTracker,
                        anchorTarget: .unit10TranslateButton
                    )
                }
            }

            if let displayedText = controller.unit10DisplayedTranslation {
                unit10TranslationSection(
                    text: displayedText,
                    isFocused: isFocused,
                    baseBodySize: baseBodySize,
                    outcome: outcome,
                    palette: palette
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if isPitchPhase && beat >= .pitchPromptVisible {
                HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                    Image(systemName: "sparkles")
                        .font(s.icon(12, weight: .semibold))
                        .foregroundStyle(palette.accent)
                    Text(OnboardingPhase42Fixtures.unit10PitchPrompt)
                        .font(s.font(13.5, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, s.pt(12))
                .padding(.vertical, s.pt(9))
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                        .stroke(palette.accent.opacity(0.32), lineWidth: 1)
                )
                .padding(.top, s.pt(12))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if let outcome, isContextualLookupVisible {
                OnboardingInlineLookupTrayView(
                    spec: OnboardingPhase42Fixtures.contextualBetweenTheLinesSpec(modelId: outcome.primaryModelId),
                    familiarity: nil,
                    showFamiliarityControl: false,
                    palette: palette
                )
                .equatable()
                .padding(.top, s.pt(14))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onboardingUnitCardChrome(
            isFocused: isFocused,
            isHoverHighlighted: clickableToAdvance && isHoveringNextPrompt,
            palette: palette,
            namespace: focusCardNamespace,
            s: s
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHoveringNextPrompt = clickableToAdvance && hovering
        }
        .onTapGesture {
            if clickableToAdvance {
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36)) {
                    controller.advanceFromPhraseDemoToAIPitch()
                }
            }
        }
        .padding(.top, s.pt(8))
        .animation(.easeOut(duration: 0.26), value: controller.unit10DisplayedTranslation)
        .animation(.easeOut(duration: 0.24), value: beat)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.30), value: isContextualLookupVisible)
    }

    @ViewBuilder
    private func unit10TranslationSection(
        text: String,
        isFocused: Bool,
        baseBodySize: CGFloat,
        outcome: OnboardingAIConnectionOutcome?,
        palette: ThemePalette
    ) -> some View {
        let baseTransSize = isFocused ? max(15, baseBodySize * 0.80) : max(13, baseBodySize * 0.68)

        VStack(alignment: .leading, spacing: s.pt(8)) {
            if isFocused {
                Divider()
                    .overlay(palette.borderHairline)
                    .padding(.top, s.pt(12))
                    .padding(.bottom, s.pt(2))
            }

            if controller.isUnit10BlunderStyle {
                OnboardingOfflineBlunderCard(
                    text: text,
                    transSize: baseTransSize,
                    isWindowAttached: isWindowAttached,
                    palette: palette
                )
            } else if let outcome {
                VStack(alignment: .leading, spacing: s.pt(6)) {
                    HStack(spacing: s.pt(6)) {
                        Image(systemName: "sparkles")
                            .font(s.icon(11, weight: .semibold))
                            .foregroundStyle(palette.accent)
                        Text("AI 語境翻譯 · \(outcome.primaryModelId)")
                            .font(s.font(11.5, weight: .semibold))
                            .foregroundStyle(palette.accent)
                    }

                    Text(text)
                        .font(s.font(baseTransSize, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .lineSpacing(s.pt(4))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if controller.aiChoiceResult == .declinedOffline {
                HStack(alignment: .top, spacing: s.pt(9)) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(s.icon(14, weight: .semibold))
                        .foregroundStyle(palette.hlMasteredDot)
                        .padding(.top, s.pt(2))

                    Text(text)
                        .font(s.font(max(14, baseTransSize - 0.5), weight: .medium))
                        .foregroundStyle(palette.inkSecondary)
                        .lineSpacing(s.pt(4))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, s.pt(12))
                .padding(.vertical, s.pt(10))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            } else {
                Text(text)
                    .font(s.font(baseTransSize))
                    .foregroundStyle(palette.inkSecondary)
                    .lineSpacing(s.pt(4))
                    .opacity(isFocused ? 1.0 : 0.46)
                    .padding(.top, s.pt(isFocused ? 2 : 5))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - Unit 11 (Phase 4-3 #5): Proper Noun Recognition + Counterpart Lookup + Warm Callout

private struct OnboardingUnit11Card: View {
    @Environment(\.interfaceScale) private var uiScale

    let controller: OnboardingController
    let cursorTracker: SimulatedCursorPositionTracker
    let focusCardNamespace: Namespace.ID

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        let palette = controller.palette
        let baseBodySize = controller.selectedFontSize.bodyFontSize
        let isFocused = controller.focusedUnitIndex == 11
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: s.fontSize(baseBodySize), isFocused: isFocused)
        let isProperPhase = controller.phase == .properNounDemo
        let beat = controller.properNounDemoBeat
        let isLookupVisible = isProperPhase && beat >= .properNounLookupOpened

        let isCorefAntecedentActive = controller.phase == .coreferenceDemo && controller.coreferenceDemoBeat >= .coreferenceResolved
        let shouldReportAntecedent = controller.phase == .coreferenceDemo
        let properSelectedTerms: Set<String> = (isProperPhase && beat >= .cursorClickingProperNoun) ? ["Transformer"] : []
        let corefSequence: [String] = isCorefAntecedentActive ? OnboardingPhase43Fixtures.coreferenceSpec.targetSequence : []

        let isWordCursorMounted = isProperPhase && beat >= .translationExpanded && beat <= .properNounLookupOpened
        let wordCursorSpec: OnboardingWordCursorSpec? = isWordCursorMounted
            ? OnboardingWordCursorSpec(
                term: "Transformer",
                isMounted: true,
                hasArrived: beat >= .cursorApproachingProperNoun,
                isClicking: beat == .cursorClickingProperNoun,
                hasClicked: beat >= .properNounLookupOpened,
                opacity: (beat == .cursorApproachingProperNoun || beat == .cursorClickingProperNoun) ? 1.0 : 0.0,
                approachOffset: CGSize(width: 58, height: 34),
                anchorTarget: .unit11ProperNounWord
            )
            : nil

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: s.pt(14)) {
                OnboardingTokenizedSentenceView(
                    unit: OnboardingArticleFixture.unit11,
                    fontSize: fontSize,
                    fontWeight: .regular,
                    theme: controller.selectedTheme,
                    palette: palette,
                    properSelectedTerms: properSelectedTerms,
                    corefHighlightedSequence: corefSequence,
                    cursorSpec: wordCursorSpec,
                    cursorTracker: cursorTracker,
                    anchorReport: shouldReportAntecedent
                        ? OnboardingAnchorReportSpec(
                            term: "Transformer",
                            sequence: OnboardingPhase43Fixtures.coreferenceSpec.targetSequence,
                            key: .antecedentWord,
                            coordinateSpaceName: OnboardingReaderStageView.contentCoordinateSpaceName
                        )
                        : nil
                )
                .equatable()
                .opacity(isFocused ? 1.0 : (isCorefAntecedentActive ? 1.0 : onboardingDefaultUnfocusedOpacity(for: 11, controller: controller)))
                .frame(maxWidth: .infinity, alignment: .leading)

                if isFocused {
                    OnboardingSimulatedTranslateActionPills(
                        isTranslateActive: controller.isUnit11TranslationVisible || (isProperPhase && beat == .cursorClickingTranslate),
                        isClickingTranslate: isProperPhase && beat == .cursorClickingTranslate,
                        isCursorMounted: isProperPhase && beat <= .cursorApproachingProperNoun,
                        hasCursorArrived: beat >= .cursorApproachingTranslate,
                        hasCursorClicked: beat >= .translationExpanded,
                        cursorOpacity: (beat >= .cursorApproachingTranslate && beat <= .translationExpanded) ? 1.0 : 0.0,
                        palette: palette,
                        cursorTracker: cursorTracker,
                        anchorTarget: .unit11TranslateButton
                    )
                }
            }
            CollapsibleDrawer(
                isExpanded: controller.isUnit11TranslationVisible,
                openDuration: 0.24,
                closeDuration: 0.20,
                driftDistance: 8
            ) {
                onboardingRealStyleTranslationBlock(
                    text: OnboardingPhase43Fixtures.unit11Zh,
                    isFocused: isFocused,
                    baseBodySize: baseBodySize,
                    palette: palette,
                    s: s
                )
            }

            CollapsibleDrawer(
                isExpanded: isLookupVisible,
                openDuration: 0.28,
                closeDuration: 0.20,
                driftDistance: 8
            ) {
                OnboardingProperNounLookupTrayView(
                    spec: OnboardingPhase43Fixtures.transformerProperNounSpec,
                    palette: palette
                )
                .equatable()
                .padding(.top, s.pt(14))
            }
        }
        .onboardingUnitCardChrome(isFocused: isFocused, palette: palette, namespace: focusCardNamespace, s: s)
    }
}

// MARK: - Unit 12 (Phase 4-3 #6): Cross-Sentence Coreference Resolution + Warm Callout

private struct OnboardingUnit12Card: View {
    @Environment(\.interfaceScale) private var uiScale

    let controller: OnboardingController
    let cursorTracker: SimulatedCursorPositionTracker
    let focusCardNamespace: Namespace.ID

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var connectedModelId: String? {
        if case let .connected(outcome) = controller.aiChoiceResult {
            return outcome.primaryModelId
        }
        return nil
    }

    var body: some View {
        let palette = controller.palette
        let baseBodySize = controller.selectedFontSize.bodyFontSize
        let isFocused = controller.focusedUnitIndex == 12
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: s.fontSize(baseBodySize), isFocused: isFocused)
        let isCorefPhase = controller.phase == .coreferenceDemo
        let beat = controller.coreferenceDemoBeat
        let isCorefResolved = isCorefPhase && beat >= .coreferenceResolved

        let corefTerms: Set<String> = (isCorefPhase && beat >= .cursorClickingPronoun) ? ["It"] : []
        let isWordCursorMounted = isCorefPhase && beat >= .translationExpanded && beat <= .coreferenceResolved
        let wordCursorSpec: OnboardingWordCursorSpec? = isWordCursorMounted
            ? OnboardingWordCursorSpec(
                term: "It",
                isMounted: true,
                hasArrived: beat >= .cursorApproachingPronoun,
                isClicking: beat == .cursorClickingPronoun,
                hasClicked: beat >= .coreferenceResolved,
                opacity: (beat == .cursorApproachingPronoun || beat == .cursorClickingPronoun) ? 1.0 : 0.0,
                approachOffset: CGSize(width: 48, height: 30),
                anchorTarget: .unit12PronounWord
            )
            : nil

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: s.pt(14)) {
                OnboardingTokenizedSentenceView(
                    unit: OnboardingArticleFixture.unit12,
                    fontSize: fontSize,
                    fontWeight: .regular,
                    theme: controller.selectedTheme,
                    palette: palette,
                    corefHighlightedTerms: corefTerms,
                    cursorSpec: wordCursorSpec,
                    cursorTracker: cursorTracker,
                    anchorReport: isCorefPhase
                        ? OnboardingAnchorReportSpec(
                            term: "It",
                            key: .pronounWord,
                            coordinateSpaceName: OnboardingReaderStageView.contentCoordinateSpaceName
                        )
                        : nil
                )
                .equatable()
                .opacity(isFocused ? 1.0 : onboardingDefaultUnfocusedOpacity(for: 12, controller: controller))
                .frame(maxWidth: .infinity, alignment: .leading)

                if isFocused {
                    OnboardingSimulatedTranslateActionPills(
                        isTranslateActive: controller.isUnit12TranslationVisible || (isCorefPhase && beat == .cursorClickingTranslate),
                        isClickingTranslate: isCorefPhase && beat == .cursorClickingTranslate,
                        isCursorMounted: isCorefPhase && beat <= .cursorApproachingPronoun,
                        hasCursorArrived: beat >= .cursorApproachingTranslate,
                        hasCursorClicked: beat >= .translationExpanded,
                        cursorOpacity: (beat >= .cursorApproachingTranslate && beat <= .translationExpanded) ? 1.0 : 0.0,
                        palette: palette,
                        cursorTracker: cursorTracker,
                        anchorTarget: .unit12TranslateButton
                    )
                }
            }
            .background {
                if isCorefPhase && isFocused {
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: OnboardingUnit12SectionFramesPreferenceKey.self,
                            value: [.sentence: geo.frame(in: .named(OnboardingReaderStageView.contentCoordinateSpaceName))]
                        )
                    }
                }
            }

            CollapsibleDrawer(
                isExpanded: controller.isUnit12TranslationVisible,
                openDuration: 0.24,
                closeDuration: 0.20,
                driftDistance: 8
            ) {
                onboardingRealStyleTranslationBlock(
                    text: OnboardingPhase43Fixtures.unit12Zh,
                    isFocused: isFocused,
                    baseBodySize: baseBodySize,
                    palette: palette,
                    s: s
                )
            }
            .background {
                if isCorefPhase && isFocused && controller.isUnit12TranslationVisible {
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: OnboardingUnit12SectionFramesPreferenceKey.self,
                            value: [.translation: geo.frame(in: .named(OnboardingReaderStageView.contentCoordinateSpaceName))]
                        )
                    }
                }
            }

            CollapsibleDrawer(
                isExpanded: isCorefResolved,
                openDuration: 0.28,
                closeDuration: 0.20,
                driftDistance: 8
            ) {
                OnboardingCoreferenceLookupTrayView(
                    spec: OnboardingPhase43Fixtures.coreferenceSpec,
                    connectedModelId: connectedModelId,
                    palette: palette
                )
                .equatable()
                .padding(.top, s.pt(14))
            }
            .background {
                if isCorefPhase && isFocused && isCorefResolved {
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: OnboardingUnit12SectionFramesPreferenceKey.self,
                            value: [.tray: geo.frame(in: .named(OnboardingReaderStageView.contentCoordinateSpaceName))]
                        )
                    }
                }
            }
        }
        .onboardingUnitCardChrome(isFocused: isFocused, palette: palette, namespace: focusCardNamespace, s: s, topPadding: 8)
    }
}

// MARK: - Phase 4-3 Outro Appendix: English README Text (Images/GIFs Excluded)

private struct OnboardingReadmeAppendixView: View, Equatable {
    @Environment(\.interfaceScale) private var uiScale

    let selectedTheme: AppTheme
    let baseBodySize: CGFloat
    let isGliding: Bool
    let palette: ThemePalette

    nonisolated static func == (lhs: OnboardingReadmeAppendixView, rhs: OnboardingReadmeAppendixView) -> Bool {
        lhs.selectedTheme == rhs.selectedTheme &&
        lhs.baseBodySize == rhs.baseBodySize &&
        lhs.isGliding == rhs.isGliding
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: s.pt(10)) {
            ForEach(OnboardingPhase43Fixtures.readmeAppendixBlocks) { block in
                blockView(block)
                    .id(OnboardingReaderStageView.readmeBlockScrollID(block.id))
            }
        }
        .padding(.horizontal, s.pt(18))
        .padding(.top, s.pt(4))
        .animation(.easeOut(duration: 0.28), value: isGliding)
    }

    @ViewBuilder
    private func blockView(_ block: OnboardingReadmeBlock) -> some View {
        let scaledBody = s.fontSize(baseBodySize)
        switch block.kind {
        case .heading2:
            Text(block.text)
                .font(.system(
                    size: RichFontMetrics.fontSize(for: .heading(2), baseBodySize: scaledBody, isFocused: false),
                    weight: .semibold,
                    design: .serif
                ))
                .foregroundStyle(palette.inkPrimary)
                .opacity(isGliding ? 0.92 : RichFontMetrics.unfocusedOpacity(for: .heading(2)))
                .padding(.top, s.pt(16))
                .padding(.bottom, s.pt(2))

        case .heading3:
            Text(block.text)
                .font(.system(
                    size: RichFontMetrics.fontSize(for: .heading(3), baseBodySize: scaledBody, isFocused: false),
                    weight: .semibold,
                    design: .serif
                ))
                .foregroundStyle(palette.inkPrimary)
                .opacity(isGliding ? 0.88 : RichFontMetrics.unfocusedOpacity(for: .heading(3)))
                .padding(.top, s.pt(10))

        case .paragraph:
            Text(block.text)
                .font(.system(
                    size: RichFontMetrics.fontSize(for: .paragraph, baseBodySize: scaledBody, isFocused: false),
                    weight: .regular,
                    design: .serif
                ))
                .foregroundStyle(palette.inkPrimary)
                .lineSpacing(s.pt(5))
                .opacity(isGliding ? 0.82 : RichFontMetrics.unfocusedOpacity(for: .paragraph))
                .fixedSize(horizontal: false, vertical: true)

        case .bullet:
            HStack(alignment: .top, spacing: s.pt(10)) {
                Text("•")
                    .font(.system(
                        size: RichFontMetrics.fontSize(for: .listItem, baseBodySize: scaledBody, isFocused: false),
                        weight: .semibold,
                        design: .serif
                    ))
                    .foregroundStyle(palette.inkMuted)

                bulletText(block, scaledBody: scaledBody)
                    .lineSpacing(s.pt(5))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .opacity(isGliding ? 0.82 : RichFontMetrics.unfocusedOpacity(for: .listItem))
            .padding(.leading, s.pt(4))

        case .quote:
            HStack(alignment: .top, spacing: s.pt(12)) {
                RoundedRectangle(cornerRadius: s.pt(2))
                    .fill(selectedTheme.richQuoteBarColor)
                    .frame(width: s.pt(3))

                bulletText(block, scaledBody: scaledBody)
                    .lineSpacing(s.pt(5))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, s.pt(6))
            .padding(.leading, s.pt(4))
            .opacity(isGliding ? 0.80 : RichFontMetrics.unfocusedOpacity(for: .quote))

        case .codeBlock:
            Text(block.text)
                .font(s.font(max(12.5, baseBodySize * 0.66), weight: .regular, design: .monospaced))
                .foregroundStyle(palette.inkPrimary)
                .lineSpacing(s.pt(4))
                .padding(.horizontal, s.pt(14))
                .padding(.vertical, s.pt(11))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(selectedTheme.richCodeBackground, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
                .opacity(isGliding ? 0.84 : 0.48)
                .padding(.vertical, s.pt(4))
        }
    }

    private func bulletText(_ block: OnboardingReadmeBlock, scaledBody: CGFloat) -> Text {
        let size = RichFontMetrics.fontSize(for: .listItem, baseBodySize: scaledBody, isFocused: false)
        if let leadBold = block.leadBold, !leadBold.isEmpty {
            return Text("\(leadBold): ")
                .font(.system(size: size, weight: .semibold, design: .serif))
                .foregroundStyle(palette.inkPrimary)
            + Text(block.text)
                .font(.system(size: size, weight: .regular, design: .serif))
                .foregroundStyle(palette.inkPrimary)
        }
        return Text(block.text)
            .font(.system(size: size, weight: .regular, design: .serif))
            .foregroundStyle(palette.inkPrimary)
    }
}
