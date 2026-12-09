import XCTest
import SwiftUI
@testable import ReadingApp
@testable import ReadingCore

@MainActor
final class Phase25HighlightAndVocabTests: XCTestCase {

    func testSharedExampleHighlightRendererEnglishAndChineseConsistency() {
        let palette = ThemePalette.forTheme(.paper)
        let defs = [DictionaryDefinition(pos: "形", zh: "認知的、思考過程的", en: "cognitive")]

        // English highlight
        let enAttr = ExampleHighlightRenderer.englishAttributedString(
            "Short 20-card rounds keep cognitive load manageable.",
            lemma: "cognitive",
            font: .system(size: 15),
            highlightFont: .system(size: 15, weight: .semibold),
            baseColor: palette.inkPrimary,
            palette: palette
        )
        XCTAssertEqual(String(enAttr.characters), "Short 20-card rounds keep cognitive load manageable.")
        let enHighlightedRuns = enAttr.runs.filter { $0.backgroundColor != nil }
        XCTAssertEqual(enHighlightedRuns.count, 1)

        // Chinese highlight (shared between Quiz revealed, LookupTray, and VocabLibrary)
        let zhAttr = ExampleHighlightRenderer.chineseAttributedString(
            "每輪 20 題能讓認知負擔維持在可控範圍。",
            definitions: defs,
            zhBrief: "認知的",
            mode: .highlighted,
            font: .system(size: 13),
            highlightFont: .system(size: 13, weight: .semibold),
            baseColor: palette.inkMuted,
            palette: palette
        )
        XCTAssertEqual(String(zhAttr.characters), "每輪 20 題能讓認知負擔維持在可控範圍。")
        let zhHighlightedRuns = zhAttr.runs.filter { $0.backgroundColor != nil }
        XCTAssertEqual(zhHighlightedRuns.count, 1)

        // Idiomatic Chinese safe fallback: no background highlight applied
        let idiomaticAttr = ExampleHighlightRenderer.chineseAttributedString(
            "間隔字卡能讓記憶保持清晰。",
            definitions: [DictionaryDefinition(pos: "動", zh: "提神", en: "refresh")],
            zhBrief: "提神",
            mode: .highlighted,
            font: .system(size: 13),
            highlightFont: .system(size: 13, weight: .semibold),
            baseColor: palette.inkMuted,
            palette: palette
        )
        XCTAssertTrue(idiomaticAttr.runs.allSatisfy { $0.backgroundColor == nil })
    }

    func testMatchedEnglishTokenIdsForInteractiveLookupTray() {
        let sentence = "Sleep refreshes the body and refreshed the mind."
        let tokens = WordTokenizer.tokenize(sentence)
        let ids = ExampleHighlightHelper.matchedEnglishTokenIds(
            tokens: tokens,
            lemma: "refresh",
            inflections: ["refreshes", "refreshed"]
        )
        let matchedTexts = tokens.filter { ids.contains($0.id) }.map(\.text)
        XCTAssertEqual(matchedTexts, ["refreshes", "refreshed"])
    }

    func testVocabMiniCalendarMonthGridShiftAndTwoClickRangeSelection() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current

        // December 2026 starts on Tuesday (weekday = 3 -> 2 leading days from Nov) -> 35 cells
        let cells = VocabMiniCalendarModel.monthCells(year: 2026, month: 12, calendar: cal)
        XCTAssertEqual(cells.count, 35)
        XCTAssertTrue(cells[0].isOutsideMonth)
        XCTAssertEqual(cells[0].day, 29)
        XCTAssertFalse(cells[2].isOutsideMonth)
        XCTAssertEqual(cells[2].day, 1)

        // Month shift wraps cleanly across year boundary
        let next = VocabMiniCalendarModel.shiftMonth(year: 2026, month: 12, delta: 1, calendar: cal)
        XCTAssertEqual(next.year, 2027)
        XCTAssertEqual(next.month, 1)
        let prev = VocabMiniCalendarModel.shiftMonth(year: 2026, month: 1, delta: -1, calendar: cal)
        XCTAssertEqual(prev.year, 2025)
        XCTAssertEqual(prev.month, 12)

