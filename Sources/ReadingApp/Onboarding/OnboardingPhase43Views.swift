import ReadingCore
import SwiftUI

// MARK: - Shared Warm Rounded Callout Card (4-2 Sidebar & 4-3 Stage Explanations)

public enum OnboardingWarmCalloutStyle: Equatable, Sendable {
    case sidebarCompact
    case stageFeature
}

/// 暖色圓角文字解釋卡：延續 4-2 側邊欄提示卡設計語言（暖底色、細框、頂部圖示標題＋精簡說明內文），
/// 供 4-2 左側導覽提示與 4-3 專有名詞／指代釐清閱讀舞台共用。
public struct OnboardingWarmCalloutCard: View, Equatable {
    @Environment(\.interfaceScale) private var uiScale

    public let systemImage: String
    public let title: String
    public let detail: String
    public var style: OnboardingWarmCalloutStyle
    public let palette: ThemePalette

    public nonisolated static func == (lhs: OnboardingWarmCalloutCard, rhs: OnboardingWarmCalloutCard) -> Bool {
        lhs.systemImage == rhs.systemImage &&
        lhs.title == rhs.title &&
        lhs.detail == rhs.detail &&
        lhs.style == rhs.style &&
        lhs.palette.windowTitlebarHex == rhs.palette.windowTitlebarHex
    }

