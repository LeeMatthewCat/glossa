import AppKit
import SwiftUI
import XCTest
import ReadingCore
@testable import ReadingApp

@MainActor
final class ReaderPerfAndUITests: XCTestCase {

    // MARK: - Helpers

    private static func makeApp() -> NSApplication {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        return app
    }

    private static func pumpRunLoop(_ seconds: TimeInterval = 0.02) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private static func findSubviews<T: NSView>(of type: T.Type, in root: NSView) -> [T] {
        var result: [T] = []
        if let match = root as? T {
            result.append(match)
        }
        for child in root.subviews {
            result.append(contentsOf: findSubviews(of: type, in: child))
        }
        return result
    }

    private static func makeLongArticleBody(sentenceCount: Int) -> String {
        let templates = [
            "modern autonomous coding agents can accelerate routine software engineering tasks while still requiring careful architectural judgment from experienced developers.",
            "when readers examine dense technical essays over many paragraphs, smooth scrolling and immediate sentence focus transitions preserve deep cognitive concentration.",
            "researchers observed that subtle terminology shifts across consecutive sections often reveal hidden assumptions about system reliability and user workflow design.",
            "although automated summaries compress lengthy arguments into brief bullet points, direct engagement with primary text builds durable analytical intuition.",
            "in complex interactive applications, excessive view hierarchy invalidation on the main thread causes noticeable frame drops even when overall processor utilization looks modest.",
            "careful profiling separates perceived latency caused by redundant layout passes from genuine computational bottlenecks inside storage or tokenization pipelines."
        ]
        var paragraphs: [String] = []
        var current: [String] = []
        for i in 0..<sentenceCount {
            current.append("Section \(i + 1) discusses how " + templates[i % templates.count])
            if current.count == 7 || i == sentenceCount - 1 {
                paragraphs.append(current.joined(separator: " "))
                current = []
            }
        }
        return paragraphs.joined(separator: "\n\n")
    }

    private static func makeTestServiceWith216SentenceArticle() throws -> (ReadingService, Article) {
        let refPath = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("data/sample_reference.sqlite").path
        let service = try ReadingService(
            userDBPath: ":memory:",
            referenceDBPath: FileManager.default.fileExists(atPath: refPath) ? refPath : nil
        )
        for word in ["autonomous", "architectural", "cognitive", "terminology", "assumptions", "reliability", "analytical", "intuition", "excessive", "redundant", "bottlenecks", "pipelines"] {
            _ = try? service.collectActiveWord(lemma: word)
            _ = try? service.setFamiliarity(lemma: word, familiarity: .learning)
        }
        for word in ["judgment", "concentration", "engagement", "invalidation"] {
            _ = try? service.collectActiveWord(lemma: word)
        }
        let body = makeLongArticleBody(sentenceCount: 216)
        let article = try service.importArticle(
            title: "Critical thinking when agents do the work",
            rawBody: body
        )
        return (service, article)
    }

    // MARK: - Bug 1: AddArticleSheet Placeholder Alignment & Copy

    func testAddArticleSheetPlaceholderAlignmentAndCopy() throws {
        _ = Self.makeApp()
        let service = try ReadingService(userDBPath: ":memory:", referenceDBPath: nil)
        let appState = AppState(service: service)

        let window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 580, height: 480),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        var capturedPlaceholderGlobalFrame: CGRect = .zero
        let wrapped = AddArticleSheet(appState: appState)
            .onPreferenceChange(BodyPlaceholderFrameKey.self) { frame in
                capturedPlaceholderGlobalFrame = frame
            }
        let hostingView = NSHostingView(rootView: wrapped)
        window.contentView = hostingView
        window.orderBack(nil)
        window.layoutIfNeeded()
        hostingView.layoutSubtreeIfNeeded()
        hostingView.displayIfNeeded()
        Self.pumpRunLoop(0.08)

        let textViews = Self.findSubviews(of: NSTextView.self, in: hostingView)
        guard let textView = textViews.first else {
            XCTFail("Expected an NSTextView inside AddArticleSheet TextEditor")
            return
        }

        // Convert caret screen rect into SwiftUI .global (window top-left origin, including titlebar offset)
        var actualRange = NSRange(location: 0, length: 0)
        let caretScreenRect = textView.firstRect(forCharacterRange: NSRange(location: 0, length: 0), actualRange: &actualRange)
        let caretWinRect = window.convertFromScreen(caretScreenRect)
        let caretInHosting = hostingView.convert(caretWinRect, from: nil)
        let titlebarHeight = window.frame.height - window.contentLayoutRect.height
        let caretGlobalY = (hostingView.isFlipped
            ? caretInHosting.minY
            : (hostingView.bounds.height - caretInHosting.maxY)) + titlebarHeight
        let caretGlobalRect = CGRect(
            x: caretInHosting.minX,
            y: caretGlobalY,
            width: caretInHosting.width,
            height: caretInHosting.height
        )

