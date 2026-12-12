import AppKit
import SwiftUI
import ReadingCore

/// 右側真實 Glossa 閱讀舞台：支援開場標題特寫運鏡、模擬鼠標點擊翻譯、字級即時縮放與步驟 ③ 首句聚焦試聽。
struct OnboardingReaderStageView: View {
    @Bindable var controller: OnboardingController

    private var palette: ThemePalette { controller.palette }
    private var bodySize: CGFloat { controller.selectedFontSize.bodyFontSize }
    private var titleSize: CGFloat { controller.selectedFontSize.titleFontSize }

    private var cameraScale: CGFloat {
        guard controller.phase == .focusTranslateDemo else { return 1.0 }
        switch controller.introBeat {
        case .zoomToTitle, .cursorApproaching, .cursorClickingTranslate:
            return 1.09
        case .titleTranslationExpanded:
            return 1.045
        default:
            return 1.0
        }
    }

    private var cameraOffsetY: CGFloat {
        guard controller.phase == .focusTranslateDemo else { return 0 }
        switch controller.introBeat {
        case .zoomToTitle, .cursorApproaching, .cursorClickingTranslate:
            return 34
        case .titleTranslationExpanded:
            return 18
        default:
            return 0
        }
    }

    private var titleUnitOpacity: Double {
        controller.phase == .speechRateSelection ? 0.30 : 1.0
    }

    private var firstBodyUnitOpacity: Double {
        switch controller.phase {
        case .focusTranslateDemo:
            return controller.introBeat == .pullBackToFullPage ? 0.74 : 0.24
        case .themeSelection, .fontSizeSelection:
            return 0.78
        case .speechRateSelection:
            return 1.0
        default:
            return 0.80
        }
    }

