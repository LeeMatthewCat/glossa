import SwiftUI
import ReadingCore

/// 4-1 導覽左側設定欄（280pt，對齊主 App 左側導覽欄語彙，僅於步驟 ① ② ③ 動畫滑出）。
struct OnboardingSidebarView: View {
    @Bindable var controller: OnboardingController

    private var palette: ThemePalette { controller.palette }

    private var paneTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(x: 10)),
            removal: .opacity.combined(with: .offset(x: -10))
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            stepProgressHeader
                .padding(.bottom, 22)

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
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 22)
        .frame(width: 280)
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
        return HStack(spacing: 6) {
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
            .frame(maxWidth: .infinity)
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
            HStack(spacing: 5) {
                Circle()
                    .fill(isCurrent ? palette.accent : (isDone ? palette.accent.opacity(0.55) : palette.borderStrong))
                    .frame(width: 7, height: 7)
                    .scaleEffect(isCurrent ? 1.2 : 1.0)

                Text(title)
                    .font(.system(size: 12, weight: isCurrent ? .semibold : .medium))
                    .foregroundStyle(isCurrent ? palette.inkPrimary : palette.inkMuted)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step ① Appearance Theme (Mini Paper Specimen Cards)

    private static let themeOrder: [AppTheme] = [.paper, .light, .dark]

    private var themeSelectionPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            paneHeader(
                title: "挑選紙張底色",
                subtitle: "每種主題皆為長時間閱讀與螢光筆對比調校，點選即刻預覽整頁效果。"
            )

            VStack(spacing: 11) {
                ForEach(Self.themeOrder, id: \.self) { theme in
                    themeSpecimenCard(theme: theme, subtitle: theme.onboardingSubtitle)
                }
            }

            Spacer(minLength: 16)

            primaryButton(title: "下一步：調整字級", fullWidth: true) {
                withAnimation(.easeOut(duration: 0.24)) {
                    controller.goToNextSettingsStep()
                }
            }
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
            VStack(alignment: .leading, spacing: 10) {
                // 迷你書頁縮圖：呈現紙色、襯線 Aa、主題點綴條與紅／黃／藍虛線螢光筆縮影
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Aa")
                            .font(.custom("Georgia-Bold", size: 17))
                            .foregroundStyle(specimenPalette.inkPrimary)
                        Spacer()
                        Capsule()
                            .fill(specimenPalette.accent)
                            .frame(width: 24, height: 4)
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        // 第 1 縮影行：灰線 + 黃螢光 + 灰線
                        GeometryReader { geo in
                            HStack(spacing: 4) {
                                Capsule()
                                    .fill(specimenPalette.inkPrimary.opacity(0.22))
                                    .frame(width: geo.size.width * 0.42, height: 4.5)
                                Capsule()
                                    .fill(specimenPalette.hlLearningDot.opacity(0.55))
                                    .frame(width: geo.size.width * 0.24, height: 4.5)
                                Capsule()
                                    .fill(specimenPalette.inkPrimary.opacity(0.22))
                                    .frame(width: geo.size.width * 0.26, height: 4.5)
                            }
                        }
                        .frame(height: 5)

                        // 第 2 縮影行：紅螢光 + 灰線 + 藍虛線底線
                        GeometryReader { geo in
                            HStack(spacing: 4) {
                                Capsule()
                                    .fill(specimenPalette.hlUnknownDot.opacity(0.52))
                                    .frame(width: geo.size.width * 0.24, height: 4.5)
                                Capsule()
                                    .fill(specimenPalette.inkPrimary.opacity(0.22))
                                    .frame(width: geo.size.width * 0.36, height: 4.5)
                                DashedLineSegment(color: specimenPalette.hlProperLine)
                                    .frame(width: geo.size.width * 0.26, height: 5)
                            }
                        }
                        .frame(height: 5)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(specimenPalette.bgCanvas, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(
                            theme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08),
                            lineWidth: 1
                        )
                )

                HStack(alignment: .firstTextBaseline) {
                    Text(theme.labelZh)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                    Spacer()
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.inkMuted)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 12)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: isSelected ? 1.8 : 1.2)
            )
            .shadow(color: isSelected ? palette.cardShadow.opacity(1.5) : .clear, radius: 10, x: 0, y: 4)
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
            paneHeader(
                title: "調整文字大小",
                subtitle: "點選下方實尺字級，右側閱讀文章會同步縮放行距與字體比例。"
            )

            VStack(spacing: 9) {
                ForEach(Self.fontScaleCards, id: \.size) { item in
                    fontScaleCard(size: item.size, feel: item.feel)
                }
            }

            Spacer(minLength: 16)

            HStack(spacing: 8) {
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
        }
    }

    private func fontScaleCard(size: ReaderFontSize, feel: String) -> some View {
        let isSelected = controller.selectedFontSize == size

        return Button {
            withAnimation(.easeOut(duration: 0.20)) {
                controller.selectFontSize(size)
            }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Text("Aa")
                    .font(.custom("Georgia-Bold", size: size.bodyFontSize))
                    .foregroundStyle(palette.inkPrimary)
                    .frame(width: 40, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Text(size.labelZh)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                    Text(feel)
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.inkMuted)
                }

                Spacer()

                Text("\(Int(size.bodyFontSize)) pt")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                isSelected ? palette.bgActive : palette.bgSurface,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: isSelected ? 1.8 : 1.2)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step ③ Speech Rate (Dynamic Acoustic Wave + 5-Step Tempo Meter)

    private var speechRateSelectionPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            paneHeader(
                title: "設定朗讀語速",
                subtitle: "點選任一節拍立即朗讀右側聚焦句，挑一個聽起來最舒服的速度。"
            )

            OnboardingAcousticWaveCard(
                speechRate: controller.selectedSpeechRate,
                isSpeaking: controller.isSpeaking,
                palette: palette,
                onToggleAudition: {
                    controller.toggleSpeechAudition()
                }
            )
            .padding(.bottom, 12)

            VStack(spacing: 6) {
                ForEach(Array(SpeechRate.allCases.enumerated()), id: \.element) { index, rate in
                    tempoRow(rate: rate, litBars: index + 1)
                }
            }

            Spacer(minLength: 16)

            HStack(spacing: 8) {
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
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(rate.displayTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                    Text(rate.onboardingMultiplierLabel)
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                }

                Spacer()

                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(1...5, id: \.self) { idx in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(idx <= litBars ? palette.accent : palette.borderStrong)
                            .frame(width: 3, height: CGFloat(4) + CGFloat(idx - 1) * 2.5)
                    }
                }
                .frame(height: 14, alignment: .bottom)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                isSelected ? palette.bgActive : palette.bgSurface,
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: isSelected ? 1.8 : 1.2)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Shared Sidebar Helpers

    private func paneHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(palette.inkPrimary)
            Text(subtitle)
                .font(.system(size: 12.5))
                .lineSpacing(3.5)
                .foregroundStyle(palette.inkMuted)
        }
        .padding(.bottom, 18)
    }

    private func primaryButton(title: String, fullWidth: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.accentInk)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(palette.accent, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func ghostButton(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8.5)
                .background(Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 步驟 ③ 左側即時動態聲波視窗：波形流動速度真實對應所選語速倍率。
private struct OnboardingAcousticWaveCard: View {
    let speechRate: SpeechRate
    let isSpeaking: Bool
    let palette: ThemePalette
    let onToggleAudition: () -> Void

    private static let barCount = 18
    private static let baseHeights: [Double] = [
        0.34, 0.56, 0.28, 0.42, 0.78, 0.36,
        0.52, 0.64, 0.30, 0.82, 0.44, 0.62,
        0.38, 0.54, 0.76, 0.34, 0.48, 0.30
    ]

    var body: some View {
        VStack(spacing: 10) {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let elapsed = timeline.date.timeIntervalSinceReferenceDate
                // 波形流速隨語速倍率成正比加快（0.72× 慢流、1.22× 明快節奏）
                let speedFactor = speechRate.onboardingWaveFrequency
                let phase = elapsed * speedFactor

                HStack(alignment: .center, spacing: 3) {
                    ForEach(0..<Self.barCount, id: \.self) { idx in
                        let base = Self.baseHeights[idx % Self.baseHeights.count]
                        let wave = sin(phase - Double(idx) * 0.52)
                        let secondary = cos(phase * 0.63 + Double(idx) * 0.37)
                        let normalized: Double = isSpeaking
                            ? min(1.0, max(0.18, base * (0.62 + 0.38 * ((wave + 1.0) * 0.5)) + 0.16 * ((secondary + 1.0) * 0.5)))
                            : min(0.76, max(0.20, base * (0.78 + 0.22 * ((wave + 1.0) * 0.5))))

                        Capsule()
                            .fill(palette.accent)
                            .opacity(isSpeaking ? 0.92 : 0.36)
                            .frame(maxWidth: .infinity)
                            .frame(height: CGFloat(normalized) * 38.0)
                    }
                }
                .frame(height: 40)
                .padding(.horizontal, 2)
            }

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)

            HStack {
                Text("\(speechRate.displayTitle) · \(speechRate.onboardingMultiplierLabel)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkSecondary)

                Spacer()

                Button(action: onToggleAudition) {
                    HStack(spacing: 5) {
                        Image(systemName: isSpeaking ? "stop.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text(isSpeaking ? "停止" : "試聽")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(isSpeaking ? palette.accentInk : palette.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        isSpeaking ? palette.accent : palette.accentSoft,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }
}

private struct DashedLineSegment: View {
    let color: Color

    var body: some View {
        GeometryReader { geo in
            Path { path in
                let y = geo.size.height - 1
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: geo.size.width, y: y))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [3, 2.5]))
        }
    }
}
