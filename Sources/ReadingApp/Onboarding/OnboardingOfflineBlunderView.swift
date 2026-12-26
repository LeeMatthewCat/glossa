import SwiftUI

// MARK: - Unit 10 Garbled Blunder Card & Flying Red Exclamation Marks

/// Unit 10 離線翻譯翻車卡片：呈現明顯亂碼、短促震動故障感，並向四周噴出一波波紅色驚嘆號，讓使用者一眼察覺翻譯異常。
struct OnboardingOfflineBlunderCard: View {
    @Environment(\.interfaceScale) private var uiScale

    let text: String
    let transSize: CGFloat
    let isWindowAttached: Bool
    let palette: ThemePalette

    @State private var shakeOffsetX: CGFloat = 0
    @State private var glitchFrameIndex: Int = 0
    @State private var burstTrigger: Int = 0

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private static let glitchFrames: [String] = [
        "█░▒▓#@!齌囖?!§¤褠▓▒░%#驐糴█▒ERR!▓▒░臸@&%#▓░▒",
        "?!▓█░讟龤¤%#@糴▒▓—§囖█░驐&%#臸▓▒░FAULT_0x9F█!"
    ]

    private var alertRed: Color {
        palette.hlUnknownDot
    }

    private var alertInk: Color {
        palette.hlUnknownInk
    }

    private var displayedGarbledText: String {
        if glitchFrameIndex > 0, glitchFrameIndex <= Self.glitchFrames.count {
            return Self.glitchFrames[glitchFrameIndex - 1]
        }
        return text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: s.pt(7)) {
            HStack(spacing: s.pt(6)) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(s.icon(12, weight: .bold))
                    .foregroundStyle(alertInk)

                Text("離線翻譯異常 · 語境解析失敗")
                    .font(s.font(12, weight: .bold))
                    .foregroundStyle(alertInk)

                Text("ERR")
                    .font(s.font(10, weight: .heavy, design: .monospaced))
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, s.pt(5))
                    .padding(.vertical, s.pt(1.5))
                    .background(alertRed, in: RoundedRectangle(cornerRadius: s.pt(4), style: .continuous))
            }

            Text(displayedGarbledText)
                .font(s.font(max(14, transSize - 0.5), weight: .semibold, design: .monospaced))
                .foregroundStyle(alertInk)
                .lineSpacing(s.pt(4))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, s.pt(13))
        .padding(.vertical, s.pt(11))
        .background(
            palette.hlUnknownBg,
            in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                .stroke(alertRed.opacity(0.65), style: StrokeStyle(lineWidth: 1.4, dash: [s.pt(5), s.pt(3)]))
        )
        .offset(x: s.pt(shakeOffsetX))
        .overlay {
            OnboardingBlunderExclamationBurstView(
                trigger: burstTrigger,
                isWindowAttached: isWindowAttached,
                alertRed: alertRed
            )
            .allowsHitTesting(false)
        }
        .zIndex(30)
        .task(id: isWindowAttached) {
            guard isWindowAttached else { return }
            burstTrigger += 1

            // 登場瞬間短促故障閃爍 + 水平震動
            glitchFrameIndex = 1
            let shakeSteps: [(CGFloat, Int)] = [
                (7, 55), (-6, 55), (5, 55), (-4, 55), (2.5, 55), (0, 60)
            ]
            for (index, step) in shakeSteps.enumerated() {
                if index == 2 {
                    glitchFrameIndex = 2
                } else if index == 4 {
                    glitchFrameIndex = 0
                }
                withAnimation(.easeInOut(duration: 0.05)) {
                    shakeOffsetX = step.0
                }
                try? await Task.sleep(for: .milliseconds(step.1))
                if Task.isCancelled { return }
            }
            glitchFrameIndex = 0
            shakeOffsetX = 0

            // 約 1.15 秒後再來一次輕微故障餘震，配合第二波紅色驚嘆號飛出
            try? await Task.sleep(for: .milliseconds(800))
            if Task.isCancelled { return }
            glitchFrameIndex = 2
            withAnimation(.easeInOut(duration: 0.055)) { shakeOffsetX = -4 }
            try? await Task.sleep(for: .milliseconds(60))
            if Task.isCancelled { return }
            withAnimation(.easeInOut(duration: 0.055)) { shakeOffsetX = 4 }
            try? await Task.sleep(for: .milliseconds(60))
            if Task.isCancelled { return }
            glitchFrameIndex = 0
            withAnimation(.easeOut(duration: 0.08)) { shakeOffsetX = 0 }
        }
    }
}

