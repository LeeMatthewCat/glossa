import AppKit
import SwiftUI
import ReadingCore

// @elyx .scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootHomeOverview
// @elyx .scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootHomeResume
// @elyx .scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootCardBrowseB
// @elyx .scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootCardMorphemeDetail

public enum RootLibraryKeyAction: Equatable, Sendable {
    case speakCurrentWord
    case previousCard
    case nextCard
    case escape
    case passthrough
}

public enum RootLibraryKeyboardRouter {
    public static func route(
        keyCode: UInt16,
        charactersIgnoringModifiers: String?,
        modifiers: NSEvent.ModifierFlags,
        isCardBrowse: Bool,
        isTextInputFocused: Bool
    ) -> RootLibraryKeyAction {
        guard !isTextInputFocused else { return .passthrough }
        let relevant = modifiers.intersection([.command, .control, .option])
        guard relevant.isEmpty else { return .passthrough }

        if isCardBrowse {
            if keyCode == 123 { return .previousCard } // Left arrow
            if keyCode == 124 { return .nextCard }     // Right arrow
            if keyCode == 53 { return .escape }        // Escape
            if charactersIgnoringModifiers?.lowercased() == "r" {
                return .speakCurrentWord
            }
        }
        return .passthrough
    }
}

struct RootLibraryView: View {
    @Bindable var appState: AppState
    @State private var keyMonitor: Any? = nil

    private var palette: ThemePalette { appState.palette }

