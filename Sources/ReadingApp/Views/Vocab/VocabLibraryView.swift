import SwiftUI
import ReadingCore

struct VocabLibraryView: View {
    let appState: AppState

    private struct VocabTarget: Hashable {
        let lemma: String
        let isProperNoun: Bool
    }

    @State private var selectedFilter: VocabFilter = .all
    @State private var searchQuery: String = ""
    @State private var items: [VocabSummaryItem] = []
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
    @State private var inFlightFallbackLemma: String? = nil
    @State private var attemptedRefreshLemmas: Set<String> = []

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
            refreshDetail()
        }
        .onDisappear {
            flushPendingProperNoteSave()
        }
        .offlineBatchTranslationTask(request: $fallbackTranslationRequest) { req, result in
            handleFallbackRefreshCompletion(request: req, result: result)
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

            if items.isEmpty {
                emptyListView
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(items) { item in
                            vocabRow(item)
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

            TextField("搜尋英文或中文釋義…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .foregroundStyle(palette.inkPrimary)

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
        case .extended:
            Circle()
                .stroke(palette.hlExtendedDot, style: StrokeStyle(lineWidth: 1.5, dash: [2.4, 1.8]))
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
            if appState.vocabCounts.all == 0 {
                Image(systemName: "character.book.closed")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(palette.inkMuted.opacity(0.75))
                Text("單字庫還是空的，去文章點字加入吧")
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
                    Text(appState.vocabCounts.all == 0
                         ? "單字庫還是空的，去文章點字加入吧"
                         : "點選左側任一詞條以檢視完整釋義、關聯字與出處句子。")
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

                if let source = detail.dictionaryEntry?.source {
                    DictionarySourceBadgeView(source: source, palette: palette)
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

            case .extended:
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
                            .stroke(palette.hlExtendedDot, style: StrokeStyle(lineWidth: 1.5, dash: [2.4, 1.8]))
                            .frame(width: 8, height: 8)
                        if let src = entry.extendedSourceLemma, !src.isEmpty {
                            Text("延伸單字 · 來自 \(src)")
                        } else {
                            Text("延伸單字")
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
                    zhFontSize: 15,
                    zhFontWeight: .regular,
                    rowSpacing: 8,
                    palette: palette
                )
                .id(detail.lemma)
            } else {
                Text("離線詞典中尚無此詞條的詳細釋義。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.inkMuted)
            }

            if isRefreshingFallback {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("正在背景更新新版離線釋義…")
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

                                if !example.zh.isEmpty {
                                    Text(example.zh)
                                        .font(.system(size: 13))
                                        .foregroundStyle(palette.inkMuted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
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
            Text("關聯字")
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
                            items: detail.relatedGroups.properCounterparts
                        )
                    }
                    if !detail.relatedGroups.posFamily.isEmpty {
                        relatedGroupSection(
                            title: "其他詞性",
                            items: detail.relatedGroups.posFamily
                        )
                    }
                    if !detail.relatedGroups.synonyms.isEmpty {
                        relatedGroupSection(
                            title: "語意相近",
                            items: detail.relatedGroups.synonyms
                        )
                    }
                    if !detail.relatedGroups.confusables.isEmpty {
                        relatedGroupSection(
                            title: "形似字",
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

    private func relatedGroupSection(title: String, items: [RelatedWordItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.inkMuted)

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
        items = fetched

        if let current = selectedTarget {
            let existsInList = fetched.contains { $0.lemma == current.lemma && $0.isProperNoun == current.isProperNoun }
            if !existsInList && resetSelectionIfMissing {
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
            return
        }

        if loadedNoteTarget != target {
            if let inFlight = inFlightFallbackLemma, inFlight != target.lemma {
                // Allow retry if navigating away interrupts an in-flight offline translation
                attemptedRefreshLemmas.remove(inFlight)
                inFlightFallbackLemma = nil
            }
            isRefreshingFallback = false
        }

        var loaded = try? appState.service.vocabDetail(lemma: target.lemma, isProperNoun: target.isProperNoun)
        if let current = loaded,
           current.hasStaleFallbackCache,
           !attemptedRefreshLemmas.contains(current.lemma) {
            loaded = triggerStaleFallbackRefresh(for: target, current: current)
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

    private func triggerStaleFallbackRefresh(for target: VocabTarget, current: VocabDetail) -> VocabDetail {
        attemptedRefreshLemmas.insert(current.lemma)
        var latestDetail = current

        if let afterSys = try? appState.service.trySystemDictionaryFallback(
            for: current.lemma,
            preferProperNoun: target.isProperNoun,
            bypassLemmatization: true
        ) {
            if !afterSys.hasStaleFallbackCache {
                if let refreshed = try? appState.service.vocabDetail(lemma: target.lemma, isProperNoun: target.isProperNoun) {
                    latestDetail = refreshed
                }
                items = (try? appState.service.listVocab(filter: selectedFilter, searchQuery: searchQuery)) ?? items
            }

            let targets = appState.service.pendingOfflineTranslationTargets(for: afterSys)
            if !targets.isEmpty && AppleTranslationSupport.isAvailable {
                if let previous = inFlightFallbackLemma, previous != current.lemma {
                    attemptedRefreshLemmas.remove(previous)
                }
                isRefreshingFallback = true
                inFlightFallbackLemma = current.lemma
                fallbackTranslationRequest = OfflineBatchTranslationRequest(
                    lemma: current.lemma,
                    displayForm: latestDetail.displayForm,
                    items: targets.map { OfflineTranslationBatchItem(key: $0.pos, sourceText: $0.sourceText) }
                )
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
        if fallbackTranslationRequest?.id == request.id {
            isRefreshingFallback = false
        }
        if case .success(let pairs) = result {
            _ = try? appState.service.saveOfflineTranslationFallbacks(
                lemma: request.lemma,
                displayForm: request.displayForm,
                translatedByPos: pairs.map { (pos: $0.0, zh: $0.1) }
            )
            items = (try? appState.service.listVocab(filter: selectedFilter, searchQuery: searchQuery)) ?? items
            if let target = selectedTarget, target.lemma == reqLemma {
                detail = try? appState.service.vocabDetail(lemma: target.lemma, isProperNoun: target.isProperNoun)
            }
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
