import AppKit
import SwiftUI
import ReadingCore

struct FocusedReaderView: View {
    @Environment(\.interfaceScale) private var uiScale
    @Bindable var appState: AppState
    let articleId: String

    @State private var articleTitle: String = ""
    @State private var articleSourceURL: String? = nil
    @State private var hasArticle: Bool = false
    @State private var focusUnits: [FocusUnit] = []
    @State private var readerItems: [ReaderItem] = []
    @State private var paragraphGapIndices: Set<Int> = []
    @State private var totalFocusUnits: Int = 1
    @State private var farthestFocusIndex: Int = 0
    @State private var focusedIndex: Int = 0

    @State private var cachedTranslations: [Int: SentenceTranslation] = [:]
    @State private var expandedTranslations: Set<Int> = []
    @State private var loadingTranslations: Set<Int> = []
    @State private var aiLoadingTranslations: Set<Int> = []
    @State private var aiFailedTranslations: Set<Int> = []
    @State private var translationErrors: [Int: String] = [:]
    @State private var translationRequest: OfflineTranslationRequest? = nil
    @State private var aiTranslationTasks: [Int: Task<Void, Never>] = [:]

    @State private var contextualSenseController = ReaderContextualSenseController()
    @State private var aiBackfillTask: Task<Void, Never>? = nil
    @State private var properNounDetectionTask: Task<Void, Never>? = nil
    @State private var properNounArrivalTask: Task<Void, Never>? = nil
    @State private var phraseScanTask: Task<Void, Never>? = nil
    @State private var corefResolveTask: Task<Void, Never>? = nil
    @State private var stageGeometries: [ReaderGeomAnchor: CGRect] = [:]
    @State private var corefFlashActive: Bool = false
    @State private var corefFlashTask: Task<Void, Never>? = nil
    @State private var lastAutoCenteredCorefId: String? = nil
    @State private var visibleUnitIndices: Set<Int> = []

    @State private var lookupHistory = LookupHistory()
    @State private var activeLookupResult: WordLookupResult? = nil
    @State private var selectedTokenIds: Set<Int> = []
    @State private var activeSpan: TokenSpan? = nil
    @State private var originSingleSpan: TokenSpan? = nil
    @State private var autoPhraseSpan: TokenSpan? = nil
    @State private var canExpandLeft: Bool = false
    @State private var canExpandRight: Bool = false
    private struct SavedUnitSpan {
        let active: TokenSpan
        let single: TokenSpan
        let autoPhrase: TokenSpan?
    }

    @State private var lastLookupItemByUnit: [Int: LookupItem] = [:]
    @State private var lastSpanByUnit: [Int: SavedUnitSpan] = [:]
    @State private var wordFallbackRequest: OfflineBatchTranslationRequest? = nil
    @State private var isLoadingFallback: Bool = false
    @State private var fallbackTranslationNotice: String? = nil
    @State private var exampleTranslation = ExampleTranslationPresentation()
    @State private var exampleTranslationRequest: OfflineBatchTranslationRequest? = nil

    @State private var unitTokens: [Int: [TextToken]] = [:]
    @State private var unitHighlights: [Int: [Int: HighlightStyle]] = [:]
    @State private var highlightRevision: Int = 0
    /// Event mask for the reader's local pointer monitor.
    /// Deliberately excludes `.mouseMoved` (#190) so pointer motion never triggers continuous window-wide callbacks.
    static let pointerMonitorEventMask: NSEvent.EventTypeMask = [.rightMouseDown, .leftMouseDown]

    @State private var focusedDragSelectionUnitIndex: Int? = nil
    @State private var focusedDragSelectionRange: FocusedSentenceSelectionRange? = nil
    @State private var activeLookupExampleSelection: ActiveLookupExampleDragSelection? = nil
    @State private var collapsingTranslationsByUnit: [Int: FocusRowTranslationSnapshot] = [:]
    @State private var translationCollapseCleanupTasks: [Int: Task<Void, Never>] = [:]
    @State private var collapsingLookupUnitIndex: Int? = nil
    @State private var collapsingLookupSnapshot: FocusRowLookupSnapshot? = nil
    @State private var lookupCollapseCleanupTask: Task<Void, Never>? = nil
    @State private var lastKnownColumnWidth: CGFloat = 680
    @State private var enableUnfocusedTextSelection: Bool = false
    @State private var focusedSentenceDragState = SentenceDragStateBox()
    @State private var hoveredFocusedSentenceBox = FocusedSentenceHoverBox()
    @State private var hoveredLookupExampleBox = HoveredLookupExampleBox()
    @State private var keyMonitor: Any? = nil
    @State private var rightClickMonitor: Any? = nil
    @State private var unfocusedSelectionActivationMonitor: Any? = nil
    @State private var persistFocusTask: Task<Void, Never>? = nil
    @State private var pendingPersistIndex: Int? = nil

    private var activeFocusedDragSelectionRange: FocusedSentenceSelectionRange? {
        focusedDragSelectionUnitIndex == focusedIndex ? focusedDragSelectionRange : nil
    }

    private var hasActiveScheme2DragSelection: Bool {
        activeFocusedDragSelectionRange != nil || activeLookupExampleSelection != nil
    }

    private var palette: ThemePalette { appState.palette }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var progressPercent: Int {
        let maxIndex = totalFocusUnits - 1
        guard maxIndex > 0 else { return 100 }
        let clamped = min(max(farthestFocusIndex, 0), maxIndex)
        return Int((Double(clamped) / Double(maxIndex) * 100.0).rounded())
    }

