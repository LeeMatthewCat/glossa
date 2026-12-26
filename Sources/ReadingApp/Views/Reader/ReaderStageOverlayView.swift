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

struct LocalPieceRectsPreferenceKey: PreferenceKey {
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
    @Environment(\.interfaceScale) private var uiScale

    let tokenRects: [Int: CGRect]
    let spec: SentenceSpanHighlightSpec
    let palette: ThemePalette

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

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
                    strokeWidth: spec.isCorefFlashing ? s.pt(2.6) : 1.1,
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
        let lineTolerance = s.pt(12)
        let rects = tokenIds.compactMap { tokenRects[$0] }
            .filter { $0.width > 0.5 && $0.height > 0.5 }
            .sorted { lhs, rhs in
                if abs(lhs.midY - rhs.midY) > lineTolerance { return lhs.midY < rhs.midY }
                return lhs.minX < rhs.minX
            }
        guard !rects.isEmpty else { return }

        var lineGroups: [[CGRect]] = []
        for rect in rects {
            if let lastGroup = lineGroups.last, let ref = lastGroup.first, abs(rect.midY - ref.midY) <= lineTolerance {
                lineGroups[lineGroups.count - 1].append(rect)
            } else {
                lineGroups.append([rect])
            }
        }

        let insetX = -s.pt(3)
        let insetY = -s.pt(1)
        let pillRadius = s.pt(6)
        let glowInset = -s.pt(3)
        let glowRadius = s.pt(8)

        for group in lineGroups {
            guard var union = group.first else { continue }
            for r in group.dropFirst() {
                union = union.union(r)
            }
            let padded = union.insetBy(dx: insetX, dy: insetY)
            let pillPath = RoundedRectangle(cornerRadius: pillRadius, style: .continuous).path(in: padded)
            if let glowFill {
                let outerPath = RoundedRectangle(cornerRadius: glowRadius, style: .continuous).path(in: padded.insetBy(dx: glowInset, dy: glowInset))
                context.fill(outerPath, with: .color(glowFill))
            }
            context.fill(pillPath, with: .color(fill))
            context.stroke(pillPath, with: .color(stroke), lineWidth: strokeWidth)
        }
    }
}

// MARK: - Focused Sentence Continuous Drag-Selection Highlight Background (#183 / Item 12)

// @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item12ReaderDragSelect
struct SelectionRangeHighlightBackground: View {
    @Environment(\.interfaceScale) private var uiScale