    private var authorUnitsOpacity: Double {
        switch controller.phase {
        case .focusTranslateDemo:
            return controller.introBeat == .pullBackToFullPage ? 0.74 : 0.24
        case .themeSelection, .fontSizeSelection:
            return 0.76
        case .speechRateSelection:
            return 0.30
        default:
            return 0.55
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
                titleUnitView
                    .opacity(titleUnitOpacity)

                firstBodyUnitView
                    .padding(.top, 24)
                    .opacity(firstBodyUnitOpacity)

                authorSectionView
                    .padding(.top, 22)
                    .opacity(authorUnitsOpacity)
            }
            .frame(maxWidth: 700, alignment: .leading)
            .padding(.horizontal, 52)
            .padding(.top, 52)
            .padding(.bottom, 76)
            .frame(maxWidth: .infinity)
            .scaleEffect(cameraScale, anchor: .top)
            .offset(y: cameraOffsetY)
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.65), value: cameraScale)
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.65), value: cameraOffsetY)
            .animation(.easeOut(duration: 0.28), value: controller.phase)
            .animation(.easeOut(duration: 0.22), value: controller.selectedFontSize)
        }
        .background(palette.bgCanvas)
    }

    // MARK: - Unit 0: English Welcome Title + Simulated Translate Action + Chinese Drawer

    private var titleUnitView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 18) {
                Text(OnboardingArticleFixture.titleEnglish)
                    .font(.custom("Georgia-Bold", size: titleSize))
                    .lineSpacing(titleSize * 0.22)
                    .foregroundStyle(palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                titleActionButtons
                    .padding(.top, 5)
            }

            if controller.isTitleTranslationVisible {
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(palette.accent)
                        .frame(width: 2.5)

                    Text(OnboardingArticleFixture.titleTranslationZh)
                        .font(.system(size: max(15, bodySize * 0.78), weight: .regular))
                        .lineSpacing(4)
                        .foregroundStyle(palette.inkSecondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(palette.bgSurfaceSoft)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 8,
                        topTrailingRadius: 8
                    )
                )
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(y: -8)).combined(with: .scale(scale: 0.98, anchor: .top)),
                    removal: .opacity
                ))
            }
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42), value: controller.isTitleTranslationVisible)
    }

    private var titleActionButtons: some View {
        HStack(spacing: 6) {
            // 翻譯按鈕（開場第 5 拍模擬鼠標點擊此處）
            HStack(spacing: 5) {
                Image(systemName: "translate")
                    .font(.system(size: 12.5, weight: .medium))
                Text("翻譯")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .foregroundStyle(isTranslateButtonHighlighted ? palette.accent : palette.inkSecondary)
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(
                isTranslateButtonHighlighted ? palette.accentSoft : palette.bgSurface,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(isTranslateButtonHighlighted ? palette.accent : palette.borderHairline, lineWidth: 1)
            )
            .scaleEffect(controller.introBeat == .cursorClickingTranslate ? 0.94 : 1.0)
            .animation(.easeOut(duration: 0.14), value: controller.introBeat)
            .overlay(alignment: .center) {
                simulatedCursorOverlay
            }

            // 朗讀輔助圖示鈕
            Image(systemName: "speaker.wave.2")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .frame(width: 30, height: 30)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
        }
    }

    @ViewBuilder
    private var simulatedCursorOverlay: some View {
        if isSimCursorMounted {
            let isClicking = controller.introBeat == .cursorClickingTranslate
            ZStack(alignment: .topLeading) {
                // 點擊波紋（僅於鼠標抵達並按下時擴散）
                Circle()
                    .stroke(palette.accent, lineWidth: 2)
                    .frame(width: 24, height: 24)
                    .scaleEffect(isClicking ? 1.55 : (controller.introBeat == .titleTranslationExpanded ? 1.85 : 0.4))
                    .opacity(isClicking ? 0.85 : 0.0)
                    .offset(x: -10, y: -10)
                    .animation(.easeOut(duration: 0.34), value: controller.introBeat)

                // macOS 風格模擬鼠標箭頭：先於 cursorApproaching 從右下平滑滑入按鈕，再於 cursorClickingTranslate 按下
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

    // MARK: - Unit 1: First Body Sentence (Speech Rate Audition Focus Unit)

    private var firstBodyUnitView: some View {
        let isSpeechStep = controller.phase == .speechRateSelection
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 16) {
                styledSentenceText(for: OnboardingArticleFixture.firstBodyUnit)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if isSpeechStep {
                    HStack(spacing: 6) {
                        Image(systemName: "translate")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.inkSecondary)
                            .frame(width: 30, height: 30)
                            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(palette.borderHairline, lineWidth: 1)
                            )

                        Button {
                            controller.toggleSpeechAudition()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.system(size: 13.5, weight: .semibold))

                                if controller.isSpeaking {
                                    MiniSpeakerBars(
                                        speechRate: controller.selectedSpeechRate,
                                        color: palette.accentInk
                                    )
                                }
                            }
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .shadow(color: palette.accent.opacity(0.32), radius: 10, x: 0, y: 4)
                            .scaleEffect(1.08)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("試聽／停止朗讀")
                    }
                    .padding(.top, 3)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }

            if isSpeechStep {
                RhythmicPulseTrack(
                    speechRate: controller.selectedSpeechRate,
                    isSpeaking: controller.isSpeaking,
                    palette: palette
                )
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: isSpeechStep)
    }

    // MARK: - Units 2~5: Author's Note (LeeMatthewCat)

    private var authorSectionView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)
                .padding(.bottom, 10)

            ForEach(OnboardingArticleFixture.authorUnits) { unit in
                styledSentenceText(for: unit)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Highlighted Serif Text Renderer

    private func styledSentenceText(for unit: OnboardingUnit) -> some View {
        var attributed = AttributedString(unit.text)
        attributed.font = .custom("Georgia", size: bodySize)
        attributed.foregroundColor = palette.inkPrimary

        for highlight in unit.highlights {
            if let range = attributed.range(of: highlight.term) {
                switch highlight.kind {
                case .unknown:
                    attributed[range].backgroundColor = palette.hlUnknownBg
                case .learning:
                    attributed[range].backgroundColor = palette.hlLearningBg
                case .properNoun:
                    attributed[range].underlineStyle = Text.LineStyle(
                        pattern: .dash,
                        color: palette.hlProperLine
                    )
                }
            }
        }

        return Text(attributed)
            .lineSpacing(bodySize * 0.45)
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

/// 步驟 ③ 放大朗讀按鈕內的 3 條迷你聲波跳動條。
private struct MiniSpeakerBars: View {
    let speechRate: SpeechRate
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate * speechRate.onboardingWaveFrequency
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<3, id: \.self) { idx in
                    let h = 4.0 + 8.0 * ((sin(t + Double(idx) * 1.4) + 1.0) * 0.5)
                    Capsule()
                        .fill(color)
                        .frame(width: 2.5, height: CGFloat(h))
                }
            }
            .frame(height: 12, alignment: .bottom)
        }
    }
}

/// 步驟 ③ 聚焦句下方的微光節奏底線（掃描速率隨語速倍率真實變化）。
private struct RhythmicPulseTrack: View {
    let speechRate: SpeechRate
    let isSpeaking: Bool
    let palette: ThemePalette

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let cycle = speechRate.onboardingPulseCycleSeconds
                let elapsed = timeline.date.timeIntervalSinceReferenceDate
                let progress = (elapsed.truncatingRemainder(dividingBy: cycle)) / cycle
                let segmentWidth = geo.size.width * 0.34
                let travel = geo.size.width + segmentWidth
                let xOffset = isSpeaking ? (progress * travel - segmentWidth) : 0
                let idlePulse = 0.35 + 0.25 * ((sin(elapsed * speechRate.onboardingWaveFrequency * 0.6) + 1.0) * 0.5)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(palette.borderHairline)
                        .frame(height: 2.5)

                    Capsule()
                        .fill(palette.accent)
                        .opacity(isSpeaking ? 0.95 : idlePulse)
                        .frame(width: segmentWidth, height: 2.5)
                        .offset(x: xOffset)
                }
                .clipped()
            }
        }
        .frame(height: 3)
    }
}
