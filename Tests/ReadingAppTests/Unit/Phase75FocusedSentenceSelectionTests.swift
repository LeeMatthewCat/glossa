import AppKit
import CoreGraphics
import SwiftUI
import XCTest
@testable import ReadingApp
import ReadingCore

final class Phase75FocusedSentenceSelectionTests: XCTestCase {
    // MARK: - Helpers

    /// Builds horizontal single-line piece rects with a small inter-token gap.
    private func sampleSingleLineRects(count: Int, pieceWidth: CGFloat = 50, gap: CGFloat = 8, height: CGFloat = 24) -> [Int: CGRect] {
        var rects: [Int: CGRect] = [:]
        for i in 0..<count {
            let x = CGFloat(i) * (pieceWidth + gap)
            rects[i] = CGRect(x: x, y: 0, width: pieceWidth, height: height)
        }
        return rects
    }

    // MARK: - Short Click vs Drag Threshold Tests

    func testShortTapResolvesToWordLookupWithoutActivatingSelection() {
        var coordinator = FocusedSentenceSelectionCoordinator()
        let rects = sampleSingleLineRects(count: 6)
        let start = CGPoint(x: rects[2]!.midX, y: rects[2]!.midY)
        let slightMove = CGPoint(x: start.x + 3.0, y: start.y + 1.0) // < 6pt threshold, same piece

        coordinator.beginPointerDown(at: start, unitIndex: 0, pieceRects: rects)
        let during = coordinator.updatePointerDrag(to: slightMove, pieceRects: rects)
        XCTAssertNil(during)
        XCTAssertFalse(coordinator.isDraggingSelection)

        let resolution = coordinator.endPointer(at: slightMove, pieceRects: rects)
        XCTAssertEqual(resolution, .shortTap(pieceIndex: 2))
        XCTAssertNil(coordinator.selectedRange)
        XCTAssertFalse(coordinator.hasSelection)
    }

    func testPressAndDragForwardAcrossMultipleWordsResolvesToNormalizedRange() {
        var coordinator = FocusedSentenceSelectionCoordinator()
        let rects = sampleSingleLineRects(count: 8)
        let start = CGPoint(x: rects[2]!.midX, y: rects[2]!.midY)
        let midGap = CGPoint(x: rects[3]!.maxX + 4, y: rects[3]!.midY) // in gap between 3 and 4
        let end = CGPoint(x: rects[5]!.midX, y: rects[5]!.midY)

        coordinator.beginPointerDown(at: start, unitIndex: 0, pieceRects: rects)
        let midRange = coordinator.updatePointerDrag(to: midGap, pieceRects: rects)
        XCTAssertNotNil(midRange)
        XCTAssertTrue(coordinator.isDraggingSelection)

        let dragRange = coordinator.updatePointerDrag(to: end, pieceRects: rects)
        XCTAssertEqual(dragRange, FocusedSentenceSelectionRange(lowerBound: 2, upperBound: 5))

        let resolution = coordinator.endPointer(at: end, pieceRects: rects)
        XCTAssertEqual(resolution, .dragSelection(FocusedSentenceSelectionRange(lowerBound: 2, upperBound: 5)))
        // Selection highlight is retained after mouse up.
        XCTAssertEqual(coordinator.selectedRange, FocusedSentenceSelectionRange(lowerBound: 2, upperBound: 5))
        XCTAssertTrue(coordinator.hasSelection)
    }

    func testPressAndDragBackwardAcrossMultipleWordsNormalizesRange() {
        var coordinator = FocusedSentenceSelectionCoordinator()
        let rects = sampleSingleLineRects(count: 8)
        let start = CGPoint(x: rects[5]!.midX, y: rects[5]!.midY)
        let end = CGPoint(x: rects[2]!.midX, y: rects[2]!.midY)

        coordinator.beginPointerDown(at: start, unitIndex: 0, pieceRects: rects)
        let updated = coordinator.updatePointerDrag(to: end, pieceRects: rects)
        XCTAssertEqual(updated, FocusedSentenceSelectionRange(lowerBound: 2, upperBound: 5))

        let resolution = coordinator.endPointer(at: end, pieceRects: rects)
        XCTAssertEqual(resolution, .dragSelection(FocusedSentenceSelectionRange(lowerBound: 2, upperBound: 5)))
        XCTAssertEqual(coordinator.selectedRange, FocusedSentenceSelectionRange(lowerBound: 2, upperBound: 5))
    }

    func testDraggingPastThresholdWithinSingleLongWordEntersSelectionCleanly() {
        var coordinator = FocusedSentenceSelectionCoordinator()
        let rects: [Int: CGRect] = [
            0: CGRect(x: 0, y: 0, width: 180, height: 26),
            1: CGRect(x: 188, y: 0, width: 60, height: 26)
        ]
        let start = CGPoint(x: 20, y: 13)
        let end = CGPoint(x: 20 + FocusedSentenceSelectionCoordinator.dragDistanceThreshold + 4, y: 13)

        coordinator.beginPointerDown(at: start, unitIndex: 1, pieceRects: rects)
        let updated = coordinator.updatePointerDrag(to: end, pieceRects: rects)
        XCTAssertEqual(updated, FocusedSentenceSelectionRange(lowerBound: 0, upperBound: 0))
        XCTAssertTrue(coordinator.isDraggingSelection)

        let resolution = coordinator.endPointer(at: end, pieceRects: rects)
        XCTAssertEqual(resolution, .dragSelection(FocusedSentenceSelectionRange(lowerBound: 0, upperBound: 0)))
    }