    var body: some View {
        VStack(spacing: 0) {
            readerTopBar

            if hasArticle {
                GeometryReader { proxy in
                    let maxColumnWidth = s.pt(960)
                    let horizontalPadding = min(s.pt(68), max(s.pt(36), (proxy.size.width - s.pt(480)) / 2))
                    let columnWidth = min(maxColumnWidth, max(s.pt(320), proxy.size.width - horizontalPadding * 2))
                    let baseBodySize = appState.preferences.fontSize.bodyFontSize
                    let baseTitleSize = appState.preferences.fontSize.titleFontSize
                    let theme = appState.preferences.theme
                    let showEnglishDefinitions = appState.preferences.showEnglishDefinitions

                    ScrollViewReader { scrollProxy in
                        let currentSel = activeReaderSelection
                        let needsStageGeometry = (currentSel?.mode == .coreference) || (currentSel?.matchedPhrase?.isDiscontinuous == true)
                        let phraseConnectorPlan = needsStageGeometry ? computeDiscontinuousPhrasePlan(for: currentSel, stageHeight: proxy.size.height) : nil
                        let corefOverlayPlan = needsStageGeometry ? computeCoreferenceOverlayPlan(for: currentSel, stageHeight: proxy.size.height, defaultColumnMinX: horizontalPadding) : nil
                        let hasExpandedTranslations = !expandedTranslations.isEmpty
                        let emptyLookupHistory = LookupHistory()

                        ZStack(alignment: .topLeading) {
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 0) {
                                    ForEach(readerItems) { item in
                                        switch item {
                                        case .unit(let unit):
                                            let isFocused = unit.index == focusedIndex
                                            let isTranslationOpen = hasExpandedTranslations && expandedTranslations.contains(unit.index)
                                            let isSpeakingUnit = isFocused && appState.isSpeaking && appState.speakingText == unit.text
                                            let spanSpec = currentSel == nil ? .empty : buildSpanHighlightSpec(for: unit.index, selection: currentSel)
                                            let isCorefTargetUnit = !spanSpec.corefAntecedentTokenIds.isEmpty

                                            let hasActiveLookup = isFocused && activeLookupResult != nil
                                            let rowCollapsingTranslation = isTranslationOpen ? nil : collapsingTranslationsByUnit[unit.index]
                                            let rowCollapsingLookup = (!hasActiveLookup && collapsingLookupUnitIndex == unit.index) ? collapsingLookupSnapshot : nil

                                            FocusUnitRowView(
                                                appState: appState,
                                                articleId: articleId,
                                                unit: unit,
                                                isFocused: isFocused,
                                                needsParagraphGap: paragraphGapIndices.contains(unit.index),
                                                tokens: unitTokens[unit.index] ?? [],
                                                highlightStyles: unitHighlights[unit.index] ?? [:],
                                                highlightRevision: highlightRevision,
                                                selectedTokenIds: isFocused ? selectedTokenIds : [],
                                                dragSelectionRange: isFocused ? activeFocusedDragSelectionRange : nil,
                                                focusedSentenceDragState: isFocused ? focusedSentenceDragState : nil,
                                                enableUnfocusedTextSelection: enableUnfocusedTextSelection,
                                                spanHighlight: spanSpec,
                                                isCorefTargetUnit: isCorefTargetUnit,
                                                isTranslationOpen: isTranslationOpen,
                                                isTranslationLoading: isTranslationOpen && loadingTranslations.contains(unit.index),
                                                isAITranslationLoading: isTranslationOpen && aiLoadingTranslations.contains(unit.index),
                                                isAITranslationFailed: isTranslationOpen && aiFailedTranslations.contains(unit.index),
                                                translationRecord: isTranslationOpen ? cachedTranslations[unit.index] : nil,
                                                translationError: isTranslationOpen ? translationErrors[unit.index] : nil,
                                                isSpeakingUnit: isSpeakingUnit,
                                                activeLookupResult: isFocused ? activeLookupResult : nil,
                                                contextualSense: hasActiveLookup ? resolvedContextualSense(for: unit.index, selection: currentSel) : nil,
                                                isContextualSenseLoading: hasActiveLookup && activeContextualSenseIsLoading(for: unit.index),
                                                contextualQuotaNotice: hasActiveLookup
                                                    ? contextualSenseController.activeQuotaNotice(
                                                        lookupHistoryDepth: lookupHistory.entries.count,
                                                        isFocused: true
                                                    )
                                                    : .none,
                                                canRetryContextualSense: hasActiveLookup && appState.aiSettings.effectiveAILookupAndBackfillEnabled && appState.service.hasEligibleAIModel(for: .lookupAndBackfill),
                                                selectionMode: isFocused ? (currentSel?.mode ?? .word) : .word,
                                                matchedPhrase: isFocused ? currentSel?.matchedPhrase : nil,
                                                clickedWordText: isFocused ? currentSel?.singleWordSpan.surfaceText : nil,
                                                coreferenceResolution: isFocused ? currentSel?.coreferenceResolution : nil,
                                                isCoreferenceLoading: isFocused && (currentSel?.isCoreferenceLoading ?? false),
                                                isManualExpandPending: isFocused && (currentSel?.isManualExpandPending ?? false),
                                                lookupHistory: isFocused ? lookupHistory : emptyLookupHistory,
                                                isFallbackLoading: isFocused && isLoadingFallback,
                                                fallbackNotice: isFocused ? fallbackTranslationNotice : nil,
                                                phraseToggleTitle: isFocused ? currentPhraseToggleTitle : nil,
                                                canExpandLeft: isFocused && canExpandLeft,
                                                canExpandRight: isFocused && canExpandRight,
                                                showEnglishDefinitions: showEnglishDefinitions,
                                                exampleTranslation: isFocused ? exampleTranslation : .hidden,
                                                baseBodySize: baseBodySize,
                                                baseTitleSize: baseTitleSize,
                                                interfaceScale: uiScale,
                                                lookupColumnWidth: isFocused && activeLookupResult != nil ? columnWidth : 0,
                                                collapsingTranslationSnapshot: rowCollapsingTranslation,
                                                collapsingLookupSnapshot: rowCollapsingLookup,
                                                activeExampleSelectionIndex: hasActiveLookup ? activeLookupExampleSelection?.exampleIndex : nil,
                                                activeExampleSelectionRange: hasActiveLookup ? activeLookupExampleSelection?.range : nil,
                                                theme: theme,
                                                palette: palette,
                                                onFocus: { moveFocus(to: unit.index) },
                                                onTapWord: { token in handleTapWord(token: token, in: unit) },
                                                onUpdateDragSelection: { range in
                                                    updateFocusedDragSelection(range, forUnitIndex: unit.index)
                                                },
                                                onClearDragSelection: { clearAllDragSelections() },
                                                onHoverFocusedSentenceChanged: { hovering in
                                                    if hovering {
                                                        hoveredFocusedSentenceBox.hoveredUnitIndex = unit.index
                                                    } else if hoveredFocusedSentenceBox.hoveredUnitIndex == unit.index {
                                                        hoveredFocusedSentenceBox.hoveredUnitIndex = nil
                                                    }
                                                },
                                                onUpdateExampleDragSelection: (hasActiveLookup || rowCollapsingLookup != nil) ? { exampleIndex, exampleText, pieces, range in
                                                    updateLookupExampleDragSelection(
                                                        exampleIndex: exampleIndex,
                                                        sentenceText: exampleText,
                                                        pieces: pieces,
                                                        range: range
                                                    )
                                                } : nil,
                                                onHoverExampleSentenceChanged: (hasActiveLookup || rowCollapsingLookup != nil) ? { exampleIndex, exampleText, pieces, hovering in
                                                    if hovering {
                                                        hoveredLookupExampleBox.hoveredTarget = LookupExampleSelectionTarget(
                                                            exampleIndex: exampleIndex,
                                                            sentenceText: exampleText,
                                                            pieces: pieces
                                                        )
                                                    } else if hoveredLookupExampleBox.hoveredTarget?.exampleIndex == exampleIndex {
                                                        hoveredLookupExampleBox.hoveredTarget = nil
                                                    }
                                                } : nil,
                                                onOpenURL: { url in ExternalLinkOpener.open(url) },
                                                onToggleTranslation: { toggleTranslation(for: unit) },
                                                onRetryTranslation: { requestOfflineTranslation(for: unit) },
                                                onRetryAITranslation: { requestAITranslation(for: unit, skipModelId: nil, forceRefresh: false) },
                                                onRetranslateWithNextModel: { retranslateWithNextModel(for: unit) },
                                                onRetryContextualSense: { retryActiveContextualSense() },
                                                onSelectFallbackPhrase: { fallback in selectFallbackPhrase(fallback) },
                                                onToggleSpeak: { appState.toggleSpeak(unit.text) },
                                                onSelectHistoryIndex: { index in jumpLookupHistory(to: index) },
                                                onGoBackLookup: { popLookupHistory() },
                                                onLookupChained: { item in pushChainedLookup(item) },
                                                onRefreshLookup: { preferProper in refreshActiveLookup(preferProperNoun: preferProper) },
                                                onSwitchSelectionMode: { mode in switchSelectionMode(to: mode) },
                                                onJumpToCoreferenceTarget: { jumpToCorefEndpoint(.target, scrollProxy: scrollProxy) },
                                                onTogglePhraseDowngrade: { togglePhraseDowngrade() },
                                                onExpandSelection: { dir in expandActiveSpan(dir) },
                                                onCloseLookup: { closeLookupTray() }
                                            )
                                            .equatable()
                                            .background {
                                                if needsStageGeometry && (isFocused || isCorefTargetUnit) {
                                                    GeometryReader { geo in
                                                        Color.clear.preference(
                                                            key: ReaderGeometryPreferenceKey.self,
                                                            value: [.unitCard(unit.index): geo.frame(in: .named("readerStage"))]
                                                        )
                                                    }
                                                }
                                            }
                                            .onAppear { visibleUnitIndices.insert(unit.index) }
                                            .onDisappear { visibleUnitIndices.remove(unit.index) }
                                            .id(unit.index)
                                        case .visual(_, let block):
                                            RichVisualBlockView(
                                                block: block,
                                                articleId: articleId,
                                                baseBodySize: baseBodySize,
                                                interfaceScale: uiScale,
                                                theme: theme,
                                                palette: palette,
                                                imageFileURL: resolvedImageURL(for: block),
                                                onOpenURL: { url in ExternalLinkOpener.open(url) }
                                            )
                                            .equatable()
                                        }
                                    }
                                }
                                .frame(maxWidth: maxColumnWidth, alignment: .leading)
                                .background {
                                    if needsStageGeometry {
                                        GeometryReader { geo in
                                            Color.clear.preference(
                                                key: ReaderGeometryPreferenceKey.self,
                                                value: [.columnFrame: geo.frame(in: .named("readerStage"))]
                                            )
                                        }
                                    }
                                }
                                .padding(.horizontal, horizontalPadding)
                                .padding(.top, s.pt(32))
                                .padding(.bottom, s.pt(140))
                                .frame(maxWidth: .infinity)
                            }

                            if phraseConnectorPlan != nil || corefOverlayPlan != nil {
                                ReaderConnectorOverlayCanvas(
                                    phrasePlan: phraseConnectorPlan,
                                    corefPlan: corefOverlayPlan,
                                    palette: palette
                                )
                                .frame(width: proxy.size.width, height: proxy.size.height)
                            }

                            if let topBtn = corefOverlayPlan?.topEdgeButton {
                                ReaderCorefEdgeArrowButton(
                                    model: topBtn,
                                    palette: palette,
                                    onTap: { jumpToCorefEndpoint(topBtn.kind, scrollProxy: scrollProxy) }
                                )
                                .padding(.top, s.pt(10))
                            }

                            if let bottomBtn = corefOverlayPlan?.bottomEdgeButton {
                                VStack {
                                    Spacer()
                                    ReaderCorefEdgeArrowButton(
                                        model: bottomBtn,
                                        palette: palette,
                                        onTap: { jumpToCorefEndpoint(bottomBtn.kind, scrollProxy: scrollProxy) }
                                    )
                                    .padding(.bottom, s.pt(12))
                                }
                                .frame(height: proxy.size.height, alignment: .bottomLeading)
                            }
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if appState.isInArticleFontSizeAdjusting {
                                InArticleFontSizeCapsuleView(
                                    selectedSize: appState.preferences.fontSize,
                                    palette: palette,
                                    onSelectSize: { newSize in
                                        withAnimation(.easeOut(duration: 0.16)) {
                                            appState.updatePreferences { $0.fontSize = newSize }
                                        }
                                    },
                                    onConfirm: {
                                        withAnimation(.easeOut(duration: 0.16)) {
                                            appState.confirmInArticleFontSizeAdjustment()
                                        }
                                    }
                                )
                                .padding(.trailing, s.pt(20))
                                .padding(.bottom, s.pt(20))
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                        }
                        .animation(.easeOut(duration: 0.18), value: appState.isInArticleFontSizeAdjusting)
                        .coordinateSpace(name: "readerStage")
                        .onPreferenceChange(ReaderGeometryPreferenceKey.self) { updated in
                            if stageGeometries != updated {
                                stageGeometries = updated
                                performCorefAutoCenterIfNeeded(
                                    selection: activeReaderSelection,
                                    stageHeight: proxy.size.height,
                                    scrollProxy: scrollProxy
                                )
                            }
                        }
                        .onChange(of: columnWidth) { _, newWidth in
                            if newWidth > 0 {
                                lastKnownColumnWidth = newWidth
                            }
                        }
                        .onAppear {
                            if columnWidth > 0 {
                                lastKnownColumnWidth = columnWidth
                            }
                        }
                        .onChange(of: activeLookupResult?.lemma) { _, _ in
                            clearLookupExampleSelection()
                        }
                        .onChange(of: focusedIndex) { _, newIndex in
                            withAnimation(.easeOut(duration: 0.2)) {
                                scrollProxy.scrollTo(newIndex, anchor: .center)
                            }
                        }
                        .onChange(of: appState.readerSelection?.coreferenceResolution?.id) { _, _ in
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                performCorefAutoCenterIfNeeded(
                                    selection: activeReaderSelection,
                                    stageHeight: proxy.size.height,
                                    scrollProxy: scrollProxy
                                )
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
                VStack(spacing: s.pt(12)) {
                    Text("找不到這篇文章")
                        .font(s.font(16, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                    Button("返回文章庫") {
                        appState.destination = .articles
                    }
                    .buttonStyle(.plain)
                    .font(s.font(14, weight: .medium))
                    .foregroundStyle(palette.accent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(palette.bgCanvas)
        .offlineTranslationTask(request: $translationRequest) { req, result in
            handleTranslationCompletion(request: req, result: result)
        }
        .offlineBatchTranslationTask(request: $wordFallbackRequest) { req, result in
            handleWordFallbackTranslationCompletion(request: req, result: result)
        }
        .offlineBatchTranslationTask(request: $exampleTranslationRequest) { req, result in
            handleExampleTranslationCompletion(request: req, result: result)
        }
        .onAppear {
            loadArticle()
            installKeyboardMonitor()
        }
        .onDisappear {
            flushPendingFocusPersistence()
            removeKeyboardMonitor()
            cancelAITasks()
            appState.stopSpeaking()
        }
        .onChange(of: appState.dataRevision) { _, _ in
            refreshHighlights()
            refreshActiveLookupIfOpen()
        }
        .onChange(of: appState.aiSettings.effectivePhraseDetectionEnabled) { _, enabled in
            if !enabled, let sel = appState.readerSelection, sel.articleId == articleId {
                syncLocalSelectionMirror(from: sel)
                if activeLookupResult?.lemma != sel.activeSpan.matchedLemma {
                    openLookupForSelection(sel)
                }
            }
        }
        .onChange(of: appState.readerSelection?.matchedPhrase?.id) { _, _ in
            if let sel = activeReaderSelection {
                withAnimation(.easeInOut(duration: 0.24)) {
                    syncLocalSelectionMirror(from: sel)
                }
            }
        }
        .onChange(of: appState.aiSettings.effectiveCoreferenceEnabled) { _, enabled in
            if !enabled, let sel = appState.readerSelection, sel.articleId == articleId {
                syncLocalSelectionMirror(from: sel)
                openLookupForSelection(sel)
            }
        }
        .onChange(of: appState.pendingReaderFocusIndex) { _, newPending in
            if let target = newPending, hasArticle {
                let clamped = min(max(target, 0), max(0, totalFocusUnits - 1))
                appState.pendingReaderFocusIndex = nil
                moveFocus(to: clamped)
            }
        }
    }

    // MARK: - Minimal Top Bar

    private var readerTopBar: some View {
        HStack(spacing: s.pt(10)) {
            Button {
                flushPendingFocusPersistence()
                appState.stopSpeaking()
                appState.destination = .articles
            } label: {
                Image(systemName: "arrow.left")
                    .font(s.icon(14, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: s.pt(30), height: s.pt(30))
                    .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(7)))
            }
            .buttonStyle(.plain)
            .help("返回文章庫")

            Button {
                withAnimation(.easeOut(duration: 0.2)) {
                    appState.sidebarCollapsed.toggle()
                }
            } label: {
                Image(systemName: "sidebar.left")
                    .font(s.icon(14, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: s.pt(30), height: s.pt(30))
                    .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(7)))
            }
            .buttonStyle(.plain)
            .help(appState.sidebarCollapsed ? "展開側邊欄" : "收合側邊欄")

            Text(articleTitle)
                .font(s.font(14, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .textSelection(.enabled)
                .padding(.leading, s.pt(4))

            Spacer(minLength: s.pt(16))

            if let sourceURL = articleSourceURL, !sourceURL.isEmpty {
                Button {
                    ExternalLinkOpener.open(sourceURL)
                } label: {
                    HStack(spacing: s.pt(5)) {
                        Image(systemName: "arrow.up.right.square")
                            .font(s.icon(12.5, weight: .medium))
                        Text("開啟原網頁")
                            .font(s.font(12.5, weight: .medium))
                    }
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.horizontal, s.pt(10))
                    .padding(.vertical, s.pt(5))
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(7)))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(7))
                            .stroke(palette.borderStrong, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help("在預設瀏覽器開啟原網頁")
            }

            if hasArticle {
                let pct = progressPercent
                let barWidth = s.pt(76)
                let barHeight = s.pt(4)
                HStack(spacing: s.pt(10)) {
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.borderHairline)
                            .frame(width: barWidth, height: barHeight)
                        Capsule()
                            .fill(palette.accent)
                            .frame(
                                width: max(0, min(barWidth, barWidth * CGFloat(pct) / 100.0)),
                                height: barHeight
                            )
                    }
                    Text("\(pct)%")
                        .font(s.font(12.5, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .monospacedDigit()
                        .frame(minWidth: s.pt(34), alignment: .trailing)
                }
                .fixedSize()
            }
        }
        .padding(.horizontal, s.pt(24))
        .frame(height: s.pt(52))
        .background(palette.bgCanvas)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)
        }
    }

    // MARK: - Data Loading & Focus Transitions

    private func resolvedImageURL(for block: ArticleBlock) -> URL? {
        guard case .image(_, let fileName?, _) = block else { return nil }
        return appState.service.cachedImageURL(articleId: articleId, fileName: fileName)
    }

    private func loadArticle() {
        guard let fetched = try? appState.service.getArticle(id: articleId) else {
            hasArticle = false
            articleTitle = ""
            articleSourceURL = nil
            focusUnits = []
            readerItems = []
            return
        }

        let items = fetched.readerItems
        let units = fetched.focusUnits
        var gaps = Set<Int>()
        for idx in 1..<items.count {
            if case .unit(let unit) = items[idx], case .unit(let prev) = items[idx - 1] {
                if !unit.isTitle && (prev.isTitle || prev.paragraphIndex != unit.paragraphIndex) {
                    gaps.insert(unit.index)
                }
            }
        }

        ReaderRenderCache.clear(forArticleId: articleId)
        contextualSenseController.resetAll()
        clearFocusedDragSelection()
        var tokenMap: [Int: [TextToken]] = [:]
        tokenMap.reserveCapacity(units.count)
        for unit in units {
            tokenMap[unit.index] = appState.service.tokenize(unit: unit)
        }

        let initialFocus: Int
        if let pending = appState.pendingReaderFocusIndex {
            initialFocus = min(max(pending, 0), max(0, fetched.totalFocusUnits - 1))
            appState.pendingReaderFocusIndex = nil
        } else {
            initialFocus = min(max(fetched.lastFocusIndex, 0), max(0, fetched.totalFocusUnits - 1))
        }

        hasArticle = true
        articleTitle = fetched.title
        articleSourceURL = fetched.sourceURL
        focusUnits = units
        readerItems = items
        paragraphGapIndices = gaps
        totalFocusUnits = fetched.totalFocusUnits
        farthestFocusIndex = max(fetched.farthestFocusIndex, initialFocus)
        focusedIndex = initialFocus
        unitTokens = tokenMap

        if let savedTranslations = try? appState.service.cachedTranslations(articleId: articleId) {
            cachedTranslations = savedTranslations
        }

        let prewarmImageURLs: [URL] = items.compactMap { item in
            guard case .visual(_, let block) = item else { return nil }
            return resolvedImageURL(for: block)
        }
        if !prewarmImageURLs.isEmpty {
            ArticleNSImageCache.prewarm(urls: prewarmImageURLs)
        }

        refreshHighlights()
        scheduleProperNounDetectionAndArrival(initialFocus: initialFocus)
        schedulePhraseScan(focusIndex: initialFocus)

        if initialFocus != fetched.lastFocusIndex {
            scheduleFocusPersistence(initialFocus)
        }
    }

    private func refreshHighlights() {
        guard hasArticle else { return }
        let showExtended = appState.preferences.showExtendedHighlights
        if let map = try? appState.service.highlightStylesByUnit(
            articleId: articleId,
            forTokenGroups: unitTokens,
            showExtendedHighlights: showExtended
        ) {
            unitHighlights = map
            highlightRevision &+= 1
        }
    }

    private func scheduleProperNounDetectionAndArrival(initialFocus: Int) {
        properNounDetectionTask?.cancel()
        properNounDetectionTask = Task { @MainActor in
            let detected = await appState.detectArticleProperNounsIfNeeded(articleId: articleId)
            guard !Task.isCancelled else { return }
            if !detected.isEmpty {
                refreshHighlights()
                await runProperNounFocusArrival(focusIndex: focusedIndex)
            }
        }
        // Also collect immediately if detections were already cached on disk.
        Task { @MainActor in
            await runProperNounFocusArrival(focusIndex: initialFocus)
        }
    }

    private func runProperNounFocusArrival(focusIndex: Int) async {
        let collected = await appState.handleFocusArrivalProperNouns(articleId: articleId, focusIndex: focusIndex)
        guard !collected.isEmpty else { return }
        refreshHighlights()
        refreshActiveLookupIfOpen()
    }

    private func moveFocus(to newIndex: Int) {
        guard hasArticle else { return }
        let maxIdx = max(0, totalFocusUnits - 1)
        let clamped = min(max(newIndex, 0), maxIdx)
        guard clamped != focusedIndex else { return }

        closeLookupTray()
        clearAllDragSelections()
        focusedIndex = clamped
        if clamped > farthestFocusIndex {
            farthestFocusIndex = clamped
        }
        scheduleFocusPersistence(clamped)
        properNounArrivalTask?.cancel()
        properNounArrivalTask = Task { @MainActor in
            await runProperNounFocusArrival(focusIndex: clamped)
        }
        schedulePhraseScan(focusIndex: clamped)
    }

    private func schedulePhraseScan(focusIndex: Int) {
        guard appState.aiSettings.effectivePhraseDetectionEnabled else { return }
        phraseScanTask?.cancel()
        phraseScanTask = Task { @MainActor in
            _ = await appState.scanPhrasesForProgressIfNeeded(articleId: articleId, focusIndex: focusIndex)
            guard !Task.isCancelled else { return }
            if let sel = activeReaderSelection {
                withAnimation(.easeInOut(duration: 0.24)) {
                    syncLocalSelectionMirror(from: sel)
                }
            }
        }
    }

    private var activeReaderSelection: ReaderSelectionState? {
        guard let sel = appState.readerSelection,
              sel.articleId == articleId,
              sel.focusIndex == focusedIndex,
              activeLookupResult != nil else {
            return nil
        }
        return sel
    }

    private func resolvedContextualSense(for unitIndex: Int, selection: ReaderSelectionState?) -> ContextualWordSense? {
        contextualSenseController.resolvedSense(
            for: unitIndex,
            lookup: activeLookupResult,
            selection: selection,
            lookupHistoryDepth: lookupHistory.entries.count,
            aiEnabled: appState.aiSettings.effectiveAILookupAndBackfillEnabled
        )
    }

    private func buildSpanHighlightSpec(for unitIndex: Int, selection: ReaderSelectionState?) -> SentenceSpanHighlightSpec {
        guard let sel = selection else { return .empty }

        var phraseSegments: [[Int]] = []
        var bridgeIds: Set<Int> = []
        var manualIds: Set<Int> = []
        var properIds: Set<Int> = []
        var corefPronounId: Int? = nil
        var corefTargetIds: Set<Int> = []
        var isCorefClause = false

        if sel.focusIndex == unitIndex {
            switch sel.mode {
            case .phrase:
                if let phrase = sel.matchedPhrase, let tokens = unitTokens[unitIndex] {
                    let words = tokens.filter(\.isWord)
                    phraseSegments = phrase.contiguousSegments.map { seg in
                        seg.compactMap { pos in (pos >= 0 && pos < words.count) ? words[pos].id : nil }
                    }.filter { !$0.isEmpty }
                    bridgeIds = sel.activeBridgeTokenIds
                }
            case .word:
                if sel.activeSpan.wordTokenIds.count > 1 {
                    manualIds = Set(sel.activeSpan.wordTokenIds)
                }
            case .properNoun:
                properIds = sel.selectedTokenIds
            case .coreference:
                corefPronounId = sel.tappedTokenId
            }
        }

        if sel.mode == .coreference,
           let coref = sel.coreferenceResolution,
           coref.targetFocusIndex == unitIndex,
           let targetTokens = unitTokens[unitIndex] {
            let targetWords = targetTokens.filter(\.isWord)
            let resolvedIds = coref.targetWordPositions.compactMap { pos in
                (pos >= 0 && pos < targetWords.count) ? targetWords[pos].id : nil
            }
            corefTargetIds = Set(resolvedIds)
            isCorefClause = (coref.kind == .clause)
        }

        return SentenceSpanHighlightSpec(
            phraseSegmentGroups: phraseSegments,
            bridgeTokenIds: bridgeIds,
            manualSpanTokenIds: manualIds,
            properSelectedTokenIds: properIds,
            corefPronounTokenId: corefPronounId,
            corefAntecedentTokenIds: corefTargetIds,
            isCorefClause: isCorefClause,
            isCorefFlashing: !corefTargetIds.isEmpty && corefFlashActive
        )
    }

    private func computeDiscontinuousPhrasePlan(
        for selection: ReaderSelectionState?,
        stageHeight: CGFloat
    ) -> DiscontinuousPhraseConnectorPlan? {
        guard let sel = selection,
              sel.mode == .phrase,
              let phrase = sel.matchedPhrase,
              phrase.isDiscontinuous else {
            return nil
        }

        var rectsBySegment: [Int: [CGRect]] = [:]
        for (anchor, rect) in stageGeometries {
            if case .phraseSegmentToken(let segIdx, _) = anchor, rect.width > 0.5 && rect.height > 0.5 {
                rectsBySegment[segIdx, default: []].append(rect)
            }
        }
        guard let leftRects = rectsBySegment[0], let rightRects = rectsBySegment[1],
              !leftRects.isEmpty, !rightRects.isEmpty else {
            return nil
        }

        let leftUnion = leftRects.dropFirst().reduce(leftRects[0]) { $0.union($1) }
        let rightUnion = rightRects.dropFirst().reduce(rightRects[0]) { $0.union($1) }
        guard leftUnion.maxY >= 0 && rightUnion.minY <= stageHeight else { return nil }
        return DiscontinuousPhraseConnectorPlanner.plan(leftRect: leftUnion, rightRect: rightUnion)
    }

    private func computeCoreferenceOverlayPlan(
        for selection: ReaderSelectionState?,
        stageHeight: CGFloat,
        defaultColumnMinX: CGFloat
    ) -> CoreferenceOverlayPlan? {
        guard let sel = selection,
              sel.mode == .coreference,
              let coref = sel.coreferenceResolution else {
            return nil
        }

        let colMinX = stageGeometries[.columnFrame]?.minX ?? defaultColumnMinX
        let leftGutterX = max(s.pt(22), colMinX - s.pt(16))
        let lineTolerance = s.pt(12)

        let targetRects: [CGRect] = stageGeometries.compactMap { anchor, rect in
            if case .corefTargetToken = anchor, rect.width > 0.5 && rect.height > 0.5 {
                return rect
            }
            return nil
        }.sorted { lhs, rhs in
            if abs(lhs.midY - rhs.midY) > lineTolerance { return lhs.midY < rhs.midY }
            return lhs.minX < rhs.minX
        }

        let minVisibleUnit = visibleUnitIndices.min()
        let maxVisibleUnit = visibleUnitIndices.max()

        func offscreenY(for unitIndex: Int, fallbackAbove: Bool) -> CGFloat {
            if let minV = minVisibleUnit, unitIndex < minV { return -200 }
            if let maxV = maxVisibleUnit, unitIndex > maxV { return stageHeight + 200 }
            return fallbackAbove ? -200 : stageHeight + 200
        }

        let pronRect: CGRect
        if let measuredPron = stageGeometries[.corefPronoun], measuredPron.width > 0.5 && measuredPron.height > 0.5 {
            pronRect = measuredPron
        } else {
            let pronOffY = offscreenY(for: sel.focusIndex, fallbackAbove: sel.focusIndex < coref.targetFocusIndex)
            pronRect = CGRect(x: colMinX + s.pt(40), y: pronOffY, width: s.pt(32), height: s.pt(24))
        }

        let targetFirstLineRect: CGRect
        let targetBoundingRect: CGRect
        let isSingleLineTarget: Bool

        if let first = targetRects.first {
            let firstLineGroup = targetRects.filter { abs($0.midY - first.midY) <= lineTolerance }
            targetFirstLineRect = firstLineGroup.dropFirst().reduce(first) { $0.union($1) }
            targetBoundingRect = targetRects.dropFirst().reduce(first) { $0.union($1) }
            isSingleLineTarget = (firstLineGroup.count == targetRects.count)
        } else {
            let offY = offscreenY(for: coref.targetFocusIndex, fallbackAbove: coref.targetFocusIndex <= sel.focusIndex)
            let synthetic = CGRect(x: colMinX + s.pt(40), y: offY, width: s.pt(120), height: s.pt(24))
            targetFirstLineRect = synthetic
            targetBoundingRect = synthetic
            isSingleLineTarget = true
        }

        return CoreferenceOverlayPlanner.plan(
            pronounRect: pronRect,
            targetFirstLineRect: targetFirstLineRect,
            targetBoundingRect: targetBoundingRect,
            isSingleLineTarget: isSingleLineTarget,
            sameUnit: coref.targetFocusIndex == sel.focusIndex,
            stageHeight: stageHeight,
            leftGutterX: leftGutterX,
            pronounWord: coref.pronounWord,
            targetText: coref.targetText
        )
    }

    private func performCorefAutoCenterIfNeeded(
        selection: ReaderSelectionState?,
        stageHeight: CGFloat,
        scrollProxy: ScrollViewProxy
    ) {
        guard let sel = selection,
              sel.mode == .coreference,
              !sel.isCoreferenceLoading,
              let coref = sel.coreferenceResolution,
              lastAutoCenteredCorefId != coref.id,
              let focusCard = stageGeometries[.unitCard(sel.focusIndex)],
              let targetCard = stageGeometries[.unitCard(coref.targetFocusIndex)] else {
            return
        }
        lastAutoCenteredCorefId = coref.id
        let decision = CoreferenceScrollPlanner.evaluate(
            focusCardRect: focusCard,
            targetCardRect: targetCard,
            stageHeight: stageHeight
        )
        if case .coFrameCenter(let focusAnchorY) = decision {
            withAnimation(.easeInOut(duration: 0.3)) {
                scrollProxy.scrollTo(sel.focusIndex, anchor: UnitPoint(x: 0.5, y: focusAnchorY))
            }
        }
    }

    private func jumpToCorefEndpoint(_ kind: CoreferenceEdgeActionKind, scrollProxy: ScrollViewProxy) {
        guard let sel = activeReaderSelection, let coref = sel.coreferenceResolution else { return }
        switch kind {
        case .target:
            withAnimation(.easeInOut(duration: 0.32)) {
                scrollProxy.scrollTo(coref.targetFocusIndex, anchor: .center)
            }
            corefFlashTask?.cancel()
            corefFlashActive = true
            corefFlashTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(900))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.25)) {
                    corefFlashActive = false
                }
            }
        case .origin:
            withAnimation(.easeInOut(duration: 0.32)) {
                scrollProxy.scrollTo(sel.focusIndex, anchor: .center)
            }
        }
    }

