import SwiftUI
import ReadingCore

// @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#rootAtlasPage

/// Shared top tab bar + search + quiz CTA used across Root, Prefix, and Suffix Atlas pages.
struct MorphemeAtlasTopBar: View {
    @Bindable var appState: AppState
    @Environment(\.interfaceScale) private var uiScale
    let activeTab: MorphemeKind
    let searchPlaceholder: String
    let searchText: Binding<String>
    let quizButtonTitle: String
    let onLaunchQuiz: () -> Void

    private var palette: ThemePalette { appState.palette }
    private var hub: MorphemeHubSnapshot { appState.morphemeHubSnapshot }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: s.pt(16)) {
                tabsRow
                    .fixedSize()

                Spacer(minLength: s.pt(12))

                HStack(spacing: s.pt(10)) {
                    searchField
                        .frame(width: s.pt(250), height: s.pt(34))

                    quizButton
                        .fixedSize()
                }
            }

            VStack(alignment: .leading, spacing: s.pt(10)) {
                tabsRow

                HStack(spacing: s.pt(10)) {
                    searchField
                        .frame(maxWidth: .infinity)
                        .frame(height: s.pt(34))

                    quizButton
                        .fixedSize()
                }
            }
        }
    }

    private var tabsRow: some View {
        HStack(alignment: .center, spacing: s.pt(12)) {
            SidebarToggleButton(appState: appState)

            HStack(alignment: .top, spacing: s.pt(20)) {
                tabButton(title: "總覽", isSelected: false, underlineColor: palette.accent) {
                    appState.openMorphemeHub()
                }
                tabButton(
                    title: "字根 \(hub.rootPillar.totalCount.formatted())",
                    isSelected: activeTab == .root,
                    underlineColor: palette.rootInk
                ) {
                    appState.openRootAtlas()
                }
                tabButton(
                    title: "前綴 \(hub.prefixPillar.totalCount.formatted())",
                    isSelected: activeTab == .prefix,
                    underlineColor: palette.affixInk
                ) {
                    appState.openAffixAtlas(.prefix)
                }
                tabButton(
                    title: "後綴 \(hub.suffixPillar.totalCount.formatted())",
                    isSelected: activeTab == .suffix,
                    underlineColor: palette.variantInk
                ) {
                    appState.openAffixAtlas(.suffix)
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: s.pt(7)) {
            Image(systemName: "magnifyingglass")
                .font(s.icon(12.5, weight: .regular))
                .foregroundStyle(palette.inkMuted)

            TextField(searchPlaceholder, text: searchText)
                .textFieldStyle(.plain)
                .font(s.font(13))
                .foregroundStyle(palette.inkPrimary)

            if !searchText.wrappedValue.isEmpty {
                Button {
                    searchText.wrappedValue = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(s.icon(12, weight: .regular))
                        .foregroundStyle(palette.inkMuted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, s.pt(12))
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private var quizButton: some View {
        Button(action: onLaunchQuiz) {
            Text(quizButtonTitle)
                .font(s.font(13, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(palette.accentInk)
                .padding(.horizontal, s.pt(16))
                .padding(.vertical, s.pt(8))
                .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    private func tabButton(
        title: String,
        isSelected: Bool,
        underlineColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: s.pt(6)) {
                Text(title)
                    .font(s.font(15, weight: isSelected ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkMuted)

                RoundedRectangle(cornerRadius: s.pt(1))
                    .fill(isSelected ? underlineColor : Color.clear)
                    .frame(height: s.pt(2))
            }
            .fixedSize()
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }
}

/// 詞素庫目錄／搜尋卡共用的「說明＋尾端單字數量」拆分排版，保證文字過長時只截斷說明本身而保留完整單字數量。
struct MorphemeMeaningWithCountView: View {
    let meaningZh: String
    let totalWordCount: Int
    let palette: ThemePalette
    var onCountGeometryChange: ((CGSize) -> Void)? = nil

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    static func formattedCountText(_ count: Int) -> String {
        "（\(count) 字）"
    }

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: s.pt(4)) {
            Text(meaningZh)
                .font(s.font(12.5))
                .foregroundStyle(palette.inkSecondary)
                .lineLimit(2)
                .truncationMode(.tail)
                .multilineTextAlignment(.leading)

            countLabel
        }
    }

    @ViewBuilder
    private var countLabel: some View {
        let label = Text(Self.formattedCountText(totalWordCount))
            .font(s.font(12.5))
            .monospacedDigit()
            .foregroundStyle(palette.inkSecondary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)

        if let onCountGeometryChange {
            label.onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newSize in
                onCountGeometryChange(newSize)
            }
        } else {
            label
        }
    }
}

struct MorphemeRootAtlasView: View {
    @Bindable var appState: AppState
    @Environment(\.interfaceScale) private var uiScale

    private var palette: ThemePalette { appState.palette }
    private var snapshot: WordRootLibrarySnapshot { appState.rootLibrarySnapshot }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }
    private static let alphabet: [String] = (65...90).compactMap { UnicodeScalar($0).map(String.init) }

    private var pinnedActiveRoots: [WordRootLibraryItem] {
        guard appState.rootLibraryFilter == .all,
              appState.rootLibraryLetterFilter == nil,
              appState.rootLibrarySearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return []
        }
        return snapshot.items.filter { $0.progressStatus == .inProgress || $0.progressStatus == .quizUnlocked }
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: s.pt(14)) {
                    MorphemeAtlasTopBar(
                        appState: appState,
                        activeTab: .root,
                        searchPlaceholder: "搜尋字根、變體或中文語意...",
                        searchText: Binding(
                            get: { appState.rootLibrarySearch },
                            set: { appState.setRootLibrarySearch($0) }
                        ),
                        quizButtonTitle: rootQuizButtonTitle,
                        onLaunchQuiz: {
                            let hasDue = appState.morphemeHubSnapshot.rootPillar.dueCount > 0
                            appState.requestMorphemeQuiz(isDueReview: hasDue, scopeKind: .root)
                        }
                    )

                    filterAndSortBar
                    alphabetIndexBar

                    if !pinnedActiveRoots.isEmpty {
                        pinnedActiveSection(pinnedActiveRoots)
                    }

                    allRootsSection
                }
                .frame(maxWidth: s.pt(1136), alignment: .leading)
                .padding(.horizontal, s.pt(44))
                .padding(.vertical, s.pt(24))
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .background(palette.bgCanvas)
            .onChange(of: appState.rootLibraryLetterFilter) { _, letter in
                if let letter {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        scrollProxy.scrollTo("root-atlas-main-header", anchor: .top)
                    }
                    _ = letter
                }
            }
        }
    }

    private var rootQuizButtonTitle: String {
        let due = appState.morphemeHubSnapshot.rootPillar.dueCount
        return due > 0 ? "測驗字根（\(due)）" : "測驗字根"
    }

    // MARK: - Filter & Sort Bar

    static let statusFilterOrder: [WordRootLibraryFilter] = [.all, .inProgress, .quizUnlocked, .notStarted]

    static func statusFilterLabel(for filter: WordRootLibraryFilter, counts: WordRootLibraryCounts) -> String {
        switch filter {
        case .all: return "全部 \(counts.all.formatted())"
        case .inProgress: return "常用字瀏覽中 \(counts.inProgress)"
        case .quizUnlocked: return "字根測驗已解鎖 \(counts.quizUnlocked)"
        case .notStarted: return "未開始 \(counts.notStarted.formatted())"
        }
    }

    static func sortDisplayTitle(_ sort: WordRootLibrarySort) -> String {
        switch sort {
        case .highFrequency: return "常見派生字數由高到低"
        case .totalWordCount: return "總詞彙數由高到低"
        case .alphabetical: return "字母 A–Z 排序"
        }
    }

    // @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item08MenuTagAndSort
    static func sortMenuEntries(
        currentSort: WordRootLibrarySort,
        onSelect: @escaping (WordRootLibrarySort) -> Void
    ) -> [GlossaMenuEntry] {
        WordRootLibrarySort.allCases.map { option in
            .item(
                GlossaMenuItem(
                    id: option.rawValue,
                    title: sortDisplayTitle(option),
                    systemImage: nil,
                    isSelected: currentSort == option
                ) {
                    onSelect(option)
                }
            )
        }
    }

    // @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item11SlideAfter
    private var filterAndSortBar: some View {
        let counts = snapshot.counts
        let segmentedControl = SlidingSegmentedControl(
            items: Self.statusFilterOrder,
            selection: appState.rootLibraryFilter,
            palette: palette,
            equalWidth: false,
            trackCornerRadius: 9,
            thumbCornerRadius: 6,
            itemSpacing: 2,
            tone: { _ in .neutralPrimary },
            onSelect: { appState.setRootLibraryFilter($0) }
        ) { filter, isSelected, ink in
            Text(Self.statusFilterLabel(for: filter, counts: counts))
                .font(s.font(12, weight: isSelected ? .bold : .regular))
                .monospacedDigit()
                .foregroundStyle(ink)
                .lineLimit(1)
                .padding(.horizontal, s.pt(10))
                .padding(.vertical, s.pt(4))
        }

        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: s.pt(12)) {
                segmentedControl
                    .fixedSize()

                Spacer(minLength: s.pt(12))

                sortMenu
            }

            VStack(alignment: .leading, spacing: s.pt(8)) {
                ScrollView(.horizontal, showsIndicators: false) {
                    segmentedControl
                        .fixedSize()
                }

                sortMenu
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var sortMenu: some View {
        GlossaPopoverMenuButton(
            palette: palette,
            alignment: .trailing,
            minWidth: 224,
            entries: {
                Self.sortMenuEntries(currentSort: appState.rootLibrarySort) { option in
                    appState.setRootLibrarySort(option)
                }
            }
        ) { isOpen in
            HStack(spacing: s.pt(5)) {
                Text("排序：\(Self.sortDisplayTitle(appState.rootLibrarySort))")
                    .font(s.font(12, weight: isOpen ? .semibold : .regular))
                    .foregroundStyle(isOpen ? palette.accent : palette.inkMuted)
                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                    .font(s.icon(10, weight: .semibold))
                    .foregroundStyle(isOpen ? palette.accent : palette.inkMuted)
            }
            .padding(.horizontal, s.pt(10))
            .padding(.vertical, s.pt(5))
            .background(
                isOpen ? palette.accentSoft : Color.clear,
                in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                    .stroke(isOpen ? palette.accent : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .fixedSize()
    }

    // MARK: - A–Z Quick Jump Bar

    private var alphabetIndexBar: some View {
        let available = Set(snapshot.availableInitialLetters)
        let selected = appState.rootLibraryLetterFilter

        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: s.pt(10)) {
                HStack(spacing: s.pt(6)) {
                    alphabetButtons(available: available, selected: selected)
                }
                .fixedSize()

                Spacer(minLength: s.pt(8))

                Text("點字母快速跳轉 \(snapshot.totalCatalogCount.formatted()) 個字根")
                    .font(s.font(11.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(1)
                    .fixedSize()
            }

            VStack(alignment: .leading, spacing: s.pt(6)) {
                WrappingFlowLayout(horizontalSpacing: s.pt(5), verticalSpacing: s.pt(4)) {
                    alphabetButtons(available: available, selected: selected)
                }

                Text("點字母快速跳轉 \(snapshot.totalCatalogCount.formatted()) 個字根")
                    .font(s.font(11.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, s.pt(12))
        .padding(.vertical, s.pt(5))
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func alphabetButtons(available: Set<String>, selected: String?) -> some View {
        Button {
            appState.setRootLibraryLetterFilter(nil)
        } label: {
            Text("全部")
                .font(s.font(11.5, weight: .bold))
                .foregroundStyle(selected == nil ? palette.bgSurface : palette.inkSecondary)
                .padding(.horizontal, s.pt(8))
                .padding(.vertical, s.pt(2))
                .background(
                    selected == nil ? palette.rootInk : Color.clear,
                    in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .pointingHandHover()

        ForEach(Self.alphabet, id: \.self) { letter in
            let isSelected = selected == letter
            let isEnabled = available.isEmpty || available.contains(letter)
            Button {
                if isSelected {
                    appState.setRootLibraryLetterFilter(nil)
                } else {
                    appState.setRootLibraryLetterFilter(letter)
                }
            } label: {
                Text(letter)
                    .font(s.font(12, weight: .bold))
                    .foregroundStyle(
                        isSelected
                            ? palette.bgSurface
                            : (isEnabled ? palette.inkSecondary : palette.inkMuted.opacity(0.4))
                    )
                    .frame(minWidth: s.pt(18), minHeight: s.pt(20))
                    .background(
                        isSelected ? palette.rootInk : Color.clear,
                        in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled && !isSelected)
            .pointingHandHover()
        }
    }

    // MARK: - Pinned Active Roots Section

    private func pinnedActiveSection(_ items: [WordRootLibraryItem]) -> some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            HStack(alignment: .firstTextBaseline, spacing: s.pt(10)) {
                Text("進行中與已解鎖")
                    .font(s.font(16, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .layoutPriority(1)

                Text("\(items.count) 個字根 · 點入進入滿版字根主頁")
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(1)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: s.pt(180)), spacing: s.pt(12))],
                spacing: s.pt(12)
            ) {
                ForEach(items) { item in
                    activeRootTile(item)
                }
            }
        }
        .padding(.top, s.pt(4))
    }

    private func activeRootTile(_ item: WordRootLibraryItem) -> some View {
        let dotColor: Color = {
            if let fam = item.morphemeFamiliarity {
                return familiarityDotColor(fam)
            }
            return item.isQuizUnlocked ? palette.hlMasteredDot : palette.hlLearningDot
        }()
        let statusText = item.isQuizUnlocked
            ? "已解鎖字根測驗"
            : "已看 \(item.viewedCommonCount) / \(item.commonWordCount) 常用字"
        let statusColor = item.isQuizUnlocked ? palette.hlMasteredInk : palette.hlLearningInk
        let helpText = "\(item.surfaceForm)\n\(item.coreMeaningZh)\(MorphemeMeaningWithCountView.formattedCountText(item.totalWordCount))"

        return Button {
            appState.openRootDetailFromAtlas(allomorphId: item.allomorphId, returnOrigin: .rootAtlas)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: s.pt(6)) {
                    Text(item.surfaceForm)
                        .font(s.font(15, weight: .bold))
                        .foregroundStyle(palette.rootInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: s.pt(4))
                    Circle()
                        .fill(dotColor)
                        .frame(width: s.pt(7), height: s.pt(7))
                        .fixedSize()
                        .layoutPriority(1)
                }

                MorphemeMeaningWithCountView(
                    meaningZh: item.coreMeaningZh,
                    totalWordCount: item.totalWordCount,
                    palette: palette
                )
                .padding(.top, s.pt(6))

                Spacer(minLength: s.pt(6))

                Text(statusText)
                    .font(s.font(11.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
            }
            .padding(.horizontal, s.pt(14))
            .padding(.vertical, s.pt(12))
            .frame(maxWidth: .infinity, minHeight: s.pt(108), maxHeight: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandHover()
        .help(helpText)
    }

    // MARK: - All Roots Continuous Scroll Grid

    private var allRootsSection: some View {
        let heading: String = {
            if let letter = appState.rootLibraryLetterFilter {
                return "字母 \(letter) 開頭字根（\(snapshot.items.count.formatted())）"
            }
            return "全部字根（\(snapshot.items.count.formatted())）"
        }()

        return VStack(alignment: .leading, spacing: s.pt(10)) {
            HStack(alignment: .firstTextBaseline, spacing: s.pt(10)) {
                Text(heading)
                    .font(s.font(16, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkPrimary)
                    .layoutPriority(1)

                Text("預設依常見派生字數由高到低連續捲動 · 亦可透過上方篩選、搜尋或 A–Z 跳轉瀏覽其餘字根")
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(1)
            }
            .id("root-atlas-main-header")

            if snapshot.items.isEmpty {
                VStack(spacing: s.pt(8)) {
                    Image(systemName: "character.book.closed")
                        .font(s.icon(26, weight: .ultraLight))
                        .foregroundStyle(palette.inkMuted.opacity(0.7))
                    Text(snapshot.totalCatalogCount == 0
                         ? "離線詞典尚未載入字根資料"
                         : "沒有符合目前篩選條件的字根")
                        .font(s.font(13))
                        .foregroundStyle(palette.inkMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, s.pt(48))
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: s.pt(180)), spacing: s.pt(12))],
                    spacing: s.pt(12)
                ) {
                    ForEach(snapshot.items) { item in
                        compactRootTile(item)
                    }
                }
            }
        }
        .padding(.top, s.pt(4))
    }

    private func compactRootTile(_ item: WordRootLibraryItem) -> some View {
        let dotColor: Color = {
            if let fam = item.morphemeFamiliarity {
                return familiarityDotColor(fam)
            }
            switch item.progressStatus {
            case .quizUnlocked: return palette.hlMasteredDot
            case .inProgress: return palette.hlLearningDot
            case .notStarted: return palette.borderStrong
            }
        }()

        let helpText = "\(item.surfaceForm)\n\(item.coreMeaningZh)\(MorphemeMeaningWithCountView.formattedCountText(item.totalWordCount))"

        return Button {
            appState.openRootDetailFromAtlas(allomorphId: item.allomorphId, returnOrigin: .rootAtlas)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: s.pt(6)) {
                    Text(item.surfaceForm)
                        .font(s.font(15, weight: .bold))
                        .foregroundStyle(palette.rootInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: s.pt(4))
                    Circle()
                        .fill(dotColor)
                        .frame(width: s.pt(7), height: s.pt(7))
                        .fixedSize()
                        .layoutPriority(1)
                }

                Spacer(minLength: s.pt(6))

                MorphemeMeaningWithCountView(
                    meaningZh: item.coreMeaningZh,
                    totalWordCount: item.totalWordCount,
                    palette: palette
                )
            }
            .padding(.horizontal, s.pt(14))
            .padding(.vertical, s.pt(12))
            .frame(maxWidth: .infinity, minHeight: s.pt(96), maxHeight: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandHover()
        .help(helpText)
    }

    private func familiarityDotColor(_ familiarity: Familiarity) -> Color {
        switch familiarity {
        case .mastered: return palette.hlMasteredDot
        case .learning: return palette.hlLearningDot
        case .unknown: return palette.hlUnknownDot
        }
    }
}
