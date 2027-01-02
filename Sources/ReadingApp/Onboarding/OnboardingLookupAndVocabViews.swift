import ReadingCore
import SwiftUI

// MARK: - Mechanical Keycap Badge

/// 導覽快捷鍵機械鍵帽標籤（支援 `T`、`R`、`↓`、`1`、`2`、`3`、`←`、`→` 與選填說明文字）。
public struct OnboardingKeycapBadge: View, Equatable {
    @Environment(\.interfaceScale) private var uiScale

    public let label: String
    public var caption: String?
    public var isHighlighted: Bool
    public let palette: ThemePalette

    public nonisolated static func == (lhs: OnboardingKeycapBadge, rhs: OnboardingKeycapBadge) -> Bool {
        lhs.label == rhs.label &&
        lhs.caption == rhs.caption &&
        lhs.isHighlighted == rhs.isHighlighted &&
        lhs.palette.windowTitlebarHex == rhs.palette.windowTitlebarHex
    }

    public init(
        label: String,
        caption: String? = nil,
        isHighlighted: Bool = false,
        palette: ThemePalette
    ) {
        self.label = label
        self.caption = caption
        self.isHighlighted = isHighlighted
        self.palette = palette
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    public var body: some View {
        if let caption, !caption.isEmpty {
            HStack(spacing: s.pt(6)) {
                keycapPill
                Text(caption)
                    .font(s.font(12, weight: isHighlighted ? .semibold : .medium))
                    .foregroundStyle(isHighlighted ? palette.accent : palette.inkSecondary)
                    .lineLimit(1)
            }
        } else {
            keycapPill
        }
    }

    private var keycapPill: some View {
        Text(label)
            .font(s.font(11.5, weight: .bold, design: .monospaced))
            .foregroundStyle(isHighlighted ? palette.accent : palette.inkPrimary)
            .padding(.horizontal, s.pt(label.count > 1 ? 6.5 : 6))
            .frame(minWidth: s.pt(22), minHeight: s.pt(21))
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: s.pt(5.5), style: .continuous)
                        .fill(palette.bgSurface)
                    if isHighlighted {
                        RoundedRectangle(cornerRadius: s.pt(5.5), style: .continuous)
                            .fill(palette.accentSoft.opacity(0.62))
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(5.5), style: .continuous)
                    .stroke(
                        isHighlighted ? palette.accent.opacity(0.78) : palette.borderStrong,
                        lineWidth: 1
                    )
            )
            .background(
                RoundedRectangle(cornerRadius: s.pt(5.5), style: .continuous)
                    .fill(isHighlighted ? palette.accent.opacity(0.38) : palette.borderStrong)
                    .offset(y: s.pt(1.8))
            )
            .shadow(
                color: isHighlighted ? palette.accent.opacity(0.16) : palette.cardShadow,
                radius: s.pt(isHighlighted ? 4 : 1.5),
                x: 0,
                y: s.pt(1)
            )
    }
}

// MARK: - Inline Lookup Tray (Matches Real LookupTrayView)

/// 導覽句下查詞區「+ 加入單字庫」按鈕模擬鼠標覆蓋層規格。
struct OnboardingAddVocabCursorSpec: Equatable {
    let isMounted: Bool
    let hasArrived: Bool
    let isClicking: Bool
    let hasClicked: Bool
    let opacity: Double
    let approachOffset: CGSize
    let anchorTarget: SimulatedCursorPositionTracker.Target
}

/// 導覽句下查詞區元件：忠實對齊主程式 `LookupTrayView` 的雙欄細線分割、加入單字庫、熟悉度三段滑動控制、多包一字列與當句語境卡片。
public struct OnboardingInlineLookupTrayView: View, Equatable {
    @Environment(\.interfaceScale) private var uiScale

    public let spec: OnboardingLookupCardSpec
    public var familiarity: Familiarity?
    public var showFamiliarityControl: Bool
    public var activeFamiliarityKeycap: Int?
    public var showArrowKeycapsHint: Bool
    public var isExpandRightInteractive: Bool
    public var isWindowAttached: Bool
    public let palette: ThemePalette
    public var onExpandRight: (() -> Void)?
    var addVocabCursor: OnboardingAddVocabCursorSpec? = nil
    var cursorTracker: SimulatedCursorPositionTracker? = nil

    public nonisolated static func == (lhs: OnboardingInlineLookupTrayView, rhs: OnboardingInlineLookupTrayView) -> Bool {
        lhs.spec == rhs.spec &&
        lhs.familiarity == rhs.familiarity &&
        lhs.showFamiliarityControl == rhs.showFamiliarityControl &&
        lhs.activeFamiliarityKeycap == rhs.activeFamiliarityKeycap &&
        lhs.showArrowKeycapsHint == rhs.showArrowKeycapsHint &&
        lhs.isExpandRightInteractive == rhs.isExpandRightInteractive &&
        lhs.isWindowAttached == rhs.isWindowAttached &&
        lhs.addVocabCursor == rhs.addVocabCursor &&
        lhs.palette.windowTitlebarHex == rhs.palette.windowTitlebarHex
    }

    public init(
        spec: OnboardingLookupCardSpec,
        familiarity: Familiarity? = nil,
        showFamiliarityControl: Bool = false,
        activeFamiliarityKeycap: Int? = nil,
        showArrowKeycapsHint: Bool = false,
        isExpandRightInteractive: Bool = false,
        isWindowAttached: Bool = true,
        palette: ThemePalette,
        onExpandRight: (() -> Void)? = nil
    ) {
        self.spec = spec
        self.familiarity = familiarity
        self.showFamiliarityControl = showFamiliarityControl
        self.activeFamiliarityKeycap = activeFamiliarityKeycap
        self.showArrowKeycapsHint = showArrowKeycapsHint
        self.isExpandRightInteractive = isExpandRightInteractive
        self.isWindowAttached = isWindowAttached
        self.palette = palette
        self.onExpandRight = onExpandRight
        self.addVocabCursor = nil
        self.cursorTracker = nil
    }

