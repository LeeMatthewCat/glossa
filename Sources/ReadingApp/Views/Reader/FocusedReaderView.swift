import AppKit
import SwiftUI
import ReadingCore

struct FocusedReaderView: View {
    @Bindable var appState: AppState
    let articleId: String

    @State private var article: Article? = nil
    @State private var focusedIndex: Int = 0
    @State private var cachedTranslations: [Int: SentenceTranslation] = [:]
    @State private var expandedTranslations: Set<Int> = []
    @State private var loadingTranslations: Set<Int> = []
    @State private var translationErrors: [Int: String] = [:]
    @State private var translationRequest: OfflineTranslationRequest? = nil

    @State private var lookupHistory = LookupHistory()
    @State private var activeLookupResult: WordLookupResult? = nil
    @State private var selectedTokenId: Int? = nil
    @State private var lastLookupItemByUnit: [Int: LookupItem] = [:]

    @State private var unitTokens: [Int: [TextToken]] = [:]
    @State private var unitHighlights: [Int: [Int: HighlightStyle]] = [:]
    @State private var keyMonitor: Any? = nil

    private var palette: ThemePalette { appState.palette }

    var body: some View {
        VStack(spacing: 0) {
            readerTopBar

            if let article {
                GeometryReader { proxy in
                    let columnWidth = min(1120, max(320, proxy.size.width - 96))

                    ScrollViewReader { scrollProxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                let units = article.focusUnits
                                ForEach(Array(units.enumerated()), id: \.element.id) { idx, unit in
                                    let needsParagraphGap: Bool = {
                                        if unit.isTitle { return false }
                                        guard idx > 0 else { return false }
                                        let prev = units[idx - 1]
                                        if prev.isTitle { return true }
                                        return prev.paragraphIndex != unit.paragraphIndex
                                    }()

                                    focusUnitBlock(unit: unit, columnWidth: columnWidth)
                                        .id(unit.index)
                                        .padding(.top, needsParagraphGap ? 26 : (unit.isTitle ? 0 : 4))
                                }
                            }
                            .frame(maxWidth: 1120, alignment: .leading)
                            .padding(.horizontal, 48)
                            .padding(.top, 32)
                            .padding(.bottom, 140)
                            .frame(maxWidth: .infinity)
                        }
                        .onChange(of: focusedIndex) { _, newIndex in
                            withAnimation(.easeOut(duration: 0.22)) {
                                scrollProxy.scrollTo(newIndex, anchor: .center)
                            }
                        }
                        .onAppear {
                            DispatchQueue.main.async {
                                scrollProxy.scrollTo(focusedIndex, anchor: .center)
                            }
                        }
                    }
                }
            } else {
                VStack(spacing: 12) {
                    Text("找不到這篇文章")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                    Button("返回文章庫") {
                        appState.destination = .articles
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.accent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(palette.bgCanvas)
        .offlineTranslationTask(request: $translationRequest) { req, result in
            handleTranslationCompletion(request: req, result: result)
        }
        .onAppear {
            loadArticle()
            installKeyboardMonitor()
        }
        .onDisappear {
            removeKeyboardMonitor()
            appState.stopSpeaking()
        }
        .onChange(of: appState.dataRevision) { _, _ in
            refreshHighlights()
            refreshActiveLookupIfOpen()
        }
        .onChange(of: appState.pendingReaderFocusIndex) { _, newPending in
            if let target = newPending, let article {
                let clamped = min(max(target, 0), max(0, article.totalFocusUnits - 1))
                appState.pendingReaderFocusIndex = nil
                moveFocus(to: clamped)
            }
        }
    }

    // MARK: - Minimal Top Bar

    private var readerTopBar: some View {
        HStack(spacing: 10) {
            Button {
                appState.stopSpeaking()
                appState.destination = .articles
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 30, height: 30)
                    .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .help("返回文章庫")

            Button {
                withAnimation(.easeOut(duration: 0.2)) {
                    appState.sidebarCollapsed.toggle()
                }
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 30, height: 30)
                    .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .help(appState.sidebarCollapsed ? "展開側邊欄" : "收合側邊欄")

            Text(article?.title ?? "")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.leading, 4)

            Spacer(minLength: 16)

            if let article {
                HStack(spacing: 10) {
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.borderHairline)
                            .frame(width: 76, height: 4)
                        Capsule()
                            .fill(palette.accent)
                            .frame(
                                width: max(0, min(76, 76 * CGFloat(article.progressPercent) / 100.0)),
                                height: 4
                            )
                    }
                    Text("\(article.progressPercent)%")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .monospacedDigit()
                        .frame(minWidth: 34, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, 24)
        .frame(height: 52)
        .background(palette.bgCanvas)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)
        }
    }