    private func scheduleFocusPersistence(_ index: Int) {
        pendingPersistIndex = index
        persistFocusTask?.cancel()
        persistFocusTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            flushPendingFocusPersistence()
        }
    }

    private func flushPendingFocusPersistence() {
        persistFocusTask?.cancel()
        persistFocusTask = nil
        guard let targetIndex = pendingPersistIndex else { return }
        pendingPersistIndex = nil
        appState.updateArticleFocusInPlace(articleId: articleId, focusIndex: targetIndex)
    }

    // MARK: - Inline Translation (#4, #61)

    private func collapseTranslationSmoothly(for unitIndex: Int) {
        guard expandedTranslations.contains(unitIndex) else { return }
        let snapshot = FocusRowTranslationSnapshot(
            isLoading: loadingTranslations.contains(unitIndex),
            isAILoading: aiLoadingTranslations.contains(unitIndex),
            isAIFailed: aiFailedTranslations.contains(unitIndex),
            record: cachedTranslations[unitIndex],
            error: translationErrors[unitIndex],
            wasFocused: unitIndex == focusedIndex
        )
        collapsingTranslationsByUnit[unitIndex] = snapshot
        expandedTranslations.remove(unitIndex)
        translationCollapseCleanupTasks[unitIndex]?.cancel()
        translationCollapseCleanupTasks[unitIndex] = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 260_000_000)
            guard !Task.isCancelled else { return }
            if !expandedTranslations.contains(unitIndex) {
                collapsingTranslationsByUnit.removeValue(forKey: unitIndex)
            }
            translationCollapseCleanupTasks.removeValue(forKey: unitIndex)
        }
    }

    private func toggleTranslation(for unit: FocusUnit) {
        if expandedTranslations.contains(unit.index) {
            collapseTranslationSmoothly(for: unit.index)
            return
        }

        translationCollapseCleanupTasks[unit.index]?.cancel()
        translationCollapseCleanupTasks.removeValue(forKey: unit.index)
        collapsingTranslationsByUnit.removeValue(forKey: unit.index)
        expandedTranslations.insert(unit.index)

        if let existing = cachedTranslations[unit.index] {
            if !existing.isAITranslation && appState.service.hasEligibleAIModel(for: .translation) && !aiLoadingTranslations.contains(unit.index) {
                requestAITranslation(for: unit, skipModelId: nil, forceRefresh: false)
            }
            return
        }

        if let dbCached = try? appState.service.cachedTranslation(articleId: articleId, focusIndex: unit.index) {
            cachedTranslations[unit.index] = dbCached
            if !dbCached.isAITranslation && appState.service.hasEligibleAIModel(for: .translation) && !aiLoadingTranslations.contains(unit.index) {
                requestAITranslation(for: unit, skipModelId: nil, forceRefresh: false)
            }
            return
        }

        // 0 ms offline translation + concurrent AI contextual upgrade (only when AI translation is enabled)
        requestOfflineTranslation(for: unit)
        if appState.service.hasEligibleAIModel(for: .translation) {
            requestAITranslation(for: unit, skipModelId: nil, forceRefresh: false)
        }
    }

    private func requestOfflineTranslation(for unit: FocusUnit) {
        translationErrors.removeValue(forKey: unit.index)
        loadingTranslations.insert(unit.index)
        translationRequest = OfflineTranslationRequest(focusIndex: unit.index, text: unit.text)
    }

    private func requestAITranslation(for unit: FocusUnit, skipModelId: String?, forceRefresh: Bool) {
        aiTranslationTasks[unit.index]?.cancel()
        aiFailedTranslations.remove(unit.index)
        aiLoadingTranslations.insert(unit.index)
        let targetIndex = unit.index
        aiTranslationTasks[targetIndex] = Task { @MainActor in
            defer { aiLoadingTranslations.remove(targetIndex) }
            if let aiResult = await appState.translateFocusUnitWithAI(
                articleId: articleId,
                focusIndex: targetIndex,
                skipModelId: skipModelId,
                forceRefresh: forceRefresh
            ) {
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.22)) {
                    cachedTranslations[targetIndex] = aiResult
                    aiFailedTranslations.remove(targetIndex)
                    translationErrors.removeValue(forKey: targetIndex)
                    loadingTranslations.remove(targetIndex)
                }
            } else {
                guard !Task.isCancelled else { return }
                aiFailedTranslations.insert(targetIndex)
            }
        }
    }

    private func retranslateWithNextModel(for unit: FocusUnit) {
        let currentModel = cachedTranslations[unit.index]?.modelId
        requestAITranslation(for: unit, skipModelId: currentModel, forceRefresh: true)
    }

    private func handleTranslationCompletion(request: OfflineTranslationRequest, result: Result<String, Error>) {
        let isSupersededSameUnit = translationRequest?.focusIndex == request.focusIndex && translationRequest?.id != request.id
        if !isSupersededSameUnit {
            loadingTranslations.remove(request.focusIndex)
        }
        switch result {
        case .success(let translatedZh):
            // Never overwrite an AI translation that already completed faster than offline translation.
            if let existing = cachedTranslations[request.focusIndex], existing.isAITranslation {
                return
            }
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
            if cachedTranslations[request.focusIndex] == nil && !aiLoadingTranslations.contains(request.focusIndex) {
                translationErrors[request.focusIndex] = "無法完成離線翻譯，請確認 macOS「系統設定 → 一般 → 語言與地區 → 翻譯語言」已下載英文與繁體中文離線語言包。"
            }
        }
    }

    // MARK: - Below-Sentence Lookup Tray, Phrase Selection & 5-Step Sliding Window (#5, #6, #7, #14)

    private var currentPhraseToggleTitle: String? {
        guard lookupHistory.entries.count == 1,
              let active = activeSpan,
              let single = originSingleSpan else {
            return nil
        }
        if active != single {
            return "只看單字：\(single.surfaceText)"
        }
        if let autoPhrase = autoPhraseSpan {
            return "切回片語：\(autoPhrase.surfaceText)"
        }
        return nil
    }

    private func handleTapWord(token: TextToken, in unit: FocusUnit) {
        clearFocusedDragSelection()
        if unit.index != focusedIndex {
            moveFocus(to: unit.index)
        }

        if selectedTokenIds.contains(token.id) && activeLookupResult != nil {
            closeLookupTray()
            return
        }

        let tokens = unitTokens[unit.index] ?? appState.service.tokenize(unit: unit)
        if let selection = appState.selectReaderToken(
            articleId: articleId,
            focusIndex: unit.index,
            tokens: tokens,
            tokenId: token.id
        ) {
            lastAutoCenteredCorefId = nil
            syncLocalSelectionMirror(from: selection)
            openLookupForSelection(selection)
            if selection.mode == .coreference {
                corefResolveTask?.cancel()
                let wordIdx = selection.tappedWordIndex
                let unitIdx = unit.index
                corefResolveTask = Task { @MainActor in
                    let resolved = await appState.resolveActiveCoreference(
                        articleId: articleId,
                        focusIndex: unitIdx,
                        wordIndex: wordIdx
                    )
                    guard !Task.isCancelled else { return }
                    if resolved == nil, let updated = appState.readerSelection {
                        syncLocalSelectionMirror(from: updated)
                        openLookupForSelection(updated)
                    }
                }
            }
            return
        }

        activeSpan = nil
        originSingleSpan = nil
        autoPhraseSpan = nil
        canExpandLeft = false
        canExpandRight = false
        selectedTokenIds = [token.id]
        let isDetectedProper = unitHighlights[unit.index]?[token.id] == .properNoun
        openFreshLookup(surfaceForm: token.text, preferProperNoun: isDetectedProper ? true : nil, unitIndex: unit.index)
        appState.speakLookupWordIfAutoEnabled(token.text)
    }

    private func syncLocalSelectionMirror(from selection: ReaderSelectionState) {
        activeSpan = selection.activeSpan
        originSingleSpan = selection.singleWordSpan
        autoPhraseSpan = selection.matchedPhrase.map { phrase in
            TokenSpan(
                startTokenId: selection.matchedPhraseTokenIds.first ?? selection.singleWordSpan.startTokenId,
                endTokenId: selection.matchedPhraseTokenIds.last ?? selection.singleWordSpan.endTokenId,
                wordTokenIds: selection.matchedPhraseTokenIds,
                surfaceText: phrase.displayForm,
                matchedLemma: phrase.lemma
            )
        }
        canExpandLeft = selection.canExpandLeft
        canExpandRight = selection.canExpandRight
        selectedTokenIds = selection.selectedTokenIds
        lastSpanByUnit[selection.focusIndex] = SavedUnitSpan(
            active: selection.activeSpan,
            single: selection.singleWordSpan,
            autoPhrase: autoPhraseSpan
        )
    }

    private func openLookupForSelection(_ selection: ReaderSelectionState) {
        switch selection.mode {
        case .properNoun:
            openFreshLookup(surfaceForm: selection.activeSpan.surfaceText, preferProperNoun: true, unitIndex: selection.focusIndex)
        case .phrase:
            openFreshLookup(surfaceForm: selection.activeSpan.surfaceText, preferProperNoun: false, unitIndex: selection.focusIndex)
        case .coreference:
            // Avoid wasting an extra contextual-word-sense / AI backfill request while showing the coreference card.
            openFreshLookup(
                surfaceForm: selection.activeSpan.surfaceText,
                preferProperNoun: false,
                unitIndex: selection.focusIndex,
                suppressAIEnrichment: true
            )
        case .word:
            openFreshLookup(surfaceForm: selection.activeSpan.surfaceText, preferProperNoun: nil, unitIndex: selection.focusIndex)
        }
    }

    private func switchSelectionMode(to newMode: ReadingTapMode) {
        appState.switchReaderSelectionMode(to: newMode)
        guard let updated = appState.readerSelection else { return }
        syncLocalSelectionMirror(from: updated)
        openLookupForSelection(updated)
    }

    private func togglePhraseDowngrade() {
        if let sel = activeReaderSelection, sel.matchedPhrase != nil {
            switchSelectionMode(to: sel.mode == .phrase ? .word : .phrase)
            return
        }
        guard let active = activeSpan,
              let single = originSingleSpan,
              focusedIndex >= 0 && focusedIndex < focusUnits.count else {
            return
        }
        let targetSpan: TokenSpan
        if active != single {
            targetSpan = single
        } else if let autoPhrase = autoPhraseSpan {
            targetSpan = autoPhrase
        } else {
            return
        }

        let unit = focusUnits[focusedIndex]
        let tokens = unitTokens[unit.index] ?? appState.service.tokenize(unit: unit)
        let bounds = appState.service.canExpandSpan(tokens: tokens, currentSpan: targetSpan)
        activeSpan = targetSpan
        selectedTokenIds = Set(targetSpan.wordTokenIds)
        canExpandLeft = bounds.left
        canExpandRight = bounds.right
        lastSpanByUnit[focusedIndex] = SavedUnitSpan(active: targetSpan, single: single, autoPhrase: autoPhraseSpan)
        openFreshLookup(surfaceForm: targetSpan.surfaceText, preferProperNoun: nil, unitIndex: focusedIndex)
    }

    private func expandActiveSpan(_ direction: SpanExpansionDirection) {
        guard focusedIndex >= 0 && focusedIndex < focusUnits.count else { return }
        let unit = focusUnits[focusedIndex]
        let tokens = unitTokens[unit.index] ?? appState.service.tokenize(unit: unit)

        if activeReaderSelection != nil {
            contextualSenseController.cancelActiveRequest()
            appState.expandReaderManualSelection(
                articleId: articleId,
                focusIndex: unit.index,
                tokens: tokens,
                direction: direction
            ) { sense in
                guard let updatedSel = appState.readerSelection,
                      updatedSel.articleId == articleId,
                      updatedSel.focusIndex == unit.index,
                      updatedSel.isManualMultiWordSpan,
                      let lookup = activeLookupResult else {
                    if let sense {
                        contextualSenseController.storeCachedSense(sense, unitIndex: unit.index)
                    }
                    return
                }
                let target = ContextualSenseTarget.manualSpan(
                    articleId: articleId,
                    focusIndex: unit.index,
                    lookup: lookup,
                    selection: updatedSel
                )
                let expectedBounds = updatedSel.activeSpan.startTokenId...updatedSel.activeSpan.endTokenId
                contextualSenseController.handleExternalResolution(
                    sense: sense,
                    for: target,
                    appState: appState,
                    stillActive: {
                        isContextualTargetStillActive(
                            unitIndex: unit.index,
                            lemma: lookup.lemma,
                            manualSpanBounds: expectedBounds
                        )
                    }
                )
            }
            if let updated = appState.readerSelection {
                syncLocalSelectionMirror(from: updated)
                // Immediately refresh local dictionary view without triggering non-debounced AI request
                resetExampleTranslationsState()
                if let localResult = try? appState.service.lookupWord(
                    surfaceForm: updated.activeSpan.surfaceText,
                    preferProperNoun: false
                ) {
                    let item = LookupItem(
                        surfaceForm: localResult.surfaceForm,
                        lemma: localResult.lemma,
                        preferProperNoun: false
                    )
                    lookupHistory = LookupHistory(entries: [item])
                    activeLookupResult = localResult
                    lastLookupItemByUnit[unit.index] = item

                    if !updated.isManualExpandPending, updated.isManualMultiWordSpan {
                        let target = ContextualSenseTarget.manualSpan(
                            articleId: articleId,
                            focusIndex: unit.index,
                            lookup: localResult,
                            selection: updated
                        )
                        let expectedBounds = updated.activeSpan.startTokenId...updated.activeSpan.endTokenId
                        contextualSenseController.handlePrecheckNoticeIfBlocked(
                            for: target,
                            appState: appState,
                            stillActive: {
                                isContextualTargetStillActive(
                                    unitIndex: unit.index,
                                    lemma: localResult.lemma,
                                    manualSpanBounds: expectedBounds
                                )
                            }
                        )
                    }
                }
            }
            return
        }

        guard let current = activeSpan else { return }
        guard let expanded = appState.service.expandSpan(tokens: tokens, currentSpan: current, direction: direction) else {
            return
        }
        activeSpan = expanded.span
        selectedTokenIds = Set(expanded.span.wordTokenIds)
        canExpandLeft = expanded.canExpandLeft
        canExpandRight = expanded.canExpandRight
        if let single = originSingleSpan {
            lastSpanByUnit[focusedIndex] = SavedUnitSpan(active: expanded.span, single: single, autoPhrase: autoPhraseSpan)
        }
        openFreshLookup(surfaceForm: expanded.span.surfaceText, preferProperNoun: nil, unitIndex: focusedIndex)
    }

    private func openFreshLookup(
        surfaceForm: String,
        preferProperNoun: Bool?,
        unitIndex: Int,
        suppressAIEnrichment: Bool = false
    ) {
        resetExampleTranslationsState()
        do {
            let result: WordLookupResult
            if suppressAIEnrichment {
                isLoadingFallback = false
                fallbackTranslationNotice = nil
                aiBackfillTask?.cancel()
                contextualSenseController.cancelActiveRequest()
                result = try appState.service.lookupWord(surfaceForm: surfaceForm, preferProperNoun: preferProperNoun)
            } else {
                result = try lookupWithSilentFallback(surfaceForm: surfaceForm, preferProperNoun: preferProperNoun)
            }
            let item = LookupItem(
                surfaceForm: result.surfaceForm,
                lemma: result.lemma,
                preferProperNoun: result.showingProperNoun
            )
            lookupHistory = LookupHistory(entries: [item])
            activeLookupResult = result
            lastLookupItemByUnit[unitIndex] = item
            if !suppressAIEnrichment {
                scheduleContextualSenseIfNeeded(for: result, unitIndex: unitIndex, skipModelId: nil, forceRefresh: false)
            }
        } catch {
            appState.showSidebarToast(
                badge: .error,
                title: "查詞失敗",
                description: "無法讀取此詞條釋義，請稍後再試。",
                duration: .long
            )
        }
    }

    private func pushChainedLookup(_ item: LookupItem) {
        resetExampleTranslationsState()
        do {
            let result = try lookupWithSilentFallback(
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
            // Chained related/inflection words are not necessarily in the focus sentence; do not request sentence-bound contextual sense.
            contextualSenseController.cancelActiveRequest()
        } catch {
            appState.showSidebarToast(
                badge: .error,
                title: "查詞失敗",
                description: "無法讀取此詞條釋義，請稍後再試。",
                duration: .long
            )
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
        resetExampleTranslationsState()
        if let result = try? lookupWithSilentFallback(
            surfaceForm: item.surfaceForm,
            preferProperNoun: item.preferProperNoun
        ) {
            activeLookupResult = result
            lastLookupItemByUnit[focusedIndex] = item
            if lookupHistory.entries.count <= 1 {
                scheduleContextualSenseIfNeeded(for: result, unitIndex: focusedIndex, skipModelId: nil, forceRefresh: false)
            } else {
                contextualSenseController.cancelActiveRequest()
            }
        }
    }

    private func activeContextualSenseIsLoading(for unitIndex: Int) -> Bool {
        contextualSenseController.isLoading(
            for: unitIndex,
            lookup: activeLookupResult,
            lookupHistoryDepth: lookupHistory.entries.count,
            aiEnabled: appState.aiSettings.effectiveAILookupAndBackfillEnabled
        )
    }

    private func isContextualTargetStillActive(
        unitIndex: Int,
        lemma: String,
        manualSpanBounds: ClosedRange<Int>? = nil
    ) -> Bool {
        guard focusedIndex == unitIndex,
              activeLookupResult?.lemma == lemma,
              lookupHistory.entries.count <= 1 else {
            return false
        }
        if let bounds = manualSpanBounds {
            guard let sel = appState.readerSelection,
                  sel.articleId == articleId,
                  sel.focusIndex == unitIndex,
                  sel.mode == .word,
                  sel.activeSpan.startTokenId == bounds.lowerBound,
                  sel.activeSpan.endTokenId == bounds.upperBound else {
                return false
            }
        }
        return true
    }

    private func scheduleContextualSenseIfNeeded(
        for result: WordLookupResult,
        unitIndex: Int,
        skipModelId: String?,
        forceRefresh: Bool
    ) {
        guard !result.showingProperNoun else {
            contextualSenseController.cancelActiveRequest()
            return
        }
        let target = ContextualSenseTarget.lookup(
            articleId: articleId,
            focusIndex: unitIndex,
            result: result,
            isPhraseLookup: activeReaderSelection?.mode == .phrase ? true : nil
        )
        contextualSenseController.schedule(
            target: target,
            appState: appState,
            skipModelId: skipModelId,
            forceRefresh: forceRefresh,
            stillActive: {
                isContextualTargetStillActive(unitIndex: unitIndex, lemma: result.lemma)
            }
        )
    }

    private func retryActiveContextualSense() {
        guard let lookup = activeLookupResult, !lookup.showingProperNoun else { return }
        let unitIndex = focusedIndex
        let selection = activeReaderSelection
        let manualBounds: ClosedRange<Int>? = (selection?.isManualMultiWordSpan == true)
            ? selection.map { $0.activeSpan.startTokenId...$0.activeSpan.endTokenId }
            : nil
        contextualSenseController.retry(
            appState: appState,
            articleId: articleId,
            focusIndex: unitIndex,
            lookup: lookup,
            selection: selection,
            stillActive: {
                isContextualTargetStillActive(
                    unitIndex: unitIndex,
                    lemma: lookup.lemma,
                    manualSpanBounds: manualBounds
                )
            }
        )
    }

    private func selectFallbackPhrase(_ fallback: ContextualFallbackPhrase) {
        if focusedIndex >= 0 && focusedIndex < focusUnits.count {
            let unit = focusUnits[focusedIndex]
            let tokens = unitTokens[unit.index] ?? appState.service.tokenize(unit: unit)
            if let updated = appState.selectFallbackPhrase(fallback, tokens: tokens) {
                syncLocalSelectionMirror(from: updated)
                openLookupForSelection(updated)
                return
            }
        }
        let targetText = fallback.displayForm.isEmpty ? fallback.lemma : fallback.displayForm
        openFreshLookup(surfaceForm: targetText, preferProperNoun: false, unitIndex: focusedIndex)
    }

    /// Runs offline reference + cache + synchronous macOS system dictionary lookup,
    /// then schedules on-demand AI backfill (#64) or per-POS Apple offline translation (#16, #18).
    private func lookupWithSilentFallback(surfaceForm: String, preferProperNoun: Bool?) throws -> WordLookupResult {
        isLoadingFallback = false
        fallbackTranslationNotice = nil
        aiBackfillTask?.cancel()
        let result = try appState.service.trySystemDictionaryFallback(
            for: surfaceForm,
            preferProperNoun: preferProperNoun
        )
        let targets = appState.service.pendingOfflineTranslationTargets(for: result)
        if !targets.isEmpty && !result.showingProperNoun {
            let term = result.lemma.isEmpty ? result.surfaceForm : result.lemma
            if appState.service.hasEligibleAIModel(for: .lookupAndBackfill),
               (try? appState.service.needsOnDemandAIDictionaryBackfill(lemma: term)) == true {
                isLoadingFallback = true
                let contextSentence = (focusedIndex >= 0 && focusedIndex < focusUnits.count) ? focusUnits[focusedIndex].text : nil
                let display = result.surfaceForm
                aiBackfillTask = Task { @MainActor in
                    let ok = await appState.backfillDictionaryEntryWithAI(
                        lemma: term,
                        displayForm: display,
                        contextSentence: contextSentence
                    )
                    guard !Task.isCancelled else { return }
                    if ok {
                        isLoadingFallback = false
                        fallbackTranslationNotice = nil
                        if let active = activeLookupResult, active.lemma == term.lowercased() {
                            refreshActiveLookup(preferProperNoun: active.showingProperNoun)
                        }
                    } else if AppleTranslationSupport.isAvailable {
                        wordFallbackRequest = OfflineBatchTranslationRequest(
                            lemma: term,
                            displayForm: display,
                            items: targets.map { OfflineTranslationBatchItem(key: $0.pos, sourceText: $0.sourceText) }
                        )
                    } else {
                        isLoadingFallback = false
                    }
                }
            } else if AppleTranslationSupport.isAvailable {
                isLoadingFallback = true
                wordFallbackRequest = OfflineBatchTranslationRequest(
                    lemma: term,
                    displayForm: result.surfaceForm,
                    items: targets.map { OfflineTranslationBatchItem(key: $0.pos, sourceText: $0.sourceText) }
                )
            } else {
                let hasEnglish = result.dictionaryEntry?.definitions.contains(where: { !$0.en.isEmpty }) == true
                fallbackTranslationNotice = hasEnglish
                    ? "目前系統版本不支援蘋果內建離線翻譯，已為您保留英文釋義。"
                    : "目前系統版本不支援蘋果內建離線翻譯。"
            }
        }
        return result
    }

    private func handleWordFallbackTranslationCompletion(
        request: OfflineBatchTranslationRequest,
        result: Result<[(String, String)], Error>
    ) {
        let isCurrent = wordFallbackRequest?.id == request.id
        if isCurrent {
            isLoadingFallback = false
        }
        switch result {
        case .success(let pairs):
            let translatedByPos = pairs.map { (pos: $0.0, zh: $0.1) }
            _ = try? appState.service.saveOfflineTranslationFallbacks(
                lemma: request.lemma,
                displayForm: request.displayForm,
                translatedByPos: translatedByPos
            )
            if let active = activeLookupResult, active.lemma == request.lemma.lowercased() {
                fallbackTranslationNotice = nil
                refreshActiveLookup(preferProperNoun: active.showingProperNoun)
            }
        case .failure:
            if isCurrent {
                let hasEnglish = activeLookupResult?.dictionaryEntry?.definitions.contains(where: { !$0.en.isEmpty }) == true
                fallbackTranslationNotice = hasEnglish
                    ? "系統離線翻譯尚未就緒（請在系統設定確認已下載繁體中文語言包），目前保留英文釋義。"
                    : "系統離線翻譯尚未就緒（請在系統設定確認已下載繁體中文語言包）。"
            }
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

        guard focusedIndex >= 0 && focusedIndex < focusUnits.count else { return }
        let unit = focusUnits[focusedIndex]

        if let lastItem = lastLookupItemByUnit[focusedIndex] {
            if let savedSpan = lastSpanByUnit[focusedIndex],
               savedSpan.active.matchedLemma == lastItem.lemma ||
               savedSpan.active.surfaceText.lowercased() == lastItem.surfaceForm.lowercased() {
                let tokens = unitTokens[unit.index] ?? appState.service.tokenize(unit: unit)
                let bounds = appState.service.canExpandSpan(tokens: tokens, currentSpan: savedSpan.active)
                activeSpan = savedSpan.active
                originSingleSpan = savedSpan.single
                autoPhraseSpan = savedSpan.autoPhrase
                selectedTokenIds = Set(savedSpan.active.wordTokenIds)
                canExpandLeft = bounds.left
                canExpandRight = bounds.right
            } else {
                activeSpan = nil
                originSingleSpan = nil
                autoPhraseSpan = nil
                selectedTokenIds = []
                canExpandLeft = false
                canExpandRight = false
            }
            openFreshLookup(
                surfaceForm: lastItem.surfaceForm,
                preferProperNoun: lastItem.preferProperNoun,
                unitIndex: focusedIndex
            )
            return
        }

        let tokens = unitTokens[unit.index] ?? appState.service.tokenize(unit: unit)
        if let firstWord = tokens.first(where: { $0.isWord }) {
            handleTapWord(token: firstWord, in: unit)
        }
    }

    private func captureCollapsingLookupSnapshotIfNeeded() {
        guard let result = activeLookupResult else { return }
        let currentSel = activeReaderSelection
        let unitIdx = focusedIndex
        let snapshot = FocusRowLookupSnapshot(
            result: result,
            history: lookupHistory,
            isFallbackLoading: isLoadingFallback,
            fallbackNotice: fallbackTranslationNotice,
            contextualSense: resolvedContextualSense(for: unitIdx, selection: currentSel),
            isContextualSenseLoading: activeContextualSenseIsLoading(for: unitIdx),
            contextualQuotaNotice: contextualSenseController.activeQuotaNotice(
                lookupHistoryDepth: lookupHistory.entries.count,
                isFocused: true
            ),
            canRetryContextualSense: appState.aiSettings.effectiveAILookupAndBackfillEnabled && appState.service.hasEligibleAIModel(for: .lookupAndBackfill),
            selectionMode: currentSel?.mode ?? .word,
            matchedPhrase: currentSel?.matchedPhrase,
            clickedWordText: currentSel?.singleWordSpan.surfaceText,
            coreferenceResolution: currentSel?.coreferenceResolution,
            isCoreferenceLoading: currentSel?.isCoreferenceLoading ?? false,
            isManualExpandPending: currentSel?.isManualExpandPending ?? false,
            phraseToggleTitle: currentPhraseToggleTitle,
            canExpandLeft: canExpandLeft,
            canExpandRight: canExpandRight,
            exampleTranslation: exampleTranslation,
            lookupColumnWidth: lastKnownColumnWidth
        )
        collapsingLookupUnitIndex = unitIdx
        collapsingLookupSnapshot = snapshot
        lookupCollapseCleanupTask?.cancel()
        lookupCollapseCleanupTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 280_000_000)
            guard !Task.isCancelled else { return }
            if activeLookupResult == nil || focusedIndex != unitIdx {
                if collapsingLookupUnitIndex == unitIdx {
                    collapsingLookupUnitIndex = nil
                    collapsingLookupSnapshot = nil
                }
            }
            lookupCollapseCleanupTask = nil
        }
    }

    private func closeLookupTray() {
        captureCollapsingLookupSnapshotIfNeeded()
        clearLookupExampleSelection()
        if activeLookupResult != nil {
            activeLookupResult = nil
        }
        if !selectedTokenIds.isEmpty {
            selectedTokenIds.removeAll()
        }
        if activeSpan != nil { activeSpan = nil }
        if originSingleSpan != nil { originSingleSpan = nil }
        if autoPhraseSpan != nil { autoPhraseSpan = nil }
        if canExpandLeft { canExpandLeft = false }
        if canExpandRight { canExpandRight = false }
        contextualSenseController.cancelActiveRequest()
        aiBackfillTask?.cancel()
        aiBackfillTask = nil
        if isLoadingFallback { isLoadingFallback = false }
        if fallbackTranslationNotice != nil { fallbackTranslationNotice = nil }
        resetExampleTranslationsState()
        if !lookupHistory.isEmpty {
            lookupHistory.clear()
        }
        corefResolveTask?.cancel()
        corefResolveTask = nil
        corefFlashTask?.cancel()
        corefFlashTask = nil
        corefFlashActive = false
        lastAutoCenteredCorefId = nil
        appState.clearReaderSelection()
    }

    private func cancelAITasks() {
        for task in aiTranslationTasks.values { task.cancel() }
        aiTranslationTasks.removeAll()
        aiLoadingTranslations.removeAll()
        contextualSenseController.cancelActiveRequest()
        aiBackfillTask?.cancel()
        aiBackfillTask = nil
        properNounDetectionTask?.cancel()
        properNounDetectionTask = nil
        properNounArrivalTask?.cancel()
        properNounArrivalTask = nil
        for task in translationCollapseCleanupTasks.values { task.cancel() }
        translationCollapseCleanupTasks.removeAll()
        lookupCollapseCleanupTask?.cancel()
        lookupCollapseCleanupTask = nil
        phraseScanTask?.cancel()
        phraseScanTask = nil
        corefResolveTask?.cancel()
        corefResolveTask = nil
        corefFlashTask?.cancel()
        corefFlashTask = nil
        appState.clearReaderSelection()
    }

    private func resetExampleTranslationsState() {
        if exampleTranslation != .hidden {
            exampleTranslation.reset()
        }
        if exampleTranslationRequest != nil {
            exampleTranslationRequest = nil
        }
    }

    private func toggleExampleTranslations() {
        guard let lookup = activeLookupResult,
              let examples = lookup.dictionaryEntry?.examples,
              !examples.isEmpty else {
            return
        }
        if let req = exampleTranslation.toggle(
            lemma: lookup.lemma,
            displayForm: lookup.surfaceForm,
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
            currentLemma: activeLookupResult?.lemma,
            currentExamples: activeLookupResult?.dictionaryEntry?.examples ?? [],
            result: result,
            service: appState.service
        )
    }

    private func clearNativeTextSelectionIfNeeded() {
        if let textView = NSApp.keyWindow?.firstResponder as? NSTextView,
           textView.selectedRange().length > 0 {
            textView.setSelectedRange(NSRange(location: 0, length: 0))
        }
    }

    private func updateFocusedDragSelection(_ range: FocusedSentenceSelectionRange?, forUnitIndex unitIndex: Int) {
        guard unitIndex == focusedIndex else { return }
        if let range {
            clearNativeTextSelectionIfNeeded()
            clearLookupExampleSelection()
            focusedDragSelectionUnitIndex = unitIndex
            focusedDragSelectionRange = range
        } else {
            clearFocusedDragSelection()
        }
    }

    private func clearFocusedDragSelection() {
        focusedSentenceDragState.coordinator.clearSelection()
        focusedSentenceDragState.isPointerActive = false
        if focusedDragSelectionRange != nil {
            focusedDragSelectionRange = nil
        }
        if focusedDragSelectionUnitIndex != nil {
            focusedDragSelectionUnitIndex = nil
        }
    }

    private func updateLookupExampleDragSelection(
        exampleIndex: Int,
        sentenceText: String,
        pieces: [FocusedSentenceDragPiece],
        range: FocusedSentenceSelectionRange?
    ) {
        if let range {
            clearNativeTextSelectionIfNeeded()
            clearFocusedDragSelection()
            activeLookupExampleSelection = ActiveLookupExampleDragSelection(
                exampleIndex: exampleIndex,
                sentenceText: sentenceText,
                pieces: pieces,
                range: range
            )
        } else if activeLookupExampleSelection?.exampleIndex == exampleIndex {
            activeLookupExampleSelection = nil
        }
    }

    private func clearLookupExampleSelection() {
        if activeLookupExampleSelection != nil {
            activeLookupExampleSelection = nil
        }
        hoveredLookupExampleBox.hoveredTarget = nil
    }

    private func clearAllDragSelections() {
        clearFocusedDragSelection()
        if activeLookupExampleSelection != nil {
            activeLookupExampleSelection = nil
        }
    }

    private func copyFocusedDragSelection() {
        if let exampleSel = activeLookupExampleSelection,
           let text = FocusedSentenceSelectionCoordinator.copyText(
                for: exampleSel.range,
                sentenceText: exampleSel.sentenceText,
                pieces: exampleSel.pieces
           ) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            return
        }
        guard let unit = currentFocusedUnit,
              let range = activeFocusedDragSelectionRange else {
            return
        }
        let tokens = unitTokens[unit.index] ?? appState.service.tokenize(unit: unit)
        let clusters = ReaderRenderCache.clusters(articleId: articleId, unit: unit, tokens: tokens)
        let pieces = RichTokenCluster.dragPieces(from: clusters)
        guard let text = FocusedSentenceSelectionCoordinator.copyText(
            for: range,
            sentenceText: unit.text,
            pieces: pieces
        ) else {
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func sentenceCopyMenuEntries(
        selectedText: String?,
        fullSentence: String,
        onCopySelected: @escaping (String) -> Void,
        onCopySentence: @escaping (String) -> Void
    ) -> [GlossaMenuEntry] {
        var entries: [GlossaMenuEntry] = []
        if let selectedText {
            entries.append(.item(GlossaMenuItem(
                id: "copy-selected-text",
                title: "複製所選文字",
                systemImage: "doc.on.doc",
                iconColor: .secondary,
                shortcutHint: "⌘C"
            ) {
                onCopySelected(selectedText)
            }))
        }
        entries.append(.item(GlossaMenuItem(
            id: "copy-sentence",
            title: "複製此句",
            systemImage: "text.alignleft",
            iconColor: .secondary
        ) {
            onCopySentence(fullSentence)
        }))
        return entries
    }

    // @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item12ReaderCopyMenu
    private func presentSentenceCopyMenu(
        selectedText: String?,
        fullSentence: String,
        at screenPoint: CGPoint,
        in window: NSWindow
    ) {
        let entries = Self.sentenceCopyMenuEntries(
            selectedText: selectedText,
            fullSentence: fullSentence,
            onCopySelected: { text in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            },
            onCopySentence: { sentence in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(sentence, forType: .string)
            }
        )

        GlossaFloatingMenuController.shared.showAtScreenPoint(
            screenPoint,
            in: window,
            entries: entries,
            palette: palette,
            uiScale: uiScale,
            minWidth: 214
        )
    }

    private func presentFocusedSentenceCopyMenu(at screenPoint: CGPoint, in window: NSWindow) {
        guard let unit = currentFocusedUnit else { return }
        let tokens = unitTokens[unit.index] ?? appState.service.tokenize(unit: unit)
        let clusters = ReaderRenderCache.clusters(articleId: articleId, unit: unit, tokens: tokens)
        let pieces = RichTokenCluster.dragPieces(from: clusters)
        let selectedText = FocusedSentenceSelectionCoordinator.copyText(
            for: activeFocusedDragSelectionRange,
            sentenceText: unit.text,
            pieces: pieces
        )
        let fullSentence = FocusedSentenceSelectionCoordinator.copySentenceText(unit.text)
        presentSentenceCopyMenu(
            selectedText: selectedText,
            fullSentence: fullSentence,
            at: screenPoint,
            in: window
        )
    }

    private func presentLookupExampleCopyMenu(
        for target: LookupExampleSelectionTarget,
        at screenPoint: CGPoint,
        in window: NSWindow
    ) {
        let activeRange = activeLookupExampleSelection?.exampleIndex == target.exampleIndex
            ? activeLookupExampleSelection?.range
            : nil
        let selectedText = FocusedSentenceSelectionCoordinator.copyText(
            for: activeRange,
            sentenceText: target.sentenceText,
            pieces: target.pieces
        )
        let fullSentence = FocusedSentenceSelectionCoordinator.copySentenceText(target.sentenceText)
        presentSentenceCopyMenu(
            selectedText: selectedText,
            fullSentence: fullSentence,
            at: screenPoint,
            in: window
        )
    }

    private func handleEscapeCloseAll() {
        clearAllDragSelections()
        closeLookupTray()
        collapseTranslationSmoothly(for: focusedIndex)
        appState.stopSpeaking()
    }

    // MARK: - Keyboard Shortcuts (Safe with Text Input Focus)

    private func activateUnfocusedTextSelectionIfNeeded() {
        if !enableUnfocusedTextSelection {
            enableUnfocusedTextSelection = true
        }
        removeUnfocusedSelectionActivationMonitor()
    }

    private func removeUnfocusedSelectionActivationMonitor() {
        if let monitor = unfocusedSelectionActivationMonitor {
            NSEvent.removeMonitor(monitor)
            unfocusedSelectionActivationMonitor = nil
        }
    }

    private func installKeyboardMonitor() {
        removeKeyboardMonitor()
        if !enableUnfocusedTextSelection {
            unfocusedSelectionActivationMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { event in
                guard case .reader(let currentId) = appState.destination, currentId == articleId else {
                    return event
                }
                activateUnfocusedTextSelectionIfNeeded()
                return event
            }
        }
        rightClickMonitor = NSEvent.addLocalMonitorForEvents(matching: Self.pointerMonitorEventMask) { event in
            guard case .reader(let currentId) = appState.destination, currentId == articleId else {
                return event
            }
            guard !GlossaWindowModalPresenter.isAnyModalPresenting else {
                return event
            }
            if event.type == .leftMouseDown {
                activateUnfocusedTextSelectionIfNeeded()
                if activeFocusedDragSelectionRange != nil,
                   hoveredFocusedSentenceBox.hoveredUnitIndex != focusedIndex {
                    clearFocusedDragSelection()
                }
                if let exampleSel = activeLookupExampleSelection,
                   hoveredLookupExampleBox.hoveredTarget?.exampleIndex != exampleSel.exampleIndex {
                    activeLookupExampleSelection = nil
                }
                return event
            }
            guard let window = event.window,
                  window.sheets.isEmpty else {
                return event
            }
            if hoveredFocusedSentenceBox.hoveredUnitIndex == focusedIndex {
                let screenPoint = window.convertPoint(toScreen: event.locationInWindow)
                presentFocusedSentenceCopyMenu(at: screenPoint, in: window)
                return nil
            }
            if let exampleTarget = hoveredLookupExampleBox.hoveredTarget {
                let screenPoint = window.convertPoint(toScreen: event.locationInWindow)
                presentLookupExampleCopyMenu(for: exampleTarget, at: screenPoint, in: window)
                return nil
            }
            return event
        }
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

            guard case .reader(let currentId) = appState.destination, currentId == articleId else {
                return event
            }

            let hasNativeTextSelection: Bool = {
                guard let textView = NSApp.keyWindow?.firstResponder as? NSTextView else { return false }
                return textView.selectedRange().length > 0
            }()

            let state = ReaderKeyboardState(
                hasActiveLookup: activeLookupResult != nil,
                hasActiveSpan: activeSpan != nil,
                isChainedLookup: lookupHistory.entries.count > 1,
                hasExamplesInActiveLookup: !(activeLookupResult?.dictionaryEntry?.examples.isEmpty ?? true),
                isEditingTextInput: isTextInputFirstResponder(),
                hasFocusedDragSelection: hasActiveScheme2DragSelection && !hasNativeTextSelection
            )
            let action = ReaderKeyboardRouter.route(
                keyCode: event.keyCode,
                charactersIgnoringModifiers: event.charactersIgnoringModifiers,
                modifiers: event.modifierFlags,
                state: state
            )

            switch action {
            case .copyFocusedSelection:
                copyFocusedDragSelection()
                return nil
            case .previousFocusUnit:
                moveFocus(to: focusedIndex - 1)
                return nil
            case .nextFocusUnit:
                moveFocus(to: focusedIndex + 1)
                return nil
            case .expandSelectionLeft:
                expandActiveSpan(.left)
                return nil
            case .expandSelectionRight:
                expandActiveSpan(.right)
                return nil
            case .toggleSentenceTranslation:
                if let unit = currentFocusedUnit {
                    toggleTranslation(for: unit)
                }
                return nil
            case .toggleExampleTranslations:
                toggleExampleTranslations()
                return nil
            case .speakFocusedUnit:
                if let unit = currentFocusedUnit {
                    appState.toggleSpeak(unit.text)
                }
                return nil
            case .speakSelectedWord:
                if let lookup = activeLookupResult {
                    let headword = LookupTrayView.resolvedHeadword(for: lookup)
                    if !headword.isEmpty {
                        appState.toggleSpeak(headword)
                    }
                }
                return nil
            case .toggleLookupTray:
                toggleLookupForFocusedUnit()
                return nil
            case .removeFromVocab:
                if let lookup = activeLookupResult,
                   let updated = appState.applyLookupRemoveShortcut(for: lookup) {
                    activeLookupResult = updated
                }
                return nil
            case .setFamiliarity(let familiarity):
                if let lookup = activeLookupResult,
                   let updated = appState.applyLookupFamiliarityShortcut(
                    familiarity,
                    for: lookup,
                    articleId: lookupHistory.entries.count <= 1 ? articleId : nil,
                    focusIndex: lookupHistory.entries.count <= 1 ? focusedIndex : nil
                   ) {
                    activeLookupResult = updated
                }
                return nil
            case .escapeCloseAll:
                handleEscapeCloseAll()
                return nil
            case .consumeNoOp:
                return nil
            case .passthrough:
                return event
            }
        }
    }

    private var currentFocusedUnit: FocusUnit? {
        guard focusedIndex >= 0 && focusedIndex < focusUnits.count else { return nil }
        return focusUnits[focusedIndex]
    }

    private func removeKeyboardMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let rightClickMonitor {
            NSEvent.removeMonitor(rightClickMonitor)
            self.rightClickMonitor = nil
        }
        removeUnfocusedSelectionActivationMonitor()
    }
}

