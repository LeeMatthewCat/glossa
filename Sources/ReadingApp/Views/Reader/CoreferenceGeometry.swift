import CoreGraphics
import Foundation
import SwiftUI

// MARK: - Phase 3-2 Pure Visual Connector & Far-Coreference State Machine (#67, #68, #70)

public enum DiscontinuousPhraseConnectorKind: Equatable, Sendable {
    case sameLineUnderBracket
    case wrappedInterLineGap
}

public struct DiscontinuousPhraseConnectorPlan: Equatable, Sendable {
    public let kind: DiscontinuousPhraseConnectorKind
    public let points: [CGPoint]
    public let cornerRadius: CGFloat

    public init(kind: DiscontinuousPhraseConnectorKind, points: [CGPoint], cornerRadius: CGFloat) {
        self.kind = kind
        self.points = points
        self.cornerRadius = cornerRadius
    }
}

public enum DiscontinuousPhraseConnectorPlanner {
    /// Computes the amber no-arrow connector between two phrase segments (faithful to prototype.js):
    /// - Same line (`|lyBottom - ryBottom| < 14`): rounded bottom U-bracket (`└─────┘`)
    /// - Wrapped lines: bottom of left segment -> inter-line gap -> top of right segment
    public static func plan(leftRect: CGRect, rightRect: CGRect) -> DiscontinuousPhraseConnectorPlan {
        let lx = leftRect.midX
        let lyBottom = leftRect.maxY
        let rx = rightRect.midX
        let ryTop = rightRect.minY
        let ryBottom = rightRect.maxY

        if abs(lyBottom - ryBottom) < 14 {
            let underY = max(lyBottom, ryBottom) + 6
            return DiscontinuousPhraseConnectorPlan(
                kind: .sameLineUnderBracket,
                points: [
                    CGPoint(x: lx, y: lyBottom + 1),
                    CGPoint(x: lx, y: underY),
                    CGPoint(x: rx, y: underY),
                    CGPoint(x: rx, y: ryBottom + 1)
                ],
                cornerRadius: 5
            )
        } else {
            let midGapY = (lyBottom + ryTop) / 2
            return DiscontinuousPhraseConnectorPlan(
                kind: .wrappedInterLineGap,
                points: [
                    CGPoint(x: lx, y: lyBottom + 1),
                    CGPoint(x: lx, y: midGapY),
                    CGPoint(x: rx, y: midGapY),
                    CGPoint(x: rx, y: ryTop - 1)
                ],
                cornerRadius: 6
            )
        }
    }
}

// MARK: - Coreference Overlay Visibility State Machine & Orthogonal Connectors

public enum CoreferenceVisibilityState: Equatable, Sendable {
    case bothVisible
    case pronounOnlyVisible
    case targetOnlyVisible
    case bothOffscreen
}

public enum CoreferenceConnectorStyle: Equatable, Sendable {
    case sameLineTopBracket
    case adjacentLineGap
    case crossSentenceLeftGutter
    case fadingDashedToEdge
    case dashedRail
    case none
}

public enum CoreferenceEdgeButtonPosition: Equatable, Sendable {
    case top
    case bottom
}

public enum CoreferenceEdgeActionKind: Equatable, Sendable {
    case target
    case origin
}

public struct CoreferenceEdgeButtonModel: Equatable, Sendable {
    public let position: CoreferenceEdgeButtonPosition
    public let kind: CoreferenceEdgeActionKind
    public let wordText: String
    public let accessibilityLabel: String
    public let centerX: CGFloat
    /// Maximum width for the left-side word label pill, or `nil` when left gutter is too narrow (`< 52pt`).
    public let maxLabelWidth: CGFloat?

    public init(
        position: CoreferenceEdgeButtonPosition,
        kind: CoreferenceEdgeActionKind,
        wordText: String,
        accessibilityLabel: String,
        centerX: CGFloat,
        maxLabelWidth: CGFloat?
    ) {
        self.position = position
        self.kind = kind
        self.wordText = wordText
        self.accessibilityLabel = accessibilityLabel
        self.centerX = centerX
        self.maxLabelWidth = maxLabelWidth
    }
}

