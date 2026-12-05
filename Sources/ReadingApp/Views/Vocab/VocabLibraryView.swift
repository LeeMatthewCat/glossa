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
    @State private var fallbackTranslationRequest: OfflineBatchTranslationRequest? = nil
    @State private var isRefreshingFallback: Bool = false
    @State private var fallbackNotice: String? = nil
    @State private var inFlightFallbackLemma: String? = nil
    @State private var attemptedRefreshLemmas: Set<String> = []

    @State private var exampleTranslation = ExampleTranslationPresentation()
    @State private var exampleTranslationRequest: OfflineBatchTranslationRequest? = nil
    @State private var keyMonitor: Any? = nil

    private enum NoteSaveState: Equatable {
        case idle
        case saving
        case saved
    }

    init(appState: AppState) {
        self.appState = appState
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
        .onChange(of: appState.dataRevision) { _, _ in
            refreshList(resetSelectionIfMissing: false)
            refreshDetail()
        }
        .onChange(of: selectedTarget) { _, _ in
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
    }

    // MARK: - Left Column (Master List)

    private var leftColumn: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 11) {
                Text("單字庫")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.leading, appState.sidebarCollapsed ? 38 : 0)

                searchField

                VocabFlowLayout(horizontalSpacing: 5, verticalSpacing: 5) {
                    ForEach(VocabFilter.allCases, id: \.self) { filter in
                        filterPill(filter)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 13)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)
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
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.inkMuted)

            TextField("搜尋單字庫或查新單字／片語…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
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
        .padding(.vertical, 7)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(palette.borderStrong, lineWidth: 1)
        )
    }

    private func filterPill(_ filter: VocabFilter) -> some View {
        let isActive = selectedFilter == filter
        let count = appState.vocabCounts.count(for: filter)

        return Button {
            selectedFilter = filter
        } label: {
            HStack(spacing: 4) {
                Text(filter.displayTitle)
                Text("\(count)")
                    .monospacedDigit()
                    .opacity(isActive ? 0.9 : 0.72)
            }
            .font(.system(size: 12.5, weight: isActive ? .semibold : .medium))
            .foregroundStyle(isActive ? palette.accent : palette.inkSecondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? palette.bgActive : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
            } else if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(palette.inkMuted.opacity(0.75))
                Text("找不到符合「\(searchQuery)」的詞條")
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.inkMuted)
                    .multilineTextAlignment(.center)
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

    @ViewBuilder
    private func headerStatusControls(_ detail: VocabDetail) -> some View {
        if detail.isProperNoun {
            properNounNoteEditor(detail)
                .padding(.top, 6)
        } else if let entry = detail.entry {
            switch entry.entryKind {
            case .active:
                familiaritySegmentedControl(lemma: detail.lemma, current: entry.familiarity ?? .unknown)
                    .padding(.top, 4)

            case .posFamily, .related:
                let dotColor = (entry.entryKind == .posFamily) ? palette.hlPosFamilyDot : palette.hlRelatedDot
                let kindTitle = (entry.entryKind == .posFamily) ? "其他詞性" : "關聯字"
                HStack(spacing: 12) {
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
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 6) {
                        Circle()
                            .stroke(dotColor, style: StrokeStyle(lineWidth: 1.5, dash: [2.4, 1.8]))
                            .frame(width: 8, height: 8)
                        if let src = entry.extendedSourceLemma, !src.isEmpty {
                            Text("\(kindTitle) · 來自 \(src)")
                        } else {
                            Text(kindTitle)
                        }
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkMuted)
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
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)

                Text("尚未收入單字庫")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkMuted)
            }
            .padding(.top, 4)
        }
    }

    private func familiaritySegmentedControl(lemma: String, current: Familiarity) -> some View {
        HStack(spacing: 3) {
            ForEach(Familiarity.allCases, id: \.self) { level in
                let isSelected = level == current
                let dotColor: Color = {
                    switch level {
                    case .unknown: return palette.hlUnknownDot
                    case .learning: return palette.hlLearningDot
                    case .mastered: return palette.hlMasteredDot
                    }
                }()

                Button {
                    guard level != current else { return }
                    performMutation(toast: "熟悉度已更新為「\(level.displayTitle)」") {
                        try appState.service.setFamiliarity(lemma: lemma, familiarity: level)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(dotColor)
                            .frame(width: 7, height: 7)
                        Text(level.displayTitle)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? palette.bgSurface : Color.clear)
                            .shadow(color: isSelected ? Color.black.opacity(0.06) : .clear, radius: 2, y: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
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
                                Text(example.en)
                                    .font(.system(size: 15, design: .serif))
                                    .foregroundStyle(palette.inkPrimary)
                                    .lineSpacing(3)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)

                                ExampleTranslationSubtextView(
                                    example: example,
                                    presentation: exampleTranslation,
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

    private func sourceSentencesSection(_ detail: VocabDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("出處文章句子")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            if detail.sourceSentences.isEmpty {
                Text("目前文章庫中尚未出現包含此詞條的句子。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.inkMuted)
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(detail.sourceSentences) { match in
                        sourceSentenceCard(match)
                    }
                }
            }
        }
    }

    private func sourceSentenceCard(_ match: SourceSentenceMatch) -> some View {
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

    // MARK: - Actions & Data Loading

    private func refreshList(resetSelectionIfMissing: Bool) {
        let fetched = (try? appState.service.listVocab(filter: selectedFilter, searchQuery: searchQuery)) ?? []
        let candidates = (try? appState.service.searchUncollectedDictionary(query: searchQuery)) ?? []
        items = fetched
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

private struct VocabFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            usedWidth = max(usedWidth, currentX + size.width)
            currentX += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }

        return CGSize(
            width: maxWidth.isFinite ? maxWidth : usedWidth,
            height: currentY + rowHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            currentX += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