private final class FocusedSentenceHoverBox {
    var hoveredUnitIndex: Int? = nil
}

struct LookupExampleSelectionTarget: Equatable {
    let exampleIndex: Int
    let sentenceText: String
    let pieces: [FocusedSentenceDragPiece]
}

struct ActiveLookupExampleDragSelection: Equatable {
    let exampleIndex: Int
    let sentenceText: String
    let pieces: [FocusedSentenceDragPiece]
    let range: FocusedSentenceSelectionRange
}

private final class HoveredLookupExampleBox {
    var hoveredTarget: LookupExampleSelectionTarget? = nil
}

// MARK: - Keyboard Shortcut Routing (#23, #26, #29)

enum ReaderKeyAction: Equatable {
    case previousFocusUnit
    case nextFocusUnit
    case expandSelectionLeft
    case expandSelectionRight
    case toggleSentenceTranslation
    case toggleExampleTranslations
    case speakFocusedUnit
    case speakSelectedWord
    case toggleLookupTray
    case removeFromVocab
    case setFamiliarity(Familiarity)
    case copyFocusedSelection
    case escapeCloseAll
    case consumeNoOp
    case passthrough
}

struct ReaderKeyboardState: Equatable {
    let hasActiveLookup: Bool
    let hasActiveSpan: Bool
    let isChainedLookup: Bool
    let hasExamplesInActiveLookup: Bool
    let isEditingTextInput: Bool
    let hasFocusedDragSelection: Bool