    func testClearSelectionAndBlankAreaClickResetState() {
        var coordinator = FocusedSentenceSelectionCoordinator()
        let rects = sampleSingleLineRects(count: 4)

        coordinator.beginPointerDown(at: CGPoint(x: rects[0]!.midX, y: rects[0]!.midY), unitIndex: 0, pieceRects: rects)
        coordinator.updatePointerDrag(to: CGPoint(x: rects[2]!.midX, y: rects[2]!.midY), pieceRects: rects)
        _ = coordinator.endPointer(at: CGPoint(x: rects[2]!.midX, y: rects[2]!.midY), pieceRects: rects)
        XCTAssertTrue(coordinator.hasSelection)

        // Clicking blank space outside all rects clears selection.
        let blankPoint = CGPoint(x: 500, y: 120)
        coordinator.beginPointerDown(at: blankPoint, unitIndex: 0, pieceRects: rects)
        let res = coordinator.endPointer(at: blankPoint, pieceRects: rects)
        XCTAssertEqual(res, .cleared)
        XCTAssertNil(coordinator.selectedRange)

        // Establish selection again, then clear explicitly (e.g. Esc).
        coordinator.beginPointerDown(at: CGPoint(x: rects[1]!.midX, y: rects[1]!.midY), unitIndex: 0, pieceRects: rects)
        coordinator.updatePointerDrag(to: CGPoint(x: rects[3]!.midX, y: rects[3]!.midY), pieceRects: rects)
        _ = coordinator.endPointer(at: CGPoint(x: rects[3]!.midX, y: rects[3]!.midY), pieceRects: rects)
        XCTAssertTrue(coordinator.hasSelection)

        coordinator.clearSelection()
        XCTAssertNil(coordinator.selectedRange)
        XCTAssertNil(coordinator.anchorPieceIndex)
        XCTAssertNil(coordinator.anchorPoint)
        XCTAssertFalse(coordinator.isDraggingSelection)
        XCTAssertNil(coordinator.activeUnitIndex)
    }

    func testMultiLineDragSnapsAcrossWrappedLinesWithoutDropping() {
        var coordinator = FocusedSentenceSelectionCoordinator()
        // Line 1: pieces 0, 1, 2 at y = 0..24
        // Line 2: pieces 3, 4 at y = 34..58
        let rects: [Int: CGRect] = [
            0: CGRect(x: 0, y: 0, width: 60, height: 24),
            1: CGRect(x: 68, y: 0, width: 70, height: 24),
            2: CGRect(x: 146, y: 0, width: 60, height: 24),
            3: CGRect(x: 0, y: 34, width: 80, height: 24),
            4: CGRect(x: 88, y: 34, width: 60, height: 24)
        ]

        // Start on piece 1 (line 1), drag to blank right margin of line 2 (past piece 4).
        let start = CGPoint(x: 90, y: 12)
        let line2TrailingBlank = CGPoint(x: 240, y: 46)
        coordinator.beginPointerDown(at: start, unitIndex: 0, pieceRects: rects)
        let updated = coordinator.updatePointerDrag(to: line2TrailingBlank, pieceRects: rects)
        XCTAssertEqual(updated, FocusedSentenceSelectionRange(lowerBound: 1, upperBound: 4))

        let res = coordinator.endPointer(at: line2TrailingBlank, pieceRects: rects)
        XCTAssertEqual(res, .dragSelection(FocusedSentenceSelectionRange(lowerBound: 1, upperBound: 4)))
    }

    // MARK: - Exact & Fallback Text Reconstruction Tests

    func testExactTextReconstructionPreservesSpacesPunctuationHyphensApostrophesAndQuotes() {
        let sentence = "It's a well-known (and \"fast\") rule, isn't it?"
        let tokens = WordTokenizer.tokenize(sentence)
        let unit = FocusUnit(index: 0, text: sentence, isTitle: false, paragraphIndex: 0)
        let clusters = RichTokenCluster.build(from: unit.runs, tokens: tokens)
        let pieces = RichTokenCluster.dragPieces(from: clusters)

        XCTAssertFalse(pieces.isEmpty)

        // Full sentence selection reproduces original text 100% faithfully.
        let fullRange = FocusedSentenceSelectionRange(lowerBound: 0, upperBound: pieces.count - 1)
        let fullExtracted = FocusedSentenceSelectionCoordinator.extractSelectedText(
            sentenceText: sentence,
            pieces: pieces,
            range: fullRange
        )
        XCTAssertEqual(fullExtracted, sentence)

        // Sub-range from "well-known" through "rule,"
        guard let startIdx = pieces.first(where: { $0.text.contains("well") })?.pieceIndex,
              let commaIdx = pieces.first(where: { $0.text == "," })?.pieceIndex else {
            XCTFail("Expected pieces for 'well-known' and ',' in tokenized sentence")
            return
        }
        let subRange = FocusedSentenceSelectionRange(lowerBound: startIdx, upperBound: commaIdx)
        let subExtracted = FocusedSentenceSelectionCoordinator.extractSelectedText(
            sentenceText: sentence,
            pieces: pieces,
            range: subRange
        )
        XCTAssertEqual(subExtracted, "well-known (and \"fast\") rule,")
    }

