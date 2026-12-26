import SwiftUI
import ReadingCore

// MARK: - Shared Scheme 2 Token Drag Selection Core (#194)

protocol DragSelectablePiece {
    var pieceIndex: Int { get }
    var sourceUTF16Range: Range<Int>? { get }
}

protocol DragSelectableCluster {
    associatedtype Piece: DragSelectablePiece
    var dragSelectablePieces: [Piece] { get }
}

/// Shared drag-selection state, cached piece-rect resolver, and deduplicated pointer state machine
/// used by both focused sentences (`RichInlineSentenceView`) and lookup examples (`InteractiveSentenceTokensView`).
final class TokenDragSelectionBox: @unchecked Sendable {
    let clusterRectBox = WrappingFlowRectBox()
    var coordinator = FocusedSentenceSelectionCoordinator()
    var isPointerActive: Bool = false

    private var lastReportedRange: FocusedSentenceSelectionRange? = nil
    private var hasReportedInitialDragRange: Bool = false
    private var cachedClusterRects: [CGRect] = []
    private var cachedClusterSignature: Int = 0
    private var cachedPieceRects: [Int: CGRect] = [:]

    static func adjustedLocalPoint(_ point: CGPoint, hitSlop: EdgeInsets) -> CGPoint {
        CGPoint(x: point.x - hitSlop.leading, y: point.y - hitSlop.top)
    }

    func clearSelection() {
        coordinator.clearSelection()
        isPointerActive = false
        lastReportedRange = nil
        hasReportedInitialDragRange = false
    }

    func resolvePieceRects<C: DragSelectableCluster>(clusters: [C]) -> [Int: CGRect] {
        let clusterRects = clusterRectBox.rects
        let signature = Self.clusterSignature(for: clusters)
        if signature == cachedClusterSignature && clusterRects == cachedClusterRects {
            return cachedPieceRects
        }

        var next: [Int: CGRect] = [:]
        next.reserveCapacity(clusters.count * 2)
        let count = min(clusterRects.count, clusters.count)
        for i in 0..<count {
            let rect = clusterRects[i]
            let pieces = clusters[i].dragSelectablePieces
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
        cachedClusterRects = clusterRects
        cachedClusterSignature = signature
        cachedPieceRects = next
        return next
    }

    func handleDragChanged<C: DragSelectableCluster>(
        startLocation: CGPoint,
        location: CGPoint,
        unitIndex: Int,
        clusters: [C],
        currentSelectionRange: FocusedSentenceSelectionRange?,
        onSelectionChanged: ((FocusedSentenceSelectionRange?) -> Void)?
    ) {
        let rects = resolvePieceRects(clusters: clusters)
        if !isPointerActive {
            isPointerActive = true
            lastReportedRange = currentSelectionRange
            hasReportedInitialDragRange = false
            coordinator.beginPointerDown(
                at: startLocation,
                unitIndex: unitIndex,
                pieceRects: rects
            )
        }
        let updatedRange = coordinator.updatePointerDrag(
            to: location,
            pieceRects: rects
        )
        guard coordinator.isDraggingSelection else { return }
        if !hasReportedInitialDragRange || updatedRange != lastReportedRange {
            hasReportedInitialDragRange = true
            lastReportedRange = updatedRange
            onSelectionChanged?(updatedRange)
        }
    }

    func handleDragEnded<C: DragSelectableCluster>(
        startLocation: CGPoint,
        location: CGPoint,
        unitIndex: Int,
        clusters: [C],
        currentSelectionRange: FocusedSentenceSelectionRange?,
        onSelectionChanged: ((FocusedSentenceSelectionRange?) -> Void)?,
        onShortTap: (Int) -> Void
    ) {
        let rects = resolvePieceRects(clusters: clusters)
        if !isPointerActive {
            lastReportedRange = currentSelectionRange
            coordinator.beginPointerDown(
                at: startLocation,
                unitIndex: unitIndex,
                pieceRects: rects
            )
        }
        isPointerActive = false
        hasReportedInitialDragRange = false

        let resolution = coordinator.endPointer(
            at: location,
            pieceRects: rects
        )
        switch resolution {
        case .shortTap(let pieceIndex):
            if currentSelectionRange != nil || lastReportedRange != nil {
                lastReportedRange = nil
                onSelectionChanged?(nil)
            }
            onShortTap(pieceIndex)
        case .dragSelection(let range):
            if range != lastReportedRange || range != currentSelectionRange {
                lastReportedRange = range
                onSelectionChanged?(range)
            }
        case .cleared:
            if currentSelectionRange != nil || lastReportedRange != nil {
                lastReportedRange = nil
                onSelectionChanged?(nil)
            }
        }
    }

    private static func clusterSignature<C: DragSelectableCluster>(for clusters: [C]) -> Int {
        var hasher = Hasher()
        hasher.combine(clusters.count)
        for cluster in clusters {
            let pieces = cluster.dragSelectablePieces
            hasher.combine(pieces.count)
            for piece in pieces {
                hasher.combine(piece.pieceIndex)
                hasher.combine(piece.sourceUTF16Range?.lowerBound)
                hasher.combine(piece.sourceUTF16Range?.upperBound)
            }
        }
        return hasher.finalize()
    }
}

typealias SentenceDragStateBox = TokenDragSelectionBox
typealias TokenSentenceDragStateBox = TokenDragSelectionBox

// MARK: - Shared Drag-Selection View Modifier

private struct TokenSentenceDragSelectionModifier<C: DragSelectableCluster>: ViewModifier {
    let coordinateSpaceName: String
    let clusters: [C]
    let unitIndex: Int
    let isDragSelectEnabled: Bool
    let dragSelectionRange: FocusedSentenceSelectionRange?
    let dragState: TokenDragSelectionBox?
    let palette: ThemePalette
    let hitSlop: EdgeInsets
    let preserveLayout: Bool
    let onDragSelectionChanged: ((FocusedSentenceSelectionRange?) -> Void)?
    let onHoverSentenceChanged: ((Bool) -> Void)?
    let onShortTapPiece: (Int) -> Void

