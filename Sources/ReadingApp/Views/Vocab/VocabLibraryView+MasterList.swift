import AppKit
import SwiftUI
import ReadingCore

extension VocabLibraryView {
    // MARK: - Left Column (Master List)

    var leftColumn: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .center, spacing: 8) {
                    Text("單字庫")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.leading, appState.sidebarCollapsed ? 38 : 0)

                    Spacer(minLength: 6)

                    Button {
                        showBatchImportSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .bold))
                            Text("批次加入")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(palette.accent.opacity(0.25), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("批次貼上考前單字清單")
                }

                HStack(spacing: 7) {
                    searchField
                    iconFilterTriggerButton
                }

                categoryFilterSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 12)
            .background(palette.bgCanvas)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)
            }
            .zIndex(2)

            VStack(spacing: 0) {
                CollapsibleDrawer(
                    isExpanded: isFilterDrawerOpen,
                    openDuration: 0.24,
                    closeDuration: 0.20,
                    driftDistance: 10,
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
                            LazyVStack(alignment: .leading, spacing: 2) {
                                ForEach(items) { item in
                                    vocabRow(item)
                                        .id(VocabTarget(lemma: item.lemma, isProperNoun: item.isProperNoun))
                                }

                                if !dictionaryCandidates.isEmpty {
                                    if !items.isEmpty {
                                        Divider()
                                            .overlay(palette.borderHairline)
                                            .padding(.vertical, 8)
                                            .padding(.horizontal, 6)
                                    }

                                    Text("詞典查詢結果（尚未收錄）")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(palette.inkMuted)
                                        .padding(.horizontal, 11)
                                        .padding(.top, items.isEmpty ? 4 : 2)
                                        .padding(.bottom, 4)

                                    ForEach(dictionaryCandidates) { candidate in
                                        dictionaryCandidateRow(candidate)
                                    }
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.top, 8)
                            .padding(.bottom, 36)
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
            .clipped()
            .zIndex(1)
        }
        .clipped()
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.inkMuted)

            TextField("搜尋單字庫或查新單字／片語…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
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
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkMuted)
                }
                .buttonStyle(.plain)
                .help("清除搜尋")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.borderStrong, lineWidth: 1)
        )
    }

    private var iconFilterTriggerButton: some View {
        let count = activeSecondaryFilterCount
        let isHighlighted = isFilterDrawerOpen || count > 0

        return Button {
            isFilterDrawerOpen.toggle()
        } label: {
            HStack(spacing: count > 0 ? 5 : 0) {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 13.5, weight: .medium))

                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10.5, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(palette.accentInk)
                        .frame(minWidth: 17, minHeight: 17)
                        .padding(.horizontal, 3)
                        .background(palette.accent, in: Capsule())
                        .transition(.scale(scale: 0.55).combined(with: .opacity))
                }
            }
            .foregroundStyle(
                isHighlighted
                    ? palette.accent
                    : (isFilterTriggerHovered ? palette.inkPrimary : palette.inkSecondary)
            )
            .padding(.horizontal, 9)
            .frame(minWidth: 34, minHeight: 34, maxHeight: 34)
            .background(
                isHighlighted
                    ? palette.accentSoft
                    : (isFilterTriggerHovered ? palette.bgHover : palette.bgSurface),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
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

    private static let primaryCategoryFilters: [VocabFilter] = [.all, .unknown, .learning, .mastered]
    private static let secondaryCategoryFilters: [VocabFilter] = [.posFamily, .related, .properNoun]

    private var categoryFilterSection: some View {
        let primarySelection: VocabFilter? = Self.primaryCategoryFilters.contains(selectedFilter) ? selectedFilter : nil

        return VStack(spacing: 6) {
            SlidingSegmentedControl(
                items: Self.primaryCategoryFilters,
                selection: primarySelection,
                palette: palette,
                tone: { filter in
                    switch filter {
                    case .unknown: return .unknown
                    case .learning: return .learning
                    case .mastered: return .mastered
                    default: return .neutral
                    }
                },
                onSelect: { filter in
                    selectedFilter = filter
                }
            ) { filter, isSelected, ink in
                HStack(spacing: 3) {
                    Text(filter.displayTitle)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(ink)
                    Text("\(filteredCounts.count(for: filter))")
                        .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? ink.opacity(0.88) : palette.inkMuted)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.vertical, 5)
                .padding(.horizontal, 2)
            }

            HStack(spacing: 4) {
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
            HStack(spacing: 4) {
                Text(filter.displayTitle)
                    .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                Text("\(filteredCounts.count(for: filter))")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .opacity(0.75)
            }
            .foregroundStyle(isActive ? palette.accent : palette.inkSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .padding(.horizontal, 4)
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
            HStack(spacing: 10) {
                statusDot(entryKind: item.entryKind, familiarity: item.familiarity)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.displayForm)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)

                        if !item.primaryPos.isEmpty {
                            let isPhrasePill = !item.isProperNoun && item.entryForm == .phrase
                            Text(item.primaryPos)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(
                                    item.isProperNoun
                                        ? palette.hlProperDot
                                        : (isPhrasePill ? palette.phraseInk : palette.accent)
                                )
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(
                                            item.isProperNoun
                                                ? palette.hlProperSurface
                                                : (isPhrasePill ? palette.phraseBg : palette.accentSoft)
                                        )
                                )
                        }

                        if item.isFreeRoot {
                            Text("本身即字根")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(palette.rootInk)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(palette.rootBg)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .stroke(palette.rootBorder, lineWidth: 1)
                                )
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }

                    Text(subtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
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
            HStack(spacing: 10) {
                Image(systemName: "plus.circle")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isSelected ? palette.accent : palette.inkMuted)
                    .frame(width: 10, height: 10)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(candidate.displayForm)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)

                        if !candidate.primaryPos.isEmpty {
                            Text(candidate.primaryPos)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.accent)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(palette.accentSoft))
                        }

                        if let surface = candidate.matchedFromSurface {
                            let labelSuffix = candidate.inflectionLabel.map { " · \($0)" } ?? ""
                            Text("來自 \(surface)\(labelSuffix)")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.inkMuted)
                                .lineLimit(1)
                        }
                    }

                    Text(subtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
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
                .frame(width: 8, height: 8)
        case .cramStaged:
            Circle()
                .fill(palette.hlCramDot)
                .frame(width: 8, height: 8)
        case .posFamily:
            Circle()
                .stroke(palette.hlPosFamilyDot, style: StrokeStyle(lineWidth: 1.5, dash: [2.4, 1.8]))
                .frame(width: 8, height: 8)
        case .related:
            Circle()
                .stroke(palette.hlRelatedDot, style: StrokeStyle(lineWidth: 1.5, dash: [2.4, 1.8]))
                .frame(width: 8, height: 8)
        case .properNoun:
            Circle()
                .fill(palette.hlProperDot)
                .frame(width: 8, height: 8)
        case .ignored:
            Circle()
                .fill(palette.inkMuted.opacity(0.4))
                .frame(width: 8, height: 8)
        }
    }

    private var emptyListView: some View {
        VStack(spacing: 10) {
            Spacer()
            if appState.vocabCounts.all == 0 && searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Image(systemName: "character.book.closed")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(palette.inkMuted.opacity(0.75))
                Text("單字庫還是空的，去文章點字加入，或在上方搜尋英文單字直接新增")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)
                    .multilineTextAlignment(.center)
            } else if currentCriteria.isSecondaryFilterActive || !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(palette.inkMuted.opacity(0.75))
                Text("目前篩選條件下沒有符合的單字")
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.inkMuted)
                    .multilineTextAlignment(.center)
                Button("清除篩選條件") {
                    resetAllFilters()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(palette.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            } else {
                Text("「\(selectedFilter.displayTitle)」分類目前沒有詞條。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.inkMuted)
                    .multilineTextAlignment(.center)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
