import AppKit
import ImageIO
import SwiftUI
import ReadingCore

// MARK: - Rich Theme Accents (keeps ThemePalette.swift untouched)

extension AppTheme {
    var richCodeBackground: Color {
        switch self {
        case .paper: return Color(red: 239/255, green: 232/255, blue: 219/255)
        case .light: return Color(red: 241/255, green: 243/255, blue: 245/255)
        case .dark:  return Color(red: 37/255, green: 37/255, blue: 41/255)
        }
    }

    var richLinkColor: Color {
        switch self {
        case .paper: return Color(red: 125/255, green: 68/255, blue: 35/255)
        case .light: return Color(red: 41/255, green: 82/255, blue: 138/255)
        case .dark:  return Color(red: 150/255, green: 187/255, blue: 233/255)
        }
    }

    var richQuoteBarColor: Color {
        switch self {
        case .paper: return Color(red: 140/255, green: 74/255, blue: 39/255, opacity: 0.42)
        case .light: return Color(red: 30/255, green: 41/255, blue: 59/255, opacity: 0.36)
        case .dark:  return Color(red: 123/255, green: 167/255, blue: 225/255, opacity: 0.48)
        }
    }
}

// MARK: - Heading & Body Typography Hierarchy

enum RichFontMetrics {
    /// Strict hierarchy: H1 > H2 > H3 > Body (body remains the smallest tier).
    static func fontSize(for kind: FocusUnitKind, baseBodySize: CGFloat, isFocused: Bool) -> CGFloat {
        switch kind {
        case .title, .heading(1):
            return isFocused ? baseBodySize * 1.60 : baseBodySize * 1.35
        case .heading(2):
            return isFocused ? baseBodySize * 1.38 : baseBodySize * 1.16
        case .heading:
            return isFocused ? baseBodySize * 1.24 : baseBodySize * 1.04
        case .paragraph, .listItem, .quote:
            return isFocused ? baseBodySize * 1.15 : baseBodySize * 0.92
        }
    }

    static func fontWeight(for kind: FocusUnitKind) -> Font.Weight {
        switch kind {
        case .title, .heading(1): return .bold
        case .heading(2), .heading: return .semibold
        case .paragraph, .listItem, .quote: return .regular
        }
    }

    static func unfocusedOpacity(for kind: FocusUnitKind) -> Double {
        switch kind {
        case .title, .heading(1): return 0.62
        case .heading(2): return 0.56
        case .heading: return 0.50
        case .paragraph, .listItem, .quote: return 0.45
        }
    }
}

// MARK: - Rich Inline Token Clusters

struct RichTextStyle: Equatable, Hashable, Sendable {
    let bold: Bool
    let italic: Bool
    let strike: Bool

    static let plain = RichTextStyle(bold: false, italic: false, strike: false)

    var isPlain: Bool { !bold && !italic && !strike }
}

enum RichTokenPiece: Identifiable, Equatable {
    case word(TextToken, style: RichTextStyle)
    case numeric(TextToken, style: RichTextStyle)
    case punctuation(id: String, text: String, style: RichTextStyle)
    case inlineCode(id: String, text: String)
    case inlineMath(id: String, latex: String)
    case inlineLink(id: String, text: String, url: String, style: RichTextStyle)

    var id: String {
        switch self {
        case .word(let token, _): return "w_\(token.id)"
        case .numeric(let token, _): return "n_\(token.id)"
        case .punctuation(let id, _, _): return id
        case .inlineCode(let id, _): return id
        case .inlineMath(let id, _): return id
        case .inlineLink(let id, _, _, _): return id
        }
    }
}

struct RichIndexedTokenPiece: Identifiable, Equatable {
    let pieceIndex: Int
    let sourceUTF16Range: Range<Int>?
    let piece: RichTokenPiece

    var id: String { piece.id }
}

struct RichTokenCluster: Identifiable, Equatable {
    let id: Int
    let pieces: [RichIndexedTokenPiece]

    /// Extracts flat selectable pieces for Scheme 2 focused-sentence drag selection & copy reconstruction.
    static func dragPieces(from clusters: [RichTokenCluster]) -> [FocusedSentenceDragPiece] {
        var result: [FocusedSentenceDragPiece] = []
        for cluster in clusters {
            for indexed in cluster.pieces {
                let text: String
                let tokenIndex: Int?
                let isWord: Bool
                switch indexed.piece {
                case .word(let token, _):
                    text = token.text
                    tokenIndex = token.id
                    isWord = true
                case .numeric(let token, _):
                    text = token.text
                    tokenIndex = token.id
                    isWord = false
                case .punctuation(_, let str, _):
                    text = str
                    tokenIndex = nil
                    isWord = false
                case .inlineCode(_, let code):
                    text = code
                    tokenIndex = nil
                    isWord = false
                case .inlineMath(_, let latex):
                    text = latex
                    tokenIndex = nil
                    isWord = false
                case .inlineLink(_, let label, _, _):
                    text = label
                    tokenIndex = nil
                    isWord = false
                }
                result.append(FocusedSentenceDragPiece(
                    pieceIndex: indexed.pieceIndex,
                    text: text,
                    sourceUTF16Range: indexed.sourceUTF16Range,
                    tokenIndex: tokenIndex,
                    isWord: isWord
                ))
            }
        }
        return result
    }