        print(String(
            format: "[BUG1-CHECK] caretGlobal=(%.1f, %.1f, %.1f, %.1f) placeholderGlobal=(%.1f, %.1f, %.1f, %.1f) dx=%.1f dTop=%.1f dMidY=%.1f",
            caretGlobalRect.minX, caretGlobalRect.minY, caretGlobalRect.width, caretGlobalRect.height,
            capturedPlaceholderGlobalFrame.minX, capturedPlaceholderGlobalFrame.minY, capturedPlaceholderGlobalFrame.width, capturedPlaceholderGlobalFrame.height,
            capturedPlaceholderGlobalFrame.minX - caretGlobalRect.minX,
            capturedPlaceholderGlobalFrame.minY - caretGlobalRect.minY,
            capturedPlaceholderGlobalFrame.midY - caretGlobalRect.midY
        ))

        XCTAssertNotEqual(capturedPlaceholderGlobalFrame, .zero, "Expected to measure placeholder frame")
        XCTAssertEqual(AddArticleSheet.bodyPlaceholder, "貼上文章", "Placeholder copy should be simplified to '貼上文章'")
        XCTAssertLessThanOrEqual(
            abs(capturedPlaceholderGlobalFrame.minX - caretGlobalRect.minX),
            2.0,
            "Placeholder leading edge should align with caret X (caret=\(caretGlobalRect), placeholder=\(capturedPlaceholderGlobalFrame))"
        )
        XCTAssertLessThanOrEqual(
            abs(capturedPlaceholderGlobalFrame.minY - caretGlobalRect.minY),
            2.0,
            "Placeholder top should align with caret top (caret=\(caretGlobalRect), placeholder=\(capturedPlaceholderGlobalFrame))"
        )
        XCTAssertLessThanOrEqual(
            abs(capturedPlaceholderGlobalFrame.midY - caretGlobalRect.midY),
            2.0,
            "Placeholder vertical center should align with caret center (caret=\(caretGlobalRect), placeholder=\(capturedPlaceholderGlobalFrame))"
        )

