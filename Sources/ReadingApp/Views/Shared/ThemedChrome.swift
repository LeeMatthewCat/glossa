import AppKit
import ReadingCore
import SwiftUI

// MARK: - Shared Themed Chrome & Utilities

extension View {
    func themedSurface(
        fill: Color,
        border: Color,
        cornerRadius: CGFloat = 10,
        lineWidth: CGFloat = 1
    ) -> some View {
        self
            .background(fill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(border, lineWidth: lineWidth)
            )
    }

    func pointingHandHover(_ onChange: ((Bool) -> Void)? = nil) -> some View {
        modifier(PointingHandHoverModifier(onChange: onChange))
    }
}

private struct PointingHandHoverModifier: ViewModifier {
    let onChange: ((Bool) -> Void)?
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                isHovered = hovering
                onChange?(hovering)
                if hovering { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
            }
            .onDisappear {
                if isHovered {
                    isHovered = false
                    onChange?(false)
                    NSCursor.arrow.set()
                }
            }
    }
}

func isTextInputResponder(_ responder: NSResponder?) -> Bool {
    guard let responder else { return false }
    return responder is NSTextView || responder is NSTextField
}

@MainActor
func isTextInputFirstResponder() -> Bool {
    isTextInputResponder(NSApp.keyWindow?.firstResponder)
}

// MARK: - Cross-Page Context Return Bar (Phase 6-2.3, #138)

// @elyx .scratch/phase6-2-root-library-quiz/cross-page-navigation-flow.elyx#rootFromVocab
// @elyx .scratch/phase6-2-root-library-quiz/cross-page-navigation-flow.elyx#vocabFromRoot
// @elyx .scratch/phase6-2-root-library-quiz/cross-page-navigation-flow.elyx#rootFromArticle
struct CrossPageReturnBarView: View {
    let entry: CrossPageReturnEntry
    let palette: ThemePalette
    let onReturn: () -> Void

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        HStack(spacing: s.pt(12)) {
            Button(action: onReturn) {
                Text(entry.backButtonLabel)
                    .font(s.font(13, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .pointingHandHover()

            Spacer(minLength: s.pt(12))

            Text(entry.contextHintText)
                .font(s.font(12))
                .foregroundStyle(palette.inkMuted)
                .lineLimit(1)
        }
        .padding(.horizontal, s.pt(20))
        .padding(.vertical, s.pt(9))
        .frame(maxWidth: .infinity)
        .background(palette.bgSurfaceSoft)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)
        }
    }
}

// MARK: - Reusable Buttons & Controls

/// 共用 6px 膠囊進度條（導覽列小卡與「設定 → 關於」軟體更新統一使用）。
struct CapsuleProgressBar: View {
    let fraction: Double
    let fill: Color
    let palette: ThemePalette

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var clamped: Double {
        min(1.0, max(0.0, fraction))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.bgSurfaceSoft)
                Capsule()
                    .fill(fill)
                    .frame(width: max(clamped > 0 ? s.pt(6) : 0, geo.size.width * clamped))
                    .animation(.easeOut(duration: 0.25), value: clamped)
            }
        }
        .frame(height: s.pt(6))
    }
}

enum ThemedActionButtonRole {
    case primary
    case success
    case secondary
}

enum ThemedActionButtonLayout {
    /// 導覽列小卡全寬 30px 主／次按鈕（12pt 字級、8px 圓角）。
    case fullWidthCard
    /// 設定頁行內主／次按鈕（13pt 字級、7px 圓角）。
    case inline(horizontalPadding: CGFloat = 14)
}

/// 共用主／次行動按鈕（統一維護圓角、高度與主題色 token）。
struct ThemedActionButton: View {
    let title: String
    let role: ThemedActionButtonRole
    var layout: ThemedActionButtonLayout = .inline()
    let palette: ThemePalette
    let action: () -> Void

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var cornerRadius: CGFloat {
        switch layout {
        case .fullWidthCard: return s.pt(8)
        case .inline: return s.pt(7)
        }
    }

    private var fontSize: CGFloat {
        switch layout {
        case .fullWidthCard: return 12
        case .inline: return 13
        }
    }

    private var fontWeight: Font.Weight {
        switch role {
        case .primary, .success: return .bold
        case .secondary: return .regular
        }
    }

