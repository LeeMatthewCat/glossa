import CoreGraphics
import Foundation

// MARK: - Focused Sentence Scheme 2 Selection Model (Phase 7-5, #183 / Item 12)

/// A single selectable visual/logical piece within a focused sentence.
public struct FocusedSentenceDragPiece: Equatable, Sendable {
    public let pieceIndex: Int
    public let text: String
    public let sourceUTF16Range: Range<Int>?
    public let tokenIndex: Int?
    public let isWord: Bool

    public init(
        pieceIndex: Int,
        text: String,
        sourceUTF16Range: Range<Int>? = nil,
        tokenIndex: Int? = nil,
        isWord: Bool = false
    ) {
        self.pieceIndex = pieceIndex
        self.text = text
        self.sourceUTF16Range = sourceUTF16Range
        self.tokenIndex = tokenIndex
        self.isWord = isWord
    }
}

/// Inclusive piece-index selection range within a focused sentence.
public struct FocusedSentenceSelectionRange: Equatable, Sendable {
    public let lowerBound: Int
    public let upperBound: Int

    public init(lowerBound: Int, upperBound: Int) {
        self.lowerBound = min(lowerBound, upperBound)
        self.upperBound = max(lowerBound, upperBound)
    }

    public func contains(_ pieceIndex: Int) -> Bool {
        pieceIndex >= lowerBound && pieceIndex <= upperBound
    }
}

/// Resolution produced when a pointer interaction ends on the focused sentence.
public enum FocusedSentencePointerResolution: Equatable, Sendable {
    case shortTap(pieceIndex: Int)
    case dragSelection(FocusedSentenceSelectionRange)
    case cleared
}

/// Pure, testable state machine for Scheme 2 focused-sentence interaction:
/// short press/release triggers instant word lookup, while press-and-drag selects a continuous span.
public struct FocusedSentenceSelectionCoordinator: Equatable, Sendable {
    public static let dragDistanceThreshold: CGFloat = 4.0
    public static let tapHitTolerance: CGFloat = 2.0

    public private(set) var anchorPieceIndex: Int? = nil
    public private(set) var directTapPieceIndex: Int? = nil
    public private(set) var anchorPoint: CGPoint? = nil
    public private(set) var isDraggingSelection: Bool = false
    public private(set) var selectedRange: FocusedSentenceSelectionRange? = nil
    public private(set) var activeUnitIndex: Int? = nil

    public var hasSelection: Bool {
        selectedRange != nil
    }

    public init() {}

    /// Hit-tests a local coordinate against measured piece frames.
    /// Returns an exact hit first; otherwise snaps to the nearest piece on the closest visual line
    /// so dragging across inter-word spaces or punctuation never drops out.
    public func hitTestPiece(at point: CGPoint, pieceRects: [Int: CGRect]) -> Int? {
        let valid: [(index: Int, rect: CGRect)] = pieceRects
            .compactMap { key, rect in
                (rect.width > 0.5 && rect.height > 0.5) ? (key, rect) : nil
            }
        guard !valid.isEmpty else { return nil }

        // 1. Exact containment check first (tie-break by distance to center).
        let exactMatches = valid.filter { $0.rect.contains(point) }
        if let bestExact = exactMatches.min(by: { lhs, rhs in
            let dl = hypot(point.x - lhs.rect.midX, point.y - lhs.rect.midY)
            let dr = hypot(point.x - rhs.rect.midX, point.y - rhs.rect.midY)
            return dl < dr
        }) {
            return bestExact.index
        }

        // 2. Group into visual lines and pick the nearest line vertically, then nearest piece horizontally.
        let avgHeight = valid.reduce(CGFloat(0)) { $0 + $1.rect.height } / CGFloat(valid.count)
        let lineTolerance = max(10, avgHeight * 0.55)
        let sorted = valid.sorted { lhs, rhs in
            if abs(lhs.rect.midY - rhs.rect.midY) > lineTolerance {
                return lhs.rect.midY < rhs.rect.midY
            }
            return lhs.rect.minX < rhs.rect.minX
        }

        var lines: [[(index: Int, rect: CGRect)]] = []
        for entry in sorted {
            if let last = lines.last, let ref = last.first, abs(entry.rect.midY - ref.rect.midY) <= lineTolerance {
                lines[lines.count - 1].append(entry)
            } else {
                lines.append([entry])
            }
        }

        guard let targetLine = lines.min(by: { lhs, rhs in
            let lhsDist = verticalDistance(of: point.y, toLine: lhs)
            let rhsDist = verticalDistance(of: point.y, toLine: rhs)
            if abs(lhsDist.band - rhsDist.band) > 0.5 {
                return lhsDist.band < rhsDist.band
            }
            return lhsDist.center < rhsDist.center
        }) else {
            return nil
        }

        return targetLine.min(by: { lhs, rhs in
            let dl = horizontalDistance(of: point.x, to: lhs.rect)
            let dr = horizontalDistance(of: point.x, to: rhs.rect)
            if abs(dl - dr) > 0.5 {
                return dl < dr
            }
            return abs(point.x - lhs.rect.midX) < abs(point.x - rhs.rect.midX)
        })?.index
    }