    func testExactTextReconstructionWorksWithRichInlineRuns() {
        let markdown = "Use **bold text** and `swift test` with [Glossa docs](https://example.com)."
        let runs = InlineParser.parse(markdown)
        let plainText = runs.map(\.text).joined()
        let unit = FocusUnit(index: 0, text: plainText, isTitle: false, paragraphIndex: 0, runs: runs)
        let tokens = WordTokenizer.tokenize(plainText, lookupExempt: unit.lookupExemptRanges)
        let clusters = RichTokenCluster.build(from: runs, tokens: tokens)
        let pieces = RichTokenCluster.dragPieces(from: clusters)

        XCTAssertFalse(pieces.isEmpty)
        let fullRange = FocusedSentenceSelectionRange(lowerBound: 0, upperBound: pieces.count - 1)
        let extracted = FocusedSentenceSelectionCoordinator.extractSelectedText(
            sentenceText: plainText,
            pieces: pieces,
            range: fullRange
        )
        XCTAssertEqual(extracted, plainText)
    }

    func testFallbackReconstructionHandlesPunctuationAndParenthesesCleanly() {
        let pieces: [FocusedSentenceDragPiece] = [
            FocusedSentenceDragPiece(pieceIndex: 0, text: "Hello", sourceUTF16Range: nil, tokenIndex: 0, isWord: true),
            FocusedSentenceDragPiece(pieceIndex: 1, text: ",", sourceUTF16Range: nil, tokenIndex: nil, isWord: false),
            FocusedSentenceDragPiece(pieceIndex: 2, text: "(", sourceUTF16Range: nil, tokenIndex: nil, isWord: false),
            FocusedSentenceDragPiece(pieceIndex: 3, text: "world", sourceUTF16Range: nil, tokenIndex: 2, isWord: true),
            FocusedSentenceDragPiece(pieceIndex: 4, text: ")", sourceUTF16Range: nil, tokenIndex: nil, isWord: false),
            FocusedSentenceDragPiece(pieceIndex: 5, text: "!", sourceUTF16Range: nil, tokenIndex: nil, isWord: false)
        ]

        let range = FocusedSentenceSelectionRange(lowerBound: 0, upperBound: 5)
        let reconstructed = FocusedSentenceSelectionCoordinator.extractSelectedText(
            sentenceText: "",
            pieces: pieces,
            range: range
        )
        XCTAssertEqual(reconstructed, "Hello, (world)!")

        XCTAssertEqual(
            FocusedSentenceSelectionCoordinator.copyText(for: range, sentenceText: "", pieces: pieces),
            "Hello, (world)!"
        )
        XCTAssertNil(FocusedSentenceSelectionCoordinator.copyText(for: nil, sentenceText: "", pieces: pieces))
        XCTAssertEqual(FocusedSentenceSelectionCoordinator.copySentenceText("  Hello world. \n"), "Hello world.")
    }

    // MARK: - ReaderKeyboardRouter Cmd+C Routing Tests

    func testCmdCRoutesToCopyFocusedSelectionOnlyWhenDragSelectionActive() {
        let withSelection = ReaderKeyboardState(
            hasActiveLookup: false,
            hasActiveSpan: false,
            isChainedLookup: false,
            hasExamplesInActiveLookup: false,
            isEditingTextInput: false,
            hasFocusedDragSelection: true
        )
        let withoutSelection = ReaderKeyboardState(
            hasActiveLookup: true,
            hasActiveSpan: true,
            isChainedLookup: false,
            hasExamplesInActiveLookup: true,
            isEditingTextInput: false,
            hasFocusedDragSelection: false
        )
        let editingTextWithSelection = ReaderKeyboardState(
            hasActiveLookup: false,
            hasActiveSpan: false,
            isChainedLookup: false,
            hasExamplesInActiveLookup: false,
            isEditingTextInput: true,
            hasFocusedDragSelection: true
        )

        XCTAssertEqual(
            ReaderKeyboardRouter.route(keyCode: 8, charactersIgnoringModifiers: "c", modifiers: .command, state: withSelection),
            .copyFocusedSelection
        )
        XCTAssertEqual(
            ReaderKeyboardRouter.route(keyCode: 8, charactersIgnoringModifiers: "c", modifiers: .command, state: withoutSelection),
            .passthrough
        )
        XCTAssertEqual(
            ReaderKeyboardRouter.route(keyCode: 8, charactersIgnoringModifiers: "c", modifiers: .command, state: editingTextWithSelection),
            .passthrough
        )
    }

    // MARK: - #190: Pointer Monitor Mask & Smooth Collapse Drawer Continuity

    @MainActor
    func testReaderPointerMonitorExcludesMouseMoved() {
        let mask = FocusedReaderView.pointerMonitorEventMask
        XCTAssertTrue(mask.contains(.rightMouseDown))
        XCTAssertTrue(mask.contains(.leftMouseDown))
        XCTAssertFalse(
            mask.contains(.mouseMoved),
            "FocusedReaderView must not keep a permanent window-wide .mouseMoved monitor"
        )
    }