public struct CoreferenceOverlayPlan: Equatable, Sendable {
    public let visibility: CoreferenceVisibilityState
    public let connectorStyle: CoreferenceConnectorStyle
    public let points: [CGPoint]
    public let cornerRadius: CGFloat
    public let isDashed: Bool
    public let showsArrowhead: Bool
    public let fadeStartY: CGFloat?
    public let fadeEndY: CGFloat?
    public let topEdgeButton: CoreferenceEdgeButtonModel?
    public let bottomEdgeButton: CoreferenceEdgeButtonModel?

    public init(
        visibility: CoreferenceVisibilityState,
        connectorStyle: CoreferenceConnectorStyle,
        points: [CGPoint],
        cornerRadius: CGFloat,
        isDashed: Bool,
        showsArrowhead: Bool,
        fadeStartY: CGFloat? = nil,
        fadeEndY: CGFloat? = nil,
        topEdgeButton: CoreferenceEdgeButtonModel? = nil,
        bottomEdgeButton: CoreferenceEdgeButtonModel? = nil
    ) {
        self.visibility = visibility
        self.connectorStyle = connectorStyle
        self.points = points
        self.cornerRadius = cornerRadius
        self.isDashed = isDashed
        self.showsArrowhead = showsArrowhead
        self.fadeStartY = fadeStartY
        self.fadeEndY = fadeEndY
        self.topEdgeButton = topEdgeButton
        self.bottomEdgeButton = bottomEdgeButton
    }
}

public enum CoreferenceOverlayPlanner {
    public static let adjacentArrowMinGap: CGFloat = 16
    public static let visibilityEdgePadding: CGFloat = 10
    public static let topEdgeY: CGFloat = 38
    public static let bottomEdgeInset: CGFloat = 40
    public static let minLabelAvailableWidth: CGFloat = 52
    public static let maxLabelWidthCap: CGFloat = 220

    public static func computeLabelMaxWidth(leftGutterX: CGFloat, wordText: String) -> CGFloat? {
        guard !wordText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let availW = leftGutterX - 34
        guard availW >= minLabelAvailableWidth else { return nil }
        return min(maxLabelWidthCap, floor(availW))
    }