    static func piece(at pieceIndex: Int, in clusters: [RichTokenCluster]) -> RichTokenPiece? {
        for cluster in clusters {
            for indexed in cluster.pieces where indexed.pieceIndex == pieceIndex {
                return indexed.piece
            }
        }
        return nil
    }

    /// Builds wrapping clusters combining `FocusUnit.runs` (inline styles & exempt code/math/links)
    /// with `TextToken` IDs from `ReadingService.tokenize(unit:)` so word lookup & highlights stay exact.
    static func build(from runs: [InlineRun], tokens: [TextToken]) -> [RichTokenCluster] {
        // Fast path for plain sentences with no inline markup
        if runs.count <= 1, let first = runs.first, first.kind == .text, !first.bold, !first.italic, !first.strike {
            return buildPlain(from: tokens)
        }

        // Precompute character ranges and char->UTF16 index mapping for exact source slicing.
        var tokenRanges: [(token: TextToken, start: Int, end: Int)] = []
        tokenRanges.reserveCapacity(tokens.count)
        var charToUTF16: [Int] = [0]
        var cursor = 0
        var utf16Total = 0
        for token in tokens {
            let len = token.text.count
            tokenRanges.append((token, cursor, cursor + len))
            cursor += len
            for ch in token.text {
                utf16Total += ch.utf16.count
                charToUTF16.append(utf16Total)
            }
        }

        func utf16Range(charStart: Int, charEnd: Int) -> Range<Int>? {
            guard charStart >= 0, charEnd >= charStart, charEnd < charToUTF16.count else { return nil }
            return charToUTF16[charStart]..<charToUTF16[charEnd]
        }

        var clusters: [RichTokenCluster] = []
        var currentPieces: [RichIndexedTokenPiece] = []
        var nextClusterId = 0
        var nextPieceIndex = 0

        func appendPiece(_ piece: RichTokenPiece, utf16: Range<Int>?) {
            currentPieces.append(RichIndexedTokenPiece(
                pieceIndex: nextPieceIndex,
                sourceUTF16Range: utf16,
                piece: piece
            ))
            nextPieceIndex += 1
        }

        func flush() {
            if !currentPieces.isEmpty {
                clusters.append(RichTokenCluster(id: nextClusterId, pieces: currentPieces))
                nextClusterId += 1
                currentPieces = []
            }
        }

        var tokIdx = 0
        for (runIdx, run) in runs.enumerated() {
            let runStart = run.start
            let runEnd = run.start + run.length
            let style = RichTextStyle(bold: run.bold, italic: run.italic, strike: run.strike)

            switch run.kind {
            case .code:
                appendPiece(.inlineCode(id: "c_\(runIdx)", text: run.text), utf16: utf16Range(charStart: runStart, charEnd: runEnd))
            case .math:
                appendPiece(.inlineMath(id: "m_\(runIdx)", latex: run.text), utf16: utf16Range(charStart: runStart, charEnd: runEnd))
            case .link(let url):
                var chunk = ""
                var chunkCharStart = runStart
                var charPos = runStart
                var subIdx = 0
                for ch in run.text {
                    if ch.isWhitespace {
                        if !chunk.isEmpty {
                            appendPiece(
                                .inlineLink(id: "l_\(runIdx)_\(subIdx)", text: chunk, url: url, style: style),
                                utf16: utf16Range(charStart: chunkCharStart, charEnd: charPos)
                            )
                            subIdx += 1
                            chunk = ""
                        }
                        flush()
                        charPos += 1
                        chunkCharStart = charPos
                    } else {
                        if chunk.isEmpty { chunkCharStart = charPos }
                        chunk.append(ch)
                        charPos += 1
                    }
                }
                if !chunk.isEmpty {
                    appendPiece(
                        .inlineLink(id: "l_\(runIdx)_\(subIdx)", text: chunk, url: url, style: style),
                        utf16: utf16Range(charStart: chunkCharStart, charEnd: charPos)
                    )
                }
            case .text:
                while tokIdx < tokenRanges.count && tokenRanges[tokIdx].end <= runStart {
                    tokIdx += 1
                }
                var scan = tokIdx
                while scan < tokenRanges.count && tokenRanges[scan].start < runEnd {
                    let entry = tokenRanges[scan]
                    if entry.token.isWord {
                        // Emit each word token once (when its start falls inside this run).
                        if entry.start >= runStart {
                            appendPiece(.word(entry.token, style: style), utf16: utf16Range(charStart: entry.start, charEnd: entry.end))
                        }
                    } else if entry.token.isNumeric {
                        if entry.start >= runStart {
                            appendPiece(.numeric(entry.token, style: style), utf16: utf16Range(charStart: entry.start, charEnd: entry.end))
                        }
                    } else {
                        let ovStart = max(entry.start, runStart)
                        let ovEnd = min(entry.end, runEnd)
                        if ovEnd > ovStart {
                            let chars = Array(entry.token.text)
                            let sliceStart = ovStart - entry.start
                            let sliceEnd = ovEnd - entry.start
                            var buf = ""
                            var bufCharStart = ovStart
                            var charPos = ovStart
                            var subIdx = 0
                            for ch in chars[sliceStart..<sliceEnd] {
                                if ch.isWhitespace {
                                    if !buf.isEmpty {
                                        appendPiece(
                                            .punctuation(id: "p_\(entry.token.id)_\(runIdx)_\(subIdx)", text: buf, style: style),
                                            utf16: utf16Range(charStart: bufCharStart, charEnd: charPos)
                                        )
                                        subIdx += 1
                                        buf = ""
                                    }
                                    flush()
                                    charPos += 1
                                    bufCharStart = charPos
                                } else {
                                    if buf.isEmpty { bufCharStart = charPos }
                                    buf.append(ch)
                                    charPos += 1
                                }
                            }
                            if !buf.isEmpty {
                                appendPiece(
                                    .punctuation(id: "p_\(entry.token.id)_\(runIdx)_\(subIdx)", text: buf, style: style),
                                    utf16: utf16Range(charStart: bufCharStart, charEnd: charPos)
                                )
                            }
                        }
                    }
                    if entry.end <= runEnd {
                        tokIdx = scan + 1
                    }
                    scan += 1
                }
            }
        }
        flush()
        return clusters
    }

