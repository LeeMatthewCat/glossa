import SwiftUI
import ReadingCore

// @elyx .scratch/phase6-1-word-root/word-root-lookup-tray.elyx#lookupCollapsed
// @elyx .scratch/phase6-1-word-root/word-root-lookup-tray.elyx#lookupExpanded
// @elyx .scratch/phase6-1-word-root/word-root-lookup-tray.elyx#lookupFreeRoot
// @elyx .scratch/phase6-1-word-root/word-root-lookup-tray.elyx#lookupExpandedNoSaved
// @elyx .scratch/phase6-1-word-root/word-root-vocab-detail.elyx#vocabOptionA
// @elyx .scratch/phase6-1.5-affix-detail/affix-detail-flow.elyx#lookupCollapsed
// @elyx .scratch/phase6-1.5-affix-detail/affix-detail-flow.elyx#lookupRootExpanded
// @elyx .scratch/phase6-1.5-affix-detail/affix-detail-flow.elyx#lookupSuffixExpanded
// @elyx .scratch/phase6-1.5-affix-detail/affix-detail-flow.elyx#lookupPrefixExpanded
// @elyx .scratch/phase6-1.5-affix-detail/affix-detail-flow.elyx#vocabSuffixExpanded

enum WordRootDrawerHostStyle {
    case lookupTray
    case vocabDetail

    var expandedCornerRadius: CGFloat {
        switch self {
        case .lookupTray: return 9
        case .vocabDetail: return 10
        }
    }

    var expandedVerticalPadding: CGFloat {
        switch self {
        case .lookupTray: return 10
        case .vocabDetail: return 11
        }
    }

    var expandedHorizontalPadding: CGFloat {
        switch self {
        case .lookupTray: return 13
        case .vocabDetail: return 14
        }
    }

    var chipVerticalPadding: CGFloat {
        switch self {
        case .lookupTray: return 3
        case .vocabDetail: return 4
        }
    }

    func savedChipBackground(palette: ThemePalette) -> Color {
        switch self {
        case .lookupTray: return palette.bgSurface
        case .vocabDetail: return palette.bgSurfaceSoft
        }
    }

    var variantRowLabel: String {
        switch self {
        case .lookupTray: return "同源變體（點此切換拼法清單）："
        case .vocabDetail: return "同源變體："
        }
    }
}

/// Shared full-width coaxial word-root & affix breakdown drawer used by both
/// Reader Lookup Tray (#129 / #132) and Vocab Detail Pane (#130 / #133).
struct WordRootDrawerView: View {
    let state: WordRootDrawerState
    let palette: ThemePalette
    let hostStyle: WordRootDrawerHostStyle
    let onToggleExpanded: () -> Void
    let onSelectRoot: (String, String) -> Void
    let onSelectAffix: (String, String) -> Void
    let onSelectAllomorph: (String) -> Void
    let onExpandAllDictCognates: () -> Void
    let onSelectSavedCognate: (SavedRootCognateItem) -> Void
    let onSelectDictCognate: (WordRootCognateRecord) -> Void
    let onCollectDictCognate: (WordRootCognateRecord) -> Void
    let onOpenInRootLibrary: ((String) -> Void)?
    let onOpenAffixInMorphemeLibrary: ((String) -> Void)?
    let isActiveMorphemeAffix: (String) -> Bool

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    @MainActor
    init(
        appState: AppState,
        slot: WordRootDrawerSlot,
        hostStyle: WordRootDrawerHostStyle,
        onSelectSavedCognate: @escaping (SavedRootCognateItem) -> Void,
        onSelectDictCognate: @escaping (WordRootCognateRecord) -> Void,
        onOpenInRootLibrary: ((String) -> Void)? = nil,
        onOpenAffixInMorphemeLibrary: ((String) -> Void)? = nil
    ) {
        self.state = appState.wordRootDrawer(for: slot)
        self.palette = appState.palette
        self.hostStyle = hostStyle
        self.onToggleExpanded = {
            withAnimation(.easeInOut(duration: 0.2)) {
                appState.toggleWordRootDrawerExpanded(in: slot)
            }
        }
        self.onSelectRoot = { rootId, allomorphId in
            withAnimation(.easeInOut(duration: 0.18)) {
                appState.selectWordRoot(rootId: rootId, allomorphId: allomorphId, in: slot)
            }
        }
        self.onSelectAffix = { affixId, surface in
            withAnimation(.easeInOut(duration: 0.18)) {
                appState.selectWordAffix(affixId: affixId, surface: surface, in: slot)
            }
        }
        self.onSelectAllomorph = { allomorphId in
            withAnimation(.easeInOut(duration: 0.18)) {
                appState.selectWordRootAllomorph(allomorphId, in: slot)
            }
        }
        self.onExpandAllDictCognates = {
            withAnimation(.easeInOut(duration: 0.18)) {
                appState.expandAllDictionaryCognates(in: slot)
            }
        }
        self.onSelectSavedCognate = onSelectSavedCognate
        self.onSelectDictCognate = onSelectDictCognate
        self.onCollectDictCognate = { record in
            _ = appState.collectWordRootCognate(lemma: record.lemma, in: slot)
        }
        self.onOpenInRootLibrary = onOpenInRootLibrary
        self.onOpenAffixInMorphemeLibrary = onOpenAffixInMorphemeLibrary
        self.isActiveMorphemeAffix = { affixId in
            appState.service.isActiveMorphemeAffix(affixId: affixId)
        }
    }