    func testCollapsibleDrawerCollapseContinuityPreservesClippedHeightUntilZero() {
        // When CollapsibleDrawer stays mounted and animates progress 1.0 -> 0.0,
        // containerHeight shrinks smoothly from naturalHeight to 0 with monotonic steps.
        let naturalHeight: CGFloat = 180
        let samples: [CGFloat] = [1.0, 0.75, 0.5, 0.25, 0.05, 0.0]
        let heights = samples.map { progress in
            CollapsibleDrawerMetrics.evaluate(
                progress: progress,
                naturalHeight: naturalHeight,
                driftDistance: 4,
                reduceMotion: false
            ).containerHeight
        }
        XCTAssertEqual(heights.first, naturalHeight)
        XCTAssertEqual(heights.last, 0)
        for pair in zip(heights, heights.dropFirst()) {
            XCTAssertGreaterThan(pair.0, pair.1, "Collapse height must decrease strictly monotonically without jumping")
        }
    }

    // MARK: - #191: Lookup Tray English Example Scheme 2 Drag Selection & Copy Menu

    func testLookupExampleTokenClusterExactDragSelectionAndPieceLookup() {
        let example = "She couldn't adapt quickly to the city's fast-paced (and noisy) rhythm."
        let tokens = WordTokenizer.tokenize(example)
        let clusters = TokenCluster.build(from: tokens)
        let pieces = TokenCluster.dragPieces(from: clusters)

        XCTAssertFalse(pieces.isEmpty)

        // Full example drag selection reconstructs the exact original string
        let fullRange = FocusedSentenceSelectionRange(lowerBound: 0, upperBound: pieces.count - 1)
        XCTAssertEqual(
            FocusedSentenceSelectionCoordinator.copyText(for: fullRange, sentenceText: example, pieces: pieces),
            example
        )

        // Partial drag selection across words, apostrophe, hyphenated word, and parentheses
        guard let startIdx = pieces.first(where: { $0.text == "adapt" })?.pieceIndex,
              let endIdx = pieces.first(where: { $0.text == ")" })?.pieceIndex else {
            XCTFail("Expected pieces for 'adapt' and ')' in tokenized example")
            return
        }
        let partialRange = FocusedSentenceSelectionRange(lowerBound: startIdx, upperBound: endIdx)
        XCTAssertEqual(
            FocusedSentenceSelectionCoordinator.copyText(for: partialRange, sentenceText: example, pieces: pieces),
            "adapt quickly to the city's fast-paced (and noisy)"
        )

        // Short-tap resolution maps pieceIndex back to the clickable word token for chained lookup
        if case .word(let tappedToken)? = TokenCluster.piece(at: startIdx, in: clusters) {
            XCTAssertEqual(tappedToken.text, "adapt")
        } else {
            XCTFail("Expected .word token at 'adapt' pieceIndex")
        }
    }

    func testLookupExampleDragStateBoxSubdividesMultiPieceClusterRects() {
        let example = "(adapt),"
        let tokens = WordTokenizer.tokenize(example)
        let clusters = TokenCluster.build(from: tokens)
        XCTAssertEqual(clusters.count, 1, "Attached leading/trailing punctuation stays in one cluster")

        let dragBox = TokenSentenceDragStateBox()
        dragBox.clusterRectBox.rects = [CGRect(x: 10, y: 20, width: 80, height: 22)]

        let pieceRects = dragBox.resolvePieceRects(clusters: clusters)
        XCTAssertEqual(pieceRects.count, clusters[0].pieces.count)

        let totalWidth = pieceRects.values.reduce(CGFloat(0)) { $0 + $1.width }
        XCTAssertEqual(totalWidth, 80, accuracy: 0.01)

        // Coordinator resolves short tap vs drag on the example sentence
        let pieces = TokenCluster.dragPieces(from: clusters)
        guard let wordPiece = pieces.first(where: { $0.text == "adapt" }),
              let wordRect = pieceRects[wordPiece.pieceIndex] else {
            XCTFail("Missing rect for word piece")
            return
        }
        let center = CGPoint(x: wordRect.midX, y: wordRect.midY)
        dragBox.coordinator.beginPointerDown(at: center, unitIndex: 0, pieceRects: pieceRects)
        let tapResult = dragBox.coordinator.endPointer(at: CGPoint(x: center.x + 2, y: center.y), pieceRects: pieceRects)
        XCTAssertEqual(tapResult, .shortTap(pieceIndex: wordPiece.pieceIndex))

        dragBox.coordinator.beginPointerDown(at: CGPoint(x: 12, y: 31), unitIndex: 0, pieceRects: pieceRects)
        let dragRange = dragBox.coordinator.updatePointerDrag(to: CGPoint(x: 88, y: 31), pieceRects: pieceRects)
        XCTAssertNotNil(dragRange)
        let dragResult = dragBox.coordinator.endPointer(at: CGPoint(x: 88, y: 31), pieceRects: pieceRects)
        XCTAssertEqual(dragResult, .dragSelection(FocusedSentenceSelectionRange(lowerBound: 0, upperBound: pieces.count - 1)))
    }