    private static func buildPlain(from tokens: [TextToken]) -> [RichTokenCluster] {
        var clusters: [RichTokenCluster] = []
        var currentPieces: [RichIndexedTokenPiece] = []
        var nextClusterId = 0
        var nextPieceIndex = 0
        var utf16Cursor = 0

        func appendPiece(_ piece: RichTokenPiece, utf16: Range<Int>) {
            currentPieces.append(RichIndexedTokenPiece(
                pieceIndex: nextPieceIndex,
                sourceUTF16Range: utf16,
                piece: piece
            ))
            nextPieceIndex += 1
        }

        func flush() {
            if !currentPieces.isEmpty {
                clusters.append(RichTokenCluster(id: nextClusterId, pieces: currentPieces))
                nextClusterId += 1
                currentPieces = []
            }
        }

        for token in tokens {
            let tokenUTF16Len = token.text.utf16.count
            if token.isWord {
                appendPiece(.word(token, style: .plain), utf16: utf16Cursor..<(utf16Cursor + tokenUTF16Len))
                utf16Cursor += tokenUTF16Len
            } else if token.isNumeric {
                appendPiece(.numeric(token, style: .plain), utf16: utf16Cursor..<(utf16Cursor + tokenUTF16Len))
                utf16Cursor += tokenUTF16Len
            } else {
                var run = ""
                var runUTF16Start = utf16Cursor
                var subIdx = 0
                for ch in token.text {
                    let chLen = ch.utf16.count
                    if ch.isWhitespace {
                        if !run.isEmpty {
                            appendPiece(
                                .punctuation(id: "p_\(token.id)_\(subIdx)", text: run, style: .plain),
                                utf16: runUTF16Start..<utf16Cursor
                            )
                            subIdx += 1
                            run = ""
                        }
                        flush()
                        utf16Cursor += chLen
                        runUTF16Start = utf16Cursor
                    } else {
                        if run.isEmpty { runUTF16Start = utf16Cursor }
                        run.append(ch)
                        utf16Cursor += chLen
                    }
                }
                if !run.isEmpty {
                    appendPiece(
                        .punctuation(id: "p_\(token.id)_\(subIdx)", text: run, style: .plain),
                        utf16: runUTF16Start..<utf16Cursor
                    )
                }
            }
        }
        flush()
        return clusters
    }
}

// MARK: - Unfocused Rich AttributedString Builder

enum RichUnfocusedTextBuilder {
    static func build(
        unit: FocusUnit,
        tokens: [TextToken],
        highlightStyles: [Int: HighlightStyle],
        fontSize: CGFloat,
        baseWeight: Font.Weight,
        theme: AppTheme,
        palette: ThemePalette
    ) -> AttributedString {
        let isPlainMarkup = unit.runs.count <= 1
            && unit.runs.first.map { $0.kind == .text && !$0.bold && !$0.italic && !$0.strike } ?? true

        if isPlainMarkup && highlightStyles.isEmpty {
            return AttributedString(unit.text)
        }

        if isPlainMarkup {
            var attributed = AttributedString()
            for token in tokens {
                var segment = AttributedString(token.text)
                applyHighlight(for: token, styles: highlightStyles, palette: palette, to: &segment)
                attributed.append(segment)
            }
            return attributed
        }

        var tokenRanges: [(token: TextToken, start: Int, end: Int)] = []
        tokenRanges.reserveCapacity(tokens.count)
        var cursor = 0
        for token in tokens {
            let len = token.text.count
            tokenRanges.append((token, cursor, cursor + len))
            cursor += len
        }

        var attributed = AttributedString()
        var tokIdx = 0
        for run in unit.runs {
            let runStart = run.start
            let runEnd = run.start + run.length
            switch run.kind {
            case .code:
                var seg = AttributedString(" \(run.text) ")
                seg.font = .system(size: fontSize * 0.84, weight: .regular, design: .monospaced)
                seg.backgroundColor = theme.richCodeBackground
                attributed.append(seg)
            case .math:
                var seg = AttributedString(" \(run.text) ")
                seg.font = .system(size: fontSize * 0.94, weight: .regular, design: .serif).italic()
                seg.backgroundColor = palette.bgSurfaceSoft
                attributed.append(seg)
            case .link(let url):
                var seg = AttributedString(run.text)
                seg.foregroundColor = theme.richLinkColor
                seg.underlineStyle = .single
                if let parsed = URL(string: url) {
                    seg.link = parsed
                }
                applyTextStyle(RichTextStyle(bold: run.bold, italic: run.italic, strike: run.strike), fontSize: fontSize, baseWeight: baseWeight, to: &seg)
                attributed.append(seg)
            case .text:
                let style = RichTextStyle(bold: run.bold, italic: run.italic, strike: run.strike)
                while tokIdx < tokenRanges.count && tokenRanges[tokIdx].end <= runStart {
                    tokIdx += 1
                }
                var scan = tokIdx
                while scan < tokenRanges.count && tokenRanges[scan].start < runEnd {
                    let entry = tokenRanges[scan]
                    let ovStart = max(entry.start, runStart)
                    let ovEnd = min(entry.end, runEnd)
                    if ovEnd > ovStart {
                        let chars = Array(entry.token.text)
                        let sub = String(chars[(ovStart - entry.start)..<(ovEnd - entry.start)])
                        var seg = AttributedString(sub)
                        applyTextStyle(style, fontSize: fontSize, baseWeight: baseWeight, to: &seg)
                        applyHighlight(for: entry.token, styles: highlightStyles, palette: palette, to: &seg)
                        attributed.append(seg)
                    }
                    if entry.end <= runEnd { tokIdx = scan + 1 }
                    scan += 1
                }
            }
        }
        return attributed
    }