    var body: some View {
        if let breakdown = state.breakdown {
            if state.isExpanded {
                if state.isShowingAffixDetail, let detail = state.affixDetail {
                    expandedAffixView(breakdown: breakdown, detail: detail)
                } else if let group = state.cognateGroup {
                    expandedView(breakdown: breakdown, group: group)
                } else {
                    collapsedView(breakdown: breakdown)
                }
            } else {
                collapsedView(breakdown: breakdown)
            }
        }
    }

    // MARK: - Collapsed Single-Line Bar

    private func collapsedView(breakdown: WordRootBreakdown) -> some View {
        HStack(alignment: .center, spacing: s.pt(10)) {
            morphemeFlow(breakdown: breakdown, isExpanded: false)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: s.pt(8)) {
                if let openInRootButton = openInRootLibraryButton(breakdown: breakdown) {
                    openInRootButton
                }
                if let actionLabel = state.collapsedActionLabel {
                    Button(action: onToggleExpanded) {
                        Text(actionLabel)
                            .font(s.font(11.5, weight: .regular))
                            .foregroundStyle(palette.accent)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
            }
        }
        .padding(.vertical, s.pt(8))
        .padding(.horizontal, s.pt(12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
        .onTapGesture {
            if state.canExpand {
                onToggleExpanded()
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: - Expanded Full-Width Coaxial Drawer

    private func expandedDrawerContainer<Content: View>(
        breakdown: WordRootBreakdown,
        isAffixMode: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: s.pt(8)) {
            // 1. Top Row (same coaxial axis as collapsed bar)
            HStack(alignment: .center, spacing: s.pt(10)) {
                morphemeFlow(breakdown: breakdown, isExpanded: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: s.pt(6)) {
                    if isAffixMode, let openAffixButton = openAffixInMorphemeLibraryButton() {
                        openAffixButton
                    } else if !isAffixMode, let openInRootButton = openInRootLibraryButton(breakdown: breakdown) {
                        openInRootButton
                    }

                    Button(action: onToggleExpanded) {
                        Text("收合")
                            .font(s.font(11, weight: .regular))
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.vertical, s.pt(2))
                            .padding(.horizontal, s.pt(9))
                            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                    .stroke(palette.borderHairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
            }

            // 2. Hairline Divider
            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)

            content()
        }
        .padding(.vertical, s.pt(hostStyle.expandedVerticalPadding))
        .padding(.horizontal, s.pt(hostStyle.expandedHorizontalPadding))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            palette.bgSurface,
            in: RoundedRectangle(cornerRadius: s.pt(hostStyle.expandedCornerRadius), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(hostStyle.expandedCornerRadius), style: .continuous)
                .stroke(isAffixMode ? palette.affixBorder : palette.rootBorder, lineWidth: 1)
        )
    }

    private func expandedView(breakdown: WordRootBreakdown, group: WordRootCognateGroup) -> some View {
        expandedDrawerContainer(breakdown: breakdown, isAffixMode: false) {
            // 3. Subheader + Cognate Rows (omit subheader when this spelling has 0 cognates and only sibling variants exist)
            let hasCognateRows = state.showsSavedSection || state.showsDictionarySection
            if hasCognateRows {
                Text(subheaderTitle(for: group))
                    .font(s.font(12, weight: .bold))
                    .foregroundStyle(palette.rootInk)
                    .textSelection(.enabled)
            }

            // 4. Saved Vocab Row (completely hidden when 0 other saved cognates exist)
            if state.showsSavedSection {
                savedVocabRow(items: group.savedCognates)
            }

            // 5. High-Frequency Dictionary Cognates Row
            if state.showsDictionarySection {
                dictionaryCognatesRow(
                    visible: state.visibleDictionaryCognates,
                    remainingCount: state.remainingDictionaryCognateCount
                )
            }

            // 6. Cognate Variants Row (hidden when <= 1 active allomorph in family)
            if state.showsVariantsRow {
                cognateVariantsRow(
                    allomorphs: group.familyAllomorphs,
                    activeAllomorphId: group.allomorph.allomorphId,
                    showTopDivider: hasCognateRows
                )
            }
        }
    }

    private func expandedAffixView(breakdown: WordRootBreakdown, detail: WordAffixDetailGroup) -> some View {
        expandedDrawerContainer(breakdown: breakdown, isAffixMode: true) {
            // 3. Affix Title + Structured Category Badges + Optional Origin
            WrappingFlowLayout(horizontalSpacing: s.pt(7), verticalSpacing: s.pt(4)) {
                Text(detail.affix.headerTitle(forSurface: detail.displaySurface))
                    .font(s.font(12, weight: .bold))
                    .foregroundStyle(palette.affixInk)
                    .textSelection(.enabled)

                ForEach(detail.affix.categoriesZh, id: \.self) { category in
                    Text(category)
                        .font(s.font(10.5, weight: .regular))
                        .foregroundStyle(palette.affixInk)
                        .padding(.vertical, s.pt(1))
                        .padding(.horizontal, s.pt(6))
                        .background(palette.affixBg, in: RoundedRectangle(cornerRadius: s.pt(4), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(4), style: .continuous)
                                .stroke(palette.affixBorder, lineWidth: 1)
                        )
                        .textSelection(.enabled)
                }

                let originLabel = detail.affix.originDisplayZh
                if !originLabel.isEmpty {
                    Text("· \(originLabel)")
                        .font(s.font(11.5, weight: .regular))
                        .foregroundStyle(palette.inkMuted)
                        .textSelection(.enabled)
                }
            }

            // 4. Plain Traditional Chinese Usage Explanation (never shows English meaning_en)
            if !detail.affix.explanationZh.isEmpty {
                Text(detail.affix.explanationZh)
                    .font(s.font(12, weight: .regular))
                    .foregroundStyle(palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            // 5. Saved Vocab Row (completely hidden when 0 matching saved words exist)
            if detail.showsSavedSection {
                savedVocabRow(items: detail.savedExamples)
            }

            // 6. High-Frequency Dictionary Words Row (max 6, no expand-all button)
            if detail.showsDictionarySection {
                dictionaryCognatesRow(
                    visible: detail.dictionaryExamples,
                    remainingCount: 0
                )
            }

            // 7. Common Surface Forms Plain Text Row (only shown when > 1 spelling)
            if detail.showsCommonSurfaceForms {
                commonSurfaceFormsRow(
                    text: detail.affix.surfaceFormsDisplayText,
                    showTopDivider: true
                )
            }
        }
    }

    // MARK: - Morpheme Breakdown Flow

    private func morphemeFlow(breakdown: WordRootBreakdown, isExpanded: Bool) -> some View {
        let headerColor: Color = {
            guard isExpanded else { return palette.inkSecondary }
            return state.isShowingAffixDetail ? palette.affixInk : palette.rootInk
        }()

        return WrappingFlowLayout(horizontalSpacing: s.pt(7), verticalSpacing: s.pt(5)) {
            Text("字根拆解")
                .font(s.font(12, weight: .bold))
                .foregroundStyle(headerColor)

            if breakdown.isFreeRoot {
                rootChip(
                    text: "本身即字根 · \(breakdown.primaryAllomorphSurfaceForm) \(breakdown.primaryRoot.coreMeaningZh)",
                    isActive: isExpanded && !state.isShowingAffixDetail,
                    isInteractive: state.canExpand
                ) {
                    onToggleExpanded()
                }

                let originLabel = breakdown.primaryRoot.originChipDisplayZh
                if !originLabel.isEmpty {
                    Text("·")
                        .font(s.font(12, weight: .regular))
                        .foregroundStyle(palette.inkMuted)

                    originChip(text: originLabel)
                }
            } else {
                ForEach(Array(breakdown.segments.enumerated()), id: \.offset) { idx, segment in
                    if idx > 0 {
                        Text("+")
                            .font(s.font(12, weight: .regular))
                            .foregroundStyle(palette.inkMuted)
                    }

                    if segment.kind == .root {
                        let rootId = segment.morphemeId
                        let allomorphId = segment.allomorphId ?? breakdown.primaryAllomorphId
                        let isSelectedRoot = isExpanded && !state.isShowingAffixDetail && (state.selectedRootId == rootId)
                        let canSwitchThisRoot = breakdown.hasMultipleRoots
                            && breakdown.roots.contains(where: { $0.root.rootId == rootId && $0.allomorphId == allomorphId })

                        rootChip(
                            text: "\(segment.surface) \(segment.meaningZh)",
                            isActive: isSelectedRoot,
                            isInteractive: canSwitchThisRoot || state.canExpand
                        ) {
                            if state.isShowingAffixDetail || canSwitchThisRoot {
                                onSelectRoot(rootId, allomorphId)
                            } else if state.canExpand {
                                onToggleExpanded()
                            }
                        }
                    } else {
                        affixChip(
                            text: "\(segment.surface) \(segment.meaningZh)",
                            isActive: state.isAffixSegmentSelected(segment),
                            isInteractive: state.isAffixSegmentClickable(segment)
                        ) {
                            onSelectAffix(segment.morphemeId, segment.surface)
                        }
                    }
                }
            }

            if !breakdown.bridgeZh.isEmpty {
                Text(breakdown.bridgeZh)
                    .font(s.font(12, weight: .regular))
                    .foregroundStyle(palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    private func rootChip(
        text: String,
        isActive: Bool,
        isInteractive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        morphemeChip(
            text: text,
            fontWeight: .bold,
            horizontalPadding: 8,
            foreground: isActive ? palette.rootActiveInk : palette.rootInk,
            background: isActive ? palette.rootActiveBg : palette.rootBg,
            border: isActive ? nil : palette.rootBorder,
            isInteractive: isInteractive,
            action: action
        )
    }

    private func originChip(text: String) -> some View {
        morphemeChip(
            text: text,
            fontWeight: .regular,
            horizontalPadding: 7,
            foreground: palette.affixInk,
            background: palette.affixBg,
            border: palette.affixBorder,
            isInteractive: false,
            action: {}
        )
    }

    private func affixChip(
        text: String,
        isActive: Bool,
        isInteractive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        morphemeChip(
            text: text,
            fontWeight: isActive ? .bold : .regular,
            horizontalPadding: 7,
            foreground: isActive ? palette.affixActiveInk : palette.affixInk,
            background: isActive ? palette.affixActiveBg : palette.affixBg,
            border: isActive ? nil : palette.affixBorder,
            isInteractive: isInteractive,
            action: action
        )
    }

    @ViewBuilder
    private func morphemeChip(
        text: String,
        fontWeight: Font.Weight,
        horizontalPadding: CGFloat,
        foreground: Color,
        background: Color,
        border: Color?,
        isInteractive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let label = Text(text)
            .font(s.font(12, weight: fontWeight))
            .foregroundStyle(foreground)
            .padding(.vertical, s.pt(2))
            .padding(.horizontal, s.pt(horizontalPadding))
            .background(
                background,
                in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
            )
            .overlay {
                if let border {
                    RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                        .stroke(border, lineWidth: 1)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: s.pt(5), style: .continuous))

        if isInteractive {
            Button(action: action) {
                label
            }
            .buttonStyle(.plain)
        } else {
            label
                .textSelection(.enabled)
        }
    }

    private func commonSurfaceFormsRow(text: String, showTopDivider: Bool = true) -> some View {
        WrappingFlowLayout(horizontalSpacing: s.pt(6), verticalSpacing: s.pt(4)) {
            Text("常見拼法：")
                .font(s.font(11.5, weight: .regular))
                .foregroundStyle(palette.inkMuted)

            Text(text)
                .font(s.font(11.5, weight: .bold))
                .foregroundStyle(palette.inkSecondary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, showTopDivider ? s.pt(6) : 0)
        .overlay(alignment: .top) {
            if showTopDivider {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)
            }
        }
    }

    // MARK: - Drawer Rows

    private func savedVocabRow(items: [SavedRootCognateItem]) -> some View {
        WrappingFlowLayout(horizontalSpacing: s.pt(6), verticalSpacing: s.pt(5)) {
            Text("你的單字庫：")
                .font(s.font(11.5, weight: .regular))
                .foregroundStyle(palette.inkMuted)
                .padding(.vertical, s.pt(hostStyle.chipVerticalPadding))

            ForEach(items) { item in
                Button {
                    onSelectSavedCognate(item)
                } label: {
                    HStack(spacing: s.pt(5)) {
                        savedStatusDot(entryKind: item.entryKind, familiarity: item.familiarity)

                        Text(item.displayForm)
                            .font(s.font(12, weight: .bold))
                            .foregroundStyle(palette.inkPrimary)

                        if !item.zhBrief.isEmpty {
                            Text(item.zhBrief)
                                .font(s.font(12, weight: .regular))
                                .foregroundStyle(palette.inkSecondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, s.pt(hostStyle.chipVerticalPadding))
                    .padding(.horizontal, s.pt(9))
                    .background(
                        hostStyle.savedChipBackground(palette: palette),
                        in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func dictionaryCognatesRow(visible: [WordRootCognateRecord], remainingCount: Int) -> some View {
        WrappingFlowLayout(horizontalSpacing: s.pt(6), verticalSpacing: s.pt(5)) {
            Text("高頻詞典詞：")
                .font(s.font(11.5, weight: .regular))
                .foregroundStyle(palette.inkMuted)
                .padding(.vertical, s.pt(hostStyle.chipVerticalPadding))

            ForEach(visible) { record in
                HStack(spacing: 0) {
                    Button {
                        onSelectDictCognate(record)
                    } label: {
                        HStack(spacing: s.pt(5)) {
                            Text(record.lemma)
                                .font(s.font(12, weight: .bold))
                                .foregroundStyle(palette.inkPrimary)

                            if !record.zhBrief.isEmpty {
                                Text(record.zhBrief)
                                    .font(s.font(12, weight: .regular))
                                    .foregroundStyle(palette.inkSecondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.vertical, s.pt(hostStyle.chipVerticalPadding))
                        .padding(.leading, s.pt(9))
                        .padding(.trailing, s.pt(4))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        onCollectDictCognate(record)
                    } label: {
                        Text("+")
                            .font(s.font(12, weight: .semibold))
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.vertical, s.pt(hostStyle.chipVerticalPadding))
                            .padding(.leading, s.pt(3))
                            .padding(.trailing, s.pt(9))
                            .contentShape(Rectangle())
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
                Button(action: onExpandAllDictCognates) {
                    Text("展開其餘 \(remainingCount) 個字")
                        .font(s.font(11.5, weight: .regular))
                        .foregroundStyle(palette.accent)
                        .padding(.vertical, s.pt(hostStyle.chipVerticalPadding))
                        .padding(.horizontal, s.pt(2))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cognateVariantsRow(
        allomorphs: [WordRootAllomorph],
        activeAllomorphId: String,
        showTopDivider: Bool = true
    ) -> some View {
        WrappingFlowLayout(horizontalSpacing: s.pt(6), verticalSpacing: s.pt(5)) {
            Text(hostStyle.variantRowLabel)
                .font(s.font(11.5, weight: .regular))
                .foregroundStyle(palette.inkMuted)
                .padding(.vertical, s.pt(2))

            ForEach(allomorphs) { variant in
                let isActive = variant.allomorphId == activeAllomorphId
                Button {
                    if !isActive {
                        onSelectAllomorph(variant.allomorphId)
                    }
                } label: {
                    Text(variantPillTitle(variant, isActive: isActive))
                        .font(s.font(11.5, weight: .regular))
                        .foregroundStyle(isActive ? palette.variantActiveInk : palette.variantInk)
                        .padding(.vertical, s.pt(2))
                        .padding(.horizontal, s.pt(8))
                        .background(
                            isActive ? palette.variantActiveBg : palette.variantBg,
                            in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                        )
                        .overlay {
                            if !isActive {
                                RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                                    .stroke(palette.variantBorder, lineWidth: 1)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, showTopDivider ? s.pt(6) : 0)
        .overlay(alignment: .top) {
            if showTopDivider {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)
            }
        }
    }

    // MARK: - Helpers

    private func openAffixInMorphemeLibraryButton() -> AnyView? {
        guard let onOpenAffixInMorphemeLibrary,
              let affix = state.affixDetail?.affix,
              isActiveMorphemeAffix(affix.affixId) else {
            return nil
        }
        return AnyView(
            Button {
                onOpenAffixInMorphemeLibrary(affix.affixId)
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
        )
    }

    private func openInRootLibraryButton(breakdown: WordRootBreakdown) -> AnyView? {
        guard let onOpenInRootLibrary else { return nil }
        let targetAllomorphId = state.selectedAllomorphId ?? breakdown.primaryAllomorphId
        let surfaceForm = state.cognateGroup?.allomorph.surfaceForm
            ?? breakdown.roots.first(where: { $0.allomorphId == targetAllomorphId })?.allomorphSurfaceForm
            ?? breakdown.primaryAllomorphSurfaceForm
        guard !targetAllomorphId.isEmpty, !surfaceForm.isEmpty else { return nil }
        return AnyView(
            Button {
                onOpenInRootLibrary(targetAllomorphId)
            } label: {
                Text("前往詞素庫查看 \(surfaceForm) →")
                    .font(s.font(11.5, weight: .semibold))
                    .foregroundStyle(palette.accentInk)
                    .padding(.vertical, s.pt(3))
                    .padding(.horizontal, s.pt(9))
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
            }
            .buttonStyle(.plain)
            .fixedSize()
        )
    }

    private func subheaderTitle(for group: WordRootCognateGroup) -> String {
        let origin = group.root.originDisplayZh
        let detail = origin.isEmpty ? group.root.coreMeaningZh : "\(group.root.coreMeaningZh) · \(origin)"
        return "同字根詞 · \(group.allomorph.surfaceForm)（\(detail)）"
    }

    private func variantPillTitle(_ variant: WordRootAllomorph, isActive: Bool) -> String {
        let samples: String
        if isActive {
            samples = variant.sampleLemmas.prefix(1).joined()
        } else {
            samples = variant.sampleLemmas.prefix(2).joined(separator: " / ")
        }
        let base = samples.isEmpty ? variant.surfaceForm : "\(variant.surfaceForm) (\(samples))"
        return isActive ? base : "\(base) →"
    }

    private func savedStatusDot(entryKind: VocabEntryKind, familiarity: Familiarity?) -> some View {
        let color: Color = {
            switch entryKind {
            case .active:
                switch familiarity ?? .unknown {
                case .mastered: return palette.hlMasteredDot
                case .learning: return palette.hlLearningDot
                case .unknown: return palette.hlUnknownDot
                }
            case .cramStaged: return palette.hlCramDot
            case .posFamily: return palette.hlPosFamilyDot
            case .related: return palette.hlRelatedDot
            case .properNoun: return palette.hlProperDot
            case .ignored: return palette.inkMuted
            }
        }()
        return Circle()
            .fill(color)
            .frame(width: s.pt(6), height: s.pt(6))
    }
}
