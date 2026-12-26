import SwiftUI
import ReadingCore

// MARK: - Clipped Collapsible Drawer Container

struct CollapsibleDrawerMetrics: Equatable {
    let clampedProgress: CGFloat
    let containerHeight: CGFloat
    let contentOffsetY: CGFloat
    let contentOpacity: Double
    let chromeOpacity: Double

    static func evaluate(
        progress: CGFloat,
        naturalHeight: CGFloat,
        driftDistance: CGFloat,
        reduceMotion: Bool
    ) -> CollapsibleDrawerMetrics {
        let clamped = max(0, min(1, progress))
        let safeNaturalHeight = max(0, naturalHeight)
        let height: CGFloat = clamped <= 0.001 ? 0 : safeNaturalHeight * clamped
        let offsetY: CGFloat = reduceMotion ? 0 : -(1 - clamped) * driftDistance
        let contentOpacity: Double = reduceMotion
            ? Double(clamped)
            : min(1.0, Double(clamped) / 0.72)
        let chromeOpacity: Double = clamped <= 0.001 ? 0 : min(1.0, Double(clamped) / 0.25)
        return CollapsibleDrawerMetrics(
            clampedProgress: clamped,
            containerHeight: height,
            contentOffsetY: offsetY,
            contentOpacity: contentOpacity,
            chromeOpacity: chromeOpacity
        )
    }
}

struct CollapsibleDrawerLayout: Layout {
    let progress: CGFloat
    let driftDistance: CGFloat
    let reduceMotion: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let proposedWidth = proposal.width ?? 0
        guard let child = subviews.first else {
            return CGSize(width: proposedWidth, height: 0)
        }
        let clamped = max(0, min(1, progress))
        guard clamped > 0.001 else {
            return CGSize(width: proposedWidth, height: 0)
        }
        let childSize = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        let metrics = CollapsibleDrawerMetrics.evaluate(
            progress: clamped,
            naturalHeight: childSize.height,
            driftDistance: driftDistance,
            reduceMotion: reduceMotion
        )
        return CGSize(
            width: proposal.width ?? childSize.width,
            height: metrics.containerHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        let childSize = child.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        let metrics = CollapsibleDrawerMetrics.evaluate(
            progress: progress,
            naturalHeight: childSize.height,
            driftDistance: driftDistance,
            reduceMotion: reduceMotion
        )
        child.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + metrics.contentOffsetY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: childSize.height)
        )
    }
}

private struct AnimatedCollapsibleDrawer<Content: View>: View, @preconcurrency Animatable {
    let isExpanded: Bool
    var progress: CGFloat
    let driftDistance: CGFloat
    let reduceMotion: Bool
    let surfaceBackground: Color?
    let topShadowColor: Color?
    let bottomBorderColor: Color?
    let content: () -> Content

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let clamped = max(0, min(1, progress))
        let shouldMount = isExpanded || clamped > 0.001
        let metrics = CollapsibleDrawerMetrics.evaluate(
            progress: clamped,
            naturalHeight: 1,
            driftDistance: driftDistance,
            reduceMotion: reduceMotion
        )

        CollapsibleDrawerLayout(
            progress: clamped,
            driftDistance: driftDistance,
            reduceMotion: reduceMotion
        ) {
            if shouldMount {
                content()
                    .opacity(metrics.contentOpacity)
                    .transition(.identity)
            }
        }
        .background {
            if let surfaceBackground, shouldMount {
                surfaceBackground
                    .opacity(metrics.chromeOpacity)
            }
        }
        .overlay(alignment: .top) {
            if let topShadowColor, shouldMount {
                LinearGradient(
                    colors: [topShadowColor.opacity(0.85), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: s.pt(5))
                .opacity(metrics.chromeOpacity)
                .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if let bottomBorderColor, shouldMount {
                Rectangle()
                    .fill(bottomBorderColor)
                    .frame(height: 1)
                    .opacity(metrics.chromeOpacity)
                    .allowsHitTesting(false)
            }
        }
        .clipped()
    }
}

/// Reveals or collapses vertical content cleanly below its top seam without ever overlapping
/// sibling views above it. Height interpolates frame-by-frame so views below stay in 1:1 lockstep.
struct CollapsibleDrawer<Content: View>: View {
    let isExpanded: Bool
    var openDuration: Double = 0.24
    var closeDuration: Double = 0.20
    var driftDistance: CGFloat = 10
    var surfaceBackground: Color? = nil
    var topShadowColor: Color? = nil
    var bottomBorderColor: Color? = nil
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var drawerAnimation: Animation {
        if reduceMotion {
            return .easeOut(duration: 0.14)
        }
        let duration = isExpanded ? openDuration : closeDuration
        return .timingCurve(0.22, 1, 0.36, 1, duration: duration)
    }