    // MARK: - Focus Unit Block (Title = 0, Sentences = 1...N)

    @ViewBuilder
    private func focusUnitBlock(unit: FocusUnit, columnWidth: CGFloat) -> some View {
        let isFocused = unit.index == focusedIndex
        let tokens = unitTokens[unit.index] ?? appState.service.tokenize(unit.text)
        let highlights = unitHighlights[unit.index] ?? [:]

        let baseBodySize = appState.preferences.fontSize.bodyFontSize
        let baseTitleSize = appState.preferences.fontSize.titleFontSize

        let fontSize: CGFloat = {
            if unit.isTitle {
                return isFocused ? baseTitleSize * 1.08 : baseTitleSize * 0.90
            } else {
                return isFocused ? baseBodySize * 1.15 : baseBodySize * 0.92
            }
        }()

        let isTranslationOpen = expandedTranslations.contains(unit.index)
        let isLookupOpen = isFocused && activeLookupResult != nil
        let isSpeakingUnit = appState.isSpeaking && appState.speakingText == unit.text

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                InteractiveSentenceTokensView(
                    text: unit.text,
                    tokens: tokens,
                    highlightStyles: highlights,
                    selectedTokenId: isFocused ? selectedTokenId : nil,
                    fontSize: fontSize,
                    fontWeight: unit.isTitle ? .semibold : .regular,
                    isSerif: true,
                    isFocused: isFocused,
                    palette: palette,
                    onTapWord: { token in
                        handleTapWord(token: token, in: unit)
                    }
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(isFocused ? 1.0 : (unit.isTitle ? 0.56 : 0.45))

                if isFocused {
                    HStack(spacing: 4) {
                        Button {
                            toggleTranslation(for: unit)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "character.book.closed")
                                    .font(.system(size: 13, weight: .medium))
                                Text("翻譯")
                                    .font(.system(size: 12.5, weight: .medium))
                            }
                            .foregroundStyle(isTranslationOpen ? palette.accent : palette.inkMuted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                isTranslationOpen ? palette.accentSoft : palette.bgHover,
                                in: RoundedRectangle(cornerRadius: 7)
                            )
                        }
                        .buttonStyle(.plain)
                        .help("翻譯此句 (T)")

                        Button {
                            appState.toggleSpeak(unit.text)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: isSpeakingUnit ? "speaker.wave.2.fill" : "speaker.wave.2")
                                    .font(.system(size: 13, weight: .medium))
                                Text("朗讀")
                                    .font(.system(size: 12.5, weight: .medium))
                            }
                            .foregroundStyle(isSpeakingUnit ? palette.accent : palette.inkMuted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                isSpeakingUnit ? palette.accentSoft : palette.bgHover,
                                in: RoundedRectangle(cornerRadius: 7)
                            )
                        }
                        .buttonStyle(.plain)
                        .help("朗讀此句 (R)")
                    }
                    .padding(.top, unit.isTitle ? 6 : 3)
                }
            }

            if isTranslationOpen {
                translationBlock(for: unit, isFocused: isFocused)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if isLookupOpen, let lookupResult = activeLookupResult {
                LookupTrayView(
                    appState: appState,
                    result: lookupResult,
                    history: lookupHistory,
                    availableWidth: max(300, columnWidth - 48),
                    onSelectHistoryIndex: { index in
                        jumpLookupHistory(to: index)
                    },
                    onGoBack: {
                        popLookupHistory()
                    },
                    onLookupChained: { item in
                        pushChainedLookup(item)
                    },
                    onRefreshLookup: { preferProper in
                        refreshActiveLookup(preferProperNoun: preferProper)
                    },
                    onClose: {
                        closeLookupTray()
                    }
                )
                .padding(.top, 16)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, isFocused ? 24 : 18)
        .padding(.vertical, isFocused ? 20 : 8)
        .background(
            RoundedRectangle(cornerRadius: isFocused ? 14 : 10)
                .fill(isFocused ? palette.bgSurface : Color.clear)
                .shadow(
                    color: isFocused ? palette.cardShadow : Color.clear,
                    radius: isFocused ? 14 : 0,
                    x: 0,
                    y: isFocused ? 4 : 0
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: isFocused ? 14 : 10)
                .stroke(isFocused ? palette.borderHairline : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if !isFocused {
                moveFocus(to: unit.index)
            }
        }
        .animation(.easeOut(duration: 0.2), value: isFocused)
        .animation(.easeOut(duration: 0.2), value: isTranslationOpen)
        .animation(.easeOut(duration: 0.2), value: isLookupOpen)
    }

    @ViewBuilder
    private func translationBlock(for unit: FocusUnit, isFocused: Bool) -> some View {
        let baseSize = appState.preferences.fontSize.bodyFontSize
        let transSize = isFocused ? max(15, baseSize * 0.80) : max(13, baseSize * 0.68)

        VStack(alignment: .leading, spacing: 6) {
            if isFocused {
                Divider()
                    .overlay(palette.borderHairline)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
            }

            if loadingTranslations.contains(unit.index) {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在使用 macOS 離線翻譯…")
                        .font(.system(size: 13.5))
                        .foregroundStyle(palette.inkMuted)
                }
                .padding(.top, 4)
            } else if let translation = cachedTranslations[unit.index] {
                Text(translation.translatedZh)
                    .font(.system(size: transSize))
                    .foregroundStyle(palette.inkSecondary)
                    .lineSpacing(4)
                    .opacity(isFocused ? 1.0 : 0.46)
                    .padding(.top, isFocused ? 2 : 5)
            } else if let errorText = translationErrors[unit.index] {
                HStack(alignment: .center, spacing: 10) {
                    Text(errorText)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkMuted)
                    Button("重試") {
                        requestOfflineTranslation(for: unit)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
                }
                .padding(.top, 4)
            }
        }
    }

    // MARK: - Data Loading & Focus Transitions

    private func loadArticle() {
        guard let fetched = try? appState.service.getArticle(id: articleId) else {
            article = nil
            return
        }
        article = fetched

        let initialFocus: Int
        if let pending = appState.pendingReaderFocusIndex {
            initialFocus = min(max(pending, 0), max(0, fetched.totalFocusUnits - 1))
            appState.pendingReaderFocusIndex = nil
        } else {
            initialFocus = min(max(fetched.lastFocusIndex, 0), max(0, fetched.totalFocusUnits - 1))
        }
        focusedIndex = initialFocus

        if let savedTranslations = try? appState.service.cachedTranslations(articleId: articleId) {
            cachedTranslations = savedTranslations
        }

        // Pre-tokenize all units once for snappy rendering.
        var tokenMap: [Int: [TextToken]] = [:]
        for unit in fetched.focusUnits {
            tokenMap[unit.index] = appState.service.tokenize(unit.text)
        }
        unitTokens = tokenMap
        refreshHighlights()

        // Ensure focus index is persisted if jumped from vocab library.
        if initialFocus != fetched.lastFocusIndex {
            persistFocus(initialFocus)
        }
    }

    private func refreshHighlights() {
        guard let article else { return }
        let showExtended = appState.preferences.showExtendedHighlights
        var map: [Int: [Int: HighlightStyle]] = [:]
        for unit in article.focusUnits {
            let tokens = unitTokens[unit.index] ?? appState.service.tokenize(unit.text)
            if let styles = try? appState.service.highlightStyles(forTokens: tokens, showExtendedHighlights: showExtended) {
                map[unit.index] = styles
            }
        }
        unitHighlights = map
    }

    private func moveFocus(to newIndex: Int) {
        guard let article else { return }
        let maxIdx = max(0, article.totalFocusUnits - 1)
        let clamped = min(max(newIndex, 0), maxIdx)
        guard clamped != focusedIndex else { return }

        closeLookupTray()
        focusedIndex = clamped
        persistFocus(clamped)
    }

    private func persistFocus(_ index: Int) {
        if let updated = try? appState.service.updateFocus(articleId: articleId, focusIndex: index) {
            article = updated
            if let listIdx = appState.articles.firstIndex(where: { $0.id == updated.id }) {
                appState.articles[listIdx] = updated
            }
        }
    }

    // MARK: - Inline Translation (#4)

    private func toggleTranslation(for unit: FocusUnit) {
        if expandedTranslations.contains(unit.index) {
            expandedTranslations.remove(unit.index)
            return
        }

        expandedTranslations.insert(unit.index)

        if cachedTranslations[unit.index] != nil {
            return
        }

        if let dbCached = try? appState.service.cachedTranslation(articleId: articleId, focusIndex: unit.index) {
            cachedTranslations[unit.index] = dbCached
            return
        }

        requestOfflineTranslation(for: unit)
    }

    private func requestOfflineTranslation(for unit: FocusUnit) {
        translationErrors.removeValue(forKey: unit.index)
        loadingTranslations.insert(unit.index)
        translationRequest = OfflineTranslationRequest(focusIndex: unit.index, text: unit.text)
    }

    private func handleTranslationCompletion(request: OfflineTranslationRequest, result: Result<String, Error>) {
        let isSupersededSameUnit = translationRequest?.focusIndex == request.focusIndex && translationRequest?.id != request.id
        if !isSupersededSameUnit {
            loadingTranslations.remove(request.focusIndex)
        }
        switch result {
        case .success(let translatedZh):
            if let saved = try? appState.service.saveTranslation(
                articleId: articleId,
                focusIndex: request.focusIndex,
                translatedZh: translatedZh
            ) {
                cachedTranslations[request.focusIndex] = saved
            } else {
                cachedTranslations[request.focusIndex] = SentenceTranslation(
                    id: UUID().uuidString,
                    articleId: articleId,
                    focusIndex: request.focusIndex,
                    sourceText: request.text,
                    translatedZh: translatedZh,
                    provider: "apple_offline",
                    updatedAt: Date()
                )
            }
        case .failure(let error):
            if error is CancellationError {
                return
            }
            translationErrors[request.focusIndex] = "無法完成離線翻譯，請確認 macOS「系統設定 → 一般 → 語言與地區 → 翻譯語言」已下載英文與繁體中文離線語言包。"
        }
    }

    // MARK: - Below-Sentence Lookup Tray & 5-Step Sliding Window (#5, #6, #7)

    private func handleTapWord(token: TextToken, in unit: FocusUnit) {
        if unit.index != focusedIndex {
            moveFocus(to: unit.index)
        }

        // Clicking the currently selected word again closes the tray.
        if selectedTokenId == token.id && activeLookupResult != nil {
            closeLookupTray()
            return
        }

        selectedTokenId = token.id
        openFreshLookup(surfaceForm: token.text, preferProperNoun: nil, unitIndex: unit.index)
    }

    private func openFreshLookup(surfaceForm: String, preferProperNoun: Bool?, unitIndex: Int) {
        do {
            let result = try appState.service.lookupWord(surfaceForm: surfaceForm, preferProperNoun: preferProperNoun)
            let item = LookupItem(
                surfaceForm: result.surfaceForm,
                lemma: result.lemma,
                preferProperNoun: result.showingProperNoun
            )
            lookupHistory = LookupHistory(entries: [item])
            activeLookupResult = result
            lastLookupItemByUnit[unitIndex] = item
        } catch {
            appState.showToast("查詞失敗")
        }
    }

    private func pushChainedLookup(_ item: LookupItem) {
        do {
            let result = try appState.service.lookupWord(
                surfaceForm: item.surfaceForm,
                preferProperNoun: item.preferProperNoun
            )
            let resolvedItem = LookupItem(
                surfaceForm: result.surfaceForm,
                lemma: result.lemma,
                preferProperNoun: result.showingProperNoun
            )
            lookupHistory.push(resolvedItem)
            activeLookupResult = result
            lastLookupItemByUnit[focusedIndex] = resolvedItem
        } catch {
            appState.showToast("查詞失敗")
        }
    }

    private func popLookupHistory() {
        guard let previous = lookupHistory.pop() else { return }
        loadLookupItem(previous)
    }

    private func jumpLookupHistory(to index: Int) {
        guard let target = lookupHistory.jumpTo(index: index) else { return }
        loadLookupItem(target)
    }

    private func loadLookupItem(_ item: LookupItem) {
        if let result = try? appState.service.lookupWord(
            surfaceForm: item.surfaceForm,
            preferProperNoun: item.preferProperNoun
        ) {
            activeLookupResult = result
            lastLookupItemByUnit[focusedIndex] = item
        }
    }

    private func refreshActiveLookup(preferProperNoun: Bool?) {
        guard let current = activeLookupResult else { return }
        if let updated = try? appState.service.lookupWord(
            surfaceForm: current.surfaceForm,
            preferProperNoun: preferProperNoun ?? current.showingProperNoun
        ) {
            activeLookupResult = updated
            if !lookupHistory.isEmpty {
                let updatedItem = LookupItem(
                    surfaceForm: updated.surfaceForm,
                    lemma: updated.lemma,
                    preferProperNoun: updated.showingProperNoun
                )
                var entries = lookupHistory.entries
                entries[entries.count - 1] = updatedItem
                lookupHistory = LookupHistory(entries: entries, trimmed: lookupHistory.trimmed)
            }
        }
    }

    private func refreshActiveLookupIfOpen() {
        guard activeLookupResult != nil else { return }
        refreshActiveLookup(preferProperNoun: nil)
    }

    private func toggleLookupForFocusedUnit() {
        if activeLookupResult != nil {
            closeLookupTray()
            return
        }

        guard let article else { return }
        let units = article.focusUnits
        guard focusedIndex >= 0 && focusedIndex < units.count else { return }
        let unit = units[focusedIndex]

        if let lastItem = lastLookupItemByUnit[focusedIndex] {
            openFreshLookup(
                surfaceForm: lastItem.surfaceForm,
                preferProperNoun: lastItem.preferProperNoun,
                unitIndex: focusedIndex
            )
            return
        }

        let tokens = unitTokens[unit.index] ?? appState.service.tokenize(unit.text)
        if let firstWord = tokens.first(where: { $0.isWord }) {
            selectedTokenId = firstWord.id
            openFreshLookup(surfaceForm: firstWord.text, preferProperNoun: nil, unitIndex: focusedIndex)
        }
    }

    private func closeLookupTray() {
        activeLookupResult = nil
        selectedTokenId = nil
        lookupHistory.clear()
    }

    private func handleEscapeCloseAll() {
        closeLookupTray()
        expandedTranslations.remove(focusedIndex)
        appState.stopSpeaking()
    }

    // MARK: - Keyboard Shortcuts (Safe with Text Input Focus)

    private func installKeyboardMonitor() {
        removeKeyboardMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Do not hijack when modifiers (Cmd, Ctrl, Option) are pressed.
            let blockedModifiers: NSEvent.ModifierFlags = [.command, .control, .option]
            if !event.modifierFlags.intersection(blockedModifiers).isEmpty {
                return event
            }

            // Do not hijack when a sheet is open or when a TextField/TextEditor has focus.
            if let keyWindow = NSApp.keyWindow {
                if !keyWindow.sheets.isEmpty {
                    return event
                }
                if let responder = keyWindow.firstResponder,
                   responder is NSTextView || responder is NSTextField {
                    return event
                }
            }

            // Only handle when currently viewing this reader.
            guard case .reader(let currentId) = appState.destination, currentId == articleId else {
                return event
            }

            switch event.keyCode {
            case 126, 123: // Up / Left
                moveFocus(to: focusedIndex - 1)
                return nil
            case 125, 124: // Down / Right
                moveFocus(to: focusedIndex + 1)
                return nil
            case 49: // Space
                toggleLookupForFocusedUnit()
                return nil
            case 53: // Esc
                handleEscapeCloseAll()
                return nil
            default:
                break
            }

            if let chars = event.charactersIgnoringModifiers?.lowercased() {
                if chars == "t" {
                    if let unit = currentFocusedUnit {
                        toggleTranslation(for: unit)
                    }
                    return nil
                } else if chars == "r" {
                    if let unit = currentFocusedUnit {
                        appState.toggleSpeak(unit.text)
                    }
                    return nil
                }
            }

            return event
        }
    }

    private var currentFocusedUnit: FocusUnit? {
        guard let article else { return nil }
        let units = article.focusUnits
        guard focusedIndex >= 0 && focusedIndex < units.count else { return nil }
        return units[focusedIndex]
    }

    private func removeKeyboardMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}

