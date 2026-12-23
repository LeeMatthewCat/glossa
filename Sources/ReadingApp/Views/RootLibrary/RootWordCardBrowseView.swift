import SwiftUI
import ReadingCore

// @elyx .scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootCardBrowseB
// @elyx .scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootCardMorphemeDetail

struct RootWordCardBrowseView: View {
    @Bindable var appState: AppState
    let detail: WordRootDetailSnapshot
    let cardIndex: Int

    private var palette: ThemePalette { appState.palette }
    private var summary: WordRootLibraryItem { detail.summary }
    private var word: WordRootLibraryWordItem? {
        guard detail.words.indices.contains(cardIndex) else { return nil }
        return detail.words[cardIndex]
    }

    var body: some View {
        if let word {
            VStack(spacing: 0) {
                topProgressBar(word: word)

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)

                // Main full-bleed card stage (NO right-side outline or anchor rail)
                HStack(alignment: .center, spacing: 14) {
                    sideNavArrow(systemImage: "arrow.left", enabled: appState.canGoToPreviousRootCard) {
                        appState.goToPreviousRootCard()
                    }

                    wordCardSurface(word: word)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    sideNavArrow(systemImage: "arrow.right", enabled: appState.canGoToNextRootCard) {
                        appState.goToNextRootCard()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)

                bottomFooterBar(word: word)
            }
        }
    }

    // MARK: - Top Bar

