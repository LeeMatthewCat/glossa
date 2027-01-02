import AppKit
import CoreGraphics
import ReadingCore
import SwiftUI

/// 句子內單字正中心掛載模擬鼠標的值型別規格（支援 Equatable 跳過未變更句子的重繪）。
struct OnboardingWordCursorSpec: Equatable {
    let term: String
    let isMounted: Bool
    let hasArrived: Bool
    let isClicking: Bool
    let hasClicked: Bool
    let opacity: Double
    let approachOffset: CGSize
    let anchorTarget: SimulatedCursorPositionTracker.Target
}

/// 預先斷詞與分群的靜態快取：11 句固定導覽文章全程只斷詞、分群一次，零重複配置。
struct OnboardingPrecomputedSentence {
    let tokens: [TextToken]
    let clusters: [TokenCluster]
    let baseHighlights: [Int: HighlightStyle]
    let wordTokenIdsByLower: [String: [Int]]
    let wordTokens: [(id: Int, lower: String)]

    @MainActor
    private static var cacheByUnitId: [Int: OnboardingPrecomputedSentence] = {
        var map: [Int: OnboardingPrecomputedSentence] = [:]
        for unit in OnboardingArticleFixture.allUnits {
            map[unit.id] = build(for: unit)
        }
        return map
    }()

    @MainActor
    static func purgeCache() {
        cacheByUnitId.removeAll(keepingCapacity: false)
    }

    @MainActor
    static func forUnit(_ unit: OnboardingUnit) -> OnboardingPrecomputedSentence {
        if let cached = cacheByUnitId[unit.id] {
            return cached
        }
        let built = build(for: unit)
        cacheByUnitId[unit.id] = built
        return built
    }

    private static func build(for unit: OnboardingUnit) -> OnboardingPrecomputedSentence {
        let tokens = WordTokenizer.tokenize(unit.text)
        let clusters = TokenCluster.build(from: tokens)

        var wordTokenIdsByLower: [String: [Int]] = [:]
        var wordTokens: [(id: Int, lower: String)] = []
        wordTokens.reserveCapacity(tokens.count)
        for token in tokens where token.isWord {
            let lower = token.normalizedWord ?? token.text.lowercased()
            wordTokenIdsByLower[lower, default: []].append(token.id)
            wordTokens.append((token.id, lower))
        }

        var baseHighlights: [Int: HighlightStyle] = [:]
        for highlight in unit.highlights {
            let target = highlight.term.lowercased()
            let style: HighlightStyle
            switch highlight.kind {
            case .unknown: style = .unknown
            case .learning: style = .learning
            case .properNoun: style = .properNoun
            }
            if let ids = wordTokenIdsByLower[target] {
                for id in ids {
                    baseHighlights[id] = style
                }
            }
        }

        return OnboardingPrecomputedSentence(
            tokens: tokens,
            clusters: clusters,
            baseHighlights: baseHighlights,
            wordTokenIdsByLower: wordTokenIdsByLower,
            wordTokens: wordTokens
        )
    }

    func contiguousWordTokenIds(matching sequence: [String]) -> Set<Int> {
        guard !sequence.isEmpty else { return [] }
        let targets = sequence.map { $0.lowercased() }
        guard wordTokens.count >= targets.count else { return [] }
        for startIndex in 0...(wordTokens.count - targets.count) {
            var matched = true
            for offset in 0..<targets.count {
                if wordTokens[startIndex + offset].lower != targets[offset] {
                    matched = false
                    break
                }
            }
            if matched {
                return Set(wordTokens[startIndex..<(startIndex + targets.count)].map(\.id))
            }
        }
        return []
    }
}

/// 跨主題共用的 CoreText `CTLine` 與字體度量靜態快取（以 `kCTForegroundColorFromContextAttributeName` 繪製，切換主題零重測、零重建）。
@MainActor
enum OnboardingCTLineCache {
    struct FontKey: Hashable {
        let sizeHalfPt: Int
        let weightCode: Int // 0 = regular, 1 = semibold, 2 = bold
    }

    struct LineKey: Hashable {
        let text: String
        let fontKey: FontKey
    }