    public init(
        systemImage: String,
        title: String,
        detail: String,
        style: OnboardingWarmCalloutStyle = .stageFeature,
        palette: ThemePalette
    ) {
        self.systemImage = systemImage
        self.title = title
        self.detail = detail
        self.style = style
        self.palette = palette
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    public var body: some View {
        let isCompact = style == .sidebarCompact
        VStack(alignment: .leading, spacing: s.pt(isCompact ? 5 : 7)) {
            HStack(spacing: s.pt(isCompact ? 5 : 8)) {
                if isCompact {
                    Image(systemName: systemImage)
                        .font(s.icon(12, weight: .semibold))
                        .foregroundStyle(palette.accent)
                } else {
                    Image(systemName: systemImage)
                        .font(s.icon(10.5, weight: .bold))
                        .foregroundStyle(palette.accentInk)
                        .frame(width: s.pt(20), height: s.pt(20))
                        .background(palette.accent, in: Circle())
                }
                Text(title)
                    .font(s.font(isCompact ? 12.5 : 13.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
                Spacer(minLength: 0)
            }

            Text(detail)
                .font(s.font(isCompact ? 12 : 13, weight: .regular))
                .foregroundStyle(isCompact ? palette.inkSecondary : palette.inkPrimary.opacity(0.86))
                .lineSpacing(s.pt(isCompact ? 3 : 3.5))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, s.pt(isCompact ? 11 : 14))
        .padding(.vertical, s.pt(isCompact ? 11 : 12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            palette.accentSoft.opacity(isCompact ? 0.75 : 0.68),
            in: RoundedRectangle(cornerRadius: s.pt(isCompact ? 10 : 11), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(isCompact ? 10 : 11), style: .continuous)
                .stroke(palette.accent.opacity(0.30), lineWidth: 1)
        )
    }
}

// MARK: - Unit 11 Inline Proper Noun Lookup Tray (Matches LookupTrayView)

public struct OnboardingProperNounLookupTrayView: View, Equatable {
    @Environment(\.interfaceScale) private var uiScale

    public let spec: OnboardingProperNounCardSpec
    public let palette: ThemePalette

    public nonisolated static func == (lhs: OnboardingProperNounLookupTrayView, rhs: OnboardingProperNounLookupTrayView) -> Bool {
        lhs.spec == rhs.spec &&
        lhs.palette.windowTitlebarHex == rhs.palette.windowTitlebarHex
    }

    public init(
        spec: OnboardingProperNounCardSpec,
        palette: ThemePalette
    ) {
        self.spec = spec
        self.palette = palette
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    // @elyx .scratch/phase7-6-onboarding-redesign/phase7-6-onboarding-flow.elyx#s15Unit11Transformer
    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header row: Headword + speaker + blue 專有名詞 badge + ⋯ + ×
            HStack(alignment: .center, spacing: s.pt(14)) {
                HStack(alignment: .center, spacing: s.pt(8)) {
                    Text(spec.headword)
                        .font(s.font(20, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)

                    if !spec.ipa.isEmpty {
                        Text(spec.ipa)
                            .font(s.font(13, design: .monospaced))
                            .foregroundStyle(palette.inkMuted)
                    }

                    Image(systemName: "speaker.wave.2")
                        .font(s.icon(13, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: s.pt(26), height: s.pt(26))
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                }

                Spacer(minLength: s.pt(8))

                HStack(spacing: s.pt(8)) {
                    HStack(spacing: s.pt(5)) {
                        Circle()
                            .fill(palette.hlProperDot)
                            .frame(width: s.pt(6), height: s.pt(6))
                        Text(spec.badgeLabel)
                            .font(s.font(11.5, weight: .bold))
                            .foregroundStyle(palette.hlProperDot)
                    }
                    .padding(.horizontal, s.pt(10))
                    .padding(.vertical, s.pt(5))
                    .background(palette.hlProperSurface, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                            .stroke(palette.hlProperBorder, lineWidth: 1)
                    )

                    Image(systemName: "ellipsis")
                        .font(s.icon(13, weight: .semibold))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: s.pt(26), height: s.pt(26))
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))

                    Image(systemName: "xmark")
                        .font(s.icon(12, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: s.pt(24), height: s.pt(24))
                }
            }

            HStack(spacing: s.pt(4)) {
                Image(systemName: "plus")
                    .font(s.icon(9.5, weight: .semibold))
                Text("加上標籤")
                    .font(s.font(10.5, weight: .medium))
            }
            .foregroundStyle(palette.inkMuted)
            .padding(.horizontal, s.pt(10))
            .padding(.vertical, s.pt(4))
            .background(palette.bgSurfaceSoft, in: Capsule())
            .overlay(Capsule().stroke(palette.borderStrong, lineWidth: 1))
            .padding(.top, s.pt(10))

            Divider()
                .overlay(palette.borderHairline)
                .padding(.vertical, s.pt(12))

            // 2-column split matching shipped LookupTrayView: left 釋義 / right counterpart white card
            HStack(alignment: .top, spacing: s.pt(16)) {
                VStack(alignment: .leading, spacing: s.pt(5)) {
                    Text("釋義")
                        .font(s.font(10.5, weight: .medium))
                        .foregroundStyle(palette.inkMuted)

                    Text(spec.explanationZh)
                        .font(s.font(12))
                        .foregroundStyle(palette.inkPrimary)
                        .lineSpacing(s.pt(3))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(width: 1)

                HStack(spacing: s.pt(8)) {
                    Text("查看一般詞條：\(spec.counterpartEnglish)")
                        .font(s.font(11.5, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)

                    Spacer(minLength: s.pt(4))

                    Text("前往 →")
                        .font(s.font(11.5, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .lineLimit(1)
                }
                .padding(.horizontal, s.pt(13))
                .padding(.vertical, s.pt(11))
                .frame(width: s.pt(262))
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }
        }
        .padding(.horizontal, s.pt(16))
        .padding(.vertical, s.pt(14))
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }
}

// MARK: - Unit 12 Inline Coreference Lookup Tray (Matches LookupTrayView.coreferenceBlock)

public struct OnboardingCoreferenceLookupTrayView: View, Equatable {
    @Environment(\.interfaceScale) private var uiScale

    public let spec: OnboardingCoreferenceCardSpec
    public let connectedModelId: String?
    public let palette: ThemePalette

    public nonisolated static func == (lhs: OnboardingCoreferenceLookupTrayView, rhs: OnboardingCoreferenceLookupTrayView) -> Bool {
        lhs.spec == rhs.spec &&
        lhs.connectedModelId == rhs.connectedModelId &&
        lhs.palette.windowTitlebarHex == rhs.palette.windowTitlebarHex
    }

    public init(
        spec: OnboardingCoreferenceCardSpec,
        connectedModelId: String? = nil,
        palette: ThemePalette
    ) {
        self.spec = spec
        self.connectedModelId = connectedModelId
        self.palette = palette
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var headerSubtitle: String {
        if let modelId = connectedModelId, !modelId.isEmpty {
            return "指代釐清 · \(modelId)"
        }
        return "指代釐清 · \(spec.defaultModelLabel)"
    }

    // @elyx .scratch/phase7-6-onboarding-redesign/phase7-6-onboarding-flow.elyx#s16Unit12Coreference
    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: s.pt(14)) {
                HStack(alignment: .center, spacing: s.pt(8)) {
                    Text(spec.pronoun)
                        .font(s.font(20, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)

                    if !spec.ipa.isEmpty {
                        Text(spec.ipa)
                            .font(s.font(12, design: .monospaced))
                            .foregroundStyle(palette.inkMuted)
                    }

                    Image(systemName: "speaker.wave.2")
                        .font(s.icon(13, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: s.pt(26), height: s.pt(26))
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                }

                Spacer(minLength: s.pt(8))

                HStack(spacing: s.pt(8)) {
                    HStack(spacing: s.pt(4)) {
                        Image(systemName: "plus")
                            .font(s.icon(11, weight: .bold))
                        Text("加入單字庫")
                            .font(s.font(11.5, weight: .bold))
                    }
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, s.pt(11))
                    .padding(.vertical, s.pt(5))
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))

                    Image(systemName: "ellipsis")
                        .font(s.icon(13, weight: .semibold))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: s.pt(26), height: s.pt(26))
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))

                    Image(systemName: "xmark")
                        .font(s.icon(12, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: s.pt(24), height: s.pt(24))
                }
            }

            Divider()
                .overlay(palette.borderHairline)
                .padding(.vertical, s.pt(10))

            VStack(alignment: .leading, spacing: s.pt(7)) {
                Text(headerSubtitle)
                    .font(s.font(10.5, weight: .bold))
                    .foregroundStyle(palette.corefInk)

                Text(spec.summaryZh)
                    .font(s.font(12.5, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .lineSpacing(s.pt(3))
                    .fixedSize(horizontal: false, vertical: true)

                Text("對應原文：「\(spec.targetDisplayText)」")
                    .font(s.font(11, weight: .bold))
                    .foregroundStyle(palette.corefInk)
                    .padding(.horizontal, s.pt(10))
                    .padding(.vertical, s.pt(4))
                    .background(palette.corefBg, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                            .stroke(palette.corefBorder, lineWidth: 1)
                    )
            }
            .padding(.horizontal, s.pt(13))
            .padding(.vertical, s.pt(11))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                    .stroke(palette.corefBorder, lineWidth: 1)
            )

            if !spec.examples.isEmpty {
                VStack(alignment: .leading, spacing: s.pt(5)) {
                    ForEach(Array(spec.examples.enumerated()), id: \.offset) { _, ex in
                        Text(
                            onboardingHighlightedExample(
                                ex.english,
                                headword: ex.highlightTerm,
                                inflections: [],
                                isPhrase: false,
                                fontSize: s.fontSize(11.5),
                                isSerif: false,
                                palette: palette
                            )
                        )
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, s.pt(9))
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(palette.borderStrong)
                                .frame(width: s.pt(2))
                        }
                    }
                }
                .padding(.top, s.pt(10))
            }
        }
        .padding(.horizontal, s.pt(16))
        .padding(.vertical, s.pt(14))
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }
}

// MARK: - Cross-Sentence Coreference Connector Overlay (Unit 12 "It" -> Unit 11 "Transformer")

enum OnboardingCorefGeomAnchor: Hashable, Sendable {
    case columnFrame
    case antecedentWord
    case antecedentToken(Int)
    case pronounWord
}

struct OnboardingCorefTargetGeometry: Equatable, Sendable {
    let firstLineRect: CGRect
    let boundingRect: CGRect
    let isSingleLine: Bool
}

struct OnboardingCorefGeomPreferenceKey: PreferenceKey {
    static var defaultValue: [OnboardingCorefGeomAnchor: CGRect] { [:] }

