import SwiftUI
import ReadingCore

struct LookupTrayView: View {
    @Environment(\.interfaceScale) private var uiScale
    @Bindable var appState: AppState
    let result: WordLookupResult
    let history: LookupHistory
    var isFallbackLoading: Bool = false
    var fallbackNotice: String? = nil
    var contextualSense: ContextualWordSense? = nil
    var isContextualSenseLoading: Bool = false
    var onRetryContextualSense: (() -> Void)? = nil
    var selectionMode: ReadingTapMode = .word
    var matchedPhrase: DetectedPhrase? = nil
    var clickedWordText: String? = nil
    var coreferenceResolution: CoreferenceResolution? = nil
    var isCoreferenceLoading: Bool = false
    var isManualExpandPending: Bool = false
    var phraseToggleTitle: String? = nil
    var canExpandLeft: Bool = false
    var canExpandRight: Bool = false
    var exampleTranslation: ExampleTranslationPresentation = .hidden
    var sourceArticleId: String? = nil
    var sourceFocusIndex: Int? = nil
    let availableWidth: CGFloat
    let onSelectHistoryIndex: (Int) -> Void
    let onGoBack: () -> Void
    let onLookupChained: (LookupItem) -> Void
    let onRefreshLookup: (Bool?) -> Void
    var onSwitchSelectionMode: ((ReadingTapMode) -> Void)? = nil
    var onJumpToCoreferenceTarget: (() -> Void)? = nil
    var onTogglePhraseDowngrade: (() -> Void)? = nil
    var onExpandSelection: ((SpanExpansionDirection) -> Void)? = nil
    let onClose: () -> Void

    @State private var properNoteDraft: String = ""
    @State private var properNoteSaveTask: Task<Void, Never>? = nil
    @State private var showInflections: Bool = true
    @State private var showRelatedWords: Bool = false
    @State private var noteSavedFeedback: Bool = false
    @State private var cramFourWayActiveLemma: String? = nil

    private var palette: ThemePalette { appState.palette }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    static func resolvedHeadword(for result: WordLookupResult) -> String {
        if result.showingProperNoun {
            return result.properNounEntry?.displayForm ?? result.surfaceForm
        }
        return result.dictionaryEntry?.lemma ?? result.lemma
    }

    private var headwordText: String {
        Self.resolvedHeadword(for: result)
    }

    private var isTwoColumn: Bool {
        availableWidth >= s.pt(660)
    }

    private var isCompactHeader: Bool {
        availableWidth < s.pt(490)
    }

