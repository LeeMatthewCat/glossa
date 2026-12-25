import AppKit
import SwiftUI
import ReadingCore

extension VocabLibraryView {
    // MARK: - Right Column (Detail Pane)

    var rightColumn: some View {
        VStack(spacing: 0) {
            if let returnEntry = appState.activeCrossPageReturnEntry,
               Self.showsReturnBarInVocab(for: returnEntry) {
                CrossPageReturnBarView(entry: returnEntry, palette: palette) {
                    _ = appState.popCrossPageReturn()
                }
            }

            GeometryReader { geo in
                if let detail {
                    let isWide = geo.size.width >= 620
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            detailHeader(detail)

                            if !detail.isProperNoun && appState.vocabWordRootDrawer.isVisible {
                                WordRootDrawerView(
                                    appState: appState,
                                    slot: .vocabDetail,
                                    hostStyle: .vocabDetail,
                                    onSelectSavedCognate: { item in
                                        jumpToSavedCognate(item)
                                    },
                                    onSelectDictCognate: { record in
                                        appState.startSingleWordQuickPreview(lemma: record.lemma)
                                    },
                                    onOpenInRootLibrary: { allomorphId in
                                        appState.jumpFromVocabToRootLibrary(
                                            allomorphId: allomorphId,
                                            sourceLemma: detail.lemma,
                                            isProperNoun: detail.isProperNoun,
                                            vocabSnapshot: currentReturnSnapshot
                                        )
                                    },
                                    onOpenAffixInMorphemeLibrary: { affixId in
                                        appState.jumpFromVocabToAffix(
                                            affixId: affixId,
                                            sourceLemma: detail.lemma,
                                            isProperNoun: detail.isProperNoun,
                                            vocabSnapshot: currentReturnSnapshot
                                        )
                                    }
                                )
                                .padding(.top, 12)
                            }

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
                    performMutation(
                        badge: .info,
                        title: "已取消專有名詞",
                        description: "已取消「\(detail.displayForm)」的專有名詞標記。"
                    ) {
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
                    performMutation(
                        badge: .info,
                        title: "已標記專有名詞",
                        description: "已將「\(properDisplay)」標記為專有名詞。"
                    ) {
                        try appState.service.markAsProperNoun(lemma: detail.lemma, displayForm: properDisplay)
                        selectedTarget = VocabTarget(lemma: detail.lemma, isProperNoun: true)
                    }
                }
            }

            Divider()

            if detail.entry?.entryKind == .ignored {
                Button("取消已忽略") {
                    performMutation(
                        badge: .info,
                        title: "已取消忽略",
                        description: "已取消忽略「\(detail.displayForm)」。"
                    ) {
                        try appState.service.unignore(lemma: detail.lemma)
                    }
                }
            } else {
                Button("標為已忽略") {
                    performMutation(
                        badge: .info,
                        title: "已標記為已忽略",
                        description: "已將「\(detail.displayForm)」標記為已忽略。"
                    ) {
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
                    performMutation(
                        badge: .info,
                        title: "已移出單字庫",
                        description: "已將「\(detail.displayForm)」移出單字庫。"
                    ) {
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
            if let entry = detail.entry {
                originInlineBadge(entry: entry, originArticleTitle: detail.originArticleTitle)
                    .padding(.top, 4)
            }
        } else if let entry = detail.entry {
            switch entry.entryKind {
            case .active:
                WrappingFlowLayout(horizontalSpacing: 12, verticalSpacing: 8) {
                    if cramFourWayLemmasInView.contains(detail.lemma) {
                        FourWayVocabStatusControl(
                            selection: VocabStatusStage(familiarity: entry.familiarity ?? .unknown),
                            palette: palette,
                            height: Self.headerControlHeight
                        ) { stage in
                            _ = appState.setVocabStatusStage(lemma: detail.lemma, stage: stage)
                        }
                    } else {
                        familiaritySegmentedControl(lemma: detail.lemma, current: entry.familiarity ?? .unknown)
                    }
                    originInlineBadge(entry: entry, originArticleTitle: detail.originArticleTitle)
                }
                .padding(.top, 4)

            case .cramStaged:
                WrappingFlowLayout(horizontalSpacing: 12, verticalSpacing: 8) {
                    FourWayVocabStatusControl(
                        selection: .cramStaged,
                        palette: palette,
                        height: Self.headerControlHeight
                    ) { stage in
                        cramFourWayLemmasInView.insert(detail.lemma)
                        _ = appState.setVocabStatusStage(lemma: detail.lemma, stage: stage)
                    }
                    originInlineBadge(entry: entry, originArticleTitle: detail.originArticleTitle)
                }
                .padding(.top, 4)

            case .posFamily, .related:
                WrappingFlowLayout(horizontalSpacing: 12, verticalSpacing: 8) {
                    addToVocabHeaderButton(detail)
                    originInlineBadge(entry: entry, originArticleTitle: detail.originArticleTitle)
                }
                .padding(.top, 4)

            case .properNoun:
                originInlineBadge(entry: entry, originArticleTitle: detail.originArticleTitle)
                    .padding(.top, 4)

            case .ignored:
                HStack(spacing: 10) {
                    Text("此詞條已標為忽略")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkMuted)
                    Button("取消忽略") {
                        performMutation(
                            badge: .info,
                            title: "已取消忽略",
                            description: "已取消忽略「\(detail.displayForm)」。"
                        ) {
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
            performMutation(
                badge: .success,
                title: "已加入單字庫",
                description: "已將「\(detail.displayForm)」加入單字庫。"
            ) {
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
        FamiliaritySegmentedControl(current: current, palette: palette) { level in
            guard level != current else { return }
            performMutation(
                badge: .success,
                title: "熟悉度已更新",
                description: "已將「\(lemma)」設為「\(level.displayTitle)」。"
            ) {
                try appState.service.setFamiliarity(lemma: lemma, familiarity: level)
            }
        }
        .frame(width: 216)
    }

    // MARK: - Detail Body: Left Column (Definitions/Inflections -> Examples -> Source Sentences)

    private func leftDetailColumn(_ detail: VocabDetail) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            if detail.isProperNoun {
                properNounDefinitionsSection(detail)
                sectionDivider
                sourceSentencesSection(detail)
            } else {
                definitionsSection(detail)
                sectionDivider
                examplesSection(detail)
                sectionDivider
                sourceSentencesSection(detail)
            }
        }
    }

    /// Calm editorial frameless inline editor for proper noun explanations under「釋義」(no blue box, no repeated `專`).
    private func properNounDefinitionsSection(_ detail: VocabDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("釋義")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)

                Spacer()

                switch noteSaveState {
                case .idle:
                    EmptyView()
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

            TextField("輸入專有名詞解釋…", text: $properNoteDraft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...8)
                .font(.system(size: 15))
                .foregroundStyle(palette.inkPrimary)
                .onChange(of: properNoteDraft) { _, newValue in
                    scheduleProperNoteSave(lemma: detail.lemma, newNote: newValue)
                }
                .onSubmit {
                    saveProperNoteImmediately(lemma: detail.lemma, note: properNoteDraft)
                }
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
                    Text("正在補齊詞條釋義…")
                        .font(.system(size: 13.5))
                        .foregroundStyle(palette.inkMuted)
                }
            } else {
                Text("離線詞典與系統備援皆尚未收錄此詞條，仍可點擊上方加入單字庫或標記為專有名詞。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.inkMuted)
            }

            if let linkedProper = detail.linkedProperNoun {
                linkedProperNounDefinitionRow(linkedProper)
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

                    WrappingFlowLayout(horizontalSpacing: 7, verticalSpacing: 7) {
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

    private func linkedProperNounDefinitionRow(_ proper: VocabEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("專")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(palette.hlProperDot)
                .frame(minWidth: 24, alignment: .leading)
            Text(proper.properNote.isEmpty ? "專有名詞（尚未填寫筆記）" : proper.properNote)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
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

                            SpeakerToggleButton(
                                isActive: appState.isSpeaking && appState.speakingText == example.en,
                                palette: palette,
                                iconSize: 12,
                                buttonSize: 26,
                                cornerRadius: 6,
                                helpText: "朗讀例句"
                            ) {
                                appState.toggleSpeak(example.en)
                            }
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

    private static func showsReturnBarInVocab(for entry: CrossPageReturnEntry) -> Bool {
        switch entry {
        case .rootLibrary, .affixDetail:
            return true
        case .vocab, .article:
            return false
        }
    }

    @ViewBuilder
    private func originInlineBadge(entry: VocabEntry, originArticleTitle: String?) -> some View {
        let addedDateLabel = Self.addedDateFormatter.string(from: entry.createdAt)
        let resolvedMorphemeOrigin: (displaySpelling: String, target: MorphemeOriginRef)? = (entry.originKind == .root)
            ? appState.service.resolveMorphemeOrigin(entry.originSourceLemma)
            : nil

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
            case .root:
                return resolvedMorphemeOrigin.map { "\($0.displaySpelling) ↗" }
            }
        }()

        let pillContent = HStack(spacing: 6) {
            Text("出處")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.inkMuted)
                .fixedSize()
            Text(entry.originKind.displayTitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(entry.originKind == .root ? palette.accent : palette.inkPrimary)
                .fixedSize()
            if let detailText, !detailText.isEmpty {
                Text("·")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize()
                Text(detailText)
                    .font(.system(size: 13, weight: entry.originKind == .root ? .semibold : .regular))
                    .foregroundStyle(entry.originKind == .root ? palette.accent : palette.inkSecondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: Self.headerControlHeight)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(entry.originKind == .root ? palette.rootBorder : palette.borderHairline, lineWidth: 1)
        )
        .help("加入日期：\(addedDateLabel)")

        if let target = resolvedMorphemeOrigin?.target {
            Button {
                switch target {
                case .root(let allomorphId):
                    appState.jumpFromVocabToRootLibrary(
                        allomorphId: allomorphId,
                        sourceLemma: entry.lemma,
                        isProperNoun: entry.isProperNoun,
                        vocabSnapshot: currentReturnSnapshot
                    )
                case .affix(_, let affixId):
                    appState.jumpFromVocabToAffix(
                        affixId: affixId,
                        sourceLemma: entry.lemma,
                        isProperNoun: entry.isProperNoun,
                        vocabSnapshot: currentReturnSnapshot
                    )
                }
            } label: {
                pillContent
            }
            .buttonStyle(.plain)
            .pointingHandHover()
        } else {
            pillContent
        }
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
        VocabSourceSentenceCardView(
            appState: appState,
            match: match,
            isOriginSentence: isOriginSentence,
            palette: palette
        )
    }

    private func highlightedSourceSentence(_ match: SourceSentenceMatch) -> AttributedString {
        ExampleHighlightRenderer.sourceSentenceAttributedString(
            match,
            tokenize: { appState.service.tokenize($0) },
            palette: palette
        )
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

            WrappingFlowLayout(horizontalSpacing: 7, verticalSpacing: 7) {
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
                if item.isProperNoun {
                    Circle()
                        .fill(palette.hlProperDot)
                        .frame(width: 7, height: 7)
                        .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + 1 }
                } else if let kind = item.userEntryKind, kind != .ignored {
                    statusDot(entryKind: kind, familiarity: item.familiarity)
                        .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + 1 }
                }

                // Exact "英文 中文 詞性" format matching item.formattedDisplay
                Text(item.english)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)

                if item.isProperNoun {
                    Text("專有名詞")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)
                } else {
                    if !item.zhBrief.isEmpty {
                        Text(item.zhBrief)
                            .font(.system(size: 13))
                            .foregroundStyle(palette.inkSecondary)
                    }

                    if !item.pos.isEmpty {
                        Text(item.pos)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.accent)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(palette.bgSurfaceSoft)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.formattedDisplay)
    }
}

private struct VocabSourceSentenceCardView: View {
    let appState: AppState
    let match: SourceSentenceMatch
    let isOriginSentence: Bool
    let palette: ThemePalette

    @State private var isHovered: Bool = false

    var body: some View {
        let isTitleUnit = match.isTitle || match.focusIndex == 0

        Button {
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

                Text(
                    ExampleHighlightRenderer.sourceSentenceAttributedString(
                        match,
                        tokenize: { appState.service.tokenize($0) },
                        palette: palette
                    )
                )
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
            isHovered = hovering
        }
    }
}