    private var foregroundColor: Color {
        switch role {
        case .primary, .success: return palette.accentInk
        case .secondary: return palette.inkPrimary
        }
    }

    private var backgroundColor: Color {
        switch role {
        case .primary: return palette.accent
        case .success: return palette.hlMasteredDot
        case .secondary: return palette.bgSurfaceSoft
        }
    }

    var body: some View {
        Button(action: action) {
            labelContent
                .font(s.font(fontSize, weight: fontWeight))
                .foregroundStyle(foregroundColor)
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(backgroundColor)
                )
                .overlay {
                    if role == .secondary {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(palette.borderStrong, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    @ViewBuilder
    private var labelContent: some View {
        switch layout {
        case .fullWidthCard:
            Text(title)
                .frame(maxWidth: .infinity)
                .frame(height: s.pt(30))
        case .inline(let horizontalPadding):
            Text(title)
                .padding(.horizontal, s.pt(horizontalPadding))
                .padding(.vertical, s.pt(7))
        }
    }
}

struct SidebarToggleButton: View {
    @Bindable var appState: AppState
    var size: CGFloat = 30
    var iconSize: CGFloat = 14

    @State private var isHovered = false
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }
    private var palette: ThemePalette { appState.palette }

    private var labelText: String {
        appState.sidebarCollapsed ? "展開側邊欄" : "收合側邊欄"
    }

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) {
                appState.sidebarCollapsed.toggle()
            }
        } label: {
            Image(systemName: "sidebar.left")
                .font(s.icon(iconSize, weight: .medium))
                .foregroundStyle(isHovered ? palette.inkPrimary : palette.inkSecondary)
                .frame(width: s.pt(size), height: s.pt(size))
                .background(
                    isHovered ? palette.bgHover : Color.clear,
                    in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                )
                .contentShape(RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandHover { isHovered = $0 }
        .help("\(labelText) (⌘\\)")
        .accessibilityLabel(labelText)
    }
}

struct CloseIconButton: View {
    let palette: ThemePalette
    let action: () -> Void

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(s.icon(12, weight: .semibold))
                .foregroundStyle(palette.inkMuted)
                .frame(width: s.pt(28), height: s.pt(28))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct SpeakerToggleButton: View {
    let isActive: Bool
    let palette: ThemePalette
    var iconSize: CGFloat = 13
    var buttonSize: CGFloat = 28
    var cornerRadius: CGFloat = 7
    var helpText: String = "朗讀"
    let action: () -> Void

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        Button(action: action) {
            Image(systemName: isActive ? "speaker.wave.2.fill" : "speaker.wave.2")
                .font(s.icon(iconSize, weight: .medium))
                .foregroundStyle(isActive ? palette.accent : palette.inkMuted)
                .frame(width: s.pt(buttonSize), height: s.pt(buttonSize))
                .background(
                    isActive ? palette.accentSoft : palette.bgSurfaceSoft,
                    in: RoundedRectangle(cornerRadius: s.pt(cornerRadius), style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}

struct FamiliaritySegmentedControl: View {
    let current: Familiarity?
    let palette: ThemePalette
    var compact: Bool = false
    let onSelect: (Familiarity) -> Void

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        SlidingSegmentedControl(
            items: Familiarity.allCases,
            selection: current,
            palette: palette,
            tone: { fam in
                switch fam {
                case .unknown: return .unknown
                case .learning: return .learning
                case .mastered: return .mastered
                }
            },
            onSelect: onSelect
        ) { fam, isSelected, ink in
            Text(fam.displayTitle)
                .font(s.font(compact ? 12 : 12.5, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(ink)
                .lineLimit(1)
                .frame(height: s.pt(compact ? 24 : 26))
        }
    }
}

struct SkippedVisualBlockContainer<Content: View>: View {
    let title: String
    var statusText: String = "方向鍵自動跳過"
    var isErrorStatus: Bool = false
    let palette: ThemePalette
    @ViewBuilder let content: () -> Content

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title)
                    .font(s.font(12.5, weight: .medium))
                    .foregroundStyle(palette.inkMuted)
                Spacer()
                Text(statusText)
                    .font(s.font(12))
                    .foregroundStyle(isErrorStatus ? palette.hlUnknownInk : palette.inkMuted)
            }
            .padding(.horizontal, s.pt(14))
            .padding(.vertical, s.pt(8))
            .background(palette.bgSurfaceSoft)
            .overlay(alignment: .bottom) {
                Rectangle().fill(palette.borderHairline).frame(height: 1)
            }

            content()
        }
        .clipShape(RoundedRectangle(cornerRadius: s.pt(10)))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(10))
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .padding(.vertical, s.pt(16))
    }
}

// MARK: - Shared Interactive Word Token & Dashed Underline

struct WordTokenView: View {
    let token: TextToken
    let style: HighlightStyle
    let isSelected: Bool
    var isAccentHighlighted: Bool = false
    var suppressBoxDecoration: Bool = false
    var dimmedOpacity: Double = 1.0
    let font: Font
    var strike: Bool = false
    let palette: ThemePalette
    var onTap: (() -> Void)? = nil

    @State private var isHovered: Bool = false
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var backgroundFill: Color {
        if suppressBoxDecoration { return Color.clear }
        if isAccentHighlighted && style == .none { return palette.accentSoft }
        switch style {
        case .cramStaged: return palette.hlCramBg
        case .unknown: return palette.hlUnknownBg
        case .learning: return palette.hlLearningBg
        case .mastered, .posFamily, .related, .properNoun, .none:
            return isHovered ? palette.wordHoverBg : Color.clear
        }
    }

    private var dashedUnderlineColor: Color? {
        switch style {
        case .posFamily: return palette.hlPosFamilyLine
        case .related: return palette.hlRelatedLine
        case .properNoun: return palette.hlProperLine
        default: return nil
        }
    }

    var body: some View {
        Text(token.text)
            .font(isAccentHighlighted && style == .none ? font.weight(.semibold) : font)
            .strikethrough(strike)
            .foregroundStyle(isAccentHighlighted && style == .none ? palette.accent : palette.inkPrimary)
            .padding(.horizontal, s.pt(2))
            .padding(.vertical, s.pt(1))
            .background(RoundedRectangle(cornerRadius: s.pt(5)).fill(backgroundFill))
            .overlay(alignment: .bottom) {
                if let underlineColor = dashedUnderlineColor {
                    DashedUnderlineShape()
                        .stroke(underlineColor, style: StrokeStyle(lineWidth: 1.6, dash: [s.pt(4), s.pt(2.5)]))
                        .frame(height: 2)
                        .padding(.horizontal, 1)
                }
            }
            .overlay {
                if isSelected && !suppressBoxDecoration {
                    RoundedRectangle(cornerRadius: s.pt(5))
                        .stroke(palette.wordSelectedRing, lineWidth: 1.8)
                }
            }
            .opacity(dimmedOpacity)
            .contentShape(Rectangle())
            .pointingHandHover { isHovered = $0 }
            .modifier(OptionalTapGestureModifier(onTap: onTap))
    }
}

struct OptionalTapGestureModifier: ViewModifier {
    let onTap: (() -> Void)?

    func body(content: Content) -> some View {
        if let onTap {
            content.onTapGesture(perform: onTap)
        } else {
            content
        }
    }
}

/// Leaf button that isolates hover state so hovering list rows never invalidates the parent view tree.
struct HoverHighlightButton<Content: View>: View {
    let isSelected: Bool
    let activeFill: Color
    let hoverFill: Color
    var cornerRadius: CGFloat = 7
    let action: () -> Void
    @ViewBuilder let label: () -> Content

    @State private var isHovered = false
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        Button(action: action) {
            label()
                .background(
                    RoundedRectangle(cornerRadius: s.pt(cornerRadius), style: .continuous)
                        .fill(isSelected ? activeFill : (isHovered ? hoverFill : Color.clear))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

struct DashedUnderlineShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

final class WrappingFlowRectBox: @unchecked Sendable {
    var rects: [CGRect] = []
}

/// Wrapping horizontal flow layout with cached child sizing and configurable vertical row alignment.
struct WrappingFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6
    var verticalAlignment: VerticalAlignment = .center
    var rectBox: WrappingFlowRectBox? = nil

    struct Cache {
        var intrinsicSizes: [CGSize] = []
        var maxIntrinsicWidth: CGFloat = 0
        var lastProposalWidth: CGFloat = -1
        var sizes: [CGSize] = []
        var lastRowsWidth: CGFloat = -1
        fileprivate var rows: [Row] = []
    }

    fileprivate struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.intrinsicSizes.removeAll(keepingCapacity: true)
        cache.maxIntrinsicWidth = 0
        cache.lastProposalWidth = -1
        cache.sizes.removeAll(keepingCapacity: true)
        cache.lastRowsWidth = -1
        cache.rows.removeAll(keepingCapacity: true)
    }

    private func ensureSizes(maxWidth: CGFloat, subviews: Subviews, cache: inout Cache) {
        let normalizedWidth = maxWidth.isFinite ? maxWidth : -2
        if cache.sizes.count == subviews.count && cache.lastProposalWidth == normalizedWidth {
            return
        }
        if cache.intrinsicSizes.count != subviews.count {
            var measured: [CGSize] = []
            measured.reserveCapacity(subviews.count)
            var widest: CGFloat = 0
            for subview in subviews {
                let s = subview.sizeThatFits(.unspecified)
                measured.append(s)
                if s.width > widest { widest = s.width }
            }
            cache.intrinsicSizes = measured
            cache.maxIntrinsicWidth = widest
        }
        if !maxWidth.isFinite || cache.maxIntrinsicWidth <= maxWidth {
            cache.sizes = cache.intrinsicSizes
        } else {
            let childProposal = ProposedViewSize(width: maxWidth, height: nil)
            cache.sizes = zip(subviews, cache.intrinsicSizes).map { subview, intrinsic in
                intrinsic.width > maxWidth ? subview.sizeThatFits(childProposal) : intrinsic
            }
        }
        cache.lastProposalWidth = normalizedWidth
    }

    private func ensureRows(maxWidth: CGFloat, cache: inout Cache) -> [Row] {
        let normalizedWidth = maxWidth.isFinite ? maxWidth : -2
        if cache.lastRowsWidth == normalizedWidth && !cache.rows.isEmpty {
            return cache.rows
        }
        var rows: [Row] = []
        var current = Row()
        for (idx, size) in cache.sizes.enumerated() {
            let nextWidth = current.indices.isEmpty ? size.width : current.width + horizontalSpacing + size.width
            if !current.indices.isEmpty && nextWidth > maxWidth {
                rows.append(current)
                current = Row()
            }
            let addedWidth = current.indices.isEmpty ? size.width : horizontalSpacing + size.width
            current.indices.append(idx)
            current.width += addedWidth
            current.height = max(current.height, size.height)
        }
        if !current.indices.isEmpty { rows.append(current) }
        cache.lastRowsWidth = normalizedWidth
        cache.rows = rows
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        ensureSizes(maxWidth: maxWidth, subviews: subviews, cache: &cache)
        let rows = ensureRows(maxWidth: maxWidth, cache: &cache)
        let usedWidth = rows.map(\.width).max() ?? 0
        let totalHeight = rows.reduce(0) { $0 + $1.height } + verticalSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: maxWidth.isFinite ? maxWidth : usedWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        ensureSizes(maxWidth: bounds.width, subviews: subviews, cache: &cache)
        let rows = ensureRows(maxWidth: bounds.width, cache: &cache)
        var currentY = bounds.minY
        if let rectBox {
            if rectBox.rects.count != subviews.count {
                rectBox.rects = Array(repeating: .zero, count: subviews.count)
            }
        }

        for row in rows {
            var currentX = bounds.minX
            for idx in row.indices {
                let size = cache.sizes[idx]
                let yOffset: CGFloat = switch verticalAlignment {
                case .top: 0
                case .bottom: row.height - size.height
                default: (row.height - size.height) / 2
                }
                let placedWidth = min(size.width, bounds.width)
                let origin = CGPoint(x: currentX, y: currentY + yOffset)
                subviews[idx].place(
                    at: origin,
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: placedWidth, height: size.height)
                )
                if let rectBox {
                    rectBox.rects[idx] = CGRect(
                        x: origin.x - bounds.minX,
                        y: origin.y - bounds.minY,
                        width: placedWidth,
                        height: size.height
                    )
                }
                currentX += size.width + horizontalSpacing
            }
            currentY += row.height + verticalSpacing
        }
    }
}
