import AppKit
import SwiftUI
import ReadingCore

// @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#morphemeHubHome
// @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#rootAtlasPage
// @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#prefixAtlasPage
// @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#suffixAtlasPage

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

/// Unified Morpheme Library root workspace (Phase 6-3, ADR-0013):
/// removes the Phase 6-2 288pt permanent secondary sidebar and uses a two-layer drill-down:
/// Morpheme Hub Home (Scheme B) -> Root / Prefix / Suffix Atlas (Scheme C) -> Full-Width Detail Pages.
struct RootLibraryView: View {
    @Bindable var appState: AppState
    @Environment(\.interfaceScale) private var uiScale
    @State private var keyMonitor: Any? = nil

    private var palette: ThemePalette { appState.palette }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        VStack(spacing: 0) {
            if appState.morphemeRoute.isDetailPage,
               let returnEntry = appState.activeCrossPageReturnEntry,
               Self.showsCrossPageReturnBar(for: returnEntry, route: appState.morphemeRoute) {
                CrossPageReturnBarView(entry: returnEntry, palette: palette) {
                    _ = appState.popCrossPageReturn()
                }
            }

            routeContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.bgCanvas)
        }
        .background(palette.bgCanvas)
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
            .environment(\.interfaceScale, uiScale)
        }
    }

    @ViewBuilder
    private var routeContent: some View {
        switch appState.morphemeRoute {
        case .hub:
            MorphemeHubHomeView(appState: appState)

        case .rootAtlas:
            MorphemeRootAtlasView(appState: appState)

        case .prefixAtlas:
            MorphemeAffixAtlasView(appState: appState, kind: .prefix)

        case .suffixAtlas:
            MorphemeAffixAtlasView(appState: appState, kind: .suffix)

        case .rootDetail:
            if let detail = appState.rootDetailSnapshot {
                switch appState.rootLibraryMode {
                case .home:
                    RootHomeOverviewView(appState: appState, detail: detail)
                case .cardBrowse(let index):
                    RootWordCardBrowseView(appState: appState, detail: detail, cardIndex: index)
                }
            } else {
                MorphemeRootAtlasView(appState: appState)
            }

        case .affixDetail:
            if let detail = appState.affixDetailSnapshot {
                MorphemeAffixDetailView(appState: appState, detail: detail)
            } else {
                MorphemeHubHomeView(appState: appState)
            }
        }
    }

    static func showsCrossPageReturnBar(
        for entry: CrossPageReturnEntry,
        route: MorphemeLibraryRoute
    ) -> Bool {
        switch entry {
        case .vocab, .article:
            return route.isDetailPage
        case .rootLibrary:
            if case .affixDetail = route { return true }
            return false
        case .affixDetail:
            return false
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

    // MARK: - Keyboard Shortcuts (R / ← / → / Esc)

    private func installKeyboardMonitor() {
        removeKeyboardMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let isCardBrowse: Bool = {
                if case .rootDetail = appState.morphemeRoute {
                    return appState.rootLibraryMode.isCardBrowse
                }
                return false
            }()
            let action = RootLibraryKeyboardRouter.route(
                keyCode: event.keyCode,
                charactersIgnoringModifiers: event.charactersIgnoringModifiers,
                modifiers: event.modifierFlags,
                isCardBrowse: isCardBrowse,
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