// MARK: - Tokenized Interactive Sentence View & Wrapping Flow Layout

struct InteractiveSentenceTokensView: View {
    let text: String
    let tokens: [TextToken]
    let highlightStyles: [Int: HighlightStyle]
    let selectedTokenId: Int?
    let fontSize: CGFloat
    let fontWeight: Font.Weight
    let isSerif: Bool
    let isFocused: Bool
    let palette: ThemePalette
    let onTapWord: (TextToken) -> Void

    private var clusters: [TokenCluster] {
        TokenCluster.build(from: tokens)
    }

    private var textFont: Font {
        isSerif
            ? .system(size: fontSize, weight: fontWeight, design: .serif)
            : .system(size: fontSize, weight: fontWeight)
    }

    var body: some View {
        WrappingFlowLayout(
            horizontalSpacing: max(4, fontSize * 0.27),
            verticalSpacing: fontSize * 0.34
        ) {
            ForEach(clusters) { cluster in
                HStack(spacing: 0) {
                    ForEach(cluster.pieces) { piece in
                        switch piece {
                        case .word(let token):
                            WordTokenView(
                                token: token,
                                style: highlightStyles[token.id] ?? .none,
                                isSelected: selectedTokenId == token.id,
                                isFocused: isFocused,
                                font: textFont,
                                palette: palette,
                                onTap: { onTapWord(token) }
                            )
                        case .punctuation(_, let str):
                            Text(str)
                                .font(textFont)
                                .foregroundStyle(palette.inkPrimary)
                        }
                    }
                }
            }
        }
    }
}