    init(
        hasActiveLookup: Bool,
        hasActiveSpan: Bool,
        isChainedLookup: Bool,
        hasExamplesInActiveLookup: Bool,
        isEditingTextInput: Bool = false,
        hasFocusedDragSelection: Bool = false
    ) {
        self.hasActiveLookup = hasActiveLookup
        self.hasActiveSpan = hasActiveSpan
        self.isChainedLookup = isChainedLookup
        self.hasExamplesInActiveLookup = hasExamplesInActiveLookup
        self.isEditingTextInput = isEditingTextInput
        self.hasFocusedDragSelection = hasFocusedDragSelection
    }
}

enum ReaderKeyboardRouter {
    static func route(
        keyCode: UInt16,
        charactersIgnoringModifiers: String?,
        modifiers: NSEvent.ModifierFlags,
        state: ReaderKeyboardState
    ) -> ReaderKeyAction {
        if state.isEditingTextInput {
            return .passthrough
        }

        let relevant = modifiers.intersection([.command, .control, .option, .shift])

        if relevant == .command {
            switch charactersIgnoringModifiers?.lowercased() {
            case "c":
                return state.hasFocusedDragSelection ? .copyFocusedSelection : .passthrough
            case "r":
                return state.hasActiveLookup ? .speakSelectedWord : .consumeNoOp
            case "t":
                if state.hasActiveLookup && state.hasExamplesInActiveLookup {
                    return .toggleExampleTranslations
                }
                return .consumeNoOp
            default:
                return .passthrough
            }
        }

        if !relevant.intersection([.command, .control, .option]).isEmpty {
            return .passthrough
        }

        switch keyCode {
        case 126: // Up
            return .previousFocusUnit
        case 125: // Down
            return .nextFocusUnit
        case 123: // Left
            if state.hasActiveLookup {
                return (state.hasActiveSpan && !state.isChainedLookup)
                    ? .expandSelectionLeft
                    : .consumeNoOp
            }
            return .previousFocusUnit
        case 124: // Right
            if state.hasActiveLookup {
                return (state.hasActiveSpan && !state.isChainedLookup)
                    ? .expandSelectionRight
                    : .consumeNoOp
            }
            return .nextFocusUnit
        case 49: // Space
            return .toggleLookupTray
        case 53: // Esc
            return .escapeCloseAll
        default:
            break
        }

        switch charactersIgnoringModifiers?.lowercased() {
        case "0" where relevant.isEmpty && state.hasActiveLookup:
            return .removeFromVocab
        case "1" where relevant.isEmpty && state.hasActiveLookup:
            return .setFamiliarity(.unknown)
        case "2" where relevant.isEmpty && state.hasActiveLookup:
            return .setFamiliarity(.learning)
        case "3" where relevant.isEmpty && state.hasActiveLookup:
            return .setFamiliarity(.mastered)
        case "t":
            return .toggleSentenceTranslation
        case "r":
            return .speakFocusedUnit
        default:
            return .passthrough
        }
    }
}