    struct FontMetrics {
        let font: NSFont
        let ascent: CGFloat
        let descent: CGFloat
        let lineHeight: CGFloat
    }

    struct MeasuredLine {
        let line: CTLine
        let width: CGFloat
        let ascent: CGFloat
        let lineHeight: CGFloat
    }

    private static var fontCache: [FontKey: FontMetrics] = [:]
    private static var lineCache: [LineKey: MeasuredLine] = [:]

    static func purgeCache() {
        fontCache.removeAll(keepingCapacity: false)
        lineCache.removeAll(keepingCapacity: false)
    }

    static func weightCode(for weight: Font.Weight) -> Int {
        switch weight {
        case .bold: return 2
        case .semibold: return 1
        default: return 0
        }
    }

    static func fontKey(fontSize: CGFloat, weightCode: Int) -> FontKey {
        FontKey(sizeHalfPt: Int((fontSize * 2.0).rounded()), weightCode: weightCode)
    }

    static func metrics(for key: FontKey) -> FontMetrics {
        if let cached = fontCache[key] { return cached }
        let size = CGFloat(key.sizeHalfPt) * 0.5
        let nsWeight: NSFont.Weight = switch key.weightCode {
        case 2: .bold
        case 1: .semibold
        default: .regular
        }
        let base = NSFont.systemFont(ofSize: size, weight: nsWeight)
        let descriptor = base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor
        let font = NSFont(descriptor: descriptor, size: size) ?? base
        let ctFont = font as CTFont
        let ascent = CTFontGetAscent(ctFont)
        let rawDescent = CTFontGetDescent(ctFont)
        let bboxDescent = max(0, -CTFontGetBoundingBox(ctFont).minY)
        let effectiveDescent = max(rawDescent, bboxDescent)
        let leading = max(0, CTFontGetLeading(ctFont))
        let lineHeight = ceil(ascent + effectiveDescent + leading)
        let metrics = FontMetrics(font: font, ascent: ascent, descent: effectiveDescent, lineHeight: lineHeight)
        fontCache[key] = metrics
        return metrics
    }

    static func line(for text: String, fontKey: FontKey) -> MeasuredLine {
        let key = LineKey(text: text, fontKey: fontKey)
        if let cached = lineCache[key] { return cached }
        let fm = metrics(for: fontKey)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: fm.font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let ctLine = CTLineCreateWithAttributedString(attrStr)
        let width = ceil(CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil)))
        let measured = MeasuredLine(line: ctLine, width: width, ascent: fm.ascent, lineHeight: fm.lineHeight)
        lineCache[key] = measured
        return measured
    }
}

/// 單句所有集群的預量測尺寸表，支援微秒級純算術折行（寬度動畫零 CoreText 呼叫）。
struct OnboardingMeasuredSentence: @unchecked Sendable {
    struct MeasuredPiece: @unchecked Sendable {
        enum Kind: Sendable {
            case word(tokenId: Int)
            case nonWord
        }
        let kind: Kind
        let line: CTLine
        let xOffset: CGFloat
        let width: CGFloat
        let height: CGFloat
        let ascent: CGFloat
        let isSemiboldAccent: Bool
    }

    struct MeasuredCluster: @unchecked Sendable {
        let width: CGFloat
        let height: CGFloat
        let pieces: [MeasuredPiece]
    }

    let clusters: [MeasuredCluster]
    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat
    let wordPadH: CGFloat
    let wordPadV: CGFloat
    let verticalInset: CGFloat

    /// 統一折行寬度（取整避免 `sizeThatFits`、`placeSubviews` 與 `Canvas` 間的浮點 wrap cliff）。
    static func effectiveMaxWidth(_ maxWidth: CGFloat) -> CGFloat {
        maxWidth.isFinite ? floor(maxWidth) : maxWidth
    }

    struct CacheKey: Hashable {
        let unitId: Int
        let sizeHalfPt: Int
        let weightCode: Int
        let accentSignature: Int
        let scaleHalfPct: Int
    }

    @MainActor
    private static var cache: [CacheKey: OnboardingMeasuredSentence] = [:]

    @MainActor
    static func purgeCache() {
        cache.removeAll(keepingCapacity: false)
    }