    let pieceRects: [Int: CGRect]
    let selectionRange: FocusedSentenceSelectionRange?
    let palette: ThemePalette

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        Canvas { context, _ in
            guard let range = selectionRange else { return }
            let lineTolerance = s.pt(12)
            let rects = (range.lowerBound...range.upperBound)
                .compactMap { pieceRects[$0] }
                .filter { $0.width > 0.5 && $0.height > 0.5 }
                .sorted { lhs, rhs in
                    if abs(lhs.midY - rhs.midY) > lineTolerance { return lhs.midY < rhs.midY }
                    return lhs.minX < rhs.minX
                }
            guard !rects.isEmpty else { return }

            var lineGroups: [[CGRect]] = []
            for rect in rects {
                if let lastGroup = lineGroups.last, let ref = lastGroup.first, abs(rect.midY - ref.midY) <= lineTolerance {
                    lineGroups[lineGroups.count - 1].append(rect)
                } else {
                    lineGroups.append([rect])
                }
            }

            let insetX = -s.pt(2.5)
            let insetY = -s.pt(1)
            let cornerRadius = s.pt(4)

            for group in lineGroups {
                guard var union = group.first else { continue }
                for r in group.dropFirst() {
                    union = union.union(r)
                }
                let padded = union.insetBy(dx: insetX, dy: insetY)
                let path = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: padded)
                context.fill(path, with: .color(palette.selectionBackground))
                context.stroke(path, with: .color(palette.selectionBorder), lineWidth: 1.0)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Stage Connector Canvas Overlay (Amber Discontinuous Phrase + Cyan Coreference)

struct ReaderConnectorOverlayCanvas: View {
    @Environment(\.interfaceScale) private var uiScale

    let phrasePlan: DiscontinuousPhraseConnectorPlan?
    let corefPlan: CoreferenceOverlayPlan?
    let palette: ThemePalette

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        Canvas { context, _ in
            // 1. Discontinuous Phrase Amber Connector (NO arrowhead)
            if let phrasePlan, phrasePlan.points.count >= 2 {
                let path = RoundedPolylinePathBuilder.polylinePath(
                    points: phrasePlan.points,
                    radius: s.pt(phrasePlan.cornerRadius)
                )
                context.stroke(
                    path,
                    with: .color(palette.phraseLine),
                    style: StrokeStyle(lineWidth: max(1.2, s.pt(1.7)), lineCap: .round, lineJoin: .round)
                )
            }

            // 2. Coreference Cyan Connector (solid orthogonal / fading dashed / dashed rail)
            if let corefPlan, corefPlan.points.count >= 2 {
                let path = RoundedPolylinePathBuilder.polylinePath(
                    points: corefPlan.points,
                    radius: s.pt(corefPlan.cornerRadius)
                )
                let strokeStyle = StrokeStyle(
                    lineWidth: max(1.2, s.pt(corefPlan.connectorStyle == .dashedRail ? 1.6 : 1.75)),
                    lineCap: .round,
                    lineJoin: .round,
                    dash: corefPlan.isDashed ? [s.pt(5), s.pt(4)] : []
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
                    let arrowPath = RoundedPolylinePathBuilder.arrowheadPath(
                        from: prev,
                        to: tip,
                        length: s.pt(7),
                        width: s.pt(6)
                    )
                    context.fill(arrowPath, with: .color(palette.corefLine))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Far Coreference Edge Circular Arrow Button + Left-Gutter Word Label (#70)

struct ReaderCorefEdgeArrowButton: View {
    @Environment(\.interfaceScale) private var uiScale

    let model: CoreferenceEdgeButtonModel
    let palette: ThemePalette
    let onTap: () -> Void

    @State private var isHovered: Bool = false

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }
    private var circleSize: CGFloat { s.pt(28) }
    private var labelSpacing: CGFloat { s.pt(7) }

    private var effectiveMaxLabelWidth: CGFloat? {
        guard model.maxLabelWidth != nil else { return nil }
        let available = floor(model.centerX - circleSize / 2 - labelSpacing - s.pt(8))
        let capped = min(s.pt(CoreferenceOverlayPlanner.maxLabelWidthCap), available)
        return capped >= s.pt(44) ? capped : nil
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: labelSpacing) {
                if let maxLabelW = effectiveMaxLabelWidth {
                    Text(model.wordText)
                        .font(s.font(12.5, weight: .medium, design: .serif))
                        .foregroundStyle(palette.corefInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: max(s.pt(20), maxLabelW - s.pt(18)), alignment: .trailing)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, s.pt(9))
                        .padding(.vertical, s.pt(3.5))
                        .frame(maxWidth: maxLabelW, alignment: .trailing)
                        .background(
                            Capsule()
                                .fill(isHovered ? palette.corefBg.opacity(0.85) : palette.bgSurface)
                        )
                        .overlay(
                            Capsule()
                                .stroke(isHovered ? palette.corefLine : palette.corefBorder.opacity(0.75), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.08), radius: s.pt(5), x: 0, y: s.pt(2))
                }

                ZStack {
                    Circle()
                        .fill(isHovered ? palette.corefBg : palette.bgSurface)
                        .overlay(
                            Circle()
                                .stroke(isHovered ? palette.corefLine : palette.corefBorder, lineWidth: 1.5)
                        )
                        .shadow(color: Color.black.opacity(0.12), radius: s.pt(6), x: 0, y: s.pt(2))

                    Image(systemName: model.position == .top ? "arrow.up" : "arrow.down")
                        .font(s.icon(12, weight: .bold))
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
