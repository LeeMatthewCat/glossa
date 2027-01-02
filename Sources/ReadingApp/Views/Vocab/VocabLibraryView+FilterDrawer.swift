import AppKit
import SwiftUI
import ReadingCore

struct VocabFilterDrawerScrollCueState: Equatable, Sendable {
    let hasOverflow: Bool
    let showTopFade: Bool
    let showBottomCue: Bool

    static let hidden = VocabFilterDrawerScrollCueState(
        hasOverflow: false,
        showTopFade: false,
        showBottomCue: false
    )

    static func evaluate(
        contentHeight: CGFloat,
        containerHeight: CGFloat,
        offsetY: CGFloat,
        tolerance: CGFloat = 2
    ) -> VocabFilterDrawerScrollCueState {
        guard containerHeight > 0, contentHeight > containerHeight + tolerance else {
            return .hidden
        }
        let maxOffset = max(0, contentHeight - containerHeight)
        let clampedOffset = max(0, min(maxOffset, offsetY))
        return VocabFilterDrawerScrollCueState(
            hasOverflow: true,
            showTopFade: clampedOffset > tolerance,
            showBottomCue: (maxOffset - clampedOffset) > tolerance
        )
    }
}

private enum VocabFilterDrawerScrollAnchor: Hashable {
    case tagsSection
}

struct VocabFilterDrawerContainer<Conditions: View, Footer: View>: View {
    let palette: ThemePalette
    @ViewBuilder let conditions: () -> Conditions
    @ViewBuilder let footer: () -> Footer

    @State private var scrollCueState: VocabFilterDrawerScrollCueState = .hidden
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { scrollProxy in
                ScrollView(.vertical) {
                    conditions()
                }
                .scrollIndicators(.visible)
                .onScrollGeometryChange(for: VocabFilterDrawerScrollCueState.self) { geo in
                    VocabFilterDrawerScrollCueState.evaluate(
                        contentHeight: geo.contentSize.height + geo.contentInsets.top + geo.contentInsets.bottom,
                        containerHeight: geo.containerSize.height,
                        offsetY: geo.contentOffset.y + geo.contentInsets.top
                    )
                } action: { _, newState in
                    scrollCueState = newState
                }
                .overlay(alignment: .top) {
                    if scrollCueState.showTopFade {
                        LinearGradient(
                            colors: [palette.bgSurfaceSoft, palette.bgSurfaceSoft.opacity(0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: s.pt(16))
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    }
                }
                .overlay(alignment: .bottom) {
                    if scrollCueState.showBottomCue {
                        ZStack(alignment: .bottom) {
                            LinearGradient(
                                colors: [palette.bgSurfaceSoft.opacity(0), palette.bgSurfaceSoft],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .frame(height: s.pt(38))
                            .allowsHitTesting(false)

                            Button {
                                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.25)) {
                                    scrollProxy.scrollTo(VocabFilterDrawerScrollAnchor.tagsSection, anchor: .bottom)
                                }
                            } label: {
                                HStack(spacing: s.pt(4)) {
                                    Image(systemName: "chevron.down")
                                        .font(s.icon(9.5, weight: .bold))
                                    Text("向下捲動查看更多標籤")
                                        .font(s.font(10.5, weight: .semibold))
                                }
                                .foregroundStyle(palette.accent)
                                .padding(.horizontal, s.pt(9))
                                .padding(.vertical, s.pt(3.5))
                                .background(palette.bgSurface, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .stroke(palette.borderHairline, lineWidth: 1)
                                )
                                .shadow(color: palette.cardShadow, radius: s.pt(3), x: 0, y: s.pt(1))
                            }
                            .buttonStyle(.plain)
                            .pointingHandHover()
                            .padding(.bottom, s.pt(5))
                            .accessibilityIdentifier("vocab-filter-drawer-scroll-cue")
                        }
                        .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.16), value: scrollCueState)
                .accessibilityIdentifier("vocab-filter-drawer-scroll")
            }

            footer()
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
                .accessibilityIdentifier("vocab-filter-drawer-footer")
        }
    }
}