/// 一波波向外飛出的紅色驚嘆號粒子圖層（完全確定性軌跡，不攔截點擊，無窗測試時不啟動動畫）。
/// 注意：不可加上忽略 `@State` 的自訂 `Equatable` + `.equatable()`，否則 SwiftUI 會吞掉後續粒子更新導致只噴出第 1 顆。
private struct OnboardingBlunderExclamationBurstView: View {
    struct Particle: Identifiable, Equatable {
        enum Kind: Equatable {
            case singleText
            case doubleText
            case triangleIcon
            case circleIcon
        }

        let id: Int
        let kind: Kind
        let startOffset: CGSize
        let peakOffset: CGSize
        let driftOffset: CGSize
        let fontSize: CGFloat
        let rotation: Double
        let delayMs: Int
    }

    let trigger: Int
    let isWindowAttached: Bool
    let alertRed: Color

    @State private var launchedIds: Set<Int> = []
    @State private var fadingIds: Set<Int> = []

    private static let particles: [Particle] = [
        // 第一波：剛翻出亂碼時立刻向四周猛烈噴出（12 個）
        Particle(id: 1, kind: .doubleText, startOffset: CGSize(width: -180, height: -4), peakOffset: CGSize(width: -275, height: -86), driftOffset: CGSize(width: -292, height: -116), fontSize: 24, rotation: -22, delayMs: 0),
        Particle(id: 2, kind: .triangleIcon, startOffset: CGSize(width: -110, height: -6), peakOffset: CGSize(width: -168, height: -112), driftOffset: CGSize(width: -180, height: -146), fontSize: 22, rotation: -14, delayMs: 35),
        Particle(id: 3, kind: .singleText, startOffset: CGSize(width: -35, height: -8), peakOffset: CGSize(width: -58, height: -128), driftOffset: CGSize(width: -64, height: -162), fontSize: 28, rotation: -8, delayMs: 60),
        Particle(id: 4, kind: .circleIcon, startOffset: CGSize(width: 45, height: -8), peakOffset: CGSize(width: 72, height: -118), driftOffset: CGSize(width: 82, height: -152), fontSize: 22, rotation: 11, delayMs: 25),
        Particle(id: 5, kind: .doubleText, startOffset: CGSize(width: 130, height: -4), peakOffset: CGSize(width: 205, height: -96), driftOffset: CGSize(width: 224, height: -126), fontSize: 25, rotation: 18, delayMs: 80),
        Particle(id: 6, kind: .singleText, startOffset: CGSize(width: 210, height: 0), peakOffset: CGSize(width: 315, height: -62), driftOffset: CGSize(width: 336, height: -86), fontSize: 27, rotation: 26, delayMs: 110),
        Particle(id: 7, kind: .triangleIcon, startOffset: CGSize(width: -220, height: 8), peakOffset: CGSize(width: -328, height: -24), driftOffset: CGSize(width: -348, height: -46), fontSize: 19, rotation: -28, delayMs: 130),
        Particle(id: 8, kind: .singleText, startOffset: CGSize(width: -145, height: 14), peakOffset: CGSize(width: -226, height: 64), driftOffset: CGSize(width: -242, height: 82), fontSize: 21, rotation: -18, delayMs: 150),
        Particle(id: 9, kind: .circleIcon, startOffset: CGSize(width: 170, height: 12), peakOffset: CGSize(width: 268, height: 58), driftOffset: CGSize(width: 286, height: 76), fontSize: 20, rotation: 20, delayMs: 165),
        Particle(id: 10, kind: .doubleText, startOffset: CGSize(width: 10, height: -2), peakOffset: CGSize(width: 14, height: -148), driftOffset: CGSize(width: 18, height: -182), fontSize: 22, rotation: 5, delayMs: 190),
        Particle(id: 11, kind: .singleText, startOffset: CGSize(width: -85, height: 10), peakOffset: CGSize(width: -120, height: 84), driftOffset: CGSize(width: -130, height: 102), fontSize: 24, rotation: -12, delayMs: 220),
        Particle(id: 12, kind: .triangleIcon, startOffset: CGSize(width: 95, height: 10), peakOffset: CGSize(width: 144, height: 82), driftOffset: CGSize(width: 156, height: 100), fontSize: 21, rotation: 15, delayMs: 245),

        // 第二波：餘震時再補噴一波紅色驚嘆號（6 個）
        Particle(id: 13, kind: .doubleText, startOffset: CGSize(width: -155, height: -6), peakOffset: CGSize(width: -248, height: -102), driftOffset: CGSize(width: -266, height: -134), fontSize: 23, rotation: -20, delayMs: 1100),
        Particle(id: 14, kind: .singleText, startOffset: CGSize(width: -25, height: -8), peakOffset: CGSize(width: -42, height: -136), driftOffset: CGSize(width: -48, height: -168), fontSize: 26, rotation: -6, delayMs: 1160),
        Particle(id: 15, kind: .triangleIcon, startOffset: CGSize(width: 85, height: -6), peakOffset: CGSize(width: 148, height: -116), driftOffset: CGSize(width: 162, height: -148), fontSize: 21, rotation: 14, delayMs: 1210),
        Particle(id: 16, kind: .circleIcon, startOffset: CGSize(width: 195, height: 2), peakOffset: CGSize(width: 298, height: -54), driftOffset: CGSize(width: 318, height: -80), fontSize: 20, rotation: 24, delayMs: 1260),
        Particle(id: 17, kind: .singleText, startOffset: CGSize(width: -195, height: 10), peakOffset: CGSize(width: -292, height: 52), driftOffset: CGSize(width: -310, height: 70), fontSize: 22, rotation: -24, delayMs: 1310),
        Particle(id: 18, kind: .doubleText, startOffset: CGSize(width: 120, height: 10), peakOffset: CGSize(width: 192, height: 74), driftOffset: CGSize(width: 210, height: 92), fontSize: 22, rotation: 16, delayMs: 1360)
    ]

