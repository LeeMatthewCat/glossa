import AppKit
import SwiftUI
import ReadingCore

/// 右側真實 Glossa 閱讀舞台：
/// 直接對齊主 App（FocusedReaderView）的白底聚焦卡片、翻譯／朗讀按鈕、分隔線譯文區與專有名詞虛線樣式。
struct OnboardingReaderStageView: View {
    @Bindable var controller: OnboardingController
    @Namespace private var focusCardNamespace

    private var palette: ThemePalette { controller.palette }
    private var baseBodySize: CGFloat { controller.selectedFontSize.bodyFontSize }
    private var focusedIndex: Int? { controller.focusedUnitIndex }

    private var cameraScale: CGFloat {
        guard controller.phase == .focusTranslateDemo else { return 1.0 }
        switch controller.introBeat {
        case .zoomToTitle, .cursorApproaching, .cursorClickingTranslate:
            return 1.07
        case .titleTranslationExpanded:
            return 1.035
        default:
            return 1.0
        }
    }

    private var cameraOffsetY: CGFloat {
        guard controller.phase == .focusTranslateDemo else { return 0 }
        switch controller.introBeat {
        case .zoomToTitle, .cursorApproaching, .cursorClickingTranslate:
            return 28
        case .titleTranslationExpanded:
            return 14
        default:
            return 0
        }
    }

    private var isTranslateButtonHighlighted: Bool {
        controller.isTitleTranslationVisible
            || controller.introBeat == .cursorClickingTranslate
    }

    private var isSimCursorMounted: Bool {
        controller.phase == .focusTranslateDemo && (
            controller.introBeat == .zoomToTitle
                || controller.introBeat == .cursorApproaching
                || controller.introBeat == .cursorClickingTranslate
                || controller.introBeat == .titleTranslationExpanded
        )
    }

    private var hasCursorArrivedOnTranslateButton: Bool {
        controller.introBeat == .cursorApproaching
            || controller.introBeat == .cursorClickingTranslate
            || controller.introBeat == .titleTranslationExpanded
    }

