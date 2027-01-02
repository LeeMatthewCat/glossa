import AppKit
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

@MainActor
final class VocabFilterDrawerAndCategoryTests: XCTestCase {

    // MARK: - Task 2: Category Filter Completeness & Non-Overlap

    func testPrimaryAndSecondaryCategoryFiltersPartitionAllVocabFilters() {
        let primary = VocabLibraryView.primaryCategoryFilters
        let secondary = VocabLibraryView.secondaryCategoryFilters

        XCTAssertTrue(
            Set(primary).isDisjoint(with: Set(secondary)),
            "primaryCategoryFilters and secondaryCategoryFilters must not overlap"
        )
        XCTAssertEqual(
            Set(primary + secondary),
            Set(VocabFilter.allCases),
            "primary + secondary must cover every VocabFilter case"
        )
        XCTAssertEqual(
            primary.count + secondary.count,
            VocabFilter.allCases.count
        )
        XCTAssertTrue(secondary.contains(.cramStaged))
        XCTAssertEqual(VocabFilter.cramStaged.displayTitle, "考前暫存")
    }

    // MARK: - Task 1: filterDrawerMaxHeight Boundary Logic

    func testFilterDrawerMaxHeightBoundaries() {
        let s100 = InterfaceScaler(1.0)
        let s130 = InterfaceScaler(1.3)
        let s080 = InterfaceScaler(0.8)

        XCTAssertNil(VocabLibraryView.filterDrawerMaxHeight(availableHeight: 0, scale: s100))
        XCTAssertNil(VocabLibraryView.filterDrawerMaxHeight(availableHeight: -20, scale: s100))
        XCTAssertEqual(VocabLibraryView.filterDrawerMaxHeight(availableHeight: 4, scale: s100), 0)
        XCTAssertEqual(VocabLibraryView.filterDrawerMaxHeight(availableHeight: 360, scale: s100), 352)
        XCTAssertEqual(
            VocabLibraryView.filterDrawerMaxHeight(availableHeight: 420, scale: s130),
            floor(420 - s130.pt(8))
        )
        XCTAssertEqual(
            VocabLibraryView.filterDrawerMaxHeight(availableHeight: 420, scale: s080),
            floor(420 - s080.pt(8))
        )
    }

    // MARK: - Task 1: VocabFilterDrawerScrollCueState Pure Logic

    func testScrollCueStateTransitions() {
        // Zero / non-positive container
        XCTAssertEqual(
            VocabFilterDrawerScrollCueState.evaluate(contentHeight: 500, containerHeight: 0, offsetY: 0),
            .hidden
        )

        // No overflow (exact fit and within tolerance)
        XCTAssertEqual(
            VocabFilterDrawerScrollCueState.evaluate(contentHeight: 300, containerHeight: 300, offsetY: 0),
            .hidden
        )
        XCTAssertEqual(
            VocabFilterDrawerScrollCueState.evaluate(contentHeight: 301.5, containerHeight: 300, offsetY: 0),
            .hidden
        )

        // At top with overflow
        XCTAssertEqual(
            VocabFilterDrawerScrollCueState.evaluate(contentHeight: 600, containerHeight: 300, offsetY: 0),
            VocabFilterDrawerScrollCueState(hasOverflow: true, showTopFade: false, showBottomCue: true)
        )

        // Mid-scroll
        XCTAssertEqual(
            VocabFilterDrawerScrollCueState.evaluate(contentHeight: 600, containerHeight: 300, offsetY: 150),
            VocabFilterDrawerScrollCueState(hasOverflow: true, showTopFade: true, showBottomCue: true)
        )

        // At bottom (exact and within tolerance)
        XCTAssertEqual(
            VocabFilterDrawerScrollCueState.evaluate(contentHeight: 600, containerHeight: 300, offsetY: 300),
            VocabFilterDrawerScrollCueState(hasOverflow: true, showTopFade: true, showBottomCue: false)
        )
        XCTAssertEqual(
            VocabFilterDrawerScrollCueState.evaluate(contentHeight: 600, containerHeight: 300, offsetY: 299),
            VocabFilterDrawerScrollCueState(hasOverflow: true, showTopFade: true, showBottomCue: false)
        )

        // Overscroll clamping
        XCTAssertEqual(
            VocabFilterDrawerScrollCueState.evaluate(contentHeight: 600, containerHeight: 300, offsetY: -12),
            VocabFilterDrawerScrollCueState(hasOverflow: true, showTopFade: false, showBottomCue: true)
        )
        XCTAssertEqual(
            VocabFilterDrawerScrollCueState.evaluate(contentHeight: 600, containerHeight: 300, offsetY: 350),
            VocabFilterDrawerScrollCueState(hasOverflow: true, showTopFade: true, showBottomCue: false)
        )
    }

