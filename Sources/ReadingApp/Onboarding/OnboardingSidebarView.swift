import SwiftUI
import ReadingCore

enum OnboardingVoiceCardFrameKey: Hashable, Sendable {
    case systemCard
    case systemTitle
    case systemBadge
    case kokoroReadyCard
    case kokoroReadyTitle
    case kokoroReadyBadge
    case kokoroEntryCard
    case kokoroEntryTitle
    case kokoroEntryBadge
}

struct OnboardingVoiceCardFramesPreferenceKey: PreferenceKey {
    static var defaultValue: [OnboardingVoiceCardFrameKey: CGRect] { [:] }

    static func reduce(value: inout [OnboardingVoiceCardFrameKey: CGRect], nextValue: () -> [OnboardingVoiceCardFrameKey: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

// @elyx .scratch/phase7-6-onboarding-redesign/phase7-6-onboarding-flow.elyx#s02SettingsTheme
/// 4-1 導覽左側設定欄（280pt，統一內距 20pt，對齊 Phase 7-6 四步驟：主題 → 縮放 → 字級 → 語音）。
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
                .padding(.bottom, s.pt(16))

            Group {
                switch controller.phase {
                case .themeSelection:
                    themeSelectionPane.transition(paneTransition)
                case .interfaceZoomSelection:
                    interfaceZoomSelectionPane.transition(paneTransition)
                case .fontSizeSelection:
                    fontSizeSelectionPane.transition(paneTransition)
                case .voiceSelection:
                    voiceSelectionPane.transition(paneTransition)
                default:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(.easeOut(duration: 0.22), value: controller.phase)
        }
        .padding(.horizontal, s.pt(20))
        .padding(.vertical, s.pt(22))
        .frame(width: s.pt(280))
        .frame(maxHeight: .infinity)
        .background(palette.bgSidebar)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: 1)
        }
    }

    // MARK: - Top 4-Step Centered Label & Equal Underline Progress Bar

    private static let progressSteps: [(title: String, index: Int, target: OnboardingPhase)] = [
        ("主題", 1, .themeSelection),
        ("縮放", 2, .interfaceZoomSelection),
        ("字級", 3, .fontSizeSelection),
        ("語音", 4, .voiceSelection)
    ]

    private var stepProgressHeader: some View {
        let currentIdx = controller.phase.settingsStepIndex ?? 1
        return HStack(spacing: s.pt(8)) {
            ForEach(Self.progressSteps, id: \.index) { step in
                stepSegment(
                    title: step.title,
                    stepIndex: step.index,
                    currentIndex: currentIdx,
                    target: step.target
                )
            }
        }
        .padding(.bottom, s.pt(4))
    }