    private static func applyTextStyle(_ style: RichTextStyle, fontSize: CGFloat, baseWeight: Font.Weight, to segment: inout AttributedString) {
        if style.bold || style.italic {
            let weight: Font.Weight = style.bold ? .bold : baseWeight
            var font = Font.system(size: fontSize, weight: weight, design: .serif)
            if style.italic { font = font.italic() }
            segment.font = font
        }
        if style.strike {
            segment.strikethroughStyle = .single
        }
    }

    private static func applyHighlight(
        for token: TextToken,
        styles: [Int: HighlightStyle],
        palette: ThemePalette,
        to segment: inout AttributedString
    ) {
        guard (token.isWord || token.isNumeric), let style = styles[token.id] else { return }
        switch style {
        case .cramStaged:
            segment.backgroundColor = palette.hlCramBg
        case .unknown:
            segment.backgroundColor = palette.hlUnknownBg
        case .learning:
            segment.backgroundColor = palette.hlLearningBg
        case .properNoun:
            segment.underlineStyle = Text.LineStyle(pattern: .dash, color: palette.hlProperLine)
        case .posFamily:
            segment.underlineStyle = Text.LineStyle(pattern: .dash, color: palette.hlPosFamilyLine)
        case .related:
            segment.underlineStyle = Text.LineStyle(pattern: .dash, color: palette.hlRelatedLine)
        case .mastered, .none:
            break
        }
    }
}

// MARK: - Rich Focused Inline Sentence View

final class SentenceDragStateBox: @unchecked Sendable {
    let clusterRectBox = WrappingFlowRectBox()
    var coordinator = FocusedSentenceSelectionCoordinator()
    var isPointerActive: Bool = false

    func resolvePieceRects(clusters: [RichTokenCluster]) -> [Int: CGRect] {
        let clusterRects = clusterRectBox.rects
        var next: [Int: CGRect] = [:]
        next.reserveCapacity(clusters.count * 2)
        let count = min(clusterRects.count, clusters.count)
        for i in 0..<count {
            let rect = clusterRects[i]
            let pieces = clusters[i].pieces
            if pieces.count == 1 {
                next[pieces[0].pieceIndex] = rect
            } else if !pieces.isEmpty {
                let weights = pieces.map { max(1, $0.sourceUTF16Range?.count ?? 1) }
                let totalWeight = CGFloat(weights.reduce(0, +))
                var cursorX = rect.minX
                for (j, piece) in pieces.enumerated() {
                    let frac = CGFloat(weights[j]) / totalWeight
                    let w = (j == pieces.count - 1) ? max(0, rect.maxX - cursorX) : rect.width * frac
                    next[piece.pieceIndex] = CGRect(x: cursorX, y: rect.minY, width: w, height: rect.height)
                    cursorX += w
                }
            }
        }
        return next
    }
}

struct RichInlineSentenceView: View {
    @Environment(\.interfaceScale) private var uiScale

    let clusters: [RichTokenCluster]
    let highlightStyles: [Int: HighlightStyle]
    let selectedTokenIds: Set<Int>
    var spanHighlight: SentenceSpanHighlightSpec = .empty
    var unitIndex: Int = 0
    var sentenceText: String = ""
    var isDragSelectEnabled: Bool = false
    var dragSelectionRange: FocusedSentenceSelectionRange? = nil
    var dragState: SentenceDragStateBox? = nil
    var onDragSelectionChanged: ((FocusedSentenceSelectionRange?) -> Void)? = nil
    var onHoverSentenceChanged: ((Bool) -> Void)? = nil
    let fontSize: CGFloat
    var unscaledFontSize: CGFloat? = nil
    let fontWeight: Font.Weight
    let isSerif: Bool
    let theme: AppTheme
    let palette: ThemePalette
    let onTapWord: (TextToken) -> Void
    let onOpenURL: (String) -> Void