    private var simCursorOpacity: Double {
        switch controller.introBeat {
        case .cursorApproaching, .cursorClickingTranslate:
            return 1.0
        case .titleTranslationExpanded:
            return 0.25
        default:
            return 0.0
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                titleUnitCard
                firstBodyUnitCard
                authorUnitsSection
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
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.38), value: focusedIndex)
            .animation(.easeOut(duration: 0.22), value: controller.selectedFontSize)
        }
        .background(palette.bgCanvas)
    }

    // MARK: - Unit 0: Title Focus Card (Matches FocusedReaderView FocusUnitRowView)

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
                        // 翻譯按鈕（對齊主 App：character.book.closed + 翻譯）
                        HStack(spacing: 4) {
                            Image(systemName: "character.book.closed")
                                .font(.system(size: 13, weight: .medium))
                            Text("翻譯")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .foregroundStyle(isTranslateButtonHighlighted ? palette.accent : palette.inkMuted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            isTranslateButtonHighlighted ? palette.accentSoft : palette.bgHover,
                            in: RoundedRectangle(cornerRadius: 7)
                        )
                        .scaleEffect(controller.introBeat == .cursorClickingTranslate ? 0.94 : 1.0)
                        .animation(.easeOut(duration: 0.14), value: controller.introBeat)
                        .overlay(alignment: .center) {
                            simulatedCursorOverlay
                        }

                        // 朗讀按鈕（對齊主 App：speaker.wave.2 + 朗讀）
                        HStack(spacing: 4) {
                            Image(systemName: "speaker.wave.2")
                                .font(.system(size: 13, weight: .medium))
                            Text("朗讀")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .foregroundStyle(palette.inkMuted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7))
                    }
                    .padding(.top, 6)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
                }
            }

            if controller.isTitleTranslationVisible {
                titleTranslationBlock(isFocused: isFocused)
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
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36), value: isFocused)
        .animation(.easeOut(duration: 0.24), value: controller.isTitleTranslationVisible)
    }

    /// 對齊真實主 App（圖四）：白底卡片內以水平細線分隔，下方直接呈現中文譯文（不含模型標籤）。
    private func titleTranslationBlock(isFocused: Bool) -> some View {
        let transSize = isFocused ? max(15, baseBodySize * 0.80) : max(13, baseBodySize * 0.68)

        return VStack(alignment: .leading, spacing: 6) {
            if isFocused {
                Divider()
                    .overlay(palette.borderHairline)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
            }

            Text(OnboardingArticleFixture.titleTranslationZh)
                .font(.system(size: transSize))
                .foregroundStyle(palette.inkSecondary)
                .lineSpacing(4)
                .opacity(isFocused ? 1.0 : 0.46)
                .padding(.top, isFocused ? 2 : 5)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var simulatedCursorOverlay: some View {
        if isSimCursorMounted {
            let isClicking = controller.introBeat == .cursorClickingTranslate
            ZStack(alignment: .topLeading) {
                Circle()
                    .stroke(palette.accent, lineWidth: 2)
                    .frame(width: 24, height: 24)
                    .scaleEffect(isClicking ? 1.55 : (controller.introBeat == .titleTranslationExpanded ? 1.85 : 0.4))
                    .opacity(isClicking ? 0.85 : 0.0)
                    .offset(x: -10, y: -10)
                    .animation(.easeOut(duration: 0.34), value: controller.introBeat)

                SimulatedMacCursorView()
                    .scaleEffect(isClicking ? 0.86 : 1.0, anchor: .topLeading)
                    .shadow(color: Color.black.opacity(0.24), radius: 4, x: 0, y: 2)
                    .animation(.easeOut(duration: 0.14), value: isClicking)
            }
            .offset(
                x: hasCursorArrivedOnTranslateButton ? 4 : 52,
                y: hasCursorArrivedOnTranslateButton ? 6 : 44
            )
            .opacity(simCursorOpacity)
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.48), value: hasCursorArrivedOnTranslateButton)
            .animation(.easeOut(duration: 0.22), value: simCursorOpacity)
            .allowsHitTesting(false)
        }
    }

    // MARK: - Unit 1: First Body Sentence (Focus Card Glides Here in Step ③)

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
                    // 翻譯按鈕（對齊主 App 樣式）
                    HStack(spacing: 4) {
                        Image(systemName: "character.book.closed")
                            .font(.system(size: 13, weight: .medium))
                        Text("翻譯")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundStyle(palette.inkMuted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7))

                    // 朗讀按鈕（完全對齊主 App 樣式）
                    Button {
                        controller.toggleSpeechAudition()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: controller.isSpeaking ? "speaker.wave.2.fill" : "speaker.wave.2")
                                .font(.system(size: 13, weight: .medium))
                            Text("朗讀")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .foregroundStyle(controller.isSpeaking ? palette.accent : palette.inkMuted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            controller.isSpeaking ? palette.accentSoft : palette.bgHover,
                            in: RoundedRectangle(cornerRadius: 7)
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
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36), value: isFocused)
    }

    // MARK: - Units 2~5: Author's Note (Unfocused Body Sentences Matching Main App)

    private var authorUnitsSection: some View {
        let fontSize = RichFontMetrics.fontSize(for: .paragraph, baseBodySize: baseBodySize, isFocused: false)
        let opacity: Double = {
            if controller.phase == .focusTranslateDemo && controller.introBeat != .pullBackToFullPage {
                return 0.24
            }
            if controller.phase == .speechRateSelection {
                return 0.32
            }
            return RichFontMetrics.unfocusedOpacity(for: .paragraph)
        }()

        return VStack(alignment: .leading, spacing: 4) {
            ForEach(OnboardingArticleFixture.authorUnits) { unit in
                OnboardingTokenizedSentenceView(
                    unit: unit,
                    fontSize: fontSize,
                    fontWeight: .regular,
                    palette: palette
                )
                .opacity(opacity)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.top, 18)
    }

    // MARK: - Shared Focus Card Surface (Glides Between Unit 0 and Unit 1)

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

/// 模擬 macOS 黑色白邊指標箭頭。
private struct SimulatedMacCursorView: View {
    var body: some View {
        Canvas { ctx, _ in
            var path = Path()
            path.move(to: CGPoint(x: 2, y: 1.5))
            path.addLine(to: CGPoint(x: 2, y: 19))
            path.addLine(to: CGPoint(x: 6.8, y: 14.5))
            path.addLine(to: CGPoint(x: 10.2, y: 21))
            path.addLine(to: CGPoint(x: 12.8, y: 19.6))
            path.addLine(to: CGPoint(x: 9.4, y: 13.3))
            path.addLine(to: CGPoint(x: 16, y: 13.3))
            path.closeSubpath()

            ctx.fill(path, with: .color(Color(red: 0.11, green: 0.11, blue: 0.12)))
            ctx.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
        .frame(width: 20, height: 23)
    }
}