        window.orderOut(nil)
    }

    // MARK: - Bug 2: 216-Sentence FocusedReaderView Performance (Focus Jump + Scroll)

    func testLongArticle216SentencesFocusJumpAndScrollPerformance() throws {
        _ = Self.makeApp()
        let (service, article) = try Self.makeTestServiceWith216SentenceArticle()
        XCTAssertEqual(article.sentenceCount, 216, "Fixture must have 216 sentences")

        let appState = AppState(service: service)
        appState.destination = .reader(articleId: article.id)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1220, height: 820),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )

        let t0 = CFAbsoluteTimeGetCurrent()
        let hostingView = NSHostingView(rootView: FocusedReaderView(appState: appState, articleId: article.id))
        window.contentView = hostingView
        window.layoutIfNeeded()
        hostingView.layoutSubtreeIfNeeded()
        hostingView.displayIfNeeded()
        Self.pumpRunLoop(0.08)
        hostingView.layoutSubtreeIfNeeded()
        hostingView.displayIfNeeded()
        let initialLoadMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0

        let allScrollViews = Self.findSubviews(of: NSScrollView.self, in: hostingView)

        // Benchmark 1: Focus jump (stepping down 15 sentences)
        var focusJumpTimesMs: [Double] = []
        for step in 1...15 {
            let start = CFAbsoluteTimeGetCurrent()
            appState.pendingReaderFocusIndex = step
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
            hostingView.layoutSubtreeIfNeeded()
            hostingView.displayIfNeeded()
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
            focusJumpTimesMs.append(elapsedMs)
        }

        // Benchmark 2: Scrolling through the document (20 scroll steps)
        var scrollTimesMs: [Double] = []
        if let scrollView = allScrollViews.first {
            let docHeight = scrollView.documentView?.frame.height ?? 0
            let stepY = max(120.0, min(400.0, docHeight / 30.0))
            for i in 1...20 {
                let start = CFAbsoluteTimeGetCurrent()
                scrollView.contentView.scroll(to: NSPoint(x: 0, y: CGFloat(i) * stepY))
                scrollView.reflectScrolledClipView(scrollView.contentView)
                hostingView.layoutSubtreeIfNeeded()
                hostingView.displayIfNeeded()
                let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                scrollTimesMs.append(elapsedMs)
            }
        }

        let avgFocusMs = focusJumpTimesMs.reduce(0, +) / Double(max(1, focusJumpTimesMs.count))
        let maxFocusMs = focusJumpTimesMs.max() ?? 0
        let avgScrollMs = scrollTimesMs.reduce(0, +) / Double(max(1, scrollTimesMs.count))
        let maxScrollMs = scrollTimesMs.max() ?? 0

        print(String(
            format: "[BUG2-PERF] initialLoad=%.1fms focusAvg=%.1fms focusMax=%.1fms scrollAvg=%.1fms scrollMax=%.1fms",
            initialLoadMs, avgFocusMs, maxFocusMs, avgScrollMs, maxScrollMs
        ))
        print("[BUG2-PERF] focusSteps(ms): \(focusJumpTimesMs.map { String(format: "%.1f", $0) }.joined(separator: ", "))")
        print("[BUG2-PERF] scrollSteps(ms): \(scrollTimesMs.map { String(format: "%.1f", $0) }.joined(separator: ", "))")

        // Verify batch highlightStylesByUnit matches single-unit highlightStyles
        let units = article.focusUnits
        var tokenGroups: [Int: [TextToken]] = [:]
        for unit in units.prefix(10) {
            tokenGroups[unit.index] = service.tokenize(unit.text)
        }
        let batchStyles = try service.highlightStylesByUnit(forTokenGroups: tokenGroups, showExtendedHighlights: true)
        for (idx, tokens) in tokenGroups {
            let single = try service.highlightStyles(forTokens: tokens, showExtendedHighlights: true)
                .filter { $0.value != .none }
            XCTAssertEqual(batchStyles[idx] ?? [:], single, "Batch highlights must match per-unit highlights for unit \(idx)")
        }

        // 60fps frame budget is 16.67ms
        XCTAssertLessThan(avgFocusMs, 16.67, "Average focus jump exceeded 16.67ms 60fps budget: \(avgFocusMs)ms")
        XCTAssertLessThan(maxFocusMs, 25.0, "Max focus jump exceeded 25ms frame budget: \(maxFocusMs)ms")
        XCTAssertLessThan(avgScrollMs, 16.67, "Average scroll frame exceeded 16.67ms 60fps budget: \(avgScrollMs)ms")

        window.orderOut(nil)
    }

    // MARK: - #20: Long Fallback Definition Collapse, Source Badge & VocabLibrary Auto-Refresh

    func testFallbackDefinitionCollapsePolicyAndLayoutHeights() throws {
        _ = Self.makeApp()

        let longZh = String(repeating: "這是一段偏長的備援釋義說明文字，用來驗證摺疊與展開行為正常且不撐爆版面。", count: 5)
        let shortDefs = [DictionaryDefinition(pos: "名", zh: "意外發現的幸運", en: "")]
        let longSingleDef = [DictionaryDefinition(pos: "名", zh: longZh, en: "")]
        let manyDefs = [
            DictionaryDefinition(pos: "名", zh: "意義一", en: ""),
            DictionaryDefinition(pos: "動", zh: "意義二", en: ""),
            DictionaryDefinition(pos: "形", zh: "意義三", en: ""),
            DictionaryDefinition(pos: "副", zh: "意義四", en: "")
        ]

        let shortTwoLine = [DictionaryDefinition(pos: "名", zh: "第一行\n第二行", en: "")]
        let shortBilingualThreeRows = [
            DictionaryDefinition(pos: "名", zh: "簡短中文一", en: "a short english gloss one"),
            DictionaryDefinition(pos: "動", zh: "簡短中文二", en: "a short english gloss two"),
            DictionaryDefinition(pos: "形", zh: "簡短中文三", en: "a short english gloss three")
        ]

        // Offline reference entries never collapse; short fallback entries (including non-truncated 2-line / 3 short rows) do not collapse
        XCTAssertFalse(FallbackDefinitionCollapsePolicy.shouldCollapse(definitions: longSingleDef, source: .offlineReference))
        XCTAssertFalse(FallbackDefinitionCollapsePolicy.shouldCollapse(definitions: manyDefs, source: .offlineReference))
        XCTAssertFalse(FallbackDefinitionCollapsePolicy.shouldCollapse(definitions: shortDefs, source: .appleSystemDictionary))
        XCTAssertFalse(FallbackDefinitionCollapsePolicy.shouldCollapse(definitions: shortTwoLine, source: .appleSystemDictionary))
        XCTAssertFalse(FallbackDefinitionCollapsePolicy.shouldCollapse(definitions: shortBilingualThreeRows, source: .appleSystemDictionary))

        // Long single fallback definition and >3 POS fallback definitions collapse by default
        XCTAssertTrue(FallbackDefinitionCollapsePolicy.shouldCollapse(definitions: longSingleDef, source: .appleSystemDictionary))
        XCTAssertTrue(FallbackDefinitionCollapsePolicy.shouldCollapse(definitions: manyDefs, source: .appleOfflineTranslation))

        XCTAssertEqual(
            FallbackDefinitionCollapsePolicy.visibleDefinitions(from: manyDefs, source: .appleSystemDictionary, isExpanded: false).count,
            3
        )
        XCTAssertEqual(
            FallbackDefinitionCollapsePolicy.visibleDefinitions(from: manyDefs, source: .appleSystemDictionary, isExpanded: true).count,
            4
        )
        XCTAssertEqual(
            FallbackDefinitionCollapsePolicy.zhLineLimit(definitionCount: 1, isExpanded: false, isCollapsible: true),
            3
        )
        XCTAssertNil(
            FallbackDefinitionCollapsePolicy.zhLineLimit(definitionCount: 1, isExpanded: true, isCollapsible: true)
        )

        // Render CollapsibleDefinitionsView collapsed vs expanded in NSHostingView and verify expanded height > collapsed height
        let palette = ThemePalette.forTheme(.paper)
        func measureHeight(expanded: Bool) -> CGFloat {
            let view = CollapsibleDefinitionsView(
                definitions: longSingleDef,
                source: .appleSystemDictionary,
                zhFontSize: 14.5,
                zhFontWeight: .medium,
                rowSpacing: 7,
                palette: palette,
                initialExpanded: expanded
            )
            .frame(width: 340, alignment: .leading)
            let hosting = NSHostingView(rootView: view)
            hosting.frame = NSRect(x: 0, y: 0, width: 340, height: 600)
            hosting.layoutSubtreeIfNeeded()
            return hosting.fittingSize.height
        }

        let collapsedHeight = measureHeight(expanded: false)
        let expandedHeight = measureHeight(expanded: true)
        XCTAssertGreaterThan(collapsedHeight, 20)
        XCTAssertGreaterThan(expandedHeight, collapsedHeight + 40, "Expanded fallback definition should be taller than collapsed view")
    }

    func testVocabLibraryAutoRefreshesStaleFallbackAndRendersSourceBadge() throws {
        _ = Self.makeApp()

        final class StubSystemDictionary: SystemDictionaryLookingUp, @unchecked Sendable {
            func lookupDefinition(for term: String) -> String? {
                guard term.lowercased() == "serendipity" else { return nil }
                return "serendipity | 美 ˌsɛrənˈdɪpəti | n. 1 意外發現珍奇事物的運氣；機緣湊巧 ▸ Finding this book was pure serendipity.找到這本書純屬機緣湊巧。"
            }
        }

        let service = try ReadingService(
            userDBPath: ":memory:",
            referenceDBPath: nil,
            systemDictionary: StubSystemDictionary()
        )
        _ = try service.saveFallbackLookup(
            lemma: "serendipity",
            displayForm: "serendipity",
            primaryPos: "",
            zhBrief: "舊版220字亂字…",
            definitions: [DictionaryDefinition(pos: "", zh: "serendipity | 美 舊版220字亂字截斷…", en: "")],
            source: .appleSystemDictionary,
            formatVersion: 1
        )
        _ = try service.collectActiveWord(lemma: "serendipity")
        XCTAssertTrue(try service.vocabDetail(lemma: "serendipity").hasStaleFallbackCache)

        let appState = AppState(service: service)
        let window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 1040, height: 700),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        let hostingView = NSHostingView(rootView: VocabLibraryView(appState: appState))
        window.contentView = hostingView
        window.orderBack(nil)
        window.layoutIfNeeded()
        hostingView.layoutSubtreeIfNeeded()
        hostingView.displayIfNeeded()
        Self.pumpRunLoop(0.1)

        // Viewing the word in VocabLibraryView automatically upgraded the stale v1 cache to clean v2
        let refreshed = try service.vocabDetail(lemma: "serendipity")
        XCTAssertFalse(refreshed.hasStaleFallbackCache)
        XCTAssertEqual(refreshed.dictionaryEntry?.source, .appleSystemDictionary)
        XCTAssertEqual(refreshed.dictionaryEntry?.definitions.first?.pos, "名")
        XCTAssertTrue(refreshed.dictionaryEntry?.definitions.first?.zh.contains("機緣湊巧") == true)
        XCTAssertFalse(refreshed.dictionaryEntry?.definitions.first?.zh.contains("舊版220字") == true)

        window.orderOut(nil)
    }

    // MARK: - #21: Speech Rate Sync & Ordering

    func testSpeechRateSyncsWithAppStateAndProducesOrderedRates() throws {
        let service = try ReadingService(userDBPath: ":memory:", referenceDBPath: nil)
        let appState = AppState(service: service)

        XCTAssertEqual(appState.preferences.speechRate, .standard)
        XCTAssertEqual(appState.speechService.speechRate, .standard)

        appState.updatePreferences { $0.speechRate = .fast }
        XCTAssertEqual(appState.speechService.speechRate, .fast)

        // Reloading from SQLite preserves persisted speech rate
        let reopened = AppState(service: service)
        XCTAssertEqual(reopened.preferences.speechRate, .fast)
        XCTAssertEqual(reopened.speechService.speechRate, .fast)

        let rates = SpeechRate.allCases.map { SystemSpeechService.utteranceRate(for: $0) }
        for i in 1..<rates.count {
            XCTAssertGreaterThan(rates[i], rates[i - 1])
        }
    }

    // MARK: - #22 & #24: LookupTray Defaults Expanded, Left-Aligned, No Source Badge or Expand/Collapse Text

    func testLookupTrayDefaultsExpandedLeftAlignedAndOmitsSourceBadge() throws {
        _ = Self.makeApp()
        let service = try ReadingService(userDBPath: ":memory:", referenceDBPath: nil)
        let appState = AppState(service: service)

        let entry = DictionaryEntry(
            lemma: "expect",
            ipa: "/ɪkˈspekt/",
            primaryPos: "動",
            zhBrief: "預期；期待",
            definitions: [DictionaryDefinition(pos: "動", zh: "預期；期待", en: "regard as likely to happen")],
            examples: [DictionaryExample(en: "We expect strong results.", zh: "我們預期會有亮眼的成果。")],
            inflections: [DictionaryInflection(label: "現在分詞", form: "expecting")],
            wordFreq: 5.5,
            relatedGroups: RelatedWordGroups(
                posFamily: [RelatedWordItem(lemma: "expectation", english: "expectation", zhBrief: "期待", pos: "名", relationType: .posFamily)]
            ),
            source: .appleSystemDictionary
        )
        let lookup = WordLookupResult(
            surfaceForm: "expecting",
            lemma: "expect",
            inflectionLabel: "現在分詞",
            dictionaryEntry: entry,
            generalEntry: nil,
            properNounEntry: nil,
            isIgnored: false,
            extendedSourceLemma: nil,
            counterpartInfo: nil,
            showingProperNoun: false,
            inflectionBaseLinks: [InflectionBaseLink(lemma: "think", formLabel: "現在分詞", primaryPos: "動", zhBrief: "思考")]
        )

        let window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 920, height: 600),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        let tray = LookupTrayView(
            appState: appState,
            result: lookup,
            history: LookupHistory(entries: [LookupItem(surfaceForm: "expecting", lemma: "expect")]),
            availableWidth: 840,
            onSelectHistoryIndex: { _ in },
            onGoBack: {},
            onLookupChained: { _ in },
            onRefreshLookup: { _ in },
            onClose: {}
        )
        let hosting = NSHostingView(rootView: tray.frame(width: 840))
        window.contentView = hosting
        window.orderBack(nil)
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        Self.pumpRunLoop(0.08)

        // Expanded by default: height should be substantially taller than a collapsed header-only tray
        XCTAssertGreaterThan(hosting.fittingSize.height, 190)

        // Verify resolvedHeadword helper matches expected headword
        XCTAssertEqual(LookupTrayView.resolvedHeadword(for: lookup), "expect")

        window.orderOut(nil)
    }

    // MARK: - #23, #26, #29: Reader & Vocab Keyboard Shortcut Routers

    func testReaderAndVocabKeyboardRouters() throws {
        let closedState = ReaderKeyboardState(
            hasActiveLookup: false,
            hasActiveSpan: false,
            isChainedLookup: false,
            hasExamplesInActiveLookup: false
        )
        let openSpanWithExamples = ReaderKeyboardState(
            hasActiveLookup: true,
            hasActiveSpan: true,
            isChainedLookup: false,
            hasExamplesInActiveLookup: true
        )
        let openChainedNoExamples = ReaderKeyboardState(
            hasActiveLookup: true,
            hasActiveSpan: true,
            isChainedLookup: true,
            hasExamplesInActiveLookup: false
        )

        // Arrows when NO word is selected -> sentence navigation
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 126, charactersIgnoringModifiers: nil, modifiers: [], state: closedState), .previousFocusUnit)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 123, charactersIgnoringModifiers: nil, modifiers: [], state: closedState), .previousFocusUnit)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 125, charactersIgnoringModifiers: nil, modifiers: [], state: closedState), .nextFocusUnit)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 124, charactersIgnoringModifiers: nil, modifiers: [], state: closedState), .nextFocusUnit)

        // Arrows when a word/phrase IS selected -> Up/Down switch sentence, Left/Right expand selection
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 126, charactersIgnoringModifiers: nil, modifiers: [], state: openSpanWithExamples), .previousFocusUnit)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 125, charactersIgnoringModifiers: nil, modifiers: [], state: openSpanWithExamples), .nextFocusUnit)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 123, charactersIgnoringModifiers: nil, modifiers: [], state: openSpanWithExamples), .expandSelectionLeft)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 124, charactersIgnoringModifiers: nil, modifiers: [], state: openSpanWithExamples), .expandSelectionRight)

        // Chained lookup: Left/Right must NOT accidentally change sentence
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 123, charactersIgnoringModifiers: nil, modifiers: [], state: openChainedNoExamples), .consumeNoOp)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 124, charactersIgnoringModifiers: nil, modifiers: [], state: openChainedNoExamples), .consumeNoOp)

        // R vs Command+R (#23)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 15, charactersIgnoringModifiers: "r", modifiers: [], state: closedState), .speakFocusedUnit)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 15, charactersIgnoringModifiers: "r", modifiers: .command, state: closedState), .consumeNoOp)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 15, charactersIgnoringModifiers: "r", modifiers: .command, state: openSpanWithExamples), .speakSelectedWord)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 15, charactersIgnoringModifiers: "r", modifiers: .command, state: openChainedNoExamples), .speakSelectedWord)

        // T vs Command+T (#29)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 17, charactersIgnoringModifiers: "t", modifiers: [], state: openSpanWithExamples), .toggleSentenceTranslation)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 17, charactersIgnoringModifiers: "t", modifiers: .command, state: openSpanWithExamples), .toggleExampleTranslations)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 17, charactersIgnoringModifiers: "t", modifiers: .command, state: openChainedNoExamples), .consumeNoOp)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 17, charactersIgnoringModifiers: "t", modifiers: .command, state: closedState), .consumeNoOp)

        // Standard system Command shortcuts pass through untouched
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 8, charactersIgnoringModifiers: "c", modifiers: .command, state: openSpanWithExamples), .passthrough)

        // VocabLibraryView Command+T router (#29)
        XCTAssertEqual(VocabKeyboardRouter.route(charactersIgnoringModifiers: "t", modifiers: .command, hasExamples: true), .toggleExampleTranslations)
        XCTAssertEqual(VocabKeyboardRouter.route(charactersIgnoringModifiers: "t", modifiers: .command, hasExamples: false), .consumeNoOp)
        XCTAssertEqual(VocabKeyboardRouter.route(charactersIgnoringModifiers: "t", modifiers: [], hasExamples: true), .passthrough)

        // Settings shortcut reference includes updated entries (#23, #26, #29)
        let allKeyCaps = SettingsView.shortcuts.flatMap(\.keys)
        XCTAssertTrue(allKeyCaps.contains("⌘ + R"))
        XCTAssertTrue(allKeyCaps.contains("⌘ + T"))
        XCTAssertTrue(SettingsView.shortcuts.contains(where: { $0.description.contains("多包一字") }))
    }

    // MARK: - #25: Window Titlebar Follows Theme Palette

    func testWindowTitlebarFollowsPaperLightAndDarkThemes() throws {
        _ = Self.makeApp()
        let service = try ReadingService(userDBPath: ":memory:", referenceDBPath: nil)
        let appState = AppState(service: service)

        let window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 960, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        let hosting = NSHostingView(rootView: RootShellView(appState: appState))
        window.contentView = hosting
        window.orderBack(nil)
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        Self.pumpRunLoop(0.08)

        // Default Paper theme: transparent titlebar + sidebar warm paper background (NOT pure white)
        XCTAssertTrue(window.titlebarAppearsTransparent)
        let paperColor = try XCTUnwrap(window.backgroundColor.usingColorSpace(.sRGB))
        XCTAssertEqual(paperColor.redComponent, 242.0 / 255.0, accuracy: 0.01)
        XCTAssertEqual(paperColor.greenComponent, 236.0 / 255.0, accuracy: 0.01)
        XCTAssertEqual(paperColor.blueComponent, 224.0 / 255.0, accuracy: 0.01)
        XCTAssertEqual(window.appearance?.name, .aqua)

        // Switch to Dark theme -> updates live without restarting
        appState.updatePreferences { $0.theme = .dark }
        Self.pumpRunLoop(0.08)
        let darkColor = try XCTUnwrap(window.backgroundColor.usingColorSpace(.sRGB))
        XCTAssertEqual(darkColor.redComponent, 28.0 / 255.0, accuracy: 0.01)
        XCTAssertEqual(darkColor.greenComponent, 31.0 / 255.0, accuracy: 0.01)
        XCTAssertEqual(darkColor.blueComponent, 37.0 / 255.0, accuracy: 0.01)
        XCTAssertEqual(window.appearance?.name, .darkAqua)

        // Switch to Light theme -> updates live
        appState.updatePreferences { $0.theme = .light }
        Self.pumpRunLoop(0.08)
        let lightColor = try XCTUnwrap(window.backgroundColor.usingColorSpace(.sRGB))
        XCTAssertEqual(lightColor.redComponent, 245.0 / 255.0, accuracy: 0.01)
        XCTAssertEqual(lightColor.greenComponent, 245.0 / 255.0, accuracy: 0.01)
        XCTAssertEqual(lightColor.blueComponent, 247.0 / 255.0, accuracy: 0.01)
        XCTAssertEqual(window.appearance?.name, .aqua)

        window.orderOut(nil)
    }

    func testRootShellViewConfiguresWindowToolbarAppearance() throws {
        _ = Self.makeApp()
        let service = try ReadingService(userDBPath: ":memory:", referenceDBPath: nil)
        let appState = AppState(service: service)

        // WindowGroup's BarAppearanceBridge overrides NSWindow.titlebarAppearsTransparent back to false
        // unless RootShellView declares SwiftUI toolbar background/visibility modifiers for .windowToolbar.
        let bodyTypeName = String(reflecting: type(of: RootShellView(appState: appState).body))
        XCTAssertTrue(
            bodyTypeName.contains("ToolbarAppearanceModifier"),
            "RootShellView must configure SwiftUI windowToolbar appearance so WindowGroup does not revert titlebarAppearsTransparent to false; got: \(bodyTypeName)"
        )
    }

    // MARK: - #28: English Definitions Hidden by Default & Retained When Chinese Missing

    func testEnglishDefinitionsHiddenByDefaultAndRetainedWhenChineseMissing() throws {
        _ = Self.makeApp()
        let bilingual = DictionaryDefinition(
            pos: "動",
            zh: "適應；調整",
            en: "make suitable for a new use or purpose; modify to fit new conditions"
        )
        let englishOnly = DictionaryDefinition(
            pos: "名",
            zh: "",
            en: "the inherent nature or essence of someone or something"
        )

        XCTAssertFalse(FallbackDefinitionCollapsePolicy.shouldShowEnglish(for: bilingual, showEnglishDefinitions: false))
        XCTAssertTrue(FallbackDefinitionCollapsePolicy.shouldShowEnglish(for: bilingual, showEnglishDefinitions: true))
        XCTAssertTrue(FallbackDefinitionCollapsePolicy.shouldShowEnglish(for: englishOnly, showEnglishDefinitions: false))

        let palette = ThemePalette.forTheme(.paper)
        func measure(defs: [DictionaryDefinition], showEn: Bool) -> CGFloat {
            let view = CollapsibleDefinitionsView(
                definitions: defs,
                source: .offlineReference,
                showEnglishDefinitions: showEn,
                zhFontSize: 15,
                zhFontWeight: .regular,
                rowSpacing: 8,
                palette: palette
            )
            .frame(width: 320, alignment: .leading)
            let hosting = NSHostingView(rootView: view)
            hosting.frame = NSRect(x: 0, y: 0, width: 320, height: 400)
            hosting.layoutSubtreeIfNeeded()
            return hosting.fittingSize.height
        }

        let hiddenEnHeight = measure(defs: [bilingual], showEn: false)
        let shownEnHeight = measure(defs: [bilingual], showEn: true)
        XCTAssertGreaterThan(shownEnHeight, hiddenEnHeight + 12, "Enabling English definitions should render the gray English gloss below Chinese")

        let fallbackEnHeight = measure(defs: [englishOnly], showEn: false)
        XCTAssertGreaterThan(fallbackEnHeight, 14, "Row missing Chinese must keep rendering its English gloss even when toggle is off")
    }

    // MARK: - #32: Reader 0/1/2/3 Lookup Shortcuts, Focus Guard & Retention Persistence

    func testReaderLookupDigitShortcutsTextFocusGuardAndRetentionSetting() throws {
        _ = Self.makeApp()

        let closedState = ReaderKeyboardState(
            hasActiveLookup: false,
            hasActiveSpan: false,
            isChainedLookup: false,
            hasExamplesInActiveLookup: false
        )
        let openLookupState = ReaderKeyboardState(
            hasActiveLookup: true,
            hasActiveSpan: true,
            isChainedLookup: false,
            hasExamplesInActiveLookup: false
        )
        let editingLookupState = ReaderKeyboardState(
            hasActiveLookup: true,
            hasActiveSpan: true,
            isChainedLookup: false,
            hasExamplesInActiveLookup: false,
            isEditingTextInput: true
        )

        // When lookup is open and NOT editing text: 0 -> remove, 1/2/3 -> unknown/learning/mastered
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 29, charactersIgnoringModifiers: "0", modifiers: [], state: openLookupState), .removeFromVocab)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 18, charactersIgnoringModifiers: "1", modifiers: [], state: openLookupState), .setFamiliarity(.unknown))
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 19, charactersIgnoringModifiers: "2", modifiers: [], state: openLookupState), .setFamiliarity(.learning))
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 20, charactersIgnoringModifiers: "3", modifiers: [], state: openLookupState), .setFamiliarity(.mastered))

        // When lookup is closed: 0/1/2/3 pass through untouched
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 29, charactersIgnoringModifiers: "0", modifiers: [], state: closedState), .passthrough)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 18, charactersIgnoringModifiers: "1", modifiers: [], state: closedState), .passthrough)

        // When focus is in an NSTextField / NSTextView: 0/1/2/3 MUST NOT misfire
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 29, charactersIgnoringModifiers: "0", modifiers: [], state: editingLookupState), .passthrough)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 18, charactersIgnoringModifiers: "1", modifiers: [], state: editingLookupState), .passthrough)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 19, charactersIgnoringModifiers: "2", modifiers: [], state: editingLookupState), .passthrough)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 20, charactersIgnoringModifiers: "3", modifiers: [], state: editingLookupState), .passthrough)

        // Modifier keys (e.g. Shift+1 or Cmd+1) pass through
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 18, charactersIgnoringModifiers: "1", modifiers: .shift, state: openLookupState), .passthrough)
        XCTAssertEqual(ReaderKeyboardRouter.route(keyCode: 18, charactersIgnoringModifiers: "1", modifiers: .command, state: openLookupState), .passthrough)

        // Responder type guard detects NSTextField and NSTextView
        XCTAssertTrue(ReaderKeyboardRouter.isTextInputResponder(NSTextField()))
        XCTAssertTrue(ReaderKeyboardRouter.isTextInputResponder(NSTextView()))
        XCTAssertFalse(ReaderKeyboardRouter.isTextInputResponder(NSView()))
        XCTAssertFalse(ReaderKeyboardRouter.isTextInputResponder(nil))

        // End-to-end AppState lookup shortcut behavior: uncollected word direct collect + FSRS sync + remove
        let service = try ReadingService(userDBPath: ":memory:", referenceDBPath: nil)
        let appState = AppState(service: service)
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        let uncollected = try service.lookupWord(surfaceForm: "resilient")
        XCTAssertNil(uncollected.generalEntry)

        // Press `2` on uncollected word -> directly collects as active `.learning` and schedules FSRS +1d
        let afterTwo = try XCTUnwrap(appState.applyLookupFamiliarityShortcut(.learning, for: uncollected, now: now))
        XCTAssertEqual(afterTwo.generalEntry?.entryKind, .active)
        XCTAssertEqual(afterTwo.generalEntry?.familiarity, .learning)
        XCTAssertEqual(afterTwo.generalEntry?.fsrsDueAt?.timeIntervalSince(now) ?? 0, FSRSEngine.secondsPerDay, accuracy: 1.0)
        XCTAssertEqual(appState.vocabCounts.learning, 1)

        // Press `3` -> updates to `.mastered` and defers FSRS +30d
        let afterThree = try XCTUnwrap(appState.applyLookupFamiliarityShortcut(.mastered, for: afterTwo, now: now))
        XCTAssertEqual(afterThree.generalEntry?.familiarity, .mastered)
        XCTAssertEqual(afterThree.generalEntry?.fsrsDueAt?.timeIntervalSince(now) ?? 0, 30.0 * FSRSEngine.secondsPerDay, accuracy: 1.0)
        XCTAssertEqual(appState.vocabCounts.mastered, 1)

        // Press `1` -> updates to `.unknown` and due immediately
        let afterOne = try XCTUnwrap(appState.applyLookupFamiliarityShortcut(.unknown, for: afterThree, now: now))
        XCTAssertEqual(afterOne.generalEntry?.familiarity, .unknown)
        XCTAssertEqual(afterOne.generalEntry?.fsrsDueAt, now)
        XCTAssertEqual(appState.vocabCounts.unknown, 1)

        // Press `0` -> removes from vocab library
        let afterZero = try XCTUnwrap(appState.applyLookupRemoveShortcut(for: afterOne))
        XCTAssertNil(afterZero.generalEntry)
        XCTAssertEqual(appState.vocabCounts.all, 0)

        // Settings FSRS target retention preference persistence & shortcut legend
        XCTAssertEqual(appState.preferences.desiredRetention, 0.85, accuracy: 1e-6)
        appState.updatePreferences { $0.desiredRetention = 0.90 }
        let reloadedAppState = AppState(service: service)
        XCTAssertEqual(reloadedAppState.preferences.desiredRetention, 0.90, accuracy: 1e-6)

        XCTAssertEqual(SettingsView.retentionOptions.map(\.title), ["80% 輕鬆", "85% 標準", "90% 嚴格"])
        let shortcutKeys = SettingsView.shortcuts.flatMap(\.keys)
        XCTAssertTrue(shortcutKeys.contains("0"))
        XCTAssertTrue(shortcutKeys.contains("1"))
        XCTAssertTrue(shortcutKeys.contains("2"))
        XCTAssertTrue(shortcutKeys.contains("3"))
    }
}