    private var appliedPadding: EdgeInsets {
        (isDragSelectEnabled || !preserveLayout) ? hitSlop : EdgeInsets()
    }

    func body(content: Content) -> some View {
        let slop = appliedPadding
        let gestureSpaceName = "\(coordinateSpaceName)_hitSlop"
        let interactive = content
            .frame(maxWidth: .infinity, alignment: .leading)
            .coordinateSpace(name: coordinateSpaceName)
            .background {
                if isDragSelectEnabled, dragSelectionRange != nil, let dragState {
                    SelectionRangeHighlightBackground(
                        pieceRects: dragState.resolvePieceRects(clusters: clusters),
                        selectionRange: dragSelectionRange,
                        palette: palette
                    )
                }
            }
            .padding(slop)
            .contentShape(Rectangle())
            .coordinateSpace(name: gestureSpaceName)
            .onHover { hovering in
                if isDragSelectEnabled {
                    onHoverSentenceChanged?(hovering)
                }
            }
            .gesture(
                DragGesture(
                    minimumDistance: 0,
                    coordinateSpace: .named(gestureSpaceName)
                )
                .onChanged { value in
                    guard isDragSelectEnabled, let dragState else { return }
                    dragState.handleDragChanged(
                        startLocation: TokenDragSelectionBox.adjustedLocalPoint(value.startLocation, hitSlop: slop),
                        location: TokenDragSelectionBox.adjustedLocalPoint(value.location, hitSlop: slop),
                        unitIndex: unitIndex,
                        clusters: clusters,
                        currentSelectionRange: dragSelectionRange,
                        onSelectionChanged: onDragSelectionChanged
                    )
                }
                .onEnded { value in
                    guard isDragSelectEnabled, let dragState else { return }
                    dragState.handleDragEnded(
                        startLocation: TokenDragSelectionBox.adjustedLocalPoint(value.startLocation, hitSlop: slop),
                        location: TokenDragSelectionBox.adjustedLocalPoint(value.location, hitSlop: slop),
                        unitIndex: unitIndex,
                        clusters: clusters,
                        currentSelectionRange: dragSelectionRange,
                        onSelectionChanged: onDragSelectionChanged,
                        onShortTap: onShortTapPiece
                    )
                },
                including: isDragSelectEnabled ? .all : .none
            )
        if preserveLayout {
            interactive.padding(
                EdgeInsets(
                    top: -slop.top,
                    leading: -slop.leading,
                    bottom: -slop.bottom,
                    trailing: -slop.trailing
                )
            )
        } else {
            interactive
        }
    }
}

extension View {
    func tokenSentenceDragSelection<C: DragSelectableCluster>(
        coordinateSpaceName: String,
        clusters: [C],
        unitIndex: Int,
        isDragSelectEnabled: Bool,
        dragSelectionRange: FocusedSentenceSelectionRange?,
        dragState: TokenDragSelectionBox?,
        palette: ThemePalette,
        hitSlop: EdgeInsets = EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12),
        preserveLayout: Bool = true,
        onDragSelectionChanged: ((FocusedSentenceSelectionRange?) -> Void)?,
        onHoverSentenceChanged: ((Bool) -> Void)?,
        onShortTapPiece: @escaping (Int) -> Void
    ) -> some View {
        modifier(
            TokenSentenceDragSelectionModifier(
                coordinateSpaceName: coordinateSpaceName,
                clusters: clusters,
                unitIndex: unitIndex,
                isDragSelectEnabled: isDragSelectEnabled,
                dragSelectionRange: dragSelectionRange,
                dragState: dragState,
                palette: palette,
                hitSlop: hitSlop,
                preserveLayout: preserveLayout,
                onDragSelectionChanged: onDragSelectionChanged,
                onHoverSentenceChanged: onHoverSentenceChanged,
                onShortTapPiece: onShortTapPiece
            )
        )
    }
}