    var body: some View {
        HStack(spacing: 0) {
            masterListColumn
                .frame(width: 288)
                .background(palette.bgCanvas)
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(width: 1)
                }

            detailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.bgCanvas)
        }
        .onAppear {
            appState.refreshRootLibrary()
            installKeyboardMonitor()
        }
        .onDisappear {
            removeKeyboardMonitor()
            appState.stopSpeaking()
        }
        .sheet(
            isPresented: Binding(
                get: { appState.quickPreviewSession != nil },
                set: { if !$0 { appState.finishQuickPreview() } }
            )
        ) {
            QuickPreviewSheetView(
                appState: appState,
                onFinish: { _ in
                    appState.finishQuickPreview()
                    appState.refreshRootLibrary()
                },
                onStartTagCram: { tagName in
                    appState.finishQuickPreview()
                    appState.pendingStartTagCramName = tagName
                    appState.destination = .quiz
                }
            )
        }
    }

    // MARK: - Master List Column

    private var masterListColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(alignment: .center) {
                Text("字根庫")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.leading, appState.sidebarCollapsed ? 28 : 0)

                Spacer()

                Menu {
                    ForEach(WordRootLibrarySort.allCases) { option in
                        Button {
                            appState.setRootLibrarySort(option)
                        } label: {
                            HStack {
                                Text(option.displayTitle)
                                if appState.rootLibrarySort == option {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(appState.rootLibrarySort.displayTitle)
                            .font(.system(size: 12, weight: .medium))
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(palette.inkMuted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 12)

            // Search Field
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)

                    TextField(
                        "搜尋字根、意思或單字...",
                        text: Binding(
                            get: { appState.rootLibrarySearch },
                            set: { appState.setRootLibrarySearch($0) }
                        )
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkPrimary)

                    if !appState.rootLibrarySearch.isEmpty {
                        Button {
                            appState.setRootLibrarySearch("")
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.inkMuted)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            // Status Filter Chips Row
            filterChipsRow
                .padding(.horizontal, 14)
                .padding(.bottom, 10)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)

            // Root List
            if appState.rootLibrarySnapshot.items.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "character.book.closed")
                        .font(.system(size: 26, weight: .ultraLight))
                        .foregroundStyle(palette.inkMuted.opacity(0.7))
                    Text(appState.rootLibraryTotalCount == 0
                         ? "離線詞典尚未載入字根資料"
                         : "沒有符合條件的字根")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkMuted)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { scrollProxy in
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(appState.rootLibrarySnapshot.items) { item in
                                rootListRow(item)
                                    .id(item.allomorphId)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                    }
                    .onAppear {
                        scheduleScrollToSelectedRoot(proxy: scrollProxy, animated: false)
                    }
                    .onChange(of: appState.selectedRootAllomorphId) { _, _ in
                        scheduleScrollToSelectedRoot(proxy: scrollProxy, animated: true)
                    }
                    .onChange(of: appState.rootLibrarySnapshot.items.map(\.allomorphId)) { _, _ in
                        scheduleScrollToSelectedRoot(proxy: scrollProxy, animated: false)
                    }
                }
            }
        }
    }

    static func scrollTargetAllomorphId(
        selectedId: String?,
        items: [WordRootLibraryItem]
    ) -> String? {
        guard let selectedId,
              items.contains(where: { $0.allomorphId == selectedId }) else {
            return nil
        }
        return selectedId
    }

    private func scheduleScrollToSelectedRoot(proxy: ScrollViewProxy, animated: Bool) {
        guard let targetId = Self.scrollTargetAllomorphId(
            selectedId: appState.selectedRootAllomorphId,
            items: appState.rootLibrarySnapshot.items
        ) else {
            return
        }
        Task { @MainActor in
            if animated {
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(targetId, anchor: .center)
                }
            } else {
                proxy.scrollTo(targetId, anchor: .center)
            }
        }
    }

    private var filterChipsRow: some View {
        let counts = appState.rootLibrarySnapshot.counts
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                filterChip(.all, count: counts.all)
                filterChip(.quizUnlocked, count: counts.quizUnlocked)
                filterChip(.inProgress, count: counts.inProgress)
                filterChip(.notStarted, count: nil)
            }
        }
    }

    private func filterChip(_ filter: WordRootLibraryFilter, count: Int?) -> some View {
        let isSelected = appState.rootLibraryFilter == filter
        let title: String = {
            if let count {
                return "\(filter.displayTitle) \(count.formatted())"
            }
            return filter.displayTitle
        }()

        return Button {
            appState.setRootLibraryFilter(filter)
        } label: {
            Text(title)
                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkMuted)
                .padding(.horizontal, isSelected ? 9 : 6)
                .padding(.vertical, 4)
                .background(
                    isSelected ? palette.bgSurface : Color.clear,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private func rootListRow(_ item: WordRootLibraryItem) -> some View {
        let isSelected = appState.selectedRootAllomorphId == item.allomorphId
        let dotColor: Color = {
            switch item.progressStatus {
            case .quizUnlocked: return palette.hlMasteredDot
            case .inProgress: return palette.hlLearningDot
            case .notStarted: return palette.inkMuted.opacity(0.5)
            }
        }()
        let statusLabel: String = {
            switch item.progressStatus {
            case .quizUnlocked: return "可測驗"
            case .inProgress: return "\(item.viewedCommonCount) / \(item.commonWordCount)"
            case .notStarted: return "未開始"
            }
        }()
        let statusColor: Color = {
            switch item.progressStatus {
            case .quizUnlocked: return palette.hlMasteredInk
            case .inProgress: return palette.hlLearningInk
            case .notStarted: return palette.inkMuted
            }
        }()

        return HoverHighlightButton(
            isSelected: isSelected,
            activeFill: palette.bgActive,
            hoverFill: palette.bgHover,
            cornerRadius: 9
        ) {
            appState.selectRootAllomorph(item.allomorphId, resetToHome: true)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7, height: 7)

                    Text("\(item.surfaceForm) · \(item.coreMeaningZh)")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(isSelected ? palette.accent : palette.inkPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    Text(statusLabel)
                        .font(.system(size: 11.5, weight: item.progressStatus == .notStarted ? .regular : .semibold))
                        .monospacedDigit()
                        .foregroundStyle(statusColor)
                        .fixedSize()
                }

                Text("常用 \(item.commonWordCount) · 單字庫 \(item.savedWordCount) · 已掌握 \(item.masteredWordCount)")
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(1)
                    .padding(.leading, 13)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
        }
    }

    // MARK: - Detail Pane

    @ViewBuilder
    private var detailPane: some View {
        VStack(spacing: 0) {
            if let returnEntry = appState.activeCrossPageReturnEntry {
                switch returnEntry {
                case .vocab, .article:
                    CrossPageReturnBarView(entry: returnEntry, palette: palette) {
                        _ = appState.popCrossPageReturn()
                    }
                case .rootLibrary:
                    EmptyView()
                }
            }

            if let detail = appState.rootDetailSnapshot {
                switch appState.rootLibraryMode {
                case .home:
                    RootHomeOverviewView(appState: appState, detail: detail)
                case .cardBrowse(let index):
                    RootWordCardBrowseView(appState: appState, detail: detail, cardIndex: index)
                }
            } else {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "character.book.closed")
                        .font(.system(size: 34, weight: .ultraLight))
                        .foregroundStyle(palette.inkMuted.opacity(0.6))
                    Text("點選左側任一字根開始探索同字根詞族")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.inkMuted)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Keyboard Shortcuts (R / ← / → / Esc)

    private func installKeyboardMonitor() {
        removeKeyboardMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let action = RootLibraryKeyboardRouter.route(
                keyCode: event.keyCode,
                charactersIgnoringModifiers: event.charactersIgnoringModifiers,
                modifiers: event.modifierFlags,
                isCardBrowse: appState.rootLibraryMode.isCardBrowse,
                isTextInputFocused: isTextInputFirstResponder()
            )
            switch action {
            case .speakCurrentWord:
                appState.speakCurrentRootCardWord()
                return nil
            case .previousCard:
                if appState.canGoToPreviousRootCard {
                    appState.goToPreviousRootCard()
                }
                return nil
            case .nextCard:
                if appState.canGoToNextRootCard {
                    appState.goToNextRootCard()
                }
                return nil
            case .escape:
                if appState.rootCardMorphemeSelection != .none {
                    appState.collapseRootCardMorphemeDetail()
                } else {
                    appState.returnToRootHome()
                }
                return nil
            case .passthrough:
                return event
            }
        }
    }

    private func removeKeyboardMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}