struct InnerFilterScrollBox<Content: View>: View {
    let palette: ThemePalette
    @ViewBuilder let content: () -> Content

    @State private var scrollCueState: VocabFilterDrawerScrollCueState = .hidden
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)

        ScrollView(.vertical) {
            content()
        }
        .scrollIndicators(.visible)
        .onScrollGeometryChange(for: VocabFilterDrawerScrollCueState.self) { geo in
            VocabFilterDrawerScrollCueState.evaluate(
                contentHeight: geo.contentSize.height + geo.contentInsets.top + geo.contentInsets.bottom,
                containerHeight: geo.containerSize.height,
                offsetY: geo.contentOffset.y + geo.contentInsets.top
            )
        } action: { _, newState in
            scrollCueState = newState
        }
        .frame(maxHeight: s.pt(120))
        .background(palette.bgSurface, in: shape)
        .overlay(alignment: .top) {
            if scrollCueState.showTopFade {
                LinearGradient(
                    colors: [palette.bgSurface, palette.bgSurface.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: s.pt(14))
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if scrollCueState.showBottomCue {
                ZStack(alignment: .bottom) {
                    LinearGradient(
                        colors: [palette.bgSurface.opacity(0), palette.bgSurface],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: s.pt(22))

                    Image(systemName: "chevron.down")
                        .font(s.icon(8.5, weight: .bold))
                        .foregroundStyle(palette.inkMuted)
                        .padding(.bottom, s.pt(2.5))
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.14), value: scrollCueState)
        .clipShape(shape)
        .overlay(shape.stroke(palette.borderHairline, lineWidth: 1))
    }
}

extension VocabLibraryView {
    // MARK: - Inline Filter Drawer & Collapsed Filter Strip (#46, #47)

    var inlineFilterDrawer: some View {
        let dateColumns = Array(repeating: GridItem(.flexible(), spacing: s.pt(5)), count: 3)

        return VocabFilterDrawerContainer(palette: palette) {
            VStack(alignment: .leading, spacing: s.pt(11)) {
                // 0. Entry Form 3-way Sliding Segmented Control (全部 / 單字 / 片語, #69)
                VStack(alignment: .leading, spacing: s.pt(6)) {
                    Text("詞條型態")
                        .font(s.font(11.5, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)

                    SlidingSegmentedControl(
                        items: VocabFormFilter.allCases,
                        selection: formFilter,
                        palette: palette,
                        trackBackground: palette.bgCanvas,
                        onSelect: { form in
                            formFilter = form
                        }
                    ) { form, isSelected, ink in
                        Text(form.displayTitle)
                            .font(s.font(12, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .padding(.vertical, s.pt(5))
                    }
                }

                // 1. Date Presets + Expandable Themed Mini Calendar
                VStack(alignment: .leading, spacing: s.pt(6)) {
                    HStack {
                        Text("加入日期")
                            .font(s.font(11.5, weight: .semibold))
                            .foregroundStyle(palette.inkMuted)
                        Spacer()
                        if dateFilterPreset != .all {
                            Text(dateFilterBadgeLabel)
                                .font(s.font(11.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.accent)
                        }
                    }

                    VStack(spacing: 0) {
                        LazyVGrid(columns: dateColumns, spacing: s.pt(5)) {
                            ForEach(DateFilterPreset.allCases, id: \.self) { preset in
                                let isActive = dateFilterPreset == preset
                                Button {
                                    withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.22)) {
                                        dateFilterPreset = preset
                                        pickingRangeStart = nil
                                    }
                                } label: {
                                    Text(preset.displayTitle)
                                        .font(s.font(12, weight: isActive ? .semibold : .medium))
                                        .foregroundStyle(isActive ? palette.accent : palette.inkSecondary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, s.pt(5))
                                        .background(
                                            isActive ? palette.accentSoft : palette.bgSurface,
                                            in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                                .stroke(isActive ? palette.accent : palette.borderHairline, lineWidth: 1)
                                        )
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        CollapsibleDrawer(
                            isExpanded: dateFilterPreset == .custom,
                            openDuration: 0.22,
                            closeDuration: 0.18,
                            driftDistance: 8
                        ) {
                            VocabMiniCalendarView(
                                palette: palette,
                                startDate: $customDateFrom,
                                endDate: $customDateTo,
                                pickingStart: $pickingRangeStart,
                                displayedYear: $calendarYear,
                                displayedMonth: $calendarMonth,
                                today: Date()
                            )
                            .padding(.top, s.pt(8))
                        }
                    }
                }

                // 2. Origin 4-way Sliding Segmented Control
                VStack(alignment: .leading, spacing: s.pt(6)) {
                    Text("出處")
                        .font(s.font(11.5, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)

                    SlidingSegmentedControl(
                        items: VocabOriginFilter.allCases,
                        selection: originFilter,
                        palette: palette,
                        trackBackground: palette.bgCanvas,
                        onSelect: { origin in
                            originFilter = origin
                        }
                    ) { origin, isSelected, ink in
                        Text(shortOriginTitle(origin))
                            .font(s.font(12, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.vertical, s.pt(5))
                    }
                }

                // 3. Inline Scrollable Article List
                VStack(alignment: .leading, spacing: s.pt(6)) {
                    Text("出現文章")
                        .font(s.font(11.5, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)

                    InnerFilterScrollBox(palette: palette) {
                        VStack(spacing: s.pt(1)) {
                            articleOptionRow(
                                key: "all",
                                title: "全部文章",
                                isSelected: articleFilter == .all
                            ) {
                                articleFilter = .all
                            }

                            articleOptionRow(
                                key: "none",
                                title: "未出現於任何文章",
                                isSelected: articleFilter == .none
                            ) {
                                articleFilter = .none
                            }

                            if !appState.articles.isEmpty {
                                Rectangle()
                                    .fill(palette.borderHairline)
                                    .frame(height: 1)
                                    .padding(.horizontal, s.pt(6))
                                    .padding(.vertical, s.pt(3))

                                ForEach(appState.articles) { article in
                                    articleOptionRow(
                                        key: article.id,
                                        title: article.title,
                                        isSelected: articleFilter == .article(id: article.id)
                                    ) {
                                        articleFilter = .article(id: article.id)
                                    }
                                }
                            }
                        }
                        .padding(s.pt(4))
                    }
                }

                // 4. Single-Select Tag Filter (#49)
                VStack(alignment: .leading, spacing: s.pt(6)) {
                    Text("詞條標籤")
                        .font(s.font(11.5, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)

                    InnerFilterScrollBox(palette: palette) {
                        VStack(spacing: s.pt(1)) {
                            tagOptionRow(
                                key: "all",
                                title: "全部標籤",
                                count: nil,
                                isSelected: tagFilter == .all,
                                tagNameForActions: nil
                            ) {
                                tagFilter = .all
                            }

                            tagOptionRow(
                                key: "untagged",
                                title: "未貼標籤",
                                count: nil,
                                isSelected: tagFilter == .untagged,
                                tagNameForActions: nil
                            ) {
                                tagFilter = .untagged
                            }

                            if !appState.vocabTags.isEmpty {
                                Rectangle()
                                    .fill(palette.borderHairline)
                                    .frame(height: 1)
                                    .padding(.horizontal, s.pt(6))
                                    .padding(.vertical, s.pt(3))

                                ForEach(appState.vocabTags) { summary in
                                    tagOptionRow(
                                        key: "tag::\(summary.name)",
                                        title: "#\(summary.name)",
                                        count: summary.entryCount,
                                        isSelected: tagFilter == .tag(name: summary.name),
                                        tagNameForActions: summary.name
                                    ) {
                                        tagFilter = .tag(name: summary.name)
                                    }
                                }
                            }
                        }
                        .padding(s.pt(4))
                    }
                }
                .id(VocabFilterDrawerScrollAnchor.tagsSection)
            }
            .padding(.horizontal, s.pt(16))
            .padding(.vertical, s.pt(12))
        } footer: {
            // 5. Pinned Drawer Footer: Match Count + 取消 (clear & close) + 完成 (keep & close)
            HStack(spacing: s.pt(8)) {
                HStack(spacing: s.pt(3)) {
                    Text("符合")
                        .foregroundStyle(palette.inkSecondary)
                    Text("\(items.count)")
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundStyle(palette.accent)
                    Text("詞")
                        .foregroundStyle(palette.inkSecondary)
                }
                .font(s.font(12, weight: .medium))

                Spacer()

                Button("取消") {
                    formFilter = .all
                    dateFilterPreset = .all
                    originFilter = .all
                    articleFilter = .all
                    tagFilter = .all
                    pickingRangeStart = nil
                    isFilterDrawerOpen = false
                }
                .buttonStyle(.plain)
                .font(s.font(12, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .padding(.horizontal, s.pt(10))
                .padding(.vertical, s.pt(4.5))
                .background(Color.clear, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                .contentShape(Rectangle())

                Button("完成") {
                    isFilterDrawerOpen = false
                }
                .buttonStyle(.plain)
                .font(s.font(12, weight: .semibold))
                .foregroundStyle(palette.accentInk)
                .padding(.horizontal, s.pt(12))
                .padding(.vertical, s.pt(4.5))
                .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                .contentShape(Rectangle())
            }
            .padding(.horizontal, s.pt(16))
            .padding(.top, s.pt(10))
            .padding(.bottom, s.pt(12))
            .background(palette.bgSurfaceSoft)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)
            }
        }
    }

    private func tagOptionRow(
        key: String,
        title: String,
        count: Int?,
        isSelected: Bool,
        tagNameForActions: String?,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hoveredTagOptionKey == key

        return HStack(spacing: s.pt(4)) {
            Button(action: action) {
                HStack(spacing: s.pt(7)) {
                    Image(systemName: "checkmark")
                        .font(s.icon(10.5, weight: .semibold))
                        .frame(width: s.pt(13))
                        .opacity(isSelected ? 1 : 0)

                    Text(title)
                        .font(s.font(12, weight: isSelected ? .semibold : .regular))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let count {
                        Text("\(count)")
                            .font(s.font(11))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? palette.accent : palette.inkMuted)
                    }
                }
                .foregroundStyle(isSelected ? palette.accent : (isHovered ? palette.inkPrimary : palette.inkSecondary))
                .padding(.horizontal, s.pt(8))
                .padding(.vertical, s.pt(5.5))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let tagName = tagNameForActions {
                // @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item08MenuTagAndSort
                GlossaPopoverMenuButton(
                    palette: palette,
                    alignment: .trailing,
                    minWidth: 184,
                    helpText: "管理標籤「\(tagName)」",
                    entries: {
                        Self.tagMenuEntries(
                            onRename: {
                                renameTagDraft = tagName
                                renamingTagName = tagName
                            },
                            onDelete: {
                                if case .tag(let activeName) = tagFilter, activeName.lowercased() == tagName.lowercased() {
                                    tagFilter = .all
                                }
                                appState.deleteTag(named: tagName)
                            }
                        )
                    }
                ) { isOpen in
                    Image(systemName: "ellipsis")
                        .font(s.icon(10.5, weight: .semibold))
                        .foregroundStyle(isOpen ? palette.accent : palette.inkMuted)
                        .frame(width: s.pt(22), height: s.pt(22))
                        .background(
                            isOpen ? palette.accentSoft : Color.clear,
                            in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                        )
                        .overlay {
                            if isOpen {
                                RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                                    .stroke(palette.accent, lineWidth: 1)
                            }
                        }
                        .contentShape(Rectangle())
                        .opacity(isOpen || isHovered || isSelected ? 1 : 0.45)
                }
                .fixedSize()
            }
        }
        .background(
            RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                .fill(isSelected ? palette.accentSoft : (isHovered ? palette.bgHover : Color.clear))
        )
        .onHover { hovering in
            hoveredTagOptionKey = hovering ? key : (hoveredTagOptionKey == key ? nil : hoveredTagOptionKey)
        }
    }

    static func tagMenuEntries(
        onRename: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) -> [GlossaMenuEntry] {
        [
            .item(GlossaMenuItem(id: "tag-rename", title: "重新命名", systemImage: "pencil", iconColor: .secondary, action: onRename)),
            .divider(id: "tag-sep"),
            .item(GlossaMenuItem(id: "tag-delete", title: "刪除標籤", systemImage: "trash", isDestructive: true, action: onDelete))
        ]
    }

    private var tagFilterBadgeLabel: String {
        switch tagFilter {
        case .all: return "全部標籤"
        case .untagged: return "未貼標籤"
        case .tag(let name): return "#\(name)"
        }
    }

    private func articleOptionRow(
        key: String,
        title: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hoveredArticleOptionKey == key

        return Button(action: action) {
            HStack(spacing: s.pt(7)) {
                Image(systemName: "checkmark")
                    .font(s.icon(10.5, weight: .semibold))
                    .frame(width: s.pt(13))
                    .opacity(isSelected ? 1 : 0)

                Text(title)
                    .font(s.font(12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(isSelected ? palette.accent : (isHovered ? palette.inkPrimary : palette.inkSecondary))
            .padding(.horizontal, s.pt(8))
            .padding(.vertical, s.pt(5.5))
            .background(
                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                    .fill(isSelected ? palette.accentSoft : (isHovered ? palette.bgHover : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .onHover { hovering in
            hoveredArticleOptionKey = hovering ? key : (hoveredArticleOptionKey == key ? nil : hoveredArticleOptionKey)
        }
    }

    private func shortOriginTitle(_ origin: VocabOriginFilter) -> String {
        switch origin {
        case .all: return "全部"
        case .article: return "文章"
        case .extended: return "延伸"
        case .manual: return "手動"
        case .root: return "詞素庫"
        }
    }

    var dateFilterBadgeLabel: String {
        if dateFilterPreset == .custom {
            let a = min(customDateFrom, customDateTo)
            let b = max(customDateFrom, customDateTo)
            return "\(VocabMiniCalendarModel.formatShortMD(a))–\(VocabMiniCalendarModel.formatShortMD(b))"
        }
        return dateFilterPreset.displayTitle
    }

    private var articleFilterBadgeLabel: String {
        switch articleFilter {
        case .all:
            return "全部文章"
        case .none:
            return "未出現於任何文章"
        case .article(let id):
            return appState.articles.first(where: { $0.id == id })?.title ?? "指定文章"
        }
    }

    var activeFilterSummaryStrip: some View {
        HStack(alignment: .center, spacing: s.pt(8)) {
            WrappingFlowLayout(horizontalSpacing: s.pt(5), verticalSpacing: s.pt(5)) {
                if formFilter != .all {
                    activeFilterChip(label: formFilter.displayTitle) {
                        formFilter = .all
                    }
                }
                if dateFilterPreset != .all {
                    activeFilterChip(label: dateFilterBadgeLabel) {
                        dateFilterPreset = .all
                        pickingRangeStart = nil
                    }
                }
                if originFilter != .all {
                    activeFilterChip(label: originFilter.displayTitle) {
                        originFilter = .all
                    }
                }
                if articleFilter != .all {
                    activeFilterChip(label: articleFilterBadgeLabel) {
                        articleFilter = .all
                    }
                }
                if tagFilter != .all {
                    activeFilterChip(label: tagFilterBadgeLabel) {
                        tagFilter = .all
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text("\(items.count) 詞")
                .font(s.font(11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(palette.accent)
                .fixedSize()
        }
        .padding(.horizontal, s.pt(14))
        .padding(.vertical, s.pt(7))
    }

    private func activeFilterChip(label: String, onRemove: @escaping () -> Void) -> some View {
        HStack(spacing: s.pt(4)) {
            Text(label)
                .font(s.font(11.5, weight: .medium))
                .foregroundStyle(palette.accent)
                .lineLimit(1)
                .truncationMode(.tail)

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(s.icon(9, weight: .semibold))
                    .foregroundStyle(palette.inkMuted)
                    .padding(s.pt(2))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("移除此條件")
        }
        .padding(.horizontal, s.pt(7))
        .padding(.vertical, s.pt(3))
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    func resetAllFilters() {
        formFilter = .all
        dateFilterPreset = .all
        pickingRangeStart = nil
        originFilter = .all
        articleFilter = .all
        tagFilter = .all
        selectedFilter = .all
        searchQuery = ""
    }
}