    static func reduce(value: inout [OnboardingCorefGeomAnchor: CGRect], nextValue: () -> [OnboardingCorefGeomAnchor: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct OnboardingCoreferenceConnectorCanvas: View, @preconcurrency Animatable {
    let plan: CoreferenceOverlayPlan
    var drawProgress: CGFloat
    let palette: ThemePalette
    let uiScale: CGFloat

    var animatableData: CGFloat {
        get { drawProgress }
        set { drawProgress = newValue }
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        Canvas { context, _ in
            guard plan.points.count >= 2 else { return }
            let clamped = max(0, min(1, drawProgress))
            guard clamped > 0.001 else { return }
            let polyline = RoundedPolylinePathBuilder.polylinePath(
                points: plan.points,
                radius: s.pt(plan.cornerRadius)
            )
            let strokeStyle = StrokeStyle(
                lineWidth: max(1.5, 2.0 * uiScale),
                lineCap: .round,
                lineJoin: .round,
                dash: plan.isDashed ? [s.pt(5), s.pt(4)] : []
            )
            let trimmed = polyline.trimmedPath(from: 0, to: clamped)
            if plan.isDashed, let y1 = plan.fadeStartY, let y2 = plan.fadeEndY {
                let grad = Gradient(stops: [
                    .init(color: palette.corefLine.opacity(0.92), location: 0.0),
                    .init(color: palette.corefLine.opacity(0.72), location: 0.72),
                    .init(color: palette.corefLine.opacity(0.22), location: 1.0)
                ])
                context.stroke(
                    trimmed,
                    with: .linearGradient(grad, startPoint: CGPoint(x: 0, y: y1), endPoint: CGPoint(x: 0, y: y2)),
                    style: strokeStyle
                )
            } else {
                context.stroke(trimmed, with: .color(palette.corefLine), style: strokeStyle)
            }

            if plan.showsArrowhead, clamped > 0.85 {
                let prev = plan.points[plan.points.count - 2]
                let tip = plan.points[plan.points.count - 1]
                let arrowPath = RoundedPolylinePathBuilder.arrowheadPath(
                    from: prev,
                    to: tip,
                    length: s.pt(7.5),
                    width: s.pt(6.5)
                )
                context.fill(arrowPath, with: .color(palette.corefLine))
            }
        }
        .allowsHitTesting(false)
    }
}

/// 導覽第 6 句專用跨句指代視覺連線覆蓋層：對齊正式閱讀頁 `ReaderConnectorOverlayCanvas` 與外層視口座標，
/// 沿左側留白畫出零壓字圓角折線與指向第 5 句 `Transformer architecture` 首行頂端中點的青藍色箭頭。
struct OnboardingCoreferenceConnectorOverlay: View {
    @Environment(\.interfaceScale) private var uiScale

    let anchors: [OnboardingCorefGeomAnchor: CGRect]
    var stageHeight: CGFloat = 0
    let isVisible: Bool
    let palette: ThemePalette

    @State private var drawProgress: CGFloat = 0

    var body: some View {
        let plan = Self.resolvePlan(anchors: anchors, stageHeight: stageHeight, uiScale: uiScale)
        ZStack {
            if isVisible, let plan, plan.points.count >= 2 {
                OnboardingCoreferenceConnectorCanvas(
                    plan: plan,
                    drawProgress: drawProgress,
                    palette: palette,
                    uiScale: uiScale
                )
            }
        }
        .allowsHitTesting(false)
        .onChange(of: isVisible) { _, visible in
            if visible {
                drawProgress = 0
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.46)) {
                    drawProgress = 1
                }
            } else {
                drawProgress = 0
            }
        }
        .onAppear {
            if isVisible {
                drawProgress = 1
            }
        }
    }

    static func resolveTargetGeometry(
        anchors: [OnboardingCorefGeomAnchor: CGRect],
        lineTolerance: CGFloat
    ) -> OnboardingCorefTargetGeometry? {
        var tokenRects: [CGRect] = anchors.compactMap { anchor, rect in
            if case .antecedentToken = anchor, rect.width > 0.5 && rect.height > 0.5 {
                return rect
            }
            return nil
        }
        if tokenRects.isEmpty, let fallback = anchors[.antecedentWord], fallback.width > 0.5 && fallback.height > 0.5 {
            tokenRects = [fallback]
        }
        guard !tokenRects.isEmpty else { return nil }
        tokenRects.sort { lhs, rhs in
            if abs(lhs.midY - rhs.midY) > lineTolerance { return lhs.midY < rhs.midY }
            return lhs.minX < rhs.minX
        }
        let first = tokenRects[0]
        let firstLineGroup = tokenRects.filter { abs($0.midY - first.midY) <= lineTolerance }
        let firstLineRect = firstLineGroup.dropFirst().reduce(first) { $0.union($1) }
        let boundingRect = tokenRects.dropFirst().reduce(first) { $0.union($1) }
        let isSingleLine = firstLineGroup.count == tokenRects.count
        return OnboardingCorefTargetGeometry(
            firstLineRect: firstLineRect,
            boundingRect: boundingRect,
            isSingleLine: isSingleLine
        )
    }

    static func resolvePlan(
        anchors: [OnboardingCorefGeomAnchor: CGRect],
        stageHeight: CGFloat,
        uiScale: CGFloat = 1.0
    ) -> CoreferenceOverlayPlan? {
        let s = InterfaceScaler(uiScale)
        guard let pronounRect = anchors[.pronounWord],
              pronounRect.width > 1, pronounRect.height > 1,
              let targetGeom = resolveTargetGeometry(anchors: anchors, lineTolerance: s.pt(12)),
              targetGeom.firstLineRect.width > 1 else {
            return nil
        }
        let columnMinX = anchors[.columnFrame]?.minX ?? min(pronounRect.minX, targetGeom.boundingRect.minX)
        let leftGutterX = max(s.pt(14), columnMinX - s.pt(18))
        let effectiveStageHeight = stageHeight > 0
            ? stageHeight
            : max(pronounRect.maxY, targetGeom.boundingRect.maxY) + s.pt(120)
        return CoreferenceOverlayPlanner.plan(
            pronounRect: pronounRect,
            targetFirstLineRect: targetGeom.firstLineRect,
            targetBoundingRect: targetGeom.boundingRect,
            isSingleLineTarget: targetGeom.isSingleLine,
            sameUnit: false,
            stageHeight: effectiveStageHeight,
            leftGutterX: leftGutterX,
            pronounWord: OnboardingPhase43Fixtures.coreferenceSpec.pronoun,
            targetText: OnboardingPhase43Fixtures.coreferenceSpec.targetDisplayText
        )
    }
}

// MARK: - Bottom-Right Unconnected AI Lightweight Connect Button

public struct OnboardingUnconnectedAIReminderButton: View {
    @Environment(\.interfaceScale) private var uiScale