    @State private var localTokenRects: [Int: CGRect] = [:]

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private func font(for style: RichTextStyle) -> Font {
        let weight: Font.Weight = style.bold ? .bold : fontWeight
        var base: Font = isSerif
            ? .system(size: fontSize, weight: weight, design: .serif)
            : .system(size: fontSize, weight: weight)
        if style.italic {
            base = base.italic()
        }
        return base
    }

    private func isClusterBridgeDimmed(_ cluster: RichTokenCluster) -> Bool {
        guard !spanHighlight.bridgeTokenIds.isEmpty else { return false }
        for indexed in cluster.pieces {
            if case .word(let tok, _) = indexed.piece, spanHighlight.bridgeTokenIds.contains(tok.id) {
                return true
            }
        }
        return false
    }

    var body: some View {
        let mergedIds = spanHighlight.allMergedTokenIds
        let needsLocalRects = spanHighlight.hasAnyMergedSpan

        WrappingFlowLayout(
            horizontalSpacing: max(s.pt(4), fontSize * 0.27),
            verticalSpacing: fontSize * 0.34,
            rectBox: isDragSelectEnabled ? dragState?.clusterRectBox : nil
        ) {
            ForEach(clusters) { cluster in
                let clusterBridgeDim = isClusterBridgeDimmed(cluster)
                HStack(spacing: 0) {
                    ForEach(cluster.pieces) { indexed in
                        let inDragSelection = dragSelectionRange?.contains(indexed.pieceIndex) ?? false
                        pieceView(
                            indexed.piece,
                            mergedIds: mergedIds,
                            needsLocalRects: needsLocalRects,
                            inDragSelection: inDragSelection,
                            clusterBridgeDim: clusterBridgeDim
                        )
                    }
                }
            }
        }
        .coordinateSpace(name: "sentenceLocal")
        .background {
            if needsLocalRects {
                MergedSpanPillsBackground(
                    tokenRects: localTokenRects,
                    spec: spanHighlight,
                    palette: palette
                )
            }
        }
        .background {
            if isDragSelectEnabled, dragSelectionRange != nil, let dragState {
                SelectionRangeHighlightBackground(
                    pieceRects: dragState.resolvePieceRects(clusters: clusters),
                    selectionRange: dragSelectionRange,
                    palette: palette
                )
            }
        }
        .onHover { hovering in
            if isDragSelectEnabled {
                onHoverSentenceChanged?(hovering)
            }
        }
        .simultaneousGesture(
            DragGesture(
                minimumDistance: FocusedSentenceSelectionCoordinator.dragDistanceThreshold,
                coordinateSpace: .named("sentenceLocal")
            )
            .onChanged { value in
                guard isDragSelectEnabled else { return }
                handleDragChanged(value)
            }
            .onEnded { value in
                guard isDragSelectEnabled else { return }
                handleDragEnded(value)
            }
        )
        .onPreferenceChange(LocalTokenRectsPreferenceKey.self) { rects in
            if localTokenRects != rects {
                localTokenRects = rects
            }
        }
    }

