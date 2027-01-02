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

/// Pure animation duration & timing curve helper shared by `CollapsibleDrawer` and unit tests.
public enum CollapsibleDrawerAnimationSpec {
    public static let reducedMotionDuration: Double = 0.14

    public static func effectiveDuration(
        isExpanded: Bool,
        openDuration: Double,
        closeDuration: Double,
        reduceMotion: Bool
    ) -> Double {
        if reduceMotion {
            return reducedMotionDuration
        }
        return isExpanded ? openDuration : closeDuration
    }

    public static func animation(
        isExpanded: Bool,
        openDuration: Double,
        closeDuration: Double,
        reduceMotion: Bool
    ) -> Animation {
        let duration = effectiveDuration(
            isExpanded: isExpanded,
            openDuration: openDuration,
            closeDuration: closeDuration,
            reduceMotion: reduceMotion
        )
        if reduceMotion {
            return .easeOut(duration: duration)
        }
        return .timingCurve(0.22, 1, 0.36, 1, duration: duration)
    }
}

/// Generation-gated collapse completion tracker so stale animations or early unmount
/// never double-fire or mis-fire `onCollapseCompleted`.
public struct CollapsibleDrawerCollapseGate: Equatable, Sendable {
    public private(set) var generation: Int = 0
    public private(set) var pendingCollapseToken: Int?

    public init() {}

    public mutating func beginExpand() {
        generation &+= 1
        pendingCollapseToken = nil
    }

    @discardableResult
    public mutating func beginCollapse() -> Int {
        generation &+= 1
        pendingCollapseToken = generation
        return generation
    }

    public mutating func completeCollapse(token: Int) -> Bool {
        guard pendingCollapseToken == token else { return false }
        pendingCollapseToken = nil
        return true
    }

    public mutating func completePendingIfNeeded() -> Bool {
        guard pendingCollapseToken != nil else { return false }
        pendingCollapseToken = nil
        return true
    }
}

struct CollapsibleDrawerLayoutCache: Equatable, Sendable {
    var measuredWidth: CGFloat?
    var measuredNaturalSize: CGSize?

    mutating func invalidate() {
        measuredWidth = nil
        measuredNaturalSize = nil
    }

    func cachedNaturalSize(forWidth width: CGFloat?) -> CGSize? {
        guard let measuredNaturalSize else { return nil }
        switch (measuredWidth, width) {
        case (nil, nil):
            return measuredNaturalSize
        case let (cached?, target?) where cached == target || abs(cached - target) <= 0.001:
            return measuredNaturalSize
        default:
            return nil
        }
    }

    mutating func store(naturalSize: CGSize, forWidth width: CGFloat?) {
        measuredWidth = width
        measuredNaturalSize = naturalSize
    }
}

struct CollapsibleDrawerLayout: Layout {
    let progress: CGFloat
    let driftDistance: CGFloat
    let reduceMotion: Bool
    var maxHeight: CGFloat? = nil

    func makeCache(subviews: Subviews) -> CollapsibleDrawerLayoutCache {
        CollapsibleDrawerLayoutCache()
    }

    func updateCache(_ cache: inout CollapsibleDrawerLayoutCache, subviews: Subviews) {
        cache.invalidate()
    }

    private func resolvedNaturalSize(
        for child: LayoutSubview,
        width: CGFloat?,
        cache: inout CollapsibleDrawerLayoutCache
    ) -> CGSize {
        if let cached = cache.cachedNaturalSize(forWidth: width) {
            return cached
        }
        let measured = child.sizeThatFits(ProposedViewSize(width: width, height: nil))
        cache.store(naturalSize: measured, forWidth: width)
        return measured
    }