@MainActor
enum ReaderRenderCache {
    private struct UnfocusedKey: Hashable {
        let articleId: String
        let unitIndex: Int
        let highlightRevision: Int
        let sizeHalfPt: Int
        let isBold: Bool
        let theme: AppTheme
    }

    private struct ClusterKey: Hashable {
        let articleId: String
        let unitIndex: Int
    }

    private static var unfocusedCache: [UnfocusedKey: AttributedString] = [:]
    private static var clusterCache: [ClusterKey: [RichTokenCluster]] = [:]
    private static var clusterOrder: [ClusterKey] = []
    private static let maxUnfocusedEntries = 512
    private static let maxClusterEntries = 32

    static func clear() {
        unfocusedCache.removeAll(keepingCapacity: false)
        clusterCache.removeAll(keepingCapacity: false)
        clusterOrder.removeAll(keepingCapacity: false)
    }

    static func clear(forArticleId articleId: String) {
        unfocusedCache = unfocusedCache.filter { $0.key.articleId != articleId }
        clusterCache = clusterCache.filter { $0.key.articleId != articleId }
        clusterOrder.removeAll { $0.articleId == articleId }
    }

    static func clusters(
        articleId: String,
        unit: FocusUnit,
        tokens: [TextToken]
    ) -> [RichTokenCluster] {
        let key = ClusterKey(articleId: articleId, unitIndex: unit.index)
        if let hit = clusterCache[key] {
            return hit
        }
        let built = RichTokenCluster.build(from: unit.runs, tokens: tokens)
        if clusterCache.count >= maxClusterEntries, let oldest = clusterOrder.first {
            clusterOrder.removeFirst()
            clusterCache.removeValue(forKey: oldest)
        }
        clusterCache[key] = built
        clusterOrder.append(key)
        return built
    }

    static func unfocusedText(
        articleId: String,
        unit: FocusUnit,
        tokens: [TextToken],
        highlightStyles: [Int: HighlightStyle],
        highlightRevision: Int,
        fontSize: CGFloat,
        baseWeight: Font.Weight,
        theme: AppTheme,
        palette: ThemePalette
    ) -> AttributedString {
        let key = UnfocusedKey(
            articleId: articleId,
            unitIndex: unit.index,
            highlightRevision: highlightRevision,
            sizeHalfPt: Int((fontSize * 2.0).rounded()),
            isBold: baseWeight == .bold,
            theme: theme
        )
        if let hit = unfocusedCache[key] {
            return hit
        }
        let built = RichUnfocusedTextBuilder.build(
            unit: unit,
            tokens: tokens,
            highlightStyles: highlightStyles,
            fontSize: fontSize,
            baseWeight: baseWeight,
            theme: theme,
            palette: palette
        )
        if unfocusedCache.count >= maxUnfocusedEntries {
            unfocusedCache.removeAll(keepingCapacity: false)
        }
        unfocusedCache[key] = built
        return built
    }
}

// MARK: - Isolated Equatable Focus Unit Row

/// Reference-boxed snapshot so `Optional<FocusRowTranslationSnapshot>` adds only 8 bytes (nil pointer)
/// to `FocusUnitRowView` across 200+ rows in `LazyVStack`, preserving 60fps focus-jump budget (#190).
final class FocusRowTranslationSnapshot: Equatable {
    let isLoading: Bool
    let isAILoading: Bool
    let isAIFailed: Bool
    let record: SentenceTranslation?
    let error: String?
    let wasFocused: Bool

    init(
        isLoading: Bool,
        isAILoading: Bool,
        isAIFailed: Bool,
        record: SentenceTranslation?,
        error: String?,
        wasFocused: Bool
    ) {
        self.isLoading = isLoading
        self.isAILoading = isAILoading
        self.isAIFailed = isAIFailed
        self.record = record
        self.error = error
        self.wasFocused = wasFocused
    }

    static func == (lhs: FocusRowTranslationSnapshot, rhs: FocusRowTranslationSnapshot) -> Bool {
        if lhs === rhs { return true }
        return lhs.isLoading == rhs.isLoading &&
            lhs.isAILoading == rhs.isAILoading &&
            lhs.isAIFailed == rhs.isAIFailed &&
            lhs.record == rhs.record &&
            lhs.error == rhs.error &&
            lhs.wasFocused == rhs.wasFocused
    }
}

/// Reference-boxed snapshot so `Optional<FocusRowLookupSnapshot>` adds only 8 bytes (nil pointer)
/// to `FocusUnitRowView` across 200+ rows in `LazyVStack`, preserving 60fps focus-jump budget (#190).
final class FocusRowLookupSnapshot: Equatable {
    let result: WordLookupResult
    let history: LookupHistory
    let isFallbackLoading: Bool
    let fallbackNotice: String?
    let contextualSense: ContextualWordSense?
    let isContextualSenseLoading: Bool
    let contextualQuotaNotice: LookupContextualQuotaNotice
    let canRetryContextualSense: Bool
    let selectionMode: ReadingTapMode
    let matchedPhrase: DetectedPhrase?
    let clickedWordText: String?
    let coreferenceResolution: CoreferenceResolution?
    let isCoreferenceLoading: Bool
    let isManualExpandPending: Bool
    let phraseToggleTitle: String?
    let canExpandLeft: Bool
    let canExpandRight: Bool
    let exampleTranslation: ExampleTranslationPresentation
    let lookupColumnWidth: CGFloat

    init(
        result: WordLookupResult,
        history: LookupHistory,
        isFallbackLoading: Bool,
        fallbackNotice: String?,
        contextualSense: ContextualWordSense?,
        isContextualSenseLoading: Bool,
        contextualQuotaNotice: LookupContextualQuotaNotice,
        canRetryContextualSense: Bool,
        selectionMode: ReadingTapMode,
        matchedPhrase: DetectedPhrase?,
        clickedWordText: String?,
        coreferenceResolution: CoreferenceResolution?,
        isCoreferenceLoading: Bool,
        isManualExpandPending: Bool,
        phraseToggleTitle: String?,
        canExpandLeft: Bool,
        canExpandRight: Bool,
        exampleTranslation: ExampleTranslationPresentation,
        lookupColumnWidth: CGFloat
    ) {
        self.result = result
        self.history = history
        self.isFallbackLoading = isFallbackLoading
        self.fallbackNotice = fallbackNotice
        self.contextualSense = contextualSense
        self.isContextualSenseLoading = isContextualSenseLoading
        self.contextualQuotaNotice = contextualQuotaNotice
        self.canRetryContextualSense = canRetryContextualSense
        self.selectionMode = selectionMode
        self.matchedPhrase = matchedPhrase
        self.clickedWordText = clickedWordText
        self.coreferenceResolution = coreferenceResolution
        self.isCoreferenceLoading = isCoreferenceLoading
        self.isManualExpandPending = isManualExpandPending
        self.phraseToggleTitle = phraseToggleTitle
        self.canExpandLeft = canExpandLeft
        self.canExpandRight = canExpandRight
        self.exampleTranslation = exampleTranslation
        self.lookupColumnWidth = lookupColumnWidth
    }

    static func == (lhs: FocusRowLookupSnapshot, rhs: FocusRowLookupSnapshot) -> Bool {
        if lhs === rhs { return true }
        return lhs.result == rhs.result &&
            lhs.history == rhs.history &&
            lhs.isFallbackLoading == rhs.isFallbackLoading &&
            lhs.fallbackNotice == rhs.fallbackNotice &&
            lhs.contextualSense == rhs.contextualSense &&
            lhs.isContextualSenseLoading == rhs.isContextualSenseLoading &&
            lhs.contextualQuotaNotice == rhs.contextualQuotaNotice &&
            lhs.canRetryContextualSense == rhs.canRetryContextualSense &&
            lhs.selectionMode == rhs.selectionMode &&
            lhs.matchedPhrase == rhs.matchedPhrase &&
            lhs.clickedWordText == rhs.clickedWordText &&
            lhs.coreferenceResolution == rhs.coreferenceResolution &&
            lhs.isCoreferenceLoading == rhs.isCoreferenceLoading &&
            lhs.isManualExpandPending == rhs.isManualExpandPending &&
            lhs.phraseToggleTitle == rhs.phraseToggleTitle &&
            lhs.canExpandLeft == rhs.canExpandLeft &&
            lhs.canExpandRight == rhs.canExpandRight &&
            lhs.exampleTranslation == rhs.exampleTranslation &&
            lhs.lookupColumnWidth == rhs.lookupColumnWidth
    }
}

private struct FocusUnitRowView: View, Equatable {
    let appState: AppState
    let articleId: String
    let unit: FocusUnit
    let isFocused: Bool
    let needsParagraphGap: Bool
    let tokens: [TextToken]
    let highlightStyles: [Int: HighlightStyle]
    let highlightRevision: Int
    let selectedTokenIds: Set<Int>
    let dragSelectionRange: FocusedSentenceSelectionRange?
    let focusedSentenceDragState: SentenceDragStateBox?
    let enableUnfocusedTextSelection: Bool
    let spanHighlight: SentenceSpanHighlightSpec
    let isCorefTargetUnit: Bool
    let isTranslationOpen: Bool
    let isTranslationLoading: Bool
    let isAITranslationLoading: Bool
    let isAITranslationFailed: Bool
    let translationRecord: SentenceTranslation?
    let translationError: String?
    let isSpeakingUnit: Bool
    let activeLookupResult: WordLookupResult?
    let contextualSense: ContextualWordSense?
    let isContextualSenseLoading: Bool
    let contextualQuotaNotice: LookupContextualQuotaNotice
    let canRetryContextualSense: Bool
    let selectionMode: ReadingTapMode
    let matchedPhrase: DetectedPhrase?
    let clickedWordText: String?
    let coreferenceResolution: CoreferenceResolution?
    let isCoreferenceLoading: Bool
    let isManualExpandPending: Bool
    let lookupHistory: LookupHistory
    let isFallbackLoading: Bool
    let fallbackNotice: String?
    let phraseToggleTitle: String?
    let canExpandLeft: Bool
    let canExpandRight: Bool
    let showEnglishDefinitions: Bool
    let exampleTranslation: ExampleTranslationPresentation
    let baseBodySize: CGFloat
    let baseTitleSize: CGFloat
    var interfaceScale: CGFloat = 1.0
    let lookupColumnWidth: CGFloat
    let collapsingTranslationSnapshot: FocusRowTranslationSnapshot?
    let collapsingLookupSnapshot: FocusRowLookupSnapshot?
    let activeExampleSelectionIndex: Int?
    let activeExampleSelectionRange: FocusedSentenceSelectionRange?
    let theme: AppTheme
    let palette: ThemePalette

    private var s: InterfaceScaler { InterfaceScaler(interfaceScale) }

    let onFocus: () -> Void
    let onTapWord: (TextToken) -> Void
    let onUpdateDragSelection: (FocusedSentenceSelectionRange?) -> Void
    let onClearDragSelection: () -> Void
    let onHoverFocusedSentenceChanged: (Bool) -> Void
    let onUpdateExampleDragSelection: ((Int, String, [FocusedSentenceDragPiece], FocusedSentenceSelectionRange?) -> Void)?
    let onHoverExampleSentenceChanged: ((Int, String, [FocusedSentenceDragPiece], Bool) -> Void)?
    let onOpenURL: (String) -> Void
    let onToggleTranslation: () -> Void
    let onRetryTranslation: () -> Void
    let onRetryAITranslation: () -> Void
    let onRetranslateWithNextModel: () -> Void
    let onRetryContextualSense: () -> Void
    let onSelectFallbackPhrase: (ContextualFallbackPhrase) -> Void
    let onToggleSpeak: () -> Void
    let onSelectHistoryIndex: (Int) -> Void
    let onGoBackLookup: () -> Void
    let onLookupChained: (LookupItem) -> Void
    let onRefreshLookup: (Bool?) -> Void
    let onSwitchSelectionMode: (ReadingTapMode) -> Void
    let onJumpToCoreferenceTarget: () -> Void
    let onTogglePhraseDowngrade: () -> Void
    let onExpandSelection: (SpanExpansionDirection) -> Void
    let onCloseLookup: () -> Void

    nonisolated static func == (lhs: FocusUnitRowView, rhs: FocusUnitRowView) -> Bool {
        guard lhs.isFocused == rhs.isFocused,
              lhs.unit.index == rhs.unit.index,
              lhs.highlightRevision == rhs.highlightRevision,
              lhs.isTranslationOpen == rhs.isTranslationOpen,
              lhs.collapsingTranslationSnapshot === rhs.collapsingTranslationSnapshot,
              lhs.collapsingLookupSnapshot === rhs.collapsingLookupSnapshot,
              lhs.isCorefTargetUnit == rhs.isCorefTargetUnit,
              lhs.theme == rhs.theme,
              lhs.baseBodySize == rhs.baseBodySize,
              lhs.baseTitleSize == rhs.baseTitleSize,
              lhs.interfaceScale == rhs.interfaceScale,
              lhs.showEnglishDefinitions == rhs.showEnglishDefinitions,
              lhs.enableUnfocusedTextSelection == rhs.enableUnfocusedTextSelection,
              lhs.needsParagraphGap == rhs.needsParagraphGap,
              lhs.articleId == rhs.articleId,
              lhs.spanHighlight == rhs.spanHighlight else {
            return false
        }
        if lhs.isTranslationOpen {
            guard lhs.isTranslationLoading == rhs.isTranslationLoading,
                  lhs.isAITranslationLoading == rhs.isAITranslationLoading,
                  lhs.isAITranslationFailed == rhs.isAITranslationFailed,
                  lhs.translationRecord == rhs.translationRecord,
                  lhs.translationError == rhs.translationError else {
                return false
            }
        }
        guard lhs.isFocused else {
            return true
        }
        return lhs.unit == rhs.unit &&
        lhs.selectedTokenIds == rhs.selectedTokenIds &&
        lhs.dragSelectionRange == rhs.dragSelectionRange &&
        lhs.isSpeakingUnit == rhs.isSpeakingUnit &&
        lhs.activeLookupResult == rhs.activeLookupResult &&
        lhs.contextualSense == rhs.contextualSense &&
        lhs.isContextualSenseLoading == rhs.isContextualSenseLoading &&
        lhs.contextualQuotaNotice == rhs.contextualQuotaNotice &&
        lhs.canRetryContextualSense == rhs.canRetryContextualSense &&
        lhs.selectionMode == rhs.selectionMode &&
        lhs.matchedPhrase == rhs.matchedPhrase &&
        lhs.clickedWordText == rhs.clickedWordText &&
        lhs.coreferenceResolution == rhs.coreferenceResolution &&
        lhs.isCoreferenceLoading == rhs.isCoreferenceLoading &&
        lhs.isManualExpandPending == rhs.isManualExpandPending &&
        lhs.lookupHistory == rhs.lookupHistory &&
        lhs.isFallbackLoading == rhs.isFallbackLoading &&
        lhs.fallbackNotice == rhs.fallbackNotice &&
        lhs.phraseToggleTitle == rhs.phraseToggleTitle &&
        lhs.canExpandLeft == rhs.canExpandLeft &&
        lhs.canExpandRight == rhs.canExpandRight &&
        lhs.exampleTranslation == rhs.exampleTranslation &&
        lhs.lookupColumnWidth == rhs.lookupColumnWidth &&
        lhs.activeExampleSelectionIndex == rhs.activeExampleSelectionIndex &&
        lhs.activeExampleSelectionRange == rhs.activeExampleSelectionRange
    }

