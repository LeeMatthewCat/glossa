import AppKit
import SwiftUI
import XCTest
@testable import ReadingApp

@MainActor
final class Phase75CollapsibleDrawerTests: XCTestCase {

    // MARK: - Task 1: Animation Spec & Collapse Gate

    func testEffectiveDurationRespectsCustomDurationsAndReduceMotion() {
        XCTAssertEqual(
            CollapsibleDrawerAnimationSpec.effectiveDuration(
                isExpanded: true,
                openDuration: 0.28,
                closeDuration: 0.16,
                reduceMotion: false
            ),
            0.28,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            CollapsibleDrawerAnimationSpec.effectiveDuration(
                isExpanded: false,
                openDuration: 0.28,
                closeDuration: 0.16,
                reduceMotion: false
            ),
            0.16,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            CollapsibleDrawerAnimationSpec.effectiveDuration(
                isExpanded: true,
                openDuration: 0.28,
                closeDuration: 0.16,
                reduceMotion: true
            ),
            0.14,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            CollapsibleDrawerAnimationSpec.effectiveDuration(
                isExpanded: false,
                openDuration: 0.28,
                closeDuration: 0.16,
                reduceMotion: true
            ),
            0.14,
            accuracy: 0.0001
        )

        XCTAssertEqual(
            CollapsibleDrawerAnimationSpec.animation(
                isExpanded: true,
                openDuration: 0.24,
                closeDuration: 0.18,
                reduceMotion: true
            ),
            .easeOut(duration: 0.14)
        )
        XCTAssertEqual(
            CollapsibleDrawerAnimationSpec.animation(
                isExpanded: false,
                openDuration: 0.24,
                closeDuration: 0.18,
                reduceMotion: false
            ),
            .timingCurve(0.22, 1, 0.36, 1, duration: 0.18)
        )
    }

    func testCollapseGateNormalCollapseAndDuplicateCompletion() {
        var gate = CollapsibleDrawerCollapseGate()
        XCTAssertNil(gate.pendingCollapseToken)

        let token = gate.beginCollapse()
        XCTAssertEqual(gate.pendingCollapseToken, token)
        XCTAssertTrue(gate.completeCollapse(token: token))
        XCTAssertNil(gate.pendingCollapseToken)
        XCTAssertFalse(
            gate.completeCollapse(token: token),
            "Completing the same collapse token twice must not trigger a second time"
        )
    }

    func testCollapseGateReopenInvalidatesStaleCollapseToken() {
        var gate = CollapsibleDrawerCollapseGate()
        gate.beginExpand()
        let staleToken = gate.beginCollapse()
        gate.beginExpand()

        XCTAssertNil(gate.pendingCollapseToken)
        XCTAssertFalse(
            gate.completeCollapse(token: staleToken),
            "Re-expanding before animation end must invalidate the previous collapse token"
        )
    }

    func testCollapseGateRapidCloseOpenCloseOnlyFiresLatestToken() {
        var gate = CollapsibleDrawerCollapseGate()
        let firstToken = gate.beginCollapse()
        gate.beginExpand()
        let latestToken = gate.beginCollapse()

        XCTAssertNotEqual(firstToken, latestToken)
        XCTAssertFalse(gate.completeCollapse(token: firstToken))
        XCTAssertEqual(gate.pendingCollapseToken, latestToken)
        XCTAssertTrue(gate.completeCollapse(token: latestToken))
        XCTAssertFalse(gate.completeCollapse(token: latestToken))
    }

    func testCollapseGateEarlyDisappearFiresOnceAndBlocksLateCompletion() {
        var gate = CollapsibleDrawerCollapseGate()
        let token = gate.beginCollapse()

        XCTAssertTrue(gate.completePendingIfNeeded())
        XCTAssertFalse(gate.completePendingIfNeeded())
        XCTAssertFalse(
            gate.completeCollapse(token: token),
            "Late animation completion after onDisappear fallback must be ignored"
        )
    }