    /// Evaluates the 4-state coreference visibility machine & zero-overlap orthogonal routing (ADR-0008 / #68 / #70).
    public static func plan(
        pronounRect: CGRect,
        targetFirstLineRect: CGRect,
        targetBoundingRect: CGRect,
        isSingleLineTarget: Bool,
        sameUnit: Bool,
        stageHeight: CGFloat,
        leftGutterX: CGFloat,
        pronounWord: String,
        targetText: String
    ) -> CoreferenceOverlayPlan {
        let px = pronounRect.midX
        let pyTop = pronounRect.minY
        let pyBottom = pronounRect.maxY

        let firstLineLeft = targetFirstLineRect.minX
        let firstLineRight = targetFirstLineRect.maxX
        let tx = isSingleLineTarget
            ? targetBoundingRect.midX
            : (firstLineLeft + min(firstLineRight, firstLineLeft + 120)) / 2
        let tyTop = targetFirstLineRect.minY
        let tyBottom = targetFirstLineRect.maxY

        let pad = visibilityEdgePadding
        let pronAbove = pyBottom < pad
        let pronBelow = pyTop > stageHeight - pad
        let pronVisible = !pronAbove && !pronBelow

        let targetAbove = tyBottom < pad
        let targetBelow = tyTop > stageHeight - pad
        let targetVisible = !targetAbove && !targetBelow

        let bottomEdgeY = max(topEdgeY + 20, stageHeight - bottomEdgeInset)

        func makeButton(position: CoreferenceEdgeButtonPosition, kind: CoreferenceEdgeActionKind) -> CoreferenceEdgeButtonModel {
            let word = (kind == .target) ? targetText : pronounWord
            let label = (kind == .target) ? "跳至指代對象：「\(targetText)」" : "返回原句（\(pronounWord)）"
            return CoreferenceEdgeButtonModel(
                position: position,
                kind: kind,
                wordText: word,
                accessibilityLabel: label,
                centerX: leftGutterX,
                maxLabelWidth: computeLabelMaxWidth(leftGutterX: leftGutterX, wordText: word)
            )
        }

        // State 1: Both visible -> solid rounded orthogonal connector, no edge buttons
        if pronVisible && targetVisible {
            let isSameLine = sameUnit && abs(pyTop - tyTop) < 14
            let gapAbove = pyTop - tyBottom
            let gapBelow = tyTop - pyBottom
            let isAdjacentAbove = sameUnit && gapAbove >= 0 && gapAbove < 28
            let isAdjacentBelow = sameUnit && gapBelow >= 0 && gapBelow < 28

            if isSameLine {
                let topY = min(pyTop, tyTop) - 10
                return CoreferenceOverlayPlan(
                    visibility: .bothVisible,
                    connectorStyle: .sameLineTopBracket,
                    points: [
                        CGPoint(x: px, y: pyTop - 1),
                        CGPoint(x: px, y: topY),
                        CGPoint(x: tx, y: topY),
                        CGPoint(x: tx, y: tyTop - 3)
                    ],
                    cornerRadius: 6,
                    isDashed: false,
                    showsArrowhead: true
                )
            } else if isAdjacentAbove {
                return Self.buildAdjacentLinePlan(
                    px: px,
                    startY: pyTop - 0.5,
                    targetEdgeY: tyBottom,
                    gap: gapAbove,
                    pointingUp: true,
                    firstLineLeft: firstLineLeft,
                    firstLineRight: firstLineRight
                )
            } else if isAdjacentBelow {
                return Self.buildAdjacentLinePlan(
                    px: px,
                    startY: pyBottom + 0.5,
                    targetEdgeY: tyTop,
                    gap: gapBelow,
                    pointingUp: false,
                    firstLineLeft: firstLineLeft,
                    firstLineRight: firstLineRight
                )
            } else {
                let pGapY = pyTop - 9
                let tGapY = tyTop - 9
                return CoreferenceOverlayPlan(
                    visibility: .bothVisible,
                    connectorStyle: .crossSentenceLeftGutter,
                    points: [
                        CGPoint(x: px, y: pyTop - 1),
                        CGPoint(x: px, y: pGapY),
                        CGPoint(x: leftGutterX, y: pGapY),
                        CGPoint(x: leftGutterX, y: tGapY),
                        CGPoint(x: tx, y: tGapY),
                        CGPoint(x: tx, y: tyTop - 3)
                    ],
                    cornerRadius: 8,
                    isDashed: false,
                    showsArrowhead: true
                )
            }
        }

        // State 2: Pronoun visible, target off-screen -> fading dashed line to target edge + target arrow button
        if pronVisible && !targetVisible {
            let pGapY = pyTop - 9
            let goUp = targetAbove
            let endY = goUp ? topEdgeY : bottomEdgeY
            let btn = makeButton(position: goUp ? .top : .bottom, kind: .target)
            return CoreferenceOverlayPlan(
                visibility: .pronounOnlyVisible,
                connectorStyle: .fadingDashedToEdge,
                points: [
                    CGPoint(x: px, y: pyTop - 1),
                    CGPoint(x: px, y: pGapY),
                    CGPoint(x: leftGutterX, y: pGapY),
                    CGPoint(x: leftGutterX, y: endY)
                ],
                cornerRadius: 8,
                isDashed: true,
                showsArrowhead: false,
                fadeStartY: pGapY,
                fadeEndY: endY,
                topEdgeButton: goUp ? btn : nil,
                bottomEdgeButton: goUp ? nil : btn
            )
        }

        // State 3: Target visible, pronoun off-screen -> fading dashed line to origin edge + return arrow button
        if !pronVisible && targetVisible {
            let tGapY = tyTop - 9
            let returnUp = pronAbove
            let endY = returnUp ? topEdgeY : bottomEdgeY
            let btn = makeButton(position: returnUp ? .top : .bottom, kind: .origin)
            return CoreferenceOverlayPlan(
                visibility: .targetOnlyVisible,
                connectorStyle: .fadingDashedToEdge,
                points: [
                    CGPoint(x: tx, y: tyTop - 1),
                    CGPoint(x: tx, y: tGapY),
                    CGPoint(x: leftGutterX, y: tGapY),
                    CGPoint(x: leftGutterX, y: endY)
                ],
                cornerRadius: 8,
                isDashed: true,
                showsArrowhead: false,
                fadeStartY: tGapY,
                fadeEndY: endY,
                topEdgeButton: returnUp ? btn : nil,
                bottomEdgeButton: returnUp ? nil : btn
            )
        }

        // State 4: Both off-screen -> continuous dashed rail + dual edge buttons when straddling viewport
        if targetAbove && pronBelow {
            return CoreferenceOverlayPlan(
                visibility: .bothOffscreen,
                connectorStyle: .dashedRail,
                points: [CGPoint(x: leftGutterX, y: topEdgeY), CGPoint(x: leftGutterX, y: bottomEdgeY)],
                cornerRadius: 0,
                isDashed: true,
                showsArrowhead: false,
                topEdgeButton: makeButton(position: .top, kind: .target),
                bottomEdgeButton: makeButton(position: .bottom, kind: .origin)
            )
        } else if pronAbove && targetBelow {
            return CoreferenceOverlayPlan(
                visibility: .bothOffscreen,
                connectorStyle: .dashedRail,
                points: [CGPoint(x: leftGutterX, y: topEdgeY), CGPoint(x: leftGutterX, y: bottomEdgeY)],
                cornerRadius: 0,
                isDashed: true,
                showsArrowhead: false,
                topEdgeButton: makeButton(position: .top, kind: .origin),
                bottomEdgeButton: makeButton(position: .bottom, kind: .target)
            )
        } else if targetAbove && pronAbove {
            return CoreferenceOverlayPlan(
                visibility: .bothOffscreen,
                connectorStyle: .none,
                points: [],
                cornerRadius: 0,
                isDashed: false,
                showsArrowhead: false,
                topEdgeButton: makeButton(position: .top, kind: .origin),
                bottomEdgeButton: nil
            )
        } else {
            return CoreferenceOverlayPlan(
                visibility: .bothOffscreen,
                connectorStyle: .none,
                points: [],
                cornerRadius: 0,
                isDashed: false,
                showsArrowhead: false,
                topEdgeButton: nil,
                bottomEdgeButton: makeButton(position: .bottom, kind: .origin)
            )
        }
    }