    public mutating func beginPointerDown(
        at point: CGPoint,
        unitIndex: Int,
        pieceRects: [Int: CGRect]
    ) {
        if activeUnitIndex != unitIndex {
            selectedRange = nil
        }
        activeUnitIndex = unitIndex
        anchorPoint = point
        isDraggingSelection = false

        let exactHit = exactHitPiece(at: point, pieceRects: pieceRects)
        directTapPieceIndex = exactHit
        anchorPieceIndex = exactHit ?? hitTestPiece(at: point, pieceRects: pieceRects)
    }

    @discardableResult
    public mutating func updatePointerDrag(
        to point: CGPoint,
        pieceRects: [Int: CGRect]
    ) -> FocusedSentenceSelectionRange? {
        guard let anchorPoint else { return selectedRange }
        let currentPiece = hitTestPiece(at: point, pieceRects: pieceRects)
        if anchorPieceIndex == nil {
            anchorPieceIndex = currentPiece
        }
        guard let anchor = anchorPieceIndex, let current = currentPiece else {
            return selectedRange
        }

        let distance = hypot(point.x - anchorPoint.x, point.y - anchorPoint.y)
        let crossedPiece = current != anchor

        if isDraggingSelection || distance >= Self.dragDistanceThreshold || crossedPiece {
            if !isDraggingSelection && directTapPieceIndex == nil,
               let directionalAnchor = directionalGapAnchor(
                   anchorPoint: anchorPoint,
                   dragPoint: point,
                   pieceRects: pieceRects
               ) {
                anchorPieceIndex = directionalAnchor
            }
            isDraggingSelection = true
            let effectiveAnchor = anchorPieceIndex ?? anchor
            let range = FocusedSentenceSelectionRange(lowerBound: effectiveAnchor, upperBound: current)
            selectedRange = range
            return range
        }

        return selectedRange
    }

    public mutating func endPointer(
        at point: CGPoint,
        pieceRects: [Int: CGRect]
    ) -> FocusedSentencePointerResolution {
        defer {
            anchorPieceIndex = nil
            directTapPieceIndex = nil
            anchorPoint = nil
            isDraggingSelection = false
        }

        if isDraggingSelection {
            if let anchor = anchorPieceIndex, let current = hitTestPiece(at: point, pieceRects: pieceRects) {
                let finalized = FocusedSentenceSelectionRange(lowerBound: anchor, upperBound: current)
                selectedRange = finalized
                return .dragSelection(finalized)
            }
            if let existing = selectedRange {
                return .dragSelection(existing)
            }
            selectedRange = nil
            return .cleared
        }

        // Not a drag: check for short tap directly on a piece.
        if let tapped = directTapPieceIndex ?? exactHitPiece(at: point, pieceRects: pieceRects) {
            selectedRange = nil
            return .shortTap(pieceIndex: tapped)
        }

        selectedRange = nil
        return .cleared
    }