    private var unscaledFontSize: CGFloat {
        RichFontMetrics.fontSize(for: unit.kind, baseBodySize: baseBodySize, isFocused: isFocused)
    }

    private var fontSize: CGFloat {
        RichFontMetrics.fontSize(for: unit.kind, baseBodySize: s.fontSize(baseBodySize), isFocused: isFocused)
    }

    private var fontWeight: Font.Weight {
        RichFontMetrics.fontWeight(for: unit.kind)
    }

    private var unfocusedOpacity: Double {
        RichFontMetrics.unfocusedOpacity(for: unit.kind)
    }

    private var topSpacing: CGFloat {
        if unit.isTitle { return 0 }
        switch unit.kind {
        case .heading(1): return s.pt(needsParagraphGap ? 28 : 16)
        case .heading(2): return s.pt(needsParagraphGap ? 26 : 14)
        case .heading: return s.pt(needsParagraphGap ? 20 : 10)
        default: return s.pt(needsParagraphGap ? 26 : 4)
        }
    }

    private var isLookupOpen: Bool {
        isFocused && activeLookupResult != nil
    }

    private var liveTranslationSnapshot: FocusRowTranslationSnapshot? {
        guard isTranslationOpen else { return nil }
        return FocusRowTranslationSnapshot(
            isLoading: isTranslationLoading,
            isAILoading: isAITranslationLoading,
            isAIFailed: isAITranslationFailed,
            record: translationRecord,
            error: translationError,
            wasFocused: isFocused
        )
    }

    private var liveLookupSnapshot: FocusRowLookupSnapshot? {
        guard isLookupOpen, let result = activeLookupResult else { return nil }
        return FocusRowLookupSnapshot(
            result: result,
            history: lookupHistory,
            isFallbackLoading: isFallbackLoading,
            fallbackNotice: fallbackNotice,
            contextualSense: contextualSense,
            isContextualSenseLoading: isContextualSenseLoading,
            contextualQuotaNotice: contextualQuotaNotice,
            canRetryContextualSense: canRetryContextualSense,
            selectionMode: selectionMode,
            matchedPhrase: matchedPhrase,
            clickedWordText: clickedWordText,
            coreferenceResolution: coreferenceResolution,
            isCoreferenceLoading: isCoreferenceLoading,
            isManualExpandPending: isManualExpandPending,
            phraseToggleTitle: phraseToggleTitle,
            canExpandLeft: canExpandLeft,
            canExpandRight: canExpandRight,
            exampleTranslation: exampleTranslation,
            lookupColumnWidth: lookupColumnWidth
        )
    }

