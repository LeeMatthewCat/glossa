import AppKit
import CoreGraphics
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
}