    @MainActor
    static func build(
        unitId: Int,
        precomputed: OnboardingPrecomputedSentence,
        fontSize: CGFloat,
        fontWeight: Font.Weight,
        accentIds: Set<Int>,
        highlightStyles: [Int: HighlightStyle],
        interfaceScale: CGFloat = 1.0
    ) -> OnboardingMeasuredSentence {
        let baseWeightCode = OnboardingCTLineCache.weightCode(for: fontWeight)
        let sizeHalfPt = Int((fontSize * 2.0).rounded())
        let scaleHalfPct = Int((max(0.5, interfaceScale) * 200.0).rounded())
        var accentSig = 0
        if !accentIds.isEmpty {
            for id in accentIds where (highlightStyles[id] ?? HighlightStyle.none) == HighlightStyle.none {
                accentSig ^= (id &+ 1) &* 2654435761
            }
        }
        let cacheKey = CacheKey(
            unitId: unitId,
            sizeHalfPt: sizeHalfPt,
            weightCode: baseWeightCode,
            accentSignature: accentSig,
            scaleHalfPct: scaleHalfPct
        )
        if let cached = cache[cacheKey] {
            return cached
        }

        let s = InterfaceScaler(interfaceScale)
        let padH = s.pt(2)
        let padV = s.pt(1)
        let baseKey = OnboardingCTLineCache.fontKey(fontSize: fontSize, weightCode: baseWeightCode)
        let semiboldKey = OnboardingCTLineCache.fontKey(fontSize: fontSize, weightCode: max(baseWeightCode, 1))

        var measuredClusters: [MeasuredCluster] = []
        measuredClusters.reserveCapacity(precomputed.clusters.count)

        for cluster in precomputed.clusters {
            var pieces: [MeasuredPiece] = []
            pieces.reserveCapacity(cluster.pieces.count)
            var x: CGFloat = 0
            var maxH: CGFloat = 0

            for indexed in cluster.pieces {
                switch indexed.piece {
                case .word(let token):
                    let style = highlightStyles[token.id] ?? .none
                    let isAccentSemibold = accentIds.contains(token.id) && style == .none
                    let m = OnboardingCTLineCache.line(for: token.text, fontKey: isAccentSemibold ? semiboldKey : baseKey)
                    let w = m.width + padH * 2
                    let h = m.lineHeight + padV * 2
                    pieces.append(MeasuredPiece(
                        kind: .word(tokenId: token.id),
                        line: m.line,
                        xOffset: x,
                        width: w,
                        height: h,
                        ascent: m.ascent,
                        isSemiboldAccent: isAccentSemibold
                    ))
                    x += w
                    if h > maxH { maxH = h }
                case .numeric(let token):
                    let m = OnboardingCTLineCache.line(for: token.text, fontKey: baseKey)
                    pieces.append(MeasuredPiece(
                        kind: .nonWord,
                        line: m.line,
                        xOffset: x,
                        width: m.width,
                        height: m.lineHeight,
                        ascent: m.ascent,
                        isSemiboldAccent: false
                    ))
                    x += m.width
                    if m.lineHeight > maxH { maxH = m.lineHeight }
                case .punctuation(_, let str):
                    let m = OnboardingCTLineCache.line(for: str, fontKey: baseKey)
                    pieces.append(MeasuredPiece(
                        kind: .nonWord,
                        line: m.line,
                        xOffset: x,
                        width: m.width,
                        height: m.lineHeight,
                        ascent: m.ascent,
                        isSemiboldAccent: false
                    ))
                    x += m.width
                    if m.lineHeight > maxH { maxH = m.lineHeight }
                }
            }
            measuredClusters.append(MeasuredCluster(width: x, height: maxH, pieces: pieces))
        }

        let verticalInset = ceil(padV + max(0.5, 0.75 * interfaceScale))
        let built = OnboardingMeasuredSentence(
            clusters: measuredClusters,
            horizontalSpacing: max(s.pt(4), fontSize * 0.27),
            verticalSpacing: fontSize * 0.34,
            wordPadH: padH,
            wordPadV: padV,
            verticalInset: verticalInset
        )
        cache[cacheKey] = built
        return built
    }

