import SwiftUI
import ReadingCore

/// 4-1 導覽左側設定欄（280pt，對齊主 App 左側導覽欄語彙，僅於步驟 ① ② ③ 動畫滑出）。
struct OnboardingSidebarView: View {
    @Environment(\.interfaceScale) private var uiScale
    @Bindable var controller: OnboardingController

    private var palette: ThemePalette { controller.palette }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var paneTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(x: s.pt(10))),
            removal: .opacity.combined(with: .offset(x: -s.pt(10)))
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            stepProgressHeader
                .padding(.bottom, s.pt(22))

            Group {
                switch controller.phase {
                case .themeSelection:
                    themeSelectionPane.transition(paneTransition)
                case .fontSizeSelection:
                    fontSizeSelectionPane.transition(paneTransition)
                case .speechRateSelection:
                    speechRateSelectionPane.transition(paneTransition)
                default:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(.easeOut(duration: 0.22), value: controller.phase)
        }
        .padding(.horizontal, s.pt(20))
        .padding(.top, s.pt(24))
        .padding(.bottom, s.pt(22))
        .frame(width: s.pt(280))
        .frame(maxHeight: .infinity)
        .background(palette.bgSidebar)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: 1)
        }
    }

    // MARK: - Top 3-Step Progress Dots

    private var stepProgressHeader: some View {
        let currentIdx = controller.phase.settingsStepIndex ?? 1
        return HStack(spacing: s.pt(4)) {
            stepDotButton(title: "主題", stepIndex: 1, currentIndex: currentIdx, target: .themeSelection)
            progressConnector
            stepDotButton(title: "字級", stepIndex: 2, currentIndex: currentIdx, target: .fontSizeSelection)
            progressConnector
            stepDotButton(title: "語速", stepIndex: 3, currentIndex: currentIdx, target: .speechRateSelection)
        }
    }

    private var progressConnector: some View {
        Rectangle()
            .fill(palette.borderHairline)
            .frame(height: 1)
            .frame(minWidth: s.pt(10), maxWidth: .infinity)
    }

    private func stepDotButton(
        title: String,
        stepIndex: Int,
        currentIndex: Int,
        target: OnboardingPhase
    ) -> some View {
        let isCurrent = stepIndex == currentIndex
        let isDone = stepIndex < currentIndex
        return Button {
            withAnimation(.easeOut(duration: 0.24)) {
                controller.jumpToSettingsStep(target)
            }
        } label: {
            HStack(spacing: s.pt(5)) {
                Circle()
                    .fill(isCurrent ? palette.accent : (isDone ? palette.accent.opacity(0.55) : palette.borderStrong))
                    .frame(width: s.pt(7), height: s.pt(7))
                    .scaleEffect(isCurrent ? 1.2 : 1.0)

                Text(title)
                    .font(s.font(12, weight: isCurrent ? .semibold : .medium))
                    .foregroundStyle(isCurrent ? palette.inkPrimary : palette.inkMuted)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, s.pt(4))
            .padding(.vertical, s.pt(4))
            .background(Color.clear, in: RoundedRectangle(cornerRadius: s.pt(6)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step ① Appearance Theme (Mini Paper Specimen Cards)

    private static let themeOrder: [AppTheme] = [.paper, .light, .dark]

    private var themeSelectionPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            paneHeader(title: "挑選紙張底色")

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: s.pt(11)) {
                    ForEach(Self.themeOrder, id: \.self) { theme in
                        themeSpecimenCard(theme: theme, subtitle: theme.onboardingSubtitle)
                    }
                }
                .padding(.vertical, s.pt(2))
            }

            primaryButton(title: "下一步：調整字級", fullWidth: true) {
                withAnimation(.easeOut(duration: 0.24)) {
                    controller.goToNextSettingsStep()
                }
            }
            .padding(.top, s.pt(14))
        }
    }

    private func themeSpecimenCard(theme: AppTheme, subtitle: String) -> some View {
        let specimenPalette = ThemePalette.forTheme(theme)
        let isSelected = controller.selectedTheme == theme

        return Button {
            withAnimation(.easeOut(duration: 0.24)) {
                controller.selectTheme(theme)
            }
        } label: {
            VStack(alignment: .leading, spacing: s.pt(10)) {
                // 迷你書頁縮圖：呈現紙色、襯線 Aa、主題點綴條與紅／黃／藍虛線螢光筆縮影
                VStack(alignment: .leading, spacing: s.pt(7)) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Aa")
                            .font(s.customFont("Georgia-Bold", size: 17))
                            .foregroundStyle(specimenPalette.inkPrimary)
                        Spacer()
                        Capsule()
                            .fill(specimenPalette.accent)
                            .frame(width: s.pt(24), height: s.pt(4))
                    }

                    Canvas { context, size in
                        let w = size.width
                        let spacing: CGFloat = s.pt(4)
                        let barH: CGFloat = s.pt(4.5)
                        let r = barH / 2
                        let gray = specimenPalette.inkPrimary.opacity(0.22)

                        // 第 1 縮影行：灰線 + 黃螢光 + 灰線
                        let x1a: CGFloat = 0
                        let w1a = w * 0.42
                        let x1b = x1a + w1a + spacing
                        let w1b = w * 0.24
                        let x1c = x1b + w1b + spacing
                        let w1c = w * 0.26
                        context.fill(Path(roundedRect: CGRect(x: x1a, y: 0, width: w1a, height: barH), cornerRadius: r), with: .color(gray))
                        context.fill(Path(roundedRect: CGRect(x: x1b, y: 0, width: w1b, height: barH), cornerRadius: r), with: .color(specimenPalette.hlLearningDot.opacity(0.55)))
                        context.fill(Path(roundedRect: CGRect(x: x1c, y: 0, width: w1c, height: barH), cornerRadius: r), with: .color(gray))

                        // 第 2 縮影行：紅螢光 + 灰線 + 藍虛線底線
                        let y2: CGFloat = s.pt(10)
                        let x2a: CGFloat = 0
                        let w2a = w * 0.24
                        let x2b = x2a + w2a + spacing
                        let w2b = w * 0.36
                        let x2c = x2b + w2b + spacing
                        let w2c = w * 0.26
                        context.fill(Path(roundedRect: CGRect(x: x2a, y: y2, width: w2a, height: barH), cornerRadius: r), with: .color(specimenPalette.hlUnknownDot.opacity(0.52)))
                        context.fill(Path(roundedRect: CGRect(x: x2b, y: y2, width: w2b, height: barH), cornerRadius: r), with: .color(gray))
                        var dash = Path()
                        dash.move(to: CGPoint(x: x2c, y: y2 + s.pt(4)))
                        dash.addLine(to: CGPoint(x: x2c + w2c, y: y2 + s.pt(4)))
                        context.stroke(dash, with: .color(specimenPalette.hlProperLine), style: StrokeStyle(lineWidth: max(1, 1.6 * uiScale), lineCap: .round, dash: [s.pt(3), s.pt(2.5)]))
                    }
                    .frame(height: s.pt(15))
                }
                .padding(.horizontal, s.pt(12))
                .padding(.vertical, s.pt(11))
                .background(specimenPalette.bgCanvas, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        .stroke(
                            theme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08),
                            lineWidth: 1
                        )
                )

                HStack(alignment: .firstTextBaseline) {
                    Text(theme.labelZh)
                        .font(s.font(13.5, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                    Spacer()
                    Text(subtitle)
                        .font(s.font(11.5))
                        .foregroundStyle(palette.inkMuted)
                }
            }
            .padding(.horizontal, s.pt(13))
            .padding(.vertical, s.pt(12))
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(11), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: isSelected ? 1.8 : 1.2)
            )
            .shadow(color: isSelected ? palette.cardShadow.opacity(1.5) : .clear, radius: s.pt(10), x: 0, y: s.pt(4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step ② Font Size (4 Real-Scale Aa Typography Cards)

    private static let fontScaleCards: [(size: ReaderFontSize, feel: String)] = [
        (.small, "緊湊專注"),
        (.standard, "預設平衡"),
        (.large, "寬裕舒展"),
        (.xlarge, "大字護眼")
    ]

    private var fontSizeSelectionPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            paneHeader(title: "調整文字大小")

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: s.pt(9)) {
                    ForEach(Self.fontScaleCards, id: \.size) { item in
                        fontScaleCard(size: item.size, feel: item.feel)
                    }
                }
                .padding(.vertical, s.pt(2))
            }

            HStack(spacing: s.pt(8)) {
                ghostButton(title: "上一步") {
                    withAnimation(.easeOut(duration: 0.24)) {
                        controller.goToPreviousSettingsStep()
                    }
                }
                primaryButton(title: "下一步：朗讀語速", fullWidth: true) {
                    withAnimation(.easeOut(duration: 0.26)) {
                        controller.goToNextSettingsStep()
                    }
                }
            }
            .padding(.top, s.pt(14))
        }
    }

    private func fontScaleCard(size: ReaderFontSize, feel: String) -> some View {
        let isSelected = controller.selectedFontSize == size

        return Button {
            withAnimation(.easeOut(duration: 0.20)) {
                controller.selectFontSize(size)
            }
        } label: {
            HStack(alignment: .center, spacing: s.pt(12)) {
                Text("Aa")
                    .font(s.customFont("Georgia-Bold", size: size.bodyFontSize))
                    .foregroundStyle(palette.inkPrimary)
                    .frame(width: s.pt(40), alignment: .leading)

                VStack(alignment: .leading, spacing: s.pt(2)) {
                    Text(size.labelZh)
                        .font(s.font(13.5, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                    Text(feel)
                        .font(s.font(11.5))
                        .foregroundStyle(palette.inkMuted)
                }

                Spacer()

                Text("\(Int(size.bodyFontSize)) pt")
                    .font(s.font(12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
            }
            .padding(.horizontal, s.pt(14))
            .padding(.vertical, s.pt(11))
            .background(
                isSelected ? palette.bgActive : palette.bgSurface,
                in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: isSelected ? 1.8 : 1.2)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step ③ Speech Rate (Dynamic Acoustic Wave + 5-Step Tempo Meter)

    private var speechRateSelectionPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            paneHeader(title: "設定朗讀語速")

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    OnboardingAcousticWaveCard(
                        speechRate: controller.selectedSpeechRate,
                        isSpeaking: controller.isSpeaking,
                        palette: palette,
                        onToggleAudition: {
                            controller.toggleSpeechAudition()
                        }
                    )
                    .padding(.bottom, s.pt(12))

                    VStack(spacing: s.pt(6)) {
                        ForEach(Array(SpeechRate.allCases.enumerated()), id: \.element) { index, rate in
                            tempoRow(rate: rate, litBars: index + 1)
                        }
                    }
                }
                .padding(.vertical, s.pt(2))
            }

            HStack(spacing: s.pt(8)) {
                ghostButton(title: "上一步") {
                    withAnimation(.easeOut(duration: 0.24)) {
                        controller.goToPreviousSettingsStep()
                    }
                }
                primaryButton(title: "完成設定", fullWidth: true) {
                    withAnimation(.easeOut(duration: 0.28)) {
                        controller.finish()
                    }
                }
            }
            .padding(.top, s.pt(14))
        }
    }

    private func tempoRow(rate: SpeechRate, litBars: Int) -> some View {
        let isSelected = controller.selectedSpeechRate == rate
        return Button {
            withAnimation(.easeOut(duration: 0.16)) {
                controller.selectSpeechRateAndAudition(rate)
            }
        } label: {
            HStack {
                HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                    Text(rate.displayTitle)
                        .font(s.font(13.5, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                    Text(rate.onboardingMultiplierLabel)
                        .font(s.font(11.5))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                }

                Spacer()

                HStack(alignment: .bottom, spacing: s.pt(3)) {
                    ForEach(1...5, id: \.self) { idx in
                        RoundedRectangle(cornerRadius: s.pt(1.5))
                            .fill(idx <= litBars ? palette.accent : palette.borderStrong)
                            .frame(width: s.pt(3), height: s.pt(CGFloat(4) + CGFloat(idx - 1) * 2.5))
                    }
                }
                .frame(height: s.pt(14), alignment: .bottom)
            }
            .padding(.horizontal, s.pt(12))
            .padding(.vertical, s.pt(9))
            .background(
                isSelected ? palette.bgActive : palette.bgSurface,
                in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: isSelected ? 1.8 : 1.2)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Shared Sidebar Helpers

    private func paneHeader(title: String) -> some View {
        Text(title)
            .font(s.font(19, weight: .semibold))
            .foregroundStyle(palette.inkPrimary)
            .padding(.bottom, s.pt(16))
    }

    private func primaryButton(title: String, fullWidth: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(s.font(13, weight: .semibold))
                .foregroundStyle(palette.accentInk)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .padding(.horizontal, s.pt(14))
                .padding(.vertical, s.pt(9))
                .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func ghostButton(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(s.font(13, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .padding(.horizontal, s.pt(12))
                .padding(.vertical, s.pt(8.5))
                .background(Color.clear, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 步驟 ③ 左側即時動態聲波視窗：波形流動速度真實對應所選語速倍率。
private struct OnboardingAcousticWaveCard: View {
    @Environment(\.interfaceScale) private var uiScale

    let speechRate: SpeechRate
    let isSpeaking: Bool
    let palette: ThemePalette
    let onToggleAudition: () -> Void

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private static let barCount = 18
    private static let baseHeights: [Double] = [
        0.34, 0.56, 0.28, 0.42, 0.78, 0.36,
        0.52, 0.64, 0.30, 0.82, 0.44, 0.62,
        0.38, 0.54, 0.76, 0.34, 0.48, 0.30
    ]

    var body: some View {
        VStack(spacing: s.pt(10)) {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isSpeaking)) { timeline in
                let elapsed = timeline.date.timeIntervalSinceReferenceDate
                // 波形僅於朗讀播放中才波動，流速隨語速倍率成正比加快；未播放時維持靜止。
                let phase = elapsed * speechRate.onboardingWaveFrequency

                Canvas { context, size in
                    let count = Self.barCount
                    let spacing: CGFloat = s.pt(3)
                    let barWidth = max(1, (size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
                    let cornerRadius = barWidth / 2
                    let fillStyle: GraphicsContext.Shading = .color(palette.accent.opacity(isSpeaking ? 0.92 : 0.34))

                    for idx in 0..<count {
                        let base = Self.baseHeights[idx % Self.baseHeights.count]
                        let normalized: Double
                        if isSpeaking {
                            let wave = sin(phase - Double(idx) * 0.52)
                            let secondary = cos(phase * 0.63 + Double(idx) * 0.37)
                            normalized = min(1.0, max(0.18, base * (0.62 + 0.38 * ((wave + 1.0) * 0.5)) + 0.16 * ((secondary + 1.0) * 0.5)))
                        } else {
                            normalized = max(0.18, base * 0.65)
                        }
                        let barHeight = CGFloat(normalized) * s.pt(38.0)
                        let x = CGFloat(idx) * (barWidth + spacing)
                        let y = (size.height - barHeight) * 0.5
                        let rect = CGRect(x: x, y: y, width: barWidth, height: barHeight)
                        context.fill(Path(roundedRect: rect, cornerRadius: cornerRadius), with: fillStyle)
                    }
                }
                .frame(height: s.pt(40))
                .padding(.horizontal, s.pt(2))
                .animation(.easeOut(duration: 0.22), value: isSpeaking)
            }

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)

            HStack {
                Text("\(speechRate.displayTitle) · \(speechRate.onboardingMultiplierLabel)")
                    .font(s.font(12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkSecondary)

                Spacer()

                Button(action: onToggleAudition) {
                    HStack(spacing: s.pt(5)) {
                        Image(systemName: isSpeaking ? "stop.fill" : "speaker.wave.2.fill")
                            .font(s.icon(11, weight: .semibold))
                        Text(isSpeaking ? "停止" : "試聽")
                            .font(s.font(12, weight: .semibold))
                    }
                    .foregroundStyle(isSpeaking ? palette.accentInk : palette.accent)
                    .padding(.horizontal, s.pt(10))
                    .padding(.vertical, s.pt(5))
                    .background(
                        isSpeaking ? palette.accent : palette.accentSoft,
                        in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, s.pt(14))
        .padding(.top, s.pt(14))
        .padding(.bottom, s.pt(12))
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(11), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }
}