    private static let sortedEvents: [(timeMs: Int, isFade: Bool, id: Int)] = particles.flatMap { particle in
        [
            (timeMs: particle.delayMs, isFade: false, id: particle.id),
            (timeMs: particle.delayMs + 980, isFade: true, id: particle.id)
        ]
    }.sorted { lhs, rhs in
        if lhs.timeMs != rhs.timeMs { return lhs.timeMs < rhs.timeMs }
        return !lhs.isFade && rhs.isFade
    }

    var body: some View {
        ZStack {
            ForEach(Self.particles) { particle in
                OnboardingBlunderParticleView(
                    particle: particle,
                    isLaunched: launchedIds.contains(particle.id),
                    isFading: fadingIds.contains(particle.id),
                    alertRed: alertRed
                )
                .equatable()
            }
        }
        .task(id: trigger) {
            guard isWindowAttached, trigger > 0 else { return }
            launchedIds.removeAll()
            fadingIds.removeAll()

            var elapsedMs = 0
            for event in Self.sortedEvents {
                let waitMs = max(0, event.timeMs - elapsedMs)
                if waitMs > 0 {
                    try? await Task.sleep(for: .milliseconds(waitMs))
                    if Task.isCancelled { return }
                    elapsedMs = event.timeMs
                }
                if event.isFade {
                    withAnimation(.easeIn(duration: 0.65)) {
                        _ = fadingIds.insert(event.id)
                    }
                } else {
                    withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.72)) {
                        _ = launchedIds.insert(event.id)
                    }
                }
            }
        }
    }
}

private struct OnboardingBlunderParticleView: View, Equatable {
    @Environment(\.interfaceScale) private var uiScale

    let particle: OnboardingBlunderExclamationBurstView.Particle
    let isLaunched: Bool
    let isFading: Bool
    let alertRed: Color

    nonisolated static func == (lhs: OnboardingBlunderParticleView, rhs: OnboardingBlunderParticleView) -> Bool {
        lhs.particle == rhs.particle &&
        lhs.isLaunched == rhs.isLaunched &&
        lhs.isFading == rhs.isFading &&
        lhs.alertRed == rhs.alertRed
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        let currentOffset: CGSize = isFading
            ? particle.driftOffset
            : (isLaunched ? particle.peakOffset : particle.startOffset)

        particleSymbol
            .foregroundStyle(alertRed)
            .shadow(color: alertRed.opacity(0.32), radius: s.pt(5), x: 0, y: s.pt(2))
            .rotationEffect(.degrees(isLaunched ? particle.rotation : 0))
            .scaleEffect(isFading ? 0.84 : (isLaunched ? 1.12 : 0.22))
            .offset(x: s.pt(currentOffset.width), y: s.pt(currentOffset.height))
            .opacity(isFading ? 0.0 : (isLaunched ? 1.0 : 0.0))
    }

    @ViewBuilder
    private var particleSymbol: some View {
        switch particle.kind {
        case .singleText:
            Text("!")
                .font(s.font(particle.fontSize, weight: .black, design: .rounded))
        case .doubleText:
            Text("!!")
                .font(s.font(particle.fontSize, weight: .black, design: .rounded))
        case .triangleIcon:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(s.icon(particle.fontSize, weight: .bold))
        case .circleIcon:
            Image(systemName: "exclamationmark.circle.fill")
                .font(s.icon(particle.fontSize, weight: .bold))
        }
    }
}
