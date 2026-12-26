import SwiftUI

// MARK: - Clipped Collapsible Drawer Container (Phase 7-5 shared)

/// Pure layout metrics for frame-by-frame clipped height reveal/collapse.
/// Guarantees top anchor stays stationary while height interpolates smoothly.
public struct CollapsibleDrawerMetrics: Equatable, Sendable {
    public let clampedProgress: CGFloat
    public let containerHeight: CGFloat
    public let contentOffsetY: CGFloat
    public let contentOpacity: Double
    public let chromeOpacity: Double

    public static func evaluate(
        progress: CGFloat,
        naturalHeight: CGFloat,
        driftDistance: CGFloat,
        reduceMotion: Bool
    ) -> CollapsibleDrawerMetrics {
        let clamped = max(0, min(1, progress))
        let safeNaturalHeight = max(0, naturalHeight)
        let height: CGFloat = clamped <= 0.001 ? 0 : safeNaturalHeight * clamped
        let offsetY: CGFloat = reduceMotion ? 0 : -(1 - clamped) * driftDistance
        let contentOpacity: Double = reduceMotion
            ? Double(clamped)
            : min(1.0, Double(clamped) / 0.72)
        let chromeOpacity: Double = clamped <= 0.001 ? 0 : min(1.0, Double(clamped) / 0.25)
        return CollapsibleDrawerMetrics(
            clampedProgress: clamped,
            containerHeight: height,
            contentOffsetY: offsetY,
            contentOpacity: contentOpacity,
            chromeOpacity: chromeOpacity
        )
    }
}

struct CollapsibleDrawerLayout: Layout {
    let progress: CGFloat
    let driftDistance: CGFloat
    let reduceMotion: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let proposedWidth = proposal.width ?? 0
        guard let child = subviews.first else {
            return CGSize(width: proposedWidth, height: 0)
        }
        let clamped = max(0, min(1, progress))
        guard clamped > 0.001 else {
            return CGSize(width: proposedWidth, height: 0)
        }
        let childSize = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        let metrics = CollapsibleDrawerMetrics.evaluate(
            progress: clamped,
            naturalHeight: childSize.height,
            driftDistance: driftDistance,
            reduceMotion: reduceMotion
        )
        return CGSize(
            width: proposal.width ?? childSize.width,
            height: metrics.containerHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        let childSize = child.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        let metrics = CollapsibleDrawerMetrics.evaluate(
            progress: progress,
            naturalHeight: childSize.height,
            driftDistance: driftDistance,
            reduceMotion: reduceMotion
        )
        child.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + metrics.contentOffsetY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: childSize.height)
        )
    }
}

private struct AnimatedCollapsibleDrawer<Content: View>: View, @preconcurrency Animatable {
    let isExpanded: Bool
    var progress: CGFloat
    let driftDistance: CGFloat
    let reduceMotion: Bool
    let surfaceBackground: Color?
    let topShadowColor: Color?
    let bottomBorderColor: Color?
    let content: () -> Content

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let clamped = max(0, min(1, progress))
        let shouldMount = isExpanded || clamped > 0.001
        let metrics = CollapsibleDrawerMetrics.evaluate(
            progress: clamped,
            naturalHeight: 1,
            driftDistance: driftDistance,
            reduceMotion: reduceMotion
        )

        CollapsibleDrawerLayout(
            progress: clamped,
            driftDistance: driftDistance,
            reduceMotion: reduceMotion
        ) {
            if shouldMount {
                content()
                    .opacity(metrics.contentOpacity)
                    .transition(.identity)
            }
        }
        .background {
            if let surfaceBackground, shouldMount {
                surfaceBackground
                    .opacity(metrics.chromeOpacity)
            }
        }
        .overlay(alignment: .top) {
            if let topShadowColor, shouldMount {
                LinearGradient(
                    colors: [topShadowColor.opacity(0.85), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: s.pt(5))
                .opacity(metrics.chromeOpacity)
                .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if let bottomBorderColor, shouldMount {
                Rectangle()
                    .fill(bottomBorderColor)
                    .frame(height: 1)
                    .opacity(metrics.chromeOpacity)
                    .allowsHitTesting(false)
            }
        }
        .clipped()
    }
}

/// Reveals or collapses vertical content cleanly below its top seam without ever overlapping
/// sibling views above it. Height interpolates frame-by-frame so views below stay in 1:1 lockstep.
struct CollapsibleDrawer<Content: View>: View {
    let isExpanded: Bool
    var openDuration: Double = 0.24
    var closeDuration: Double = 0.20
    var driftDistance: CGFloat = 10
    var animateOnAppear: Bool = false
    var surfaceBackground: Color? = nil
    var topShadowColor: Color? = nil
    var bottomBorderColor: Color? = nil
    @ViewBuilder let content: () -> Content

    @State private var hasAppeared: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var drawerAnimation: Animation {
        if reduceMotion {
            return .easeOut(duration: 0.14)
        }
        let duration = isExpanded ? openDuration : closeDuration
        return .timingCurve(0.22, 1, 0.36, 1, duration: duration)
    }

    private var effectiveExpanded: Bool {
        animateOnAppear ? (isExpanded && hasAppeared) : isExpanded
    }

    var body: some View {
        AnimatedCollapsibleDrawer(
            isExpanded: effectiveExpanded,
            progress: effectiveExpanded ? 1 : 0,
            driftDistance: s.pt(driftDistance),
            reduceMotion: reduceMotion,
            surfaceBackground: surfaceBackground,
            topShadowColor: topShadowColor,
            bottomBorderColor: bottomBorderColor,
            content: content
        )
        .animation(drawerAnimation, value: effectiveExpanded)
        .allowsHitTesting(isExpanded)
        .accessibilityHidden(!isExpanded)
        .onAppear {
            if animateOnAppear && !hasAppeared {
                if isExpanded {
                    withAnimation(drawerAnimation) {
                        hasAppeared = true
                    }
                } else {
                    hasAppeared = true
                }
            }
        }
    }
}