    /// 單一折行演算法真相來源：依 `maxWidth` 切行並回呼每列資訊，確保量測高度、單字錨點與 Canvas 繪製完全同步。
    @inline(__always)
    func forEachRow(
        maxWidth: CGFloat,
        _ body: (_ range: Range<Int>, _ rowWidth: CGFloat, _ rowY: CGFloat, _ rowHeight: CGFloat) -> Bool
    ) {
        let wrapWidth = Self.effectiveMaxWidth(maxWidth)
        let count = clusters.count
        var rowStart = 0
        var currentY: CGFloat = verticalInset

        while rowStart < count {
            var rowWidth: CGFloat = 0
            var rowHeight: CGFloat = 0
            var rowEnd = rowStart
            while rowEnd < count {
                let c = clusters[rowEnd]
                let nextW = rowWidth == 0 ? c.width : rowWidth + horizontalSpacing + c.width
                if rowWidth > 0 && nextW > wrapWidth { break }
                rowWidth = nextW
                if c.height > rowHeight { rowHeight = c.height }
                rowEnd += 1
            }

            if !body(rowStart..<rowEnd, rowWidth, currentY, rowHeight) {
                return
            }

            currentY += rowHeight + verticalSpacing
            rowStart = rowEnd
        }
    }

    /// 依共用折行規則逐一產出每個文字片段的精準座標框；回傳 `false` 可提前中止搜尋。
    @inline(__always)
    func forEachPlacedPiece(
        maxWidth: CGFloat,
        _ body: (_ piece: MeasuredPiece, _ rect: CGRect) -> Bool
    ) {
        forEachRow(maxWidth: maxWidth) { range, _, rowY, rowHeight in
            var currentX: CGFloat = 0
            for idx in range {
                let cluster = clusters[idx]
                let clusterY = rowY + (rowHeight - cluster.height) * 0.5
                for piece in cluster.pieces {
                    let pieceY = clusterY + (cluster.height - piece.height) * 0.5
                    let rect = CGRect(x: currentX + piece.xOffset, y: pieceY, width: piece.width, height: piece.height)
                    if !body(piece, rect) {
                        return false
                    }
                }
                currentX += cluster.width + horizontalSpacing
            }
            return true
        }
    }

    func sizeThatFits(maxWidth: CGFloat) -> CGSize {
        var maxRowWidth: CGFloat = 0
        var contentHeight: CGFloat = 0
        var rowCount = 0

        forEachRow(maxWidth: maxWidth) { _, rowWidth, _, rowHeight in
            if rowWidth > maxRowWidth { maxRowWidth = rowWidth }
            contentHeight += rowHeight
            rowCount += 1
            return true
        }
        if rowCount > 1 {
            contentHeight += verticalSpacing * CGFloat(rowCount - 1)
        }
        let totalHeight = rowCount == 0 ? 0 : ceil(verticalInset * 2 + contentHeight)
        return CGSize(width: maxWidth.isFinite ? maxWidth : maxRowWidth, height: totalHeight)
    }

    func centerOfWordToken(_ targetId: Int, maxWidth: CGFloat) -> CGPoint? {
        rectOfWordToken(targetId, maxWidth: maxWidth).map { CGPoint(x: $0.midX, y: $0.midY) }
    }

    func rectOfWordToken(_ targetId: Int, maxWidth: CGFloat) -> CGRect? {
        var found: CGRect?
        forEachPlacedPiece(maxWidth: maxWidth) { piece, rect in
            if case .word(let tokenId) = piece.kind, tokenId == targetId {
                found = rect
                return false
            }
            return true
        }
        return found
    }

    func unionRectOfWordTokens(_ targetIds: Set<Int>, maxWidth: CGFloat) -> CGRect? {
        guard !targetIds.isEmpty else { return nil }
        var unionRect: CGRect?
        forEachPlacedPiece(maxWidth: maxWidth) { piece, rect in
            if case .word(let tokenId) = piece.kind, targetIds.contains(tokenId) {
                unionRect = unionRect.map { $0.union(rect) } ?? rect
            }
            return true
        }
        return unionRect
    }
}

private enum OnboardingSentenceSubviewRole: Equatable {
    case canvas
    case cursor
    case corefAnchor(OnboardingCorefGeomAnchor)
}