    private func topProgressBar(word: WordRootLibraryWordItem) -> some View {
        let progressText: String = {
            if word.isCommon {
                let boundarySuffix = (word.rank == summary.commonWordCount) ? "（已達常用字分界）" : ""
                return "第 \(word.rank) / \(summary.commonWordCount) 個常用字\(boundarySuffix)"
            }
            return "第 \(word.rank) / \(summary.totalWordCount) 字（較不常用字）"
        }()

        let progressRatio: Double = {
            if word.isCommon {
                guard summary.commonWordCount > 0 else { return 1.0 }
                return min(1.0, Double(word.rank) / Double(summary.commonWordCount))
            }
            guard summary.totalWordCount > 0 else { return 1.0 }
            return min(1.0, Double(word.rank) / Double(summary.totalWordCount))
        }()

        return HStack(spacing: 12) {
            Button {
                appState.returnToRootHome()
            } label: {
                Text("← 返回字根主頁：\(summary.surfaceForm)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(palette.bgSurface, in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)

            Spacer(minLength: 12)

            Text(progressText)
                .font(.system(size: 12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(palette.inkPrimary)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(palette.bgSurfaceSoft)
                    Capsule()
                        .fill(palette.accent)
                        .frame(width: max(0, geo.size.width * progressRatio))
                }
            }
            .frame(width: 90, height: 6)

            Text("\(summary.surfaceForm) · \(summary.coreMeaningZh)")
                .font(.system(size: 12.5))
                .foregroundStyle(palette.inkMuted)
                .lineLimit(1)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
        .background(palette.bgCanvas)
    }

    // MARK: - Main Full-Bleed White Card (#rootCardBrowseB & #rootCardMorphemeDetail)

    private func wordCardSurface(word: WordRootLibraryWordItem) -> some View {
        let dictEntry = appState.rootCardDictionaryEntry
        let currentFamiliarity: Familiarity? = {
            guard let entry = word.vocabEntry, entry.entryKind == .active else { return nil }
            return entry.familiarity
        }()

        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Card top row: rank pill + hollow speaker + Vocab Detail link
                    HStack(alignment: .center) {
                        Text(word.isCommon
                             ? "常用字 #\(word.rank) / \(summary.commonWordCount)"
                             : "較不常用字 #\(word.rank) / \(summary.totalWordCount)")
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(word.isCommon ? palette.rootInk : palette.inkSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                word.isCommon ? palette.rootBg : palette.bgSurfaceSoft,
                                in: Capsule()
                            )

                        Spacer()

                        HStack(spacing: 10) {
                            hollowSpeakerButton(
                                text: word.lemma,
                                helpText: "朗讀單字（R）"
                            )

                            if word.isCollectedInVocab {
                                Button {
                                    appState.jumpFromRootLibraryToVocabDetail(lemma: word.lemma)
                                } label: {
                                    Text("單字庫詳情 ↗")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Centered Inline Morpheme Word Blocks + IPA
                    VStack(spacing: 10) {
                        inlineMorphemeWordRow(word: word)

                        if let ipa = dictEntry?.ipa, !ipa.isEmpty {
                            Text(ipa)
                                .font(.system(size: 15))
                                .foregroundStyle(palette.inkMuted)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)

                    // Expanded Morpheme Detail Drawer OR Semantic Breakdown Strip
                    if appState.rootCardMorphemeSelection != .none {
                        inlineMorphemeDetailDrawer
                    } else if let breakdown = word.breakdown {
                        semanticBreakdownStrip(breakdown: breakdown)
                    }

                    // Definitions & Inflections
                    definitionsAndInflectionsSection(word: word, dictEntry: dictEntry)

                    // Examples with hollow speaker buttons
                    if let examples = dictEntry?.examples, !examples.isEmpty {
                        examplesSection(word: word, examples: Array(examples.prefix(2)), dictEntry: dictEntry)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 22)
                .padding(.bottom, 20)
            }

            // Bottom Familiarity 3-Way Control ONLY (no collection status text or shortcut hint bar)
            HStack {
                Spacer()
                FamiliaritySegmentedControl(
                    current: currentFamiliarity,
                    palette: palette
                ) { familiarity in
                    _ = appState.setRootCardFamiliarity(familiarity)
                }
                .frame(width: 286)
                Spacer()
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 24)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)
            }
        }
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(color: palette.cardShadow, radius: 6, x: 0, y: 2)
    }

    // MARK: - Inline Morpheme Tiles (de | ject | ed)

    @ViewBuilder
    private func inlineMorphemeWordRow(word: WordRootLibraryWordItem) -> some View {
        if let breakdown = word.breakdown, !breakdown.isFreeRoot, !breakdown.segments.isEmpty {
            HStack(spacing: 6) {
                ForEach(Array(breakdown.segments.enumerated()), id: \.offset) { _, segment in
                    let isRoot = (segment.kind == .root)
                    let isClickable = isRoot || appState.rootCardClickableAffixIds.contains(segment.morphemeId)
                    let isSelected = isSegmentSelected(segment)
                    let displayLetters = segment.surface.trimmingCharacters(in: CharacterSet(charactersIn: "-"))

                    morphemeWordTile(
                        letters: displayLetters.isEmpty ? segment.surface : displayLetters,
                        meaningZh: segment.meaningZh,
                        isRoot: isRoot,
                        isSelected: isSelected,
                        isClickable: isClickable
                    ) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            appState.selectRootCardMorpheme(segment)
                        }
                    }
                }
            }
        } else {
            let isSelected: Bool = {
                if case .root = appState.rootCardMorphemeSelection { return true }
                return false
            }()
            let gloss = word.breakdown?.primaryRoot.coreMeaningZh ?? summary.coreMeaningZh
            morphemeWordTile(
                letters: word.lemma,
                meaningZh: gloss,
                isRoot: true,
                isSelected: isSelected,
                isClickable: word.breakdown != nil
            ) {
                withAnimation(.easeInOut(duration: 0.18)) {
                    appState.selectRootCardFreeRootDetail()
                }
            }
        }
    }

    private func isSegmentSelected(_ segment: WordMorphemeSegment) -> Bool {
        switch appState.rootCardMorphemeSelection {
        case .none:
            return false
        case .affix(let affixId, let surface):
            return segment.kind != .root && affixId == segment.morphemeId && surface == segment.surface
        case .root(let rootId, let allomorphId, _):
            guard segment.kind == .root else { return false }
            let segAllo = segment.allomorphId ?? allomorphId
            return rootId == segment.morphemeId && allomorphId == segAllo
        }
    }

    @ViewBuilder
    private func morphemeWordTile(
        letters: String,
        meaningZh: String,
        isRoot: Bool,
        isSelected: Bool,
        isClickable: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let bgColor: Color = {
            if isRoot {
                return isSelected ? palette.rootActiveBg : palette.rootBg
            }
            return isSelected ? palette.affixActiveBg : palette.affixBg
        }()
        let textColor: Color = {
            if isRoot {
                return isSelected ? palette.rootActiveInk : palette.rootInk
            }
            return isSelected ? palette.affixActiveInk : palette.affixInk
        }()
        let underlineColor: Color = isRoot ? palette.rootActiveBg : palette.affixActiveBg

        let tile = VStack(spacing: 3) {
            Text(letters)
                .font(.custom("Georgia", size: 32).weight(.bold))
                .foregroundStyle(textColor)
                .lineLimit(1)

            if !meaningZh.isEmpty {
                Text(meaningZh)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isSelected ? textColor.opacity(0.92) : textColor.opacity(0.85))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(bgColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(alignment: .bottom) {
            if !isSelected {
                Rectangle()
                    .fill(underlineColor)
                    .frame(height: 3)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

        if isClickable {
            Button(action: action) {
                tile
            }
            .buttonStyle(.plain)
            .pointingHandHover()
        } else {
            tile
        }
    }

    // MARK: - Semantic Breakdown Strip (Collapsed State)

    private func semanticBreakdownStrip(breakdown: WordRootBreakdown) -> some View {
        let formula = breakdown.isFreeRoot
            ? "本身即字根 · \(breakdown.primaryAllomorphSurfaceForm)（\(breakdown.primaryRoot.coreMeaningZh)）"
            : breakdown.segments.map { "\($0.surface)（\($0.meaningZh)）" }.joined(separator: " ＋ ")

        let displayText: String = {
            if breakdown.bridgeZh.isEmpty {
                return "語意拆解翻譯：\(formula)"
            }
            return "語意拆解翻譯：\(formula) → \(breakdown.bridgeZh)"
        }()

        return HStack(alignment: .center, spacing: 12) {
            Text(displayText)
                .font(.system(size: 13))
                .foregroundStyle(palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            Text("點擊上方任一詞素看詳情 ↗")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.accent)
                .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    // MARK: - Inline Morpheme Detail Drawer (#rootCardMorphemeDetail, Phase 6-1.5 Style)

    @ViewBuilder
    private var inlineMorphemeDetailDrawer: some View {
        switch appState.rootCardMorphemeSelection {
        case .none:
            EmptyView()
        case .affix:
            if let affixDetail = appState.rootCardAffixDetail {
                affixDetailDrawer(affixDetail)
            }
        case .root:
            if let group = appState.rootCardRootCognateGroup {
                rootCognateDetailDrawer(group)
            }
        }
    }

    private func affixDetailDrawer(_ affixDetail: WordAffixDetailGroup) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 8) {
                WrappingFlowLayout(horizontalSpacing: 7, verticalSpacing: 4) {
                    Text(affixDetail.affix.headerTitle(forSurface: affixDetail.displaySurface))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.affixInk)

                    ForEach(affixDetail.affix.categoriesZh, id: \.self) { category in
                        Text(category)
                            .font(.system(size: 11))
                            .foregroundStyle(palette.affixInk)
                            .padding(.vertical, 2)
                            .padding(.horizontal, 7)
                            .background(palette.affixBg, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(palette.affixBorder, lineWidth: 1)
                            )
                    }

                    if !affixDetail.affix.originDisplayZh.isEmpty {
                        Text("· \(affixDetail.affix.originDisplayZh)")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.inkMuted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if appState.service.isActiveMorphemeAffix(affixId: affixDetail.affix.affixId) {
                    Button {
                        appState.jumpFromRootCardToAffix(affixId: affixDetail.affix.affixId)
                    } label: {
                        Text("前往詞素庫查看 →")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(palette.accentInk)
                            .padding(.vertical, 3)
                            .padding(.horizontal, 9)
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .pointingHandHover()
                }

                collapseDrawerButton
            }

            if !affixDetail.affix.explanationZh.isEmpty {
                Text(affixDetail.affix.explanationZh)
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if affixDetail.showsSavedSection {
                drawerSavedWordsRow(items: affixDetail.savedExamples)
            }

            if affixDetail.showsDictionarySection {
                drawerDictWordsRow(items: affixDetail.dictionaryExamples, remainingCount: 0)
            }

            if affixDetail.showsCommonSurfaceForms {
                HStack(spacing: 6) {
                    Text("常見拼法：")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.inkMuted)
                    Text(affixDetail.affix.surfaceFormsDisplayText)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(palette.inkSecondary)
                }
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.affixBg.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.affixBorder, lineWidth: 1)
        )
    }

    private func rootCognateDetailDrawer(_ group: WordRootCognateGroup) -> some View {
        let visibleDict: [WordRootCognateRecord] = {
            if appState.rootCardShowAllDictCognates || group.dictionaryCognates.count <= 4 {
                return group.dictionaryCognates
            }
            return Array(group.dictionaryCognates.prefix(4))
        }()
        let remaining = max(0, group.dictionaryCognates.count - visibleDict.count)
        let origin = group.root.originDisplayZh
        let meta = origin.isEmpty ? group.root.coreMeaningZh : "\(group.root.coreMeaningZh) · \(origin)"

        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 8) {
                Text("同字根詞 · \(group.allomorph.surfaceForm)（\(meta)）")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(palette.rootInk)

                Spacer()

                collapseDrawerButton
            }

            if !group.savedCognates.isEmpty {
                drawerSavedWordsRow(items: group.savedCognates)
            }

            if !visibleDict.isEmpty {
                drawerDictWordsRow(items: visibleDict, remainingCount: remaining)
            }

            if group.hasOtherActiveAllomorphs {
                WrappingFlowLayout(horizontalSpacing: 6, verticalSpacing: 4) {
                    Text("同源變體：")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.inkMuted)
                        .padding(.vertical, 2)

                    ForEach(group.familyAllomorphs) { variant in
                        let isActive = variant.allomorphId == group.allomorph.allomorphId
                        Button {
                            if !isActive {
                                appState.selectRootCardDrawerAllomorph(variant.allomorphId)
                            }
                        } label: {
                            Text(isActive ? variant.surfaceForm : "\(variant.surfaceForm) →")
                                .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                                .foregroundStyle(isActive ? palette.variantActiveInk : palette.variantInk)
                                .padding(.vertical, 2)
                                .padding(.horizontal, 8)
                                .background(
                                    isActive ? palette.variantActiveBg : palette.variantBg,
                                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.rootBg.opacity(0.32), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.rootBorder, lineWidth: 1)
        )
    }

    private var collapseDrawerButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                appState.collapseRootCardMorphemeDetail()
            }
        } label: {
            Text("收合")
                .font(.system(size: 11.5))
                .foregroundStyle(palette.inkSecondary)
                .padding(.vertical, 3)
                .padding(.horizontal, 9)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func drawerSavedWordsRow(items: [SavedRootCognateItem]) -> some View {
        WrappingFlowLayout(horizontalSpacing: 6, verticalSpacing: 5) {
            Text("你的單字庫：")
                .font(.system(size: 11.5))
                .foregroundStyle(palette.inkMuted)
                .padding(.vertical, 3)

            ForEach(items) { item in
                Button {
                    appState.startSingleWordQuickPreview(lemma: item.lemma)
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(savedItemDotColor(item))
                            .frame(width: 6, height: 6)
                        Text(item.displayForm)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(palette.inkPrimary)
                        if !item.zhBrief.isEmpty {
                            Text(item.zhBrief)
                                .font(.system(size: 12))
                                .foregroundStyle(palette.inkSecondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 3)
                    .padding(.horizontal, 9)
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func drawerDictWordsRow(items: [WordRootCognateRecord], remainingCount: Int) -> some View {
        WrappingFlowLayout(horizontalSpacing: 6, verticalSpacing: 5) {
            Text("高頻詞典詞：")
                .font(.system(size: 11.5))
                .foregroundStyle(palette.inkMuted)
                .padding(.vertical, 3)

            ForEach(items) { record in
                HStack(spacing: 0) {
                    Button {
                        appState.startSingleWordQuickPreview(lemma: record.lemma)
                    } label: {
                        HStack(spacing: 5) {
                            Text(record.lemma)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(palette.inkPrimary)
                            if !record.zhBrief.isEmpty {
                                Text(record.zhBrief)
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.inkSecondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.vertical, 3)
                        .padding(.leading, 9)
                        .padding(.trailing, 4)
                    }
                    .buttonStyle(.plain)

                    Button {
                        _ = appState.collectRootCardMorphemeCognate(lemma: record.lemma)
                    } label: {
                        Text("+")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.vertical, 3)
                            .padding(.leading, 3)
                            .padding(.trailing, 9)
                    }
                    .buttonStyle(.plain)
                    .help("加入「\(record.lemma)」至單字庫")
                }
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }

            if remainingCount > 0 {
                Button {
                    appState.expandAllRootCardDictCognates()
                } label: {
                    Text("展開其餘 \(remainingCount) 個字")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.accent)
                        .padding(.vertical, 3)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Definitions, Inflections & Examples

    private func definitionsAndInflectionsSection(
        word: WordRootLibraryWordItem,
        dictEntry: DictionaryEntry?
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("釋義與詞形變化")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.inkMuted)

            if let defs = dictEntry?.definitions, !defs.isEmpty {
                CollapsibleDefinitionsView(
                    definitions: defs,
                    source: dictEntry?.source ?? .offlineReference,
                    showEnglishDefinitions: appState.preferences.showEnglishDefinitions,
                    zhFontSize: 15.5,
                    zhFontWeight: .medium,
                    rowSpacing: 8,
                    palette: palette
                )
            } else if !word.zhBrief.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if !word.primaryPos.isEmpty {
                        Text(word.primaryPos)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 4))
                    }
                    Text(word.zhBrief)
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                }
            }

            if let inflections = dictEntry?.inflections, !inflections.isEmpty {
                WrappingFlowLayout(horizontalSpacing: 7, verticalSpacing: 6) {
                    ForEach(Array(inflections.enumerated()), id: \.offset) { _, infl in
                        HStack(spacing: 5) {
                            Text(infl.label)
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.inkMuted)
                            Text(infl.form)
                                .font(.system(size: 12, weight: .semibold))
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
                .padding(.top, 2)
            }
        }
    }

    private func examplesSection(
        word: WordRootLibraryWordItem,
        examples: [DictionaryExample],
        dictEntry: DictionaryEntry?
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("例句")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.inkMuted)

            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(examples.enumerated()), id: \.offset) { _, example in
                    HStack(alignment: .top, spacing: 12) {
                        Rectangle()
                            .fill(palette.borderStrong)
                            .frame(width: 2)
                            .padding(.vertical, 2)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(
                                ExampleHighlightRenderer.englishAttributedString(
                                    example.en,
                                    lemma: word.lemma,
                                    surfaceForms: [word.lemma],
                                    inflections: dictEntry?.inflections.map(\.form) ?? [],
                                    resolveLemma: { appState.service.resolveLemma(for: $0).lemma },
                                    font: .custom("Georgia", size: 15),
                                    highlightFont: .custom("Georgia", size: 15).weight(.semibold),
                                    baseColor: palette.inkPrimary,
                                    palette: palette
                                )
                            )
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)

                            if !example.zh.isEmpty {
                                Text(example.zh)
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(palette.inkSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        hollowSpeakerButton(text: example.en, helpText: "朗讀例句")
                    }
                }
            }
        }
    }

    // MARK: - Bottom Footer Bar

    static func quizLaunchButtonTitle(scopeWordCount: Int) -> String {
        "開始字根測驗（\(scopeWordCount) 字）→"
    }

    static func footerPromptText(summary: WordRootLibraryItem, word: WordRootLibraryWordItem) -> String {
        guard summary.isQuizUnlocked else {
            return "常用字進度 \(summary.viewedCommonCount) / \(summary.commonWordCount)，還差 \(summary.remainingCommonWordCount) 字即可解鎖 \(summary.surfaceForm) 字根測驗"
        }
        guard summary.uncommonWordCount > 0 else {
            return "已完成 \(summary.surfaceForm) 全部 \(summary.commonWordCount) 個常用字，隨時可開始字根測驗"
        }
        if word.isCommon {
            if word.rank == summary.commonWordCount {
                return "已完成 \(summary.surfaceForm) 全部 \(summary.commonWordCount) 個常用字！往右翻起為較不常用字，繼續看會自動納入考題"
            }
            return "已完成 \(summary.surfaceForm) 全部 \(summary.commonWordCount) 個常用字，往後翻可繼續看較不常用字並自動納入考題"
        }
        return "已進入較不常用字區（第 \(word.rank) / \(summary.totalWordCount) 字），瀏覽過的字皆已自動納入考題"
    }

    private func bottomFooterBar(word: WordRootLibraryWordItem) -> some View {
        HStack(spacing: 12) {
            if summary.isQuizUnlocked {
                Text(Self.footerPromptText(summary: summary, word: word))
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(1)

                Spacer(minLength: 12)

                Button {
                    appState.launchRootQuizFromLibrary(
                        allomorphId: summary.allomorphId,
                        scopeWordCount: summary.quizScopeWordCount
                    )
                } label: {
                    Text(Self.quizLaunchButtonTitle(scopeWordCount: summary.quizScopeWordCount))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .fixedSize()
            } else {
                Text(Self.footerPromptText(summary: summary, word: word))
                    .font(.system(size: 12.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
                Spacer()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(palette.bgCanvas)
    }

    // MARK: - Shared Controls (Hollow Speaker Icon & Circular Side Arrows)

    private func hollowSpeakerButton(text: String, helpText: String) -> some View {
        let isActive = appState.isSpeaking && appState.speakingText == text
        return Button {
            appState.toggleSpeak(text)
        } label: {
            Image(systemName: "speaker.wave.2")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isActive ? palette.accent : palette.inkSecondary)
                .frame(width: 28, height: 28)
                .background(
                    isActive ? palette.accentSoft : palette.bgSurfaceSoft,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(isActive ? palette.accent.opacity(0.35) : palette.borderHairline, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
    }

    private func sideNavArrow(systemImage: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(enabled ? palette.inkPrimary : palette.inkMuted.opacity(0.35))
                .frame(width: 36, height: 36)
                .background(palette.bgSurface, in: Circle())
                .overlay(
                    Circle()
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
                .shadow(color: palette.cardShadow, radius: 3, x: 0, y: 1)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func savedItemDotColor(_ item: SavedRootCognateItem) -> Color {
        palette.vocabStatusDotColor(entryKind: item.entryKind, familiarity: item.familiarity)
    }
}
