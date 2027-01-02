import AppKit
import Observation
import SwiftUI

// @elyx .scratch/components/sidebar-notice-card.elyx
// @elyx .scratch/phase7-1-about-and-update/about-and-update-complete-flow.elyx#updateCardMotionSpec
// @elyx .scratch/phase7-2-toast-redesign/sidebar-toast-gallery.elyx#sidebarToastAllScenarios

/// 左側導覽列「設定」分隔線上方 10px 處的共用「導覽列小卡」堆疊容器。
struct SidebarNoticeStackContainerView: View {
    let queue: SidebarNoticeQueue
    let palette: ThemePalette
    var promoVisualBuilder: ((String, ThemePalette) -> AnyView?)? = nil

    @State private var frontCardHeight: CGFloat = 0
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// 首幀尚未量得前卡高度前隱藏後方排隊卡片，避免異高卡片從底部露餡閃爍。
    static func backCardLayout(
        for layer: StackedNoticeCard,
        frontCardHeight: CGFloat
    ) -> (isVisible: Bool, clippedHeight: CGFloat) {
        if layer.depth == 0 {
            return (true, frontCardHeight)
        }
        guard frontCardHeight > 0 else {
            return (false, 0)
        }
        return (true, frontCardHeight)
    }

    var body: some View {
        let layers = queue.visibleStack
        let backLayers = Array(layers.dropFirst())
        Group {
            if let frontLayer = layers.first {
                ZStack(alignment: .bottom) {
                    ForEach(Array(backLayers.reversed())) { layer in
                        let layout = Self.backCardLayout(for: layer, frontCardHeight: frontCardHeight)
                        if layout.isVisible {
                            backStackedCardView(for: layer, layout: layout)
                                .zIndex(Double(SidebarNoticeMotionTokens.maxVisibleStackedCount - layer.depth))
                        }
                    }

                    frontStackedCardView(for: frontLayer)
                        .zIndex(Double(SidebarNoticeMotionTokens.maxVisibleStackedCount))
                }
                .padding(.top, s.pt(queue.topPeekPadding))
                .padding(.bottom, s.pt(SidebarNoticeMotionTokens.anchorBottomSpacing))
                .transition(cardContainerTransition)
            }
        }
        // 保留水平餘裕保護失敗震動（±4.5pt），同時嚴格垂直裁切避免卡片動畫下緣壓到下方「設定」按鈕。
        .padding(.horizontal, s.pt(8))
        .clipped()
        .padding(.horizontal, -s.pt(8))
        .onChange(of: layers.isEmpty) { _, isEmpty in
            if isEmpty {
                frontCardHeight = 0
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
            value: backLayers.map(\.id)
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
            insertion: .offset(y: s.pt(SidebarNoticeMotionTokens.enterOffsetY))
                .combined(with: .scale(scale: SidebarNoticeMotionTokens.enterScale, anchor: .bottom))
                .combined(with: .opacity)
                .animation(.spring(
                    duration: SidebarNoticeMotionTokens.enterDuration,
                    bounce: SidebarNoticeMotionTokens.enterBounce
                )),
            removal: .offset(y: s.pt(SidebarNoticeMotionTokens.exitOffsetY))
                .combined(with: .scale(scale: SidebarNoticeMotionTokens.exitScale, anchor: .bottom))
                .combined(with: .opacity)
                .animation(.easeIn(duration: SidebarNoticeMotionTokens.exitDuration))
        )
    }

    private func frontStackedCardView(for layer: StackedNoticeCard) -> some View {
        SidebarNoticeCardView(
            item: layer.item,
            queue: queue,
            palette: palette,
            cornerRadius: layer.cornerRadius,
            isInteractive: true,
            promoVisualBuilder: promoVisualBuilder
        )
        .frame(maxWidth: .infinity)
        .onHover { hovering in
            queue.setHovering(hovering, id: layer.item.id)
        }
        .onChange(of: layer.item.id) { oldId, _ in
            queue.setHovering(false, id: oldId)
        }
        .onDisappear {
            queue.setHovering(false, id: layer.item.id)
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { newHeight in
            if newHeight > 0 {
                frontCardHeight = newHeight
            }
        }
    }

    private func backStackedCardView(
        for layer: StackedNoticeCard,
        layout: (isVisible: Bool, clippedHeight: CGFloat)
    ) -> some View {
        SidebarNoticeCardView(
            item: layer.item,
            queue: queue,
            palette: palette,
            cornerRadius: layer.cornerRadius,
            isInteractive: false,
            promoVisualBuilder: promoVisualBuilder
        )
        // 後方卡片以頂邊對齊主卡向上錯開 10px/19px，並裁切高度不超過主卡底邊，絕不露底。
        .frame(width: s.pt(SidebarNoticeMotionTokens.cardWidth) * layer.scale, alignment: .top)
        .frame(height: layout.clippedHeight, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: s.pt(layer.cornerRadius), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(layer.cornerRadius), style: .continuous)
                .strokeBorder(palette.borderHairline, lineWidth: 1)
        )
        .opacity(layer.opacity)
        .offset(y: s.pt(layer.yOffset))
        .transition(.opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Cancellable Motion Task Coordinator

/// 保存完成綠波與失敗震動的延遲動畫 Task handle，避免重觸發或退場時舊計時器覆寫狀態。
@MainActor @Observable
final class SidebarNoticeCardMotionController {
    typealias SleepHandler = @Sendable (UInt64) async throws -> Void

    var waveProgress: CGFloat = -0.45
    var isWaveActive: Bool = false
    var hasSettledCompletionCTA: Bool = true
    var elasticShakeOffset: CGFloat = 0
    var failShakeOffset: CGFloat = 0

    @ObservationIgnored var lastWaveToken: Int = -1
    @ObservationIgnored var lastShakeToken: Int = -1
    @ObservationIgnored private var completionGeneration: Int = 0
    @ObservationIgnored private var failureGeneration: Int = 0
    @ObservationIgnored private var completionWaveTask: Task<Void, Never>?
    @ObservationIgnored private var completionShakeTask: Task<Void, Never>?
    @ObservationIgnored private var failureShakeTask: Task<Void, Never>?
    @ObservationIgnored private let sleep: SleepHandler

    init(sleep: @escaping SleepHandler = { try await Task.sleep(nanoseconds: $0) }) {
        self.sleep = sleep
    }

    var hasActiveTasks: Bool {
        completionWaveTask != nil || completionShakeTask != nil || failureShakeTask != nil
    }

    func triggerCompletionWave(reduceMotion: Bool) {
        cancelCompletionWave(resetState: false)
        guard !reduceMotion else {
            isWaveActive = false
            elasticShakeOffset = 0
            hasSettledCompletionCTA = true
            return
        }

        completionGeneration += 1
        let gen = completionGeneration

        waveProgress = -0.65
        isWaveActive = true
        hasSettledCompletionCTA = false
        elasticShakeOffset = 0

        withAnimation(.easeInOut(duration: SidebarNoticeMotionTokens.completeWaveDuration)) {
            waveProgress = 0.85
        }

        let stepDuration = SidebarNoticeMotionTokens.completeShakeDuration / 5.0
        let stepNanos = UInt64(stepDuration * 1_000_000_000)
        let sleep = self.sleep

        completionShakeTask = Task { @MainActor [weak self] in
            defer {
                if self?.completionGeneration == gen {
                    self?.completionShakeTask = nil
                }
            }
            let offsets: [CGFloat] = [2.4, -2.0, 1.1, -0.5, 0]
            for offset in offsets {
                guard !Task.isCancelled, let self, self.completionGeneration == gen else { return }
                withAnimation(.easeInOut(duration: stepDuration)) {
                    self.elasticShakeOffset = offset
                }
                do {
                    try await sleep(stepNanos)
                } catch {
                    return
                }
            }
        }

        let waveNanos = UInt64(SidebarNoticeMotionTokens.completeWaveDuration * 1_000_000_000)
        completionWaveTask = Task { @MainActor [weak self] in
            defer {
                if self?.completionGeneration == gen {
                    self?.completionWaveTask = nil
                }
            }
            do {
                try await sleep(waveNanos)
            } catch {
                return
            }
            guard !Task.isCancelled, let self, self.completionGeneration == gen else { return }
            withAnimation(.easeOut(duration: SidebarNoticeMotionTokens.heightMorphDuration)) {
                self.isWaveActive = false
                self.hasSettledCompletionCTA = true
            }
        }
    }

    func triggerFailureShake(reduceMotion: Bool) {
        cancelFailureShake(resetOffset: true)
        guard !reduceMotion else { return }

        failureGeneration += 1
        let gen = failureGeneration
        let sleep = self.sleep

        failureShakeTask = Task { @MainActor [weak self] in
            defer {
                if self?.failureGeneration == gen {
                    self?.failureShakeTask = nil
                }
            }
            let steps: [(CGFloat, UInt64)] = [
                (-4.5, 65_000_000),
                (4.5, 65_000_000),
                (-3.0, 65_000_000),
                (2.5, 65_000_000),
                (-1.0, 60_000_000),
                (0, 60_000_000)
            ]
            for (offset, delay) in steps {
                guard !Task.isCancelled, let self, self.failureGeneration == gen else { return }
                withAnimation(.easeInOut(duration: 0.06)) {
                    self.failShakeOffset = offset
                }
                do {
                    try await sleep(delay)
                } catch {
                    return
                }
            }
        }
    }

    func cancelCompletionWave(resetState: Bool) {
        completionGeneration += 1
        completionWaveTask?.cancel()
        completionWaveTask = nil
        completionShakeTask?.cancel()
        completionShakeTask = nil
        if resetState {
            isWaveActive = false
            elasticShakeOffset = 0
            hasSettledCompletionCTA = true
        }
    }

    func cancelFailureShake(resetOffset: Bool) {
        failureGeneration += 1
        failureShakeTask?.cancel()
        failureShakeTask = nil
        if resetOffset {
            failShakeOffset = 0
        }
    }

    func cancelAll() {
        cancelCompletionWave(resetState: true)
        cancelFailureShake(resetOffset: true)
    }

    func resetForNewItem() {
        cancelAll()
        lastWaveToken = -1
        lastShakeToken = -1
    }
}

// MARK: - Single Card Shell

struct SidebarNoticeCardView: View {
    let item: SidebarNoticeItem
    let queue: SidebarNoticeQueue
    let palette: ThemePalette
    let cornerRadius: CGFloat
    let isInteractive: Bool
    var promoVisualBuilder: ((String, ThemePalette) -> AnyView?)? = nil

    @State private var motion = SidebarNoticeCardMotionController()
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private var waveToken: Int? {
        switch item.payload {
        case .task(_, .completed(_, let token)),
             .task(_, .completedQuiet(_, let token)):
            return token
        default:
            return nil
        }
    }

    private var shakeToken: Int? {
        if case .task(_, .failed(_, _, let token)) = item.payload {
            return token
        }
        return nil
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: s.pt(cornerRadius), style: .continuous)
        cardContent
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgSurface)
            .overlay {
                if motion.isWaveActive {
                    completionWaveOverlay
                }
            }
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    motion.isWaveActive ? palette.hlMasteredDot : palette.borderHairline,
                    lineWidth: 1
                )
            )
            .offset(x: motion.elasticShakeOffset + motion.failShakeOffset)
            .animation(
                .easeOut(duration: SidebarNoticeMotionTokens.heightMorphDuration),
                value: item.payload
            )
            .onAppear {
                syncMotionTokensForCurrentItem()
            }
            .onChange(of: item.id) { _, _ in
                motion.resetForNewItem()
                syncMotionTokensForCurrentItem()
            }
            .onChange(of: waveToken) { _, newValue in
                if let token = newValue {
                    if token != motion.lastWaveToken {
                        motion.lastWaveToken = token
                        motion.triggerCompletionWave(reduceMotion: reduceMotion)
                    }
                } else {
                    motion.cancelCompletionWave(resetState: true)
                }
            }
            .onChange(of: shakeToken) { _, newValue in
                if let token = newValue {
                    if token != motion.lastShakeToken {
                        motion.lastShakeToken = token
                        motion.triggerFailureShake(reduceMotion: reduceMotion)
                    }
                } else {
                    motion.cancelFailureShake(resetOffset: true)
                }
            }
            .onDisappear {
                motion.cancelAll()
            }
    }