private struct OnboardingSentenceSubviewRoleKey: LayoutValueKey {
    static let defaultValue: OnboardingSentenceSubviewRole = .canvas
}

/// 以 `LayoutValueKey` 明確標記 Canvas、單字鼠標與跨句連線座標錨點子視圖，避免鼠標卸載造成索引錯位。
private struct OnboardingSentenceCanvasLayout: Layout {
    let measured: OnboardingMeasuredSentence
    let cursorTokenId: Int?
    let reportedTokenIds: Set<Int>

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        measured.sizeThatFits(maxWidth: proposal.width ?? .infinity)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            switch subview[OnboardingSentenceSubviewRoleKey.self] {
            case .canvas:
                subview.place(
                    at: bounds.origin,
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
                )
            case .cursor:
                if let cursorTokenId,
                   let center = measured.centerOfWordToken(cursorTokenId, maxWidth: bounds.width) {
                    subview.place(
                        at: CGPoint(x: bounds.minX + center.x, y: bounds.minY + center.y),
                        anchor: .center,
                        proposal: .unspecified
                    )
                }
            case .corefAnchor(.antecedentToken(let tokenId)):
                if let rect = measured.rectOfWordToken(tokenId, maxWidth: bounds.width) {
                    subview.place(
                        at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                        anchor: .topLeading,
                        proposal: ProposedViewSize(width: rect.width, height: rect.height)
                    )
                }
            case .corefAnchor:
                if !reportedTokenIds.isEmpty,
                   let rect = measured.unionRectOfWordTokens(reportedTokenIds, maxWidth: bounds.width) {
                    subview.place(
                        at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                        anchor: .topLeading,
                        proposal: ProposedViewSize(width: rect.width, height: rect.height)
                    )
                }
            }
        }
    }
}

/// 句子內單字或片語跨句幾何回報規格（支援多字詞組聯集錨點）。
struct OnboardingAnchorReportSpec: Equatable {
    let term: String
    let sequence: [String]
    let key: OnboardingCorefGeomAnchor
    let coordinateSpaceName: String

    init(
        term: String,
        sequence: [String] = [],
        key: OnboardingCorefGeomAnchor,
        coordinateSpaceName: String
    ) {
        self.term = term
        self.sequence = sequence
        self.key = key
        self.coordinateSpaceName = coordinateSpaceName
    }
}

/// 導覽專用極速句子繪製器：1:1 還原主 App `WordTokenView` + `WrappingFlowLayout` 的排版、柔和螢光筆、專有名詞虛線、選取外框與單字模擬鼠標定位，
/// 將 13 句無互動 SwiftUI 視圖節點壓縮為快取 `CTLine` Canvas，切換主題、縮放側欄與推進節拍近乎零開銷。
struct OnboardingTokenizedSentenceView: View, Equatable {
    @Environment(\.interfaceScale) private var uiScale

    let unit: OnboardingUnit
    let fontSize: CGFloat
    let fontWeight: Font.Weight
    let theme: AppTheme
    let palette: ThemePalette
    let dynamicHighlightOverrides: [String: HighlightStyle]
    let selectedTerms: Set<String>
    let properSelectedTerms: Set<String>
    let corefHighlightedTerms: Set<String>
    let corefHighlightedSequence: [String]
    let selectedPhraseSequence: [String]
    let accentPhraseSequence: [String]
    let cursorSpec: OnboardingWordCursorSpec?
    let cursorTracker: SimulatedCursorPositionTracker?
    let anchorReport: OnboardingAnchorReportSpec?