    var body: some View {
        AnimatedCollapsibleDrawer(
            isExpanded: isExpanded,
            progress: isExpanded ? 1 : 0,
            driftDistance: s.pt(driftDistance),
            reduceMotion: reduceMotion,
            surfaceBackground: surfaceBackground,
            topShadowColor: topShadowColor,
            bottomBorderColor: bottomBorderColor,
            content: content
        )
        .animation(drawerAnimation, value: isExpanded)
        .allowsHitTesting(isExpanded)
        .accessibilityHidden(!isExpanded)
    }
}

// MARK: - Shared Sliding Segmented Control (#45, #46)

enum SlidingSegmentTone: Equatable {
    case neutral
    case cramStaged
    case unknown
    case learning
    case mastered

    func thumbFill(in palette: ThemePalette) -> Color {
        switch self {
        case .neutral: return palette.bgSurface
        case .cramStaged: return palette.hlCramBg
        case .unknown: return palette.hlUnknownBg
        case .learning: return palette.hlLearningBg
        case .mastered: return palette.hlMasteredBg
        }
    }

    func thumbBorder(in palette: ThemePalette) -> Color {
        switch self {
        case .neutral: return .clear
        case .cramStaged: return palette.hlCramDot.opacity(0.32)
        case .unknown: return palette.hlUnknownDot.opacity(0.26)
        case .learning: return palette.hlLearningDot.opacity(0.28)
        case .mastered: return palette.hlMasteredDot.opacity(0.26)
        }
    }

    func activeInk(in palette: ThemePalette) -> Color {
        switch self {
        case .neutral: return palette.accent
        case .cramStaged: return palette.hlCramInk
        case .unknown: return palette.hlUnknownInk
        case .learning: return palette.hlLearningInk
        case .mastered: return palette.hlMasteredInk
        }
    }

    var usesShadow: Bool {
        self == .neutral
    }
}

struct SlidingSegmentedControl<Value: Hashable, Content: View>: View {
    let items: [Value]
    let selection: Value?
    let palette: ThemePalette
    let trackBackground: Color
    let tone: (Value) -> SlidingSegmentTone
    let onSelect: (Value) -> Void
    @ViewBuilder let label: (Value, Bool, Color) -> Content

    @State private var lastValidIndex: Int
    @State private var hoveredItem: Value? = nil
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    init(
        items: [Value],
        selection: Value?,
        palette: ThemePalette,
        trackBackground: Color? = nil,
        tone: @escaping (Value) -> SlidingSegmentTone = { _ in .neutral },
        onSelect: @escaping (Value) -> Void,
        @ViewBuilder label: @escaping (Value, Bool, Color) -> Content
    ) {
        self.items = items
        self.selection = selection
        self.palette = palette
        self.trackBackground = trackBackground ?? palette.bgSurfaceSoft
        self.tone = tone
        self.onSelect = onSelect
        self.label = label
        let initialIdx = selection.flatMap { items.firstIndex(of: $0) } ?? 0
        _lastValidIndex = State(initialValue: initialIdx)
    }

    private var selectedIndex: Int? {
        selection.flatMap { items.firstIndex(of: $0) }
    }

    private var activeTone: SlidingSegmentTone {
        if let selection {
            return tone(selection)
        }
        if items.indices.contains(lastValidIndex) {
            return tone(items[lastValidIndex])
        }
        return .neutral
    }

    var body: some View {
        let currentIdx = selectedIndex ?? lastValidIndex
        let isThumbVisible = selectedIndex != nil && !items.isEmpty
        let thumbTone = activeTone

        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                let isSelected = selection == item
                let isHovered = hoveredItem == item
                let ink: Color = isSelected
                    ? tone(item).activeInk(in: palette)
                    : (isHovered ? palette.inkPrimary : palette.inkSecondary)

                Button {
                    withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24)) {
                        onSelect(item)
                    }
                } label: {
                    label(item, isSelected, ink)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredItem = hovering ? item : (hoveredItem == item ? nil : hoveredItem)
                }
            }
        }
        .background {
            GeometryReader { geo in
                let count = max(items.count, 1)
                let slotWidth = geo.size.width / CGFloat(count)

                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                    .fill(thumbTone.thumbFill(in: palette))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                            .stroke(thumbTone.thumbBorder(in: palette), lineWidth: 1)
                    )
                    .shadow(
                        color: thumbTone.usesShadow ? palette.cardShadow : .clear,
                        radius: s.pt(2),
                        y: s.pt(1)
                    )
                    .frame(width: max(slotWidth, 0), height: geo.size.height)
                    .offset(x: CGFloat(currentIdx) * slotWidth)
                    .opacity(isThumbVisible ? 1 : 0)
                    .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24), value: currentIdx)
                    .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.22), value: thumbTone)
                    .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.18), value: isThumbVisible)
            }
        }
        .padding(s.pt(3))
        .background(trackBackground, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .onChange(of: selectedIndex) { _, newValue in
            if let newValue {
                lastValidIndex = newValue
            }
        }
    }
}