    private func stepSegment(
        title: String,
        stepIndex: Int,
        currentIndex: Int,
        target: OnboardingPhase
    ) -> some View {
        let isCurrent = stepIndex == currentIndex
        let isCompleted = stepIndex < currentIndex
        let barColor: Color = isCurrent
            ? palette.accent
            : (isCompleted ? palette.accent.opacity(0.42) : palette.borderStrong.opacity(0.55))
        let labelColor: Color = isCurrent
            ? palette.inkPrimary
            : (isCompleted ? palette.inkSecondary : palette.inkMuted)

        return Button {
            guard isCompleted else { return }
            withAnimation(.easeOut(duration: 0.24)) {
                controller.jumpToSettingsStep(target)
            }
        } label: {
            VStack(spacing: s.pt(7)) {
                Text(title)
                    .font(s.font(isCurrent ? 12 : 11.5, weight: isCurrent ? .bold : .regular))
                    .foregroundStyle(labelColor)
                    .lineLimit(1)

                Capsule()
                    .fill(barColor)
                    .frame(height: s.pt(3))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isCompleted)
    }

    // MARK: - Step ① Appearance Theme

    private static let themeOrder: [AppTheme] = [.paper, .light, .dark]

    private var themeSelectionPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            paneHeader(title: "挑選紙張底色", subtitle: "決定你最舒適的閱讀氛圍。")

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: s.pt(12)) {
                    ForEach(Self.themeOrder, id: \.self) { theme in
                        themeSpecimenCard(theme: theme, subtitle: theme.onboardingSubtitle)
                    }
                }
                .padding(.vertical, s.pt(2))
            }

            footerRow(showBack: false, nextTitle: "下一步：調整介面縮放") {
                controller.goToNextSettingsStep()
            }
            .padding(.top, s.pt(14))
        }
    }

    private func themeSpecimenCard(theme: AppTheme, subtitle: String) -> some View {
        let specimenPalette = ThemePalette.forTheme(theme)
        let isSelected = controller.selectedTheme == theme

        return Button {
            withAnimation(.easeOut(duration: 0.22)) {
                controller.selectTheme(theme)
            }
        } label: {
            VStack(alignment: .leading, spacing: s.pt(8)) {
                VStack(alignment: .leading, spacing: s.pt(5)) {
                    Text("Aa")
                        .font(s.customFont("Georgia-Bold", size: 14))
                        .foregroundStyle(specimenPalette.inkPrimary)

                    RoundedRectangle(cornerRadius: s.pt(2))
                        .fill(specimenPalette.inkPrimary.opacity(0.24))
                        .frame(width: s.pt(130), height: s.pt(3))

                    RoundedRectangle(cornerRadius: s.pt(2))
                        .fill(specimenPalette.inkPrimary.opacity(0.14))
                        .frame(width: s.pt(92), height: s.pt(3))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, s.pt(10))
                .padding(.vertical, s.pt(8))
                .background(specimenPalette.bgCanvas, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        .stroke(
                            theme == .dark ? Color.white.opacity(0.12) : palette.borderHairline,
                            lineWidth: 1
                        )
                )

                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: s.pt(1)) {
                        Text(theme.labelZh)
                            .font(s.font(13.5, weight: .bold))
                            .foregroundStyle(isSelected ? palette.accent : palette.inkPrimary)
                        Text(subtitle)
                            .font(s.font(11))
                            .foregroundStyle(palette.inkMuted)
                    }
                    Spacer()
                    if isSelected {
                        ZStack {
                            Circle()
                                .fill(palette.accent)
                                .frame(width: s.pt(18), height: s.pt(18))
                            Image(systemName: "checkmark")
                                .font(s.icon(9.5, weight: .bold))
                                .foregroundStyle(palette.accentInk)
                        }
                    }
                }
            }
            .padding(s.pt(11))
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: isSelected ? 1.4 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    // MARK: - Step ② Interface Zoom (80%–130%, ADR-0016 10% steps)

    private static let zoomPresets: [(zoom: InterfaceZoom, label: String)] = [
        (.p80, "緊湊多視窗"),
        (.p90, "筆電精巧"),
        (.p100, "標準預設"),
        (.p110, "清晰放大"),
        (.p120, "寬裕清晰"),
        (.p130, "大螢幕護眼")
    ]

    private var interfaceZoomSelectionPane: some View {
        let zoom = controller.selectedInterfaceZoom
        let progress = Double(zoom.percent - InterfaceZoom.minimum.percent)
            / Double(InterfaceZoom.maximum.percent - InterfaceZoom.minimum.percent)

        return VStack(alignment: .leading, spacing: 0) {
            paneHeader(
                title: "調整整體介面縮放",
                subtitle: "先依照螢幕尺寸定好整體比例，下一步再微調文章字級。"
            )

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: s.pt(12)) {
                    // 縮放比例步進卡
                    VStack(alignment: .leading, spacing: s.pt(10)) {
                        HStack(alignment: .center) {
                            Text("目前縮放比例")
                                .font(s.font(12))
                                .foregroundStyle(palette.inkSecondary)
                            Spacer()
                            Text(zoom.label)
                                .font(s.font(20, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(palette.accent)
                        }

                        HStack(spacing: s.pt(8)) {
                            stepperButton(symbol: "minus", disabled: !zoom.canZoomOut) {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    controller.zoomOutInterface()
                                }
                            }

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(palette.bgSurfaceSoft)
                                        .frame(height: s.pt(6))
                                    Capsule()
                                        .fill(palette.accent)
                                        .frame(width: max(s.pt(6), geo.size.width * CGFloat(progress)), height: s.pt(6))
                                }
                                .frame(maxHeight: .infinity)
                            }
                            .frame(height: s.pt(16))

                            stepperButton(symbol: "plus", disabled: !zoom.canZoomIn) {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    controller.zoomInInterface()
                                }
                            }
                        }
                    }
                    .padding(s.pt(14))
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                            .strokeBorder(palette.borderHairline, lineWidth: 1)
                    )

                    // 預設階梯清單（對齊 ADR-0016 的 10% 等距刻度）
                    VStack(spacing: s.pt(7)) {
                        ForEach(Self.zoomPresets, id: \.zoom) { preset in
                            zoomPresetRow(zoom: preset.zoom, label: preset.label)
                        }
                    }

                    Text("提示：平時也可隨時按 ⌘- / ⌘+ / ⌘0 快速縮放。")
                        .font(s.font(11))
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, s.pt(2))
            }

            footerRow(showBack: true, nextTitle: "下一步：調整文字大小") {
                controller.goToNextSettingsStep()
            }
            .padding(.top, s.pt(14))
        }
    }

    private func stepperButton(symbol: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(s.icon(12, weight: .bold))
                .foregroundStyle(disabled ? palette.inkMuted : palette.inkPrimary)
                .frame(width: s.pt(32), height: s.pt(30))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1.0)
    }

    private func zoomPresetRow(zoom: InterfaceZoom, label: String) -> some View {
        let isSelected = controller.selectedInterfaceZoom == zoom
        return Button {
            withAnimation(.easeOut(duration: 0.16)) {
                controller.selectInterfaceZoom(zoom)
            }
        } label: {
            HStack {
                Text(label)
                    .font(s.font(12.5, weight: .bold))
                    .foregroundStyle(isSelected ? palette.accent : palette.inkPrimary)
                Spacer()
                Text(zoom.label)
                    .font(s.font(12, weight: isSelected ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? palette.accent : palette.inkMuted)
            }
            .padding(.horizontal, s.pt(12))
            .padding(.vertical, s.pt(8.5))
            .background(
                isSelected ? palette.accentSoft : palette.bgSurface,
                in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                    .strokeBorder(isSelected ? palette.accent : palette.borderHairline, lineWidth: isSelected ? 1.3 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    // MARK: - Step ③ Font Size (4 Real-Scale Aa Cards)

    private static let fontScaleCards: [(size: ReaderFontSize, feel: String)] = [
        (.small, "緊湊專注"),
        (.standard, "預設平衡"),
        (.large, "寬裕舒展"),
        (.xlarge, "大字護眼")
    ]

    private var fontSizeSelectionPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            paneHeader(title: "調整文字大小", subtitle: "找到最省力的文章字級，右側即時預覽。")

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: s.pt(11)) {
                    ForEach(Self.fontScaleCards, id: \.size) { item in
                        fontScaleCard(size: item.size, feel: item.feel)
                    }
                }
                .padding(.vertical, s.pt(2))
            }

            footerRow(showBack: true, nextTitle: "下一步：設定語音") {
                controller.goToNextSettingsStep()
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
            HStack(alignment: .center, spacing: s.pt(10)) {
                Text("Aa")
                    .font(s.customFont("Georgia-Bold", size: size.bodyFontSize))
                    .foregroundStyle(isSelected ? palette.accent : palette.inkPrimary)
                    .frame(width: s.pt(40), alignment: .leading)

                VStack(alignment: .leading, spacing: s.pt(1)) {
                    Text(size.labelZh)
                        .font(s.font(13.5, weight: .bold))
                        .foregroundStyle(isSelected ? palette.accent : palette.inkPrimary)
                    Text(feel)
                        .font(s.font(11))
                        .foregroundStyle(isSelected ? palette.inkSecondary : palette.inkMuted)
                }

                Spacer()

                Text("\(Int(size.bodyFontSize)) pt")
                    .font(s.font(11.5, weight: isSelected ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? palette.accent : palette.inkMuted)
            }
            .padding(.horizontal, s.pt(13))
            .padding(.vertical, s.pt(11))
            .background(
                isSelected ? palette.accentSoft : palette.bgSurface,
                in: RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: isSelected ? 1.3 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    // MARK: - Step ④ Voice Model, System Voice & Speech Rate (s05a)

    private static let voiceSidebarCoordinateSpace = "onboardingVoiceSidebar"

    private func voiceFrameReporter(_ key: OnboardingVoiceCardFrameKey) -> some View {
        GeometryReader { geo in
            Color.clear.preference(
                key: OnboardingVoiceCardFramesPreferenceKey.self,
                value: [key: geo.frame(in: .named(Self.voiceSidebarCoordinateSpace))]
            )
        }
        .allowsHitTesting(false)
    }

    private var voiceSelectionPane: some View {
        let dlState = controller.kokoroDownloadState
        let isBusy = dlState.isBusy
        let isReady = dlState.isReady
        let subtitle: String = {
            if !controller.supportsLocalNeuralTTS {
                return "挑選最順耳的 macOS 系統英文聲線與語速。"
            }
            if isReady {
                return "Kokoro-82M 已下載並編譯完成！"
            }
            if isBusy {
                return "神經語音已轉入背景下載，完成前先以系統聲線朗讀。"
            }
            return "免下載即可選系統聲線，或背景下載神經語音。"
        }()
        let nextTitle = isBusy ? "完成設定（繼續背景下載）" : "完成設定"

        return VStack(alignment: .leading, spacing: 0) {
            paneHeader(title: "語音模型與聲線", subtitle: subtitle)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: s.pt(12)) {
                    // 雙引擎切換卡（Intel Mac 隱藏 Kokoro-82M 下載選項）
                    VStack(spacing: s.pt(7)) {
                        if controller.supportsLocalNeuralTTS && isReady {
                            kokoroReadyEngineCard
                        } else {
                            systemEngineCard(isFallback: isBusy)
                            if controller.supportsLocalNeuralTTS {
                                kokoroEngineEntryCard
                            }
                        }
                    }

                    // 系統聲線清單（路徑 A：尚未啟動 Kokoro 下載且未就緒時顯示）
                    if !isBusy && !isReady {
                        VStack(alignment: .leading, spacing: s.pt(6)) {
                            HStack {
                                Text("挑選系統聲線")
                                    .font(s.font(12, weight: .bold))
                                    .foregroundStyle(palette.inkSecondary)
                                Spacer()
                                Text("點擊即試聽")
                                    .font(s.font(10.5))
                                    .foregroundStyle(palette.inkMuted)
                            }

                            ForEach(controller.onboardingSystemVoiceOptions) { option in
                                systemVoiceRow(option: option)
                            }
                        }
                    }

                    // 朗讀語速列（就緒與下載期間仍可隨時微調語速並試聽）
                    speedSection
                }
                .padding(.vertical, s.pt(2))
            }

            if controller.isKokoroNoticeCardVisible {
                Color.clear
                    .frame(height: s.pt(dlState.isFailed ? 132 : (dlState.isReady ? 110 : 96)))
                    .allowsHitTesting(false)
            }

            footerRow(showBack: true, nextTitle: nextTitle) {
                controller.finish()
            }
            .padding(.top, s.pt(10))
        }
        .coordinateSpace(name: Self.voiceSidebarCoordinateSpace)
    }

    private func systemEngineCard(isFallback: Bool) -> some View {
        VStack(alignment: .leading, spacing: s.pt(3)) {
            HStack(spacing: s.pt(6)) {
                Text("macOS 系統朗讀")
                    .font(s.font(12.5, weight: .bold))
                    .foregroundStyle(isFallback ? palette.inkPrimary : palette.accent)
                    .lineLimit(1)
                    .layoutPriority(1)
                    .background(voiceFrameReporter(.systemTitle))
                Spacer(minLength: s.pt(4))
                Text(isFallback ? "暫代朗讀" : "使用中 ✓")
                    .font(s.font(10.5, weight: isFallback ? .regular : .bold))
                    .foregroundStyle(isFallback ? palette.inkMuted : palette.accent)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .background(voiceFrameReporter(.systemBadge))
            }
            Text(isFallback ? "目前：\(controller.resolvedOnboardingSystemVoiceDisplayName)" : "免下載、立即選聲線朗讀")
                .font(s.font(11))
                .foregroundStyle(isFallback ? palette.inkMuted : palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, s.pt(11))
        .padding(.vertical, s.pt(9))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isFallback ? palette.bgSurface : palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                .stroke(isFallback ? palette.borderHairline : palette.accent, lineWidth: isFallback ? 1 : 1.2)
        )
        .background(voiceFrameReporter(.systemCard))
    }

    private var kokoroReadyEngineCard: some View {
        VStack(alignment: .leading, spacing: s.pt(4)) {
            HStack(spacing: s.pt(6)) {
                Text("Kokoro-82M 神經語音")
                    .font(s.font(12.5, weight: .bold))
                    .foregroundStyle(palette.accent)
                    .lineLimit(1)
                    .layoutPriority(1)
                    .background(voiceFrameReporter(.kokoroReadyTitle))
                Spacer(minLength: s.pt(4))
                Text("已就緒 ✓")
                    .font(s.font(10.5, weight: .bold))
                    .foregroundStyle(palette.hlMasteredDot)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .background(voiceFrameReporter(.kokoroReadyBadge))
            }
            Text(
                controller.kokoroDownloadState == .ready(installedBeforeOnboarding: true)
                    ? "已偵測到本機模型，無須重複下載 425 MB。"
                    : "導覽結束進入主畫面後即可選擇聲線。"
            )
            .font(s.font(11))
            .foregroundStyle(palette.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, s.pt(12))
        .padding(.vertical, s.pt(10))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                .stroke(palette.accent, lineWidth: 1.2)
        )
        .background(voiceFrameReporter(.kokoroReadyCard))
    }

    private var kokoroEngineEntryCard: some View {
        let dlState = controller.kokoroDownloadState
        let isBusy = dlState.isBusy
        let pct = Int((dlState.progressFraction * 100.0).rounded())
        let badgeText: String = {
            switch dlState {
            case .downloading: return "背景下載中 \(pct)%"
            case .compiling: return "最佳化編譯中…"
            case .failed: return "↻ 重試下載"
            case .notInstalled, .ready: return "↓ 下載 425 MB"
            }
        }()
        let descText: String = {
            switch dlState {
            case .downloading, .compiling:
                return "下載進度顯示於左下角小卡，完成後可隨時挑選聲線。"
            case .failed:
                return "前次下載失敗，點擊重試（期間自動退回系統朗讀）。"
            case .notInstalled, .ready:
                return "28 組美英真人感聲線，背景下載不擋操作"
            }
        }()

        return Button {
            guard !isBusy else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                if dlState.isFailed {
                    controller.retryKokoroDownload()
                } else {
                    controller.startKokoroDownload()
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: s.pt(6)) {
                Text("Kokoro-82M 神經語音")
                    .font(s.font(12.5, weight: .bold))
                    .foregroundStyle(isBusy ? palette.accent : palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(voiceFrameReporter(.kokoroEntryTitle))

                Text(descText)
                    .font(s.font(11))
                    .foregroundStyle(isBusy ? palette.inkSecondary : palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Group {
                    if isBusy {
                        Text(badgeText)
                            .font(s.font(10, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(palette.accent)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, s.pt(8))
                            .padding(.vertical, s.pt(2.5))
                            .background(palette.bgSurface.opacity(0.65), in: Capsule())
                            .overlay(Capsule().stroke(palette.accent.opacity(0.35), lineWidth: 1))
                    } else {
                        Text(badgeText)
                            .font(s.font(10, weight: .medium))
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, s.pt(8))
                            .padding(.vertical, s.pt(2.5))
                            .background(palette.bgSurfaceSoft, in: Capsule())
                            .overlay(Capsule().stroke(palette.borderStrong, lineWidth: 1))
                    }
                }
                .background(voiceFrameReporter(.kokoroEntryBadge))
            }
            .padding(.horizontal, s.pt(11))
            .padding(.vertical, s.pt(9))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isBusy ? palette.accentSoft : palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                    .stroke(isBusy ? palette.accent : palette.borderHairline, lineWidth: isBusy ? 1.2 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .pointingHandHover()
        .background(voiceFrameReporter(.kokoroEntryCard))
    }

    private func systemVoiceRow(option: OnboardingSystemVoiceOption) -> some View {
        let isSelected = controller.resolvedOnboardingSystemVoiceId == option.id
        return Button {
            withAnimation(.easeOut(duration: 0.16)) {
                controller.selectSystemVoiceAndAudition(option.id)
            }
        } label: {
            HStack(spacing: s.pt(6)) {
                Text(option.displayName)
                    .font(s.font(12.5, weight: .bold))
                    .foregroundStyle(isSelected ? palette.accent : palette.inkPrimary)
                Text(option.regionLabel)
                    .font(s.font(10.5))
                    .foregroundStyle(isSelected ? palette.inkSecondary : palette.inkMuted)
                    .lineLimit(1)
                Spacer(minLength: s.pt(4))
                Text(isSelected ? "✓" : "試聽")
                    .font(s.font(isSelected ? 12 : 10.5, weight: isSelected ? .bold : .regular))
                    .foregroundStyle(isSelected ? palette.accent : palette.inkMuted)
            }
            .padding(.horizontal, s.pt(10))
            .padding(.vertical, s.pt(7.5))
            .background(
                isSelected ? palette.accentSoft : palette.bgSurface,
                in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: isSelected ? 1.2 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    private var speedSection: some View {
        VStack(alignment: .leading, spacing: s.pt(7)) {
            HStack {
                Text("朗讀語速")
                    .font(s.font(12, weight: .bold))
                    .foregroundStyle(palette.inkSecondary)
                Spacer()
                Button {
                    controller.toggleSpeechAudition()
                } label: {
                    HStack(spacing: s.pt(4)) {
                        Image(systemName: controller.isSpeaking ? "stop.fill" : "speaker.wave.2")
                            .font(s.icon(10.5, weight: .semibold))
                        Text(controller.isSpeaking ? "停止" : "試聽")
                            .font(s.font(11, weight: .bold))
                    }
                    .foregroundStyle(controller.isSpeaking ? palette.accentInk : palette.accent)
                    .padding(.horizontal, s.pt(8))
                    .padding(.vertical, s.pt(4))
                    .background(
                        controller.isSpeaking ? palette.accent : palette.accentSoft,
                        in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                            .stroke(palette.accent, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }

            HStack(spacing: s.pt(4)) {
                ForEach(SpeechRate.allCases, id: \.self) { rate in
                    let isSelected = controller.selectedSpeechRate == rate
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            controller.selectSpeechRateAndAudition(rate)
                        }
                    } label: {
                        Text(rate.onboardingMultiplierLabel)
                            .font(s.font(10.5, weight: isSelected ? .bold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? palette.accent : palette.inkSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: s.pt(28))
                            .background(
                                isSelected ? palette.accentSoft : palette.bgSurface,
                                in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: isSelected ? 1.2 : 1)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .pointingHandHover()
                }
            }
        }
    }

    // MARK: - Shared Sidebar Helpers

    private func paneHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: s.pt(4)) {
            Text(title)
                .font(s.font(18, weight: .bold))
                .foregroundStyle(palette.inkPrimary)
            Text(subtitle)
                .font(s.font(12))
                .foregroundStyle(palette.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, s.pt(14))
    }

    private func footerRow(showBack: Bool, nextTitle: String, onNext: @escaping () -> Void) -> some View {
        HStack(spacing: s.pt(8)) {
            if showBack {
                Button {
                    withAnimation(.easeOut(duration: 0.24)) {
                        controller.goToPreviousSettingsStep()
                    }
                } label: {
                    Image(systemName: "arrow.left")
                        .font(s.icon(13, weight: .bold))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: s.pt(38), height: s.pt(36))
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()
                .accessibilityLabel("上一步")
            }

            Button {
                withAnimation(.easeOut(duration: 0.24)) {
                    onNext()
                }
            } label: {
                Text(nextTitle)
                    .font(s.font(13, weight: .bold))
                    .foregroundStyle(palette.accentInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: s.pt(36))
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandHover()
        }
    }
}