    init(
        unit: OnboardingUnit,
        fontSize: CGFloat,
        fontWeight: Font.Weight,
        theme: AppTheme,
        palette: ThemePalette,
        dynamicHighlightOverrides: [String: HighlightStyle] = [:],
        selectedTerms: Set<String> = [],
        properSelectedTerms: Set<String> = [],
        corefHighlightedTerms: Set<String> = [],
        corefHighlightedSequence: [String] = [],
        selectedPhraseSequence: [String] = [],
        accentPhraseSequence: [String] = [],
        cursorSpec: OnboardingWordCursorSpec? = nil,
        cursorTracker: SimulatedCursorPositionTracker? = nil,
        anchorReport: OnboardingAnchorReportSpec? = nil
    ) {
        self.unit = unit
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.theme = theme
        self.palette = palette
        self.dynamicHighlightOverrides = dynamicHighlightOverrides
        self.selectedTerms = selectedTerms
        self.properSelectedTerms = properSelectedTerms
        self.corefHighlightedTerms = corefHighlightedTerms
        self.corefHighlightedSequence = corefHighlightedSequence
        self.selectedPhraseSequence = selectedPhraseSequence
        self.accentPhraseSequence = accentPhraseSequence
        self.cursorSpec = cursorSpec
        self.cursorTracker = cursorTracker
        self.anchorReport = anchorReport
    }

    nonisolated static func == (lhs: OnboardingTokenizedSentenceView, rhs: OnboardingTokenizedSentenceView) -> Bool {
        lhs.unit.id == rhs.unit.id &&
        lhs.fontSize == rhs.fontSize &&
        lhs.fontWeight == rhs.fontWeight &&
        lhs.theme == rhs.theme &&
        lhs.dynamicHighlightOverrides == rhs.dynamicHighlightOverrides &&
        lhs.selectedTerms == rhs.selectedTerms &&
        lhs.properSelectedTerms == rhs.properSelectedTerms &&
        lhs.corefHighlightedTerms == rhs.corefHighlightedTerms &&
        lhs.corefHighlightedSequence == rhs.corefHighlightedSequence &&
        lhs.selectedPhraseSequence == rhs.selectedPhraseSequence &&
        lhs.accentPhraseSequence == rhs.accentPhraseSequence &&
        lhs.cursorSpec == rhs.cursorSpec &&
        lhs.anchorReport == rhs.anchorReport
    }

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private struct ResolvedRenderState {
        let styles: [Int: HighlightStyle]
        let selectedIds: Set<Int>
        let properSelectedIds: Set<Int>
        let corefHighlightedIds: Set<Int>
        let mountedCursorSpec: OnboardingWordCursorSpec?
        let cursorTokenId: Int?
        let reportedTokenIds: Set<Int>
        let measured: OnboardingMeasuredSentence
    }

    private func resolveRenderState() -> ResolvedRenderState {
        let precomputed = OnboardingPrecomputedSentence.forUnit(unit)

        var styles = precomputed.baseHighlights
        if !dynamicHighlightOverrides.isEmpty {
            for (term, style) in dynamicHighlightOverrides {
                if let ids = precomputed.wordTokenIdsByLower[term.lowercased()] {
                    for id in ids { styles[id] = style }
                }
            }
        }

        var selectedIds = precomputed.contiguousWordTokenIds(matching: selectedPhraseSequence)
        if !selectedTerms.isEmpty {
            for term in selectedTerms {
                if let ids = precomputed.wordTokenIdsByLower[term.lowercased()] {
                    selectedIds.formUnion(ids)
                }
            }
        }

        var properSelectedIds: Set<Int> = []
        for term in properSelectedTerms {
            if let ids = precomputed.wordTokenIdsByLower[term.lowercased()] {
                properSelectedIds.formUnion(ids)
            }
        }

        var corefHighlightedIds = precomputed.contiguousWordTokenIds(matching: corefHighlightedSequence)
        for term in corefHighlightedTerms {
            if let ids = precomputed.wordTokenIdsByLower[term.lowercased()] {
                corefHighlightedIds.formUnion(ids)
            }
        }

        let accentIds = precomputed.contiguousWordTokenIds(matching: accentPhraseSequence)
        let mountedCursorSpec = (cursorSpec?.isMounted == true) ? cursorSpec : nil
        let cursorTokenId: Int? = mountedCursorSpec.flatMap { precomputed.wordTokenIdsByLower[$0.term.lowercased()]?.first }
        let reportedTokenIds: Set<Int> = {
            guard let anchorReport else { return [] }
            if !anchorReport.sequence.isEmpty {
                let seqIds = precomputed.contiguousWordTokenIds(matching: anchorReport.sequence)
                if !seqIds.isEmpty { return seqIds }
            }
            if let first = precomputed.wordTokenIdsByLower[anchorReport.term.lowercased()]?.first {
                return [first]
            }
            return []
        }()

        let measured = OnboardingMeasuredSentence.build(
            unitId: unit.id,
            precomputed: precomputed,
            fontSize: fontSize,
            fontWeight: fontWeight,
            accentIds: accentIds,
            highlightStyles: styles,
            interfaceScale: uiScale
        )
        return ResolvedRenderState(
            styles: styles,
            selectedIds: selectedIds,
            properSelectedIds: properSelectedIds,
            corefHighlightedIds: corefHighlightedIds,
            mountedCursorSpec: mountedCursorSpec,
            cursorTokenId: cursorTokenId,
            reportedTokenIds: reportedTokenIds,
            measured: measured
        )
    }