    @MainActor
    func testSentenceCopyMenuEntriesIncludeSelectedOptionOnlyWhenRangeActive() {
        var copiedSelected: String?
        var copiedFull: String?

        let withoutSelection = FocusedReaderView.sentenceCopyMenuEntries(
            selectedText: nil,
            fullSentence: "Adapt quickly.",
            onCopySelected: { copiedSelected = $0 },
            onCopySentence: { copiedFull = $0 }
        )
        let itemsWithout = withoutSelection.compactMap { entry -> GlossaMenuItem? in
            if case .item(let item) = entry { return item }
            return nil
        }
        XCTAssertEqual(itemsWithout.map(\.title), ["複製此句"])
        itemsWithout[0].action()
        XCTAssertEqual(copiedFull, "Adapt quickly.")

        let withSelection = FocusedReaderView.sentenceCopyMenuEntries(
            selectedText: "Adapt",
            fullSentence: "Adapt quickly.",
            onCopySelected: { copiedSelected = $0 },
            onCopySentence: { copiedFull = $0 }
        )
        let itemsWith = withSelection.compactMap { entry -> GlossaMenuItem? in
            if case .item(let item) = entry { return item }
            return nil
        }
        XCTAssertEqual(itemsWith.map(\.title), ["複製所選文字", "複製此句"])
        XCTAssertEqual(itemsWith[0].shortcutHint, "⌘C")
        itemsWith[0].action()
        XCTAssertEqual(copiedSelected, "Adapt")
    }

    @MainActor
    func testInteractiveExampleTokensViewRendersWithDragSelectionAcrossAllThemes() {
        let example = "Plants adapt quickly to dry climates."
        let tokens = WordTokenizer.tokenize(example)
        let clusters = TokenCluster.build(from: tokens)
        let range = FocusedSentenceSelectionRange(lowerBound: 1, upperBound: 3)

        for theme in AppTheme.allCases {
            let palette = ThemePalette.forTheme(theme)
            let view = InteractiveSentenceTokensView(
                clusters: clusters,
                sentenceText: example,
                unitIndex: 0,
                highlightStyles: [:],
                selectedTokenIds: [],
                accentHighlightTokenIds: [tokens[2].id],
                isDragSelectEnabled: true,
                dragSelectionRange: range,
                onDragSelectionChanged: { _ in },
                onHoverSentenceChanged: { _ in },
                fontSize: 14,
                fontWeight: .regular,
                isSerif: false,
                palette: palette,
                onTapWord: { _ in }
            )
            let host = NSHostingView(rootView: view)
            XCTAssertGreaterThan(host.fittingSize.width, 80, "\(theme.rawValue): example view width")
            XCTAssertGreaterThan(host.fittingSize.height, 14, "\(theme.rawValue): example view height")
        }
    }

    // MARK: - #194: Shared Drag Selection Deduplication, Anti-Chained-Tap & Example Render Cache

    func testSharedDragSelectionDeduplicatesIntraPieceMotionAndBlocksTapOnLoopBack() {
        let sentence = "Plants adapt quickly."
        let tokens = WordTokenizer.tokenize(sentence)
        let clusters = TokenCluster.build(from: tokens)
        let dragBox = TokenDragSelectionBox()
        dragBox.clusterRectBox.rects = [
            CGRect(x: 0, y: 0, width: 60, height: 22),
            CGRect(x: 68, y: 0, width: 55, height: 22),
            CGRect(x: 131, y: 0, width: 70, height: 22)
        ]

        var reportedRanges: [FocusedSentenceSelectionRange?] = []
        var shortTappedPieces: [Int] = []
        var currentRange: FocusedSentenceSelectionRange? = nil

        let start = CGPoint(x: 10, y: 11)
        // Multiple micro-moves within the same second word should emit only once per range change
        dragBox.handleDragChanged(
            startLocation: start,
            location: CGPoint(x: 80, y: 11),
            unitIndex: 0,
            clusters: clusters,
            currentSelectionRange: currentRange,
            onSelectionChanged: { range in
                reportedRanges.append(range)
                currentRange = range
            }
        )
        dragBox.handleDragChanged(
            startLocation: start,
            location: CGPoint(x: 85, y: 11),
            unitIndex: 0,
            clusters: clusters,
            currentSelectionRange: currentRange,
            onSelectionChanged: { range in
                reportedRanges.append(range)
                currentRange = range
            }
        )
        dragBox.handleDragChanged(
            startLocation: start,
            location: CGPoint(x: 92, y: 11),
            unitIndex: 0,
            clusters: clusters,
            currentSelectionRange: currentRange,
            onSelectionChanged: { range in
                reportedRanges.append(range)
                currentRange = range
            }
        )
        XCTAssertEqual(reportedRanges, [FocusedSentenceSelectionRange(lowerBound: 0, upperBound: 1)])

        // Loop back to the origin word and release: must finalize drag selection without firing short-tap lookup
        dragBox.handleDragChanged(
            startLocation: start,
            location: CGPoint(x: 14, y: 11),
            unitIndex: 0,
            clusters: clusters,
            currentSelectionRange: currentRange,
            onSelectionChanged: { range in
                reportedRanges.append(range)
                currentRange = range
            }
        )
        dragBox.handleDragEnded(
            startLocation: start,
            location: CGPoint(x: 14, y: 11),
            unitIndex: 0,
            clusters: clusters,
            currentSelectionRange: currentRange,
            onSelectionChanged: { range in
                reportedRanges.append(range)
                currentRange = range
            },
            onShortTap: { shortTappedPieces.append($0) }
        )

        XCTAssertTrue(shortTappedPieces.isEmpty, "Dragging and looping back to the origin word must never trigger chained word lookup")
        XCTAssertEqual(currentRange, FocusedSentenceSelectionRange(lowerBound: 0, upperBound: 0))
        XCTAssertEqual(reportedRanges.count, 2)

        // Subsequent short tap clears previous selection once and fires short-tap for the tapped piece
        dragBox.handleDragEnded(
            startLocation: CGPoint(x: 80, y: 11),
            location: CGPoint(x: 81, y: 11),
            unitIndex: 0,
            clusters: clusters,
            currentSelectionRange: currentRange,
            onSelectionChanged: { range in
                reportedRanges.append(range)
                currentRange = range
            },
            onShortTap: { shortTappedPieces.append($0) }
        )
        XCTAssertEqual(shortTappedPieces, [1])
        XCTAssertNil(currentRange)
    }