    @ViewBuilder
    private func pieceView(
        _ piece: RichTokenPiece,
        mergedIds: Set<Int>,
        needsLocalRects: Bool,
        inDragSelection: Bool,
        clusterBridgeDim: Bool
    ) -> some View {
        switch piece {
        case .word(let token, let style):
            let inMerged = mergedIds.contains(token.id)
            let isBridge = spanHighlight.bridgeTokenIds.contains(token.id)
            let phraseSegIdx = spanHighlight.phraseSegmentIndex(for: token.id)
            let isCorefPron = spanHighlight.corefPronounTokenId == token.id
            let isCorefTarget = spanHighlight.corefAntecedentTokenIds.contains(token.id)

            WordTokenView(
                token: token,
                style: highlightStyles[token.id] ?? .none,
                isSelected: selectedTokenIds.contains(token.id),
                suppressBoxDecoration: inMerged || inDragSelection,
                dimmedOpacity: isBridge ? 0.34 : 1.0,
                font: font(for: style),
                strike: style.strike,
                palette: palette,
                onTap: {
                    onTapWord(token)
                }
            )
            .background {
                if needsLocalRects && inMerged {
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: LocalTokenRectsPreferenceKey.self,
                            value: [token.id: geo.frame(in: .named("sentenceLocal"))]
                        )
                    }
                }
            }
            .background {
                if phraseSegIdx != nil || isCorefPron || isCorefTarget {
                    GeometryReader { geo in
                        let stageRect = geo.frame(in: .named("readerStage"))
                        Color.clear.preference(
                            key: ReaderGeometryPreferenceKey.self,
                            value: stageAnchors(
                                rect: stageRect,
                                tokenId: token.id,
                                phraseSegIdx: phraseSegIdx,
                                isCorefPron: isCorefPron,
                                isCorefTarget: isCorefTarget
                            )
                        )
                    }
                }
            }
        case .numeric(let token, let style):
            let hlStyle = highlightStyles[token.id] ?? .none
            let isSelected = selectedTokenIds.contains(token.id)
            if hlStyle != .none || isSelected {
                let inMerged = mergedIds.contains(token.id)
                WordTokenView(
                    token: token,
                    style: hlStyle,
                    isSelected: isSelected,
                    suppressBoxDecoration: inMerged || inDragSelection,
                    dimmedOpacity: clusterBridgeDim ? 0.34 : 1.0,
                    font: font(for: style),
                    strike: style.strike,
                    palette: palette,
                    onTap: {
                        onTapWord(token)
                    }
                )
                .background {
                    if needsLocalRects && inMerged {
                        GeometryReader { geo in
                            Color.clear.preference(
                                key: LocalTokenRectsPreferenceKey.self,
                                value: [token.id: geo.frame(in: .named("sentenceLocal"))]
                            )
                        }
                    }
                }
            } else {
                Text(token.text)
                    .font(font(for: style))
                    .strikethrough(style.strike)
                    .foregroundStyle(palette.inkPrimary)
                    .opacity(clusterBridgeDim ? 0.34 : 1.0)
            }
        case .punctuation(_, let str, let style):
            Text(str)
                .font(font(for: style))
                .strikethrough(style.strike)
                .foregroundStyle(palette.inkPrimary)
                .opacity(clusterBridgeDim ? 0.34 : 1.0)
        case .inlineCode(_, let code):
            Text(code)
                .font(.system(size: max(s.fontSize(12), fontSize * 0.80), weight: .regular, design: .monospaced))
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, s.pt(6))
                .padding(.vertical, s.pt(2))
                .background(theme.richCodeBackground, in: RoundedRectangle(cornerRadius: s.pt(5)))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(5))
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
        case .inlineMath(_, let latex):
            OfflineInlineMathWebView(
                latex: latex,
                fontSize: unscaledFontSize ?? (fontSize / max(0.5, uiScale)),
                theme: theme,
                palette: palette
            )
        case .inlineLink(_, let label, let url, let style):
            RichInlineLinkPieceView(
                label: label,
                font: font(for: style),
                strike: style.strike,
                color: theme.richLinkColor,
                onOpen: {
                    onOpenURL(url)
                }
            )
        }
    }

    private func handleDragChanged(_ value: DragGesture.Value) {
        guard let dragState else { return }
        let rects = dragState.resolvePieceRects(clusters: clusters)
        if !dragState.isPointerActive {
            dragState.isPointerActive = true
            dragState.coordinator.beginPointerDown(
                at: value.startLocation,
                unitIndex: unitIndex,
                pieceRects: rects
            )
        }
        let updatedRange = dragState.coordinator.updatePointerDrag(
            to: value.location,
            pieceRects: rects
        )
        if dragState.coordinator.isDraggingSelection {
            onDragSelectionChanged?(updatedRange)
        }
    }

    private func handleDragEnded(_ value: DragGesture.Value) {
        guard let dragState else { return }
        let rects = dragState.resolvePieceRects(clusters: clusters)
        if !dragState.isPointerActive {
            dragState.coordinator.beginPointerDown(
                at: value.startLocation,
                unitIndex: unitIndex,
                pieceRects: rects
            )
        }
        dragState.isPointerActive = false
        let resolution = dragState.coordinator.endPointer(
            at: value.location,
            pieceRects: rects
        )
        switch resolution {
        case .shortTap(let pieceIndex):
            onDragSelectionChanged?(nil)
            guard let tappedPiece = RichTokenCluster.piece(at: pieceIndex, in: clusters) else { return }
            switch tappedPiece {
            case .word(let token, _):
                onTapWord(token)
            case .numeric(let token, _):
                let hlStyle = highlightStyles[token.id] ?? .none
                if hlStyle != .none || selectedTokenIds.contains(token.id) {
                    onTapWord(token)
                }
            case .inlineLink(_, _, let url, _):
                onOpenURL(url)
            case .punctuation, .inlineCode, .inlineMath:
                break
            }
        case .dragSelection(let range):
            onDragSelectionChanged?(range)
        case .cleared:
            onDragSelectionChanged?(nil)
        }
    }

    private func stageAnchors(
        rect: CGRect,
        tokenId: Int,
        phraseSegIdx: Int?,
        isCorefPron: Bool,
        isCorefTarget: Bool
    ) -> [ReaderGeomAnchor: CGRect] {
        var map: [ReaderGeomAnchor: CGRect] = [:]
        if let seg = phraseSegIdx {
            map[.phraseSegmentToken(segmentIndex: seg, tokenId: tokenId)] = rect
        }
        if isCorefPron {
            map[.corefPronoun] = rect
        }
        if isCorefTarget {
            map[.corefTargetToken(tokenId)] = rect
        }
        return map
    }
}

private struct RichInlineLinkPieceView: View {
    let label: String
    let font: Font
    let strike: Bool
    let color: Color
    let onOpen: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Text(label)
            .font(font)
            .strikethrough(strike)
            .underline(true, color: color.opacity(isHovered ? 1.0 : 0.72))
            .foregroundStyle(color)
            .contentShape(Rectangle())
            .pointingHandHover { isHovered = $0 }
            .onTapGesture(perform: onOpen)
    }
}

// MARK: - Skipped Visual Blocks (Code, Table, HR, Pure URL, Image, Math, Mermaid)