    private func syncMotionTokensForCurrentItem() {
        if let token = waveToken, token != motion.lastWaveToken {
            motion.lastWaveToken = token
            motion.triggerCompletionWave(reduceMotion: reduceMotion)
        }
        if let token = shakeToken, token != motion.lastShakeToken {
            motion.lastShakeToken = token
            motion.triggerFailureShake(reduceMotion: reduceMotion)
        }
    }

    @ViewBuilder
    private var cardContent: some View {
        switch item.payload {
        case .promo(let visual, let title, let description, let primaryActionTitle):
            promoBody(
                visual: visual,
                title: title,
                description: description,
                primaryActionTitle: primaryActionTitle
            )
            .transition(.identity)
        case .task(let title, let state):
            taskBody(title: title, state: state)
                .transition(.identity)
        case .toast(let badge, let title, let description, let action, _):
            toastBody(badge: badge, title: title, description: description, action: action)
                .transition(.identity)
        }
    }

    // MARK: - Template A: Promo Card (方案 A)

    private func promoBody(
        visual: SidebarNoticePromoVisual,
        title: String,
        description: String,
        primaryActionTitle: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            promoBanner(visual: visual)
            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)
            VStack(alignment: .leading, spacing: s.pt(7)) {
                HStack(alignment: .center, spacing: s.pt(6)) {
                    Text(title)
                        .font(s.font(13.5, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                        .contentTransition(.identity)
                    Spacer(minLength: s.pt(4))
                    SidebarNoticeCircleButton(
                        symbolName: "xmark",
                        symbolSize: 9.5,
                        foreground: palette.inkSecondary,
                        palette: palette,
                        accessibilityLabel: "關閉"
                    ) {
                        guard isInteractive else { return }
                        queue.dismiss(id: item.id)
                    }
                }

                Button {
                    guard isInteractive else { return }
                    queue.handlePromoTap(id: item.id)
                } label: {
                    Text(description)
                        .font(s.font(11.5))
                        .foregroundStyle(palette.inkMuted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()

                ThemedActionButton(
                    title: primaryActionTitle,
                    role: .primary,
                    layout: .fullWidthCard,
                    palette: palette
                ) {
                    guard isInteractive else { return }
                    queue.handlePrimaryAction(id: item.id)
                }
            }
            .padding(.top, s.pt(10))
            .padding(.horizontal, s.pt(11))
            .padding(.bottom, s.pt(11))
        }
    }

    @ViewBuilder
    private func promoBanner(visual: SidebarNoticePromoVisual) -> some View {
        ZStack(alignment: .top) {
            palette.bgSurfaceSoft
            switch visual {
            case .custom(let id):
                if let customView = promoVisualBuilder?(id, palette) {
                    customView
                } else {
                    genericPromoSlot(label: id)
                }
            case .genericSlot(let label):
                genericPromoSlot(label: label)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: s.pt(76))
        .clipped()
    }

    private func genericPromoSlot(label: String) -> some View {
        RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
            .fill(palette.bgCanvas)
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                    .strokeBorder(palette.borderStrong, lineWidth: 1)
            )
            .overlay(
                Text(label)
                    .font(s.font(11, weight: .bold))
                    .foregroundStyle(palette.inkMuted)
            )
            .frame(width: s.pt(124), height: s.pt(48))
            .padding(.top, s.pt(14))
    }

    // MARK: - Template B: Task Progress Card

    private func taskBody(title: String, state: SidebarNoticeTaskState) -> some View {
        let isFailed: Bool = {
            if case .failed = state { return true }
            return false
        }()

        return VStack(alignment: .leading, spacing: s.pt(isFailed ? 9 : 11)) {
            // 單行垂直置中標題列（無二級狀態副標）
            HStack(alignment: .center, spacing: s.pt(6)) {
                SidebarNoticeBadgeView(
                    kind: item.badgeKind ?? .download,
                    isPulsing: item.isDownloadBadgePulsing && !reduceMotion,
                    palette: palette
                )
                Text(title)
                    .font(s.font(11.5, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentTransition(.identity)
                Spacer(minLength: s.pt(4))
                taskTrailingControls(for: state)
            }
            .frame(minHeight: s.pt(22))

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
                if let primaryActionTitle, !primaryActionTitle.isEmpty, motion.hasSettledCompletionCTA {
                    ThemedActionButton(
                        title: primaryActionTitle,
                        role: .primary,
                        layout: .fullWidthCard,
                        palette: palette
                    ) {
                        guard isInteractive else { return }
                        queue.handlePrimaryAction(id: item.id)
                    }
                    .transition(.identity)
                }
            case .completedQuiet(let hint, _):
                taskProgressSection(
                    progress: 1.0,
                    isCompleted: true,
                    rightText: ""
                )
                Text(hint)
                    .font(s.font(11))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            case .failed(let message, let retryTitle, _):
                Text(message)
                    .font(s.font(11))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                ThemedActionButton(
                    title: retryTitle,
                    role: .secondary,
                    layout: .fullWidthCard,
                    palette: palette
                ) {
                    guard isInteractive else { return }
                    queue.handleRetry(id: item.id)
                }
            }
        }
        .padding(s.pt(11))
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
            HStack(spacing: s.pt(4)) {
                if showPauseOrPlay {
                    // 同一結構身份切換 pause.fill / play.fill，確保原生 .symbolEffect(.replace) 正確動畫
                    SidebarNoticeCircleButton(
                        symbolName: isPaused ? "play.fill" : "pause.fill",
                        symbolSize: 9,
                        foreground: isPaused ? palette.inkPrimary : palette.inkSecondary,
                        palette: palette,
                        accessibilityLabel: isPaused ? "繼續" : "暫停"
                    ) {
                        guard isInteractive else { return }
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
                    guard isInteractive else { return }
                    queue.handleCancel(id: item.id)
                }
            }
            .transition(.identity)
        case .completed, .completedQuiet:
            EmptyView()
        case .failed:
            SidebarNoticeCircleButton(
                symbolName: "xmark",
                symbolSize: 9.5,
                foreground: palette.inkSecondary,
                palette: palette,
                accessibilityLabel: "關閉"
            ) {
                guard isInteractive else { return }
                queue.handleCancel(id: item.id)
            }
        }
    }

    private func taskProgressSection(progress: Double, isCompleted: Bool, rightText: String) -> some View {
        let clamped = min(1.0, max(0.0, progress))
        let pct = Int((clamped * 100).rounded())

        return VStack(alignment: .leading, spacing: s.pt(7)) {
            CapsuleProgressBar(
                fraction: clamped,
                fill: isCompleted ? palette.hlMasteredDot : palette.accent,
                palette: palette
            )

            HStack(alignment: .center) {
                Text("\(pct)%")
                    .font(s.font(11.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(isCompleted ? palette.hlMasteredDot : palette.inkPrimary)
                Spacer(minLength: s.pt(4))
                if !rightText.isEmpty {
                    Text(rightText)
                        .font(s.font(11))
                        .monospacedDigit()
                        .foregroundStyle(isCompleted ? palette.hlMasteredInk : palette.inkMuted)
                }
            }
        }
    }

    // MARK: - Template C: Lightweight Toast Card
    // @elyx .scratch/phase7-2-toast-redesign/sidebar-toast-gallery.elyx#sidebarToastAllScenarios

    private func toastBody(
        badge: SidebarNoticeBadgeKind,
        title: String,
        description: String,
        action: SidebarNoticeAction?
    ) -> some View {
        let showsCloseButton = item.showsCloseButton
        return VStack(alignment: .leading, spacing: s.pt(action == nil ? 6 : 8)) {
            HStack(alignment: .center, spacing: s.pt(6)) {
                SidebarNoticeBadgeView(kind: badge, isPulsing: false, palette: palette)
                Text(title)
                    .font(s.font(12, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentTransition(.identity)
                Spacer(minLength: showsCloseButton ? s.pt(4) : 0)
                if showsCloseButton {
                    SidebarNoticeCircleButton(
                        symbolName: "xmark",
                        symbolSize: 9.5,
                        foreground: palette.inkSecondary,
                        palette: palette,
                        accessibilityLabel: "關閉"
                    ) {
                        guard isInteractive else { return }
                        queue.dismiss(id: item.id)
                    }
                }
            }
            .frame(minHeight: s.pt(showsCloseButton ? 22 : 18))

            if !description.isEmpty {
                Text(description)
                    .font(s.font(11))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let action {
                ThemedActionButton(
                    title: action.title,
                    role: action.isPrimary ? .primary : .secondary,
                    layout: .fullWidthCard,
                    palette: palette
                ) {
                    guard isInteractive else { return }
                    if action.isPrimary {
                        queue.handlePrimaryAction(id: item.id)
                    } else {
                        queue.handleSecondaryAction(id: item.id)
                    }
                }
            }
        }
        .padding(s.pt(12))
    }

    // MARK: - Complete Wave Overlay

    private var completionWaveOverlay: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack {
                Ellipse()
                    .fill(palette.hlMasteredDot.opacity(0.16))
                    .frame(width: width * 0.72, height: geo.size.height * 1.45)
                    .blur(radius: 10)
                    .offset(x: (motion.waveProgress - 0.14) * width)
                Ellipse()
                    .fill(palette.hlMasteredDot.opacity(0.24))
                    .frame(width: width * 0.42, height: geo.size.height * 1.35)
                    .blur(radius: 6)
                    .offset(x: motion.waveProgress * width)
                Ellipse()
                    .fill(palette.hlMasteredDot.opacity(0.18))
                    .frame(width: width * 0.24, height: geo.size.height * 1.2)
                    .blur(radius: 4)
                    .offset(x: (motion.waveProgress + 0.12) * width)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
        }
    }
}

// MARK: - 18×18 Semantic Badge with SF Replace & Download Pulse

struct SidebarNoticeBadgeView: View {
    let kind: SidebarNoticeBadgeKind
    let isPulsing: Bool
    let palette: ThemePalette

    @State private var pulseDown: Bool = false
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        ZStack {
            Circle()
                .fill(kind.backgroundColor(in: palette))
                .animation(
                    .easeInOut(duration: SidebarNoticeMotionTokens.badgeFillTransitionDuration),
                    value: kind
                )

            Image(systemName: kind.symbolName)
                .font(s.icon(10, weight: kind == .info ? .semibold : .bold))
                .foregroundStyle(kind.foregroundColor(in: palette))
                .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                .offset(y: (kind == .download && isPulsing && pulseDown) ? s.pt(1.5) : 0)
        }
        .frame(width: s.pt(18), height: s.pt(18))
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

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(palette.bgSurfaceSoft)
                Image(systemName: symbolName)
                    .font(s.icon(symbolSize, weight: .bold))
                    .foregroundStyle(foreground)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: s.pt(22), height: s.pt(22))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
        .accessibilityLabel(accessibilityLabel)
    }
}
