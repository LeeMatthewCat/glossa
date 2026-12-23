import SwiftUI
import ReadingCore

// @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#rootAtlasPage

/// Shared top tab bar + search + quiz CTA used across Root, Prefix, and Suffix Atlas pages.
struct MorphemeAtlasTopBar: View {
    @Bindable var appState: AppState
    let activeTab: MorphemeKind
    let searchPlaceholder: String
    let searchText: Binding<String>
    let quizButtonTitle: String
    let onLaunchQuiz: () -> Void

    private var palette: ThemePalette { appState.palette }
    private var hub: MorphemeHubSnapshot { appState.morphemeHubSnapshot }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            HStack(alignment: .top, spacing: 20) {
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
            .padding(.leading, appState.sidebarCollapsed ? 32 : 0)

            Spacer(minLength: 12)

            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)

                    TextField(searchPlaceholder, text: searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkPrimary)

                    if !searchText.wrappedValue.isEmpty {
                        Button {
                            searchText.wrappedValue = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.inkMuted)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .frame(width: 250, height: 34)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )

                Button(action: onLaunchQuiz) {
                    Text(quizButtonTitle)
                        .font(.system(size: 13, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }
        }
    }

    private func tabButton(
        title: String,
        isSelected: Bool,
        underlineColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 15, weight: isSelected ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkMuted)

                RoundedRectangle(cornerRadius: 1)
                    .fill(isSelected ? underlineColor : Color.clear)
                    .frame(height: 2)
            }
            .fixedSize()
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }
}

struct MorphemeRootAtlasView: View {
    @Bindable var appState: AppState

    private var palette: ThemePalette { appState.palette }
    private var snapshot: WordRootLibrarySnapshot { appState.rootLibrarySnapshot }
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
                VStack(alignment: .leading, spacing: 14) {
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
                .frame(maxWidth: 1136, alignment: .leading)
                .padding(.horizontal, 44)
                .padding(.vertical, 24)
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

    private var filterAndSortBar: some View {
        let counts = snapshot.counts
        return HStack(alignment: .center, spacing: 12) {
            HStack(spacing: 4) {
                statusSegment(.all, label: "全部 \(counts.all.formatted())")
                statusSegment(.inProgress, label: "常用字瀏覽中 \(counts.inProgress)")
                statusSegment(.quizUnlocked, label: "字根測驗已解鎖 \(counts.quizUnlocked)")
                statusSegment(.notStarted, label: "未開始 \(counts.notStarted.formatted())")
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )

            Spacer(minLength: 12)

            Menu {
                ForEach(WordRootLibrarySort.allCases) { option in
                    Button {
                        appState.setRootLibrarySort(option)
                    } label: {
                        HStack {
                            Text(sortDisplayTitle(option))
                            if appState.rootLibrarySort == option {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text("排序：\(sortDisplayTitle(appState.rootLibrarySort))")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.inkMuted)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    private func sortDisplayTitle(_ sort: WordRootLibrarySort) -> String {
        switch sort {
        case .highFrequency: return "常見派生字數由高到低"
        case .totalWordCount: return "總詞彙數由高到低"
        case .alphabetical: return "字母 A–Z 排序"
        }
    }

    private func statusSegment(_ filter: WordRootLibraryFilter, label: String) -> some View {
        let isSelected = appState.rootLibraryFilter == filter
        return Button {
            appState.setRootLibraryFilter(filter)
        } label: {
            Text(label)
                .font(.system(size: 12, weight: isSelected ? .bold : .regular))
                .monospacedDigit()
                .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    isSelected ? palette.bgSurface : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    // MARK: - A–Z Quick Jump Bar

    private var alphabetIndexBar: some View {
        let available = Set(snapshot.availableInitialLetters)
        let selected = appState.rootLibraryLetterFilter

        return HStack(alignment: .center, spacing: 10) {
            HStack(spacing: 6) {
                Button {
                    appState.setRootLibraryLetterFilter(nil)
                } label: {
                    Text("全部")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(selected == nil ? palette.bgSurface : palette.inkSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(
                            selected == nil ? palette.rootInk : Color.clear,
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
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
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(
                                isSelected
                                    ? palette.bgSurface
                                    : (isEnabled ? palette.inkSecondary : palette.inkMuted.opacity(0.4))
                            )
                            .frame(minWidth: 18, minHeight: 20)
                            .background(
                                isSelected ? palette.rootInk : Color.clear,
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!isEnabled && !isSelected)
                    .pointingHandHover()
                }
            }

            Spacer(minLength: 8)

            Text("點字母快速跳轉 \(snapshot.totalCatalogCount.formatted()) 個字根")
                .font(.system(size: 11.5))
                .monospacedDigit()
                .foregroundStyle(palette.inkMuted)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    // MARK: - Pinned Active Roots Section

    private func pinnedActiveSection(_ items: [WordRootLibraryItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("進行中與已解鎖")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)

                Text("\(items.count) 個字根 · 點入進入滿版字根主頁")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkMuted)
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5),
                spacing: 12
            ) {
                ForEach(items) { item in
                    activeRootTile(item)
                }
            }
        }
        .padding(.top, 4)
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

        return Button {
            appState.openRootDetailFromAtlas(allomorphId: item.allomorphId, returnOrigin: .rootAtlas)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 6) {
                    Text(item.surfaceForm)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(palette.rootInk)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7, height: 7)
                }

                Text("\(item.coreMeaningZh)（\(item.totalWordCount) 字）")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .padding(.top, 6)

                Spacer(minLength: 6)

                Text(statusText)
                    .font(.system(size: 11.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 108, maxHeight: 108, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    // MARK: - All Roots Continuous Scroll Grid

    private var allRootsSection: some View {
        let heading: String = {
            if let letter = appState.rootLibraryLetterFilter {
                return "字母 \(letter) 開頭字根（\(snapshot.items.count.formatted())）"
            }
            return "全部字根（\(snapshot.items.count.formatted())）"
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(heading)
                    .font(.system(size: 16, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkPrimary)

                Text("預設依常見派生字數由高到低連續捲動 · 亦可透過上方篩選、搜尋或 A–Z 跳轉瀏覽其餘字根")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(1)
            }
            .id("root-atlas-main-header")

            if snapshot.items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "character.book.closed")
                        .font(.system(size: 26, weight: .ultraLight))
                        .foregroundStyle(palette.inkMuted.opacity(0.7))
                    Text(snapshot.totalCatalogCount == 0
                         ? "離線詞典尚未載入字根資料"
                         : "沒有符合目前篩選條件的字根")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            } else {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5),
                    spacing: 12
                ) {
                    ForEach(snapshot.items) { item in
                        compactRootTile(item)
                    }
                }
            }
        }
        .padding(.top, 4)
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

        return Button {
            appState.openRootDetailFromAtlas(allomorphId: item.allomorphId, returnOrigin: .rootAtlas)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 6) {
                    Text(item.surfaceForm)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(palette.rootInk)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7, height: 7)
                }

                Spacer(minLength: 6)

                Text("\(item.coreMeaningZh)（\(item.totalWordCount) 字）")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 96, maxHeight: 96, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    private func familiarityDotColor(_ familiarity: Familiarity) -> Color {
        switch familiarity {
        case .mastered: return palette.hlMasteredDot
        case .learning: return palette.hlLearningDot
        case .unknown: return palette.hlUnknownDot
        }
    }
}
