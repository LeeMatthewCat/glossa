import AppKit
import SwiftUI
import ReadingCore

extension VocabLibraryView {
    // MARK: - Left Column (Master List)

    var leftColumn: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: s.pt(11)) {
                HStack(alignment: .center, spacing: s.pt(8)) {
                    SidebarToggleButton(appState: appState)

                    Text("單字庫")
                        .font(s.font(20, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)

                    Spacer(minLength: s.pt(6))

                    Button {
                        showBatchImportSheet = true
                    } label: {
                        HStack(spacing: s.pt(4)) {
                            Image(systemName: "plus")
                                .font(s.icon(11, weight: .bold))
                            Text("批次加入")
                                .font(s.font(12, weight: .semibold))
                        }
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, s.pt(10))
                        .padding(.vertical, s.pt(5))
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                                .stroke(palette.accent.opacity(0.25), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("批次貼上考前單字清單")
                }

                HStack(spacing: s.pt(7)) {
                    searchField
                    iconFilterTriggerButton
                }

                categoryFilterSection
            }
            .padding(.horizontal, s.pt(16))
            .padding(.top, s.pt(18))
            .padding(.bottom, s.pt(12))
            .background(palette.bgCanvas)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)
            }
            .zIndex(2)

            GeometryReader { lowerGeo in
                let drawerMaxHeight = Self.filterDrawerMaxHeight(
                    availableHeight: lowerGeo.size.height,
                    scale: s
                )

                VStack(spacing: 0) {
                    CollapsibleDrawer(
                        isExpanded: isFilterDrawerOpen,
                        openDuration: 0.24,
                        closeDuration: 0.20,
                        driftDistance: 10,
                        maxHeight: drawerMaxHeight,
                        surfaceBackground: palette.bgSurfaceSoft,
                        topShadowColor: palette.cardShadow,
                        bottomBorderColor: palette.borderHairline
                    ) {
                        inlineFilterDrawer
                    }

                CollapsibleDrawer(
                    isExpanded: !isFilterDrawerOpen && currentCriteria.isSecondaryFilterActive,
                    openDuration: 0.22,
                    closeDuration: 0.18,
                    driftDistance: 6,
                    surfaceBackground: palette.bgSurfaceSoft,
                    topShadowColor: palette.cardShadow,
                    bottomBorderColor: palette.borderHairline
                ) {
                    activeFilterSummaryStrip
                }

                if items.isEmpty && dictionaryCandidates.isEmpty {
                    emptyListView
                } else {
                    ScrollViewReader { scrollProxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: s.pt(2)) {
                                ForEach(items) { item in
                                    vocabRow(item)
                                        .id(VocabTarget(lemma: item.lemma, isProperNoun: item.isProperNoun))
                                }

                                if !dictionaryCandidates.isEmpty {
                                    if !items.isEmpty {
                                        Divider()
                                            .overlay(palette.borderHairline)
                                            .padding(.vertical, s.pt(8))
                                            .padding(.horizontal, s.pt(6))
                                    }

                                    Text("詞典查詢結果（尚未收錄）")
                                        .font(s.font(11.5, weight: .semibold))
                                        .foregroundStyle(palette.inkMuted)
                                        .padding(.horizontal, s.pt(11))
                                        .padding(.top, items.isEmpty ? s.pt(4) : s.pt(2))
                                        .padding(.bottom, s.pt(4))

                                    ForEach(dictionaryCandidates) { candidate in
                                        dictionaryCandidateRow(candidate)
                                    }
                                }
                            }
                            .padding(.horizontal, s.pt(10))
                            .padding(.top, s.pt(8))
                            .padding(.bottom, s.pt(36))
                        }
                        .onAppear {
                            if let target = selectedTarget {
                                scrollProxy.scrollTo(target, anchor: .center)
                            }
                        }
                        .onChange(of: selectedTarget) { _, newTarget in
                            if let newTarget {
                                scrollProxy.scrollTo(newTarget, anchor: .center)
                            }
                        }
                    }
                }
            }
            .frame(width: lowerGeo.size.width, height: lowerGeo.size.height, alignment: .top)
            .clipped()
            }
            .zIndex(1)
        }
        .clipped()
    }

    private var searchField: some View {
        HStack(spacing: s.pt(7)) {
            Image(systemName: "magnifyingglass")
                .font(s.icon(13, weight: .medium))
                .foregroundStyle(palette.inkMuted)

            TextField("搜尋單字庫或查新單字／片語…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(s.font(13))
                .foregroundStyle(palette.inkPrimary)
                .onSubmit {
                    if items.isEmpty, let firstCandidate = dictionaryCandidates.first {
                        selectDictionaryCandidate(firstCandidate)
                    }
                }

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(s.icon(13, weight: .regular))
                        .foregroundStyle(palette.inkMuted)
                }
                .buttonStyle(.plain)
                .help("清除搜尋")
            }
        }
        .padding(.horizontal, s.pt(10))
        .frame(height: s.pt(34))
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                .stroke(palette.borderStrong, lineWidth: 1)
        )
    }

    private var iconFilterTriggerButton: some View {
        let count = activeSecondaryFilterCount
        let isHighlighted = isFilterDrawerOpen || count > 0

        return Button {
            isFilterDrawerOpen.toggle()
        } label: {
            HStack(spacing: count > 0 ? s.pt(5) : 0) {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(s.icon(13.5, weight: .medium))

                if count > 0 {
                    Text("\(count)")
                        .font(s.font(10.5, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(palette.accentInk)
                        .frame(minWidth: s.pt(17), minHeight: s.pt(17))
                        .padding(.horizontal, s.pt(3))
                        .background(palette.accent, in: Capsule())
                        .transition(.scale(scale: 0.55).combined(with: .opacity))
                }
            }
            .foregroundStyle(
                isHighlighted
                    ? palette.accent
                    : (isFilterTriggerHovered ? palette.inkPrimary : palette.inkSecondary)
            )
            .padding(.horizontal, s.pt(9))
            .frame(minWidth: s.pt(34), minHeight: s.pt(34), maxHeight: s.pt(34))
            .background(
                isHighlighted
                    ? palette.accentSoft
                    : (isFilterTriggerHovered ? palette.bgHover : palette.bgSurface),
                in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                    .stroke(isHighlighted ? palette.accent : palette.borderStrong, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isFilterTriggerHovered = hovering
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.22), value: count)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.18), value: isFilterDrawerOpen)
        .animation(.easeOut(duration: 0.14), value: isFilterTriggerHovered)
        .help("篩選條件")
        .accessibilityLabel(count > 0 ? "篩選條件（已啟用 \(count) 項）" : "篩選條件")
    }

    static let primaryCategoryFilters: [VocabFilter] = [.all, .unknown, .learning, .mastered]
    static let secondaryCategoryFilters: [VocabFilter] = [.cramStaged, .posFamily, .related, .properNoun]

    static func filterDrawerMaxHeight(availableHeight: CGFloat, scale: InterfaceScaler) -> CGFloat? {
        guard availableHeight > 0 else { return nil }
        return max(0, floor(availableHeight - scale.pt(8)))
    }

    static func primaryCategorySegmentTone(for filter: VocabFilter) -> SlidingSegmentTone {
        switch filter {
        case .unknown: return .unknown
        case .learning: return .learning
        case .mastered: return .mastered
        default: return .neutralPrimary
        }
    }

    private var categoryFilterSection: some View {
        let primarySelection: VocabFilter? = Self.primaryCategoryFilters.contains(selectedFilter) ? selectedFilter : nil

        return VStack(spacing: s.pt(6)) {
            SlidingSegmentedControl(
                items: Self.primaryCategoryFilters,
                selection: primarySelection,
                palette: palette,
                tone: Self.primaryCategorySegmentTone(for:),
                onSelect: { filter in
                    selectedFilter = filter
                }
            ) { filter, isSelected, ink in
                HStack(spacing: s.pt(3)) {
                    Text(filter.displayTitle)
                        .font(s.font(12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(ink)
                    Text("\(filteredCounts.count(for: filter))")
                        .font(s.font(11, weight: isSelected ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? ink.opacity(0.88) : palette.inkMuted)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.vertical, s.pt(5))
                .padding(.horizontal, s.pt(2))
            }

            let secondaryColumns = Array(repeating: GridItem(.flexible(), spacing: s.pt(4)), count: 2)
            LazyVGrid(columns: secondaryColumns, spacing: s.pt(4)) {
                ForEach(Self.secondaryCategoryFilters, id: \.self) { filter in
                    secondaryCategoryTab(filter)
                }
            }
        }
    }

    private func secondaryCategoryTab(_ filter: VocabFilter) -> some View {
        let isActive = selectedFilter == filter
        return HoverHighlightButton(
            isSelected: isActive, activeFill: palette.bgActive, hoverFill: palette.bgHover, cornerRadius: 6
        ) {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.2)) {
                selectedFilter = filter
            }
        } label: {
            HStack(spacing: s.pt(4)) {
                Text(filter.displayTitle)
                    .font(s.font(12, weight: isActive ? .semibold : .medium))
                Text("\(filteredCounts.count(for: filter))")
                    .font(s.font(11))
                    .monospacedDigit()
                    .opacity(0.75)
            }
            .foregroundStyle(isActive ? palette.accent : palette.inkSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity)
            .padding(.vertical, s.pt(5))
            .padding(.horizontal, s.pt(4))
        }
    }

    private func vocabRow(_ item: VocabSummaryItem) -> some View {
        let target = VocabTarget(lemma: item.lemma, isProperNoun: item.isProperNoun)
        let isSelected = selectedTarget == target
        let subtitle: String = {
            if item.isProperNoun {
                if !item.properNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return item.properNote }
                return item.zhBrief.isEmpty ? "專有名詞（尚未填寫筆記）" : item.zhBrief
            }
            return item.zhBrief.isEmpty ? "（尚無簡短釋義）" : item.zhBrief
        }()

        return HoverHighlightButton(
            isSelected: isSelected, activeFill: palette.bgActive, hoverFill: palette.bgHover, cornerRadius: 7
        ) {
            NSApp.keyWindow?.makeFirstResponder(nil)
            navStack.removeAll()
            selectedTarget = target
        } label: {
            HStack(spacing: s.pt(10)) {
                statusDot(entryKind: item.entryKind, familiarity: item.familiarity)

                VStack(alignment: .leading, spacing: s.pt(2)) {
                    HStack(alignment: .firstTextBaseline, spacing: s.pt(6)) {
                        Text(item.displayForm)
                            .font(s.font(15, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)

                        if !item.primaryPos.isEmpty {
                            let isPhrasePill = !item.isProperNoun && item.entryForm == .phrase
                            Text(item.primaryPos)
                                .font(s.font(11, weight: .medium))
                                .foregroundStyle(
                                    item.isProperNoun
                                        ? palette.hlProperDot
                                        : (isPhrasePill ? palette.phraseInk : palette.accent)
                                )
                                .padding(.horizontal, s.pt(5))
                                .padding(.vertical, s.pt(1))
                                .background(
                                    RoundedRectangle(cornerRadius: s.pt(4), style: .continuous)
                                        .fill(
                                            item.isProperNoun
                                                ? palette.hlProperSurface
                                                : (isPhrasePill ? palette.phraseBg : palette.accentSoft)
                                        )
                                )
                        }

                        if item.isFreeRoot {
                            Text("本身即字根")
                                .font(s.font(9.5, weight: .medium))
                                .foregroundStyle(palette.rootInk)
                                .padding(.horizontal, s.pt(5))
                                .padding(.vertical, s.pt(1))
                                .background(
                                    RoundedRectangle(cornerRadius: s.pt(4), style: .continuous)
                                        .fill(palette.rootBg)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: s.pt(4), style: .continuous)
                                        .stroke(palette.rootBorder, lineWidth: 1)
                                )
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }

                    Text(subtitle)
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, s.pt(11))
            .padding(.vertical, s.pt(9))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func dictionaryCandidateRow(_ candidate: DictionarySearchCandidate) -> some View {
        let target = VocabTarget(lemma: candidate.lemma, isProperNoun: false)
        let isSelected = selectedTarget == target
        let subtitle: String = {
            if !candidate.zhBrief.isEmpty { return candidate.zhBrief }
            return candidate.isInReferenceDictionary
                ? "點選查看完整詞條與離線翻譯"
                : "點選查看系統字典／離線翻譯或直接加入單字庫"
        }()

        return HoverHighlightButton(
            isSelected: isSelected, activeFill: palette.bgActive, hoverFill: palette.bgHover, cornerRadius: 7
        ) {
            selectDictionaryCandidate(candidate)
        } label: {
            HStack(spacing: s.pt(10)) {
                Image(systemName: "plus.circle")
                    .font(s.icon(11, weight: .medium))
                    .foregroundStyle(isSelected ? palette.accent : palette.inkMuted)
                    .frame(width: s.pt(10), height: s.pt(10))

                VStack(alignment: .leading, spacing: s.pt(2)) {
                    HStack(alignment: .firstTextBaseline, spacing: s.pt(6)) {
                        Text(candidate.displayForm)
                            .font(s.font(15, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)

                        if !candidate.primaryPos.isEmpty {
                            Text(candidate.primaryPos)
                                .font(s.font(11, weight: .medium))
                                .foregroundStyle(palette.accent)
                                .padding(.horizontal, s.pt(5))
                                .padding(.vertical, s.pt(1))
                                .background(RoundedRectangle(cornerRadius: s.pt(4), style: .continuous).fill(palette.accentSoft))
                        }

                        if let surface = candidate.matchedFromSurface {
                            let labelSuffix = candidate.inflectionLabel.map { " · \($0)" } ?? ""
                            Text("來自 \(surface)\(labelSuffix)")
                                .font(s.font(11))
                                .foregroundStyle(palette.inkMuted)
                                .lineLimit(1)
                        }
                    }

                    Text(subtitle)
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, s.pt(11))
            .padding(.vertical, s.pt(9))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func selectDictionaryCandidate(_ candidate: DictionarySearchCandidate) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        navStack.removeAll()
        if !candidate.isInReferenceDictionary {
            displayFormHints[candidate.lemma] = candidate.displayForm
        }
        selectedTarget = VocabTarget(lemma: candidate.lemma, isProperNoun: false)
    }

    @ViewBuilder
    func statusDot(entryKind: VocabEntryKind, familiarity: Familiarity?) -> some View {
        switch entryKind {
        case .active:
            let color: Color = {
                switch familiarity ?? .unknown {
                case .unknown: return palette.hlUnknownDot
                case .learning: return palette.hlLearningDot
                case .mastered: return palette.hlMasteredDot
                }
            }()
            Circle()
                .fill(color)
                .frame(width: s.pt(8), height: s.pt(8))
        case .cramStaged:
            Circle()
                .fill(palette.hlCramDot)
                .frame(width: s.pt(8), height: s.pt(8))
        case .posFamily:
            Circle()
                .stroke(palette.hlPosFamilyDot, style: StrokeStyle(lineWidth: s.pt(1.5), dash: [s.pt(2.4), s.pt(1.8)]))
                .frame(width: s.pt(8), height: s.pt(8))
        case .related:
            Circle()
                .stroke(palette.hlRelatedDot, style: StrokeStyle(lineWidth: s.pt(1.5), dash: [s.pt(2.4), s.pt(1.8)]))
                .frame(width: s.pt(8), height: s.pt(8))
        case .properNoun:
            Circle()
                .fill(palette.hlProperDot)
                .frame(width: s.pt(8), height: s.pt(8))
        case .ignored:
            Circle()
                .fill(palette.inkMuted.opacity(0.4))
                .frame(width: s.pt(8), height: s.pt(8))
        }
    }

    private var emptyListView: some View {
        VStack(spacing: s.pt(10)) {
            Spacer()
            if appState.vocabCounts.all == 0 && searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Image(systemName: "character.book.closed")
                    .font(s.icon(28, weight: .light))
                    .foregroundStyle(palette.inkMuted.opacity(0.75))
                Text("單字庫還是空的，去文章點字加入，或在上方搜尋英文單字直接新增")
                    .font(s.font(13.5, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)
                    .multilineTextAlignment(.center)
            } else if currentCriteria.isSecondaryFilterActive || !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(s.icon(24, weight: .light))
                    .foregroundStyle(palette.inkMuted.opacity(0.75))
                Text("目前篩選條件下沒有符合的單字")
                    .font(s.font(13.5))
                    .foregroundStyle(palette.inkMuted)
                    .multilineTextAlignment(.center)
                Button("清除篩選條件") {
                    resetAllFilters()
                }
                .buttonStyle(.plain)
                .font(s.font(12.5, weight: .semibold))
                .foregroundStyle(palette.accent)
                .padding(.horizontal, s.pt(12))
                .padding(.vertical, s.pt(6))
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
            } else {
                Text("「\(selectedFilter.displayTitle)」分類目前沒有詞條。")
                    .font(s.font(13.5))
                    .foregroundStyle(palette.inkMuted)
                    .multilineTextAlignment(.center)
            }
            Spacer()
        }
        .padding(.horizontal, s.pt(24))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