// MARK: - Themed Custom Range Mini Calendar (#47)

struct VocabMiniCalendarModel {
    struct DayCell: Identifiable, Equatable {
        let id: String
        let date: Date
        let day: Int
        let isOutsideMonth: Bool
    }

    struct ClickResult: Equatable {
        let rangeStart: Date
        let rangeEnd: Date
        let pickingStart: Date?
        let didCompleteRange: Bool
    }

    static let weekdays = ["日", "一", "二", "三", "四", "五", "六"]

    static func shiftMonth(year: Int, month: Int, delta: Int, calendar: Calendar = .current) -> (year: Int, month: Int) {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        guard let base = calendar.date(from: comps),
              let shifted = calendar.date(byAdding: .month, value: delta, to: base) else {
            return (year, month)
        }
        let result = calendar.dateComponents([.year, .month], from: shifted)
        return (result.year ?? year, result.month ?? month)
    }

    static func monthCells(year: Int, month: Int, calendar: Calendar = .current) -> [DayCell] {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        guard let firstOfMonth = calendar.date(from: comps),
              let dayRange = calendar.range(of: .day, in: .month, for: firstOfMonth) else {
            return []
        }

        // Sunday = 1 in Gregorian calendar -> 0-based offset from Sunday
        let startOffset = (calendar.component(.weekday, from: firstOfMonth) - 1 + 7) % 7
        let daysInMonth = dayRange.count
        let totalCells = (startOffset + daysInMonth) <= 35 ? 35 : 42

        var cells: [DayCell] = []
        cells.reserveCapacity(totalCells)

        for idx in 0..<totalCells {
            let dayDelta = idx - startOffset
            guard let date = calendar.date(byAdding: .day, value: dayDelta, to: firstOfMonth) else { continue }
            let dayStart = calendar.startOfDay(for: date)
            let dayNum = calendar.component(.day, from: dayStart)
            let isOutside = dayDelta < 0 || dayDelta >= daysInMonth
            let id = ymdKey(for: dayStart, calendar: calendar)
            cells.append(DayCell(id: id, date: dayStart, day: dayNum, isOutsideMonth: isOutside))
        }
        return cells
    }

    static func handleDayClick(
        _ clickedDate: Date,
        rangeStart: Date,
        rangeEnd: Date,
        pickingStart: Date?,
        calendar: Calendar = .current
    ) -> ClickResult {
        let clicked = calendar.startOfDay(for: clickedDate)
        let normStart = calendar.startOfDay(for: rangeStart)
        let normEnd = calendar.startOfDay(for: rangeEnd)

        guard let first = pickingStart.map({ calendar.startOfDay(for: $0) }) else {
            return ClickResult(
                rangeStart: normStart,
                rangeEnd: normEnd,
                pickingStart: clicked,
                didCompleteRange: false
            )
        }

        return ClickResult(
            rangeStart: min(first, clicked),
            rangeEnd: max(first, clicked),
            pickingStart: nil,
            didCompleteRange: true
        )
    }

    static func formatShortMD(_ date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.month, .day], from: date)
        return String(format: "%02d/%02d", comps.month ?? 1, comps.day ?? 1)
    }

    static func ymdKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 1, comps.day ?? 1)
    }
}

struct VocabMiniCalendarView: View {
    let palette: ThemePalette
    @Binding var startDate: Date
    @Binding var endDate: Date
    @Binding var pickingStart: Date?
    @Binding var displayedYear: Int
    @Binding var displayedMonth: Int
    var today: Date = Date()
    var calendar: Calendar = .current

    @State private var hoveredDayId: String? = nil
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var normalizedBounds: (start: Date, end: Date) {
        if let picking = pickingStart {
            let day = calendar.startOfDay(for: picking)
            return (day, day)
        }
        let a = calendar.startOfDay(for: startDate)
        let b = calendar.startOfDay(for: endDate)
        return (min(a, b), max(a, b))
    }

    private var rangeHintText: String {
        if let picking = pickingStart {
            return "起點 \(VocabMiniCalendarModel.formatShortMD(picking, calendar: calendar))，請點結束日"
        }
        let bounds = normalizedBounds
        return "\(VocabMiniCalendarModel.formatShortMD(bounds.start, calendar: calendar)) – \(VocabMiniCalendarModel.formatShortMD(bounds.end, calendar: calendar))"
    }

