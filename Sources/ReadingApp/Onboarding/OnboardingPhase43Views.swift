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

    public var body: some View {
        let isCompact = style == .sidebarCompact
        VStack(alignment: .leading, spacing: isCompact ? 5 : 7) {
            HStack(spacing: isCompact ? 5 : 8) {
                if isCompact {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.accent)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(palette.accentInk)
                        .frame(width: 20, height: 20)
                        .background(palette.accent, in: Circle())
                }
                Text(title)
                    .font(.system(size: isCompact ? 12.5 : 13.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
                Spacer(minLength: 0)
            }

            Text(detail)
                .font(.system(size: isCompact ? 12 : 13, weight: .regular))
                .foregroundStyle(isCompact ? palette.inkSecondary : palette.inkPrimary.opacity(0.86))
                .lineSpacing(isCompact ? 3 : 3.5)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, isCompact ? 11 : 14)
        .padding(.vertical, isCompact ? 11 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            palette.accentSoft.opacity(isCompact ? 0.75 : 0.68),
            in: RoundedRectangle(cornerRadius: isCompact ? 10 : 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: isCompact ? 10 : 11, style: .continuous)
                .stroke(palette.accent.opacity(0.30), lineWidth: 1)
        )
    }
}

// MARK: - Unit 11 Inline Proper Noun Lookup Tray (Matches LookupTrayView)

public struct OnboardingProperNounLookupTrayView: View, Equatable {
    public let spec: OnboardingProperNounCardSpec
    public let palette: ThemePalette

    public nonisolated static func == (lhs: OnboardingProperNounLookupTrayView, rhs: OnboardingProperNounLookupTrayView) -> Bool {
        lhs.spec == rhs.spec &&
        lhs.palette.windowTitlebarHex == rhs.palette.windowTitlebarHex
    }

    public init(spec: OnboardingProperNounCardSpec, palette: ThemePalette) {
        self.spec = spec
        self.palette = palette
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header row: Headword + IPA + speaker + blue 專有名詞 badge
            HStack(alignment: .center, spacing: 14) {
                HStack(alignment: .center, spacing: 8) {
                    Text(spec.headword)
                        .font(.system(size: 22, weight: .bold, design: .serif))
                        .foregroundStyle(palette.inkPrimary)

                    if !spec.ipa.isEmpty {
                        Text(spec.ipa)
                            .font(.system(size: 13.5, design: .monospaced))
                            .foregroundStyle(palette.inkMuted)
                    }

                    Image(systemName: "speaker.wave.2")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: 28, height: 28)
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                Spacer(minLength: 8)

                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(palette.hlProperDot)
                            .frame(width: 7, height: 7)
                        Text(spec.badgeLabel)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.hlProperDot)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(palette.hlProperSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(palette.hlProperBorder, lineWidth: 1)
                    )

                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: 28, height: 28)
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: 28, height: 28)
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }

            Divider()
                .overlay(palette.borderHairline)
                .padding(.vertical, 14)

            // Domain-specific explanation + counterpart general entry below
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("專有解釋")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.inkSecondary)

                    Text(spec.explanationZh)
                        .font(.system(size: 14.5))
                        .foregroundStyle(palette.inkPrimary)
                        .lineSpacing(3.5)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("查看一般詞條（變壓器）")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)
                        Text("\(spec.counterpartEnglish) · \(spec.counterpartZhBrief)")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.inkMuted)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Text("雙向對照 →")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }
}

// MARK: - Unit 12 Inline Coreference Lookup Tray (Matches LookupTrayView.coreferenceBlock)

public struct OnboardingCoreferenceLookupTrayView: View, Equatable {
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

    private var headerSubtitle: String {
        if let modelId = connectedModelId, !modelId.isEmpty {
            return "指代釐清 · \(modelId)"
        }
        return "指代釐清 · \(spec.defaultModelLabel)"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                HStack(alignment: .center, spacing: 8) {
                    Text(spec.pronoun)
                        .font(.system(size: 22, weight: .bold, design: .serif))
                        .foregroundStyle(palette.inkPrimary)

                    Image(systemName: "speaker.wave.2")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: 28, height: 28)
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                Spacer(minLength: 8)

                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.turn.up.left")
                            .font(.system(size: 11, weight: .semibold))
                        Text("指代釐清")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.corefInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(palette.corefBg, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(palette.corefBorder, lineWidth: 1)
                    )

                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: 28, height: 28)
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }

            Divider()
                .overlay(palette.borderHairline)
                .padding(.vertical, 14)

            VStack(alignment: .leading, spacing: 9) {
                Text(headerSubtitle)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.corefInk)

                Text(spec.summaryZh)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)
                    .lineSpacing(3.5)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 5) {
                    Text("對應原文：「\(spec.targetDisplayText)」")
                        .font(.system(size: 12.5, weight: .medium, design: .serif))
                        .foregroundStyle(palette.corefInk)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(palette.corefBg, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(palette.corefBorder, lineWidth: 1)
                )
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(palette.corefBorder.opacity(0.75), lineWidth: 1)
            )
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }
}