struct RichVisualBlockView: View, Equatable {
    let block: ArticleBlock
    let articleId: String
    let baseBodySize: CGFloat
    var interfaceScale: CGFloat = 1.0
    let theme: AppTheme
    let palette: ThemePalette
    let imageFileURL: URL?
    let onOpenURL: (String) -> Void

    private var s: InterfaceScaler { InterfaceScaler(interfaceScale) }

    nonisolated static func == (lhs: RichVisualBlockView, rhs: RichVisualBlockView) -> Bool {
        lhs.block == rhs.block &&
        lhs.articleId == rhs.articleId &&
        lhs.baseBodySize == rhs.baseBodySize &&
        lhs.interfaceScale == rhs.interfaceScale &&
        lhs.theme == rhs.theme &&
        lhs.imageFileURL == rhs.imageFileURL
    }

    var body: some View {
        Group {
            switch block {
            case .codeBlock(let language, let code):
                codeBlockView(language: language, code: code)
            case .table(let header, let rows):
                tableBlockView(header: header, rows: rows)
            case .thematicBreak:
                Divider()
                    .overlay(palette.borderStrong)
                    .padding(.vertical, s.pt(22))
            case .linkBlock(let url):
                standaloneLinkBlockView(url: url)
            case .image(let source, _, let caption):
                imageBlockView(source: source, caption: caption)
            case .mathBlock(let latex):
                OfflineRichBlockWebView(
                    mode: .mathBlock,
                    title: "數學公式",
                    source: latex,
                    baseBodySize: baseBodySize,
                    theme: theme,
                    palette: palette
                )
            case .mermaidBlock(let source):
                OfflineRichBlockWebView(
                    mode: .mermaidBlock,
                    title: "Mermaid 圖表",
                    source: source,
                    baseBodySize: baseBodySize,
                    theme: theme,
                    palette: palette
                )
            case .heading, .paragraph, .list, .blockquote:
                EmptyView()
            }
        }
        .padding(.horizontal, s.pt(18))
    }

    private func codeBlockView(language: String?, code: String) -> some View {
        let label = (language?.isEmpty == false) ? "程式碼區塊 · \(language!)" : "程式碼區塊"
        return SkippedVisualBlockContainer(title: label, palette: palette) {
            ScrollView(.horizontal, showsIndicators: true) {
                Text(code)
                    .font(s.font(max(13, baseBodySize * 0.72), design: .monospaced))
                    .foregroundStyle(palette.inkPrimary)
                    .lineSpacing(s.pt(4))
                    .textSelection(.enabled)
                    .padding(.horizontal, s.pt(16))
                    .padding(.vertical, s.pt(14))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(theme.richCodeBackground)
        }
    }

    private func tableBlockView(header: [String], rows: [[String]]) -> some View {
        let colCount = max(header.count, rows.map(\.count).max() ?? 0)
        return SkippedVisualBlockContainer(title: "表格", palette: palette) {
            ScrollView(.horizontal, showsIndicators: true) {
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                    if !header.isEmpty {
                        GridRow {
                            ForEach(0..<colCount, id: \.self) { col in
                                let text = col < header.count ? InlineParser.plainText(header[col]) : ""
                                Text(text)
                                    .font(s.font(max(13.5, baseBodySize * 0.74), weight: .semibold))
                                    .foregroundStyle(palette.inkPrimary)
                                    .textSelection(.enabled)
                                    .padding(.horizontal, s.pt(14))
                                    .padding(.vertical, s.pt(10))
                                    .frame(minWidth: s.pt(110), maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .background(palette.bgSurfaceSoft)
                    }

                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        Divider().overlay(palette.borderHairline)
                        GridRow {
                            ForEach(0..<colCount, id: \.self) { col in
                                let cell = col < row.count ? row[col] : ""
                                Text(tableCellAttributedText(cell))
                                    .font(s.font(max(13.5, baseBodySize * 0.74)))
                                    .foregroundStyle(palette.inkSecondary)
                                    .textSelection(.enabled)
                                    .padding(.horizontal, s.pt(14))
                                    .padding(.vertical, s.pt(9))
                                    .frame(minWidth: s.pt(110), maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .background(palette.bgSurface)
                    }
                }
            }
        }
    }

    private func tableCellAttributedText(_ raw: String) -> AttributedString {
        let runs = InlineParser.parse(raw)
        var out = AttributedString()
        for run in runs {
            var seg = AttributedString(run.text)
            if run.bold { seg.inlinePresentationIntent = .stronglyEmphasized }
            if run.italic { seg.inlinePresentationIntent = .emphasized }
            if run.strike { seg.strikethroughStyle = .single }
            if case .code = run.kind {
                seg.font = s.font(max(12.5, baseBodySize * 0.70), design: .monospaced)
                seg.backgroundColor = theme.richCodeBackground
            } else if case .link(let url) = run.kind {
                seg.foregroundColor = theme.richLinkColor
                seg.underlineStyle = .single
                if let parsed = URL(string: url) { seg.link = parsed }
            }
            out.append(seg)
        }
        return out
    }

    private func standaloneLinkBlockView(url: String) -> some View {
        HStack(spacing: s.pt(12)) {
            HStack(spacing: s.pt(6)) {
                Button {
                    onOpenURL(url)
                } label: {
                    Image(systemName: "link")
                        .font(s.icon(12.5, weight: .medium))
                        .foregroundStyle(theme.richLinkColor)
                }
                .buttonStyle(.plain)
                .pointingHandHover()
                .help("在預設瀏覽器開啟連結")

                Text(url)
                    .font(s.font(14))
                    .foregroundStyle(theme.richLinkColor)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }

            Spacer(minLength: s.pt(8))

            Button {
                onOpenURL(url)
            } label: {
                HStack(spacing: s.pt(4)) {
                    Image(systemName: "arrow.up.right.square")
                        .font(s.icon(11.5, weight: .medium))
                    Text("開啟")
                        .font(s.font(12, weight: .medium))
                }
                .foregroundStyle(palette.inkSecondary)
                .padding(.horizontal, s.pt(8))
                .padding(.vertical, s.pt(3.5))
                .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(6)))
            }
            .buttonStyle(.plain)
            .pointingHandHover()
            .fixedSize()
            .help("在預設瀏覽器開啟連結")
        }
        .padding(.horizontal, s.pt(14))
        .padding(.vertical, s.pt(11))
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(8)))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(8))
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .padding(.vertical, s.pt(12))
    }

