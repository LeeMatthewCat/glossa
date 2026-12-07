import AppKit
import SwiftUI
import ReadingCore

enum VocabKeyAction: Equatable {
    case toggleExampleTranslations
    case consumeNoOp
    case passthrough
}

enum VocabKeyboardRouter {
    static func route(
        charactersIgnoringModifiers: String?,
        modifiers: NSEvent.ModifierFlags,
        hasExamples: Bool
    ) -> VocabKeyAction {
        let relevant = modifiers.intersection([.command, .control, .option, .shift])
        guard relevant == .command,
              charactersIgnoringModifiers?.lowercased() == "t" else {
            return .passthrough
        }
        return hasExamples ? .toggleExampleTranslations : .consumeNoOp
    }
}

struct VocabLibraryView: View {
    let appState: AppState

    private struct VocabTarget: Hashable {
        let lemma: String
        let isProperNoun: Bool
    }

    @State private var selectedFilter: VocabFilter = .all
    @State private var searchQuery: String = ""
    @State private var isFilterDrawerOpen: Bool = false
    @State private var dateFilterPreset: DateFilterPreset = .all
    @State private var customDateFrom: Date = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
    @State private var customDateTo: Date = Date()
    @State private var pickingRangeStart: Date? = nil
    @State private var calendarYear: Int
    @State private var calendarMonth: Int
    @State private var originFilter: VocabOriginFilter = .all
    @State private var articleFilter: VocabArticleFilter = .all
    @State private var tagFilter: VocabTagFilter = .all
    @State private var renamingTagName: String? = nil
    @State private var renameTagDraft: String = ""
    @State private var hoveredTagOptionKey: String? = nil
    @State private var showBatchImportSheet: Bool = false
    @State private var cramFourWayLemmasInView: Set<String> = []
    @State private var filteredCounts: VocabFilterCounts = .init()
    @State private var expandedSourceGroups: Set<String> = []
    @State private var items: [VocabSummaryItem] = []
    @State private var dictionaryCandidates: [DictionarySearchCandidate] = []
    @State private var displayFormHints: [String: String] = [:]
    @State private var selectedTarget: VocabTarget? = nil
    @State private var detail: VocabDetail? = nil
    @State private var navStack: [VocabTarget] = []

    @State private var properNoteDraft: String = ""
    @State private var loadedNoteTarget: VocabTarget? = nil
    @State private var lastSavedNote: String = ""
    @State private var noteSaveState: NoteSaveState = .idle
    @State private var noteSaveTask: Task<Void, Never>? = nil

    @State private var hoveredRowId: String? = nil
    @State private var hoveredSourceId: String? = nil
    @State private var hoveredSecondaryFilter: VocabFilter? = nil
    @State private var hoveredArticleOptionKey: String? = nil
    @State private var isFilterTriggerHovered: Bool = false
    @State private var fallbackTranslationRequest: OfflineBatchTranslationRequest? = nil
    @State private var isRefreshingFallback: Bool = false
    @State private var fallbackNotice: String? = nil
    @State private var inFlightFallbackLemma: String? = nil
    @State private var attemptedRefreshLemmas: Set<String> = []

    @State private var exampleTranslation = ExampleTranslationPresentation()
    @State private var exampleTranslationRequest: OfflineBatchTranslationRequest? = nil
    @State private var keyMonitor: Any? = nil

    private let fixedReferenceDate: Date?

    enum DateFilterPreset: String, CaseIterable, Hashable {
        case all
        case today
        case yesterday
        case last7Days
        case olderThan7Days
        case custom

        var displayTitle: String {
            switch self {
            case .all: return "全部"
            case .today: return "今天"
            case .yesterday: return "昨天"
            case .last7Days: return "7 天"
            case .olderThan7Days: return "7 天前"
            case .custom: return "自訂"
            }
        }

        func vocabDateFilter(customFrom: Date, customTo: Date) -> VocabDateFilter {
            switch self {
            case .all: return .all
            case .today: return .today
            case .yesterday: return .yesterday
            case .last7Days: return .last7Days
            case .olderThan7Days: return .olderThan7Days
            case .custom: return .custom(from: customFrom, to: customTo)
            }
        }
    }

    private enum NoteSaveState: Equatable {
        case idle
        case saving
        case saved
    }

    init(
        appState: AppState,
        initialSelectedFilter: VocabFilter = .all,
        initialFilterDrawerOpen: Bool = false,
        initialDatePreset: DateFilterPreset = .all,
        initialCustomFrom: Date? = nil,
        initialCustomTo: Date? = nil,
        initialOriginFilter: VocabOriginFilter = .all,
        initialArticleFilter: VocabArticleFilter = .all,
        initialTagFilter: VocabTagFilter = .all,
        initialExpandedSourceGroups: Set<String> = [],
        initialExpandExampleTranslations: Bool = false,
        referenceDate: Date? = nil
    ) {
        self.appState = appState
        self.fixedReferenceDate = referenceDate
        let anchorNow = referenceDate ?? Date()
        let cal = Calendar.current
        let resolvedTo = initialCustomTo ?? anchorNow
        let resolvedFrom = initialCustomFrom ?? (cal.date(byAdding: .day, value: -7, to: resolvedTo) ?? resolvedTo)
        let monthComps = cal.dateComponents([.year, .month], from: resolvedTo)

        _selectedFilter = State(initialValue: initialSelectedFilter)
        _isFilterDrawerOpen = State(initialValue: initialFilterDrawerOpen)
        _dateFilterPreset = State(initialValue: initialDatePreset)
        _customDateFrom = State(initialValue: resolvedFrom)
        _customDateTo = State(initialValue: resolvedTo)
        _calendarYear = State(initialValue: monthComps.year ?? 2026)
        _calendarMonth = State(initialValue: monthComps.month ?? 1)
        _originFilter = State(initialValue: initialOriginFilter)
        _articleFilter = State(initialValue: initialArticleFilter)
        _tagFilter = State(initialValue: initialTagFilter)
        _expandedSourceGroups = State(initialValue: initialExpandedSourceGroups)
        _filteredCounts = State(initialValue: appState.vocabCounts)
        if initialExpandExampleTranslations {
            var pres = ExampleTranslationPresentation()
            pres.isExpanded = true
            _exampleTranslation = State(initialValue: pres)
        }
    }

    private var effectiveNow: Date {
        fixedReferenceDate ?? Date()
    }