    // MARK: - Task 1: Live NSHostingView Layout Under Short Window & 130% Scale

    private func resolveSampleReferenceDBPath() throws -> String {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("data/sample_reference.sqlite")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate.path
            }
            dir = dir.deletingLastPathComponent()
        }
        throw NSError(
            domain: "VocabFilterDrawerAndCategoryTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate data/sample_reference.sqlite"]
        )
    }

    private func makePopulatedAppState(articleCount: Int, tagCount: Int) throws -> AppState {
        let userDB = try UserDatabase(path: ":memory:")
        let refDict = try ReferenceDictionary(path: try resolveSampleReferenceDBPath())
        let service = ReadingService(userDB: userDB, referenceDictionary: refDict)
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        for idx in 1...articleCount {
            _ = try service.importArticle(
                title: "Article \(idx) — Long Reading Title For Overflow Verification",
                rawBody: "Species adapt quickly to changing environments in chapter \(idx).",
                now: now.addingTimeInterval(Double(idx))
            )
        }

        _ = try service.collectActiveWord(lemma: "adapt", origin: .manual, now: now)
        _ = try service.batchImportCramWords(rawText: "reshape\nmodel", tagName: "考前衝刺", now: now)
        for idx in 1...tagCount {
            _ = try service.addTag("標籤-\(idx)", toLemma: "adapt", isProperNoun: false, now: now)
        }

        let appState = AppState(service: service)
        appState.reloadAll()
        return appState
    }

    private func collectScrollViews(in root: NSView) -> [NSScrollView] {
        var result: [NSScrollView] = []
        func walk(_ view: NSView) {
            if let sv = view as? NSScrollView {
                result.append(sv)
            }
            for sub in view.subviews {
                walk(sub)
            }
        }
        walk(root)
        return result
    }

    private struct DrawerProbeView: View {
        let palette: ThemePalette
        let availableHeight: CGFloat
        let masterWidth: CGFloat
        let scale: CGFloat
        let articleCount: Int
        let tagCount: Int
        let onFramesUpdate: ([String: CGRect]) -> Void

        @State private var frames: [String: CGRect] = [:]

        private var s: InterfaceScaler { InterfaceScaler(scale) }

        var body: some View {
            let maxHeight = VocabLibraryView.filterDrawerMaxHeight(availableHeight: availableHeight, scale: s)

            VStack(spacing: 0) {
                CollapsibleDrawer(
                    isExpanded: true,
                    driftDistance: 0,
                    maxHeight: maxHeight,
                    surfaceBackground: palette.bgSurfaceSoft,
                    topShadowColor: palette.cardShadow,
                    bottomBorderColor: palette.borderHairline
                ) {
                    VocabFilterDrawerContainer(palette: palette) {
                        VStack(alignment: .leading, spacing: s.pt(11)) {
                            // Entry form block
                            RoundedRectangle(cornerRadius: s.pt(6))
                                .fill(palette.bgSurface)
                                .frame(height: s.pt(56))

                            // Date presets block
                            RoundedRectangle(cornerRadius: s.pt(6))
                                .fill(palette.bgSurface)
                                .frame(height: s.pt(90))

                            // Origin block
                            RoundedRectangle(cornerRadius: s.pt(6))
                                .fill(palette.bgSurface)
                                .frame(height: s.pt(56))

                            // Article inner list
                            VStack(alignment: .leading, spacing: s.pt(6)) {
                                Text("出現文章")
                                    .font(s.font(11.5, weight: .semibold))
                                InnerFilterScrollBox(palette: palette) {
                                    VStack(spacing: s.pt(1)) {
                                        ForEach(0..<articleCount, id: \.self) { idx in
                                            Text("Article \(idx)")
                                                .font(s.font(12))
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding(.horizontal, s.pt(8))
                                                .padding(.vertical, s.pt(5.5))
                                        }
                                    }
                                    .padding(s.pt(4))
                                }
                            }

                            // Tags inner list
                            VStack(alignment: .leading, spacing: s.pt(6)) {
                                Text("詞條標籤")
                                    .font(s.font(11.5, weight: .semibold))
                                InnerFilterScrollBox(palette: palette) {
                                    VStack(spacing: s.pt(1)) {
                                        ForEach(0..<tagCount, id: \.self) { idx in
                                            Text("#標籤-\(idx)")
                                                .font(s.font(12))
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding(.horizontal, s.pt(8))
                                                .padding(.vertical, s.pt(5.5))
                                        }
                                    }
                                    .padding(s.pt(4))
                                }
                            }
                        }
                        .padding(.horizontal, s.pt(16))
                        .padding(.vertical, s.pt(12))
                        .background(frameProbe("conditions"))
                    } footer: {
                        HStack {
                            Text("符合 12 詞")
                                .font(s.font(12, weight: .medium))
                            Spacer()
                            Text("取消")
                                .font(s.font(12, weight: .medium))
                            Text("完成")
                                .font(s.font(12, weight: .semibold))
                        }
                        .padding(.horizontal, s.pt(16))
                        .padding(.top, s.pt(10))
                        .padding(.bottom, s.pt(12))
                        .background(palette.bgSurfaceSoft)
                        .background(frameProbe("footer"))
                    }
                }
                .background(frameProbe("drawer"))

                Spacer(minLength: 0)
            }
            .coordinateSpace(name: "drawer-probe")
            .frame(width: masterWidth, height: availableHeight, alignment: .top)
            .environment(\.interfaceScale, scale)
            .onPreferenceChange(DrawerFramePreferenceKey.self) { next in
                frames = next
                onFramesUpdate(next)
            }
        }

        private func frameProbe(_ id: String) -> some View {
            GeometryReader { geo in
                Color.clear.preference(
                    key: DrawerFramePreferenceKey.self,
                    value: [id: geo.frame(in: .named("drawer-probe"))]
                )
            }
        }
    }

    private struct DrawerFramePreferenceKey: PreferenceKey {
        static let defaultValue: [String: CGRect] = [:]
        static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
            value.merge(nextValue(), uniquingKeysWith: { _, new in new })
        }
    }

    private func runDrawerContainerAssertion(
        masterWidth: CGFloat,
        availableHeight: CGFloat,
        scale: CGFloat,
        articleCount: Int,
        tagCount: Int,
        expectOverflow: Bool
    ) throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        var frames: [String: CGRect] = [:]
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: NSSize(width: masterWidth, height: availableHeight)),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let hosting = NSHostingView(
            rootView: DrawerProbeView(
                palette: ThemePalette.forTheme(.paper),
                availableHeight: availableHeight,
                masterWidth: masterWidth,
                scale: scale,
                articleCount: articleCount,
                tagCount: tagCount,
                onFramesUpdate: { frames = $0 }
            )
        )
        hosting.frame = NSRect(origin: .zero, size: NSSize(width: masterWidth, height: availableHeight))
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))

        let s = InterfaceScaler(scale)
        let expectedMax = try XCTUnwrap(VocabLibraryView.filterDrawerMaxHeight(availableHeight: availableHeight, scale: s))
        let drawerFrame = try XCTUnwrap(frames["drawer"])
        let footerFrame = try XCTUnwrap(frames["footer"])

        XCTAssertLessThanOrEqual(
            drawerFrame.maxY,
            expectedMax + 0.5,
            "Drawer bottom edge must not exceed filterDrawerMaxHeight (drawer: \(drawerFrame), max: \(expectedMax), scale: \(scale))"
        )
        XCTAssertGreaterThan(footerFrame.height, 0, "Pinned footer must have positive visible height")
        XCTAssertLessThanOrEqual(
            footerFrame.maxY,
            drawerFrame.maxY + 0.5,
            "Pinned footer must remain inside drawer bounds and not be clipped (footer: \(footerFrame), drawer: \(drawerFrame))"
        )
        XCTAssertGreaterThanOrEqual(
            footerFrame.minY,
            drawerFrame.minY - 0.5,
            "Pinned footer must lie below drawer top edge (footer: \(footerFrame), drawer: \(drawerFrame))"
        )

        let scrollViews = collectScrollViews(in: hosting)
        let outerScrollView = try XCTUnwrap(
            scrollViews.first(where: { sv in
                guard let doc = sv.documentView else { return false }
                return collectScrollViews(in: doc).count >= 2
            }),
            "Expected outer ScrollView containing article and tag inner ScrollViews"
        )
        let viewportHeight = outerScrollView.contentView.bounds.height
        let contentHeight = outerScrollView.documentView?.bounds.height ?? 0
        XCTAssertGreaterThan(viewportHeight, 0, "Scrollable condition viewport must have positive height")

        if expectOverflow {
            XCTAssertGreaterThan(
                contentHeight,
                viewportHeight + 1,
                "In short window (available: \(availableHeight), scale: \(scale)), conditions should overflow and remain scrollable to reach tags (content: \(contentHeight), viewport: \(viewportHeight))"
            )
        } else {
            XCTAssertLessThan(
                drawerFrame.height,
                expectedMax - 1,
                "When content fits comfortably in tall window, drawer must hug its natural height instead of stretching (drawer: \(drawerFrame.height), max: \(expectedMax))"
            )
        }

        window.contentView = nil
        window.orderOut(nil)
    }

    func testLiveFilterDrawerFitsShortWindowAnd130PercentScaleWithPinnedFooter() throws {
        // Short window (620pt total height, ~180pt header => ~440pt available at 1.0x; ~390pt at 1.3x)
        try runDrawerContainerAssertion(
            masterWidth: 324,
            availableHeight: 440,
            scale: 1.0,
            articleCount: 10,
            tagCount: 10,
            expectOverflow: true
        )
        try runDrawerContainerAssertion(
            masterWidth: 421,
            availableHeight: 390,
            scale: 1.3,
            articleCount: 10,
            tagCount: 10,
            expectOverflow: true
        )
        // Tall window with minimal items hugs natural height without stretching
        try runDrawerContainerAssertion(
            masterWidth: 324,
            availableHeight: 1100,
            scale: 1.0,
            articleCount: 2,
            tagCount: 2,
            expectOverflow: false
        )

        // Full VocabLibraryView with 2x2 secondary category grid (including 考前暫存) renders cleanly
        let appState = try makePopulatedAppState(articleCount: 10, tagCount: 10)
        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }
            for (size, scale) in [(NSSize(width: 720, height: 620), CGFloat(1.0)), (NSSize(width: 900, height: 620), CGFloat(1.3))] {
                let host = NSHostingView(
                    rootView: VocabLibraryView(appState: appState)
                        .environment(\.interfaceScale, scale)
                        .frame(width: size.width, height: size.height)
                )
                host.frame = NSRect(origin: .zero, size: size)
                host.layoutSubtreeIfNeeded()
                XCTAssertGreaterThan(host.fittingSize.width, 0)
                XCTAssertGreaterThan(host.fittingSize.height, 0)
            }
        }
    }
}