// MARK: - Cross-Sentence Coreference Connector Overlay (Unit 12 "It" -> Unit 11 "Transformer")

enum OnboardingCorefGeomAnchor: Hashable, Sendable {
    case columnFrame
    case antecedentWord
    case pronounWord
}

struct OnboardingCorefGeomPreferenceKey: PreferenceKey {
    static var defaultValue: [OnboardingCorefGeomAnchor: CGRect] { [:] }

    static func reduce(value: inout [OnboardingCorefGeomAnchor: CGRect], nextValue: () -> [OnboardingCorefGeomAnchor: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// 導覽第 6 句專用跨句指代視覺連線覆蓋層：直接呼叫主程式 `CoreferenceOverlayPlanner` 與 `RoundedPolylinePathBuilder`，
/// 沿左側留白畫出零壓字圓角折線與指向第 5 句 `Transformer` 的青藍色箭頭。
struct OnboardingCoreferenceConnectorOverlay: View {
    let anchors: [OnboardingCorefGeomAnchor: CGRect]
    let isVisible: Bool
    let palette: ThemePalette

    @State private var drawProgress: CGFloat = 0

    var body: some View {
        let plan = buildPlan()
        ZStack {
            if isVisible, let plan, plan.points.count >= 2 {
                let polyline = RoundedPolylinePathBuilder.polylinePath(
                    points: plan.points,
                    radius: plan.cornerRadius
                )
                polyline
                    .trim(from: 0, to: drawProgress)
                    .stroke(
                        palette.corefLine,
                        style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
                    )

                if plan.showsArrowhead, drawProgress > 0.85 {
                    let prev = plan.points[plan.points.count - 2]
                    let tip = plan.points[plan.points.count - 1]
                    RoundedPolylinePathBuilder.arrowheadPath(from: prev, to: tip, length: 7.5, width: 6.5)
                        .fill(palette.corefLine)
                        .transition(.opacity)
                }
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

    private func buildPlan() -> CoreferenceOverlayPlan? {
        guard let pronounRect = anchors[.pronounWord],
              let targetRect = anchors[.antecedentWord],
              pronounRect.width > 1, targetRect.width > 1 else {
            return nil
        }
        let columnMinX = anchors[.columnFrame]?.minX ?? min(pronounRect.minX, targetRect.minX)
        let leftGutterX = max(14, columnMinX - 18)
        let stageHeight = max(pronounRect.maxY, targetRect.maxY) + 120
        return CoreferenceOverlayPlanner.plan(
            pronounRect: pronounRect,
            targetFirstLineRect: targetRect,
            targetBoundingRect: targetRect,
            isSingleLineTarget: true,
            sameUnit: false,
            stageHeight: stageHeight,
            leftGutterX: leftGutterX,
            pronounWord: OnboardingPhase43Fixtures.coreferenceSpec.pronoun,
            targetText: OnboardingPhase43Fixtures.coreferenceSpec.targetDisplayText
        )
    }
}

// MARK: - Bottom-Right Unconnected AI Lightweight Connect Button

public struct OnboardingUnconnectedAIReminderButton: View {
    public let palette: ThemePalette
    public let onConnectAI: () -> Void

    @State private var isHovered: Bool = false

    public init(palette: ThemePalette, onConnectAI: @escaping () -> Void) {
        self.palette = palette
        self.onConnectAI = onConnectAI
    }

    public var body: some View {
        Button(action: onConnectAI) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.accent)

                Text(OnboardingPhase43Fixtures.unconnectedAIReminderText)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(width: 1, height: 13)

                HStack(spacing: 3) {
                    Text(OnboardingPhase43Fixtures.unconnectedAIConnectActionLabel)
                        .font(.system(size: 12.5, weight: .semibold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(palette.accent)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 8.5)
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
                radius: isHovered ? 14 : 10,
                x: 0,
                y: 4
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