private struct WordTokenView: View {
    let token: TextToken
    let style: HighlightStyle
    let isSelected: Bool
    let isFocused: Bool
    let font: Font
    let palette: ThemePalette
    let onTap: () -> Void

    @State private var isHovered: Bool = false

    private var backgroundFill: Color {
        switch style {
        case .unknown:
            return palette.hlUnknownBg
        case .learning:
            return palette.hlLearningBg
        case .properNoun:
            return palette.hlProperBg
        case .mastered, .extended, .none:
            return (isHovered && isFocused) ? palette.wordHoverBg : Color.clear
        }
    }

    var body: some View {
        Text(token.text)
            .font(font)
            .foregroundStyle(palette.inkPrimary)
            .padding(.horizontal, 2)
            .padding(.vertical, 1)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(backgroundFill)
                    .saturation(isFocused ? 1.0 : 0.55)
            )
            .overlay(alignment: .bottom) {
                if style == .extended {
                    DashedUnderlineShape()
                        .stroke(
                            palette.hlExtendedLine,
                            style: StrokeStyle(lineWidth: 1.6, dash: [4, 2.5])
                        )
                        .frame(height: 2)
                        .padding(.horizontal, 1)
                }
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(palette.wordSelectedRing, lineWidth: 1.8)
                }
            }
            .contentShape(Rectangle())
            .onHover { hovering in
                isHovered = hovering
                if hovering {
                    NSCursor.pointingHand.set()
                } else {
                    NSCursor.arrow.set()
                }
            }
            .onTapGesture {
                onTap()
            }
    }
}