// MARK: - Lookup Example Tokenization & Highlight Cache (#194)

struct LookupExampleRenderData {
    let tokens: [TextToken]
    let clusters: [TokenCluster]
    let pieces: [FocusedSentenceDragPiece]
    let accentHighlightTokenIds: Set<Int>
}

@MainActor
enum LookupExampleRenderCache {
    private struct Key: Hashable {
        let exampleEn: String
        let lemma: String
        let surfaceForms: [String]
        let inflections: [String]
    }

    private static var cache: [Key: LookupExampleRenderData] = [:]
    private static let maxEntries = 256

    static func clear() {
        cache.removeAll(keepingCapacity: false)
    }

    static func resolve(
        exampleEn: String,
        lemma: String,
        surfaceForms: [String],
        inflections: [String],
        tokenize: (String) -> [TextToken],
        resolveLemma: (String) -> String
    ) -> LookupExampleRenderData {
        let key = Key(
            exampleEn: exampleEn,
            lemma: lemma,
            surfaceForms: surfaceForms,
            inflections: inflections
        )
        if let hit = cache[key] {
            return hit
        }
        let tokens = tokenize(exampleEn)
        let clusters = TokenCluster.build(from: tokens)
        let pieces = TokenCluster.dragPieces(from: clusters)
        let accentIds = withoutActuallyEscaping(resolveLemma) { escapingResolveLemma in
            ExampleHighlightHelper.matchedEnglishTokenIds(
                tokens: tokens,
                lemma: lemma,
                surfaceForms: surfaceForms,
                inflections: inflections,
                resolveLemma: escapingResolveLemma
            )
        }
        let data = LookupExampleRenderData(
            tokens: tokens,
            clusters: clusters,
            pieces: pieces,
            accentHighlightTokenIds: accentIds
        )
        if cache.count >= maxEntries {
            cache.removeAll(keepingCapacity: false)
        }
        cache[key] = data
        return data
    }
}