    public mutating func clearSelection() {
        anchorPieceIndex = nil
        directTapPieceIndex = nil
        anchorPoint = nil
        isDraggingSelection = false
        selectedRange = nil
        activeUnitIndex = nil
    }

    // MARK: - Exact Text Reconstruction

    /// Extracts the exact substring for `range` from `sentenceText` using UTF-16 piece offsets when available,
    /// falling back to smart punctuation-aware reconstruction if offsets are unavailable.
    public static func extractSelectedText(
        sentenceText: String,
        pieces: [FocusedSentenceDragPiece],
        range: FocusedSentenceSelectionRange
    ) -> String {
        let selected = pieces
            .filter { range.contains($0.pieceIndex) }
            .sorted { $0.pieceIndex < $1.pieceIndex }
        guard !selected.isEmpty else { return "" }

        // Exact UTF-16 slice path preserves every space, hyphen, apostrophe, quote, and punctuation faithfully.
        if !sentenceText.isEmpty,
           selected.allSatisfy({ $0.sourceUTF16Range != nil }) {
            let utf16Count = sentenceText.utf16.count
            let minStart = selected.compactMap { $0.sourceUTF16Range?.lowerBound }.min() ?? 0
            let maxEnd = selected.compactMap { $0.sourceUTF16Range?.upperBound }.max() ?? 0
            if minStart >= 0 && minStart <= maxEnd && maxEnd <= utf16Count {
                let utf16 = sentenceText.utf16
                let startIdx = utf16.index(utf16.startIndex, offsetBy: minStart)
                let endIdx = utf16.index(utf16.startIndex, offsetBy: maxEnd)
                if startIdx <= endIdx {
                    return String(sentenceText[startIdx..<endIdx])
                }
            }
        }

        return reconstructFallbackText(from: selected)
    }

    public static func copyText(
        for range: FocusedSentenceSelectionRange?,
        sentenceText: String,
        pieces: [FocusedSentenceDragPiece]
    ) -> String? {
        guard let range else { return nil }
        let text = extractSelectedText(sentenceText: sentenceText, pieces: pieces, range: range)
        return text.isEmpty ? nil : text
    }