    // MARK: - Task 1 (Live SwiftUI): onCollapseCompleted Driving

    private final class DrawerHostModel: ObservableObject {
        @Published var isExpanded: Bool
        @Published var isMounted: Bool = true
        var collapseCompletedCount: Int = 0

        init(isExpanded: Bool) {
            self.isExpanded = isExpanded
        }
    }

    private struct DrawerTestHostView: View {
        @ObservedObject var model: DrawerHostModel
        let openDuration: Double
        let closeDuration: Double
        let animateOnAppear: Bool

        var body: some View {
            VStack(spacing: 0) {
                if model.isMounted {
                    CollapsibleDrawer(
                        isExpanded: model.isExpanded,
                        openDuration: openDuration,
                        closeDuration: closeDuration,
                        driftDistance: 6,
                        animateOnAppear: animateOnAppear,
                        onCollapseCompleted: {
                            model.collapseCompletedCount += 1
                        }
                    ) {
                        Color.clear.frame(height: 120)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: 320, height: 300)
        }
    }

    func testLiveCollapsibleDrawerFiresOnCollapseCompletedOnce() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let model = DrawerHostModel(isExpanded: true)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 300),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let hosting = NSHostingView(
            rootView: DrawerTestHostView(
                model: model,
                openDuration: 0.03,
                closeDuration: 0.03,
                animateOnAppear: false
            )
        )
        hosting.frame = NSRect(x: 0, y: 0, width: 320, height: 300)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertEqual(model.collapseCompletedCount, 0)