// MARK: - Tokenized Interactive Sentence View

struct InteractiveSentenceTokensView: View {
    @Environment(\.interfaceScale) private var uiScale

    let clusters: [TokenCluster]
    let sentenceText: String
    let unitIndex: Int
    let highlightStyles: [Int: HighlightStyle]
    let selectedTokenIds: Set<Int>
    let isDragSelectEnabled: Bool
    let dragSelectionRange: FocusedSentenceSelectionRange?
    let onDragSelectionChanged: ((FocusedSentenceSelectionRange?) -> Void)?
    let onHoverSentenceChanged: ((Bool) -> Void)?
    let fontSize: CGFloat
    let fontWeight: Font.Weight
    let isSerif: Bool
    let palette: ThemePalette
    let onTapWord: (TextToken) -> Void

    @State private var dragState = TokenDragSelectionBox()

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }
    private let accentHighlightTokenIds: Set<Int>

    init(
        clusters: [TokenCluster],
        sentenceText: String = "",
        unitIndex: Int = 0,
        highlightStyles: [Int: HighlightStyle],
        selectedTokenIds: Set<Int>,
        accentHighlightTokenIds: Set<Int> = [],
        isDragSelectEnabled: Bool = false,
        dragSelectionRange: FocusedSentenceSelectionRange? = nil,
        onDragSelectionChanged: ((FocusedSentenceSelectionRange?) -> Void)? = nil,
        onHoverSentenceChanged: ((Bool) -> Void)? = nil,
        fontSize: CGFloat,
        fontWeight: Font.Weight,
        isSerif: Bool,
        palette: ThemePalette,
        onTapWord: @escaping (TextToken) -> Void
    ) {
        self.clusters = clusters
        self.sentenceText = sentenceText
        self.unitIndex = unitIndex
        self.highlightStyles = highlightStyles
        self.selectedTokenIds = selectedTokenIds
        self.accentHighlightTokenIds = accentHighlightTokenIds
        self.isDragSelectEnabled = isDragSelectEnabled
        self.dragSelectionRange = dragSelectionRange
        self.onDragSelectionChanged = onDragSelectionChanged
        self.onHoverSentenceChanged = onHoverSentenceChanged
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.isSerif = isSerif
        self.palette = palette
        self.onTapWord = onTapWord
    }

    init(
        text: String,
        tokens: [TextToken],
        highlightStyles: [Int: HighlightStyle],
        selectedTokenIds: Set<Int> = [],
        accentHighlightTokenIds: Set<Int> = [],
        unitIndex: Int = 0,
        isDragSelectEnabled: Bool = false,
        dragSelectionRange: FocusedSentenceSelectionRange? = nil,
        onDragSelectionChanged: ((FocusedSentenceSelectionRange?) -> Void)? = nil,
        onHoverSentenceChanged: ((Bool) -> Void)? = nil,
        fontSize: CGFloat,
        fontWeight: Font.Weight,
        isSerif: Bool,
        isFocused: Bool,
        palette: ThemePalette,
        onTapWord: @escaping (TextToken) -> Void
    ) {
        self.clusters = TokenCluster.build(from: tokens)
        self.sentenceText = text
        self.unitIndex = unitIndex
        self.highlightStyles = highlightStyles
        self.selectedTokenIds = selectedTokenIds
        self.accentHighlightTokenIds = accentHighlightTokenIds
        self.isDragSelectEnabled = isDragSelectEnabled
        self.dragSelectionRange = dragSelectionRange
        self.onDragSelectionChanged = onDragSelectionChanged
        self.onHoverSentenceChanged = onHoverSentenceChanged
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.isSerif = isSerif
        self.palette = palette
        self.onTapWord = onTapWord
    }

    private var scaledFontSize: CGFloat {
        s.fontSize(fontSize)
    }

    private var textFont: Font {
        isSerif
            ? s.font(fontSize, weight: fontWeight, design: .serif)
            : s.font(fontSize, weight: fontWeight)
    }

    var body: some View {
        WrappingFlowLayout(
            horizontalSpacing: max(s.pt(4), scaledFontSize * 0.27),
            verticalSpacing: scaledFontSize * 0.34,
            rectBox: isDragSelectEnabled ? dragState.clusterRectBox : nil
        ) {
            ForEach(clusters) { cluster in
                HStack(spacing: 0) {
                    ForEach(cluster.pieces) { indexed in
                        let inDragSelection = dragSelectionRange?.contains(indexed.pieceIndex) ?? false
                        switch indexed.piece {
                        case .word(let token):
                            WordTokenView(
                                token: token,
                                style: highlightStyles[token.id] ?? .none,
                                isSelected: selectedTokenIds.contains(token.id),
                                isAccentHighlighted: accentHighlightTokenIds.contains(token.id),
                                suppressBoxDecoration: inDragSelection,
                                font: textFont,
                                palette: palette,
                                onTap: isDragSelectEnabled ? nil : { onTapWord(token) }
                            )
                        case .numeric(let token):
                            let hlStyle = highlightStyles[token.id] ?? .none
                            let isSelected = selectedTokenIds.contains(token.id)
                            if hlStyle != .none || isSelected {
                                WordTokenView(
                                    token: token,
                                    style: hlStyle,
                                    isSelected: isSelected,
                                    isAccentHighlighted: accentHighlightTokenIds.contains(token.id),
                                    suppressBoxDecoration: inDragSelection,
                                    font: textFont,
                                    palette: palette,
                                    onTap: isDragSelectEnabled ? nil : { onTapWord(token) }
                                )
                            } else {
                                Text(token.text)
                                    .font(textFont)
                                    .foregroundStyle(palette.inkPrimary)
                            }
                        case .punctuation(_, let str):
                            Text(str)
                                .font(textFont)
                                .foregroundStyle(palette.inkPrimary)
                        }
                    }
                }
            }
        }
        .tokenSentenceDragSelection(
            coordinateSpaceName: "exampleSentenceLocal",
            clusters: clusters,
            unitIndex: unitIndex,
            isDragSelectEnabled: isDragSelectEnabled,
            dragSelectionRange: dragSelectionRange,
            dragState: dragState,
            palette: palette,
            hitSlop: EdgeInsets(top: 6, leading: 12, bottom: 4, trailing: 12),
            onDragSelectionChanged: onDragSelectionChanged,
            onHoverSentenceChanged: onHoverSentenceChanged
        ) { pieceIndex in
            guard let tappedPiece = TokenCluster.piece(at: pieceIndex, in: clusters) else { return }
            switch tappedPiece {
            case .word(let token):
                onTapWord(token)
            case .numeric(let token):
                let hlStyle = highlightStyles[token.id] ?? .none
                if hlStyle != .none || selectedTokenIds.contains(token.id) {
                    onTapWord(token)
                }
            case .punctuation:
                break
            }
        }
    }
}