    private func imageBlockView(source: String, caption: String?) -> some View {
        // Left-aligned, NO white outer frame or border (per spec & #33).
        VStack(alignment: .leading, spacing: s.pt(8)) {
            if let fileURL = imageFileURL,
               let nsImage = ArticleNSImageCache.image(at: fileURL) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: s.pt(820), maxHeight: s.pt(560), alignment: .leading)
            } else {
                HStack(spacing: s.pt(8)) {
                    Image(systemName: "photo")
                        .font(s.icon(14, weight: .regular))
                        .foregroundStyle(palette.inkMuted)
                    Text("圖片無法載入")
                        .font(s.font(13, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                }
                .padding(.vertical, s.pt(8))
            }

            if let caption, !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(caption)
                    .font(s.font(13))
                    .foregroundStyle(palette.inkMuted)
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, s.pt(16))
    }
}

enum ArticleNSImageCache {
    static let maxPixelWidth: CGFloat = 1640
    static let maxPixelHeight: CGFloat = 1120

    private nonisolated(unsafe) static let cache: NSCache<NSURL, NSImage> = {
        let c = NSCache<NSURL, NSImage>()
        c.countLimit = 32
        c.totalCostLimit = 48 * 1024 * 1024
        return c
    }()

    static func clear() {
        cache.removeAllObjects()
    }

    private static let inFlightLock = NSLock()
    private nonisolated(unsafe) static var inFlightURLs: Set<URL> = []

    static func prewarm(urls: [URL]) {
        let uncached = urls.filter { cache.object(forKey: $0 as NSURL) == nil }
        guard !uncached.isEmpty else { return }
        Task.detached(priority: .userInitiated) {
            await withTaskGroup(of: Void.self) { group in
                let maxConcurrent = 4
                var nextIdx = 0
                while nextIdx < min(maxConcurrent, uncached.count) {
                    let url = uncached[nextIdx]
                    nextIdx += 1
                    group.addTask { _ = decodeAndCache(at: url) }
                }
                while await group.next() != nil {
                    if nextIdx < uncached.count {
                        let url = uncached[nextIdx]
                        nextIdx += 1
                        group.addTask { _ = decodeAndCache(at: url) }
                    }
                }
            }
        }
    }

    static func image(at url: URL) -> NSImage? {
        decodeAndCache(at: url)
    }

    private static func decodeAndCache(at url: URL) -> NSImage? {
        let key = url as NSURL
        if let hit = cache.object(forKey: key) { return hit }
        let shouldProceed: Bool = inFlightLock.withLock {
            if inFlightURLs.contains(url) { return false }
            inFlightURLs.insert(url)
            return true
        }
        if !shouldProceed {
            // Another worker is decoding this exact URL; decode directly only if called synchronously on main thread.
            if !Thread.isMainThread { return nil }
        }
        defer {
            if shouldProceed {
                inFlightLock.withLock { _ = inFlightURLs.remove(url) }
            }
        }
        let sourceOpts: CFDictionary = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOpts) else { return nil }

        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let pixelW = CGFloat((props?[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0)
        let pixelH = CGFloat((props?[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 0)

        let cgImage: CGImage?
        if pixelW > maxPixelWidth || pixelH > maxPixelHeight {
            let scale = min(maxPixelWidth / pixelW, maxPixelHeight / pixelH)
            let targetMaxPixel = max(1, Int(ceil(max(pixelW, pixelH) * scale)))
            let thumbOpts: CFDictionary = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: targetMaxPixel
            ] as CFDictionary
            cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts)
        } else {
            let decodeOpts: CFDictionary = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
            cgImage = CGImageSourceCreateImageAtIndex(source, 0, decodeOpts)
        }

        guard let finalCG = cgImage else {
            guard let fallback = NSImage(contentsOf: url) else { return nil }
            cache.setObject(fallback, forKey: key)
            return fallback
        }
        let image = NSImage(cgImage: finalCG, size: NSSize(width: finalCG.width, height: finalCG.height))
        let byteCost = max(1, finalCG.bytesPerRow * finalCG.height)
        cache.setObject(image, forKey: key, cost: byteCost)
        return image
    }
}

enum ExternalLinkOpener {
    static func open(_ rawURL: String) {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}