    public let palette: ThemePalette
    public let onConnectAI: () -> Void

    @State private var isHovered: Bool = false

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    public init(palette: ThemePalette, onConnectAI: @escaping () -> Void) {
        self.palette = palette
        self.onConnectAI = onConnectAI
    }

    public var body: some View {
        Button(action: onConnectAI) {
            HStack(spacing: s.pt(8)) {
                Image(systemName: "sparkles")
                    .font(s.icon(11.5, weight: .semibold))
                    .foregroundStyle(palette.accent)

                Text(OnboardingPhase43Fixtures.unconnectedAIReminderText)
                    .font(s.font(12.5, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(width: 1, height: s.pt(13))

                HStack(spacing: s.pt(3)) {
                    Text(OnboardingPhase43Fixtures.unconnectedAIConnectActionLabel)
                        .font(s.font(12.5, weight: .semibold))
                    Image(systemName: "chevron.right")
                        .font(s.icon(10, weight: .semibold))
                }
                .foregroundStyle(palette.accent)
            }
            .padding(.horizontal, s.pt(13))
            .padding(.vertical, s.pt(8.5))
            .background(
                isHovered ? palette.bgSurface : palette.bgSurface.opacity(0.95),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(isHovered ? palette.accent.opacity(0.55) : palette.borderStrong, lineWidth: 1)
            )
            .shadow(
                color: palette.cardShadow.opacity(isHovered ? 2.0 : 1.4),
                radius: s.pt(isHovered ? 14 : 10),
                x: 0,
                y: s.pt(4)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.16)) {
                isHovered = hovering
            }
        }
        .help("暫停導覽並開啟 AI 模型接入設定")
    }
}
