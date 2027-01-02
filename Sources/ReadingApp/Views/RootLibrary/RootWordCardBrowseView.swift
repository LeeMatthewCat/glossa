import SwiftUI
import ReadingCore

// @elyx .scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootCardBrowseB
// @elyx .scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootCardMorphemeDetail

struct RootCardTopActionFrames: Equatable {
    var speakerFrame: CGRect?
    var detailLinkTextFrame: CGRect?

    /// 朗讀鈕外框右緣到「單字庫詳情 ↗」文字左緣的實際視覺間距（pt）。
    var visualGap: CGFloat? {
        guard let speakerFrame, let detailLinkTextFrame else { return nil }
        return detailLinkTextFrame.minX - speakerFrame.maxX
    }
}

struct RootCardTopActionFramesPreferenceKey: PreferenceKey {
    static let defaultValue = RootCardTopActionFrames()

    static func reduce(value: inout RootCardTopActionFrames, nextValue: () -> RootCardTopActionFrames) {
        let next = nextValue()
        if let speaker = next.speakerFrame {
            value.speakerFrame = speaker
        }
        if let detail = next.detailLinkTextFrame {
            value.detailLinkTextFrame = detail
        }
    }
}

struct RootWordCardBrowseView: View {
    /// 詞素庫展開字卡與首次導覽詞素示範卡右上角「朗讀鈕」與「單字庫詳情 ↗」的目標實際視覺間距（基準 pt，對應 #223/#224 約 8–10pt）。
    static let topActionVisualSpacing: CGFloat = 10
    /// 「單字庫詳情 ↗」連結的左右內距（基準 pt）；設為 0 讓文字右緣切齊卡片內界並由 HStack 直接提供精準留白。
    static let topActionDetailLinkHorizontalPadding: CGFloat = 0
    /// 「單字庫詳情 ↗」連結的上下內距（基準 pt），提供較舒適的點擊熱區。
    static let topActionDetailLinkVerticalPadding: CGFloat = 3
    /// HStack 套用的間距（扣除連結左側內距，確保含內距後的實際視覺間距恆等於 `topActionVisualSpacing`）。
    static var topActionStackSpacing: CGFloat {
        max(0, topActionVisualSpacing - topActionDetailLinkHorizontalPadding)
    }

    @Bindable var appState: AppState
    @Environment(\.interfaceScale) private var uiScale
    let detail: WordRootDetailSnapshot
    let cardIndex: Int