    private static func buildAdjacentLinePlan(
        px: CGFloat,
        startY: CGFloat,
        targetEdgeY: CGFloat,
        gap: CGFloat,
        pointingUp: Bool,
        firstLineLeft: CGFloat,
        firstLineRight: CGFloat
    ) -> CoreferenceOverlayPlan {
        let midGapY = (startY + targetEdgeY) / 2
        let inset = min(18, max(6, (firstLineRight - firstLineLeft) / 4))
        let nearTx = min(max(px, firstLineLeft + inset), firstLineRight - inset)
        let showArrow = gap >= adjacentArrowMinGap
        let delta: CGFloat = showArrow ? 3 : 0.5
        let endY = pointingUp ? (targetEdgeY + delta) : (targetEdgeY - delta)
        let pts: [CGPoint] = abs(px - nearTx) < 4
            ? [CGPoint(x: px, y: startY), CGPoint(x: px, y: endY)]
            : [
                CGPoint(x: px, y: startY),
                CGPoint(x: px, y: midGapY),
                CGPoint(x: nearTx, y: midGapY),
                CGPoint(x: nearTx, y: endY)
            ]
        return CoreferenceOverlayPlan(
            visibility: .bothVisible,
            connectorStyle: .adjacentLineGap,
            points: pts,
            cornerRadius: 4.5,
            isDashed: false,
            showsArrowhead: showArrow
        )
    }
}