    init(
        spec: OnboardingLookupCardSpec,
        familiarity: Familiarity? = nil,
        showFamiliarityControl: Bool = false,
        activeFamiliarityKeycap: Int? = nil,
        showArrowKeycapsHint: Bool = false,
        isExpandRightInteractive: Bool = false,
        isWindowAttached: Bool = true,
        addVocabCursor: OnboardingAddVocabCursorSpec? = nil,
        cursorTracker: SimulatedCursorPositionTracker? = nil,
        palette: ThemePalette,
        onExpandRight: (() -> Void)? = nil
    ) {
        self.spec = spec
        self.familiarity = familiarity
        self.showFamiliarityControl = showFamiliarityControl
        self.activeFamiliarityKeycap = activeFamiliarityKeycap
        self.showArrowKeycapsHint = showArrowKeycapsHint
        self.isExpandRightInteractive = isExpandRightInteractive
        self.isWindowAttached = isWindowAttached
        self.addVocabCursor = addVocabCursor
        self.cursorTracker = cursorTracker
        self.palette = palette
        self.onExpandRight = onExpandRight
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var shouldPulseExpandRight: Bool {
        isWindowAttached && isExpandRightInteractive
    }

    private var hasTopPhraseBar: Bool {
        spec.showExpandButtons || spec.isPhrase || showArrowKeycapsHint
            || spec.phraseCandidateDisplayForm != nil || spec.singleWordDisplayForm != nil
    }

    private var shouldShowFamiliaritySegment: Bool {
        familiarity != nil || showFamiliarityControl
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let banner = spec.topHintBanner, !banner.isEmpty {
                topHintBannerStrip(banner)
                    .padding(.bottom, s.pt(12))
            }

            if hasTopPhraseBar {
                phraseSelectionBar
                    .zIndex(20)
                    .padding(.bottom, s.pt(12))
                Divider()
                    .overlay(palette.borderHairline)
                    .padding(.bottom, s.pt(12))
            }

            headerBar
                .zIndex(20)

            if spec.showTagPill {
                tagPillRow
                    .padding(.top, s.pt(9))
            }

            if let root = spec.rootBreakdown {
                rootBreakdownCard(root)
                    .padding(.top, s.pt(11))
            }

            Divider()
                .overlay(palette.borderHairline)
                .padding(.vertical, s.pt(12))

            OnboardingInlineLookupColumnsView(
                spec: spec,
                palette: palette
            )
            .equatable()
        }
        .padding(.horizontal, s.pt(22))
        .padding(.vertical, s.pt(18))
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24), value: spec.headword)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24), value: shouldShowFamiliaritySegment)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.22), value: familiarity)
        .animation(.easeOut(duration: 0.18), value: activeFamiliarityKeycap)
        .animation(.easeOut(duration: 0.20), value: showArrowKeycapsHint)
    }

    private var tagPillRow: some View {
        HStack(spacing: s.pt(4)) {
            Image(systemName: "plus")
                .font(s.icon(9.5, weight: .semibold))
            Text("加上標籤")
                .font(s.font(10.5, weight: .medium))
        }
        .foregroundStyle(palette.inkMuted)
        .padding(.horizontal, s.pt(9))
        .padding(.vertical, s.pt(4))
        .background(palette.bgSurface, in: Capsule())
        .overlay(Capsule().stroke(palette.borderHairline, lineWidth: 1))
    }

    private func rootBreakdownCard(_ root: OnboardingLookupRootSpec) -> some View {
        VStack(alignment: .leading, spacing: s.pt(root.isExpandedByDefault ? 7 : 5)) {
            HStack(spacing: s.pt(6)) {
                Text(root.sectionTitle)
                    .font(s.font(11, weight: .bold))
                    .foregroundStyle(palette.inkSecondary)

                Text(root.rootPillLabel)
                    .font(s.font(10.5, weight: .bold))
                    .foregroundStyle(palette.rootActiveInk)
                    .padding(.horizontal, s.pt(7))
                    .padding(.vertical, s.pt(2.5))
                    .background(palette.rootActiveBg, in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous))

                Text("+")
                    .font(s.font(11, weight: .semibold))
                    .foregroundStyle(palette.inkMuted)

                Text(root.affixPillLabel)
                    .font(s.font(10.5, weight: .medium))
                    .foregroundStyle(palette.affixInk)
                    .padding(.horizontal, s.pt(7))
                    .padding(.vertical, s.pt(2.5))
                    .background(palette.affixBg, in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                            .stroke(palette.affixBorder, lineWidth: 1)
                    )

                if root.isExpandedByDefault {
                    Text(root.summaryGloss)
                        .font(s.font(11))
                        .foregroundStyle(palette.inkSecondary)
                        .lineLimit(1)
                    Spacer(minLength: s.pt(4))
                    Text("收合")
                        .font(s.font(10.5, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .padding(.horizontal, s.pt(7))
                        .padding(.vertical, s.pt(2.5))
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                                .stroke(palette.borderHairline, lineWidth: 1)
                        )
                } else {
                    Spacer(minLength: s.pt(4))
                    Text("展開同詞素家族 ›")
                        .font(s.font(10.5, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                }
            }

            if root.isExpandedByDefault {
                if !root.highFreqWords.isEmpty {
                    HStack(spacing: s.pt(6)) {
                        Text("高頻詞典詞：")
                            .font(s.font(10.5))
                            .foregroundStyle(palette.inkMuted)
                        ForEach(Array(root.highFreqWords.enumerated()), id: \.offset) { _, item in
                            Text("\(item.word) \(item.zh) +")
                                .font(s.font(10.5, weight: .medium))
                                .foregroundStyle(palette.inkPrimary)
                                .padding(.horizontal, s.pt(7))
                                .padding(.vertical, s.pt(2.5))
                                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                                        .stroke(palette.borderHairline, lineWidth: 1)
                                )
                        }
                        Spacer(minLength: 0)
                    }
                }

                if !root.cognateVariants.isEmpty {
                    HStack(spacing: s.pt(6)) {
                        Text("同源變體：")
                            .font(s.font(10.5))
                            .foregroundStyle(palette.inkMuted)
                        ForEach(Array(root.cognateVariants.enumerated()), id: \.offset) { _, variant in
                            Text(variant.label)
                                .font(s.font(10.5, weight: variant.isActive ? .bold : .medium))
                                .foregroundStyle(variant.isActive ? palette.variantActiveInk : palette.variantInk)
                                .padding(.horizontal, s.pt(7))
                                .padding(.vertical, s.pt(2.5))
                                .background(
                                    variant.isActive ? palette.variantActiveBg : palette.variantBg,
                                    in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                                        .stroke(variant.isActive ? Color.clear : palette.variantBorder, lineWidth: 1)
                                )
                        }
                        Spacer(minLength: 0)
                    }
                }
            } else {
                Text(root.summaryGloss)
                    .font(s.font(10.5))
                    .foregroundStyle(palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, s.pt(11))
        .padding(.vertical, s.pt(8.5))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(root.isExpandedByDefault ? 9 : 8), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(root.isExpandedByDefault ? 9 : 8), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    // MARK: - Top Hint Banner & Phrase Bar

    private func topHintBannerStrip(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
            Image(systemName: "sparkles")
                .font(s.icon(11.5, weight: .semibold))
                .foregroundStyle(palette.accent)
            Text(text)
                .font(s.font(12.5, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, s.pt(11))
        .padding(.vertical, s.pt(7.5))
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                .stroke(palette.accent.opacity(0.22), lineWidth: 1)
        )
    }

    // @elyx .scratch/phase7-6-onboarding-redesign/phase7-6-onboarding-flow.elyx#s11Unit9SingleWord
    private var phraseSelectionBar: some View {
        HStack(spacing: s.pt(8)) {
            if let phraseForm = spec.phraseCandidateDisplayForm,
               let wordForm = spec.singleWordDisplayForm {
                HStack(spacing: s.pt(2)) {
                    let isPhraseActive = spec.isPhrase
                    Button {
                        if !isPhraseActive, isExpandRightInteractive {
                            onExpandRight?()
                        }
                    } label: {
                        HStack(spacing: s.pt(5)) {
                            Circle()
                                .fill(isPhraseActive ? palette.phraseInk : palette.accent)
                                .frame(width: s.pt(6), height: s.pt(6))
                            Text("片語：\(phraseForm)")
                                .font(s.font(12, weight: isPhraseActive ? .bold : .regular))
                                .foregroundStyle(isPhraseActive ? palette.phraseInk : palette.inkSecondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, s.pt(10))
                        .padding(.vertical, s.pt(4))
                        .background(
                            isPhraseActive ? palette.bgSurface : Color.clear,
                            in: Capsule()
                        )
                        .shadow(color: isPhraseActive ? palette.cardShadow : .clear, radius: s.pt(2), y: s.pt(1))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .pointingHandHover()

                    Text("單字：\(wordForm)")
                        .font(s.font(12, weight: !spec.isPhrase ? .bold : .regular))
                        .foregroundStyle(!spec.isPhrase ? palette.accent : palette.inkSecondary)
                        .lineLimit(1)
                        .padding(.horizontal, s.pt(10))
                        .padding(.vertical, s.pt(4))
                        .background(
                            !spec.isPhrase ? palette.bgSurface : Color.clear,
                            in: Capsule()
                        )
                        .shadow(color: !spec.isPhrase ? palette.cardShadow : .clear, radius: s.pt(2), y: s.pt(1))
                }
                .padding(s.pt(2.5))
                .background(palette.bgHover, in: Capsule())
                .overlay(Capsule().stroke(palette.borderHairline, lineWidth: 1))
            } else if spec.isPhrase {
                Text("片語：\(spec.headword)")
                    .font(s.font(12.5, weight: .semibold))
                    .foregroundStyle(palette.phraseInk)
                    .lineLimit(1)
                    .padding(.horizontal, s.pt(11))
                    .padding(.vertical, s.pt(4))
                    .background(palette.phraseBg, in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(palette.phraseBorder.opacity(0.55), lineWidth: 1)
                    )
            }

            Spacer(minLength: s.pt(8))

            if spec.showExpandButtons {
                HStack(spacing: s.pt(6)) {
                    Text("← 多包一字")
                        .font(s.font(12, weight: .medium))
                        .foregroundStyle(palette.inkSecondary)
                        .padding(.horizontal, s.pt(8))
                        .padding(.vertical, s.pt(4))
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                        .opacity(isExpandRightInteractive ? 0.55 : 1.0)

                    if isExpandRightInteractive {
                        Button {
                            onExpandRight?()
                        } label: {
                            expandRightButtonLabel
                        }
                        .buttonStyle(.plain)
                        .pointingHandHover()
                        .help("向右多包一個單字成片語 (→)")
                    } else {
                        expandRightButtonLabel
                    }
                }
            }
        }
    }

    private var expandRightButtonLabel: some View {
        OnboardingExpandRightButtonLabel(
            isInteractive: isExpandRightInteractive,
            shouldPulse: shouldPulseExpandRight,
            palette: palette
        )
    }

    // MARK: - Header Row

    private var headerBar: some View {
        HStack(alignment: .center, spacing: s.pt(14)) {
            HStack(alignment: .center, spacing: s.pt(8)) {
                Text(spec.headword)
                    .font(s.font(22, weight: .bold, design: .serif))
                    .foregroundStyle(palette.inkPrimary)

                if !spec.ipa.isEmpty {
                    Text(spec.ipa)
                        .font(s.font(13.5, design: .monospaced))
                        .foregroundStyle(palette.inkMuted)
                }

                Image(systemName: "speaker.wave.2")
                    .font(s.icon(13.5, weight: .medium))
                    .foregroundStyle(palette.inkMuted)
                    .frame(width: s.pt(28), height: s.pt(28))
                    .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
            }

            Spacer(minLength: s.pt(8))

            HStack(alignment: (shouldShowFamiliaritySegment && activeFamiliarityKeycap != nil) ? .bottom : .center, spacing: s.pt(8)) {
                if shouldShowFamiliaritySegment {
                    VStack(alignment: .center, spacing: s.pt(5)) {
                        if let activeKey = activeFamiliarityKeycap {
                            HStack(spacing: 0) {
                                ForEach(1...3, id: \.self) { number in
                                    OnboardingKeycapBadge(
                                        label: "\(number)",
                                        isHighlighted: activeKey == number,
                                        palette: palette
                                    )
                                    .frame(maxWidth: .infinity)
                                }
                            }
                            .frame(width: s.pt(196))
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        FamiliaritySegmentedControl(
                            current: familiarity,
                            palette: palette,
                            compact: true
                        ) { _ in }
                        .frame(width: s.pt(196))
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .trailing)))
                } else {
                    let isClickingAdd = addVocabCursor?.isClicking == true
                    HStack(spacing: s.pt(5)) {
                        Image(systemName: "plus")
                            .font(s.icon(12, weight: .bold))
                        Text("加入單字庫")
                            .font(s.font(13.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, s.pt(12))
                    .padding(.vertical, s.pt(7))
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                    .scaleEffect(isClickingAdd ? 0.94 : 1.0)
                    .animation(.easeOut(duration: 0.14), value: isClickingAdd)
                    .overlay(alignment: .center) {
                        if let cursor = addVocabCursor, let tracker = cursorTracker {
                            OnboardingSimulatedCursorOverlay(
                                isMounted: cursor.isMounted,
                                hasArrived: cursor.hasArrived,
                                isClicking: cursor.isClicking,
                                hasClicked: cursor.hasClicked,
                                opacity: cursor.opacity,
                                approachOffset: cursor.approachOffset,
                                palette: palette,
                                cursorTracker: tracker,
                                anchorTarget: cursor.anchorTarget
                            )
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .trailing)))
                }

                Image(systemName: "ellipsis")
                    .font(s.icon(14, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: s.pt(28), height: s.pt(28))
                    .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))

                Image(systemName: "xmark")
                    .font(s.icon(12, weight: .semibold))
                    .foregroundStyle(palette.inkMuted)
                    .frame(width: s.pt(28), height: s.pt(28))
                    .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
            }
        }
    }

}

/// 隔離查詞區左右兩欄靜態內容（釋義、例句、詞形變化、關聯字）：
/// 切換 1/2/3 熟悉度鍵帽或「多包一字 →」提示時，左右兩欄與內部 WrappingFlowLayout 零重算。
private struct OnboardingInlineLookupColumnsView: View, Equatable {
    @Environment(\.interfaceScale) private var uiScale

    let spec: OnboardingLookupCardSpec
    let palette: ThemePalette

    nonisolated static func == (lhs: OnboardingInlineLookupColumnsView, rhs: OnboardingInlineLookupColumnsView) -> Bool {
        lhs.spec == rhs.spec &&
        lhs.palette.windowTitlebarHex == rhs.palette.windowTitlebarHex
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var hasRightColumnContent: Bool {
        !spec.inflections.isEmpty || !spec.posFamily.isEmpty || !spec.synonyms.isEmpty
    }

    var body: some View {
        if hasRightColumnContent {
            HStack(alignment: .top, spacing: s.pt(22)) {
                leftColumn
                    .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(width: 1)

                rightColumn
                    .frame(width: s.pt(274), alignment: .leading)
            }
        } else {
            leftColumn
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Left Column (Contextual Sense, Definitions & Example)

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: s.pt(12)) {
            if let senseZh = spec.contextualSenseZh, !senseZh.isEmpty {
                contextualSenseCard(senseZh: senseZh)
            }

            if !spec.definitions.isEmpty {
                VStack(alignment: .leading, spacing: s.pt(7)) {
                    ForEach(Array(spec.definitions.enumerated()), id: \.offset) { _, def in
                        HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                            if !def.pos.isEmpty {
                                Text(def.pos)
                                    .font(s.font(12.5, weight: .semibold))
                                    .foregroundStyle(spec.isPhrase ? palette.phraseInk : palette.accent)
                                    .frame(minWidth: s.pt(24), alignment: .leading)
                            }
                            Text(def.zh.isEmpty ? def.en : def.zh)
                                .font(s.font(14.5, weight: .medium))
                                .foregroundStyle(palette.inkPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            if !spec.examples.isEmpty {
                VStack(alignment: .leading, spacing: s.pt(6)) {
                    ForEach(Array(spec.examples.enumerated()), id: \.offset) { _, ex in
                        VStack(alignment: .leading, spacing: s.pt(2)) {
                            Text(
                                onboardingHighlightedExample(
                                    ex.english,
                                    headword: ex.highlightTerm,
                                    inflections: spec.inflections.map(\.form),
                                    isPhrase: spec.isPhrase,
                                    fontSize: s.fontSize(12.5),
                                    isSerif: false,
                                    palette: palette
                                )
                            )
                            .lineSpacing(s.pt(2))
                            .fixedSize(horizontal: false, vertical: true)
                            if !ex.zh.isEmpty {
                                Text(ex.zh)
                                    .font(s.font(11.5))
                                    .foregroundStyle(palette.inkMuted)
                            }
                        }
                        .padding(.leading, s.pt(10))
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(palette.borderStrong)
                                .frame(width: s.pt(2))
                        }
                    }
                }
                .padding(.top, s.pt(2))
            } else if !spec.exampleEn.isEmpty {
                VStack(alignment: .leading, spacing: s.pt(3)) {
                    Text(
                        onboardingHighlightedExample(
                            spec.exampleEn,
                            headword: spec.headword,
                            inflections: spec.inflections.map(\.form),
                            isPhrase: spec.isPhrase,
                            fontSize: s.fontSize(14),
                            isSerif: false,
                            palette: palette
                        )
                    )
                    .lineSpacing(s.pt(2))
                    .fixedSize(horizontal: false, vertical: true)

                    if !spec.exampleZh.isEmpty {
                        Text(spec.exampleZh)
                            .font(s.font(13))
                            .foregroundStyle(palette.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.leading, s.pt(11))
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(palette.borderStrong)
                        .frame(width: s.pt(2))
                }
                .padding(.top, s.pt(2))
            }
        }
    }

    private func contextualSenseCard(senseZh: String) -> some View {
        let tintColor = spec.isPhrase ? palette.phraseInk : palette.accent
        let badgeBg = spec.isPhrase ? palette.phraseBg : palette.accentSoft

        return VStack(alignment: .leading, spacing: s.pt(7)) {
            HStack(alignment: .center, spacing: s.pt(10)) {
                HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                    if let pos = spec.contextualSensePos, !pos.isEmpty {
                        Text(pos)
                            .font(s.font(12, weight: .bold))
                            .foregroundStyle(tintColor)
                    }
                    Text(senseZh)
                        .font(s.font(13, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: s.pt(4))
                Image(systemName: "arrow.clockwise")
                    .font(s.icon(11.5, weight: .medium))
                    .foregroundStyle(palette.inkMuted)
            }

            if let nuance = spec.contextualNuanceZh, !nuance.isEmpty {
                Rectangle()
                    .fill(palette.borderHairline.opacity(0.65))
                    .frame(height: 1)

                HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                    Text("意")
                        .font(s.font(10.5, weight: .bold))
                        .foregroundStyle(tintColor)
                        .frame(width: s.pt(20), height: s.pt(18), alignment: .center)
                        .background(badgeBg, in: RoundedRectangle(cornerRadius: s.pt(4), style: .continuous))
                    Text(nuance)
                        .font(s.font(12, weight: .medium))
                        .foregroundStyle(palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, s.pt(11))
        .padding(.vertical, s.pt(9))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(color: palette.cardShadow, radius: s.pt(4), x: 0, y: s.pt(1))
    }

    // MARK: - Right Column (Inflections & Related Words)

    private var rightColumn: some View {
        VStack(alignment: .leading, spacing: s.pt(12)) {
            if !spec.inflections.isEmpty {
                VStack(alignment: .leading, spacing: s.pt(7)) {
                    sectionHeader(title: "詞形變化", count: spec.inflections.count)

                    WrappingFlowLayout(horizontalSpacing: s.pt(8), verticalSpacing: s.pt(6)) {
                        ForEach(Array(spec.inflections.enumerated()), id: \.offset) { _, infl in
                            HStack(spacing: s.pt(4)) {
                                Text(infl.label)
                                    .font(s.font(12))
                                    .foregroundStyle(palette.inkMuted)
                                Text(infl.form)
                                    .font(s.font(12.5, weight: .semibold))
                                    .foregroundStyle(palette.inkPrimary)
                            }
                            .padding(.horizontal, s.pt(8))
                            .padding(.vertical, s.pt(4))
                            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                    .stroke(palette.borderHairline, lineWidth: 1)
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            let relatedCount = spec.posFamily.count + spec.synonyms.count
            if relatedCount > 0 {
                VStack(alignment: .leading, spacing: s.pt(8)) {
                    sectionHeader(title: "關聯字", count: relatedCount)

                    if !spec.posFamily.isEmpty {
                        relatedGroupBlock(title: "其他詞性", items: spec.posFamily)
                    }
                    if !spec.synonyms.isEmpty {
                        relatedGroupBlock(title: "語意相近", items: spec.synonyms)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sectionHeader(title: String, count: Int) -> some View {
        HStack(spacing: s.pt(6)) {
            Image(systemName: "chevron.down")
                .font(s.icon(10, weight: .semibold))
                .foregroundStyle(palette.inkMuted)
            Text(title)
                .font(s.font(13, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)
            Text("(\(count))")
                .font(s.font(12))
                .foregroundStyle(palette.inkMuted)
                .monospacedDigit()
            Spacer(minLength: 0)
        }
    }

    private func relatedGroupBlock(title: String, items: [OnboardingLexiconRelatedWord]) -> some View {
        VStack(alignment: .leading, spacing: s.pt(6)) {
            Text(title)
                .font(s.font(12, weight: .medium))
                .foregroundStyle(palette.inkMuted)

            WrappingFlowLayout(horizontalSpacing: s.pt(7), verticalSpacing: s.pt(7)) {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: s.pt(5)) {
                        Text(item.english)
                            .font(s.font(13, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)
                        if !item.zhBrief.isEmpty {
                            Text(item.zhBrief)
                                .font(s.font(12.5))
                                .foregroundStyle(palette.inkSecondary)
                        }
                        if !item.pos.isEmpty {
                            Text(item.pos)
                                .font(s.font(12, weight: .medium))
                                .foregroundStyle(palette.accent)
                        }
                    }
                    .padding(.horizontal, s.pt(9))
                    .padding(.vertical, s.pt(5))
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Main Navigation Sidebar (Matches RootShellView)

private struct OnboardingExpandRightButtonLabel: View {
    @Environment(\.interfaceScale) private var uiScale

    let isInteractive: Bool
    let shouldPulse: Bool
    let palette: ThemePalette
    @State private var expandBreathPulse: Bool = false

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        Text("多包一字 →")
            .font(s.font(12, weight: isInteractive ? .semibold : .medium))
            .foregroundStyle(isInteractive ? palette.accent : palette.inkSecondary)
            .padding(.horizontal, s.pt(9))
            .padding(.vertical, s.pt(4.5))
            .background(
                isInteractive
                    ? palette.accentSoft.opacity(expandBreathPulse ? 0.92 : 0.58)
                    : palette.bgHover,
                in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                    .stroke(
                        isInteractive
                            ? palette.accent.opacity(expandBreathPulse ? 0.92 : 0.42)
                            : Color.clear,
                        lineWidth: isInteractive ? (expandBreathPulse ? 1.8 : 1.2) : 1
                    )
                    .scaleEffect(isInteractive && expandBreathPulse ? 1.05 : 1.0)
            )
            .shadow(
                color: isInteractive ? palette.accent.opacity(expandBreathPulse ? 0.30 : 0.08) : Color.clear,
                radius: s.pt(6),
                x: 0,
                y: 0
            )
            .contentShape(Rectangle())
            .task(id: shouldPulse) {
                if shouldPulse {
                    expandBreathPulse = false
                    withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                        expandBreathPulse = true
                    }
                } else {
                    withAnimation(.easeOut(duration: 0.2)) {
                        expandBreathPulse = false
                    }
                }
            }
    }
}

/// 導覽主選單側邊欄：1:1 對齊 `RootShellView` 左側 216pt 導覽列（含文章庫／單字庫／詞素庫／測驗／設定）。
public struct OnboardingMainNavSidebarView: View, Equatable {
    @Environment(\.interfaceScale) private var uiScale

    public var isVocabActive: Bool
    public var isMorphemeActive: Bool
    public var vocabCount: Int
    public var articlesCount: Int
    public var morphemeCountLabel: String
    public var selectedTheme: AppTheme
    public var sidebarGuideTitle: String?
    public var sidebarGuideDetail: String?
    public var isVocabPromptActive: Bool
    public var isArticlesPromptActive: Bool
    public var isArticlesClickable: Bool
    public var isWindowAttached: Bool
    public var showsKokoroNoticeSlot: Bool
    public let palette: ThemePalette
    public var onSelectVocab: () -> Void
    public var onSelectArticles: () -> Void

    public nonisolated static func == (lhs: OnboardingMainNavSidebarView, rhs: OnboardingMainNavSidebarView) -> Bool {
        lhs.isVocabActive == rhs.isVocabActive &&
        lhs.isMorphemeActive == rhs.isMorphemeActive &&
        lhs.vocabCount == rhs.vocabCount &&
        lhs.articlesCount == rhs.articlesCount &&
        lhs.morphemeCountLabel == rhs.morphemeCountLabel &&
        lhs.selectedTheme == rhs.selectedTheme &&
        lhs.sidebarGuideTitle == rhs.sidebarGuideTitle &&
        lhs.sidebarGuideDetail == rhs.sidebarGuideDetail &&
        lhs.isVocabPromptActive == rhs.isVocabPromptActive &&
        lhs.isArticlesPromptActive == rhs.isArticlesPromptActive &&
        lhs.isArticlesClickable == rhs.isArticlesClickable &&
        lhs.isWindowAttached == rhs.isWindowAttached &&
        lhs.showsKokoroNoticeSlot == rhs.showsKokoroNoticeSlot &&
        lhs.palette.windowTitlebarHex == rhs.palette.windowTitlebarHex
    }

    public init(
        isVocabActive: Bool,
        isMorphemeActive: Bool = false,
        vocabCount: Int = 1,
        articlesCount: Int = 1,
        morphemeCountLabel: String = "2,995",
        selectedTheme: AppTheme = .paper,
        sidebarGuideTitle: String? = nil,
        sidebarGuideDetail: String? = nil,
        isVocabPromptActive: Bool = false,
        isArticlesPromptActive: Bool = false,
        isArticlesClickable: Bool = false,
        isWindowAttached: Bool = true,
        showsKokoroNoticeSlot: Bool = false,
        palette: ThemePalette,
        onSelectVocab: @escaping () -> Void = {},
        onSelectArticles: @escaping () -> Void = {}
    ) {
        self.isVocabActive = isVocabActive
        self.isMorphemeActive = isMorphemeActive
        self.vocabCount = vocabCount
        self.articlesCount = articlesCount
        self.morphemeCountLabel = morphemeCountLabel
        self.selectedTheme = selectedTheme
        self.sidebarGuideTitle = sidebarGuideTitle
        self.sidebarGuideDetail = sidebarGuideDetail
        self.isVocabPromptActive = isVocabPromptActive
        self.isArticlesPromptActive = isArticlesPromptActive
        self.isArticlesClickable = isArticlesClickable
        self.isWindowAttached = isWindowAttached
        self.showsKokoroNoticeSlot = showsKokoroNoticeSlot
        self.palette = palette
        self.onSelectVocab = onSelectVocab
        self.onSelectArticles = onSelectArticles
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var shouldPulsePrompt: Bool {
        isWindowAttached && (isVocabPromptActive || isArticlesPromptActive)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: s.pt(9)) {
                OnboardingFlatIconView(theme: selectedTheme, size: s.pt(26), showSquircleTile: true)

                Text("Glossa")
                    .font(s.font(15, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)

                Spacer()

                Image(systemName: "sidebar.left")
                    .font(s.icon(13, weight: .medium))
                    .foregroundStyle(palette.inkMuted)
                    .frame(width: s.pt(26), height: s.pt(26))
            }
            .padding(.horizontal, s.pt(6))
            .padding(.top, s.pt(14))
            .padding(.bottom, s.pt(18))

            VStack(spacing: s.pt(3)) {
                interactiveNavRow(
                    title: "文章庫",
                    systemImage: "doc.text",
                    count: articlesCount,
                    isActive: !isVocabActive && !isMorphemeActive,
                    isPromptPulsing: isArticlesPromptActive,
                    isClickable: isArticlesClickable || isArticlesPromptActive,
                    helpText: "點擊回到文章繼續導覽",
                    action: onSelectArticles
                )
                .zIndex(isArticlesPromptActive ? 20 : 1)

                interactiveNavRow(
                    title: "單字庫",
                    systemImage: "book.closed",
                    count: vocabCount,
                    isActive: isVocabActive,
                    isPromptPulsing: isVocabPromptActive,
                    isClickable: isVocabPromptActive,
                    helpText: "點擊進入單字庫查看詞族",
                    action: onSelectVocab
                )
                .zIndex(isVocabPromptActive ? 20 : 1)

                navRowVisual(
                    title: "詞素庫",
                    systemImage: "character.book.closed",
                    countText: morphemeCountLabel,
                    isActive: isMorphemeActive,
                    isPromptPulsing: false
                )

                navRowVisual(
                    title: "測驗",
                    systemImage: "rectangle.on.rectangle.angled",
                    count: nil,
                    isActive: false,
                    isPromptPulsing: false
                )
            }

            if let guideTitle = sidebarGuideTitle, let guideDetail = sidebarGuideDetail {
                sidebarGuidanceCard(title: guideTitle, detail: guideDetail)
                    .padding(.top, s.pt(16))
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else if isVocabPromptActive {
                sidebarGuidanceCard(
                    title: "已加入單字庫！",
                    detail: "點上方「單字庫」，看看剛存下的 critical 與詞根拆解。"
                )
                .padding(.top, s.pt(16))
                .transition(.opacity.combined(with: .move(edge: .top)))
            } else if isArticlesPromptActive {
                sidebarGuidanceCard(
                    title: "看完後點「文章庫」返回",
                    detail: "可以慢慢瀏覽整個單字庫頁面；準備好後，點擊上方「文章庫」回到文章繼續導覽。"
                )
                .padding(.top, s.pt(16))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Spacer()

            if showsKokoroNoticeSlot {
                Color.clear
                    .frame(height: s.pt(108))
                    .allowsHitTesting(false)
            }

            Divider()
                .overlay(palette.borderHairline)
                .padding(.bottom, s.pt(10))

            navRowVisual(
                title: "設定",
                systemImage: "gearshape",
                count: nil,
                isActive: false,
                isPromptPulsing: false
            )
        }
        .padding(.horizontal, s.pt(12))
        .padding(.bottom, s.pt(14))
        .frame(width: s.pt(216))
        .frame(maxHeight: .infinity)
        .background(palette.bgSidebar)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: 1)
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.28), value: isVocabPromptActive)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.28), value: isArticlesPromptActive)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24), value: sidebarGuideTitle)
    }

    @ViewBuilder
    private func interactiveNavRow(
        title: String,
        systemImage: String,
        count: Int?,
        isActive: Bool,
        isPromptPulsing: Bool,
        isClickable: Bool,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        if isClickable {
            Button(action: action) {
                navRowVisual(
                    title: title,
                    systemImage: systemImage,
                    count: count,
                    isActive: isActive,
                    isPromptPulsing: isPromptPulsing
                )
                .contentShape(RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
            }
            .buttonStyle(.plain)
            .pointingHandHover()
            .help(helpText)
        } else {
            navRowVisual(
                title: title,
                systemImage: systemImage,
                count: count,
                isActive: isActive,
                isPromptPulsing: isPromptPulsing
            )
        }
    }

    private func navRowVisual(
        title: String,
        systemImage: String,
        count: Int? = nil,
        countText: String? = nil,
        isActive: Bool,
        isPromptPulsing: Bool
    ) -> some View {
        OnboardingPulsingNavRowVisual(
            title: title,
            systemImage: systemImage,
            countText: countText ?? count.map { "\($0)" },
            isActive: isActive,
            isPromptPulsing: isPromptPulsing,
            shouldPulse: isWindowAttached && isPromptPulsing,
            palette: palette
        )
    }

    private func sidebarGuidanceCard(title: String, detail: String) -> some View {
        OnboardingWarmCalloutCard(
            systemImage: "arrow.up.circle.fill",
            title: title,
            detail: detail,
            style: .sidebarCompact,
            palette: palette
        )
        .equatable()
    }
}

// MARK: - Vocab Library Word-Family Showcase (Matches Real VocabLibraryView)

private struct OnboardingPulsingNavRowVisual: View {
    @Environment(\.interfaceScale) private var uiScale

    let title: String
    let systemImage: String
    let countText: String?
    let isActive: Bool
    let isPromptPulsing: Bool
    let shouldPulse: Bool
    let palette: ThemePalette
    @State private var promptBreathPulse: Bool = false

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        HStack(spacing: s.pt(10)) {
            Image(systemName: systemImage)
                .font(s.icon(14, weight: (isActive || isPromptPulsing) ? .semibold : .medium))
                .frame(width: s.pt(18))
            Text(title)
                .font(s.font(14, weight: (isActive || isPromptPulsing) ? .semibold : .medium))
            Spacer()
            if let countText {
                Text(countText)
                    .font(s.font(12.5, weight: (isActive || isPromptPulsing) ? .semibold : .medium))
                    .monospacedDigit()
                    .foregroundStyle((isActive || isPromptPulsing) ? palette.accent : palette.inkMuted)
            }
        }
        .foregroundStyle((isActive || isPromptPulsing) ? palette.accent : palette.inkSecondary)
        .padding(.horizontal, s.pt(10))
        .padding(.vertical, s.pt(8))
        .background(
            isActive
                ? palette.bgActive
                : (isPromptPulsing ? palette.accentSoft.opacity(promptBreathPulse ? 0.90 : 0.52) : Color.clear),
            in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
        )
        .overlay {
            if isPromptPulsing {
                RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                    .stroke(
                        palette.accent.opacity(promptBreathPulse ? 0.90 : 0.38),
                        lineWidth: promptBreathPulse ? 1.8 : 1.2
                    )
                    .scaleEffect(promptBreathPulse ? 1.03 : 1.0)
            }
        }
        .shadow(
            color: isPromptPulsing ? palette.accent.opacity(promptBreathPulse ? 0.26 : 0.06) : Color.clear,
            radius: s.pt(6),
            x: 0,
            y: 0
        )
        .task(id: shouldPulse) {
            if shouldPulse {
                promptBreathPulse = false
                withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                    promptBreathPulse = true
                }
            } else {
                withAnimation(.easeOut(duration: 0.2)) {
                    promptBreathPulse = false
                }
            }
        }
    }
}

// @elyx .scratch/phase7-6-onboarding-redesign/phase7-6-onboarding-flow.elyx#s08VocabFocus1
/// 導覽單字庫詞族展示頁：支援階段三 步驟 ①（點亮「其他詞性與關聯字」）與步驟 ②（點亮全寬「字根拆解」並跳轉詞素庫）。
public struct OnboardingVocabLibraryShowcaseView: View, Equatable {
    @Environment(\.interfaceScale) private var uiScale

    public let spec: OnboardingLookupCardSpec
    public let sourceArticleTitle: String
    public let sourceSentenceText: String
    public let highlightWordFamily: Bool
    public let focusRootDrawer: Bool
    public let calloutText: String
    public let palette: ThemePalette
    public var onNextToRootDrawer: (() -> Void)?
    public var onOpenMorphemeLibrary: (() -> Void)?
    public var onReturnToSourceSentence: (() -> Void)?

    public nonisolated static func == (lhs: OnboardingVocabLibraryShowcaseView, rhs: OnboardingVocabLibraryShowcaseView) -> Bool {
        lhs.spec == rhs.spec &&
        lhs.sourceArticleTitle == rhs.sourceArticleTitle &&
        lhs.sourceSentenceText == rhs.sourceSentenceText &&
        lhs.highlightWordFamily == rhs.highlightWordFamily &&
        lhs.focusRootDrawer == rhs.focusRootDrawer &&
        lhs.calloutText == rhs.calloutText &&
        lhs.palette.windowTitlebarHex == rhs.palette.windowTitlebarHex
    }

    public init(
        spec: OnboardingLookupCardSpec,
        sourceArticleTitle: String = OnboardingArticleFixture.titleEnglish,
        sourceSentenceText: String = OnboardingPhase42Fixtures.unit8English,
        highlightWordFamily: Bool,
        focusRootDrawer: Bool = false,
        calloutText: String,
        palette: ThemePalette,
        onNextToRootDrawer: (() -> Void)? = nil,
        onOpenMorphemeLibrary: (() -> Void)? = nil,
        onReturnToSourceSentence: (() -> Void)? = nil
    ) {
        self.spec = spec
        self.sourceArticleTitle = sourceArticleTitle
        self.sourceSentenceText = sourceSentenceText
        self.highlightWordFamily = highlightWordFamily
        self.focusRootDrawer = focusRootDrawer
        self.calloutText = calloutText
        self.palette = palette
        self.onNextToRootDrawer = onNextToRootDrawer
        self.onOpenMorphemeLibrary = onOpenMorphemeLibrary
        self.onReturnToSourceSentence = onReturnToSourceSentence
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    public var body: some View {
        let spotlightFamily = highlightWordFamily && !focusRootDrawer
        HStack(spacing: 0) {
            OnboardingVocabMasterListPaneView(spec: spec, palette: palette)
                .frame(width: s.pt(264))
                .background(palette.bgCanvas)
                .opacity(focusRootDrawer ? 0.52 : 1.0)
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(width: 1)
                }

            ScrollView {
                VStack(alignment: .leading, spacing: s.pt(14)) {
                    OnboardingVocabDetailHeaderView(
                        spec: spec,
                        sourceArticleTitle: sourceArticleTitle,
                        palette: palette
                    )
                    .equatable()
                    .opacity(focusRootDrawer ? 0.55 : 1.0)

                    // 階段三 步驟 ②：全寬字根拆解抽屜（s08 弱化、s09 點亮並緊貼暖底引導卡）
                    vocabRootDrawerSection(isSpotlighted: focusRootDrawer)

                    HStack(alignment: .top, spacing: s.pt(24)) {
                        OnboardingVocabLeftDetailColumnView(
                            spec: spec,
                            sourceArticleTitle: sourceArticleTitle,
                            sourceSentenceText: sourceSentenceText,
                            palette: palette,
                            onReturnToSourceSentence: onReturnToSourceSentence
                        )
                        .equatable()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .opacity(focusRootDrawer ? 0.55 : 1.0)

                        rightWordFamilyColumn(isSpotlighted: spotlightFamily)
                            .frame(width: s.pt(320), alignment: .leading)
                            .opacity(focusRootDrawer ? 0.52 : 1.0)
                    }
                    .padding(.top, s.pt(4))
                }
                .frame(maxWidth: s.pt(960), alignment: .leading)
                .padding(.horizontal, s.pt(30))
                .padding(.top, s.pt(22))
                .padding(.bottom, s.pt(48))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.bgCanvas)
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.30), value: focusRootDrawer)
    }

    // MARK: - Full-Width Word Root Drawer (s08 Dimmed -> s09 Spotlighted)

    private func vocabRootDrawerSection(isSpotlighted: Bool) -> some View {
        VStack(alignment: .leading, spacing: s.pt(9)) {
            VStack(alignment: .leading, spacing: s.pt(8)) {
                HStack(spacing: s.pt(8)) {
                    Text("字根拆解")
                        .font(s.font(13, weight: .bold))
                        .foregroundStyle(isSpotlighted ? palette.accent : palette.inkPrimary)

                    if isSpotlighted {
                        HStack(spacing: s.pt(3)) {
                            Image(systemName: "sparkles")
                                .font(s.icon(9.5, weight: .bold))
                            Text("詞族串聯")
                                .font(s.font(10.5, weight: .bold))
                        }
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, s.pt(8))
                        .padding(.vertical, s.pt(2.5))
                        .background(palette.accentSoft, in: Capsule())
                    }

                    Text("crit- 判斷、區分")
                        .font(s.font(11, weight: .bold))
                        .foregroundStyle(palette.rootActiveInk)
                        .padding(.horizontal, s.pt(8))
                        .padding(.vertical, s.pt(3))
                        .background(palette.rootActiveBg, in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous))

                    Text("+")
                        .font(s.font(11.5, weight: .bold))
                        .foregroundStyle(palette.inkMuted)

                    Text("-ical 形容詞")
                        .font(s.font(11, weight: .medium))
                        .foregroundStyle(palette.affixInk)
                        .padding(.horizontal, s.pt(8))
                        .padding(.vertical, s.pt(3))
                        .background(palette.affixBg, in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                                .stroke(palette.affixBorder, lineWidth: 1)
                        )

                    Spacer(minLength: s.pt(4))

                    Button {
                        onOpenMorphemeLibrary?()
                    } label: {
                        Text("在詞素庫查看 crit →")
                            .font(s.font(11, weight: .bold))
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, s.pt(10))
                            .frame(height: s.pt(25))
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .pointingHandHover()

                    Text("收合")
                        .font(s.font(11))
                        .foregroundStyle(palette.inkMuted)
                        .padding(.horizontal, s.pt(8))
                        .frame(height: s.pt(25))
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                .stroke(palette.borderHairline, lineWidth: 1)
                        )
                }

                Text("同字根詞 · crit（判斷、區分 · 希臘語）→ 做出判斷的、關鍵的")
                    .font(s.font(11.5, weight: .bold))
                    .foregroundStyle(palette.accent)

                HStack(spacing: s.pt(7)) {
                    Text("同族常用詞：")
                        .font(s.font(11))
                        .foregroundStyle(palette.inkMuted)
                    ForEach(["● critical", "crisis 危機 +", "critic 批評家 +", "criterion 準則 +"], id: \.self) { label in
                        Text(label)
                            .font(s.font(11))
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, s.pt(8))
                            .padding(.vertical, s.pt(3.5))
                            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                    .stroke(palette.borderHairline, lineWidth: 1)
                            )
                    }
                    Spacer()
                }

                HStack(spacing: s.pt(7)) {
                    Text("同源變體：")
                        .font(s.font(11))
                        .foregroundStyle(palette.inkMuted)
                    Text("crit (critical)")
                        .font(s.font(11, weight: .bold))
                        .foregroundStyle(palette.variantActiveInk)
                        .padding(.horizontal, s.pt(8))
                        .padding(.vertical, s.pt(3.5))
                        .background(palette.variantActiveBg, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                    ForEach(["cern (concern / discern) →", "cert (certain / certify) →"], id: \.self) { label in
                        Text(label)
                            .font(s.font(11))
                            .foregroundStyle(palette.variantInk)
                            .padding(.horizontal, s.pt(8))
                            .padding(.vertical, s.pt(3.5))
                            .background(palette.variantBg, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                    .stroke(palette.variantBorder, lineWidth: 1)
                            )
                    }
                    Spacer()
                }
            }
            .padding(.horizontal, s.pt(15))
            .padding(.vertical, s.pt(12))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                    .stroke(isSpotlighted ? palette.accent : palette.borderHairline, lineWidth: isSpotlighted ? 1.5 : 1)
            )
            .opacity(isSpotlighted ? 1.0 : 0.52)

            if isSpotlighted {
                OnboardingInlineSpotlightCalloutCard(
                    bodyText: "點開字根就能看見同源詞族與變體拼法（crit / cern / cert）；點擊右上角「在詞素庫查看 crit →」，帶你進入詞素庫深入探索整個詞族。",
                    ctaTitle: "進入詞素庫 crit ›",
                    palette: palette,
                    onAction: { onOpenMorphemeLibrary?() }
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    // MARK: - Right Detail Word Family Column

    private func rightWordFamilyColumn(isSpotlighted: Bool) -> some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            VStack(alignment: .leading, spacing: s.pt(12)) {
                HStack(spacing: s.pt(6)) {
                    Text("其他詞性與關聯字")
                        .font(s.font(13.5, weight: .bold))
                        .foregroundStyle(isSpotlighted ? palette.accent : palette.inkSecondary)

                    if isSpotlighted {
                        HStack(spacing: s.pt(3)) {
                            Image(systemName: "sparkles")
                                .font(s.icon(9.5, weight: .bold))
                            Text("自動整理")
                                .font(s.font(10.5, weight: .bold))
                        }
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, s.pt(7))
                        .padding(.vertical, s.pt(2))
                        .background(palette.accentSoft, in: Capsule())
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    }

                    Spacer(minLength: 0)
                }

                OnboardingVocabRelatedGroupsView(spec: spec, palette: palette)
                    .equatable()
            }
            .padding(s.pt(15))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                    .stroke(
                        isSpotlighted ? palette.accent : palette.borderHairline,
                        lineWidth: isSpotlighted ? 1.5 : 1
                    )
            )

            if isSpotlighted && !calloutText.isEmpty {
                OnboardingInlineSpotlightCalloutCard(
                    bodyText: calloutText,
                    ctaTitle: "下一步：看字根拆解 →",
                    palette: palette,
                    onAction: { onNextToRootDrawer?() }
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32), value: isSpotlighted)
    }
}

/// 隔離單字庫左側 256pt 清單：持有 `@State selectedFilter`，不可套用忽略 `@State` 的 `.equatable()` 以免切篩選失效。
private struct OnboardingVocabMasterListPaneView: View {
    @Environment(\.interfaceScale) private var uiScale

    let spec: OnboardingLookupCardSpec
    let palette: ThemePalette
    @State private var selectedFilter: VocabFilter = .all

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private struct MasterListItem: Identifiable {
        let id: String
        let headword: String
        let pos: String
        let zhBrief: String
        let entryKind: VocabEntryKind
        let familiarity: Familiarity?
        let isPrimarySelection: Bool
    }

    private var totalVocabCount: Int {
        1 + spec.posFamily.count + spec.synonyms.count
    }

    private var allMasterItems: [MasterListItem] {
        var items: [MasterListItem] = [
            MasterListItem(
                id: "active:\(spec.headword)",
                headword: spec.headword,
                pos: spec.definitions.first?.pos ?? "",
                zhBrief: spec.definitions.first?.zh ?? "",
                entryKind: .active,
                familiarity: .unknown,
                isPrimarySelection: true
            )
        ]
        for item in spec.posFamily {
            items.append(
                MasterListItem(
                    id: "pos:\(item.english)",
                    headword: item.english,
                    pos: item.pos,
                    zhBrief: item.zhBrief,
                    entryKind: .posFamily,
                    familiarity: nil,
                    isPrimarySelection: false
                )
            )
        }
        for item in spec.synonyms {
            items.append(
                MasterListItem(
                    id: "rel:\(item.english)",
                    headword: item.english,
                    pos: item.pos,
                    zhBrief: item.zhBrief,
                    entryKind: .related,
                    familiarity: nil,
                    isPrimarySelection: false
                )
            )
        }
        return items
    }

    private var visibleMasterItems: [MasterListItem] {
        switch selectedFilter {
        case .all:
            return allMasterItems
        case .unknown:
            return allMasterItems.filter { $0.entryKind == .active && $0.familiarity == .unknown }
        case .learning, .mastered, .cramStaged, .properNoun:
            return []
        case .posFamily:
            return allMasterItems.filter { $0.entryKind == .posFamily }
        case .related:
            return allMasterItems.filter { $0.entryKind == .related }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: s.pt(10)) {
                HStack(alignment: .center, spacing: s.pt(8)) {
                    Text("單字庫")
                        .font(s.font(20, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)

                    Spacer(minLength: s.pt(4))

                    HStack(spacing: s.pt(4)) {
                        Image(systemName: "plus")
                            .font(s.icon(10.5, weight: .bold))
                        Text("批次加入")
                            .font(s.font(11.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, s.pt(9))
                    .padding(.vertical, s.pt(4.5))
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                }

                HStack(spacing: s.pt(7)) {
                    Image(systemName: "magnifyingglass")
                        .font(s.icon(12.5, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                    Text("搜尋單字庫或查新單字／片語…")
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, s.pt(10))
                .frame(height: s.pt(32))
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )

                VStack(spacing: s.pt(5)) {
                    HStack(spacing: s.pt(2)) {
                        filterPill(title: "全部", count: totalVocabCount, filter: .all)
                        filterPill(title: "不會", count: 1, filter: .unknown)
                        filterPill(title: "不熟", count: 0, filter: .learning)
                        filterPill(title: "已掌握", count: 0, filter: .mastered)
                    }
                    .padding(s.pt(3))
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )

                    HStack(spacing: s.pt(4)) {
                        secondaryFilterTab(title: "其他詞性", count: spec.posFamily.count, filter: .posFamily)
                        secondaryFilterTab(title: "關聯字", count: spec.synonyms.count, filter: .related)
                        secondaryFilterTab(title: "專有名詞", count: 0, filter: .properNoun)
                    }
                }
            }
            .padding(.horizontal, s.pt(14))
            .padding(.top, s.pt(18))
            .padding(.bottom, s.pt(12))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)
            }

            if visibleMasterItems.isEmpty {
                VStack(spacing: s.pt(6)) {
                    Spacer()
                    Text("「\(selectedFilter.displayTitle)」分類目前沒有詞條。")
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .padding(.horizontal, s.pt(16))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: s.pt(2)) {
                        ForEach(visibleMasterItems) { item in
                            masterListRow(item)
                        }
                    }
                    .padding(.horizontal, s.pt(10))
                    .padding(.top, s.pt(8))
                    .padding(.bottom, s.pt(28))
                }
            }
        }
    }

    private func masterListRow(_ item: MasterListItem) -> some View {
        HStack(spacing: s.pt(10)) {
            masterStatusDot(entryKind: item.entryKind, familiarity: item.familiarity)

            VStack(alignment: .leading, spacing: s.pt(2)) {
                HStack(alignment: .firstTextBaseline, spacing: s.pt(6)) {
                    Text(item.headword)
                        .font(s.font(15, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)

                    if !item.pos.isEmpty {
                        Text(item.pos)
                            .font(s.font(11, weight: .medium))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, s.pt(5))
                            .padding(.vertical, s.pt(1))
                            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(4), style: .continuous))
                    }
                }

                if !item.zhBrief.isEmpty {
                    Text(item.zhBrief)
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, s.pt(11))
        .padding(.vertical, s.pt(9))
        .background(
            item.isPrimarySelection ? palette.bgActive : Color.clear,
            in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
        )
    }

    @ViewBuilder
    private func masterStatusDot(entryKind: VocabEntryKind, familiarity: Familiarity?) -> some View {
        switch entryKind {
        case .active:
            let color: Color = {
                switch familiarity ?? .unknown {
                case .unknown: return palette.hlUnknownDot
                case .learning: return palette.hlLearningDot
                case .mastered: return palette.hlMasteredDot
                }
            }()
            Circle()
                .fill(color)
                .frame(width: s.pt(8), height: s.pt(8))
        case .posFamily:
            Circle()
                .stroke(palette.hlPosFamilyDot, style: StrokeStyle(lineWidth: 1.5, dash: [s.pt(2.4), s.pt(1.8)]))
                .frame(width: s.pt(8), height: s.pt(8))
        case .related:
            Circle()
                .stroke(palette.hlRelatedDot, style: StrokeStyle(lineWidth: 1.5, dash: [s.pt(2.4), s.pt(1.8)]))
                .frame(width: s.pt(8), height: s.pt(8))
        case .cramStaged:
            Circle()
                .fill(palette.hlCramDot)
                .frame(width: s.pt(8), height: s.pt(8))
        case .properNoun:
            Circle()
                .fill(palette.hlProperDot)
                .frame(width: s.pt(8), height: s.pt(8))
        case .ignored:
            Circle()
                .fill(palette.inkMuted.opacity(0.4))
                .frame(width: s.pt(8), height: s.pt(8))
        }
    }

    private func filterPill(title: String, count: Int, filter: VocabFilter) -> some View {
        let isSelected = selectedFilter == filter
        return Button {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.18)) {
                selectedFilter = filter
            }
        } label: {
            HStack(spacing: s.pt(2.5)) {
                Text(title)
                    .font(s.font(11.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                Text("\(count)")
                    .font(s.font(10.5, weight: isSelected ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? palette.inkPrimary.opacity(0.85) : palette.inkMuted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)
            .padding(.vertical, s.pt(4.5))
            .background(
                isSelected ? palette.bgSurface : Color.clear,
                in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    private func secondaryFilterTab(title: String, count: Int, filter: VocabFilter) -> some View {
        let isActive = selectedFilter == filter
        return Button {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.18)) {
                selectedFilter = filter
            }
        } label: {
            HStack(spacing: s.pt(3)) {
                Text(title)
                    .font(s.font(11.5, weight: isActive ? .semibold : .medium))
                Text("\(count)")
                    .font(s.font(10.5))
                    .monospacedDigit()
                    .opacity(0.75)
            }
            .foregroundStyle(isActive ? palette.accent : palette.inkSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)
            .padding(.vertical, s.pt(4))
            .background(
                isActive ? palette.bgActive : Color.clear,
                in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }
}

/// 隔離單字庫右側詞族膠囊群組（與 `highlightWordFamily` 狀態脫鉤，點亮邊框時零重排 WrappingFlowLayout）。
private struct OnboardingVocabRelatedGroupsView: View, Equatable {
    @Environment(\.interfaceScale) private var uiScale

    let spec: OnboardingLookupCardSpec
    let palette: ThemePalette

    nonisolated static func == (lhs: OnboardingVocabRelatedGroupsView, rhs: OnboardingVocabRelatedGroupsView) -> Bool {
        lhs.spec == rhs.spec &&
        lhs.palette.windowTitlebarHex == rhs.palette.windowTitlebarHex
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        VStack(alignment: .leading, spacing: s.pt(16)) {
            if !spec.posFamily.isEmpty {
                detailRelatedGroupSection(
                    title: "其他詞性",
                    dotColor: palette.hlPosFamilyDot,
                    items: spec.posFamily
                )
            }
            if !spec.synonyms.isEmpty {
                detailRelatedGroupSection(
                    title: "關聯字 · 語意相近",
                    dotColor: palette.hlRelatedDot,
                    items: spec.synonyms
                )
            }
        }
    }

    private func detailRelatedGroupSection(
        title: String,
        dotColor: Color,
        items: [OnboardingLexiconRelatedWord]
    ) -> some View {
        VStack(alignment: .leading, spacing: s.pt(8)) {
            HStack(spacing: s.pt(6)) {
                Circle()
                    .stroke(dotColor, style: StrokeStyle(lineWidth: 1.5, dash: [s.pt(2.4), s.pt(1.8)]))
                    .frame(width: s.pt(7), height: s.pt(7))
                Text(title)
                    .font(s.font(12.5, weight: .medium))
                    .foregroundStyle(palette.inkMuted)
            }

            let dotBaselineOffset = s.pt(1)
            WrappingFlowLayout(horizontalSpacing: s.pt(7), verticalSpacing: s.pt(7)) {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: s.pt(6)) {
                        Circle()
                            .stroke(dotColor, style: StrokeStyle(lineWidth: 1.5, dash: [s.pt(2.4), s.pt(1.8)]))
                            .frame(width: s.pt(7), height: s.pt(7))
                            .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + dotBaselineOffset }

                        Text(item.english)
                            .font(s.font(13.5, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)

                        if !item.zhBrief.isEmpty {
                            Text(item.zhBrief)
                                .font(s.font(13))
                                .foregroundStyle(palette.inkSecondary)
                        }

                        if !item.pos.isEmpty {
                            Text(item.pos)
                                .font(s.font(12.5, weight: .medium))
                                .foregroundStyle(palette.accent)
                        }
                    }
                    .padding(.horizontal, s.pt(10))
                    .padding(.vertical, s.pt(6))
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
                }
            }
        }
    }
}

// MARK: - Isolated Equatable Vocab Detail Subviews & Cached AttributedString Helpers

private struct OnboardingVocabDetailHeaderView: View, Equatable {
    @Environment(\.interfaceScale) private var uiScale

    let spec: OnboardingLookupCardSpec
    let sourceArticleTitle: String
    let palette: ThemePalette

    nonisolated static func == (lhs: OnboardingVocabDetailHeaderView, rhs: OnboardingVocabDetailHeaderView) -> Bool {
        lhs.spec == rhs.spec &&
        lhs.sourceArticleTitle == rhs.sourceArticleTitle &&
        lhs.palette.windowTitlebarHex == rhs.palette.windowTitlebarHex
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            HStack(alignment: .center, spacing: s.pt(10)) {
                Text(spec.headword)
                    .font(s.font(30, weight: .bold, design: .serif))
                    .foregroundStyle(palette.inkPrimary)

                Image(systemName: "speaker.wave.2")
                    .font(s.icon(15, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: s.pt(30), height: s.pt(30))
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )

                Spacer(minLength: s.pt(8))

                Image(systemName: "ellipsis")
                    .font(s.icon(14, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: s.pt(30), height: s.pt(30))
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
            }

            if !spec.ipa.isEmpty {
                Text(spec.ipa)
                    .font(s.font(14, design: .monospaced))
                    .foregroundStyle(palette.inkMuted)
            }

            HStack(spacing: s.pt(12)) {
                FamiliaritySegmentedControl(
                    current: .unknown,
                    palette: palette
                ) { _ in }
                .frame(width: s.pt(216))

                HStack(spacing: s.pt(6)) {
                    Text("出處")
                        .font(s.font(12, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize()
                    Text("文章")
                        .font(s.font(13, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize()
                    Text("·")
                        .font(s.font(13))
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize()
                    Text(sourceArticleTitle)
                        .font(s.font(13))
                        .foregroundStyle(palette.inkSecondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, s.pt(12))
                .frame(height: s.pt(36))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }
            .padding(.top, s.pt(2))
        }
        .padding(.bottom, s.pt(18))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)
        }
    }
}

private struct OnboardingVocabLeftDetailColumnView: View, Equatable {
    @Environment(\.interfaceScale) private var uiScale

    let spec: OnboardingLookupCardSpec
    let sourceArticleTitle: String
    let sourceSentenceText: String
    let palette: ThemePalette
    let onReturnToSourceSentence: (() -> Void)?

    nonisolated static func == (lhs: OnboardingVocabLeftDetailColumnView, rhs: OnboardingVocabLeftDetailColumnView) -> Bool {
        lhs.spec == rhs.spec &&
        lhs.sourceArticleTitle == rhs.sourceArticleTitle &&
        lhs.sourceSentenceText == rhs.sourceSentenceText &&
        lhs.palette.windowTitlebarHex == rhs.palette.windowTitlebarHex
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        VStack(alignment: .leading, spacing: s.pt(22)) {
            VStack(alignment: .leading, spacing: s.pt(10)) {
                Text("釋義與詞形變化")
                    .font(s.font(14, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)

                VStack(alignment: .leading, spacing: s.pt(8)) {
                    ForEach(Array(spec.definitions.enumerated()), id: \.offset) { _, def in
                        HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                            if !def.pos.isEmpty {
                                Text(def.pos)
                                    .font(s.font(12.5, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .frame(minWidth: s.pt(24), alignment: .leading)
                            }
                            Text(def.zh.isEmpty ? def.en : def.zh)
                                .font(s.font(15, weight: .regular))
                                .foregroundStyle(palette.inkPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if !spec.inflections.isEmpty {
                    VStack(alignment: .leading, spacing: s.pt(7)) {
                        Text("詞形變化")
                            .font(s.font(12.5, weight: .semibold))
                            .foregroundStyle(palette.inkMuted)
                            .padding(.top, s.pt(4))

                        WrappingFlowLayout(horizontalSpacing: s.pt(7), verticalSpacing: s.pt(7)) {
                            ForEach(Array(spec.inflections.enumerated()), id: \.offset) { _, infl in
                                HStack(spacing: s.pt(5)) {
                                    if !infl.label.isEmpty {
                                        Text(infl.label)
                                            .font(s.font(12))
                                            .foregroundStyle(palette.inkMuted)
                                    }
                                    Text(infl.form)
                                        .font(s.font(13, weight: .medium))
                                        .foregroundStyle(palette.inkPrimary)
                                }
                                .padding(.horizontal, s.pt(9))
                                .padding(.vertical, s.pt(4))
                                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                        .stroke(palette.borderHairline, lineWidth: 1)
                                )
                            }
                        }
                    }
                }
            }

            if !spec.exampleEn.isEmpty {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)

                VStack(alignment: .leading, spacing: s.pt(10)) {
                    Text("例句")
                        .font(s.font(14, weight: .semibold))
                        .foregroundStyle(palette.inkSecondary)

                    HStack(alignment: .top, spacing: s.pt(10)) {
                        VStack(alignment: .leading, spacing: s.pt(4)) {
                            Text(
                                onboardingHighlightedExample(
                                    spec.exampleEn,
                                    headword: spec.headword,
                                    inflections: spec.inflections.map(\.form),
                                    isPhrase: spec.isPhrase,
                                    fontSize: s.fontSize(15),
                                    isSerif: true,
                                    palette: palette
                                )
                            )
                            .lineSpacing(s.pt(3))
                            .fixedSize(horizontal: false, vertical: true)

                            if !spec.exampleZh.isEmpty {
                                Text(spec.exampleZh)
                                    .font(s.font(13.5))
                                    .foregroundStyle(palette.inkMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.leading, s.pt(12))
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(palette.borderStrong)
                                .frame(width: s.pt(2))
                                .padding(.vertical, s.pt(2))
                        }

                        Spacer(minLength: s.pt(4))

                        Image(systemName: "speaker.wave.2")
                            .font(s.icon(12, weight: .medium))
                            .foregroundStyle(palette.inkMuted)
                            .frame(width: s.pt(26), height: s.pt(26))
                            .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                    }
                }
            }

            if !sourceSentenceText.isEmpty {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)

                OnboardingSourceSentenceCard(
                    sourceArticleTitle: sourceArticleTitle,
                    sourceSentenceText: sourceSentenceText,
                    targetWord: spec.headword,
                    palette: palette,
                    onReturnToSourceSentence: onReturnToSourceSentence
                )
            }
        }
    }
}

// MARK: - Isolated Source Sentence Card & Cached AttributedString Helpers

private struct OnboardingSourceSentenceCard: View {
    @Environment(\.interfaceScale) private var uiScale

    let sourceArticleTitle: String
    let sourceSentenceText: String
    let targetWord: String
    let palette: ThemePalette
    let onReturnToSourceSentence: (() -> Void)?

    @State private var isHovering: Bool = false

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            Text("出現於")
                .font(s.font(14, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            Button {
                onReturnToSourceSentence?()
            } label: {
                VStack(alignment: .leading, spacing: s.pt(6)) {
                    HStack(spacing: s.pt(6)) {
                        Text(sourceArticleTitle)
                            .font(s.font(12.5, weight: .medium))
                            .foregroundStyle(palette.inkMuted)
                            .lineLimit(1)

                        Text("加入原句")
                            .font(s.font(11, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, s.pt(6))
                            .padding(.vertical, s.pt(1.5))
                            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(4), style: .continuous))

                        Spacer(minLength: s.pt(4))

                        HStack(spacing: s.pt(3)) {
                            Text("回到該句")
                            Image(systemName: "arrow.up.right")
                                .font(s.icon(10.5, weight: .semibold))
                        }
                        .font(s.font(12, weight: .medium))
                        .foregroundStyle(isHovering ? palette.accent : palette.inkMuted)
                    }

                    Text(OnboardingAttributedStringCache.sourceSentence(sourceSentenceText, targetWord: targetWord, palette: palette))
                        .font(s.font(15.5, design: .serif))
                        .foregroundStyle(palette.inkPrimary)
                        .lineSpacing(s.pt(4))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, s.pt(14))
                .padding(.vertical, s.pt(12))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                        .fill(isHovering ? palette.bgHover : palette.bgSurfaceSoft)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                        .stroke(isHovering ? palette.accent : palette.borderHairline, lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandHover()
            .onHover { hovering in
                isHovering = hovering
            }
            .help("點擊回到文章原句繼續導覽")
        }
    }
}

@MainActor
enum OnboardingAttributedStringCache {
    private struct ExampleKey: Hashable {
        let english: String
        let headword: String
        let isPhrase: Bool
        let fontSizeHalfPt: Int
        let isSerif: Bool
        let paletteHex: UInt32
    }

    private struct SourceKey: Hashable {
        let sentence: String
        let targetWord: String
        let paletteHex: UInt32
    }

    private static var exampleCache: [ExampleKey: AttributedString] = [:]
    private static var sourceCache: [SourceKey: AttributedString] = [:]

    static func purgeCache() {
        exampleCache.removeAll(keepingCapacity: false)
        sourceCache.removeAll(keepingCapacity: false)
    }

    static func example(
        _ english: String,
        headword: String,
        inflections: [String],
        isPhrase: Bool,
        fontSize: CGFloat,
        isSerif: Bool,
        palette: ThemePalette
    ) -> AttributedString {
        let key = ExampleKey(
            english: english,
            headword: headword,
            isPhrase: isPhrase,
            fontSizeHalfPt: Int((fontSize * 2).rounded()),
            isSerif: isSerif,
            paletteHex: palette.windowTitlebarHex
        )
        if let cached = exampleCache[key] { return cached }

        let baseFont: Font = isSerif
            ? .system(size: fontSize, design: .serif)
            : .system(size: fontSize)
        let boldFont: Font = isSerif
            ? .system(size: fontSize, weight: .semibold, design: .serif)
            : .system(size: fontSize, weight: .semibold)

        var attributed = AttributedString(english)
        attributed.font = baseFont
        attributed.foregroundColor = palette.inkPrimary

        let candidates = ([headword] + inflections)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }

        for candidate in candidates {
            if let range = attributed.range(of: candidate, options: [.caseInsensitive]) {
                attributed[range].font = boldFont
                attributed[range].foregroundColor = isPhrase ? palette.phraseInk : palette.accent
                break
            }
        }
        exampleCache[key] = attributed
        return attributed
    }

    static func sourceSentence(_ sentence: String, targetWord: String, palette: ThemePalette) -> AttributedString {
        let key = SourceKey(sentence: sentence, targetWord: targetWord, paletteHex: palette.windowTitlebarHex)
        if let cached = sourceCache[key] { return cached }

        let lowerTarget = targetWord.lowercased()
        let tokens = WordTokenizer.tokenize(sentence)
        var combined = AttributedString()
        for token in tokens {
            var part = AttributedString(token.text)
            if token.isWord && (token.normalizedWord ?? token.text.lowercased()) == lowerTarget {
                part.backgroundColor = palette.accentSoft
                part.foregroundColor = palette.inkPrimary
                part.inlinePresentationIntent = .stronglyEmphasized
            }
            combined.append(part)
        }
        sourceCache[key] = combined
        return combined
    }
}

@MainActor
enum OnboardingTransientCachePurger {
    static func purge() {
        OnboardingPrecomputedSentence.purgeCache()
        OnboardingCTLineCache.purgeCache()
        OnboardingMeasuredSentence.purgeCache()
        OnboardingAttributedStringCache.purgeCache()
        OnboardingFlatIconAssetLoader.purgeLayerCache()
    }
}

@MainActor
func onboardingHighlightedExample(
    _ english: String,
    headword: String,
    inflections: [String],
    isPhrase: Bool,
    fontSize: CGFloat,
    isSerif: Bool,
    palette: ThemePalette
) -> AttributedString {
    OnboardingAttributedStringCache.example(
        english,
        headword: headword,
        inflections: inflections,
        isPhrase: isPhrase,
        fontSize: fontSize,
        isSerif: isSerif,
        palette: palette
    )
}