    private var hasRightColumnContent: Bool {
        if selectionMode == .coreference && (isCoreferenceLoading || coreferenceResolution != nil) {
            return false
        }
        let hasCounterpart = result.counterpartInfo != nil
        let hasInflections = !result.showingProperNoun && !(result.dictionaryEntry?.inflections.isEmpty ?? true)
        let hasRelated = !result.showingProperNoun && !(result.dictionaryEntry?.relatedGroups.isEmpty ?? true)
        return hasCounterpart || hasInflections || hasRelated
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if history.entries.count > 1 {
                breadcrumbBar
                    .padding(.bottom, s.pt(12))
                Divider()
                    .overlay(palette.borderHairline)
                    .padding(.bottom, s.pt(12))
            } else if showPhraseSelectionBar {
                phraseSelectionBar
                    .padding(.bottom, s.pt(12))
                Divider()
                    .overlay(palette.borderHairline)
                    .padding(.bottom, s.pt(12))
            }

            headerBar

            Divider()
                .overlay(palette.borderHairline)
                .padding(.vertical, s.pt(14))

            if shouldShowWordRootDrawer {
                WordRootDrawerView(
                    appState: appState,
                    slot: .readerLookup,
                    hostStyle: .lookupTray,
                    onSelectSavedCognate: { item in
                        onLookupChained(
                            LookupItem(
                                surfaceForm: item.displayForm,
                                lemma: item.lemma,
                                preferProperNoun: item.isProperNoun
                            )
                        )
                    },
                    onSelectDictCognate: { record in
                        onLookupChained(
                            LookupItem(
                                surfaceForm: record.lemma,
                                lemma: record.lemma,
                                preferProperNoun: false
                            )
                        )
                    },
                    onOpenInRootLibrary: { allomorphId in
                        if let articleId = sourceArticleId, let focusIdx = sourceFocusIndex {
                            appState.jumpFromArticleToRootLibrary(
                                allomorphId: allomorphId,
                                articleId: articleId,
                                focusIndex: focusIdx,
                                lookupLemma: result.lemma
                            )
                        } else {
                            appState.openRootLibrary(allomorphId: allomorphId, highlightLemma: result.lemma)
                        }
                    },
                    onOpenAffixInMorphemeLibrary: { affixId in
                        if let articleId = sourceArticleId, let focusIdx = sourceFocusIndex {
                            appState.jumpFromArticleToAffix(
                                affixId: affixId,
                                articleId: articleId,
                                focusIndex: focusIdx,
                                lookupLemma: result.lemma
                            )
                        } else {
                            appState.openAffixDetail(affixId: affixId)
                        }
                    }
                )
                .padding(.bottom, s.pt(14))
            }

            if isTwoColumn && hasRightColumnContent {
                HStack(alignment: .top, spacing: s.pt(22)) {
                    leftColumn
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(width: 1)

                    rightColumn
                        .frame(width: min(s.pt(360), max(s.pt(250), availableWidth * 0.38)), alignment: .leading)
                }
            } else {
                VStack(alignment: .leading, spacing: s.pt(16)) {
                    leftColumn
                    if hasRightColumnContent {
                        Divider()
                            .overlay(palette.borderHairline)
                        rightColumn
                    }
                }
            }
        }
        .padding(.horizontal, s.pt(22))
        .padding(.vertical, s.pt(18))
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(12)))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(12))
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .onAppear {
            syncLocalState(resetDisclosures: true)
            appState.loadWordRootDrawer(
                forLemma: result.lemma,
                in: .readerLookup,
                isProperNoun: result.showingProperNoun
            )
        }
        .onChange(of: result.lemma) { _, newLemma in
            syncLocalState(resetDisclosures: true)
            appState.loadWordRootDrawer(
                forLemma: newLemma,
                in: .readerLookup,
                isProperNoun: result.showingProperNoun
            )
        }
        .onChange(of: result.showingProperNoun) { _, isProper in
            syncLocalState(resetDisclosures: true)
            appState.loadWordRootDrawer(
                forLemma: result.lemma,
                in: .readerLookup,
                isProperNoun: isProper
            )
        }
        .onChange(of: appState.dataRevision) { _, _ in
            appState.refreshWordRootDrawer(in: .readerLookup)
        }
        .onDisappear {
            appState.resetWordRootDrawer(in: .readerLookup)
        }
        .onChange(of: result.properNounEntry?.properNote) { _, newValue in
            if let newValue, newValue != properNoteDraft {
                properNoteDraft = newValue
            }
        }
    }

    private var shouldShowWordRootDrawer: Bool {
        !result.showingProperNoun
            && selectionMode != .coreference
            && appState.readerWordRootDrawer.isVisible
    }

    private func syncLocalState(resetDisclosures: Bool) {
        properNoteDraft = result.properNounEntry?.properNote ?? ""
        noteSavedFeedback = false
        if cramFourWayActiveLemma != result.lemma {
            cramFourWayActiveLemma = nil
        }
        if resetDisclosures {
            showInflections = true
            showRelatedWords = true
        }
    }

    // MARK: - Multi-Word Phrase Controls (#14)

    private var showPhraseCapsuleSwitch: Bool {
        history.entries.count <= 1
            && !result.showingProperNoun
            && selectionMode != .coreference
            && matchedPhrase != nil
            && onSwitchSelectionMode != nil
    }

    private var showPhraseSelectionBar: Bool {
        showPhraseCapsuleSwitch
            || phraseToggleTitle != nil
            || (selectionMode == .word && !result.showingProperNoun && (canExpandLeft || canExpandRight))
    }

    private var phraseSelectionBar: some View {
        HStack(spacing: s.pt(8)) {
            if showPhraseCapsuleSwitch, let phrase = matchedPhrase, let onSwitchSelectionMode {
                let wordLabel = clickedWordText?.isEmpty == false ? clickedWordText! : result.surfaceForm
                HStack(spacing: s.pt(3)) {
                    Button {
                        onSwitchSelectionMode(.phrase)
                    } label: {
                        Text("片語：\(phrase.displayForm)")
                            .font(s.font(12.5, weight: selectionMode == .phrase ? .semibold : .medium))
                            .foregroundStyle(selectionMode == .phrase ? palette.phraseInk : palette.inkSecondary)
                            .lineLimit(1)
                            .padding(.horizontal, s.pt(11))
                            .padding(.vertical, s.pt(4))
                            .background(
                                selectionMode == .phrase ? palette.phraseBg : Color.clear,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        onSwitchSelectionMode(.word)
                    } label: {
                        Text("單字：\(wordLabel)")
                            .font(s.font(12.5, weight: selectionMode == .word ? .semibold : .medium))
                            .foregroundStyle(selectionMode == .word ? palette.accent : palette.inkSecondary)
                            .lineLimit(1)
                            .padding(.horizontal, s.pt(11))
                            .padding(.vertical, s.pt(4))
                            .background(
                                selectionMode == .word ? palette.accentSoft : Color.clear,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(s.pt(3))
                .background(palette.bgSurface, in: Capsule())
                .overlay(Capsule().stroke(palette.borderHairline, lineWidth: 1))
            } else if let toggleTitle = phraseToggleTitle, let onTogglePhraseDowngrade {
                Button(action: onTogglePhraseDowngrade) {
                    HStack(spacing: s.pt(5)) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(s.icon(11, weight: .semibold))
                        Text(toggleTitle)
                            .font(s.font(12.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, s.pt(10))
                    .padding(.vertical, s.pt(4.5))
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(6)))
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: s.pt(8))

            if selectionMode == .word && !result.showingProperNoun, let onExpandSelection {
                HStack(spacing: s.pt(6)) {
                    Button {
                        onExpandSelection(.left)
                    } label: {
                        Text("← 多包一字")
                            .font(s.font(12, weight: .medium))
                            .foregroundStyle(canExpandLeft ? palette.inkSecondary : palette.inkMuted.opacity(0.45))
                            .padding(.horizontal, s.pt(8))
                            .padding(.vertical, s.pt(4))
                            .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(6)))
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .disabled(!canExpandLeft)

                    Button {
                        onExpandSelection(.right)
                    } label: {
                        Text("多包一字 →")
                            .font(s.font(12, weight: .medium))
                            .foregroundStyle(canExpandRight ? palette.inkSecondary : palette.inkMuted.opacity(0.45))
                            .padding(.horizontal, s.pt(8))
                            .padding(.vertical, s.pt(4))
                            .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(6)))
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .disabled(!canExpandRight)
                }
            }
        }
    }

    // MARK: - Breadcrumb (5-Step Sliding Window)

    private var breadcrumbBar: some View {
        HStack(spacing: s.pt(6)) {
            Button {
                onGoBack()
            } label: {
                HStack(spacing: s.pt(4)) {
                    Image(systemName: "chevron.left")
                        .font(s.icon(11, weight: .semibold))
                    Text("返回")
                        .font(s.font(12.5, weight: .semibold))
                }
                .foregroundStyle(palette.accent)
                .padding(.horizontal, s.pt(7))
                .padding(.vertical, s.pt(3))
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(5)))
            }
            .buttonStyle(.plain)
            .fixedSize()

            if history.trimmed {
                Text("… ›")
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkMuted)
            }

            ForEach(Array(history.entries.enumerated()), id: \.offset) { index, item in
                let isCurrent = index == history.entries.count - 1
                if index > 0 {
                    Text("›")
                        .font(s.font(12))
                        .foregroundStyle(palette.inkMuted)
                }

                if isCurrent {
                    Text(item.surfaceForm)
                        .font(s.font(12.5, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                } else {
                    Button {
                        onSelectHistoryIndex(index)
                    } label: {
                        Text(item.surfaceForm)
                            .font(s.font(12.5))
                            .foregroundStyle(palette.inkMuted)
                            .padding(.horizontal, s.pt(4))
                            .padding(.vertical, s.pt(2))
                            .background(Color.clear, in: RoundedRectangle(cornerRadius: s.pt(4)))
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()

            Text("\(history.entries.count)/\(LookupHistory.capacity)")
                .font(s.font(11.5))
                .foregroundStyle(palette.inkMuted)
                .monospacedDigit()
        }
    }

    // MARK: - Header Row

    @ViewBuilder
    private var headerBar: some View {
        if isCompactHeader {
            VStack(alignment: .leading, spacing: s.pt(10)) {
                HStack(alignment: .top, spacing: s.pt(10)) {
                    headerHeadwordSection
                    Spacer(minLength: s.pt(8))
                    HStack(spacing: s.pt(8)) {
                        moreActionsMenu
                        CloseIconButton(palette: palette, action: onClose)
                            .help("關閉查詞區 (Esc)")
                    }
                }
                headerStatusControl
            }
        } else {
            HStack(alignment: .top, spacing: s.pt(14)) {
                headerHeadwordSection
                Spacer(minLength: s.pt(8))
                HStack(spacing: s.pt(8)) {
                    headerStatusControl
                    moreActionsMenu
                    CloseIconButton(palette: palette, action: onClose)
                        .help("關閉查詞區 (Esc)")
                }
            }
        }
    }

    private var headerHeadwordSection: some View {
        VStack(alignment: .leading, spacing: s.pt(4)) {
            HStack(alignment: .center, spacing: s.pt(8)) {
                Text(headwordText)
                    .font(s.font(22, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                if let ipa = result.dictionaryEntry?.ipa, !ipa.isEmpty {
                    Text(ipa)
                        .font(s.font(13.5))
                        .foregroundStyle(palette.inkMuted)
                }

                Button {
                    appState.toggleSpeak(headwordText)
                } label: {
                    let isPlayingThis = appState.isSpeaking && appState.speakingText == headwordText
                    Image(systemName: isPlayingThis ? "speaker.wave.2.fill" : "speaker.wave.2")
                        .font(s.icon(13.5, weight: .medium))
                        .foregroundStyle(isPlayingThis ? palette.accent : palette.inkMuted)
                        .frame(width: s.pt(28), height: s.pt(28))
                        .background(
                            isPlayingThis ? palette.accentSoft : palette.bgHover,
                            in: RoundedRectangle(cornerRadius: s.pt(7))
                        )
                }
                .buttonStyle(.plain)
                .help("朗讀單字發音")
            }

            // Inflection / Extended / Ignored badges
            HStack(spacing: s.pt(8)) {
                if let inflection = result.inflectionLabel,
                   !inflection.isEmpty,
                   result.surfaceForm.lowercased() != result.lemma.lowercased() {
                    Text("來自 \(result.surfaceForm) · \(inflection)")
                        .font(s.font(12, weight: .medium))
                        .foregroundStyle(palette.inkSecondary)
                        .padding(.horizontal, s.pt(8))
                        .padding(.vertical, s.pt(2.5))
                        .background(palette.bgSidebar, in: Capsule())
                }

                if !result.showingProperNoun,
                   let kind = result.generalEntry?.entryKind,
                   kind.isExtended,
                   let sourceLemma = result.extendedSourceLemma,
                   !sourceLemma.isEmpty {
                    let dotColor = (kind == .posFamily) ? palette.hlPosFamilyDot : palette.hlRelatedDot
                    let kindTitle = (kind == .posFamily) ? "其他詞性" : "關聯字"
                    HStack(spacing: s.pt(4)) {
                        Circle()
                            .fill(dotColor)
                            .frame(width: s.pt(6), height: s.pt(6))
                        Text("\(kindTitle) · 來自 \(sourceLemma)")
                            .font(s.font(12, weight: .medium))
                            .foregroundStyle(dotColor)
                    }
                    .padding(.horizontal, s.pt(8))
                    .padding(.vertical, s.pt(2.5))
                    .background(dotColor.opacity(0.10), in: Capsule())
                }

                if result.isIgnored {
                    Text("已忽略")
                        .font(s.font(12, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .padding(.horizontal, s.pt(8))
                        .padding(.vertical, s.pt(2.5))
                        .background(palette.bgSidebar, in: Capsule())
                }
            }

            if !result.showingProperNoun && !result.inflectionBaseLinks.isEmpty {
                WrappingFlowLayout(horizontalSpacing: s.pt(6), verticalSpacing: s.pt(5)) {
                    ForEach(result.inflectionBaseLinks) { link in
                        Button {
                            onLookupChained(
                                LookupItem(
                                    surfaceForm: link.lemma,
                                    lemma: link.lemma,
                                    preferProperNoun: false
                                )
                            )
                        } label: {
                            HStack(spacing: s.pt(4)) {
                                Text("查看原型 \(link.lemma)")
                                    .font(s.font(12, weight: .semibold))
                                if !link.formLabel.isEmpty {
                                    Text("（\(link.formLabel)）")
                                        .font(s.font(11.5))
                                }
                                if !link.zhBrief.isEmpty {
                                    Text("· \(link.zhBrief)")
                                        .font(s.font(11.5))
                                        .lineLimit(1)
                                }
                                Image(systemName: "arrow.right")
                                    .font(s.icon(10, weight: .semibold))
                            }
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, s.pt(8))
                            .padding(.vertical, s.pt(3))
                            .background(palette.accentSoft, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if canEditCurrentTags {
                VocabTagEditorView(
                    tags: result.currentTags,
                    allTags: appState.vocabTags,
                    palette: palette,
                    compact: true,
                    onAddTag: { tagName in
                        _ = appState.addTag(
                            tagName,
                            toLemma: result.lemma,
                            isProperNoun: result.showingProperNoun
                        )
                        onRefreshLookup(result.showingProperNoun)
                    },
                    onRemoveTag: { tagName in
                        _ = appState.removeTag(
                            tagName,
                            fromLemma: result.lemma,
                            isProperNoun: result.showingProperNoun
                        )
                        onRefreshLookup(result.showingProperNoun)
                    }
                )
                .padding(.top, s.pt(2))
            }
        }
    }

    @ViewBuilder
    private var headerStatusControl: some View {
        if result.showingProperNoun {
            HStack(spacing: s.pt(5)) {
                Circle()
                    .fill(palette.hlProperDot)
                    .frame(width: s.pt(7), height: s.pt(7))
                Text("專有名詞")
                    .font(s.font(12.5, weight: .semibold))
                    .foregroundStyle(palette.hlProperDot)
            }
            .padding(.horizontal, s.pt(10))
            .padding(.vertical, s.pt(6))
            .background(palette.hlProperSurface, in: RoundedRectangle(cornerRadius: s.pt(7)))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(7))
                    .stroke(palette.hlProperBorder, lineWidth: 1)
            )
            .fixedSize()
        } else if result.generalEntry?.entryKind == .cramStaged || (result.generalEntry?.entryKind == .active && cramFourWayActiveLemma == result.lemma) {
            let currentStage: VocabStatusStage = (result.generalEntry?.entryKind == .cramStaged)
                ? .cramStaged
                : VocabStatusStage(familiarity: result.generalEntry?.familiarity ?? .unknown)
            FourWayVocabStatusControl(
                selection: currentStage,
                palette: palette,
                height: 30
            ) { stage in
                cramFourWayActiveLemma = result.lemma
                _ = appState.setVocabStatusStage(
                    lemma: result.lemma,
                    stage: stage,
                    displayForm: result.dictionaryEntry?.lemma ?? result.lemma,
                    origin: currentCollectionOrigin
                )
                onRefreshLookup(false)
            }
        } else if result.generalEntry?.entryKind == .active {
            familiaritySegmentControl(current: result.generalEntry?.familiarity ?? .unknown)
        } else {
            Button {
                collectActiveWord()
            } label: {
                HStack(spacing: s.pt(5)) {
                    Image(systemName: "plus")
                        .font(s.icon(12, weight: .bold))
                    Text("加入單字庫")
                        .font(s.font(13.5, weight: .semibold))
                }
                .foregroundStyle(palette.accentInk)
                .padding(.horizontal, s.pt(12))
                .padding(.vertical, s.pt(7))
                .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(7)))
            }
            .buttonStyle(.plain)
            .fixedSize()
        }
    }

    private var canEditCurrentTags: Bool {
        if result.showingProperNoun {
            return result.properNounEntry != nil
        }
        return result.generalEntry.map { $0.entryKind != .ignored } ?? false
    }

    private func familiaritySegmentControl(current: Familiarity) -> some View {
        FamiliaritySegmentedControl(current: current, palette: palette, compact: true) { level in
            guard level != current else { return }
            setFamiliarity(level)
        }
        .frame(width: s.pt(196))
    }

    private var moreActionsMenu: some View {
        Menu {
            if result.properNounEntry == nil {
                Button("標為專有名詞") {
                    markAsProperNoun()
                }
            } else {
                Button("取消專有名詞") {
                    removeProperNoun()
                }
            }

            if result.isIgnored {
                Button("取消已忽略") {
                    unignoreWord()
                }
            } else {
                Button("標為已忽略") {
                    markAsIgnored()
                }
            }

            if let general = result.generalEntry, general.entryKind != .ignored {
                Divider()
                Button("移出單字庫", role: .destructive) {
                    removeGeneralEntry()
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(s.icon(14, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)
                .frame(width: s.pt(28), height: s.pt(28))
                .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(7)))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("更多操作")
    }

    // MARK: - Left Column (Contextual Sense, Definitions & Chained-Lookup Examples)

    private var offlineQuickGloss: (pos: String, text: String)? {
        guard let dict = result.dictionaryEntry else { return nil }
        if let first = dict.definitions.first(where: { !$0.zh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return (first.pos, first.zh)
        }
        if !dict.zhBrief.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (dict.primaryPos, dict.zhBrief)
        }
        return nil
    }

    @ViewBuilder
    private var coreferenceBlock: some View {
        if selectionMode == .coreference && (isCoreferenceLoading || coreferenceResolution != nil) {
            VStack(alignment: .leading, spacing: s.pt(8)) {
                HStack(spacing: s.pt(6)) {
                    if isCoreferenceLoading {
                        ProgressView()
                            .controlSize(.mini)
                        Text("指代釐清中…")
                            .font(s.font(11.5, weight: .semibold))
                            .foregroundStyle(palette.corefInk)
                    } else if let coref = coreferenceResolution {
                        Text(coref.modelId.isEmpty ? "指代釐清" : "指代釐清 · \(coref.modelId)")
                            .font(s.font(11.5, weight: .semibold))
                            .foregroundStyle(palette.corefInk)
                    }
                }

                if let coref = coreferenceResolution, !isCoreferenceLoading {
                    Text(coref.summaryZh)
                        .font(s.font(14.5, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        onJumpToCoreferenceTarget?()
                    } label: {
                        HStack(spacing: s.pt(5)) {
                            Text("對應原文：「\(coref.targetText)」")
                                .font(s.font(12.5, weight: .medium, design: .serif))
                                .foregroundStyle(palette.corefInk)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(.horizontal, s.pt(10))
                        .padding(.vertical, s.pt(5))
                        .background(palette.corefBg, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                                .stroke(palette.corefBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("捲動定位至先行詞位置")
                }
            }
            .padding(.horizontal, s.pt(13))
            .padding(.vertical, s.pt(10))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                    .stroke(palette.corefBorder.opacity(0.75), lineWidth: 1)
            )
        }
    }

    @ViewBuilder
    private var contextualSenseBlock: some View {
        let effectiveLoading = isContextualSenseLoading || isManualExpandPending
        let showBlock = effectiveLoading || contextualSense != nil || offlineQuickGloss != nil
        if showBlock {
            VStack(alignment: .leading, spacing: s.pt(5)) {
                HStack(spacing: s.pt(8)) {
                    if effectiveLoading {
                        HStack(spacing: s.pt(5)) {
                            ProgressView()
                                .controlSize(.mini)
                            Text(isManualExpandPending ? "當句語境 · 翻譯中…" : "當句語境")
                                .font(s.font(11.5, weight: .semibold))
                                .foregroundStyle(palette.inkMuted)
                        }
                    } else if let sense = contextualSense {
                        Text("當句語境 · \(sense.modelId)")
                            .font(s.font(11.5, weight: .semibold))
                            .foregroundStyle(palette.inkMuted)
                    } else {
                        Text("當句快譯")
                            .font(s.font(11.5, weight: .semibold))
                            .foregroundStyle(palette.inkMuted)
                    }

                    Spacer(minLength: s.pt(6))

                    if !effectiveLoading,
                       contextualSense != nil,
                       let onRetryContextualSense,
                       appState.service.hasEligibleAIModel(for: .lookupAndBackfill) {
                        Button("換個模型重翻", action: onRetryContextualSense)
                            .buttonStyle(.plain)
                            .font(s.font(11.5, weight: .medium))
                            .foregroundStyle(palette.accent)
                    }
                }

                if let sense = contextualSense, !effectiveLoading {
                    HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                        Text(sense.pos)
                            .font(s.font(12.5, weight: .semibold))
                            .foregroundStyle(selectionMode == .phrase ? palette.phraseInk : palette.accent)
                            .frame(minWidth: s.pt(24), alignment: .leading)
                        Text(sense.senseZh)
                            .font(s.font(15, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .transition(.opacity)
                } else if !isManualExpandPending, let quick = offlineQuickGloss {
                    HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                        if !quick.pos.isEmpty {
                            Text(quick.pos)
                                .font(s.font(12.5, weight: .semibold))
                                .foregroundStyle(selectionMode == .phrase ? palette.phraseInk : palette.accent)
                                .frame(minWidth: s.pt(24), alignment: .leading)
                        }
                        Text(quick.text)
                            .font(s.font(14.5, weight: .medium))
                            .foregroundStyle(palette.inkSecondary)
                            .lineLimit(2)
                    }
                } else if effectiveLoading {
                    Text("翻譯中…")
                        .font(s.font(13.5))
                        .foregroundStyle(palette.inkMuted)
                }
            }
            .padding(.horizontal, s.pt(12))
            .padding(.vertical, s.pt(9))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .animation(.easeInOut(duration: 0.2), value: contextualSense?.id)
        }
    }

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: s.pt(12)) {
            if result.showingProperNoun {
                properNounFramelessEditor
            } else if selectionMode == .coreference && (isCoreferenceLoading || coreferenceResolution != nil) {
                coreferenceBlock
            } else {
                contextualSenseBlock

                if let dict = result.dictionaryEntry, !dict.definitions.isEmpty {
                    CollapsibleDefinitionsView(
                        definitions: dict.definitions,
                        source: dict.source,
                        showEnglishDefinitions: appState.preferences.showEnglishDefinitions,
                        zhFontSize: 14.5,
                        zhFontWeight: .medium,
                        rowSpacing: 7,
                        palette: palette
                    )
                    .id(result.lemma)
                } else if isFallbackLoading {
                    HStack(spacing: s.pt(8)) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在補齊詞條釋義…")
                            .font(s.font(13.5))
                            .foregroundStyle(palette.inkMuted)
                    }
                } else if result.compoundComponents.isEmpty {
                    Text("離線詞典與系統備援皆尚未收錄此詞條，仍可加入單字庫或標記為專有名詞。")
                        .font(s.font(13.5))
                        .foregroundStyle(palette.inkMuted)
                }

                if let proper = result.properNounEntry {
                    linkedProperDefinitionRow(proper)
                }
            }

            if let presenter = appState.systemDictionarySheetPresenter,
               result.dictionaryEntry == nil || !(result.dictionaryEntry?.hasChineseGloss ?? false) {
                Button {
                    presenter.presentSystemDictionary(for: headwordText)
                } label: {
                    Label("開啟系統字典", systemImage: "book.closed")
                        .font(s.font(12.5, weight: .medium))
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, s.pt(10))
                        .padding(.vertical, s.pt(5))
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(6)))
                }
                .buttonStyle(.plain)
            }

            if isFallbackLoading && result.dictionaryEntry != nil {
                HStack(spacing: s.pt(6)) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("正在透過系統離線翻譯補齊中文…")
                        .font(s.font(12))
                        .foregroundStyle(palette.inkMuted)
                }
            } else if let notice = fallbackNotice, !notice.isEmpty {
                HStack(spacing: s.pt(6)) {
                    Image(systemName: "info.circle")
                        .font(s.icon(11.5, weight: .regular))
                        .foregroundStyle(palette.inkMuted)
                    Text(notice)
                        .font(s.font(12))
                        .foregroundStyle(palette.inkMuted)
                }
            }

            if !result.compoundComponents.isEmpty {
                VStack(alignment: .leading, spacing: s.pt(8)) {
                    Text("連字號複合詞拆解（點擊可查看各詞條詳情）")
                        .font(s.font(12.5, weight: .semibold))
                        .foregroundStyle(palette.inkSecondary)

                    VStack(alignment: .leading, spacing: s.pt(6)) {
                        ForEach(Array(result.compoundComponents.enumerated()), id: \.offset) { _, comp in
                            Button {
                                onLookupChained(
                                    LookupItem(
                                        surfaceForm: comp.surfacePart,
                                        lemma: comp.lemma,
                                        preferProperNoun: false
                                    )
                                )
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                                    Text(comp.surfacePart)
                                        .font(s.font(14, weight: .semibold))
                                        .foregroundStyle(palette.inkPrimary)

                                    if comp.surfacePart.lowercased() != comp.lemma.lowercased() {
                                        Text("→ \(comp.lemma)")
                                            .font(s.font(12))
                                            .foregroundStyle(palette.inkMuted)
                                    }

                                    if !comp.primaryPos.isEmpty {
                                        Text(comp.primaryPos)
                                            .font(s.font(11.5, weight: .semibold))
                                            .foregroundStyle(palette.accent)
                                    }

                                    let gloss = !comp.zhBrief.isEmpty ? comp.zhBrief : comp.enBrief
                                    if !gloss.isEmpty {
                                        Text(gloss)
                                            .font(s.font(13.5))
                                            .foregroundStyle(palette.inkSecondary)
                                            .lineLimit(1)
                                    } else {
                                        Text("未收錄")
                                            .font(s.font(12.5))
                                            .foregroundStyle(palette.inkMuted)
                                    }

                                    Spacer(minLength: s.pt(4))

                                    Image(systemName: "chevron.right")
                                        .font(s.icon(11, weight: .semibold))
                                        .foregroundStyle(palette.inkMuted)
                                }
                                .padding(.horizontal, s.pt(10))
                                .padding(.vertical, s.pt(7))
                                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(7)))
                                .overlay(
                                    RoundedRectangle(cornerRadius: s.pt(7))
                                        .stroke(palette.borderHairline, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if !result.showingProperNoun, let examples = result.dictionaryEntry?.examples, !examples.isEmpty {
                VStack(alignment: .leading, spacing: s.pt(9)) {
                    let inflections = result.dictionaryEntry?.inflections.map(\.form) ?? []
                    let defs = result.dictionaryEntry?.definitions ?? []
                    let brief = result.dictionaryEntry?.zhBrief ?? ""
                    ForEach(Array(examples.enumerated()), id: \.offset) { _, example in
                        let exampleTokens = appState.service.tokenize(example.en)
                        let accentIds = ExampleHighlightHelper.matchedEnglishTokenIds(
                            tokens: exampleTokens,
                            lemma: result.lemma,
                            surfaceForms: [result.surfaceForm, headwordText],
                            inflections: inflections,
                            resolveLemma: { appState.service.resolveLemma(for: $0).lemma }
                        )
                        VStack(alignment: .leading, spacing: s.pt(3)) {
                            InteractiveSentenceTokensView(
                                text: example.en,
                                tokens: exampleTokens,
                                highlightStyles: [:],
                                selectedTokenIds: [],
                                accentHighlightTokenIds: accentIds,
                                fontSize: 14,
                                fontWeight: .regular,
                                isSerif: false,
                                isFocused: true,
                                palette: palette,
                                onTapWord: { token in
                                    let (lemma, _) = appState.service.resolveLemma(for: token.text)
                                    onLookupChained(
                                        LookupItem(
                                            surfaceForm: token.text,
                                            lemma: lemma.isEmpty ? token.text.lowercased() : lemma,
                                            preferProperNoun: false
                                        )
                                    )
                                }
                            )

                            ExampleTranslationSubtextView(
                                example: example,
                                presentation: exampleTranslation,
                                definitions: defs,
                                zhBrief: brief,
                                palette: palette
                            )
                        }
                        .padding(.leading, s.pt(11))
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(palette.borderStrong)
                                .frame(width: s.pt(2))
                        }
                    }

                    ExampleTranslationErrorBanner(
                        presentation: exampleTranslation,
                        palette: palette
                    )
                }
                .padding(.top, s.pt(2))
            }
        }
    }

    // MARK: - Frameless Proper Noun Inline Editor & Linked Proper Row (#63)

    private func linkedProperDefinitionRow(_ proper: VocabEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
            Text("專")
                .font(s.font(12.5, weight: .semibold))
                .foregroundStyle(palette.hlProperDot)
                .frame(minWidth: s.pt(24), alignment: .leading)
            Text(proper.properNote.isEmpty ? "專有名詞（尚未填寫筆記）" : proper.properNote)
                .font(s.font(14.5, weight: .medium))
                .foregroundStyle(palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var properNounFramelessEditor: some View {
        VStack(alignment: .leading, spacing: s.pt(6)) {
            HStack(spacing: s.pt(6)) {
                Text("釋義")
                    .font(s.font(12.5, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
                Spacer()
                if noteSavedFeedback {
                    Text("已儲存")
                        .font(s.font(11.5, weight: .medium))
                        .foregroundStyle(palette.hlMasteredInk)
                }
            }

            TextField("輸入專有名詞解釋…", text: $properNoteDraft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...6)
                .font(s.font(14.5))
                .foregroundStyle(palette.inkPrimary)
                .onChange(of: properNoteDraft) { _, newValue in
                    scheduleProperNoteAutoSave(newValue)
                }
                .onSubmit {
                    saveProperNote()
                }
        }
    }

    private func scheduleProperNoteAutoSave(_ newValue: String) {
        let currentSaved = result.properNounEntry?.properNote ?? ""
        guard newValue != currentSaved else { return }
        properNoteSaveTask?.cancel()
        properNoteSaveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            saveProperNote()
        }
    }

    // MARK: - Right Column (Counterpart, Collapsible Inflections & Related Words)

    private var rightColumn: some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            if let counterpart = result.counterpartInfo {
                counterpartButton(counterpart)
            }

            if !result.showingProperNoun, let inflections = result.dictionaryEntry?.inflections, !inflections.isEmpty {
                collapsibleSection(
                    title: "詞形變化",
                    count: inflections.count,
                    isExpanded: $showInflections
                ) {
                    WrappingFlowLayout(horizontalSpacing: s.pt(8), verticalSpacing: s.pt(6)) {
                        ForEach(Array(inflections.enumerated()), id: \.offset) { _, infl in
                            HStack(spacing: s.pt(4)) {
                                Text(infl.label)
                                    .font(s.font(12))
                                    .foregroundStyle(palette.inkMuted)
                                Text(infl.form)
                                    .font(s.font(12.5, weight: .semibold))
                                    .foregroundStyle(palette.inkPrimary)
                            }
                            .padding(.horizontal, s.pt(8))
                            .padding(.vertical, s.pt(4))
                            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(6)))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(6))
                                    .stroke(palette.borderHairline, lineWidth: 1)
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, s.pt(6))
                }
            }

            if !result.showingProperNoun, let groups = result.dictionaryEntry?.relatedGroups, !groups.isEmpty {
                collapsibleSection(
                    title: "關聯字",
                    count: groups.totalCount,
                    isExpanded: $showRelatedWords
                ) {
                    VStack(alignment: .leading, spacing: s.pt(10)) {
                        if !groups.properCounterparts.isEmpty {
                            relatedGroupBlock(title: "專有名詞／一般詞條對照", items: groups.properCounterparts)
                        }
                        if !groups.posFamily.isEmpty {
                            relatedGroupBlock(title: "其他詞性", items: groups.posFamily)
                        }
                        if !groups.synonyms.isEmpty {
                            relatedGroupBlock(title: "語意相近", items: groups.synonyms)
                        }
                        if !groups.confusables.isEmpty {
                            relatedGroupBlock(title: "形似字", items: groups.confusables)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, s.pt(6))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func counterpartButton(_ counterpart: RelatedWordItem) -> some View {
        let labelPrefix = counterpart.isProperNoun ? "查看專有名詞：" : "查看一般詞條："
        return Button {
            onLookupChained(
                LookupItem(
                    surfaceForm: counterpart.english,
                    lemma: counterpart.lemma,
                    preferProperNoun: counterpart.isProperNoun
                )
            )
        } label: {
            HStack(spacing: s.pt(8)) {
                VStack(alignment: .leading, spacing: s.pt(2)) {
                    Text("\(labelPrefix)\(counterpart.english)")
                        .font(s.font(13, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                    if !counterpart.zhBrief.isEmpty {
                        Text(counterpart.zhBrief)
                            .font(s.font(12))
                            .foregroundStyle(palette.inkMuted)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Text("前往 →")
                    .font(s.font(12, weight: .semibold))
                    .foregroundStyle(palette.accent)
            }
            .padding(.horizontal, s.pt(11))
            .padding(.vertical, s.pt(8))
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8)))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(8))
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func collapsibleSection<Content: View>(
        title: String,
        count: Int,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        DisclosureGroup(isExpanded: isExpanded) {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            HStack(spacing: s.pt(6)) {
                Text(title)
                    .font(s.font(13, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
                Text("(\(count))")
                    .font(s.font(12))
                    .foregroundStyle(palette.inkMuted)
                    .monospacedDigit()
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tint(palette.inkMuted)
        .padding(.vertical, s.pt(4))
    }

    private func relatedGroupBlock(title: String, items: [RelatedWordItem]) -> some View {
        VStack(alignment: .leading, spacing: s.pt(6)) {
            Text(title)
                .font(s.font(12, weight: .medium))
                .foregroundStyle(palette.inkMuted)

            WrappingFlowLayout(horizontalSpacing: s.pt(7), verticalSpacing: s.pt(7)) {
                ForEach(items) { item in
                    Button {
                        onLookupChained(
                            LookupItem(
                                surfaceForm: item.english,
                                lemma: item.lemma,
                                preferProperNoun: item.isProperNoun
                            )
                        )
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: s.pt(5)) {
                            Text(item.english)
                                .font(s.font(13, weight: .semibold))
                                .foregroundStyle(palette.inkPrimary)
                            if !item.zhBrief.isEmpty {
                                Text(item.zhBrief)
                                    .font(s.font(12.5))
                                    .foregroundStyle(palette.inkSecondary)
                            }
                            if !item.pos.isEmpty {
                                Text(item.pos)
                                    .font(s.font(12, weight: .medium))
                                    .foregroundStyle(palette.accent)
                            }
                        }
                        .accessibilityLabel(item.formattedDisplay)
                        .padding(.horizontal, s.pt(9))
                        .padding(.vertical, s.pt(5))
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(7)))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(7))
                                .stroke(palette.borderHairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Actions

    private var currentCollectionOrigin: VocabOrigin {
        if history.entries.count <= 1, let artId = sourceArticleId, let focusIdx = sourceFocusIndex {
            return .article(articleId: artId, focusIndex: focusIdx)
        }
        return .manual
    }

    private func performLookupMutation(
        preferProperNoun: Bool,
        successNotice: (badge: SidebarNoticeBadgeKind, title: String, description: String)? = nil,
        errorTitle: String,
        errorDescription: String = "無法完成此操作，請稍後再試。",
        action: () throws -> Void
    ) {
        do {
            try action()
            appState.reloadVocabState()
            onRefreshLookup(preferProperNoun)
            if let successNotice {
                appState.showSidebarToast(
                    badge: successNotice.badge,
                    title: successNotice.title,
                    description: successNotice.description,
                    duration: .short
                )
            }
        } catch {
            appState.showSidebarToast(
                badge: .error,
                title: errorTitle,
                description: errorDescription,
                duration: .long
            )
        }
    }

    private func collectActiveWord() {
        let display = result.dictionaryEntry?.lemma ?? result.lemma
        performLookupMutation(
            preferProperNoun: false,
            successNotice: (.success, "已加入單字庫", "已將「\(display)」加入單字庫。"),
            errorTitle: "加入單字庫失敗"
        ) {
            try appState.service.collectActiveWord(lemma: result.lemma, displayForm: display, origin: currentCollectionOrigin)
        }
    }

    private func setFamiliarity(_ familiarity: Familiarity) {
        performLookupMutation(
            preferProperNoun: false,
            errorTitle: "更新熟悉度失敗",
            errorDescription: "無法寫入詞條熟悉度，請稍後再試。"
        ) {
            try appState.service.setFamiliarity(lemma: result.lemma, familiarity: familiarity, origin: currentCollectionOrigin)
        }
    }

    private func markAsProperNoun() {
        let display = result.surfaceForm.isEmpty ? result.lemma : result.surfaceForm
        performLookupMutation(
            preferProperNoun: true,
            successNotice: (.info, "已標記專有名詞", "已將「\(display)」標記為專有名詞。"),
            errorTitle: "標記專有名詞失敗"
        ) {
            try appState.service.markAsProperNoun(lemma: result.lemma, displayForm: display, origin: currentCollectionOrigin)
        }
    }

    private func removeProperNoun() {
        let display = result.surfaceForm.isEmpty ? result.lemma : result.surfaceForm
        performLookupMutation(
            preferProperNoun: false,
            successNotice: (.info, "已取消專有名詞", "已取消「\(display)」的專有名詞標記。"),
            errorTitle: "取消專有名詞失敗"
        ) {
            try appState.service.removeProperNoun(lemma: result.lemma)
        }
    }

    private func saveProperNote() {
        performLookupMutation(
            preferProperNoun: true,
            errorTitle: "儲存筆記失敗",
            errorDescription: "無法儲存專有名詞筆記，請稍後再試。"
        ) {
            try appState.service.updateProperNounNote(lemma: result.lemma, note: properNoteDraft)
            noteSavedFeedback = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                noteSavedFeedback = false
            }
        }
    }

    private func markAsIgnored() {
        let display = result.dictionaryEntry?.lemma ?? result.lemma
        performLookupMutation(
            preferProperNoun: false,
            successNotice: (.info, "已標記為已忽略", "已將「\(display)」標記為已忽略。"),
            errorTitle: "標記已忽略失敗"
        ) {
            try appState.service.markAsIgnored(lemma: result.lemma)
        }
    }

    private func unignoreWord() {
        let display = result.dictionaryEntry?.lemma ?? result.lemma
        performLookupMutation(
            preferProperNoun: false,
            successNotice: (.info, "已取消忽略", "已取消忽略「\(display)」。"),
            errorTitle: "取消忽略失敗"
        ) {
            try appState.service.unignore(lemma: result.lemma)
        }
    }

    private func removeGeneralEntry() {
        let display = result.dictionaryEntry?.lemma ?? result.lemma
        performLookupMutation(
            preferProperNoun: false,
            successNotice: (.info, "已移出單字庫", "已將「\(display)」移出單字庫。"),
            errorTitle: "移出單字庫失敗"
        ) {
            try appState.service.removeGeneralEntry(lemma: result.lemma)
        }
    }
}