private struct DashedUnderlineShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

private enum TokenPiece: Identifiable {
    case word(TextToken)
    case punctuation(id: String, text: String)

    var id: String {
        switch self {
        case .word(let token): return "w_\(token.id)"
        case .punctuation(let id, _): return id
        }
    }
}

private struct TokenCluster: Identifiable {
    let id: Int
    let pieces: [TokenPiece]

    /// Groups words with attached leading/trailing punctuation so commas/quotes never orphan on a new line.
    static func build(from tokens: [TextToken]) -> [TokenCluster] {
        var clusters: [TokenCluster] = []
        var currentPieces: [TokenPiece] = []
        var nextClusterId = 0

        func flush() {
            if !currentPieces.isEmpty {
                clusters.append(TokenCluster(id: nextClusterId, pieces: currentPieces))
                nextClusterId += 1
                currentPieces = []
            }
        }

        for token in tokens {
            if token.isWord {
                currentPieces.append(.word(token))
            } else {
                var run = ""
                var subIdx = 0
                for ch in token.text {
                    if ch.isWhitespace {
                        if !run.isEmpty {
                            currentPieces.append(.punctuation(id: "p_\(token.id)_\(subIdx)", text: run))
                            subIdx += 1
                            run = ""
                        }
                        flush()
                    } else {
                        run.append(ch)
                    }
                }
                if !run.isEmpty {
                    currentPieces.append(.punctuation(id: "p_\(token.id)_\(subIdx)", text: run))
                }
            }
        }
        flush()
        return clusters
    }
}

struct WrappingFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + horizontalSpacing + size.width > maxWidth {
                currentY += lineHeight + verticalSpacing
                currentX = 0
                lineHeight = 0
            }
            if currentX > 0 {
                currentX += horizontalSpacing
            }
            currentX += size.width
            lineHeight = max(lineHeight, size.height)
            totalWidth = max(totalWidth, currentX)
        }

        return CGSize(width: min(totalWidth, maxWidth), height: currentY + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + horizontalSpacing + size.width > maxWidth {
                currentY += lineHeight + verticalSpacing
                currentX = 0
                lineHeight = 0
            }
            if currentX > 0 {
                currentX += horizontalSpacing
            }
            subview.place(
                at: CGPoint(x: bounds.minX + currentX, y: bounds.minY + currentY),
                proposal: ProposedViewSize(size)
            )
            currentX += size.width
            lineHeight = max(lineHeight, size.height)
        }
    }
}