// MARK: - Token Pieces & Clusters

enum TokenPiece: Identifiable, Equatable {
    case word(TextToken)
    case numeric(TextToken)
    case punctuation(id: String, text: String)

    var id: String {
        switch self {
        case .word(let token): return "w_\(token.id)"
        case .numeric(let token): return "n_\(token.id)"
        case .punctuation(let id, _): return id
        }
    }
}

struct IndexedTokenPiece: Identifiable, Equatable, DragSelectablePiece {
    let pieceIndex: Int
    let sourceUTF16Range: Range<Int>?
    let piece: TokenPiece

    var id: String { piece.id }
}

struct TokenCluster: Identifiable, Equatable, DragSelectableCluster {
    let id: Int
    let pieces: [IndexedTokenPiece]

    var dragSelectablePieces: [IndexedTokenPiece] { pieces }

    /// Extracts flat selectable pieces for Scheme 2 example-sentence drag selection & copy reconstruction (#191).
    static func dragPieces(from clusters: [TokenCluster]) -> [FocusedSentenceDragPiece] {
        var result: [FocusedSentenceDragPiece] = []
        for cluster in clusters {
            for indexed in cluster.pieces {
                let text: String
                let tokenIndex: Int?
                let isWord: Bool
                switch indexed.piece {
                case .word(let token):
                    text = token.text
                    tokenIndex = token.id
                    isWord = true
                case .numeric(let token):
                    text = token.text
                    tokenIndex = token.id
                    isWord = false
                case .punctuation(_, let str):
                    text = str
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

    static func piece(at pieceIndex: Int, in clusters: [TokenCluster]) -> TokenPiece? {
        for cluster in clusters {
            for indexed in cluster.pieces where indexed.pieceIndex == pieceIndex {
                return indexed.piece
            }
        }
        return nil
    }

    /// Groups words with attached leading/trailing punctuation so commas/quotes never orphan on a new line,
    /// while recording sequential piece indices and UTF-16 source ranges for exact Scheme 2 drag selection.
    static func build(from tokens: [TextToken]) -> [TokenCluster] {
        var clusters: [TokenCluster] = []
        var currentPieces: [IndexedTokenPiece] = []
        var nextClusterId = 0
        var nextPieceIndex = 0
        var utf16Offset = 0

        func flush() {
            if !currentPieces.isEmpty {
                clusters.append(TokenCluster(id: nextClusterId, pieces: currentPieces))
                nextClusterId += 1
                currentPieces = []
            }
        }

        for token in tokens {
            let tokenUTF16Len = token.text.utf16.count
            if token.isWord {
                currentPieces.append(IndexedTokenPiece(
                    pieceIndex: nextPieceIndex,
                    sourceUTF16Range: utf16Offset..<(utf16Offset + tokenUTF16Len),
                    piece: .word(token)
                ))
                nextPieceIndex += 1
            } else if token.isNumeric {
                currentPieces.append(IndexedTokenPiece(
                    pieceIndex: nextPieceIndex,
                    sourceUTF16Range: utf16Offset..<(utf16Offset + tokenUTF16Len),
                    piece: .numeric(token)
                ))
                nextPieceIndex += 1
            } else {
                var run = ""
                var subIdx = 0
                var localOffset = utf16Offset
                var runStart = localOffset
                for ch in token.text {
                    let chLen = String(ch).utf16.count
                    if ch.isWhitespace {
                        if !run.isEmpty {
                            currentPieces.append(IndexedTokenPiece(
                                pieceIndex: nextPieceIndex,
                                sourceUTF16Range: runStart..<localOffset,
                                piece: .punctuation(id: "p_\(token.id)_\(subIdx)", text: run)
                            ))
                            nextPieceIndex += 1
                            subIdx += 1
                            run = ""
                        }
                        flush()
                        localOffset += chLen
                        runStart = localOffset
                    } else {
                        if run.isEmpty {
                            runStart = localOffset
                        }
                        run.append(ch)
                        localOffset += chLen
                    }
                }
                if !run.isEmpty {
                    currentPieces.append(IndexedTokenPiece(
                        pieceIndex: nextPieceIndex,
                        sourceUTF16Range: runStart..<localOffset,
                        piece: .punctuation(id: "p_\(token.id)_\(subIdx)", text: run)
                    ))
                    nextPieceIndex += 1
                }
            }
            utf16Offset += tokenUTF16Len
        }
        flush()
        return clusters
    }
}
