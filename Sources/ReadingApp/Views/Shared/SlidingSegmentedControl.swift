import SwiftUI

// MARK: - Shared Sliding Segmented Control (Phase 7-5, #180 / Item 11)

// @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item11SlideBefore
// @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item11SlideAfter

public struct SlidingSegmentCustomStyle: Equatable, Sendable {
    public let fill: Color
    public let border: Color
    public let ink: Color
    public let usesShadow: Bool

    public init(fill: Color, border: Color, ink: Color, usesShadow: Bool = false) {
        self.fill = fill
        self.border = border
        self.ink = ink
        self.usesShadow = usesShadow
    }
}

public enum SlidingSegmentTone: Equatable, Sendable {
    /// Default neutral thumb (accent text, bgSurface fill, subtle shadow).
    case neutral
    /// Neutral thumb with inkPrimary label + hairline border (Settings / Theme / Zoom / Morpheme).
    case neutralPrimary
    case cramStaged
    case unknown
    case learning
    case mastered
    case custom(SlidingSegmentCustomStyle)

    public func thumbFill(in palette: ThemePalette) -> Color {
        switch self {
        case .neutral, .neutralPrimary: return palette.bgSurface
        case .cramStaged: return palette.hlCramBg
        case .unknown: return palette.hlUnknownBg
        case .learning: return palette.hlLearningBg
        case .mastered: return palette.hlMasteredBg
        case .custom(let style): return style.fill
        }
    }

    public func thumbBorder(in palette: ThemePalette) -> Color {
        switch self {
        case .neutral: return .clear
        case .neutralPrimary: return palette.borderHairline
        case .cramStaged: return palette.hlCramDot.opacity(0.32)
        case .unknown: return palette.unknownBorder
        case .learning: return palette.hlLearningDot.opacity(0.28)
        case .mastered: return palette.hlMasteredDot.opacity(0.26)
        case .custom(let style): return style.border
        }
    }

    public func activeInk(in palette: ThemePalette) -> Color {
        switch self {
        case .neutral: return palette.accent
        case .neutralPrimary: return palette.inkPrimary
        case .cramStaged: return palette.hlCramInk
        case .unknown: return palette.hlUnknownInk
        case .learning: return palette.hlLearningInk
        case .mastered: return palette.hlMasteredInk
        case .custom(let style): return style.ink
        }
    }

    public var usesShadow: Bool {
        switch self {
        case .neutral, .neutralPrimary: return true
        case .cramStaged, .unknown, .learning, .mastered: return false
        case .custom(let style): return style.usesShadow
        }
    }
}

/// Shared horizontal segmented capsule control powered by `matchedGeometryEffect`.
/// Supports both equal-width tracks (e.g., Vocab familiarity filter) and intrinsic-width tracks
/// (e.g., Settings 6 tabs, Theme picker, Zoom, Font Size, Speech Rate, Morpheme status filter),
/// while allowing per-option semantic fill/border/ink overrides.
struct SlidingSegmentedControl<Value: Hashable, Content: View>: View {
    let items: [Value]
    let selection: Value?
    let palette: ThemePalette
    let trackBackground: Color
    let equalWidth: Bool
    let trackCornerRadius: CGFloat
    let thumbCornerRadius: CGFloat
    let itemSpacing: CGFloat
    let trackPadding: CGFloat
    let tone: (Value) -> SlidingSegmentTone
    let onSelect: (Value) -> Void
    @ViewBuilder let label: (Value, Bool, Color) -> Content

    @Namespace private var thumbNamespace
    @State private var hoveredItem: Value? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    init(
        items: [Value],
        selection: Value?,
        palette: ThemePalette,
        trackBackground: Color? = nil,
        equalWidth: Bool = true,
        trackCornerRadius: CGFloat = 9,
        thumbCornerRadius: CGFloat = 6,
        itemSpacing: CGFloat = 2,
        trackPadding: CGFloat = 3,
        tone: @escaping (Value) -> SlidingSegmentTone = { _ in .neutral },
        onSelect: @escaping (Value) -> Void,
        @ViewBuilder label: @escaping (Value, Bool, Color) -> Content
    ) {
        self.items = items
        self.selection = selection
        self.palette = palette
        self.trackBackground = trackBackground ?? palette.bgSurfaceSoft
        self.equalWidth = equalWidth
        self.trackCornerRadius = trackCornerRadius
        self.thumbCornerRadius = thumbCornerRadius
        self.itemSpacing = itemSpacing
        self.trackPadding = trackPadding
        self.tone = tone
        self.onSelect = onSelect
        self.label = label
    }

    private var slideAnimation: Animation {
        if reduceMotion {
            return .easeOut(duration: 0.12)
        }
        return .spring(response: 0.24, dampingFraction: 0.86)
    }

    var body: some View {
        HStack(spacing: s.pt(itemSpacing)) {
            ForEach(items, id: \.self) { item in
                let isSelected = selection == item
                let isHovered = hoveredItem == item
                let itemTone = tone(item)
                let ink: Color = isSelected
                    ? itemTone.activeInk(in: palette)
                    : (isHovered ? palette.inkPrimary : palette.inkSecondary)

                Button {
                    withAnimation(slideAnimation) {
                        onSelect(item)
                    }
                } label: {
                    label(item, isSelected, ink)
                        .frame(maxWidth: equalWidth ? .infinity : nil)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: s.pt(thumbCornerRadius), style: .continuous)
                                    .fill(itemTone.thumbFill(in: palette))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: s.pt(thumbCornerRadius), style: .continuous)
                                            .stroke(itemTone.thumbBorder(in: palette), lineWidth: 1)
                                    )
                                    .shadow(
                                        color: itemTone.usesShadow ? palette.cardShadow : .clear,
                                        radius: s.pt(2),
                                        y: s.pt(1)
                                    )
                                    .matchedGeometryEffect(id: "glossaSlidingSegmentThumb", in: thumbNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover { hovering in
                    hoveredItem = hovering ? item : (hoveredItem == item ? nil : hoveredItem)
                }
            }
        }
        .padding(s.pt(trackPadding))
        .background(
            trackBackground,
            in: RoundedRectangle(cornerRadius: s.pt(trackCornerRadius), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(trackCornerRadius), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .animation(slideAnimation, value: selection)
    }
}