    var body: some View {
        let state = resolveRenderState()
        let styles = state.styles
        let selectedIds = state.selectedIds
        let properSelectedIds = state.properSelectedIds
        let corefHighlightedIds = state.corefHighlightedIds
        let mountedCursorSpec = state.mountedCursorSpec
        let cursorTokenId = state.cursorTokenId
        let reportedTokenIds = state.reportedTokenIds
        let measured = state.measured

        let sortedReportedTokenIds = reportedTokenIds.sorted()

        OnboardingSentenceCanvasLayout(
            measured: measured,
            cursorTokenId: cursorTokenId,
            reportedTokenIds: reportedTokenIds
        ) {
            Canvas { context, size in
                let inkCG = NSColor(palette.inkPrimary).cgColor
                let accentCG = NSColor(palette.accent).cgColor

                // 單次 withCGContext 批次繪製整句文字，取代每個單字各呼叫一次 saveGState/restoreGState。
                var textDraws: [(line: CTLine, x: CGFloat, y: CGFloat, isAccent: Bool)] = []
                textDraws.reserveCapacity(measured.clusters.count * 2)
                var corefRects: [CGRect] = []

                measured.forEachPlacedPiece(maxWidth: size.width) { piece, rect in
                    switch piece.kind {
                    case .word(let tokenId):
                        let style = styles[tokenId] ?? .none
                        let isSelected = selectedIds.contains(tokenId)
                        let isProperSelected = properSelectedIds.contains(tokenId)
                        let isCorefHighlighted = corefHighlightedIds.contains(tokenId)

                        if isCorefHighlighted {
                            corefRects.append(rect)
                        } else if isProperSelected {
                            let pillRect = rect.insetBy(dx: -measured.wordPadH, dy: -measured.wordPadV)
                            let pillPath = Path(roundedRect: pillRect, cornerRadius: s.pt(6))
                            context.fill(pillPath, with: .color(palette.hlProperSurface))
                            context.stroke(pillPath, with: .color(palette.hlProperBorder), lineWidth: max(1, 1.5 * uiScale))
                        } else {
                            let bgColor: Color? = {
                                if piece.isSemiboldAccent { return palette.accentSoft }
                                switch style {
                                case .cramStaged: return palette.hlCramBg
                                case .unknown: return palette.hlUnknownBg
                                case .learning: return palette.hlLearningBg
                                case .mastered, .posFamily, .related, .properNoun, .none: return nil
                                }
                            }()
                            if let bgColor {
                                context.fill(Path(roundedRect: rect, cornerRadius: s.pt(5)), with: .color(bgColor))
                            }
                        }

                        let underlineColor: Color? = switch style {
                        case .posFamily: palette.hlPosFamilyLine
                        case .related: palette.hlRelatedLine
                        case .properNoun: isCorefHighlighted ? nil : palette.hlProperLine
                        default: nil
                        }
                        if let underlineColor {
                            var dashPath = Path()
                            let uy = rect.maxY - s.pt(1)
                            dashPath.move(to: CGPoint(x: rect.minX + s.pt(1), y: uy))
                            dashPath.addLine(to: CGPoint(x: rect.maxX - s.pt(1), y: uy))
                            context.stroke(dashPath, with: .color(underlineColor), style: StrokeStyle(lineWidth: max(1, 1.6 * uiScale), dash: [s.pt(4), s.pt(2.5)]))
                        }

                        if isSelected {
                            context.stroke(
                                Path(roundedRect: rect, cornerRadius: s.pt(5)),
                                with: .color(palette.wordSelectedRing),
                                lineWidth: max(1, 1.8 * uiScale)
                            )
                        }

                        textDraws.append((piece.line, rect.minX + measured.wordPadH, rect.minY + measured.wordPadV + piece.ascent, piece.isSemiboldAccent))

                    case .nonWord:
                        textDraws.append((piece.line, rect.minX, rect.minY + piece.ascent, false))
                    }
                    return true
                }

                // 依視覺行合併連續指代先行詞外框（對齊 ADR-0008 / MergedSpanPillsBackground）。
                if !corefRects.isEmpty {
                    let lineTolerance = s.pt(12)
                    let sortedRects = corefRects.sorted { lhs, rhs in
                        if abs(lhs.midY - rhs.midY) > lineTolerance { return lhs.midY < rhs.midY }
                        return lhs.minX < rhs.minX
                    }
                    var lineGroups: [[CGRect]] = []
                    for rect in sortedRects {
                        if let lastGroup = lineGroups.last, let ref = lastGroup.first, abs(rect.midY - ref.midY) <= lineTolerance {
                            lineGroups[lineGroups.count - 1].append(rect)
                        } else {
                            lineGroups.append([rect])
                        }
                    }
                    let lineWidth = max(1, 1.5 * uiScale)
                    for group in lineGroups {
                        guard var union = group.first else { continue }
                        for r in group.dropFirst() {
                            union = union.union(r)
                        }
                        let pillRect = union.insetBy(dx: -measured.wordPadH, dy: -measured.wordPadV)
                        let pillPath = Path(roundedRect: pillRect, cornerRadius: s.pt(6))
                        context.fill(pillPath, with: .color(palette.corefBg))
                        context.stroke(pillPath, with: .color(palette.corefBorder), lineWidth: lineWidth)
                    }
                }

                context.withCGContext { cg in
                    cg.saveGState()
                    cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
                    var currentAccent = false
                    cg.setFillColor(inkCG)
                    for draw in textDraws {
                        if draw.isAccent != currentAccent {
                            currentAccent = draw.isAccent
                            cg.setFillColor(currentAccent ? accentCG : inkCG)
                        }
                        cg.textPosition = CGPoint(x: draw.x, y: draw.y)
                        CTLineDraw(draw.line, cg)
                    }
                    cg.restoreGState()
                }
            }
            .allowsHitTesting(false)
            .layoutValue(key: OnboardingSentenceSubviewRoleKey.self, value: .canvas)

            if let spec = mountedCursorSpec, let cursorTracker {
                OnboardingSimulatedCursorOverlay(
                    isMounted: true,
                    hasArrived: spec.hasArrived,
                    isClicking: spec.isClicking,
                    hasClicked: spec.hasClicked,
                    opacity: spec.opacity,
                    approachOffset: spec.approachOffset,
                    palette: palette,
                    cursorTracker: cursorTracker,
                    anchorTarget: spec.anchorTarget
                )
                .layoutValue(key: OnboardingSentenceSubviewRoleKey.self, value: .cursor)
            }

            if !sortedReportedTokenIds.isEmpty, let anchorReport {
                if anchorReport.key == .antecedentWord {
                    ForEach(sortedReportedTokenIds, id: \.self) { tokenId in
                        let tokenAnchor = OnboardingCorefGeomAnchor.antecedentToken(tokenId)
                        GeometryReader { geo in
                            Color.clear.preference(
                                key: OnboardingCorefGeomPreferenceKey.self,
                                value: [tokenAnchor: geo.frame(in: .named(anchorReport.coordinateSpaceName))]
                            )
                        }
                        .allowsHitTesting(false)
                        .layoutValue(key: OnboardingSentenceSubviewRoleKey.self, value: .corefAnchor(tokenAnchor))
                    }
                } else {
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: OnboardingCorefGeomPreferenceKey.self,
                            value: [anchorReport.key: geo.frame(in: .named(anchorReport.coordinateSpaceName))]
                        )
                    }
                    .allowsHitTesting(false)
                    .layoutValue(key: OnboardingSentenceSubviewRoleKey.self, value: .corefAnchor(anchorReport.key))
                }
            }
        }
    }
}