        // 2-click range selection: reversed second click auto-swaps start & end
        let dec1 = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        let dec6 = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 6)))
        let dec10 = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 10)))

        let step1 = VocabMiniCalendarModel.handleDayClick(dec10, rangeStart: dec1, rangeEnd: dec6, pickingStart: nil, calendar: cal)
        XCTAssertFalse(step1.didCompleteRange)
        XCTAssertEqual(step1.pickingStart, cal.startOfDay(for: dec10))
        XCTAssertEqual(step1.rangeStart, cal.startOfDay(for: dec1))

        let step2 = VocabMiniCalendarModel.handleDayClick(dec6, rangeStart: step1.rangeStart, rangeEnd: step1.rangeEnd, pickingStart: step1.pickingStart, calendar: cal)
        XCTAssertTrue(step2.didCompleteRange)
        XCTAssertNil(step2.pickingStart)
        XCTAssertEqual(step2.rangeStart, cal.startOfDay(for: dec6))
        XCTAssertEqual(step2.rangeEnd, cal.startOfDay(for: dec10))
    }

    func testVocabDateFilterPresetMappingAndHighlighterTones() {
        let from = Date(timeIntervalSince1970: 1_764_000_000)
        let to = Date(timeIntervalSince1970: 1_765_000_000)
        XCTAssertEqual(VocabLibraryView.DateFilterPreset.allCases.map(\.displayTitle), ["全部", "今天", "昨天", "7 天", "7 天前", "自訂"])
        XCTAssertEqual(VocabLibraryView.DateFilterPreset.yesterday.vocabDateFilter(customFrom: from, customTo: to), .yesterday)
        XCTAssertEqual(VocabLibraryView.DateFilterPreset.olderThan7Days.vocabDateFilter(customFrom: from, customTo: to), .olderThan7Days)
        XCTAssertEqual(VocabLibraryView.DateFilterPreset.custom.vocabDateFilter(customFrom: from, customTo: to), .custom(from: from, to: to))

        // Ensure highlighter tones resolve cleanly across all 3 themes
        for theme in AppTheme.allCases {
            let palette = ThemePalette.forTheme(theme)
            for tone in [SlidingSegmentTone.neutral, .unknown, .learning, .mastered] {
                _ = tone.thumbFill(in: palette)
                _ = tone.thumbBorder(in: palette)
                _ = tone.activeInk(in: palette)
            }
        }
    }

    func testVocabHeaderStatusControlsHeightAndAlignment() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let palette = ThemePalette.forTheme(.paper)
        let expectedHeight = VocabLibraryView.headerControlHeight
        var recordedFrames: [String: CGRect] = [:]

        let probeView = VStack(alignment: .leading, spacing: 16) {
            // Case 1: Active word (familiarity segmented control + origin badge)
            WrappingFlowLayout(horizontalSpacing: 12, verticalSpacing: 8) {
                SlidingSegmentedControl(
                    items: Familiarity.allCases,
                    selection: Familiarity.unknown,
                    palette: palette,
                    tone: { _ in .unknown },
                    onSelect: { _ in }
                ) { level, isSelected, ink in
                    Text(level.displayTitle)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(ink)
                        .frame(height: expectedHeight - 6)
                }
                .frame(width: 216)
                .background(GeometryReader { geo in
                    Color.clear.onAppear { recordedFrames["segmented"] = geo.frame(in: .named("probe")) }
                })

                HStack(spacing: 6) {
                    Text("出處")
                        .font(.system(size: 12, weight: .medium))
                        .fixedSize()
                    Text("文章加入")
                        .font(.system(size: 13, weight: .semibold))
                        .fixedSize()
                }
                .padding(.horizontal, 12)
                .frame(height: expectedHeight)
                .background(GeometryReader { geo in
                    Color.clear.onAppear { recordedFrames["originActive"] = geo.frame(in: .named("probe")) }
                })
            }

            // Case 2: Extended word (+ 加入單字庫 + origin badge)
            WrappingFlowLayout(horizontalSpacing: 12, verticalSpacing: 8) {
                Label("加入單字庫", systemImage: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14)
                    .frame(height: expectedHeight)
                    .background(GeometryReader { geo in
                        Color.clear.onAppear { recordedFrames["addButton"] = geo.frame(in: .named("probe")) }
                    })

                HStack(spacing: 6) {
                    Text("出處")
                        .font(.system(size: 12, weight: .medium))
                        .fixedSize()
                    Text("延伸帶入")
                        .font(.system(size: 13, weight: .semibold))
                        .fixedSize()
                }
                .padding(.horizontal, 12)
                .frame(height: expectedHeight)
                .background(GeometryReader { geo in
                    Color.clear.onAppear { recordedFrames["originExtended"] = geo.frame(in: .named("probe")) }
                })
            }

            // Case 3: Flow layout vertically centers items of different heights on the same row
            WrappingFlowLayout(horizontalSpacing: 12, verticalSpacing: 8) {
                Color.clear
                    .frame(width: 80, height: 36)
                    .background(GeometryReader { geo in
                        Color.clear.onAppear { recordedFrames["tall"] = geo.frame(in: .named("probe")) }
                    })
                Color.clear
                    .frame(width: 80, height: 20)
                    .background(GeometryReader { geo in
                        Color.clear.onAppear { recordedFrames["short"] = geo.frame(in: .named("probe")) }
                    })
            }
        }
        .coordinateSpace(name: "probe")
        .frame(width: 640, alignment: .leading)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 240),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let hostingView = NSHostingView(rootView: probeView)
        hostingView.frame = NSRect(x: 0, y: 0, width: 640, height: 240)
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        guard let seg = recordedFrames["segmented"],
              let originActive = recordedFrames["originActive"],
              let addBtn = recordedFrames["addButton"],
              let originExt = recordedFrames["originExtended"],
              let tall = recordedFrames["tall"],
              let short = recordedFrames["short"] else {
            XCTFail("Failed to capture rendered layout frames: \(recordedFrames)")
            return
        }

        XCTAssertEqual(seg.height, expectedHeight, accuracy: 0.5)
        XCTAssertEqual(originActive.height, expectedHeight, accuracy: 0.5)
        XCTAssertEqual(seg.minY, originActive.minY, accuracy: 0.5)
        XCTAssertEqual(seg.maxY, originActive.maxY, accuracy: 0.5)

        XCTAssertEqual(addBtn.height, expectedHeight, accuracy: 0.5)
        XCTAssertEqual(originExt.height, expectedHeight, accuracy: 0.5)
        XCTAssertEqual(addBtn.minY, originExt.minY, accuracy: 0.5)
        XCTAssertEqual(addBtn.maxY, originExt.maxY, accuracy: 0.5)

        XCTAssertEqual(tall.midY, short.midY, accuracy: 0.5)
    }

    func testCollapsibleDrawerMetricsAndReducedMotion() {
        let collapsed = CollapsibleDrawerMetrics.evaluate(
            progress: 0,
            naturalHeight: 320,
            driftDistance: 10,
            reduceMotion: false
        )
        XCTAssertEqual(collapsed.containerHeight, 0, accuracy: 0.001)
        XCTAssertEqual(collapsed.contentOffsetY, -10, accuracy: 0.001)
        XCTAssertEqual(collapsed.contentOpacity, 0, accuracy: 0.001)
        XCTAssertEqual(collapsed.chromeOpacity, 0, accuracy: 0.001)

        let half = CollapsibleDrawerMetrics.evaluate(
            progress: 0.5,
            naturalHeight: 320,
            driftDistance: 10,
            reduceMotion: false
        )
        XCTAssertEqual(half.containerHeight, 160, accuracy: 0.001)
        XCTAssertEqual(half.contentOffsetY, -5, accuracy: 0.001)
        XCTAssertEqual(half.contentOpacity, 0.5 / 0.72, accuracy: 0.001)
        XCTAssertEqual(half.chromeOpacity, 1.0, accuracy: 0.001)

        let expanded = CollapsibleDrawerMetrics.evaluate(
            progress: 1.0,
            naturalHeight: 320,
            driftDistance: 10,
            reduceMotion: false
        )
        XCTAssertEqual(expanded.containerHeight, 320, accuracy: 0.001)
        XCTAssertEqual(expanded.contentOffsetY, 0, accuracy: 0.001)
        XCTAssertEqual(expanded.contentOpacity, 1.0, accuracy: 0.001)
        XCTAssertEqual(expanded.chromeOpacity, 1.0, accuracy: 0.001)

        let reduced = CollapsibleDrawerMetrics.evaluate(
            progress: 0.5,
            naturalHeight: 320,
            driftDistance: 10,
            reduceMotion: true
        )
        XCTAssertEqual(reduced.containerHeight, 160, accuracy: 0.001)
        XCTAssertEqual(reduced.contentOffsetY, 0, accuracy: 0.001)
        XCTAssertEqual(reduced.contentOpacity, 0.5, accuracy: 0.001)
    }

    func testCollapsibleDrawerStaysStrictlyBelowHeaderAndLocksListLayout() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        func measure(progress: CGFloat) -> [String: CGRect] {
            var frames: [String: CGRect] = [:]
            let probe = VStack(spacing: 0) {
                Color.clear
                    .frame(height: 120)
                    .background(GeometryReader { geo in
                        Color.clear.onAppear { frames["header"] = geo.frame(in: .named("col")) }
                    })

                VStack(spacing: 0) {
                    CollapsibleDrawerLayout(progress: progress, driftDistance: 10, reduceMotion: false) {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: 80)
                            ScrollView {
                                VStack(spacing: 2) {
                                    ForEach(0..<8, id: \.self) { idx in
                                        Text("Article \(idx)")
                                            .frame(height: 24)
                                    }
                                }
                            }
                            .frame(maxHeight: 120)
                            .background(GeometryReader { geo in
                                Color.clear.onAppear { frames["articleScroll"] = geo.frame(in: .named("col")) }
                            })
                        }
                    }
                    .clipped()
                    .background(GeometryReader { geo in
                        Color.clear.onAppear { frames["drawer"] = geo.frame(in: .named("col")) }
                    })

                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(GeometryReader { geo in
                            Color.clear.onAppear { frames["list"] = geo.frame(in: .named("col")) }
                        })
                }
                .clipped()
            }
            .coordinateSpace(name: "col")
            .frame(width: 324, height: 700)

            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 324, height: 700),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            let hosting = NSHostingView(rootView: probe)
            hosting.frame = NSRect(x: 0, y: 0, width: 324, height: 700)
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            window.orderOut(nil)
            return frames
        }

        let collapsed = measure(progress: 0.0)
        XCTAssertEqual(collapsed["header"]?.maxY ?? -1, 120, accuracy: 0.5)
        XCTAssertEqual(collapsed["drawer"]?.minY ?? -1, 120, accuracy: 0.5)
        XCTAssertEqual(collapsed["drawer"]?.height ?? -1, 0, accuracy: 0.5)
        XCTAssertEqual(collapsed["list"]?.minY ?? -1, 120, accuracy: 0.5)

        let half = measure(progress: 0.5)
        XCTAssertEqual(half["header"]?.maxY ?? -1, 120, accuracy: 0.5)
        XCTAssertEqual(half["drawer"]?.minY ?? -1, 120, accuracy: 0.5)
        XCTAssertEqual(half["drawer"]?.height ?? -1, 100, accuracy: 0.5)
        XCTAssertEqual(half["list"]?.minY ?? -1, 220, accuracy: 0.5)

        let expanded = measure(progress: 1.0)
        XCTAssertEqual(expanded["header"]?.maxY ?? -1, 120, accuracy: 0.5)
        XCTAssertEqual(expanded["drawer"]?.minY ?? -1, 120, accuracy: 0.5)
        XCTAssertEqual(expanded["drawer"]?.height ?? -1, 200, accuracy: 0.5)
        XCTAssertEqual(expanded["articleScroll"]?.height ?? -1, 120, accuracy: 0.5)
        XCTAssertEqual(expanded["list"]?.minY ?? -1, 320, accuracy: 0.5)
    }
}