// MARK: - Cross-Sentence Co-Framing Auto-Center Helper (#68)

public enum CoreferenceScrollDecision: Equatable, Sendable {
    case alreadyInView
    case coFrameCenter(focusAnchorY: CGFloat)
    case tooFarToCoFrame
}

public enum CoreferenceScrollPlanner {
    /// Checks whether the combined block from antecedent sentence top to focused unit + lookup tray bottom
    /// fits within the viewport height (minus margins), and returns the exact `UnitPoint.y` anchor for `focusIndex`
    /// that vertically centers the entire combined visual block inside the viewport.
    public static func evaluate(
        focusCardRect: CGRect,
        targetCardRect: CGRect,
        stageHeight: CGFloat,
        margin: CGFloat = 28
    ) -> CoreferenceScrollDecision {
        let blockTop = min(focusCardRect.minY, targetCardRect.minY)
        let blockBottom = max(focusCardRect.maxY, targetCardRect.maxY)
        let totalHeight = blockBottom - blockTop

        if blockTop >= margin && blockBottom <= stageHeight - margin {
            return .alreadyInView
        }
        guard totalHeight <= stageHeight - margin * 2 else {
            return .tooFarToCoFrame
        }

        let desiredBlockTop = (stageHeight - totalHeight) / 2
        let focusOffsetFromBlockTop = focusCardRect.minY - blockTop
        let desiredFocusTop = desiredBlockTop + focusOffsetFromBlockTop
        let denominator = max(1, stageHeight - focusCardRect.height)
        let anchorY = min(0.95, max(0.05, desiredFocusTop / denominator))
        return .coFrameCenter(focusAnchorY: anchorY)
    }
}

// MARK: - Rounded Polyline & Arrowhead SwiftUI Path Builders

public enum RoundedPolylinePathBuilder {
    public static func polylinePath(points: [CGPoint], radius: CGFloat) -> Path {
        var path = Path()
        guard points.count >= 2 else { return path }
        path.move(to: points[0])

        for i in 1..<(points.count - 1) {
            let p0 = points[i - 1]
            let p1 = points[i]
            let p2 = points[i + 1]
            let dx1 = p1.x - p0.x, dy1 = p1.y - p0.y
            let dx2 = p2.x - p1.x, dy2 = p2.y - p1.y
            let len1 = hypot(dx1, dy1), len2 = hypot(dx2, dy2)
            guard len1 >= 0.5, len2 >= 0.5 else { continue }
            let r = min(radius, len1 / 2, len2 / 2)
            let before = CGPoint(x: p1.x - (dx1 / len1) * r, y: p1.y - (dy1 / len1) * r)
            let after = CGPoint(x: p1.x + (dx2 / len2) * r, y: p1.y + (dy2 / len2) * r)
            path.addLine(to: before)
            path.addQuadCurve(to: after, control: p1)
        }

        path.addLine(to: points[points.count - 1])
        return path
    }

    public static func arrowheadPath(from prev: CGPoint, to tip: CGPoint, length: CGFloat = 7, width: CGFloat = 6) -> Path {
        let dx = tip.x - prev.x
        let dy = tip.y - prev.y
        let dist = hypot(dx, dy)
        guard dist >= 0.5 else { return Path() }
        let ux = dx / dist
        let uy = dy / dist
        let px = -uy
        let py = ux

        let base = CGPoint(x: tip.x - ux * length, y: tip.y - uy * length)
        let left = CGPoint(x: base.x + px * (width / 2), y: base.y + py * (width / 2))
        let right = CGPoint(x: base.x - px * (width / 2), y: base.y - py * (width / 2))

        var path = Path()
        path.move(to: tip)
        path.addLine(to: left)
        path.addLine(to: right)
        path.closeSubpath()
        return path
    }
}