    @MainActor
    func testLookupExampleRenderCacheAvoidsRetokenizingAcrossRedraws() {
        LookupExampleRenderCache.clear()
        defer { LookupExampleRenderCache.clear() }

        var tokenizeCalls = 0
        var resolveLemmaCalls = 0
        let example = "Plants adapt quickly to dry climates."

        let first = LookupExampleRenderCache.resolve(
            exampleEn: example,
            lemma: "adapt",
            surfaceForms: ["adapt"],
            inflections: ["adapted", "adapting"],
            tokenize: { text in
                tokenizeCalls += 1
                return WordTokenizer.tokenize(text)
            },
            resolveLemma: { word in
                resolveLemmaCalls += 1
                return word.lowercased()
            }
        )
        let second = LookupExampleRenderCache.resolve(
            exampleEn: example,
            lemma: "adapt",
            surfaceForms: ["adapt"],
            inflections: ["adapted", "adapting"],
            tokenize: { text in
                tokenizeCalls += 1
                return WordTokenizer.tokenize(text)
            },
            resolveLemma: { word in
                resolveLemmaCalls += 1
                return word.lowercased()
            }
        )

        XCTAssertEqual(tokenizeCalls, 1)
        XCTAssertGreaterThan(resolveLemmaCalls, 0)
        let lemmaCallsAfterFirst = resolveLemmaCalls
        XCTAssertEqual(first.clusters, second.clusters)
        XCTAssertEqual(first.pieces, second.pieces)
        XCTAssertEqual(first.accentHighlightTokenIds, second.accentHighlightTokenIds)
        XCTAssertEqual(resolveLemmaCalls, lemmaCallsAfterFirst, "Cache hit must skip resolveLemma")

        // Changing lemma or example computes a fresh entry
        _ = LookupExampleRenderCache.resolve(
            exampleEn: example,
            lemma: "climate",
            surfaceForms: ["climate"],
            inflections: ["climates"],
            tokenize: { text in
                tokenizeCalls += 1
                return WordTokenizer.tokenize(text)
            },
            resolveLemma: { word in
                resolveLemmaCalls += 1
                return word.lowercased()
            }
        )
        XCTAssertEqual(tokenizeCalls, 2)
    }

    func testExpandedHitSlopMarginAndInterWordGapStartSelectIntuitively() {
        var coordinator = FocusedSentenceSelectionCoordinator()
        let rects = sampleSingleLineRects(count: 4, pieceWidth: 50, gap: 10, height: 24)
        // Piece 0: x 0..50, Piece 1: x 60..110, Piece 2: x 120..170, Piece 3: x 180..230

        // 1. Starting in inter-word gap (x=55) and dragging right selects starting at right neighbor (piece 1)
        let gapPoint = CGPoint(x: 55, y: 12)
        coordinator.beginPointerDown(at: gapPoint, unitIndex: 0, pieceRects: rects)
        let rightRange = coordinator.updatePointerDrag(to: CGPoint(x: 135, y: 12), pieceRects: rects)
        XCTAssertEqual(rightRange, FocusedSentenceSelectionRange(lowerBound: 1, upperBound: 2))
        XCTAssertEqual(
            coordinator.endPointer(at: CGPoint(x: 135, y: 12), pieceRects: rects),
            .dragSelection(FocusedSentenceSelectionRange(lowerBound: 1, upperBound: 2))
        )

        // 2. Starting in the same gap (x=55) and dragging left selects starting at left neighbor (piece 0)
        coordinator.beginPointerDown(at: gapPoint, unitIndex: 0, pieceRects: rects)
        let leftRange = coordinator.updatePointerDrag(to: CGPoint(x: 20, y: 12), pieceRects: rects)
        XCTAssertEqual(leftRange, FocusedSentenceSelectionRange(lowerBound: 0, upperBound: 0))
        XCTAssertEqual(
            coordinator.endPointer(at: CGPoint(x: 20, y: 12), pieceRects: rects),
            .dragSelection(FocusedSentenceSelectionRange(lowerBound: 0, upperBound: 0))
        )

        // 3. Starting inside expanded negative hit-slop margin above/left of first word still starts selection smoothly
        let hitSlop = EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
        let adjustedStart = TokenDragSelectionBox.adjustedLocalPoint(CGPoint(x: 4, y: 4), hitSlop: hitSlop)
        let adjustedEnd = TokenDragSelectionBox.adjustedLocalPoint(CGPoint(x: 140, y: 20), hitSlop: hitSlop)
        XCTAssertEqual(adjustedStart, CGPoint(x: -8, y: -6))
        coordinator.beginPointerDown(at: adjustedStart, unitIndex: 0, pieceRects: rects)
        let marginRange = coordinator.updatePointerDrag(to: adjustedEnd, pieceRects: rects)
        XCTAssertEqual(marginRange, FocusedSentenceSelectionRange(lowerBound: 0, upperBound: 2))
    }