    private var currentCriteria: VocabListCriteria {
        VocabListCriteria(
            searchQuery: searchQuery,
            dateFilter: dateFilterPreset.vocabDateFilter(customFrom: customDateFrom, customTo: customDateTo),
            originFilter: originFilter,
            articleFilter: articleFilter,
            tagFilter: tagFilter
        )
    }

    private var activeSecondaryFilterCount: Int {
        (dateFilterPreset != .all ? 1 : 0)
            + (originFilter != .all ? 1 : 0)
            + (articleFilter != .all ? 1 : 0)
            + (tagFilter != .all ? 1 : 0)
    }

    private var palette: ThemePalette {
        appState.palette
    }

    var body: some View {
        HStack(spacing: 0) {
            leftColumn
                .frame(width: 324)
                .background(palette.bgCanvas)
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(width: 1)
                }

            rightColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.bgCanvas)
        }
        .onAppear {
            if let pending = appState.pendingVocabTagFilter {
                tagFilter = pending
                selectedFilter = .all
                appState.pendingVocabTagFilter = nil
            }
            refreshList(resetSelectionIfMissing: true)
            refreshDetail()
            installKeyboardMonitor()
        }
        .onChange(of: selectedFilter) { _, _ in
            navStack.removeAll()
            refreshList(resetSelectionIfMissing: true)
            refreshDetail()
        }
        .onChange(of: searchQuery) { _, _ in
            navStack.removeAll()
            refreshList(resetSelectionIfMissing: true)
            refreshDetail()
        }
        .onChange(of: dateFilterPreset) { _, _ in
            pickingRangeStart = nil
            navStack.removeAll()
            refreshList(resetSelectionIfMissing: true)
            refreshDetail()
        }
        .onChange(of: customDateFrom) { _, _ in
            if dateFilterPreset == .custom {
                refreshList(resetSelectionIfMissing: true)
                refreshDetail()
            }
        }
        .onChange(of: customDateTo) { _, _ in
            if dateFilterPreset == .custom {
                refreshList(resetSelectionIfMissing: true)
                refreshDetail()
            }
        }
        .onChange(of: originFilter) { _, _ in
            navStack.removeAll()
            refreshList(resetSelectionIfMissing: true)
            refreshDetail()
        }
        .onChange(of: articleFilter) { _, _ in
            navStack.removeAll()
            refreshList(resetSelectionIfMissing: true)
            refreshDetail()
        }
        .onChange(of: tagFilter) { _, _ in
            navStack.removeAll()
            refreshList(resetSelectionIfMissing: true)
            refreshDetail()
        }
        .onChange(of: appState.pendingVocabTagFilter) { _, pending in
            guard let pending else { return }
            tagFilter = pending
            selectedFilter = .all
            appState.pendingVocabTagFilter = nil
        }
        .onChange(of: appState.dataRevision) { _, _ in
            refreshList(resetSelectionIfMissing: false)
            refreshDetail()
        }
        .onChange(of: selectedTarget) { _, _ in
            cramFourWayLemmasInView.removeAll()
            resetExampleTranslationsState()
            refreshDetail()
        }
        .onDisappear {
            flushPendingProperNoteSave()
            removeKeyboardMonitor()
        }
        .offlineBatchTranslationTask(request: $fallbackTranslationRequest) { req, result in
            handleFallbackRefreshCompletion(request: req, result: result)
        }
        .offlineBatchTranslationTask(request: $exampleTranslationRequest) { req, result in
            handleExampleTranslationCompletion(request: req, result: result)
        }
        .alert(
            "重新命名標籤",
            isPresented: Binding(
                get: { renamingTagName != nil },
                set: { if !$0 { renamingTagName = nil } }
            )
        ) {
            TextField("新標籤名稱", text: $renameTagDraft)
            Button("取消", role: .cancel) {
                renamingTagName = nil
            }
            Button("儲存") {
                if let oldName = renamingTagName {
                    let cleanedNew = ReadingService.normalizeTagName(renameTagDraft)
                    if !cleanedNew.isEmpty {
                        appState.renameTag(from: oldName, to: cleanedNew)
                        if case .tag(let activeName) = tagFilter, activeName.lowercased() == oldName.lowercased() {
                            tagFilter = .tag(name: cleanedNew)
                        }
                    }
                }
                renamingTagName = nil
            }
        } message: {
            if let oldName = renamingTagName {
                Text("將「#\(oldName)」更名為新名稱（若新名稱已存在將自動合併詞條）。")
            }
        }
        .sheet(isPresented: $showBatchImportSheet) {
            BatchImportSheetView(
                appState: appState,
                onOpenVocabWithTag: { tagName in
                    showBatchImportSheet = false
                    if let tagName, !tagName.isEmpty {
                        tagFilter = .tag(name: tagName)
                        selectedFilter = .all
                    }
                    refreshList(resetSelectionIfMissing: true)
                    refreshDetail()
                },
                onStartQuickPreview: { result in
                    showBatchImportSheet = false
                    appState.startQuickPreview(from: result)
                },
                onDismiss: {
                    showBatchImportSheet = false
                }
            )
        }
        .sheet(
            isPresented: Binding(
                get: { appState.quickPreviewSession != nil },
                set: { if !$0 { appState.finishQuickPreview() } }
            )
        ) {
            QuickPreviewSheetView(
                appState: appState,
                onFinish: { tagName in
                    if let tagName, !tagName.isEmpty {
                        tagFilter = .tag(name: tagName)
                        selectedFilter = .all
                    }
                    refreshList(resetSelectionIfMissing: true)
                    refreshDetail()
                },
                onStartTagCram: { tagName in
                    appState.destination = .quiz
                    appState.pendingVocabTagFilter = nil
                    if let tagName = tagName.isEmpty ? nil : tagName {
                        appState.pendingStartTagCramName = tagName
                    }
                }
            )
        }
    }

    // MARK: - Left Column (Master List)

    private var leftColumn: some View {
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
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(items) { item in
                                vocabRow(item)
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
        let isHovered = hoveredSecondaryFilter == filter

        return Button {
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
            .foregroundStyle(isActive ? palette.accent : (isHovered ? palette.inkPrimary : palette.inkSecondary))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? palette.bgActive : (isHovered ? palette.bgHover : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredSecondaryFilter = hovering ? filter : (hoveredSecondaryFilter == filter ? nil : hoveredSecondaryFilter)
        }
    }

    private func vocabRow(_ item: VocabSummaryItem) -> some View {
        let target = VocabTarget(lemma: item.lemma, isProperNoun: item.isProperNoun)
        let isSelected = selectedTarget == target
        let isHovered = hoveredRowId == item.id

        let subtitle: String = {
            if item.isProperNoun {
                if !item.properNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return item.properNote
                }
                return item.zhBrief.isEmpty ? "專有名詞（尚未填寫筆記）" : item.zhBrief
            }
            return item.zhBrief.isEmpty ? "（尚無簡短釋義）" : item.zhBrief
        }()

        return Button {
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
                            Text(item.primaryPos)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(item.isProperNoun ? palette.hlProperDot : palette.accent)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(item.isProperNoun ? palette.hlProperSurface : palette.accentSoft)
                                )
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
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? palette.bgActive : (isHovered ? palette.bgHover : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredRowId = hovering ? item.id : (hoveredRowId == item.id ? nil : hoveredRowId)
        }
    }

    private func dictionaryCandidateRow(_ candidate: DictionarySearchCandidate) -> some View {
        let target = VocabTarget(lemma: candidate.lemma, isProperNoun: false)
        let rowId = "dict_\(candidate.lemma)"
        let isSelected = selectedTarget == target
        let isHovered = hoveredRowId == rowId

        let subtitle: String = {
            if !candidate.zhBrief.isEmpty {
                return candidate.zhBrief
            }
            return candidate.isInReferenceDictionary
                ? "點選查看完整詞條與離線翻譯"
                : "點選查看系統字典／離線翻譯或直接加入單字庫"
        }()

        return Button {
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
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(palette.accentSoft)
                                )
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
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? palette.bgActive : (isHovered ? palette.bgHover : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredRowId = hovering ? rowId : (hoveredRowId == rowId ? nil : hoveredRowId)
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
    private func statusDot(entryKind: VocabEntryKind, familiarity: Familiarity?) -> some View {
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

    // MARK: - Right Column (Detail Pane)

    private var rightColumn: some View {
        GeometryReader { geo in
            if let detail {
                let isWide = geo.size.width >= 620
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        detailHeader(detail)

                        if isWide {
                            HStack(alignment: .top, spacing: 34) {
                                leftDetailColumn(detail)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                rightDetailColumn(detail)
                                    .frame(width: min(max(geo.size.width * 0.34, 250), 380), alignment: .leading)
                            }
                            .padding(.top, 22)
                        } else {
                            VStack(alignment: .leading, spacing: 26) {
                                leftDetailColumn(detail)
                                Divider().overlay(palette.borderHairline)
                                rightDetailColumn(detail)
                            }
                            .padding(.top, 22)
                        }
                    }
                    .frame(maxWidth: 1120, alignment: .leading)
                    .padding(.horizontal, min(max(geo.size.width * 0.04, 24), 48))
                    .padding(.top, 28)
                    .padding(.bottom, 80)
                }
            } else {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "text.book.closed")
                        .font(.system(size: 32, weight: .ultraLight))
                        .foregroundStyle(palette.inkMuted.opacity(0.65))
                    Text(!dictionaryCandidates.isEmpty
                         ? "點選左側的詞典查詢結果即可檢視完整釋義並加入單字庫。"
                         : (appState.vocabCounts.all == 0
                            ? "單字庫還是空的，去文章點字加入，或在左側搜尋英文單字直接新增"
                            : "點選左側任一詞條以檢視完整釋義、關聯字與出處句子。"))
                        .font(.system(size: 14))
                        .foregroundStyle(palette.inkMuted)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func detailHeader(_ detail: VocabDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !navStack.isEmpty {
                Button {
                    popNavigation()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 12, weight: .semibold))
                        Text("返回上一詞")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.bottom, 4)
            }

            HStack(alignment: .center, spacing: 10) {
                Text(detail.displayForm)
                    .font(.system(size: 30, weight: .bold, design: .serif))
                    .foregroundStyle(palette.inkPrimary)
                    .textSelection(.enabled)

                let isWordSpeaking = appState.isSpeaking && appState.speakingText == detail.displayForm
                Button {
                    appState.toggleSpeak(detail.displayForm)
                } label: {
                    Image(systemName: isWordSpeaking ? "speaker.wave.2.fill" : "speaker.wave.2")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isWordSpeaking ? palette.accent : palette.inkSecondary)
                        .frame(width: 30, height: 30)
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(palette.borderHairline, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help("發音朗讀")

                if detail.isProperNoun {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(palette.hlProperDot)
                            .frame(width: 7, height: 7)
                        Text("專有名詞")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(palette.hlProperDot)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(palette.hlProperSurface, in: Capsule())
                    .overlay(Capsule().stroke(palette.hlProperBorder, lineWidth: 1))
                }

                Spacer(minLength: 8)

                headerMoreMenu(detail)
            }

            if let ipa = detail.dictionaryEntry?.ipa, !ipa.isEmpty {
                Text(ipa)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundStyle(palette.inkMuted)
                    .textSelection(.enabled)
            }

            headerStatusControls(detail)

            if let entry = detail.entry, entry.entryKind != .ignored {
                VocabTagEditorView(
                    tags: detail.tags,
                    allTags: appState.vocabTags,
                    palette: palette,
                    compact: false,
                    onAddTag: { tagName in
                        _ = appState.addTag(tagName, toLemma: detail.lemma, isProperNoun: detail.isProperNoun)
                        refreshDetail()
                    },
                    onRemoveTag: { tagName in
                        _ = appState.removeTag(tagName, fromLemma: detail.lemma, isProperNoun: detail.isProperNoun)
                        refreshDetail()
                    }
                )
                .padding(.top, 4)
            }
        }
        .padding(.bottom, 18)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)
        }
    }

    private func headerMoreMenu(_ detail: VocabDetail) -> some View {
        Menu {
            if detail.isProperNoun {
                Button("取消專有名詞") {
                    performMutation(toast: "已取消「\(detail.displayForm)」的專有名詞標記") {
                        try appState.service.removeProperNoun(lemma: detail.lemma)
                        if let general = try? appState.service.vocabDetail(lemma: detail.lemma, isProperNoun: false),
                           general.entry != nil {
                            selectedTarget = VocabTarget(lemma: detail.lemma, isProperNoun: false)
                        } else {
                            selectedTarget = nil
                        }
                    }
                }
            } else {
                Button("標為專有名詞") {
                    let properDisplay = capitalizedDisplayForm(for: detail.displayForm)
                    performMutation(toast: "已將「\(properDisplay)」標為專有名詞") {
                        try appState.service.markAsProperNoun(lemma: detail.lemma, displayForm: properDisplay)
                        selectedTarget = VocabTarget(lemma: detail.lemma, isProperNoun: true)
                    }
                }
            }

            Divider()

            if detail.entry?.entryKind == .ignored {
                Button("取消已忽略") {
                    performMutation(toast: "已取消忽略「\(detail.displayForm)」") {
                        try appState.service.unignore(lemma: detail.lemma)
                    }
                }
            } else {
                Button("標為已忽略") {
                    performMutation(toast: "已將「\(detail.displayForm)」標為已忽略") {
                        try appState.service.markAsIgnored(lemma: detail.lemma)
                        if navStack.isEmpty {
                            selectedTarget = nil
                        }
                    }
                }
            }

            if detail.entry != nil && !detail.isProperNoun {
                Divider()
                Button("移出單字庫", role: .destructive) {
                    performMutation(toast: "已將「\(detail.displayForm)」移出單字庫") {
                        try appState.service.removeGeneralEntry(lemma: detail.lemma)
                        if navStack.isEmpty {
                            selectedTarget = nil
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)
                .frame(width: 30, height: 30)
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("更多詞條操作")
    }

    static let headerControlHeight: CGFloat = 36

    @ViewBuilder
    private func headerStatusControls(_ detail: VocabDetail) -> some View {
        if detail.isProperNoun {
            VStack(alignment: .leading, spacing: 8) {
                if let entry = detail.entry {
                    originInlineBadge(entry: entry, originArticleTitle: detail.originArticleTitle)
                }
                properNounNoteEditor(detail)
            }
            .padding(.top, 6)
        } else if let entry = detail.entry {
            switch entry.entryKind {
            case .active:
                VocabFlowLayout(horizontalSpacing: 12, verticalSpacing: 8) {
                    if cramFourWayLemmasInView.contains(detail.lemma) {
                        FourWayVocabStatusControl(
                            selection: VocabStatusStage(familiarity: entry.familiarity ?? .unknown),
                            palette: palette,
                            height: Self.headerControlHeight
                        ) { stage in
                            _ = appState.setVocabStatusStage(lemma: detail.lemma, stage: stage)
                            refreshDetail()
                        }
                    } else {
                        familiaritySegmentedControl(lemma: detail.lemma, current: entry.familiarity ?? .unknown)
                    }
                    originInlineBadge(entry: entry, originArticleTitle: detail.originArticleTitle)
                }
                .padding(.top, 4)

            case .cramStaged:
                VocabFlowLayout(horizontalSpacing: 12, verticalSpacing: 8) {
                    FourWayVocabStatusControl(
                        selection: .cramStaged,
                        palette: palette,
                        height: Self.headerControlHeight
                    ) { stage in
                        cramFourWayLemmasInView.insert(detail.lemma)
                        _ = appState.setVocabStatusStage(lemma: detail.lemma, stage: stage)
                        refreshDetail()
                    }
                    originInlineBadge(entry: entry, originArticleTitle: detail.originArticleTitle)
                }
                .padding(.top, 4)

            case .posFamily, .related:
                VocabFlowLayout(horizontalSpacing: 12, verticalSpacing: 8) {
                    addToVocabHeaderButton(detail)
                    originInlineBadge(entry: entry, originArticleTitle: detail.originArticleTitle)
                }
                .padding(.top, 4)

            case .properNoun:
                properNounNoteEditor(detail)
                    .padding(.top, 6)

            case .ignored:
                HStack(spacing: 10) {
                    Text("此詞條已標為忽略")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkMuted)
                    Button("取消忽略") {
                        performMutation(toast: "已取消忽略「\(detail.displayForm)」") {
                            try appState.service.unignore(lemma: detail.lemma)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.accent)
                }
                .padding(.top, 4)
            }
        } else {
            // Navigated to an uncollected dictionary word via related-word jump
            HStack(spacing: 10) {
                addToVocabHeaderButton(detail)

                Text("尚未收入單字庫")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkMuted)
            }
            .padding(.top, 4)
        }
    }

    private func addToVocabHeaderButton(_ detail: VocabDetail) -> some View {
        Button {
            performMutation(toast: "已將「\(detail.displayForm)」加入單字庫") {
                try appState.service.collectActiveWord(
                    lemma: detail.lemma,
                    displayForm: detail.displayForm
                )
            }
        } label: {
            Label("加入單字庫", systemImage: "plus")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.accentInk)
                .padding(.horizontal, 14)
                .frame(height: Self.headerControlHeight)
                .background(palette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func familiaritySegmentedControl(lemma: String, current: Familiarity) -> some View {
        SlidingSegmentedControl(
            items: Familiarity.allCases,
            selection: current,
            palette: palette,
            tone: { level in
                switch level {
                case .unknown: return .unknown
                case .learning: return .learning
                case .mastered: return .mastered
                }
            },
            onSelect: { level in
                guard level != current else { return }
                performMutation(toast: "熟悉度已更新為「\(level.displayTitle)」") {
                    try appState.service.setFamiliarity(lemma: lemma, familiarity: level)
                }
            }
        ) { level, isSelected, ink in
            Text(level.displayTitle)
                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(ink)
                .frame(height: Self.headerControlHeight - 6)
        }
        .frame(width: 216)
    }

    private func properNounNoteEditor(_ detail: VocabDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(palette.hlProperDot)
                        .frame(width: 7, height: 7)
                    Text("專有名詞中文筆記")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.hlProperDot)
                }

                Spacer()

                switch noteSaveState {
                case .idle:
                    Text("輸入即自動儲存")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.inkMuted)
                case .saving:
                    Text("儲存中…")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.inkMuted)
                case .saved:
                    Text("已儲存")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.hlMasteredDot)
                }
            }

            TextField("填寫中文筆記，例如：Transformer 深度學習架構", text: $properNoteDraft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...4)
                .font(.system(size: 14))
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(palette.hlProperBorder, lineWidth: 1)
                )
                .onChange(of: properNoteDraft) { _, newValue in
                    scheduleProperNoteSave(lemma: detail.lemma, newNote: newValue)
                }
                .onSubmit {
                    saveProperNoteImmediately(lemma: detail.lemma, note: properNoteDraft)
                }
        }
        .padding(12)
        .background(palette.hlProperSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.hlProperBorder, lineWidth: 1)
        )
    }

    // MARK: - Detail Body: Left Column (Definitions/Inflections -> Examples -> Source Sentences)

    private func leftDetailColumn(_ detail: VocabDetail) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            definitionsSection(detail)
            sectionDivider
            examplesSection(detail)
            sectionDivider
            sourceSentencesSection(detail)
        }
    }

    private var sectionDivider: some View {
        Rectangle()
            .fill(palette.borderHairline)
            .frame(height: 1)
    }

    private func definitionsSection(_ detail: VocabDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("釋義與詞形變化")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            if let dict = detail.dictionaryEntry, !dict.definitions.isEmpty {
                CollapsibleDefinitionsView(
                    definitions: dict.definitions,
                    source: dict.source,
                    showEnglishDefinitions: appState.preferences.showEnglishDefinitions,
                    zhFontSize: 15,
                    zhFontWeight: .regular,
                    rowSpacing: 8,
                    palette: palette
                )
                .id(detail.lemma)
            } else if isRefreshingFallback {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在透過系統字典／離線翻譯查詢…")
                        .font(.system(size: 13.5))
                        .foregroundStyle(palette.inkMuted)
                }
            } else {
                Text("離線詞典與系統備援皆尚未收錄此詞條，仍可點擊上方加入單字庫或標記為專有名詞。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.inkMuted)
            }

            if isRefreshingFallback && detail.dictionaryEntry != nil {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("正在透過系統離線翻譯補齊中文…")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.inkMuted)
                }
            } else if let notice = fallbackNotice, !notice.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.inkMuted)
                    Text(notice)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.inkMuted)
                }
            }

            if let inflections = detail.dictionaryEntry?.inflections, !inflections.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text("詞形變化")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)
                        .padding(.top, 4)

                    VocabFlowLayout(horizontalSpacing: 7, verticalSpacing: 7) {
                        ForEach(Array(inflections.enumerated()), id: \.offset) { _, infl in
                            HStack(spacing: 5) {
                                if !infl.label.isEmpty {
                                    Text(infl.label)
                                        .font(.system(size: 12))
                                        .foregroundStyle(palette.inkMuted)
                                }
                                Text(infl.form)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(palette.inkPrimary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(palette.borderHairline, lineWidth: 1)
                            )
                        }
                    }
                }
            }
        }
    }

    private func examplesSection(_ detail: VocabDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("例句")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            if let examples = detail.dictionaryEntry?.examples, !examples.isEmpty {
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(Array(examples.enumerated()), id: \.offset) { _, example in
                        HStack(alignment: .top, spacing: 10) {
                            Rectangle()
                                .fill(palette.borderStrong)
                                .frame(width: 2)
                                .padding(.vertical, 2)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(
                                    ExampleHighlightRenderer.englishAttributedString(
                                        example.en,
                                        lemma: detail.lemma,
                                        surfaceForms: [detail.displayForm],
                                        inflections: detail.dictionaryEntry?.inflections.map(\.form) ?? [],
                                        resolveLemma: { appState.service.resolveLemma(for: $0).lemma },
                                        font: .system(size: 15, design: .serif),
                                        highlightFont: .system(size: 15, weight: .semibold, design: .serif),
                                        baseColor: palette.inkPrimary,
                                        palette: palette
                                    )
                                )
                                .lineSpacing(3)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)

                                ExampleTranslationSubtextView(
                                    example: example,
                                    presentation: exampleTranslation,
                                    definitions: detail.dictionaryEntry?.definitions ?? [],
                                    zhBrief: detail.dictionaryEntry?.zhBrief ?? "",
                                    palette: palette
                                )
                            }

                            Spacer(minLength: 4)

                            let isExampleSpeaking = appState.isSpeaking && appState.speakingText == example.en
                            Button {
                                appState.toggleSpeak(example.en)
                            } label: {
                                Image(systemName: isExampleSpeaking ? "speaker.wave.2.fill" : "speaker.wave.2")
                                    .font(.system(size: 12))
                                    .foregroundStyle(isExampleSpeaking ? palette.accent : palette.inkMuted)
                                    .frame(width: 26, height: 26)
                                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("朗讀例句")
                        }
                    }

                    ExampleTranslationErrorBanner(
                        presentation: exampleTranslation,
                        palette: palette
                    )
                }
            } else {
                Text("此詞條目前無收錄例句。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.inkMuted)
            }
        }
    }

    private func originInlineBadge(entry: VocabEntry, originArticleTitle: String?) -> some View {
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let addedDateLabel = dateFormatter.string(from: entry.createdAt)

        let detailText: String? = {
            switch entry.originKind {
            case .article:
                return originArticleTitle
            case .extended:
                let src = entry.originSourceLemma ?? entry.extendedSourceLemma
                let subKind: String? = {
                    if entry.entryKind == .posFamily { return "其他詞性" }
                    if entry.entryKind == .related { return "關聯字" }
                    return nil
                }()
                if let src, !src.isEmpty {
                    if let subKind { return "來自 \(src)（\(subKind)）" }
                    return "來自 \(src)"
                }
                return subKind
            case .manual:
                return nil
            }
        }()

        return HStack(spacing: 6) {
            Text("出處")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.inkMuted)
                .fixedSize()
            Text(entry.originKind.displayTitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.inkPrimary)
                .fixedSize()
            if let detailText, !detailText.isEmpty {
                Text("·")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize()
                Text(detailText)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: Self.headerControlHeight)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .help("加入日期：\(addedDateLabel)")
    }

    private func sourceSentencesSection(_ detail: VocabDetail) -> some View {
        let groups = ReadingService.groupSourceSentences(detail.sourceSentences, entry: detail.entry)

        return VStack(alignment: .leading, spacing: 10) {
            Text("出現於")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            if groups.isEmpty {
                Text("目前文章庫中尚未出現包含此詞條的句子。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.inkMuted)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(groups) { group in
                        let expandKey = "\(detail.lemma):\(group.articleId)"
                        let isExpanded = expandedSourceGroups.contains(expandKey)
                        let visibleSentences = isExpanded
                            ? [group.primarySentence] + group.remainingSentences
                            : [group.primarySentence]

                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(visibleSentences.enumerated()), id: \.element.id) { idx, match in
                                sourceSentenceCard(
                                    match,
                                    isOriginSentence: idx == 0 && group.isPrimaryOriginSentence
                                )
                            }

                            if !group.remainingSentences.isEmpty {
                                Button {
                                    if isExpanded {
                                        expandedSourceGroups.remove(expandKey)
                                    } else {
                                        expandedSourceGroups.insert(expandKey)
                                    }
                                } label: {
                                    Text(
                                        isExpanded
                                            ? "收合其餘 \(group.remainingSentences.count) 句 ▲"
                                            : "展開同文其餘 \(group.remainingSentences.count) 句 ▼"
                                    )
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(palette.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    private func sourceSentenceCard(_ match: SourceSentenceMatch, isOriginSentence: Bool = false) -> some View {
        let isHovered = hoveredSourceId == match.id
        let isTitleUnit = match.isTitle || match.focusIndex == 0

        return Button {
            appState.openArticle(id: match.articleId, focusIndex: match.focusIndex)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(match.articleTitle)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)

                    if isOriginSentence {
                        Text("加入原句")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }

                    if isTitleUnit {
                        Text("標題")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 3) {
                        Text("回到該句")
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isHovered ? palette.accent : palette.inkMuted)
                }

                Text(highlightedSourceSentence(match))
                    .font(.system(size: 15.5, design: .serif))
                    .foregroundStyle(palette.inkPrimary)
                    .lineSpacing(4)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isHovered ? palette.bgHover : palette.bgSurfaceSoft)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(isHovered ? palette.accent : palette.borderHairline, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredSourceId = hovering ? match.id : (hoveredSourceId == match.id ? nil : hoveredSourceId)
        }
    }

    private func highlightedSourceSentence(_ match: SourceSentenceMatch) -> AttributedString {
        let matchedSet = Set(match.matchedSurfaceForms.map { $0.lowercased() })
        let tokens = appState.service.tokenize(match.sentenceText)
        var combined = AttributedString()

        for token in tokens {
            var part = AttributedString(token.text)
            if token.isWord && matchedSet.contains(token.text.lowercased()) {
                part.backgroundColor = palette.accentSoft
                part.foregroundColor = palette.inkPrimary
                part.inlinePresentationIntent = .stronglyEmphasized
            }
            combined.append(part)
        }
        return combined
    }

    // MARK: - Detail Body: Right Column (Dedicated Related Words Panel)

    private func rightDetailColumn(_ detail: VocabDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("其他詞性與關聯字")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            if detail.relatedGroups.isEmpty {
                Text("此詞條目前無額外關聯字。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.inkMuted)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    if !detail.relatedGroups.properCounterparts.isEmpty {
                        relatedGroupSection(
                            title: "專有名詞／一般詞條對照",
                            dotColor: palette.hlProperDot,
                            items: detail.relatedGroups.properCounterparts
                        )
                    }
                    if !detail.relatedGroups.posFamily.isEmpty {
                        relatedGroupSection(
                            title: "其他詞性",
                            dotColor: palette.hlPosFamilyDot,
                            items: detail.relatedGroups.posFamily
                        )
                    }
                    if !detail.relatedGroups.synonyms.isEmpty {
                        relatedGroupSection(
                            title: "關聯字 · 語意相近",
                            dotColor: palette.hlRelatedDot,
                            items: detail.relatedGroups.synonyms
                        )
                    }
                    if !detail.relatedGroups.confusables.isEmpty {
                        relatedGroupSection(
                            title: "關聯字 · 形似字",
                            dotColor: palette.hlRelatedDot,
                            items: detail.relatedGroups.confusables
                        )
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private func relatedGroupSection(title: String, dotColor: Color? = nil, items: [RelatedWordItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if let dotColor {
                    Circle()
                        .stroke(dotColor, style: StrokeStyle(lineWidth: 1.5, dash: [2.4, 1.8]))
                        .frame(width: 7, height: 7)
                }
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(palette.inkMuted)
            }

            VocabFlowLayout(horizontalSpacing: 7, verticalSpacing: 7) {
                ForEach(items) { item in
                    relatedWordChip(item)
                }
            }
        }
    }

    private func relatedWordChip(_ item: RelatedWordItem) -> some View {
        Button {
            jumpToRelatedWord(item)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let kind = item.userEntryKind, kind != .ignored {
                    statusDot(entryKind: kind, familiarity: item.familiarity)
                        .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + 1 }
                }

                // Exact "英文 中文 詞性" format matching item.formattedDisplay
                Text(item.english)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)

                if !item.zhBrief.isEmpty {
                    Text(item.zhBrief)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkSecondary)
                }

                if !item.pos.isEmpty {
                    Text(item.pos)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(item.isProperNoun ? palette.hlProperDot : palette.accent)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(item.isProperNoun ? palette.hlProperSurface : palette.bgSurfaceSoft)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(item.isProperNoun ? palette.hlProperBorder : palette.borderHairline, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.formattedDisplay)
    }

    // MARK: - Inline Filter Drawer & Collapsed Filter Strip (#46, #47)

    private var inlineFilterDrawer: some View {
        let dateColumns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 3)

        return VStack(alignment: .leading, spacing: 11) {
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
                            today: effectiveNow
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
        }
    }

    private var dateFilterBadgeLabel: String {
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

    private var activeFilterSummaryStrip: some View {
        HStack(alignment: .center, spacing: 8) {
            VocabFlowLayout(horizontalSpacing: 5, verticalSpacing: 5) {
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

    private func resetAllFilters() {
        dateFilterPreset = .all
        pickingRangeStart = nil
        originFilter = .all
        articleFilter = .all
        tagFilter = .all
        selectedFilter = .all
        searchQuery = ""
    }

    // MARK: - Actions & Data Loading

    private func refreshList(resetSelectionIfMissing: Bool) {
        let snapshot = (try? appState.service.queryVocab(
            filter: selectedFilter,
            criteria: currentCriteria,
            now: effectiveNow
        )) ?? .init()
        let fetched = snapshot.items
        let candidates = (try? appState.service.searchUncollectedDictionary(query: searchQuery)) ?? []
        items = fetched
        filteredCounts = snapshot.counts
        dictionaryCandidates = candidates

        if let current = selectedTarget {
            let existsInSaved = fetched.contains { $0.lemma == current.lemma && $0.isProperNoun == current.isProperNoun }
            let existsInCandidates = !current.isProperNoun && candidates.contains { $0.lemma == current.lemma }
            if !existsInSaved && !existsInCandidates && resetSelectionIfMissing {
                selectedTarget = fetched.first.map { VocabTarget(lemma: $0.lemma, isProperNoun: $0.isProperNoun) }
            }
        } else {
            selectedTarget = fetched.first.map { VocabTarget(lemma: $0.lemma, isProperNoun: $0.isProperNoun) }
        }
    }

    private func refreshDetail() {
        if loadedNoteTarget != selectedTarget {
            flushPendingProperNoteSave()
        }

        guard let target = selectedTarget else {
            detail = nil
            loadedNoteTarget = nil
            properNoteDraft = ""
            lastSavedNote = ""
            noteSaveState = .idle
            isRefreshingFallback = false
            fallbackNotice = nil
            return
        }

        if loadedNoteTarget != target {
            if let inFlight = inFlightFallbackLemma, inFlight != target.lemma {
                // Allow retry if navigating away interrupts an in-flight offline translation
                attemptedRefreshLemmas.remove(inFlight)
                inFlightFallbackLemma = nil
            }
            isRefreshingFallback = false
            fallbackNotice = nil
        }

        var loaded = loadVocabDetailWithDisplayHint(for: target)
        if let current = loaded,
           needsFallbackLookup(for: current),
           !attemptedRefreshLemmas.contains(current.lemma) {
            loaded = triggerFallbackRefresh(for: target, current: current)
        }
        detail = loaded

        let incomingNote = loaded?.entry?.properNote ?? ""
        if loadedNoteTarget != target {
            loadedNoteTarget = target
            properNoteDraft = incomingNote
            lastSavedNote = incomingNote
            noteSaveState = .idle
        } else if incomingNote != lastSavedNote && noteSaveState != .saving {
            properNoteDraft = incomingNote
            lastSavedNote = incomingNote
        }
    }

    private func loadVocabDetailWithDisplayHint(for target: VocabTarget) -> VocabDetail? {
        guard let loaded = try? appState.service.vocabDetail(lemma: target.lemma, isProperNoun: target.isProperNoun) else {
            return nil
        }
        if loaded.entry == nil && loaded.dictionaryEntry?.source != .offlineReference,
           let hint = displayFormHints[target.lemma], !hint.isEmpty {
            return VocabDetail(
                lemma: loaded.lemma,
                displayForm: hint,
                isProperNoun: loaded.isProperNoun,
                entry: loaded.entry,
                dictionaryEntry: loaded.dictionaryEntry,
                sourceSentences: loaded.sourceSentences,
                relatedGroups: loaded.relatedGroups,
                hasStaleFallbackCache: loaded.hasStaleFallbackCache
            )
        }
        return loaded
    }

    private func needsFallbackLookup(for detail: VocabDetail) -> Bool {
        if detail.hasStaleFallbackCache { return true }
        guard let dict = detail.dictionaryEntry else { return true }
        return dict.hasMissingChineseDefinition
    }

    private func triggerFallbackRefresh(for target: VocabTarget, current: VocabDetail) -> VocabDetail {
        attemptedRefreshLemmas.insert(current.lemma)
        var latestDetail = current

        if let afterSys = try? appState.service.trySystemDictionaryFallback(
            for: current.lemma,
            preferProperNoun: target.isProperNoun,
            bypassLemmatization: true
        ) {
            if let refreshed = loadVocabDetailWithDisplayHint(for: target) {
                latestDetail = refreshed
            }
            items = (try? appState.service.listVocab(filter: selectedFilter, searchQuery: searchQuery)) ?? items
            dictionaryCandidates = (try? appState.service.searchUncollectedDictionary(query: searchQuery)) ?? dictionaryCandidates

            let targets = appState.service.pendingOfflineTranslationTargets(for: afterSys)
            if !targets.isEmpty {
                if AppleTranslationSupport.isAvailable {
                    if let previous = inFlightFallbackLemma, previous != current.lemma {
                        attemptedRefreshLemmas.remove(previous)
                    }
                    isRefreshingFallback = true
                    fallbackNotice = nil
                    inFlightFallbackLemma = current.lemma
                    fallbackTranslationRequest = OfflineBatchTranslationRequest(
                        lemma: current.lemma,
                        displayForm: latestDetail.displayForm,
                        items: targets.map { OfflineTranslationBatchItem(key: $0.pos, sourceText: $0.sourceText) }
                    )
                } else {
                    let hasEnglish = latestDetail.dictionaryEntry?.definitions.contains(where: { !$0.en.isEmpty }) == true
                    fallbackNotice = hasEnglish
                        ? "目前系統版本不支援蘋果內建離線翻譯，已為您保留英文釋義。"
                        : "目前系統版本不支援蘋果內建離線翻譯。"
                }
            }
        }
        return latestDetail
    }

    private func handleFallbackRefreshCompletion(
        request: OfflineBatchTranslationRequest,
        result: Result<[(String, String)], Error>
    ) {
        let reqLemma = request.lemma.lowercased()
        if inFlightFallbackLemma == reqLemma {
            inFlightFallbackLemma = nil
        }
        let isCurrent = fallbackTranslationRequest?.id == request.id
        if isCurrent {
            isRefreshingFallback = false
        }
        switch result {
        case .success(let pairs):
            _ = try? appState.service.saveOfflineTranslationFallbacks(
                lemma: request.lemma,
                displayForm: request.displayForm,
                translatedByPos: pairs.map { (pos: $0.0, zh: $0.1) }
            )
            items = (try? appState.service.listVocab(filter: selectedFilter, searchQuery: searchQuery)) ?? items
            dictionaryCandidates = (try? appState.service.searchUncollectedDictionary(query: searchQuery)) ?? dictionaryCandidates
            if let target = selectedTarget, target.lemma == reqLemma {
                fallbackNotice = nil
                detail = loadVocabDetailWithDisplayHint(for: target)
            }
        case .failure:
            if isCurrent, let target = selectedTarget, target.lemma == reqLemma {
                let hasEnglish = detail?.dictionaryEntry?.definitions.contains(where: { !$0.en.isEmpty }) == true
                fallbackNotice = hasEnglish
                    ? "系統離線翻譯尚未就緒（請在系統設定確認已下載繁體中文語言包），目前保留英文釋義。"
                    : "系統離線翻譯尚未就緒（請在系統設定確認已下載繁體中文語言包）。"
            }
        }
    }

    // MARK: - Example Sentence Translations & Keyboard Shortcut (#29)

    private func resetExampleTranslationsState() {
        exampleTranslation.reset()
        exampleTranslationRequest = nil
    }

    private func toggleExampleTranslations() {
        guard let currentDetail = detail,
              let examples = currentDetail.dictionaryEntry?.examples,
              !examples.isEmpty else {
            return
        }
        if let req = exampleTranslation.toggle(
            lemma: currentDetail.lemma,
            displayForm: currentDetail.displayForm,
            examples: examples,
            service: appState.service
        ) {
            exampleTranslationRequest = req
        }
    }

    private func handleExampleTranslationCompletion(
        request: OfflineBatchTranslationRequest,
        result: Result<[(String, String)], Error>
    ) {
        exampleTranslation.applyCompletion(
            request: request,
            isCurrentRequest: exampleTranslationRequest?.id == request.id,
            currentLemma: detail?.lemma,
            currentExamples: detail?.dictionaryEntry?.examples ?? [],
            result: result,
            service: appState.service
        )
    }

    private func installKeyboardMonitor() {
        removeKeyboardMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let keyWindow = NSApp.keyWindow {
                if !keyWindow.sheets.isEmpty {
                    return event
                }
                if let responder = keyWindow.firstResponder,
                   responder is NSTextView || responder is NSTextField {
                    return event
                }
            }

            guard appState.destination == .vocab else {
                return event
            }

            let hasExamples = !(detail?.dictionaryEntry?.examples.isEmpty ?? true)
            let action = VocabKeyboardRouter.route(
                charactersIgnoringModifiers: event.charactersIgnoringModifiers,
                modifiers: event.modifierFlags,
                hasExamples: hasExamples
            )
            switch action {
            case .toggleExampleTranslations:
                toggleExampleTranslations()
                return nil
            case .consumeNoOp:
                return nil
            case .passthrough:
                return event
            }
        }
    }

    private func removeKeyboardMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func flushPendingProperNoteSave() {
        noteSaveTask?.cancel()
        noteSaveTask = nil
        guard let target = loadedNoteTarget,
              target.isProperNoun,
              properNoteDraft != lastSavedNote else { return }
        do {
            try appState.service.updateProperNounNote(lemma: target.lemma, note: properNoteDraft)
            lastSavedNote = properNoteDraft
            noteSaveState = .saved
            appState.reloadAll()
        } catch {
            noteSaveState = .idle
        }
    }

    private func jumpToRelatedWord(_ item: RelatedWordItem) {
        if let current = selectedTarget {
            if current.lemma == item.lemma && current.isProperNoun == item.isProperNoun {
                return
            }
            navStack.append(current)
        }
        let targetLemma = item.lemma.isEmpty ? item.english.lowercased() : item.lemma
        selectedTarget = VocabTarget(lemma: targetLemma, isProperNoun: item.isProperNoun)
    }

    private func popNavigation() {
        guard let previous = navStack.popLast() else { return }
        selectedTarget = previous
    }

    private func scheduleProperNoteSave(lemma: String, newNote: String) {
        guard newNote != lastSavedNote else { return }
        noteSaveState = .saving
        noteSaveTask?.cancel()
        noteSaveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            saveProperNoteImmediately(lemma: lemma, note: newNote)
        }
    }

    private func saveProperNoteImmediately(lemma: String, note: String) {
        guard note != lastSavedNote else { return }
        noteSaveTask?.cancel()
        do {
            try appState.service.updateProperNounNote(lemma: lemma, note: note)
            lastSavedNote = note
            noteSaveState = .saved
            appState.reloadAll()
        } catch {
            noteSaveState = .idle
            appState.showToast("儲存筆記失敗：\(error.localizedDescription)")
        }
    }

    private func performMutation(toast: String, _ operation: () throws -> Void) {
        do {
            try operation()
            appState.reloadAll()
            appState.showToast(toast)
        } catch {
            appState.showToast("操作失敗：\(error.localizedDescription)")
        }
    }

    private func capitalizedDisplayForm(for text: String) -> String {
        guard let first = text.first else { return text }
        if text == text.lowercased() {
            return first.uppercased() + text.dropFirst()
        }
        return text
    }
}

// MARK: - Lightweight Wrapping Flow Layout

struct VocabFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6
    var verticalAlignment: VerticalAlignment = .center

    private struct Row {
        var items: [(subview: LayoutSubview, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        let childProposal = ProposedViewSize(width: maxWidth.isFinite ? maxWidth : nil, height: nil)
        var rows: [Row] = []
        var current = Row()

        for subview in subviews {
            let size = subview.sizeThatFits(childProposal)
            let nextWidth = current.items.isEmpty ? size.width : current.width + horizontalSpacing + size.width
            if !current.items.isEmpty && nextWidth > maxWidth {
                rows.append(current)
                current = Row()
            }
            let addedWidth = current.items.isEmpty ? size.width : horizontalSpacing + size.width
            current.items.append((subview, size))
            current.width += addedWidth
            current.height = max(current.height, size.height)
        }

        if !current.items.isEmpty {
            rows.append(current)
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = computeRows(maxWidth: maxWidth, subviews: subviews)
        let usedWidth = rows.map(\.width).max() ?? 0
        let totalHeight = rows.reduce(0) { $0 + $1.height }
            + verticalSpacing * CGFloat(max(rows.count - 1, 0))

        return CGSize(
            width: maxWidth.isFinite ? maxWidth : usedWidth,
            height: totalHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var currentY = bounds.minY

        for row in rows {
            var currentX = bounds.minX
            for item in row.items {
                let yOffset: CGFloat
                switch verticalAlignment {
                case .top:
                    yOffset = 0
                case .bottom:
                    yOffset = row.height - item.size.height
                default:
                    yOffset = (row.height - item.size.height) / 2
                }
                item.subview.place(
                    at: CGPoint(x: currentX, y: currentY + yOffset),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: min(item.size.width, bounds.width), height: item.size.height)
                )
                currentX += item.size.width + horizontalSpacing
            }
            currentY += row.height + verticalSpacing
        }
    }
}