    public static func copySentenceText(_ sentenceText: String) -> String {
        sentenceText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Private Helpers

    private func exactHitPiece(at point: CGPoint, pieceRects: [Int: CGRect]) -> Int? {
        let matches = pieceRects.compactMap { key, rect -> (index: Int, rect: CGRect)? in
            guard rect.width > 0.5 && rect.height > 0.5 else { return nil }
            let expanded = rect.insetBy(dx: -Self.tapHitTolerance, dy: -Self.tapHitTolerance)
            guard expanded.contains(point) else { return nil }
            return (key, rect)
        }
        return matches.min(by: { lhs, rhs in
            let dl = hypot(point.x - lhs.rect.midX, point.y - lhs.rect.midY)
            let dr = hypot(point.x - rhs.rect.midX, point.y - rhs.rect.midY)
            return dl < dr
        })?.index
    }

    private func directionalGapAnchor(
        anchorPoint: CGPoint,
        dragPoint: CGPoint,
        pieceRects: [Int: CGRect]
    ) -> Int? {
        let valid: [(index: Int, rect: CGRect)] = pieceRects.compactMap { key, rect in
            (rect.width > 0.5 && rect.height > 0.5) ? (key, rect) : nil
        }
        guard !valid.isEmpty else { return nil }

        let avgHeight = valid.reduce(CGFloat(0)) { $0 + $1.rect.height } / CGFloat(valid.count)
        let lineTolerance = max(10, avgHeight * 0.55)
        let sorted = valid.sorted { lhs, rhs in
            if abs(lhs.rect.midY - rhs.rect.midY) > lineTolerance {
                return lhs.rect.midY < rhs.rect.midY
            }
            return lhs.rect.minX < rhs.rect.minX
        }

        var lines: [[(index: Int, rect: CGRect)]] = []
        for entry in sorted {
            if let last = lines.last, let ref = last.first, abs(entry.rect.midY - ref.rect.midY) <= lineTolerance {
                lines[lines.count - 1].append(entry)
            } else {
                lines.append([entry])
            }
        }

        guard let targetLine = lines.min(by: { lhs, rhs in
            let lhsDist = verticalDistance(of: anchorPoint.y, toLine: lhs)
            let rhsDist = verticalDistance(of: anchorPoint.y, toLine: rhs)
            if abs(lhsDist.band - rhsDist.band) > 0.5 {
                return lhsDist.band < rhsDist.band
            }
            return lhsDist.center < rhsDist.center
        }), targetLine.count >= 2 else {
            return nil
        }

        for pair in zip(targetLine, targetLine.dropFirst()) {
            if pair.0.rect.maxX <= anchorPoint.x && anchorPoint.x <= pair.1.rect.minX {
                if dragPoint.x > anchorPoint.x + 0.5 {
                    return pair.1.index
                } else if dragPoint.x < anchorPoint.x - 0.5 {
                    return pair.0.index
                }
            }
        }
        return nil
    }

    private func verticalDistance(
        of y: CGFloat,
        toLine line: [(index: Int, rect: CGRect)]
    ) -> (band: CGFloat, center: CGFloat) {
        let minY = line.map(\.rect.minY).min() ?? 0
        let maxY = line.map(\.rect.maxY).max() ?? 0
        let midY = (minY + maxY) * 0.5
        let band: CGFloat
        if y < minY {
            band = minY - y
        } else if y > maxY {
            band = y - maxY
        } else {
            band = 0
        }
        return (band, abs(y - midY))
    }

    private func horizontalDistance(of x: CGFloat, to rect: CGRect) -> CGFloat {
        if x < rect.minX { return rect.minX - x }
        if x > rect.maxX { return x - rect.maxX }
        return 0
    }

    private static let noSpaceBeforeChars: Set<Character> = [
        ",", ".", ";", ":", "!", "?", ")", "]", "}", "”", "’", "」", "』", "）", "】", "%", "…", "、"
    ]

    private static let noSpaceAfterChars: Set<Character> = [
        "(", "[", "{", "“", "‘", "「", "『", "（", "【", "$", "£", "€", "¥", "#", "@"
    ]

    private static let tightJoinChars: Set<Character> = [
        "-", "–", "—", "/", "'", "’"
    ]

    private static func reconstructFallbackText(from pieces: [FocusedSentenceDragPiece]) -> String {
        var result = ""
        var openDoubleQuote = false

        for piece in pieces {
            let text = piece.text
            guard !text.isEmpty else { continue }

            if result.isEmpty {
                result.append(text)
                if text == "\"" { openDoubleQuote.toggle() }
                continue
            }

            let prevLast = result.last!
            let currFirst = text.first!

            let needsSpace: Bool
            if currFirst == "\"" {
                // Closing quote attaches to previous word; opening quote gets a leading space unless preceded by opener.
                needsSpace = !openDoubleQuote && !noSpaceAfterChars.contains(prevLast)
                openDoubleQuote.toggle()
            } else if prevLast == "\"" {
                // After an opening quote, no space; after a closing quote, space unless punctuation follows.
                needsSpace = !openDoubleQuote && !noSpaceBeforeChars.contains(currFirst)
            } else if noSpaceBeforeChars.contains(currFirst) {
                needsSpace = false
            } else if noSpaceAfterChars.contains(prevLast) {
                needsSpace = false
            } else if tightJoinChars.contains(prevLast) || tightJoinChars.contains(currFirst) {
                needsSpace = false
            } else {
                needsSpace = true
            }

            if needsSpace {
                result.append(" ")
            }
            result.append(text)
        }

        return result
    }
}