    // @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item07ReaderCollapsed
    // @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item07ReaderExpanded
    var body: some View {
        let shouldMountTranslationDrawer = isTranslationOpen || collapsingTranslationSnapshot != nil
        let shouldMountLookupDrawer = isLookupOpen || collapsingLookupSnapshot != nil

        VStack(alignment: .leading, spacing: 0) {
            sentenceHeaderRow
                .zIndex((shouldMountTranslationDrawer || shouldMountLookupDrawer) ? 2 : 0)

            if shouldMountTranslationDrawer {
                let effectiveSnap = liveTranslationSnapshot ?? collapsingTranslationSnapshot
                CollapsibleDrawer(
                    isExpanded: isTranslationOpen,
                    openDuration: 0.20,
                    closeDuration: 0.16,
                    driftDistance: 4,
                    animateOnAppear: true
                ) {
                    if let snapshot = effectiveSnap {
                        translationBlock(snapshot: snapshot)
                    }
                }
                .zIndex(1)
            }

            if shouldMountLookupDrawer {
                let effectiveSnap = liveLookupSnapshot ?? collapsingLookupSnapshot
                CollapsibleDrawer(
                    isExpanded: isLookupOpen,
                    openDuration: 0.22,
                    closeDuration: 0.18,
                    driftDistance: 4,
                    animateOnAppear: true
                ) {
                    if let snapshot = effectiveSnap {
                        LookupTrayView(
                            appState: appState,
                            result: snapshot.result,
                            history: snapshot.history,
                            isFallbackLoading: snapshot.isFallbackLoading,
                            fallbackNotice: snapshot.fallbackNotice,
                            contextualSense: snapshot.contextualSense,
                            isContextualSenseLoading: snapshot.isContextualSenseLoading,
                            contextualQuotaNotice: snapshot.contextualQuotaNotice,
                            canRetryContextualSense: snapshot.canRetryContextualSense,
                            onRetryContextualSense: onRetryContextualSense,
                            onSelectFallbackPhrase: onSelectFallbackPhrase,
                            selectionMode: snapshot.selectionMode,
                            matchedPhrase: snapshot.matchedPhrase,
                            clickedWordText: snapshot.clickedWordText,
                            coreferenceResolution: snapshot.coreferenceResolution,
                            isCoreferenceLoading: snapshot.isCoreferenceLoading,
                            isManualExpandPending: snapshot.isManualExpandPending,
                            phraseToggleTitle: snapshot.phraseToggleTitle,
                            canExpandLeft: snapshot.canExpandLeft,
                            canExpandRight: snapshot.canExpandRight,
                            exampleTranslation: snapshot.exampleTranslation,
                            sourceArticleId: {
                                if case .reader(let id) = appState.destination { return id }
                                return nil
                            }(),
                            sourceFocusIndex: unit.index,
                            availableWidth: max(s.pt(300), snapshot.lookupColumnWidth - s.pt(48)),
                            onSelectHistoryIndex: onSelectHistoryIndex,
                            onGoBack: onGoBackLookup,
                            onLookupChained: onLookupChained,
                            onRefreshLookup: onRefreshLookup,
                            onSwitchSelectionMode: onSwitchSelectionMode,
                            onJumpToCoreferenceTarget: onJumpToCoreferenceTarget,
                            onTogglePhraseDowngrade: onTogglePhraseDowngrade,
                            onExpandSelection: onExpandSelection,
                            activeExampleSelectionIndex: isLookupOpen ? activeExampleSelectionIndex : nil,
                            activeExampleSelectionRange: isLookupOpen ? activeExampleSelectionRange : nil,
                            onUpdateExampleDragSelection: onUpdateExampleDragSelection,
                            onHoverExampleSentenceChanged: onHoverExampleSentenceChanged,
                            onClose: onCloseLookup
                        )
                        .padding(.top, s.pt(16))
                    }
                }
                .zIndex(0)
            }
        }
        .padding(.horizontal, s.pt(isFocused ? 24 : 18))
        .padding(.vertical, s.pt(isFocused ? 20 : 8))
        .background {
            if isFocused {
                RoundedRectangle(cornerRadius: s.pt(14))
                    .fill(palette.bgSurface)
                    .shadow(color: palette.cardShadow, radius: s.pt(14), x: 0, y: s.pt(4))
            }
        }
        .overlay {
            if isFocused {
                RoundedRectangle(cornerRadius: s.pt(14))
                    .stroke(palette.borderHairline, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .padding(.top, topSpacing)
        .animation(.easeOut(duration: 0.16), value: isFocused)
    }

    private var sentenceHeaderRow: some View {
        HStack(alignment: .top, spacing: s.pt(14)) {
            sentenceBodyView
                .frame(maxWidth: .infinity, alignment: .leading)

            if isFocused {
                HStack(spacing: s.pt(4)) {
                    Button(action: onToggleTranslation) {
                        HStack(spacing: s.pt(4)) {
                            Image(systemName: "character.book.closed")
                                .font(s.icon(13, weight: .medium))
                            Text("翻譯")
                                .font(s.font(12.5, weight: .medium))
                        }
                        .foregroundStyle(isTranslationOpen ? palette.accent : palette.inkMuted)
                        .padding(.horizontal, s.pt(8))
                        .padding(.vertical, s.pt(6))
                        .background(
                            isTranslationOpen ? palette.accentSoft : palette.bgHover,
                            in: RoundedRectangle(cornerRadius: s.pt(7))
                        )
                    }
                    .buttonStyle(.plain)
                    .help("翻譯此句 (T)")

                    Button(action: onToggleSpeak) {
                        HStack(spacing: s.pt(4)) {
                            Image(systemName: isSpeakingUnit ? "speaker.wave.2.fill" : "speaker.wave.2")
                                .font(s.icon(13, weight: .medium))
                            Text("朗讀")
                                .font(s.font(12.5, weight: .medium))
                        }
                        .foregroundStyle(isSpeakingUnit ? palette.accent : palette.inkMuted)
                        .padding(.horizontal, s.pt(8))
                        .padding(.vertical, s.pt(6))
                        .background(
                            isSpeakingUnit ? palette.accentSoft : palette.bgHover,
                            in: RoundedRectangle(cornerRadius: s.pt(7))
                        )
                    }
                    .buttonStyle(.plain)
                    .help("朗讀此句 (R)")
                }
                .fixedSize()
                .padding(.top, s.pt(unit.isTitle ? 6 : 3))
            }
        }
        // Scoped to the sentence header row only so translationBlock and LookupTrayView
        // never have an ancestor `.onTapGesture` interfering with `.textSelection(.enabled)` (#191).
        .contentShape(Rectangle())
        .onTapGesture {
            if !isFocused {
                onFocus()
            } else {
                onClearDragSelection()
            }
        }
    }

    @ViewBuilder
    private var sentenceBodyView: some View {
        switch unit.kind {
        case .listItem:
            HStack(alignment: .firstTextBaseline, spacing: s.pt(10)) {
                Text(unit.listMarker ?? "")
                    .font(.system(size: fontSize * 0.92, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.inkMuted)
                    .opacity(isFocused ? 1.0 : unfocusedOpacity)
                    .frame(minWidth: s.pt(22), alignment: .trailing)
                sentenceContentView
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .quote:
            sentenceContentView
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, s.pt(14))
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: s.pt(2))
                        .fill(theme.richQuoteBarColor)
                        .frame(width: s.pt(3))
                }
        default:
            sentenceContentView
        }
    }

    @ViewBuilder
    private var sentenceContentView: some View {
        if isFocused || isCorefTargetUnit {
            RichInlineSentenceView(
                clusters: ReaderRenderCache.clusters(articleId: articleId, unit: unit, tokens: tokens),
                highlightStyles: highlightStyles,
                selectedTokenIds: selectedTokenIds,
                spanHighlight: spanHighlight,
                unitIndex: unit.index,
                sentenceText: unit.text,
                isDragSelectEnabled: isFocused,
                dragSelectionRange: isFocused ? dragSelectionRange : nil,
                dragState: isFocused ? focusedSentenceDragState : nil,
                onDragSelectionChanged: isFocused ? onUpdateDragSelection : nil,
                onHoverSentenceChanged: isFocused ? onHoverFocusedSentenceChanged : nil,
                fontSize: fontSize,
                unscaledFontSize: unscaledFontSize,
                fontWeight: fontWeight,
                isSerif: true,
                theme: theme,
                palette: palette,
                onTapWord: onTapWord,
                onOpenURL: onOpenURL
            )
            .opacity(isFocused ? 1.0 : 0.94)
        } else if enableUnfocusedTextSelection {
            Text(unfocusedAttributedText)
                .font(.system(size: fontSize, weight: fontWeight, design: .serif))
                .foregroundStyle(palette.inkPrimary)
                .lineSpacing(fontSize * 0.34)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(unfocusedOpacity)
                .textSelection(.enabled)
        } else {
            Text(unfocusedAttributedText)
                .font(.system(size: fontSize, weight: fontWeight, design: .serif))
                .foregroundStyle(palette.inkPrimary)
                .lineSpacing(fontSize * 0.34)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(unfocusedOpacity)
        }
    }

    private var unfocusedAttributedText: AttributedString {
        ReaderRenderCache.unfocusedText(
            articleId: articleId,
            unit: unit,
            tokens: tokens,
            highlightStyles: highlightStyles,
            highlightRevision: highlightRevision,
            fontSize: fontSize,
            baseWeight: fontWeight,
            theme: theme,
            palette: palette
        )
    }

    @ViewBuilder
    private func translationBlock(snapshot: FocusRowTranslationSnapshot) -> some View {
        let blockFocused = isTranslationOpen ? isFocused : snapshot.wasFocused
        let transSize = s.fontSize(blockFocused ? max(15, baseBodySize * 0.80) : max(13, baseBodySize * 0.68))
        let effectiveRecord = snapshot.record
        let effectiveError = snapshot.error
        let translationText = effectiveRecord?.translatedZh

        VStack(alignment: .leading, spacing: s.pt(6)) {
            if blockFocused {
                Divider()
                    .overlay(palette.borderHairline)
                    .padding(.top, s.pt(12))
                    .padding(.bottom, s.pt(4))
            }

            if let translationText {
                Text(translationText)
                    .font(.system(size: transSize))
                    .foregroundStyle(palette.inkSecondary)
                    .lineSpacing(s.pt(4))
                    .opacity(blockFocused ? 1.0 : 0.46)
                    .textSelection(.enabled)
                    .padding(.top, s.pt(blockFocused ? 2 : 5))
                    .id("\(effectiveRecord?.provider ?? ""):\(effectiveRecord?.modelId ?? ""):\(translationText)")
                    .transition(.opacity)

                if blockFocused {
                    HStack(spacing: s.pt(10)) {
                        if snapshot.isAILoading {
                            HStack(spacing: s.pt(5)) {
                                ProgressView()
                                    .controlSize(.mini)
                                Text("AI 語境翻譯中…")
                                    .font(s.font(11.5))
                                    .foregroundStyle(palette.inkMuted)
                            }
                        } else if let record = effectiveRecord, record.isAITranslation {
                            Text(record.modelId)
                                .font(s.font(11.5))
                                .foregroundStyle(palette.inkMuted)
                        } else {
                            Text(snapshot.isAIFailed ? "離線翻譯 · AI 暫時繁忙" : "離線翻譯")
                                .font(s.font(11.5))
                                .foregroundStyle(palette.inkMuted)
                        }

                        Spacer(minLength: s.pt(8))

                        if !snapshot.isAILoading,
                           let record = effectiveRecord,
                           appState.service.hasEligibleAIModel(for: .translation) {
                            if record.isAITranslation {
                                Button("換個模型重翻", action: onRetranslateWithNextModel)
                                    .buttonStyle(.plain)
                                    .font(s.font(11.5, weight: .medium))
                                    .foregroundStyle(palette.accent)
                            } else {
                                Button("重試 AI 翻譯", action: onRetryAITranslation)
                                    .buttonStyle(.plain)
                                    .font(s.font(11.5, weight: .medium))
                                    .foregroundStyle(palette.accent)
                            }
                        }
                    }
                    .padding(.top, s.pt(2))
                }
            } else if snapshot.isLoading || snapshot.isAILoading {
                HStack(spacing: s.pt(8)) {
                    ProgressView()
                        .controlSize(.small)
                    Text(snapshot.isAILoading ? "AI 語境翻譯中…" : "正在使用 macOS 離線翻譯…")
                        .font(s.font(13.5))
                        .foregroundStyle(palette.inkMuted)
                }
                .padding(.top, s.pt(4))
            } else if let effectiveError {
                HStack(alignment: .center, spacing: s.pt(10)) {
                    Text(effectiveError)
                        .font(s.font(13))
                        .foregroundStyle(palette.inkMuted)
                        .textSelection(.enabled)
                    Button("重試", action: onRetryTranslation)
                        .buttonStyle(.plain)
                        .font(s.font(12.5, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }
                .padding(.top, s.pt(4))
            }
        }
        .animation(.easeInOut(duration: 0.22), value: translationText)
    }
}

// MARK: - In-Article Live Font Size Adjustment Capsule (#110)

struct InArticleFontSizeCapsuleView: View {
    @Environment(\.interfaceScale) private var uiScale

    let selectedSize: ReaderFontSize
    let palette: ThemePalette
    let onSelectSize: (ReaderFontSize) -> Void
    let onConfirm: () -> Void

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        HStack(spacing: s.pt(4)) {
            Text("Aa")
                .font(s.customFont("Georgia", size: 14))
                .fontWeight(.bold)
                .foregroundStyle(palette.inkMuted)
                .padding(.trailing, s.pt(4))

            HStack(spacing: s.pt(2)) {
                ForEach(ReaderFontSize.allCases, id: \.self) { size in
                    let isSelected = selectedSize == size
                    Button {
                        onSelectSize(size)
                    } label: {
                        Text(size.labelZh)
                            .font(s.font(13, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? palette.accent : palette.inkSecondary)
                            .padding(.horizontal, s.pt(11))
                            .padding(.vertical, s.pt(6))
                            .background(
                                isSelected ? palette.accentSoft : Color.clear,
                                in: Capsule()
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .pointingHandHover()
                }
            }

            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: 1, height: s.pt(18))
                .padding(.horizontal, s.pt(5))

            Button(action: onConfirm) {
                Text("確定")
                    .font(s.font(13, weight: .semibold))
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, s.pt(16))
                    .padding(.vertical, s.pt(6))
                    .background(palette.accent, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .pointingHandHover()
        }
        .padding(.leading, s.pt(14))
        .padding(.trailing, s.pt(6))
        .padding(.vertical, s.pt(5))
        .background {
            Capsule()
                .fill(palette.bgSurface.opacity(0.96))
        }
        .overlay(
            Capsule()
                .stroke(palette.borderStrong, lineWidth: 1)
        )
        .shadow(
            color: Color.black.opacity(palette.colorScheme == .dark ? 0.45 : 0.14),
            radius: s.pt(18),
            x: 0,
            y: s.pt(8)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("文章內即時調整閱讀文字大小")
    }
}

// MARK: - Tokenized Interactive Sentence View & Wrapping Flow Layout

final class TokenSentenceDragStateBox: @unchecked Sendable {
    let clusterRectBox = WrappingFlowRectBox()
    var coordinator = FocusedSentenceSelectionCoordinator()
    var isPointerActive: Bool = false

    func resolvePieceRects(clusters: [TokenCluster]) -> [Int: CGRect] {
        let clusterRects = clusterRectBox.rects
        var next: [Int: CGRect] = [:]
        next.reserveCapacity(clusters.count * 2)
        let count = min(clusterRects.count, clusters.count)
        for i in 0..<count {
            let rect = clusterRects[i]
            let pieces = clusters[i].pieces
            if pieces.count == 1 {
                next[pieces[0].pieceIndex] = rect
            } else if !pieces.isEmpty {
                let weights = pieces.map { max(1, $0.sourceUTF16Range?.count ?? 1) }
                let totalWeight = CGFloat(weights.reduce(0, +))
                var cursorX = rect.minX
                for (j, piece) in pieces.enumerated() {
                    let frac = CGFloat(weights[j]) / totalWeight
                    let w = (j == pieces.count - 1) ? max(0, rect.maxX - cursorX) : rect.width * frac
                    next[piece.pieceIndex] = CGRect(x: cursorX, y: rect.minY, width: w, height: rect.height)
                    cursorX += w
                }
            }
        }
        return next
    }
}

struct InteractiveSentenceTokensView: View {
    @Environment(\.interfaceScale) private var uiScale

    let clusters: [TokenCluster]
    let sentenceText: String
    let unitIndex: Int
    let highlightStyles: [Int: HighlightStyle]
    let selectedTokenIds: Set<Int>
    let isDragSelectEnabled: Bool
    let dragSelectionRange: FocusedSentenceSelectionRange?
    let onDragSelectionChanged: ((FocusedSentenceSelectionRange?) -> Void)?
    let onHoverSentenceChanged: ((Bool) -> Void)?
    let fontSize: CGFloat
    let fontWeight: Font.Weight
    let isSerif: Bool
    let palette: ThemePalette
    let onTapWord: (TextToken) -> Void

    @State private var dragState = TokenSentenceDragStateBox()

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    init(
        clusters: [TokenCluster],
        sentenceText: String = "",
        unitIndex: Int = 0,
        highlightStyles: [Int: HighlightStyle],
        selectedTokenIds: Set<Int>,
        accentHighlightTokenIds: Set<Int> = [],
        isDragSelectEnabled: Bool = false,
        dragSelectionRange: FocusedSentenceSelectionRange? = nil,
        onDragSelectionChanged: ((FocusedSentenceSelectionRange?) -> Void)? = nil,
        onHoverSentenceChanged: ((Bool) -> Void)? = nil,
        fontSize: CGFloat,
        fontWeight: Font.Weight,
        isSerif: Bool,
        palette: ThemePalette,
        onTapWord: @escaping (TextToken) -> Void
    ) {
        self.clusters = clusters
        self.sentenceText = sentenceText
        self.unitIndex = unitIndex
        self.highlightStyles = highlightStyles
        self.selectedTokenIds = selectedTokenIds
        self.accentHighlightTokenIds = accentHighlightTokenIds
        self.isDragSelectEnabled = isDragSelectEnabled
        self.dragSelectionRange = dragSelectionRange
        self.onDragSelectionChanged = onDragSelectionChanged
        self.onHoverSentenceChanged = onHoverSentenceChanged
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.isSerif = isSerif
        self.palette = palette
        self.onTapWord = onTapWord
    }

    init(
        text: String,
        tokens: [TextToken],
        highlightStyles: [Int: HighlightStyle],
        selectedTokenIds: Set<Int> = [],
        accentHighlightTokenIds: Set<Int> = [],
        unitIndex: Int = 0,
        isDragSelectEnabled: Bool = false,
        dragSelectionRange: FocusedSentenceSelectionRange? = nil,
        onDragSelectionChanged: ((FocusedSentenceSelectionRange?) -> Void)? = nil,
        onHoverSentenceChanged: ((Bool) -> Void)? = nil,
        fontSize: CGFloat,
        fontWeight: Font.Weight,
        isSerif: Bool,
        isFocused: Bool,
        palette: ThemePalette,
        onTapWord: @escaping (TextToken) -> Void
    ) {
        self.clusters = TokenCluster.build(from: tokens)
        self.sentenceText = text
        self.unitIndex = unitIndex
        self.highlightStyles = highlightStyles
        self.selectedTokenIds = selectedTokenIds
        self.accentHighlightTokenIds = accentHighlightTokenIds
        self.isDragSelectEnabled = isDragSelectEnabled
        self.dragSelectionRange = dragSelectionRange
        self.onDragSelectionChanged = onDragSelectionChanged
        self.onHoverSentenceChanged = onHoverSentenceChanged
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.isSerif = isSerif
        self.palette = palette
        self.onTapWord = onTapWord
    }

    private let accentHighlightTokenIds: Set<Int>

    private var scaledFontSize: CGFloat {
        s.fontSize(fontSize)
    }

    private var textFont: Font {
        isSerif
            ? s.font(fontSize, weight: fontWeight, design: .serif)
            : s.font(fontSize, weight: fontWeight)
    }

    var body: some View {
        WrappingFlowLayout(
            horizontalSpacing: max(s.pt(4), scaledFontSize * 0.27),
            verticalSpacing: scaledFontSize * 0.34,
            rectBox: isDragSelectEnabled ? dragState.clusterRectBox : nil
        ) {
            ForEach(clusters) { cluster in
                HStack(spacing: 0) {
                    ForEach(cluster.pieces) { indexed in
                        let inDragSelection = dragSelectionRange?.contains(indexed.pieceIndex) ?? false
                        switch indexed.piece {
                        case .word(let token):
                            WordTokenView(
                                token: token,
                                style: highlightStyles[token.id] ?? .none,
                                isSelected: selectedTokenIds.contains(token.id),
                                isAccentHighlighted: accentHighlightTokenIds.contains(token.id),
                                suppressBoxDecoration: inDragSelection,
                                font: textFont,
                                palette: palette,
                                onTap: { onTapWord(token) }
                            )
                        case .numeric(let token):
                            let hlStyle = highlightStyles[token.id] ?? .none
                            let isSelected = selectedTokenIds.contains(token.id)
                            if hlStyle != .none || isSelected {
                                WordTokenView(
                                    token: token,
                                    style: hlStyle,
                                    isSelected: isSelected,
                                    isAccentHighlighted: accentHighlightTokenIds.contains(token.id),
                                    suppressBoxDecoration: inDragSelection,
                                    font: textFont,
                                    palette: palette,
                                    onTap: { onTapWord(token) }
                                )
                            } else {
                                Text(token.text)
                                    .font(textFont)
                                    .foregroundStyle(palette.inkPrimary)
                            }
                        case .punctuation(_, let str):
                            Text(str)
                                .font(textFont)
                                .foregroundStyle(palette.inkPrimary)
                        }
                    }
                }
            }
        }
        .coordinateSpace(name: "exampleSentenceLocal")
        .background {
            if isDragSelectEnabled, dragSelectionRange != nil {
                SelectionRangeHighlightBackground(
                    pieceRects: dragState.resolvePieceRects(clusters: clusters),
                    selectionRange: dragSelectionRange,
                    palette: palette
                )
            }
        }
        .onHover { hovering in
            if isDragSelectEnabled {
                onHoverSentenceChanged?(hovering)
            }
        }
        .simultaneousGesture(
            DragGesture(
                minimumDistance: FocusedSentenceSelectionCoordinator.dragDistanceThreshold,
                coordinateSpace: .named("exampleSentenceLocal")
            )
            .onChanged { value in
                guard isDragSelectEnabled else { return }
                handleDragChanged(value)
            }
            .onEnded { value in
                guard isDragSelectEnabled else { return }
                handleDragEnded(value)
            }
        )
    }

    private func handleDragChanged(_ value: DragGesture.Value) {
        let rects = dragState.resolvePieceRects(clusters: clusters)
        if !dragState.isPointerActive {
            dragState.isPointerActive = true
            dragState.coordinator.beginPointerDown(
                at: value.startLocation,
                unitIndex: unitIndex,
                pieceRects: rects
            )
        }
        let updatedRange = dragState.coordinator.updatePointerDrag(
            to: value.location,
            pieceRects: rects
        )
        if dragState.coordinator.isDraggingSelection {
            onDragSelectionChanged?(updatedRange)
        }
    }

    private func handleDragEnded(_ value: DragGesture.Value) {
        let rects = dragState.resolvePieceRects(clusters: clusters)
        if !dragState.isPointerActive {
            dragState.coordinator.beginPointerDown(
                at: value.startLocation,
                unitIndex: unitIndex,
                pieceRects: rects
            )
        }
        dragState.isPointerActive = false
        let resolution = dragState.coordinator.endPointer(
            at: value.location,
            pieceRects: rects
        )
        switch resolution {
        case .shortTap(let pieceIndex):
            onDragSelectionChanged?(nil)
            guard let tappedPiece = TokenCluster.piece(at: pieceIndex, in: clusters) else { return }
            switch tappedPiece {
            case .word(let token):
                onTapWord(token)
            case .numeric(let token):
                let hlStyle = highlightStyles[token.id] ?? .none
                if hlStyle != .none || selectedTokenIds.contains(token.id) {
                    onTapWord(token)
                }
            case .punctuation:
                break
            }
        case .dragSelection(let range):
            onDragSelectionChanged?(range)
        case .cleared:
            onDragSelectionChanged?(nil)
        }
    }
}

enum TokenPiece: Identifiable, Equatable {
    case word(TextToken)
    case numeric(TextToken)
    case punctuation(id: String, text: String)

    var id: String {
        switch self {
        case .word(let token): return "w_\(token.id)"
        case .numeric(let token): return "n_\(token.id)"
        case .punctuation(let id, _): return id
        }
    }
}

struct IndexedTokenPiece: Identifiable, Equatable {
    let pieceIndex: Int
    let sourceUTF16Range: Range<Int>?
    let piece: TokenPiece

    var id: String { piece.id }
}

struct TokenCluster: Identifiable, Equatable {
    let id: Int
    let pieces: [IndexedTokenPiece]

    /// Extracts flat selectable pieces for Scheme 2 example-sentence drag selection & copy reconstruction (#191).
    static func dragPieces(from clusters: [TokenCluster]) -> [FocusedSentenceDragPiece] {
        var result: [FocusedSentenceDragPiece] = []
        for cluster in clusters {
            for indexed in cluster.pieces {
                let text: String
                let tokenIndex: Int?
                let isWord: Bool
                switch indexed.piece {
                case .word(let token):
                    text = token.text
                    tokenIndex = token.id
                    isWord = true
                case .numeric(let token):
                    text = token.text
                    tokenIndex = token.id
                    isWord = false
                case .punctuation(_, let str):
                    text = str
                    tokenIndex = nil
                    isWord = false
                }
                result.append(FocusedSentenceDragPiece(
                    pieceIndex: indexed.pieceIndex,
                    text: text,
                    sourceUTF16Range: indexed.sourceUTF16Range,
                    tokenIndex: tokenIndex,
                    isWord: isWord
                ))
            }
        }
        return result
    }

    static func piece(at pieceIndex: Int, in clusters: [TokenCluster]) -> TokenPiece? {
        for cluster in clusters {
            for indexed in cluster.pieces where indexed.pieceIndex == pieceIndex {
                return indexed.piece
            }
        }
        return nil
    }

    /// Groups words with attached leading/trailing punctuation so commas/quotes never orphan on a new line,
    /// while recording sequential piece indices and UTF-16 source ranges for exact Scheme 2 drag selection.
    static func build(from tokens: [TextToken]) -> [TokenCluster] {
        var clusters: [TokenCluster] = []
        var currentPieces: [IndexedTokenPiece] = []
        var nextClusterId = 0
        var nextPieceIndex = 0
        var utf16Offset = 0

        func flush() {
            if !currentPieces.isEmpty {
                clusters.append(TokenCluster(id: nextClusterId, pieces: currentPieces))
                nextClusterId += 1
                currentPieces = []
            }
        }

        for token in tokens {
            let tokenUTF16Len = token.text.utf16.count
            if token.isWord {
                currentPieces.append(IndexedTokenPiece(
                    pieceIndex: nextPieceIndex,
                    sourceUTF16Range: utf16Offset..<(utf16Offset + tokenUTF16Len),
                    piece: .word(token)
                ))
                nextPieceIndex += 1
            } else if token.isNumeric {
                currentPieces.append(IndexedTokenPiece(
                    pieceIndex: nextPieceIndex,
                    sourceUTF16Range: utf16Offset..<(utf16Offset + tokenUTF16Len),
                    piece: .numeric(token)
                ))
                nextPieceIndex += 1
            } else {
                var run = ""
                var subIdx = 0
                var localOffset = utf16Offset
                var runStart = localOffset
                for ch in token.text {
                    let chLen = String(ch).utf16.count
                    if ch.isWhitespace {
                        if !run.isEmpty {
                            currentPieces.append(IndexedTokenPiece(
                                pieceIndex: nextPieceIndex,
                                sourceUTF16Range: runStart..<localOffset,
                                piece: .punctuation(id: "p_\(token.id)_\(subIdx)", text: run)
                            ))
                            nextPieceIndex += 1
                            subIdx += 1
                            run = ""
                        }
                        flush()
                        localOffset += chLen
                        runStart = localOffset
                    } else {
                        if run.isEmpty {
                            runStart = localOffset
                        }
                        run.append(ch)
                        localOffset += chLen
                    }
                }
                if !run.isEmpty {
                    currentPieces.append(IndexedTokenPiece(
                        pieceIndex: nextPieceIndex,
                        sourceUTF16Range: runStart..<localOffset,
                        piece: .punctuation(id: "p_\(token.id)_\(subIdx)", text: run)
                    ))
                    nextPieceIndex += 1
                }
            }
            utf16Offset += tokenUTF16Len
        }
        flush()
        return clusters
    }
}
