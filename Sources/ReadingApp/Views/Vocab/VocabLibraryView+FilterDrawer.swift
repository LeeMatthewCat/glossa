import AppKit
import SwiftUI
import ReadingCore

extension VocabLibraryView {
    // MARK: - Inline Filter Drawer & Collapsed Filter Strip (#46, #47)

    var inlineFilterDrawer: some View {
        let dateColumns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 3)

        return VStack(alignment: .leading, spacing: 11) {
            // 0. Entry Form 3-way Sliding Segmented Control (全部 / 單字 / 片語, #69)
            VStack(alignment: .leading, spacing: 6) {
                Text("詞條型態")
                    .font(.system(size: 11.5, weight: .semibold))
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
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(ink)
                        .padding(.vertical, 5)
                }
            }

            // 1. Date Presets + Expandable Themed Mini Calendar
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("加入日期")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)
                    Spacer()
                    if dateFilterPreset != .all {
                        Text(dateFilterBadgeLabel)
                            .font(.system(size: 11.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(palette.accent)
                    }
                }

                VStack(spacing: 0) {
                    LazyVGrid(columns: dateColumns, spacing: 5) {
                        ForEach(DateFilterPreset.allCases, id: \.self) { preset in
                            let isActive = dateFilterPreset == preset
                            Button {
                                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.22)) {
                                    dateFilterPreset = preset
                                    pickingRangeStart = nil
                                }
                            } label: {
                                Text(preset.displayTitle)
                                    .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                                    .foregroundStyle(isActive ? palette.accent : palette.inkSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                    .background(
                                        isActive ? palette.accentSoft : palette.bgSurface,
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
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
                        .padding(.top, 8)
                    }
                }
            }

            // 2. Origin 4-way Sliding Segmented Control
            VStack(alignment: .leading, spacing: 6) {
                Text("出處")
                    .font(.system(size: 11.5, weight: .semibold))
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
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(ink)
                        .padding(.vertical, 5)
                }
            }

            // 3. Inline Scrollable Article List
            VStack(alignment: .leading, spacing: 6) {
                Text("出現文章")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.inkMuted)

                ScrollView {
                    VStack(spacing: 1) {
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
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)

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
                    .padding(4)
                }
                .frame(maxHeight: 120)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }

            // 4. Single-Select Tag Filter (#49)
            VStack(alignment: .leading, spacing: 6) {
                Text("詞條標籤")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.inkMuted)

                ScrollView {
                    VStack(spacing: 1) {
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
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)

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
                    .padding(4)
                }
                .frame(maxHeight: 120)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }

            // 5. Drawer Footer: Match Count + 取消 (clear & close) + 完成 (keep & close)
            HStack(spacing: 8) {
                HStack(spacing: 3) {
                    Text("符合")
                        .foregroundStyle(palette.inkSecondary)
                    Text("\(items.count)")
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundStyle(palette.accent)
                    Text("詞")
                        .foregroundStyle(palette.inkSecondary)
                }
                .font(.system(size: 12, weight: .medium))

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
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(Color.clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())

                Button("完成") {
                    isFilterDrawerOpen = false
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.accentInk)
                .padding(.horizontal, 12)
                .padding(.vertical, 4.5)
                .background(palette.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
            }
            .padding(.top, 10)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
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

        return HStack(spacing: 4) {
            Button(action: action) {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(width: 13)
                        .opacity(isSelected ? 1 : 0)

                    Text(title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let count {
                        Text("\(count)")
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? palette.accent : palette.inkMuted)
                    }
                }
                .foregroundStyle(isSelected ? palette.accent : (isHovered ? palette.inkPrimary : palette.inkSecondary))
                .padding(.horizontal, 8)
                .padding(.vertical, 5.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let tagName = tagNameForActions {
                Menu {
                    Button("重新命名") {
                        renameTagDraft = tagName
                        renamingTagName = tagName
                    }
                    Button("刪除標籤", role: .destructive) {
                        if case .tag(let activeName) = tagFilter, activeName.lowercased() == tagName.lowercased() {
                            tagFilter = .all
                        }
                        appState.deleteTag(named: tagName)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .opacity(isHovered || isSelected ? 1 : 0.45)
                .help("管理標籤「\(tagName)」")
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? palette.accentSoft : (isHovered ? palette.bgHover : Color.clear))
        )
        .onHover { hovering in
            hoveredTagOptionKey = hovering ? key : (hoveredTagOptionKey == key ? nil : hoveredTagOptionKey)
        }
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
            HStack(spacing: 7) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10.5, weight: .semibold))
                    .frame(width: 13)
                    .opacity(isSelected ? 1 : 0)

                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(isSelected ? palette.accent : (isHovered ? palette.inkPrimary : palette.inkSecondary))
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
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
        case .root: return "字根庫"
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
        HStack(alignment: .center, spacing: 8) {
            WrappingFlowLayout(horizontalSpacing: 5, verticalSpacing: 5) {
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
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(palette.accent)
                .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }

    private func activeFilterChip(label: String, onRemove: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(palette.accent)
                .lineLimit(1)
                .truncationMode(.tail)

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(palette.inkMuted)
                    .padding(2)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("移除此條件")
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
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