        model.isExpanded = false
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.18))

        XCTAssertEqual(
            model.collapseCompletedCount,
            1,
            "Expected onCollapseCompleted to fire exactly once after collapse animation completes"
        )

        window.contentView = nil
        window.orderOut(nil)
    }

    func testLiveCollapsibleDrawerImmediateReopenSuppressesCollapseCallback() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let model = DrawerHostModel(isExpanded: true)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 300),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let hosting = NSHostingView(
            rootView: DrawerTestHostView(
                model: model,
                openDuration: 0.03,
                closeDuration: 0.03,
                animateOnAppear: false
            )
        )
        hosting.frame = NSRect(x: 0, y: 0, width: 320, height: 300)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        model.isExpanded = false
        hosting.layoutSubtreeIfNeeded()
        model.isExpanded = true
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.18))

        XCTAssertEqual(
            model.collapseCompletedCount,
            0,
            "Re-expanding immediately after collapse must suppress stale onCollapseCompleted callback"
        )

        window.contentView = nil
        window.orderOut(nil)
    }

    func testLiveCollapsibleDrawerAnimateOnAppearWhileCollapsedCleansUpOnce() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let model = DrawerHostModel(isExpanded: false)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 300),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let hosting = NSHostingView(
            rootView: DrawerTestHostView(
                model: model,
                openDuration: 0.03,
                closeDuration: 0.03,
                animateOnAppear: true
            )
        )
        hosting.frame = NSRect(x: 0, y: 0, width: 320, height: 300)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.06))

        XCTAssertEqual(
            model.collapseCompletedCount,
            1,
            "Mounting an animateOnAppear drawer already collapsed should notify cleanup once"
        )

        model.isMounted = false
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(model.collapseCompletedCount, 1)

        window.contentView = nil
        window.orderOut(nil)
    }

    // MARK: - Task 2: Layout Cache Hit & Invalidation

    func testCollapsibleDrawerLayoutCacheHitMissAndInvalidation() {
        var cache = CollapsibleDrawerLayoutCache()
        XCTAssertNil(cache.cachedNaturalSize(forWidth: 320))
        XCTAssertNil(cache.cachedNaturalSize(forWidth: nil))

        let measured = CGSize(width: 320, height: 140)
        cache.store(naturalSize: measured, forWidth: 320)

        XCTAssertEqual(cache.cachedNaturalSize(forWidth: 320), measured)
        XCTAssertEqual(cache.cachedNaturalSize(forWidth: 320.0005), measured)
        XCTAssertNil(cache.cachedNaturalSize(forWidth: 360))
        XCTAssertNil(cache.cachedNaturalSize(forWidth: nil))

        cache.invalidate()
        XCTAssertNil(cache.measuredWidth)
        XCTAssertNil(cache.measuredNaturalSize)
        XCTAssertNil(cache.cachedNaturalSize(forWidth: 320))
    }

    private final class MeasuringProbeCounter: @unchecked Sendable {
        var proposals: [(width: CGFloat?, height: CGFloat?)] = []

        func unconstrainedHeightCount(forWidth targetWidth: CGFloat) -> Int {
            proposals.filter { proposal in
                guard let width = proposal.width, proposal.height == nil else { return false }
                return abs(width - targetWidth) <= 0.001
            }.count
        }
    }

    private struct MeasuringChildLayout: Layout {
        let counter: MeasuringProbeCounter

        func sizeThatFits(
            proposal: ProposedViewSize,
            subviews: Subviews,
            cache: inout ()
        ) -> CGSize {
            counter.proposals.append((width: proposal.width, height: proposal.height))
            guard let child = subviews.first else { return .zero }
            return child.sizeThatFits(proposal)
        }

        func placeSubviews(
            in bounds: CGRect,
            proposal: ProposedViewSize,
            subviews: Subviews,
            cache: inout ()
        ) {
            guard let child = subviews.first else { return }
            child.place(at: bounds.origin, anchor: .topLeading, proposal: proposal)
        }
    }

    private final class DynamicContentModel: ObservableObject {
        @Published var expandedHeight: CGFloat = 80
    }

    private struct LayoutCacheProbeView: View {
        @ObservedObject var model: DynamicContentModel
        let counter: MeasuringProbeCounter
        let onFrameChange: (CGRect) -> Void

        var body: some View {
            VStack(spacing: 0) {
                CollapsibleDrawerLayout(progress: 1.0, driftDistance: 10, reduceMotion: false) {
                    MeasuringChildLayout(counter: counter) {
                        Color.clear.frame(height: model.expandedHeight)
                    }
                }
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { onFrameChange(geo.frame(in: .named("probe"))) }
                            .onChange(of: geo.frame(in: .named("probe"))) { _, newFrame in
                                onFrameChange(newFrame)
                            }
                    }
                )
                Spacer(minLength: 0)
            }
            .coordinateSpace(name: "probe")
            .frame(width: 320, height: 400)
        }
    }

    func testCollapsibleDrawerLayoutAvoidsDuplicatePlaceMeasurementAndUpdatesOnContentGrowth() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let model = DynamicContentModel()
        let counter = MeasuringProbeCounter()
        var latestDrawerFrame: CGRect = .zero

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 400),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let hosting = NSHostingView(
            rootView: LayoutCacheProbeView(
                model: model,
                counter: counter,
                onFrameChange: { latestDrawerFrame = $0 }
            )
        )
        hosting.frame = NSRect(x: 0, y: 0, width: 320, height: 400)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertEqual(latestDrawerFrame.height, 80, accuracy: 0.5)
        XCTAssertEqual(
            counter.unconstrainedHeightCount(forWidth: 320),
            1,
            "At the resolved 320pt width, placeSubviews should reuse sizeThatFits cache instead of calling child.sizeThatFits(width:height:nil) twice"
        )

        // Growing inner content (e.g. expanding an example translation) must invalidate cache via updateCache
        counter.proposals.removeAll()
        model.expandedHeight = 200
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertEqual(
            latestDrawerFrame.height,
            200,
            accuracy: 0.5,
            "Cache must be invalidated when child content height changes so the drawer grows immediately"
        )
        XCTAssertEqual(
            counter.unconstrainedHeightCount(forWidth: 320),
            1,
            "After cache invalidation, the new 320pt layout pass should still measure natural height only once"
        )

        window.contentView = nil
        window.orderOut(nil)
    }
}