    @MainActor
    func testExpandedTextSelectionModifierExpandsHitAreaWithoutBlockingNativeTextField() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 120),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let view = HStack {
            Text("critical")
                .font(.system(size: 22, weight: .bold))
                .glossaTextSelection(hitSlop: EdgeInsets(top: 8, leading: 10, bottom: 4, trailing: 5))
            Spacer()
        }
        .padding(24)
        .frame(width: 320, height: 120)

        let host = NSHostingView(rootView: view)
        window.contentView = host
        host.layoutSubtreeIfNeeded()

        func findHitArea(in v: NSView) -> ExpandedTextSelectionHitAreaNSView? {
            if let hit = v as? ExpandedTextSelectionHitAreaNSView { return hit }
            for sub in v.subviews {
                if let found = findHitArea(in: sub) { return found }
            }
            return nil
        }

        guard let hitArea = findHitArea(in: host) else {
            XCTFail("Expected ExpandedTextSelectionHitAreaNSView in view hierarchy")
            return
        }

        let areaWinRect = hitArea.convert(hitArea.bounds, to: nil)
        guard let targetField = hitArea.findTargetTextField(near: NSPoint(x: areaWinRect.minX + 2, y: areaWinRect.midY)) else {
            XCTFail("Expected hit area to resolve underlying selectable NSTextField")
            return
        }

        let fieldWinRect = targetField.convert(targetField.bounds, to: nil)
        XCTAssertEqual(targetField.stringValue, "critical")
        XCTAssertLessThan(areaWinRect.minX, fieldWinRect.minX, "Hit area should extend left of the text field")
        XCTAssertGreaterThan(areaWinRect.height, fieldWinRect.height, "Hit area should extend vertically beyond text field")

        // Point inside expanded left margin hits our hit-area view; point on text itself hits native NSTextField
        let leftMarginPt = NSPoint(x: areaWinRect.minX + 2, y: fieldWinRect.midY)
        let onTextPt = NSPoint(x: fieldWinRect.midX, y: fieldWinRect.midY)
        XCTAssertTrue(host.hitTest(leftMarginPt) === hitArea)
        XCTAssertTrue(host.hitTest(onTextPt) === targetField)

        // Clamping margin point maps into valid bounds of the target field
        let clamped = ExpandedTextSelectionHitAreaNSView.clampPoint(leftMarginPt, into: fieldWinRect)
        XCTAssertTrue(fieldWinRect.contains(clamped))
    }

    @MainActor
    func testExpandedTextSelectionWithShortTapArbitratesFocusClickAndUnderlyingSelection() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 120),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        var tappedCount = 0
        let view = Text("Unfocused sentence line.")
            .font(.system(size: 16))
            .frame(maxWidth: .infinity, alignment: .leading)
            .glossaTextSelection(
                hitSlop: EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10),
                onShortTap: { tappedCount += 1 }
            )
            .padding(20)
            .frame(width: 320, height: 120)

        let host = NSHostingView(rootView: view)
        window.contentView = host
        host.layoutSubtreeIfNeeded()

        func findHitArea(in v: NSView) -> ExpandedTextSelectionHitAreaNSView? {
            if let hit = v as? ExpandedTextSelectionHitAreaNSView { return hit }
            for sub in v.subviews {
                if let found = findHitArea(in: sub) { return found }
            }
            return nil
        }

        guard let hitArea = findHitArea(in: host) else {
            XCTFail("Expected overlay ExpandedTextSelectionHitAreaNSView")
            return
        }
        let areaWinRect = hitArea.convert(hitArea.bounds, to: nil)
        guard let targetField = hitArea.findTargetTextField(near: NSPoint(x: areaWinRect.midX, y: areaWinRect.midY)) else {
            XCTFail("Expected underlying selectable NSTextField for drag selection")
            return
        }
        let fieldWinRect = targetField.convert(targetField.bounds, to: nil)
        XCTAssertEqual(targetField.stringValue, "Unfocused sentence line.")
        // Overlay mode intercepts points directly on text so short clicks can trigger focus switching
        XCTAssertTrue(host.hitTest(NSPoint(x: fieldWinRect.midX, y: fieldWinRect.midY)) === hitArea)
        hitArea.onShortTap?()
        XCTAssertEqual(tappedCount, 1)
    }

    @MainActor
    func testPhraseLocalTokenRectsRemainUnshiftedByExpandedHitSlop() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 140),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )

        let sentence = "take in different views"
        let tokens = WordTokenizer.tokenize(sentence)
        let unit = FocusUnit(index: 0, text: sentence, isTitle: false, paragraphIndex: 0)
        let clusters = RichTokenCluster.build(from: unit.runs, tokens: tokens)
        let wordTokens = tokens.filter(\.isWord)
        let phraseSpec = SentenceSpanHighlightSpec(
            phraseSegmentGroups: [[wordTokens[0].id, wordTokens[1].id]],
            bridgeTokenIds: [],
            manualSpanTokenIds: [],
            properSelectedTokenIds: [],
            corefPronounTokenId: nil,
            corefAntecedentTokenIds: [],
            isCorefClause: false,
            isCorefFlashing: false
        )

        var capturedRects: [Int: CGRect] = [:]
        let dragState = SentenceDragStateBox()
        let view = RichInlineSentenceView(
            clusters: clusters,
            highlightStyles: [:],
            selectedTokenIds: [],
            spanHighlight: phraseSpec,
            unitIndex: 0,
            sentenceText: sentence,
            isDragSelectEnabled: true,
            dragSelectionRange: nil,
            dragState: dragState,
            fontSize: 20,
            fontWeight: .regular,
            isSerif: true,
            theme: .paper,
            palette: ThemePalette.forTheme(.paper),
            onTapWord: { _ in },
            onOpenURL: { _ in }
        )
        .onPreferenceChange(LocalTokenRectsPreferenceKey.self) { rects in
            capturedRects = rects
        }
        .padding(32)
        .frame(width: 480, height: 140, alignment: .topLeading)

        let host = NSHostingView(rootView: view)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        host.layoutSubtreeIfNeeded()

        guard let takeRect = capturedRects[wordTokens[0].id] else {
            XCTFail("Expected LocalTokenRectsPreferenceKey to capture rect for first phrase word")
            return
        }

        // Before the coordinate-space fix, hitSlop (leading: 28, top: 14) shifted takeRect by (+28, +14).
        // Keeping .coordinateSpace(name: "sentenceLocal") on the unpadded content keeps origin near (0, 0).
        XCTAssertLessThan(takeRect.minX, 6.0, "Phrase token minX must not be shifted right by hitSlop.leading")
        XCTAssertLessThan(takeRect.minY, 6.0, "Phrase token minY must not be shifted down by hitSlop.top")
    }

    @MainActor
    func testLeftMarginExpandedHitSlopCoversCardPaddingAndAnchorsAtLeadingEdge() {
        let rect = NSRect(x: 40, y: 20, width: 200, height: 24)
        let leftMarginPoint = NSPoint(x: 16, y: 32) // 24pt left of text field
        let clamped = ExpandedTextSelectionHitAreaNSView.clampPoint(leftMarginPoint, into: rect)
        XCTAssertEqual(clamped.x, rect.minX, accuracy: 0.01, "Left-margin drag should anchor at exact leading edge")
        XCTAssertTrue(rect.contains(clamped))

        let hitSlop = EdgeInsets(top: 14, leading: 28, bottom: 12, trailing: 12)
        let adjusted = TokenDragSelectionBox.adjustedLocalPoint(CGPoint(x: 4, y: 18), hitSlop: hitSlop)
        XCTAssertEqual(adjusted, CGPoint(x: -24, y: 4))
    }

    @MainActor
    func testPositiveHitSlopInScrollViewReceivesLeftMarginHitTestsWithoutClipping() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 180),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let slop = EdgeInsets(top: 20, leading: 24, bottom: 20, trailing: 18)
        let root = ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("Article sentence starting on the left edge.")
                    .font(.system(size: 18))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glossaTextSelection(
                        hitSlop: slop,
                        preserveLayout: false,
                        onShortTap: {}
                    )
            }
            .padding(.horizontal, 48)
            .frame(maxWidth: .infinity)
        }
        .frame(width: 640, height: 180)

        let host = NSHostingView(rootView: root)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
        host.layoutSubtreeIfNeeded()

        func findHitArea(in v: NSView) -> ExpandedTextSelectionHitAreaNSView? {
            if let hit = v as? ExpandedTextSelectionHitAreaNSView { return hit }
            for sub in v.subviews {
                if let found = findHitArea(in: sub) { return found }
            }
            return nil
        }

        guard let hitArea = findHitArea(in: host) else {
            XCTFail("Expected ExpandedTextSelectionHitAreaNSView inside ScrollView")
            return
        }
        let areaWinRect = hitArea.convert(hitArea.bounds, to: nil)
        guard let targetField = hitArea.findTargetTextField(near: NSPoint(x: areaWinRect.minX + 4, y: areaWinRect.midY)) else {
            XCTFail("Expected selectable NSTextField inside ScrollView row")
            return
        }
        let fieldWinRect = targetField.convert(targetField.bounds, to: nil)

        // Points 20pt left of the text (inside the 24pt positive card padding) must hit hitArea, not NSClipView.
        let leftMarginPt = NSPoint(x: fieldWinRect.minX - 20, y: fieldWinRect.midY)
        XCTAssertTrue(
            host.hitTest(leftMarginPt) === hitArea,
            "Positive hitSlop inside ScrollView must not be clipped on the leading edge"
        )
    }
}
