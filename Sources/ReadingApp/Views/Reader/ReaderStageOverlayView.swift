import SwiftUI
import ReadingCore

// MARK: - Phase 3-2 Reader Stage Geometry Anchors & Merged Highlight Specs (#66 ~ #70)

enum ReaderGeomAnchor: Hashable, Sendable {
    case columnFrame
    case unitCard(Int)
    case phraseSegmentToken(segmentIndex: Int, tokenId: Int)
    case corefPronoun
    case corefTargetToken(Int)
}

struct ReaderGeometryPreferenceKey: PreferenceKey {
    static var defaultValue: [ReaderGeomAnchor: CGRect] { [:] }

    static func reduce(value: inout [ReaderGeomAnchor: CGRect], nextValue: () -> [ReaderGeomAnchor: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct LocalTokenRectsPreferenceKey: PreferenceKey {
    static var defaultValue: [Int: CGRect] { [:] }

    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Visual highlight overlay specification for a single focus unit sentence.
struct SentenceSpanHighlightSpec: Equatable, Sendable {
    let phraseSegmentGroups: [[Int]]
    let bridgeTokenIds: Set<Int>
    let manualSpanTokenIds: Set<Int>
    let properSelectedTokenIds: Set<Int>
    let corefPronounTokenId: Int?
    let corefAntecedentTokenIds: Set<Int>
    let isCorefClause: Bool
    let isCorefFlashing: Bool

    static let empty = SentenceSpanHighlightSpec(
        phraseSegmentGroups: [],
        bridgeTokenIds: [],
        manualSpanTokenIds: [],
        properSelectedTokenIds: [],
        corefPronounTokenId: nil,
        corefAntecedentTokenIds: [],
        isCorefClause: false,
        isCorefFlashing: false
    )

    var hasAnyMergedSpan: Bool {
        !phraseSegmentGroups.isEmpty
            || !manualSpanTokenIds.isEmpty
            || !properSelectedTokenIds.isEmpty
            || corefPronounTokenId != nil
            || !corefAntecedentTokenIds.isEmpty
    }

    var allMergedTokenIds: Set<Int> {
        var set = manualSpanTokenIds
            .union(properSelectedTokenIds)
            .union(corefAntecedentTokenIds)
        for seg in phraseSegmentGroups {
            set.formUnion(seg)
        }
        if let p = corefPronounTokenId {
            set.insert(p)
        }
        return set
    }

    func phraseSegmentIndex(for tokenId: Int) -> Int? {
        for (idx, seg) in phraseSegmentGroups.enumerated() where seg.contains(tokenId) {
            return idx
        }
        return nil
    }
}

// MARK: - Line-Merged Continuous Highlight Pills Background

struct MergedSpanPillsBackground: View {
    let tokenRects: [Int: CGRect]
    let spec: SentenceSpanHighlightSpec
    let palette: ThemePalette

    var body: some View {
        Canvas { context, _ in
            // 1. Coreference Antecedent (merged single cyan pill or softer clause wrap)
            if !spec.corefAntecedentTokenIds.isEmpty {
                let fill = spec.isCorefClause ? palette.corefClauseBg : palette.corefBg
                let stroke = palette.corefBorder
                drawMergedLines(
                    tokenIds: spec.corefAntecedentTokenIds,
                    fill: fill,
                    stroke: stroke,
                    strokeWidth: spec.isCorefFlashing ? 2.6 : 1.1,
                    glowFill: spec.isCorefFlashing ? palette.corefBg : nil,
                    in: &context
                )
            }

            // 2. Active Phrase Segments (each contiguous segment merged into one amber pill)
            for seg in spec.phraseSegmentGroups where !seg.isEmpty {
                drawMergedLines(
                    tokenIds: Set(seg),
                    fill: palette.phraseBg,
                    stroke: palette.phraseBorder.opacity(0.75),
                    strokeWidth: 1.0,
                    glowFill: nil,
                    in: &context
                )
            }

            // 3. Manual Multi-Word Selection Span (merged accentSoft pill)
            if spec.manualSpanTokenIds.count > 1 {
                drawMergedLines(
                    tokenIds: spec.manualSpanTokenIds,
                    fill: palette.accentSoft,
                    stroke: palette.wordSelectedRing,
                    strokeWidth: 1.3,
                    glowFill: nil,
                    in: &context
                )
            }

            // 4. Proper Noun Selected Span (merged blue pill)
            if !spec.properSelectedTokenIds.isEmpty {
                drawMergedLines(
                    tokenIds: spec.properSelectedTokenIds,
                    fill: palette.hlProperSurface,
                    stroke: palette.hlProperBorder,
                    strokeWidth: 1.4,
                    glowFill: nil,
                    in: &context
                )
            }

            // 5. Coreference Pronoun Pill
            if let pronId = spec.corefPronounTokenId {
                drawMergedLines(
                    tokenIds: [pronId],
                    fill: palette.corefBg,
                    stroke: palette.corefBorder,
                    strokeWidth: 1.5,
                    glowFill: nil,
                    in: &context
                )
            }
        }
        .allowsHitTesting(false)
    }

    private func drawMergedLines(
        tokenIds: Set<Int>,
        fill: Color,
        stroke: Color,
        strokeWidth: CGFloat,
        glowFill: Color?,
        in context: inout GraphicsContext
    ) {
        let rects = tokenIds.compactMap { tokenRects[$0] }
            .filter { $0.width > 0.5 && $0.height > 0.5 }
            .sorted { lhs, rhs in
                if abs(lhs.midY - rhs.midY) > 12 { return lhs.midY < rhs.midY }
                return lhs.minX < rhs.minX
            }
        guard !rects.isEmpty else { return }

        var lineGroups: [[CGRect]] = []
        for rect in rects {
            if let lastGroup = lineGroups.last, let ref = lastGroup.first, abs(rect.midY - ref.midY) <= 12 {
                lineGroups[lineGroups.count - 1].append(rect)
            } else {
                lineGroups.append([rect])
            }
        }

        for group in lineGroups {
            guard var union = group.first else { continue }
            for r in group.dropFirst() {
                union = union.union(r)
            }
            let padded = union.insetBy(dx: -3, dy: -1)
            let pillPath = RoundedRectangle(cornerRadius: 6, style: .continuous).path(in: padded)
            if let glowFill {
                let outerPath = RoundedRectangle(cornerRadius: 8, style: .continuous).path(in: padded.insetBy(dx: -3, dy: -3))
                context.fill(outerPath, with: .color(glowFill))
            }
            context.fill(pillPath, with: .color(fill))
            context.stroke(pillPath, with: .color(stroke), lineWidth: strokeWidth)
        }
    }
}

// MARK: - Stage Connector Canvas Overlay (Amber Discontinuous Phrase + Cyan Coreference)

struct ReaderConnectorOverlayCanvas: View {
    let phrasePlan: DiscontinuousPhraseConnectorPlan?
    let corefPlan: CoreferenceOverlayPlan?
    let palette: ThemePalette

    var body: some View {
        Canvas { context, _ in
            // 1. Discontinuous Phrase Amber Connector (NO arrowhead)
            if let phrasePlan, phrasePlan.points.count >= 2 {
                let path = RoundedPolylinePathBuilder.polylinePath(
                    points: phrasePlan.points,
                    radius: phrasePlan.cornerRadius
                )
                context.stroke(
                    path,
                    with: .color(palette.phraseLine),
                    style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round)
                )
            }

            // 2. Coreference Cyan Connector (solid orthogonal / fading dashed / dashed rail)
            if let corefPlan, corefPlan.points.count >= 2 {
                let path = RoundedPolylinePathBuilder.polylinePath(
                    points: corefPlan.points,
                    radius: corefPlan.cornerRadius
                )
                let strokeStyle = StrokeStyle(
                    lineWidth: corefPlan.connectorStyle == .dashedRail ? 1.6 : 1.75,
                    lineCap: .round,
                    lineJoin: .round,
                    dash: corefPlan.isDashed ? [5, 4] : []
                )

                if corefPlan.isDashed, let y1 = corefPlan.fadeStartY, let y2 = corefPlan.fadeEndY {
                    let grad = Gradient(stops: [
                        .init(color: palette.corefLine.opacity(0.92), location: 0.0),
                        .init(color: palette.corefLine.opacity(0.72), location: 0.72),
                        .init(color: palette.corefLine.opacity(0.22), location: 1.0)
                    ])
                    context.stroke(
                        path,
                        with: .linearGradient(grad, startPoint: CGPoint(x: 0, y: y1), endPoint: CGPoint(x: 0, y: y2)),
                        style: strokeStyle
                    )
                } else {
                    context.stroke(path, with: .color(palette.corefLine), style: strokeStyle)
                }

                if corefPlan.showsArrowhead, corefPlan.points.count >= 2 {
                    let prev = corefPlan.points[corefPlan.points.count - 2]
                    let tip = corefPlan.points[corefPlan.points.count - 1]
                    let arrowPath = RoundedPolylinePathBuilder.arrowheadPath(from: prev, to: tip)
                    context.fill(arrowPath, with: .color(palette.corefLine))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Far Coreference Edge Circular Arrow Button + Left-Gutter Word Label (#70)

struct ReaderCorefEdgeArrowButton: View {
    let model: CoreferenceEdgeButtonModel
    let palette: ThemePalette
    let onTap: () -> Void

    @State private var isHovered: Bool = false

    private let circleSize: CGFloat = 28
    private let labelSpacing: CGFloat = 7

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: labelSpacing) {
                if let maxLabelW = model.maxLabelWidth {
                    Text(model.wordText)
                        .font(.system(size: 12.5, weight: .medium, design: .serif))
                        .foregroundStyle(palette.corefInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: max(20, maxLabelW - 18), alignment: .trailing)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .frame(maxWidth: maxLabelW, alignment: .trailing)
                        .background(
                            Capsule()
                                .fill(isHovered ? palette.corefBg.opacity(0.85) : palette.bgSurface)
                        )
                        .overlay(
                            Capsule()
                                .stroke(isHovered ? palette.corefLine : palette.corefBorder.opacity(0.75), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.08), radius: 5, x: 0, y: 2)
                }

                ZStack {
                    Circle()
                        .fill(isHovered ? palette.corefBg : palette.bgSurface)
                        .overlay(
                            Circle()
                                .stroke(isHovered ? palette.corefLine : palette.corefBorder, lineWidth: 1.5)
                        )
                        .shadow(color: Color.black.opacity(0.12), radius: 6, x: 0, y: 2)

                    Image(systemName: model.position == .top ? "arrow.up" : "arrow.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(palette.corefInk)
                }
                .frame(width: circleSize, height: circleSize)
                .scaleEffect(isHovered ? 1.08 : 1.0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(model.accessibilityLabel)
        .accessibilityLabel(model.accessibilityLabel)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
        .frame(width: max(circleSize, model.centerX + circleSize / 2), alignment: .trailing)
    }
}
