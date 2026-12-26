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
    @Environment(\.interfaceScale) var uiScale
    var s: InterfaceScaler { InterfaceScaler(uiScale) }

    struct VocabTarget: Hashable {
        let lemma: String
        let isProperNoun: Bool
    }

    @State var selectedFilter: VocabFilter = .all
    @State var searchQuery: String = ""
    @State var isFilterDrawerOpen: Bool = false
    @State var dateFilterPreset: DateFilterPreset = .all
    @State var customDateFrom: Date = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
    @State var customDateTo: Date = Date()
    @State var pickingRangeStart: Date? = nil
    @State var calendarYear: Int
    @State var calendarMonth: Int
    @State var formFilter: VocabFormFilter = .all
    @State var originFilter: VocabOriginFilter = .all
    @State var articleFilter: VocabArticleFilter = .all
    @State var tagFilter: VocabTagFilter = .all
    @State var renamingTagName: String? = nil
    @State var renameTagDraft: String = ""
    @State var hoveredTagOptionKey: String? = nil
    @State var showBatchImportSheet: Bool = false
    @State var cramFourWayLemmasInView: Set<String> = []
    @State var filteredCounts: VocabFilterCounts = .init()
    @State var expandedSourceGroups: Set<String> = []
    @State var items: [VocabSummaryItem] = []
    @State var dictionaryCandidates: [DictionarySearchCandidate] = []
    @State var displayFormHints: [String: String] = [:]
    @State var selectedTarget: VocabTarget? = nil
    @State var detail: VocabDetail? = nil
    @State var navStack: [VocabTarget] = []

    @State var properNoteDraft: String = ""
    @State var loadedNoteTarget: VocabTarget? = nil
    @State var lastSavedNote: String = ""
    @State var noteSaveState: NoteSaveState = .idle
    @State var noteSaveTask: Task<Void, Never>? = nil

    @State var hoveredSourceId: String? = nil
    @State var hoveredArticleOptionKey: String? = nil
    @State var isFilterTriggerHovered: Bool = false
    @State var fallbackTranslationRequest: OfflineBatchTranslationRequest? = nil
    @State var isRefreshingFallback: Bool = false
    @State var fallbackNotice: String? = nil
    @State var inFlightFallbackLemma: String? = nil
    @State var attemptedRefreshLemmas: Set<String> = []
    @State var aiBackfillTask: Task<Void, Never>? = nil

    @State var exampleTranslation = ExampleTranslationPresentation()
    @State var exampleTranslationRequest: OfflineBatchTranslationRequest? = nil
    @State var keyMonitor: Any? = nil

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

    enum NoteSaveState: Equatable {
        case idle
        case saving
        case saved
    }

    init(appState: AppState) {
        self.appState = appState
        let now = Date()
        let cal = Calendar.current
        let resolvedFrom = cal.date(byAdding: .day, value: -7, to: now) ?? now
        let monthComps = cal.dateComponents([.year, .month], from: now)

        _customDateFrom = State(initialValue: resolvedFrom)
        _customDateTo = State(initialValue: now)
        _calendarYear = State(initialValue: monthComps.year ?? 2026)
        _calendarMonth = State(initialValue: monthComps.month ?? 1)
        _filteredCounts = State(initialValue: appState.vocabCounts)
    }

    static let addedDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df
    }()

    private struct FilterQueryKey: Equatable {
        let selectedFilter: VocabFilter
        let searchQuery: String
        let form: VocabFormFilter
        let datePreset: DateFilterPreset
        let customFrom: Date?
        let customTo: Date?
        let origin: VocabOriginFilter
        let article: VocabArticleFilter
        let tag: VocabTagFilter
    }

    private var filterQueryKey: FilterQueryKey {
        FilterQueryKey(
            selectedFilter: selectedFilter,
            searchQuery: searchQuery,
            form: formFilter,
            datePreset: dateFilterPreset,
            customFrom: dateFilterPreset == .custom ? customDateFrom : nil,
            customTo: dateFilterPreset == .custom ? customDateTo : nil,
            origin: originFilter,
            article: articleFilter,
            tag: tagFilter
        )
    }

    var currentCriteria: VocabListCriteria {
        VocabListCriteria(
            searchQuery: searchQuery,
            dateFilter: dateFilterPreset.vocabDateFilter(customFrom: customDateFrom, customTo: customDateTo),
            originFilter: originFilter,
            articleFilter: articleFilter,
            tagFilter: tagFilter,
            formFilter: formFilter
        )
    }

    var activeSecondaryFilterCount: Int {
        (formFilter != .all ? 1 : 0)
            + (dateFilterPreset != .all ? 1 : 0)
            + (originFilter != .all ? 1 : 0)
            + (articleFilter != .all ? 1 : 0)
            + (tagFilter != .all ? 1 : 0)
    }

    var currentReturnSnapshot: VocabLibraryReturnSnapshot {
        VocabLibraryReturnSnapshot(
            selectedFilter: selectedFilter,
            searchQuery: searchQuery,
            formFilter: formFilter,
            originFilter: originFilter,
            articleFilter: articleFilter,
            tagFilter: tagFilter,
            selectedLemma: selectedTarget?.lemma,
            selectedIsProperNoun: selectedTarget?.isProperNoun ?? false
        )
    }

    func applyPendingCrossPageVocabNavigationIfNeeded() {
        if let snapshot = appState.pendingVocabRestoreSnapshot {
            selectedFilter = snapshot.selectedFilter
            searchQuery = snapshot.searchQuery
            formFilter = snapshot.formFilter
            originFilter = snapshot.originFilter
            articleFilter = snapshot.articleFilter
            tagFilter = snapshot.tagFilter
            appState.pendingVocabRestoreSnapshot = nil
        }
        if let pending = appState.pendingVocabTarget {
            selectedTarget = VocabTarget(lemma: pending.lemma, isProperNoun: pending.isProperNoun)
            appState.pendingVocabTarget = nil
        }
    }

    var palette: ThemePalette {
        appState.palette
    }

    var body: some View {
        GeometryReader { geo in
            let masterWidth = geo.size.width > 0
                ? min(s.pt(324), max(s.pt(230), floor(geo.size.width * 0.47)))
                : s.pt(324)

            HStack(spacing: 0) {
                leftColumn
                    .frame(width: masterWidth)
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
        }
        .onAppear {
            if let pending = appState.pendingVocabTagFilter {
                tagFilter = pending
                selectedFilter = .all
                appState.pendingVocabTagFilter = nil
            }
            let hadPendingNavigation = (appState.pendingVocabTarget != nil || appState.pendingVocabRestoreSnapshot != nil)
            applyPendingCrossPageVocabNavigationIfNeeded()
            refreshList(resetSelectionIfMissing: !hadPendingNavigation)
            refreshDetail()
            installKeyboardMonitor()
        }
        .onChange(of: dateFilterPreset) { _, _ in
            pickingRangeStart = nil
        }
        .onChange(of: filterQueryKey) { _, _ in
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
        .onChange(of: appState.pendingVocabTarget) { _, pending in
            guard pending != nil else { return }
            applyPendingCrossPageVocabNavigationIfNeeded()
            refreshList(resetSelectionIfMissing: false)
            refreshDetail()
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
            appState.resetWordRootDrawer(in: .vocabDetail)
        }
        .offlineBatchTranslationTask(request: $fallbackTranslationRequest) { req, result in
            handleFallbackRefreshCompletion(request: req, result: result)
        }
        .offlineBatchTranslationTask(request: $exampleTranslationRequest) { req, result in
            handleExampleTranslationCompletion(request: req, result: result)
        }
        .glossaTextInputModal(
            isPresented: renamingTagName != nil,
            spec: Self.renameTagModalSpec(oldName: renamingTagName ?? ""),
            text: $renameTagDraft,
            palette: palette,
            onCancel: {
                renamingTagName = nil
            },
            onConfirm: {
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
        )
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
            .environment(\.interfaceScale, uiScale)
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
                    let hasTagSwitch = (tagName?.isEmpty == false)
                    if let tagName, !tagName.isEmpty {
                        tagFilter = .tag(name: tagName)
                        selectedFilter = .all
                    }
                    refreshList(resetSelectionIfMissing: hasTagSwitch)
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
            .environment(\.interfaceScale, uiScale)
        }
    }

    static func renameTagModalSpec(oldName: String) -> GlossaConfirmModalSpec {
        GlossaConfirmModalSpec(
            title: "重新命名標籤",
            message: "將「#\(oldName)」更名為新名稱（若新名稱已存在將自動合併詞條）。",
            confirmTitle: "儲存",
            role: .primary,
            textFieldPlaceholder: "新標籤名稱"
        )
    }

    // MARK: - Actions & Data Loading

    func refreshList(resetSelectionIfMissing: Bool) {
        let snapshot = (try? appState.service.queryVocab(
            filter: selectedFilter,
            criteria: currentCriteria,
            now: Date()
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

    func refreshDetail() {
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
            appState.resetWordRootDrawer(in: .vocabDetail)
            return
        }

        let targetChanged = (loadedNoteTarget != target)
        if targetChanged {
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

        if targetChanged || (!target.isProperNoun && appState.vocabWordRootDrawer.lemma != target.lemma) {
            appState.loadWordRootDrawer(
                forLemma: target.lemma,
                in: .vocabDetail,
                isProperNoun: target.isProperNoun
            )
        } else {
            appState.refreshWordRootDrawer(in: .vocabDetail)
        }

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
                linkedProperNoun: loaded.linkedProperNoun,
                dictionaryEntry: loaded.dictionaryEntry,
                sourceSentences: loaded.sourceSentences,
                relatedGroups: loaded.relatedGroups,
                hasStaleFallbackCache: loaded.hasStaleFallbackCache,
                originArticleTitle: loaded.originArticleTitle,
                tags: loaded.tags
            )
        }
        return loaded
    }

    private func needsFallbackLookup(for detail: VocabDetail) -> Bool {
        if detail.isProperNoun { return false }
        if detail.hasStaleFallbackCache { return true }
        guard let dict = detail.dictionaryEntry else { return true }
        return dict.hasMissingChineseDefinition
    }

    func triggerFallbackRefresh(for target: VocabTarget, current: VocabDetail) -> VocabDetail {
        attemptedRefreshLemmas.insert(current.lemma)
        aiBackfillTask?.cancel()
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
                if appState.service.hasEligibleAIModel(for: .lookupAndBackfill),
                   (try? appState.service.needsOnDemandAIDictionaryBackfill(lemma: current.lemma)) == true {
                    isRefreshingFallback = true
                    fallbackNotice = nil
                    inFlightFallbackLemma = current.lemma
                    let lemma = current.lemma
                    let display = latestDetail.displayForm
                    let contextSentence = latestDetail.sourceSentences.first?.sentenceText
                    aiBackfillTask = Task { @MainActor in
                        let ok = await appState.backfillDictionaryEntryWithAI(
                            lemma: lemma,
                            displayForm: display,
                            contextSentence: contextSentence
                        )
                        guard !Task.isCancelled else { return }
                        if inFlightFallbackLemma == lemma {
                            inFlightFallbackLemma = nil
                        }
                        if ok {
                            isRefreshingFallback = false
                            fallbackNotice = nil
                            items = (try? appState.service.listVocab(filter: selectedFilter, searchQuery: searchQuery)) ?? items
                            dictionaryCandidates = (try? appState.service.searchUncollectedDictionary(query: searchQuery)) ?? dictionaryCandidates
                            if selectedTarget == target {
                                detail = loadVocabDetailWithDisplayHint(for: target)
                            }
                        } else if AppleTranslationSupport.isAvailable {
                            fallbackTranslationRequest = OfflineBatchTranslationRequest(
                                lemma: lemma,
                                displayForm: display,
                                items: targets.map { OfflineTranslationBatchItem(key: $0.pos, sourceText: $0.sourceText) }
                            )
                        } else {
                            isRefreshingFallback = false
                        }
                    }
                } else if AppleTranslationSupport.isAvailable {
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

    func toggleExampleTranslations() {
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
            if GlossaWindowModalPresenter.isAnyModalPresenting {
                return event
            }
            if let keyWindow = NSApp.keyWindow, !keyWindow.sheets.isEmpty {
                return event
            }
            if isTextInputFirstResponder() {
                return event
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

    func flushPendingProperNoteSave() {
        noteSaveTask?.cancel()
        noteSaveTask = nil
        guard let target = loadedNoteTarget,
              target.isProperNoun,
              properNoteDraft != lastSavedNote else { return }
        do {
            try appState.service.updateProperNounNote(lemma: target.lemma, note: properNoteDraft)
            lastSavedNote = properNoteDraft
            noteSaveState = .saved
            appState.reloadVocabState(includeTags: false, includeQuizSummary: false)
        } catch {
            noteSaveState = .idle
        }
    }

    func jumpToRelatedWord(_ item: RelatedWordItem) {
        let targetLemma = item.lemma.isEmpty ? item.english.lowercased() : item.lemma
        navigateToVocabTarget(lemma: targetLemma, isProperNoun: item.isProperNoun)
    }

    func jumpToSavedCognate(_ item: SavedRootCognateItem) {
        navigateToVocabTarget(lemma: item.lemma, isProperNoun: item.isProperNoun)
    }

    private func navigateToVocabTarget(lemma: String, isProperNoun: Bool) {
        if let current = selectedTarget {
            if current.lemma == lemma && current.isProperNoun == isProperNoun {
                return
            }
            navStack.append(current)
        }
        selectedTarget = VocabTarget(lemma: lemma, isProperNoun: isProperNoun)
    }

    func popNavigation() {
        guard let previous = navStack.popLast() else { return }
        selectedTarget = previous
    }

    func scheduleProperNoteSave(lemma: String, newNote: String) {
        guard newNote != lastSavedNote else { return }
        noteSaveState = .saving
        noteSaveTask?.cancel()
        noteSaveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            saveProperNoteImmediately(lemma: lemma, note: newNote)
        }
    }

    func saveProperNoteImmediately(lemma: String, note: String) {
        guard note != lastSavedNote else { return }
        noteSaveTask?.cancel()
        do {
            try appState.service.updateProperNounNote(lemma: lemma, note: note)
            lastSavedNote = note
            noteSaveState = .saved
            appState.reloadVocabState(includeTags: false, includeQuizSummary: false)
        } catch {
            noteSaveState = .idle
            appState.showSidebarToast(
                badge: .error,
                title: "儲存筆記失敗",
                description: error.localizedDescription,
                duration: .long
            )
        }
    }

    func performMutation(
        badge: SidebarNoticeBadgeKind = .success,
        title: String,
        description: String,
        duration: SidebarNoticeAutoDismissDuration = .short,
        _ operation: () throws -> Void
    ) {
        do {
            try operation()
            appState.reloadVocabState()
            appState.showSidebarToast(
                badge: badge,
                title: title,
                description: description,
                duration: duration
            )
        } catch {
            appState.showSidebarToast(
                badge: .error,
                title: "操作失敗",
                description: error.localizedDescription,
                duration: .long
            )
        }
    }

    func capitalizedDisplayForm(for text: String) -> String {
        guard let first = text.first else { return text }
        if text == text.lowercased() {
            return first.uppercased() + text.dropFirst()
        }
        return text
    }
}
