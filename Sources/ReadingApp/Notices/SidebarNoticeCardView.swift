import AppKit
import SwiftUI

// @elyx .scratch/components/sidebar-notice-card.elyx
// @elyx .scratch/phase7-1-about-and-update/about-and-update-complete-flow.elyx#updateCardMotionSpec

/// 左側導覽列「設定」分隔線上方 10px 處的共用「導覽列小卡」堆疊容器。
struct SidebarNoticeStackContainerView: View {
    let queue: SidebarNoticeQueue
    let palette: ThemePalette

    @State private var frontCardHeight: CGFloat = 0

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        let layers = queue.visibleStack
        Group {
            if !layers.isEmpty {
                ZStack(alignment: .bottom) {
                    ForEach(Array(layers.reversed())) { layer in
                        stackedCardView(for: layer)
                            .zIndex(Double(SidebarNoticeMotionTokens.maxVisibleStackedCount - layer.depth))
                    }
                }
                .padding(.top, queue.topPeekPadding)
                .padding(.bottom, SidebarNoticeMotionTokens.anchorBottomSpacing)
                .transition(cardContainerTransition)
            }
        }
        .animation(
            reduceMotion
                ? .easeInOut(duration: 0.18)
                : (layers.isEmpty
                    ? .easeIn(duration: SidebarNoticeMotionTokens.exitDuration)
                    : .spring(
                        duration: SidebarNoticeMotionTokens.enterDuration,
                        bounce: SidebarNoticeMotionTokens.enterBounce
                    )),
            value: layers.isEmpty
        )
        .animation(
            reduceMotion
                ? .easeInOut(duration: 0.18)
                : .easeOut(duration: SidebarNoticeMotionTokens.promoteDuration),
            value: layers.map(\.id)
        )
        .animation(
            .easeOut(duration: SidebarNoticeMotionTokens.heightMorphDuration),
            value: frontCardHeight
        )
    }

    private var cardContainerTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .offset(y: SidebarNoticeMotionTokens.enterOffsetY)
                .combined(with: .scale(scale: SidebarNoticeMotionTokens.enterScale, anchor: .bottom))
                .combined(with: .opacity)
                .animation(.spring(
                    duration: SidebarNoticeMotionTokens.enterDuration,
                    bounce: SidebarNoticeMotionTokens.enterBounce
                )),
            removal: .offset(y: SidebarNoticeMotionTokens.exitOffsetY)
                .combined(with: .scale(scale: SidebarNoticeMotionTokens.exitScale, anchor: .bottom))
                .combined(with: .opacity)
                .animation(.easeIn(duration: SidebarNoticeMotionTokens.exitDuration))
        )
    }

    @ViewBuilder
    private func stackedCardView(for layer: StackedNoticeCard) -> some View {
        let card = SidebarNoticeCardView(
            item: layer.item,
            queue: queue,
            palette: palette,
            cornerRadius: layer.cornerRadius,
            isInteractive: layer.isInteractive
        )

        if layer.depth == 0 {
            card
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { newHeight in
                    if newHeight > 0 {
                        frontCardHeight = newHeight
                    }
                }
        } else {
            // 後方卡片以頂邊對齊主卡向上錯開 10px/19px，並裁切高度不超過主卡底邊，絕不露底。
            card
                .frame(width: SidebarNoticeMotionTokens.cardWidth * layer.scale, alignment: .top)
                .frame(
                    height: frontCardHeight > 0 ? frontCardHeight : nil,
                    alignment: .top
                )
                .clipShape(RoundedRectangle(cornerRadius: layer.cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: layer.cornerRadius, style: .continuous)
                        .strokeBorder(palette.borderHairline, lineWidth: 1)
                )
                .opacity(layer.opacity)
                .offset(y: layer.yOffset)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Single Card Shell

struct SidebarNoticeCardView: View {
    let item: SidebarNoticeItem
    let queue: SidebarNoticeQueue
    let palette: ThemePalette
    let cornerRadius: CGFloat
    let isInteractive: Bool

    @State private var waveProgress: CGFloat = -0.45
    @State private var isWaveActive: Bool = false
    @State private var hasSettledCompletionCTA: Bool = true
    @State private var elasticShakeOffset: CGFloat = 0
    @State private var failShakeOffset: CGFloat = 0
    @State private var lastWaveToken: Int = -1
    @State private var lastShakeToken: Int = -1

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private var waveToken: Int? {
        if case .task(_, .completed(_, let token)) = item.payload {
            return token
        }
        return nil
    }

    private var shakeToken: Int? {
        if case .task(_, .failed(_, _, let token)) = item.payload {
            return token
        }
        return nil
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        cardContent
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgSurface)
            .overlay {
                if isWaveActive {
                    completionWaveOverlay
                }
            }
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    isWaveActive ? palette.hlMasteredDot : palette.borderHairline,
                    lineWidth: 1
                )
            )
            .offset(x: elasticShakeOffset + failShakeOffset)
            .animation(
                .easeOut(duration: SidebarNoticeMotionTokens.heightMorphDuration),
                value: item.payload
            )
            .onAppear {
                if let token = waveToken, token != lastWaveToken {
                    lastWaveToken = token
                    triggerCompletionWave()
                }
                if let token = shakeToken, token != lastShakeToken {
                    lastShakeToken = token
                    triggerFailureShake()
                }
            }
            .onChange(of: waveToken) { _, newValue in
                if let token = newValue, token != lastWaveToken {
                    lastWaveToken = token
                    triggerCompletionWave()
                }
            }
            .onChange(of: shakeToken) { _, newValue in
                if let token = newValue, token != lastShakeToken {
                    lastShakeToken = token
                    triggerFailureShake()
                }
            }
    }

    @ViewBuilder
    private var cardContent: some View {
        switch item.payload {
        case .promo(let visual, let title, let description):
            promoBody(visual: visual, title: title, description: description)
        case .task(let title, let state):
            taskBody(title: title, state: state)
        case .toast(let badge, let title, let description, let action, _):
            toastBody(badge: badge, title: title, description: description, action: action)
        }
    }

    // MARK: - Template A: Promo Card

    private func promoBody(visual: SidebarNoticePromoVisual, title: String, description: String) -> some View {
        Button {
            guard isInteractive else { return }
            queue.handlePromoTap(id: item.id)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                promoBanner(visual: visual)
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .center, spacing: 6) {
                        Text(title)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(palette.accent)
                    }
                    Text(description)
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.inkMuted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 11)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    @ViewBuilder
    private func promoBanner(visual: SidebarNoticePromoVisual) -> some View {
        ZStack(alignment: .top) {
            palette.bgSurfaceSoft
            switch visual {
            case .updateBook:
                UpdateFlatBookBannerGraphic(palette: palette)
                    .padding(.top, 15)
            case .genericSlot(let label):
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(palette.bgCanvas)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(palette.borderStrong, lineWidth: 1)
                    )
                    .overlay(
                        Text(label)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(palette.inkMuted)
                    )
                    .frame(width: 124, height: 48)
                    .padding(.top, 14)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 76)
        .clipped()
    }

    // MARK: - Template B: Task Progress Card

    private func taskBody(title: String, state: SidebarNoticeTaskState) -> some View {
        let isFailed: Bool = {
            if case .failed = state { return true }
            return false
        }()

        return VStack(alignment: .leading, spacing: isFailed ? 9 : 11) {
            // 單行垂直置中標題列（無二級狀態副標）
            HStack(alignment: .center, spacing: 6) {
                SidebarNoticeBadgeView(
                    kind: item.badgeKind ?? .download,
                    isPulsing: item.isDownloadBadgePulsing && !reduceMotion,
                    palette: palette
                )
                Text(title)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                taskTrailingControls(for: state)
            }
            .frame(minHeight: 22)

            switch state {
            case .downloading(let progress, let remainingText, _):
                taskProgressSection(
                    progress: progress,
                    isCompleted: false,
                    rightText: remainingText ?? ""
                )
            case .paused(let progress, let remainingText):
                taskProgressSection(
                    progress: progress,
                    isCompleted: false,
                    rightText: remainingText ?? ""
                )
            case .completed(let primaryActionTitle, _):
                taskProgressSection(
                    progress: 1.0,
                    isCompleted: true,
                    rightText: "已完成"
                )
                if let primaryActionTitle, !primaryActionTitle.isEmpty, hasSettledCompletionCTA {
                    primaryCTAButton(title: primaryActionTitle) {
                        queue.handlePrimaryAction(id: item.id)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            case .failed(let message, let retryTitle, _):
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                secondaryCTAButton(title: retryTitle) {
                    queue.handleRetry(id: item.id)
                }
            }
        }
        .padding(11)
    }

    @ViewBuilder
    private func taskTrailingControls(for state: SidebarNoticeTaskState) -> some View {
        switch state {
        case .downloading, .paused:
            let isPaused: Bool = {
                if case .paused = state { return true }
                return false
            }()
            let showPauseOrPlay: Bool = {
                switch state {
                case .downloading(_, _, let canPause): return canPause
                case .paused: return true
                default: return false
                }
            }()
            HStack(spacing: 4) {
                if showPauseOrPlay {
                    // 同一結構身份切換 pause.fill / play.fill，確保原生 .symbolEffect(.replace) 正確動畫
                    SidebarNoticeCircleButton(
                        symbolName: isPaused ? "play.fill" : "pause.fill",
                        symbolSize: 9,
                        foreground: isPaused ? palette.inkPrimary : palette.inkSecondary,
                        palette: palette,
                        accessibilityLabel: isPaused ? "繼續" : "暫停"
                    ) {
                        if isPaused {
                            queue.handleResume(id: item.id)
                        } else {
                            queue.handlePause(id: item.id)
                        }
                    }
                }
                SidebarNoticeCircleButton(
                    symbolName: "xmark",
                    symbolSize: 9.5,
                    foreground: palette.inkSecondary,
                    palette: palette,
                    accessibilityLabel: "取消"
                ) {
                    queue.handleCancel(id: item.id)
                }
            }
            .transition(.opacity)
        case .completed:
            EmptyView()
        case .failed:
            SidebarNoticeCircleButton(
                symbolName: "xmark",
                symbolSize: 9.5,
                foreground: palette.inkSecondary,
                palette: palette,
                accessibilityLabel: "關閉"
            ) {
                queue.handleCancel(id: item.id)
            }
        }
    }

    private func taskProgressSection(progress: Double, isCompleted: Bool, rightText: String) -> some View {
        let clamped = min(1.0, max(0.0, progress))
        let pct = Int((clamped * 100).rounded())

        return VStack(alignment: .leading, spacing: 7) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(palette.bgSurfaceSoft)
                    Capsule()
                        .fill(isCompleted ? palette.hlMasteredDot : palette.accent)
                        .frame(width: max(clamped > 0 ? 6 : 0, geo.size.width * clamped))
                        .animation(.easeOut(duration: 0.25), value: clamped)
                }
            }
            .frame(height: 6)

            HStack(alignment: .center) {
                Text("\(pct)%")
                    .font(.system(size: 11.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(isCompleted ? palette.hlMasteredDot : palette.inkPrimary)
                Spacer(minLength: 4)
                if !rightText.isEmpty {
                    Text(rightText)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(isCompleted ? palette.hlMasteredInk : palette.inkMuted)
                }
            }
        }
    }

    // MARK: - Template C: Lightweight Toast Card

    private func toastBody(
        badge: SidebarNoticeBadgeKind,
        title: String,
        description: String,
        action: SidebarNoticeAction?
    ) -> some View {
        VStack(alignment: .leading, spacing: action == nil ? 6 : 8) {
            HStack(alignment: .center, spacing: 6) {
                SidebarNoticeBadgeView(kind: badge, isPulsing: false, palette: palette)
                Text(title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                SidebarNoticeCircleButton(
                    symbolName: "xmark",
                    symbolSize: 9.5,
                    foreground: palette.inkSecondary,
                    palette: palette,
                    accessibilityLabel: "關閉"
                ) {
                    queue.dismiss(id: item.id)
                }
            }
            .frame(minHeight: 22)

            if !description.isEmpty {
                Text(description)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let action {
                if action.isPrimary {
                    primaryCTAButton(title: action.title) {
                        queue.handlePrimaryAction(id: item.id)
                    }
                } else {
                    secondaryCTAButton(title: action.title) {
                        queue.handleSecondaryAction(id: item.id)
                    }
                }
            }
        }
        .padding(12)
    }

    // MARK: - Unified 30pt Full-Width CTA Buttons

    private func primaryCTAButton(title: String, action: @escaping () -> Void) -> some View {
        Button {
            guard isInteractive else { return }
            action()
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(palette.accentInk)
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(palette.accent)
                )
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    private func secondaryCTAButton(title: String, action: @escaping () -> Void) -> some View {
        Button {
            guard isInteractive else { return }
            action()
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(palette.inkPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(palette.bgSurfaceSoft)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(palette.borderStrong, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    // MARK: - Complete Wave Overlay & Micro-Shake Animations

    private var completionWaveOverlay: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack {
                Ellipse()
                    .fill(palette.hlMasteredDot.opacity(0.16))
                    .frame(width: width * 0.72, height: geo.size.height * 1.45)
                    .blur(radius: 10)
                    .offset(x: (waveProgress - 0.14) * width)
                Ellipse()
                    .fill(palette.hlMasteredDot.opacity(0.24))
                    .frame(width: width * 0.42, height: geo.size.height * 1.35)
                    .blur(radius: 6)
                    .offset(x: waveProgress * width)
                Ellipse()
                    .fill(palette.hlMasteredDot.opacity(0.18))
                    .frame(width: width * 0.24, height: geo.size.height * 1.2)
                    .blur(radius: 4)
                    .offset(x: (waveProgress + 0.12) * width)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
        }
    }

    private func triggerCompletionWave() {
        guard !reduceMotion else {
            hasSettledCompletionCTA = true
            return
        }
        waveProgress = -0.65
        isWaveActive = true
        hasSettledCompletionCTA = false

        withAnimation(.easeInOut(duration: SidebarNoticeMotionTokens.completeWaveDuration)) {
            waveProgress = 0.85
        }

        // 依 SidebarNoticeMotionTokens.completeShakeDuration (640ms) 分配 5 段輕微彈性抖動
        let stepDuration = SidebarNoticeMotionTokens.completeShakeDuration / 5.0
        let stepNanos = UInt64(stepDuration * 1_000_000_000)
        Task { @MainActor in
            let offsets: [CGFloat] = [2.4, -2.0, 1.1, -0.5, 0]
            for offset in offsets {
                withAnimation(.easeInOut(duration: stepDuration)) {
                    elasticShakeOffset = offset
                }
                try? await Task.sleep(nanoseconds: stepNanos)
            }
        }

        // 綠波散去後回復原本純白底色與細框，再平滑向上展開「立即重啟」按鈕
        Task { @MainActor in
            let waveNanos = UInt64(SidebarNoticeMotionTokens.completeWaveDuration * 1_000_000_000)
            try? await Task.sleep(nanoseconds: waveNanos)
            withAnimation(.easeOut(duration: SidebarNoticeMotionTokens.heightMorphDuration)) {
                isWaveActive = false
                hasSettledCompletionCTA = true
            }
        }
    }

    private func triggerFailureShake() {
        guard !reduceMotion else { return }
        Task { @MainActor in
            let steps: [(CGFloat, UInt64)] = [
                (-4.5, 65_000_000),
                (4.5, 65_000_000),
                (-3.0, 65_000_000),
                (2.5, 65_000_000),
                (-1.0, 60_000_000),
                (0, 60_000_000)
            ]
            for (offset, delay) in steps {
                withAnimation(.easeInOut(duration: 0.06)) {
                    failShakeOffset = offset
                }
                try? await Task.sleep(nanoseconds: delay)
            }
        }
    }
}

// MARK: - 18×18 Semantic Badge with SF Replace & Download Pulse

struct SidebarNoticeBadgeView: View {
    let kind: SidebarNoticeBadgeKind
    let isPulsing: Bool
    let palette: ThemePalette

    @State private var pulseDown: Bool = false

    var body: some View {
        ZStack {
            Circle()
                .fill(kind.backgroundColor(in: palette))
                .animation(
                    .easeInOut(duration: SidebarNoticeMotionTokens.badgeFillTransitionDuration),
                    value: kind
                )

            Image(systemName: kind.symbolName)
                .font(.system(size: kind == .info ? 9.5 : 10, weight: .bold))
                .foregroundStyle(kind.foregroundColor(in: palette))
                .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                .offset(y: (kind == .download && isPulsing && pulseDown) ? 1.5 : 0)
        }
        .frame(width: 18, height: 18)
        .onAppear {
            updatePulseState()
        }
        .onChange(of: isPulsing) { _, _ in
            updatePulseState()
        }
        .onChange(of: kind) { _, _ in
            updatePulseState()
        }
    }

    private func updatePulseState() {
        if kind == .download && isPulsing {
            pulseDown = false
            withAnimation(.easeInOut(duration: 0.72).repeatForever(autoreverses: true)) {
                pulseDown = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.16)) {
                pulseDown = false
            }
        }
    }
}

// MARK: - 22×22 Circle Action Button with SF Replace

struct SidebarNoticeCircleButton: View {
    let symbolName: String
    let symbolSize: CGFloat
    let foreground: Color
    let palette: ThemePalette
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(palette.bgSurfaceSoft)
                Image(systemName: symbolName)
                    .font(.system(size: symbolSize, weight: .bold))
                    .foregroundStyle(foreground)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 22, height: 22)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
        .accessibilityLabel(accessibilityLabel)
    }
}

// MARK: - Phase 7-1 Flat Book Update Banner Graphic (124×86)

struct UpdateFlatBookBannerGraphic: View {
    let palette: ThemePalette

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(palette.accent)
                .frame(width: 124, height: 86)

            // Left Page (55×74 at x:6, y:6)
            ZStack(alignment: .topLeading) {
                UnevenRoundedRectangle(
                    topLeadingRadius: 5,
                    bottomLeadingRadius: 5,
                    bottomTrailingRadius: 2,
                    topTrailingRadius: 2
                )
                .fill(palette.bgCanvas)
                .frame(width: 55, height: 74)

                Text("Aa")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .offset(x: 10, y: 11)

                Capsule()
                    .fill(palette.borderStrong)
                    .frame(width: 32, height: 3)
                    .offset(x: 11, y: 45)

                Capsule()
                    .fill(palette.borderStrong)
                    .frame(width: 22, height: 3)
                    .offset(x: 11, y: 53)
            }
            .offset(x: 6, y: 6)

            // Spine (2×74 at x:61, y:6)
            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: 2, height: 74)
                .offset(x: 61, y: 6)

            // Right Page (55×74 at x:63, y:6)
            ZStack(alignment: .topLeading) {
                UnevenRoundedRectangle(
                    topLeadingRadius: 2,
                    bottomLeadingRadius: 2,
                    bottomTrailingRadius: 5,
                    topTrailingRadius: 5
                )
                .fill(palette.bgCanvas)
                .frame(width: 55, height: 74)

                Capsule()
                    .fill(palette.hlUnknownDot)
                    .frame(width: 28, height: 7)
                    .offset(x: 16, y: 13)

                Capsule()
                    .fill(palette.borderStrong)
                    .frame(width: 35, height: 3)
                    .offset(x: 10, y: 25)

                Capsule()
                    .fill(palette.hlLearningDot)
                    .frame(width: 28, height: 7)
                    .offset(x: 12, y: 33)

                Capsule()
                    .fill(palette.borderStrong)
                    .frame(width: 35, height: 3)
                    .offset(x: 10, y: 45)

                Capsule()
                    .fill(palette.hlMasteredDot)
                    .frame(width: 26, height: 7)
                    .offset(x: 10, y: 53)
            }
            .offset(x: 63, y: 6)
        }
        .frame(width: 124, height: 86)
        .accessibilityHidden(true)
    }
}