    var body: some View {
        let cells = VocabMiniCalendarModel.monthCells(year: displayedYear, month: displayedMonth, calendar: calendar)
        let bounds = normalizedBounds
        let todayStart = calendar.startOfDay(for: today)
        let hasSpan = bounds.start < bounds.end
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

        VStack(alignment: .leading, spacing: s.pt(6)) {
            // Header: Month + Nav
            HStack(spacing: s.pt(4)) {
                Text("\(displayedYear) 年 \(displayedMonth) 月")
                    .font(s.font(12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkPrimary)

                Spacer()

                miniNavButton(icon: "chevron.left", help: "上個月") {
                    let next = VocabMiniCalendarModel.shiftMonth(
                        year: displayedYear,
                        month: displayedMonth,
                        delta: -1,
                        calendar: calendar
                    )
                    displayedYear = next.year
                    displayedMonth = next.month
                }

                Button("今天") {
                    let comps = calendar.dateComponents([.year, .month], from: todayStart)
                    displayedYear = comps.year ?? displayedYear
                    displayedMonth = comps.month ?? displayedMonth
                    pickingStart = nil
                    startDate = todayStart
                    endDate = todayStart
                }
                .buttonStyle(.plain)
                .font(s.font(11, weight: .medium))
                .foregroundStyle(palette.inkMuted)
                .padding(.horizontal, s.pt(6))
                .padding(.vertical, s.pt(3))
                .background(
                    RoundedRectangle(cornerRadius: s.pt(4), style: .continuous)
                        .fill(Color.clear)
                )
                .contentShape(Rectangle())
                .help("回到今天")

                miniNavButton(icon: "chevron.right", help: "下個月") {
                    let next = VocabMiniCalendarModel.shiftMonth(
                        year: displayedYear,
                        month: displayedMonth,
                        delta: 1,
                        calendar: calendar
                    )
                    displayedYear = next.year
                    displayedMonth = next.month
                }
            }

            // Range Hint
            HStack(spacing: s.pt(6)) {
                Text(rangeHintText)
                    .font(s.font(11.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(palette.accent)
                    .lineLimit(1)

                Spacer(minLength: s.pt(4))

                Text("點兩下選區間")
                    .font(s.font(11))
                    .foregroundStyle(palette.inkMuted)
            }
            .padding(.bottom, s.pt(5))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)
            }

            // Weekday Header
            LazyVGrid(columns: columns, spacing: s.pt(2)) {
                ForEach(VocabMiniCalendarModel.weekdays, id: \.self) { weekday in
                    Text(weekday)
                        .font(s.font(11, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, s.pt(2))
                }
            }

            // Day Cells
            LazyVGrid(columns: columns, spacing: s.pt(2)) {
                ForEach(cells) { cell in
                    let isStart = cell.date == bounds.start
                    let isEnd = cell.date == bounds.end
                    let isEndpoint = isStart || isEnd
                    let isInRange = cell.date > bounds.start && cell.date < bounds.end
                    let isToday = cell.date == todayStart
                    let isHovered = hoveredDayId == cell.id

                    Button {
                        let res = VocabMiniCalendarModel.handleDayClick(
                            cell.date,
                            rangeStart: startDate,
                            rangeEnd: endDate,
                            pickingStart: pickingStart,
                            calendar: calendar
                        )
                        pickingStart = res.pickingStart
                        if res.didCompleteRange {
                            startDate = res.rangeStart
                            endDate = res.rangeEnd
                        }
                    } label: {
                        ZStack {
                            // Continuous range connector behind endpoints and middle cells
                            if isInRange {
                                Rectangle()
                                    .fill(palette.accentSoft)
                            } else if hasSpan && isStart {
                                HStack(spacing: 0) {
                                    Color.clear
                                    palette.accentSoft
                                }
                            } else if hasSpan && isEnd {
                                HStack(spacing: 0) {
                                    palette.accentSoft
                                    Color.clear
                                }
                            }

                            if isEndpoint {
                                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                    .fill(palette.accent)
                            } else if isHovered && !isInRange {
                                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                    .fill(palette.bgHover)
                            }

                            Text("\(cell.day)")
                                .font(s.font(12, weight: isEndpoint ? .semibold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(
                                    isEndpoint
                                        ? palette.accentInk
                                        : (cell.isOutsideMonth ? palette.inkMuted.opacity(0.45) : palette.inkPrimary)
                                )

                            if isToday && !isEndpoint {
                                Circle()
                                    .fill(palette.accent)
                                    .frame(width: s.pt(4), height: s.pt(4))
                                    .offset(y: s.pt(9))
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: s.pt(26))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        hoveredDayId = hovering ? cell.id : (hoveredDayId == cell.id ? nil : hoveredDayId)
                    }
                }
            }
        }
        .padding(s.pt(10))
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private func miniNavButton(icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(s.icon(10.5, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)
                .frame(width: s.pt(22), height: s.pt(22))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