    private func resolvedTargetHeight(naturalHeight: CGFloat) -> CGFloat {
        let safeNaturalHeight = max(0, naturalHeight)
        guard let maxHeight else { return safeNaturalHeight }
        return min(safeNaturalHeight, max(0, maxHeight))
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout CollapsibleDrawerLayoutCache
    ) -> CGSize {
        let proposedWidth = proposal.width ?? 0
        guard let child = subviews.first else {
            return CGSize(width: proposedWidth, height: 0)
        }
        let clamped = max(0, min(1, progress))
        guard clamped > 0.001 else {
            return CGSize(width: proposedWidth, height: 0)
        }
        let childSize = resolvedNaturalSize(
            for: child,
            width: proposal.width,
            cache: &cache
        )
        let targetHeight = resolvedTargetHeight(naturalHeight: childSize.height)
        if clamped >= 0.999 {
            return CGSize(
                width: proposal.width ?? childSize.width,
                height: targetHeight
            )
        }
        let metrics = CollapsibleDrawerMetrics.evaluate(
            progress: clamped,
            naturalHeight: targetHeight,
            driftDistance: driftDistance,
            reduceMotion: reduceMotion
        )
        return CGSize(
            width: proposal.width ?? childSize.width,
            height: metrics.containerHeight
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout CollapsibleDrawerLayoutCache
    ) {
        defer { cache.invalidate() }
        guard let child = subviews.first else { return }
        let clamped = max(0, min(1, progress))
        guard clamped > 0.001 else { return }
        let childSize = resolvedNaturalSize(
            for: child,
            width: bounds.width,
            cache: &cache
        )
        let targetHeight = resolvedTargetHeight(naturalHeight: childSize.height)
        if clamped >= 0.999 {
            child.place(
                at: bounds.origin,
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: targetHeight)
            )
            return
        }
        let metrics = CollapsibleDrawerMetrics.evaluate(
            progress: clamped,
            naturalHeight: targetHeight,
            driftDistance: driftDistance,
            reduceMotion: reduceMotion
        )
        child.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + metrics.contentOffsetY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: targetHeight)
        )
    }
}

private struct AnimatedCollapsibleDrawer<Content: View>: View, @preconcurrency Animatable {
    let isExpanded: Bool
    var progress: CGFloat
    let driftDistance: CGFloat
    let reduceMotion: Bool
    var maxHeight: CGFloat? = nil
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
            reduceMotion: reduceMotion,
            maxHeight: maxHeight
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
    var maxHeight: CGFloat? = nil
    var surfaceBackground: Color? = nil
    var topShadowColor: Color? = nil
    var bottomBorderColor: Color? = nil
    var onCollapseCompleted: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    @State private var animatedExpanded: Bool
    @State private var collapseGate = CollapsibleDrawerCollapseGate()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    init(
        isExpanded: Bool,
        openDuration: Double = 0.24,
        closeDuration: Double = 0.20,
        driftDistance: CGFloat = 10,
        animateOnAppear: Bool = false,
        maxHeight: CGFloat? = nil,
        surfaceBackground: Color? = nil,
        topShadowColor: Color? = nil,
        bottomBorderColor: Color? = nil,
        onCollapseCompleted: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.isExpanded = isExpanded
        self.openDuration = openDuration
        self.closeDuration = closeDuration
        self.driftDistance = driftDistance
        self.animateOnAppear = animateOnAppear
        self.maxHeight = maxHeight
        self.surfaceBackground = surfaceBackground
        self.topShadowColor = topShadowColor
        self.bottomBorderColor = bottomBorderColor
        self.onCollapseCompleted = onCollapseCompleted
        self.content = content
        _animatedExpanded = State(initialValue: animateOnAppear ? false : isExpanded)
    }

    private func drawerAnimation(for expanded: Bool) -> Animation {
        CollapsibleDrawerAnimationSpec.animation(
            isExpanded: expanded,
            openDuration: openDuration,
            closeDuration: closeDuration,
            reduceMotion: reduceMotion
        )
    }

    var body: some View {
        AnimatedCollapsibleDrawer(
            isExpanded: animatedExpanded,
            progress: animatedExpanded ? 1 : 0,
            driftDistance: s.pt(driftDistance),
            reduceMotion: reduceMotion,
            maxHeight: maxHeight,
            surfaceBackground: surfaceBackground,
            topShadowColor: topShadowColor,
            bottomBorderColor: bottomBorderColor,
            content: content
        )
        .allowsHitTesting(isExpanded)
        .accessibilityHidden(!isExpanded)
        .onAppear {
            guard animateOnAppear else { return }
            if isExpanded {
                collapseGate.beginExpand()
                withAnimation(drawerAnimation(for: true)) {
                    animatedExpanded = true
                }
            } else {
                _ = collapseGate.completePendingIfNeeded()
                onCollapseCompleted?()
            }
        }
        .onChange(of: isExpanded) { _, newValue in
            if newValue {
                collapseGate.beginExpand()
                withAnimation(drawerAnimation(for: true)) {
                    animatedExpanded = true
                }
            } else {
                let token = collapseGate.beginCollapse()
                withAnimation(
                    drawerAnimation(for: false),
                    completionCriteria: .removed
                ) {
                    animatedExpanded = false
                } completion: {
                    guard !isExpanded, !animatedExpanded, collapseGate.completeCollapse(token: token) else { return }
                    onCollapseCompleted?()
                }
            }
        }
        .onDisappear {
            if !isExpanded, collapseGate.completePendingIfNeeded() {
                onCollapseCompleted?()
            }
        }
    }
}