    private var palette: ThemePalette { appState.palette }
    private var summary: WordRootLibraryItem { detail.summary }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }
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
                HStack(alignment: .center, spacing: s.pt(14)) {
                    sideNavArrow(systemImage: "arrow.left", enabled: appState.canGoToPreviousRootCard) {
                        appState.goToPreviousRootCard()
                    }

                    wordCardSurface(word: word)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    sideNavArrow(systemImage: "arrow.right", enabled: appState.canGoToNextRootCard) {
                        appState.goToNextRootCard()
                    }
                }
                .padding(.horizontal, s.pt(16))
                .padding(.vertical, s.pt(14))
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

        let backButton = Button {
            appState.returnToRootHome()
        } label: {
            Text("← 返回字根主頁：\(summary.surfaceForm)")
                .font(s.font(12.5, weight: .semibold))
                .foregroundStyle(palette.accent)
                .lineLimit(1)
                .padding(.horizontal, s.pt(12))
                .padding(.vertical, s.pt(5))
                .background(palette.bgSurface, in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)

        let progressTextView = Text(progressText)
            .font(s.font(12.5, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(palette.inkPrimary)
            .lineLimit(1)

        let progressBar = GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.bgSurfaceSoft)
                Capsule()
                    .fill(palette.accent)
                    .frame(width: max(0, geo.size.width * progressRatio))
            }
        }
        .frame(width: s.pt(90), height: s.pt(6))

        let rootMetaLabel = Text("\(summary.surfaceForm) · \(summary.coreMeaningZh)")
            .font(s.font(12.5))
            .foregroundStyle(palette.inkMuted)
            .lineLimit(1)
            .glossaTextSelection(hitSlop: EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6))

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: s.pt(12)) {
                SidebarToggleButton(appState: appState)

                backButton
                    .fixedSize()

                Spacer(minLength: s.pt(12))

                progressTextView
                    .fixedSize()

                progressBar

                rootMetaLabel
                    .fixedSize()
            }

            VStack(alignment: .leading, spacing: s.pt(6)) {
                HStack(spacing: s.pt(10)) {
                    SidebarToggleButton(appState: appState)

                    backButton
                        .fixedSize()
                    Spacer(minLength: s.pt(8))
                    rootMetaLabel
                }

                HStack(spacing: s.pt(10)) {
                    progressTextView
                    Spacer(minLength: s.pt(8))
                    progressBar
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, s.pt(20))
        .padding(.vertical, s.pt(11))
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
                VStack(alignment: .leading, spacing: s.pt(18)) {
                    // Card top row: rank pill + hollow speaker + Vocab Detail link
                    HStack(alignment: .center) {
                        Text(word.isCommon
                             ? "常用字 #\(word.rank) / \(summary.commonWordCount)"
                             : "較不常用字 #\(word.rank) / \(summary.totalWordCount)")
                            .font(s.font(12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(word.isCommon ? palette.rootInk : palette.inkSecondary)
                            .padding(.horizontal, s.pt(10))
                            .padding(.vertical, s.pt(4))
                            .background(
                                word.isCommon ? palette.rootBg : palette.bgSurfaceSoft,
                                in: Capsule()
                            )

                        Spacer()

                        HStack(spacing: s.pt(Self.topActionStackSpacing)) {
                            hollowSpeakerButton(
                                text: word.lemma,
                                helpText: "朗讀單字（R）"
                            )
                            .background(
                                GeometryReader { geo in
                                    Color.clear.preference(
                                        key: RootCardTopActionFramesPreferenceKey.self,
                                        value: RootCardTopActionFrames(speakerFrame: geo.frame(in: .global))
                                    )
                                }
                            )

                            if word.isCollectedInVocab {
                                Button {
                                    appState.jumpFromRootLibraryToVocabDetail(lemma: word.lemma)
                                } label: {
                                    Text("單字庫詳情 ↗")
                                        .font(s.font(12.5, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                        .lineLimit(1)
                                        .background(
                                            GeometryReader { geo in
                                                Color.clear.preference(
                                                    key: RootCardTopActionFramesPreferenceKey.self,
                                                    value: RootCardTopActionFrames(detailLinkTextFrame: geo.frame(in: .global))
                                                )
                                            }
                                        )
                                        .padding(.vertical, s.pt(Self.topActionDetailLinkVerticalPadding))
                                        .padding(.horizontal, s.pt(Self.topActionDetailLinkHorizontalPadding))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .fixedSize()
                                .pointingHandHover()
                            }
                        }
                        .fixedSize()
                        .transaction { $0.animation = nil }
                    }

                    // Centered Inline Morpheme Word Blocks + IPA
                    VStack(spacing: s.pt(10)) {
                        inlineMorphemeWordRow(word: word)

                        if let ipa = dictEntry?.ipa, !ipa.isEmpty {
                            Text(ipa)
                                .font(s.font(15))
                                .foregroundStyle(palette.inkMuted)
                                .glossaTextSelection(hitSlop: EdgeInsets(top: 4, leading: 8, bottom: 6, trailing: 8))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, s.pt(4))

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
                .padding(.horizontal, s.pt(28))
                .padding(.top, s.pt(22))
                .padding(.bottom, s.pt(20))
            }

            // Bottom Familiarity 3-Way Control ONLY (no collection status text or shortcut hint bar)
            FamiliaritySegmentedControl(
                current: currentFamiliarity,
                palette: palette
            ) { familiarity in
                _ = appState.setRootCardFamiliarity(familiarity)
            }
            .frame(maxWidth: s.pt(286))
            .frame(maxWidth: .infinity)
            .padding(.vertical, s.pt(14))
            .padding(.horizontal, s.pt(24))
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)
            }
        }
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(15), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(15), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(color: palette.cardShadow, radius: s.pt(6), x: 0, y: s.pt(2))
    }

    // MARK: - Inline Morpheme Tiles (de | ject | ed)

    @ViewBuilder
    private func inlineMorphemeWordRow(word: WordRootLibraryWordItem) -> some View {
        if let breakdown = word.breakdown, !breakdown.isFreeRoot, !breakdown.segments.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: s.pt(6)) {
                    morphemeSegmentsContent(breakdown.segments)
                }

                WrappingFlowLayout(horizontalSpacing: s.pt(6), verticalSpacing: s.pt(6)) {
                    morphemeSegmentsContent(breakdown.segments)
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

    @ViewBuilder
    private func morphemeSegmentsContent(_ segments: [WordMorphemeSegment]) -> some View {
        ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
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

        let tile = VStack(spacing: s.pt(3)) {
            Text(letters)
                .font(s.customFont("Georgia", size: 32).weight(.bold))
                .foregroundStyle(textColor)
                .lineLimit(1)
                .fixedSize()

            if !meaningZh.isEmpty {
                Text(meaningZh)
                    .font(s.font(11.5, weight: .medium))
                    .foregroundStyle(isSelected ? textColor.opacity(0.92) : textColor.opacity(0.85))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.horizontal, s.pt(14))
        .padding(.top, s.pt(8))
        .padding(.bottom, s.pt(10))
        .background(bgColor, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
        .overlay(alignment: .bottom) {
            if !isSelected {
                Rectangle()
                    .fill(underlineColor)
                    .frame(height: s.pt(3))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))

        if isClickable {
            Button(action: action) {
                tile
            }
            .buttonStyle(.plain)
            .pointingHandHover()
        } else {
            tile
                .glossaTextSelection(hitSlop: EdgeInsets(top: 3, leading: 2, bottom: 3, trailing: 2))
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

        return HStack(alignment: .center, spacing: s.pt(12)) {
            Text(displayText)
                .font(s.font(13))
                .foregroundStyle(palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .glossaTextSelection()

            Spacer(minLength: s.pt(8))

            Text("點擊上方任一詞素看詳情 ↗")
                .font(s.font(12, weight: .medium))
                .foregroundStyle(palette.accent)
                .fixedSize()
        }
        .padding(.horizontal, s.pt(14))
        .padding(.vertical, s.pt(10))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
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
        VStack(alignment: .leading, spacing: s.pt(9)) {
            HStack(alignment: .center, spacing: s.pt(8)) {
                WrappingFlowLayout(horizontalSpacing: s.pt(7), verticalSpacing: s.pt(4)) {
                    Text(affixDetail.affix.headerTitle(forSurface: affixDetail.displaySurface))
                        .font(s.font(13, weight: .bold))
                        .foregroundStyle(palette.affixInk)
                        .glossaTextSelection()

                    ForEach(affixDetail.affix.categoriesZh, id: \.self) { category in
                        Text(category)
                            .font(s.font(11))
                            .foregroundStyle(palette.affixInk)
                            .padding(.vertical, s.pt(2))
                            .padding(.horizontal, s.pt(7))
                            .background(palette.affixBg, in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                                    .stroke(palette.affixBorder, lineWidth: 1)
                            )
                            .glossaTextSelection(hitSlop: EdgeInsets(top: 3, leading: 4, bottom: 3, trailing: 4))
                    }

                    if !affixDetail.affix.originDisplayZh.isEmpty {
                        Text("· \(affixDetail.affix.originDisplayZh)")
                            .font(s.font(12))
                            .foregroundStyle(palette.inkMuted)
                            .glossaTextSelection(hitSlop: EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if appState.service.isActiveMorphemeAffix(affixId: affixDetail.affix.affixId) {
                    Button {
                        appState.jumpFromRootCardToAffix(affixId: affixDetail.affix.affixId)
                    } label: {
                        Text("前往詞素庫查看 →")
                            .font(s.font(11.5, weight: .semibold))
                            .foregroundStyle(palette.accentInk)
                            .padding(.vertical, s.pt(3))
                            .padding(.horizontal, s.pt(9))
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .pointingHandHover()
                }

                collapseDrawerButton
            }

            if !affixDetail.affix.explanationZh.isEmpty {
                Text(affixDetail.affix.explanationZh)
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .glossaTextSelection()
            }

            if affixDetail.showsSavedSection {
                drawerSavedWordsRow(items: affixDetail.savedExamples)
            }

            if affixDetail.showsDictionarySection {
                drawerDictWordsRow(items: affixDetail.dictionaryExamples, remainingCount: 0)
            }

            if affixDetail.showsCommonSurfaceForms {
                HStack(spacing: s.pt(6)) {
                    Text("常見拼法：")
                        .font(s.font(11.5))
                        .foregroundStyle(palette.inkMuted)
                    Text(affixDetail.affix.surfaceFormsDisplayText)
                        .font(s.font(11.5, weight: .bold))
                        .foregroundStyle(palette.inkSecondary)
                        .glossaTextSelection()
                }
                .padding(.top, s.pt(4))
            }
        }
        .padding(.horizontal, s.pt(15))
        .padding(.vertical, s.pt(12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.affixBg.opacity(0.35), in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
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

        return VStack(alignment: .leading, spacing: s.pt(9)) {
            HStack(alignment: .center, spacing: s.pt(8)) {
                Text("同字根詞 · \(group.allomorph.surfaceForm)（\(meta)）")
                    .font(s.font(13, weight: .bold))
                    .foregroundStyle(palette.rootInk)
                    .glossaTextSelection()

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
                WrappingFlowLayout(horizontalSpacing: s.pt(6), verticalSpacing: s.pt(4)) {
                    Text("同源變體：")
                        .font(s.font(11.5))
                        .foregroundStyle(palette.inkMuted)
                        .padding(.vertical, s.pt(2))

                    ForEach(group.familyAllomorphs) { variant in
                        let isActive = variant.allomorphId == group.allomorph.allomorphId
                        Button {
                            if !isActive {
                                appState.selectRootCardDrawerAllomorph(variant.allomorphId)
                            }
                        } label: {
                            Text(isActive ? variant.surfaceForm : "\(variant.surfaceForm) →")
                                .font(s.font(11.5, weight: isActive ? .semibold : .regular))
                                .foregroundStyle(isActive ? palette.variantActiveInk : palette.variantInk)
                                .padding(.vertical, s.pt(2))
                                .padding(.horizontal, s.pt(8))
                                .background(
                                    isActive ? palette.variantActiveBg : palette.variantBg,
                                    in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, s.pt(15))
        .padding(.vertical, s.pt(12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.rootBg.opacity(0.32), in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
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
                .font(s.font(11.5))
                .foregroundStyle(palette.inkSecondary)
                .padding(.vertical, s.pt(3))
                .padding(.horizontal, s.pt(9))
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func drawerSavedWordsRow(items: [SavedRootCognateItem]) -> some View {
        WrappingFlowLayout(horizontalSpacing: s.pt(6), verticalSpacing: s.pt(5)) {
            Text("你的單字庫：")
                .font(s.font(11.5))
                .foregroundStyle(palette.inkMuted)
                .padding(.vertical, s.pt(3))

            ForEach(items) { item in
                Button {
                    appState.startSingleWordQuickPreview(lemma: item.lemma)
                } label: {
                    HStack(spacing: s.pt(5)) {
                        Circle()
                            .fill(savedItemDotColor(item))
                            .frame(width: s.pt(6), height: s.pt(6))
                        Text(item.displayForm)
                            .font(s.font(12, weight: .bold))
                            .foregroundStyle(palette.inkPrimary)
                        if !item.zhBrief.isEmpty {
                            Text(item.zhBrief)
                                .font(s.font(12))
                                .foregroundStyle(palette.inkSecondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, s.pt(3))
                    .padding(.horizontal, s.pt(9))
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func drawerDictWordsRow(items: [WordRootCognateRecord], remainingCount: Int) -> some View {
        WrappingFlowLayout(horizontalSpacing: s.pt(6), verticalSpacing: s.pt(5)) {
            Text("高頻詞典詞：")
                .font(s.font(11.5))
                .foregroundStyle(palette.inkMuted)
                .padding(.vertical, s.pt(3))

            ForEach(items) { record in
                HStack(spacing: 0) {
                    Button {
                        appState.startSingleWordQuickPreview(lemma: record.lemma)
                    } label: {
                        HStack(spacing: s.pt(5)) {
                            Text(record.lemma)
                                .font(s.font(12, weight: .bold))
                                .foregroundStyle(palette.inkPrimary)
                            if !record.zhBrief.isEmpty {
                                Text(record.zhBrief)
                                    .font(s.font(12))
                                    .foregroundStyle(palette.inkSecondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.vertical, s.pt(3))
                        .padding(.leading, s.pt(9))
                        .padding(.trailing, s.pt(4))
                    }
                    .buttonStyle(.plain)

                    Button {
                        _ = appState.collectRootCardMorphemeCognate(lemma: record.lemma)
                    } label: {
                        Text("+")
                            .font(s.font(12, weight: .semibold))
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.vertical, s.pt(3))
                            .padding(.leading, s.pt(3))
                            .padding(.trailing, s.pt(9))
                    }
                    .buttonStyle(.plain)
                    .help("加入「\(record.lemma)」至單字庫")
                }
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }

            if remainingCount > 0 {
                Button {
                    appState.expandAllRootCardDictCognates()
                } label: {
                    Text("展開其餘 \(remainingCount) 個字")
                        .font(s.font(11.5))
                        .foregroundStyle(palette.accent)
                        .padding(.vertical, s.pt(3))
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
        VStack(alignment: .leading, spacing: s.pt(10)) {
            Text("釋義與詞形變化")
                .font(s.font(13, weight: .semibold))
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
                HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                    if !word.primaryPos.isEmpty {
                        Text(word.primaryPos)
                            .font(s.font(12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, s.pt(6))
                            .padding(.vertical, s.pt(2))
                            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(4)))
                            .glossaTextSelection(hitSlop: EdgeInsets(top: 3, leading: 4, bottom: 3, trailing: 4))
                    }
                    Text(word.zhBrief)
                        .font(s.font(15.5, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .glossaTextSelection()
                }
            }

            if let inflections = dictEntry?.inflections, !inflections.isEmpty {
                WrappingFlowLayout(horizontalSpacing: s.pt(7), verticalSpacing: s.pt(6)) {
                    ForEach(Array(inflections.enumerated()), id: \.offset) { _, infl in
                        HStack(spacing: s.pt(5)) {
                            Text(infl.label)
                                .font(s.font(11.5))
                                .foregroundStyle(palette.inkMuted)
                            Text(infl.form)
                                .font(s.font(12, weight: .semibold))
                                .foregroundStyle(palette.inkPrimary)
                        }
                        .padding(.horizontal, s.pt(9))
                        .padding(.vertical, s.pt(4))
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                .stroke(palette.borderHairline, lineWidth: 1)
                        )
                        .glossaTextSelection(hitSlop: EdgeInsets(top: 3, leading: 4, bottom: 3, trailing: 4))
                    }
                }
                .padding(.top, s.pt(2))
            }
        }
    }

    private func examplesSection(
        word: WordRootLibraryWordItem,
        examples: [DictionaryExample],
        dictEntry: DictionaryEntry?
    ) -> some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            Text("例句")
                .font(s.font(13, weight: .semibold))
                .foregroundStyle(palette.inkMuted)

            VStack(alignment: .leading, spacing: s.pt(12)) {
                ForEach(Array(examples.enumerated()), id: \.offset) { _, example in
                    HStack(alignment: .top, spacing: s.pt(12)) {
                        Rectangle()
                            .fill(palette.borderStrong)
                            .frame(width: s.pt(2))
                            .padding(.vertical, s.pt(2))

                        VStack(alignment: .leading, spacing: s.pt(4)) {
                            Text(
                                ExampleHighlightRenderer.englishAttributedString(
                                    example.en,
                                    lemma: word.lemma,
                                    surfaceForms: [word.lemma],
                                    inflections: dictEntry?.inflections.map(\.form) ?? [],
                                    resolveLemma: { appState.service.resolveLemma(for: $0).lemma },
                                    font: s.customFont("Georgia", size: 15),
                                    highlightFont: s.customFont("Georgia", size: 15).weight(.semibold),
                                    baseColor: palette.inkPrimary,
                                    palette: palette
                                )
                            )
                            .lineSpacing(s.pt(3))
                            .fixedSize(horizontal: false, vertical: true)
                            .glossaTextSelection()

                            if !example.zh.isEmpty {
                                Text(example.zh)
                                    .font(s.font(13.5))
                                    .foregroundStyle(palette.inkSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .glossaTextSelection()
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
        HStack(spacing: s.pt(12)) {
            if summary.isQuizUnlocked {
                Text(Self.footerPromptText(summary: summary, word: word))
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(2)

                Spacer(minLength: s.pt(12))

                Button {
                    appState.launchRootQuizFromLibrary(
                        allomorphId: summary.allomorphId,
                        scopeWordCount: summary.quizScopeWordCount
                    )
                } label: {
                    Text(Self.quizLaunchButtonTitle(scopeWordCount: summary.quizScopeWordCount))
                        .font(s.font(12.5, weight: .semibold))
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, s.pt(14))
                        .padding(.vertical, s.pt(7))
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                }
                .buttonStyle(.plain)
                .fixedSize()
            } else {
                Text(Self.footerPromptText(summary: summary, word: word))
                    .font(s.font(12.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(2)
                Spacer()
            }
        }
        .padding(.horizontal, s.pt(20))
        .padding(.vertical, s.pt(10))
        .background(palette.bgCanvas)
    }

    // MARK: - Shared Controls (Hollow Speaker Icon & Circular Side Arrows)

    private func hollowSpeakerButton(text: String, helpText: String) -> some View {
        let isActive = appState.isSpeaking && appState.speakingText == text
        return Button {
            appState.toggleSpeak(text)
        } label: {
            Image(systemName: "speaker.wave.2")
                .font(s.icon(13, weight: .medium))
                .foregroundStyle(isActive ? palette.accent : palette.inkSecondary)
                .frame(width: s.pt(28), height: s.pt(28))
                .background(
                    isActive ? palette.accentSoft : palette.bgSurfaceSoft,
                    in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                        .stroke(isActive ? palette.accent.opacity(0.35) : palette.borderHairline, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .pointingHandHover()
        .help(helpText)
    }

    private func sideNavArrow(systemImage: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(s.icon(14, weight: .semibold))
                .foregroundStyle(enabled ? palette.inkPrimary : palette.inkMuted.opacity(0.35))
                .frame(width: s.pt(36), height: s.pt(36))
                .background(palette.bgSurface, in: Circle())
                .overlay(
                    Circle()
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
                .shadow(color: palette.cardShadow, radius: s.pt(3), x: 0, y: s.pt(1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func savedItemDotColor(_ item: SavedRootCognateItem) -> Color {
        palette.vocabStatusDotColor(entryKind: item.entryKind, familiarity: item.familiarity)
    }
}
