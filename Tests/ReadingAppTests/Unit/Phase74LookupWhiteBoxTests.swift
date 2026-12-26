import AppKit
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

@MainActor
final class Phase74LookupWhiteBoxTests: XCTestCase {

    private let sampleDefinitions: [DictionaryDefinition] = [
        DictionaryDefinition(pos: "名", zh: "表格；表單", en: "a printed document with blank spaces"),
        DictionaryDefinition(pos: "名", zh: "形式；形狀；類型", en: "the visible shape or configuration"),
        DictionaryDefinition(pos: "動", zh: "形成；建立；構成", en: "bring together parts to create"),
        DictionaryDefinition(pos: "動", zh: "（使）排成隊形", en: "arrange into a specific formation"),
        DictionaryDefinition(pos: "名", zh: "體能狀態；競技表現", en: "state of physical fitness")
    ]

    private func makeSense(
        matchKind: ContextualSenseMatchKind,
        matchedIndex: Int? = nil,
        pos: String = "動",
        senseZh: String = "形成；建立；構成",
        fallbackPhrase: ContextualFallbackPhrase? = nil,
        modelId: String = "gemini-2.5-flash"
    ) -> ContextualWordSense {
        ContextualWordSense(
            articleId: "art-1",
            focusIndex: 1,
            lemma: "form",
            pos: pos,
            senseZh: senseZh,
            provider: "google",
            modelId: modelId,
            matchKind: matchKind,
            matchedDefinitionIndex: matchedIndex,
            fallbackPhrase: fallbackPhrase
        )
    }

    // MARK: - 1. Offline / AI Disabled State (#stateOffline)

    func testOfflineAndDisabledAIHideLoadingRowAndWhiteBoxWithoutDuplicateGloss() {
        let presentation = LookupContextualPresentationPlanner.plan(
            definitions: sampleDefinitions,
            source: .offlineReference,
            contextualSense: nil,
            isLoading: false,
            isExpanded: false,
            selectionMode: .word,
            hasTopPhraseSwitch: false,
            canRetry: false
        )

        XCTAssertFalse(presentation.showLoadingRow)
        XCTAssertFalse(presentation.retryButtonVisible)
        XCTAssertFalse(presentation.showFallbackPhrasePill)
        XCTAssertEqual(presentation.allRows.count, 5)
        XCTAssertTrue(presentation.allRows.allSatisfy { !$0.isWhiteBox })
        XCTAssertEqual(presentation.visibleRows.map(\.zh), ["表格；表單", "形式；形狀；類型", "形成；建立；構成"])
        XCTAssertEqual(presentation.hiddenCount, 2)
        XCTAssertTrue(presentation.isCollapsible)
        XCTAssertEqual(presentation.expandButtonTitle, "展開更多釋義（+2）")
    }

    // MARK: - 2. Loading State (#stateLoading)

    func testLoadingStateShowsAlignedLoadingRowAndHidesStaleWhiteBox() {
        let staleSense = makeSense(matchKind: .exactMatch, matchedIndex: 2)
        let presentation = LookupContextualPresentationPlanner.plan(
            definitions: sampleDefinitions,
            source: .offlineReference,
            contextualSense: staleSense,
            isLoading: true,
            isExpanded: false,
            selectionMode: .word,
            hasTopPhraseSwitch: false,
            canRetry: true
        )

        XCTAssertTrue(presentation.showLoadingRow)
        XCTAssertFalse(presentation.retryButtonVisible)
        XCTAssertFalse(presentation.showFallbackPhrasePill)
        XCTAssertTrue(presentation.allRows.allSatisfy { !$0.isWhiteBox })
        XCTAssertEqual(presentation.visibleRows.map(\.originalDefinitionIndex), [0, 1, 2])
    }

    // MARK: - 3. Exact Match Reordering Before 3-Row Folding (#stateExactMatch)

    func testExactMatchBeyondThirdRowPromotesToIndexZeroBeforeFolding() {
        // Originally index 4 (5th definition, would be hidden under 3-row fold)
        let sense = makeSense(
            matchKind: .exactMatch,
            matchedIndex: 4,
            pos: "名",
            senseZh: "體能狀態；競技表現"
        )

        let collapsed = LookupContextualPresentationPlanner.plan(
            definitions: sampleDefinitions,
            source: .offlineReference,
            contextualSense: sense,
            isLoading: false,
            isExpanded: false,
            selectionMode: .word,
            hasTopPhraseSwitch: false,
            canRetry: true
        )

        XCTAssertFalse(collapsed.showLoadingRow)
        XCTAssertTrue(collapsed.retryButtonVisible)
        XCTAssertEqual(collapsed.allRows.count, 5, "Exact match must promote existing row without duplicating")
        XCTAssertEqual(collapsed.visibleRows.count, 3)
        XCTAssertEqual(collapsed.hiddenCount, 2)
        XCTAssertEqual(collapsed.expandButtonTitle, "展開更多釋義（+2）")

        let first = collapsed.visibleRows[0]
        XCTAssertEqual(first.style, .whiteBoxExact)
        XCTAssertEqual(first.originalDefinitionIndex, 4)
        XCTAssertEqual(first.pos, "名")
        XCTAssertEqual(first.zh, "體能狀態；競技表現")
        XCTAssertNil(first.nuanceZh)

        // Remaining visible rows keep original relative order
        XCTAssertEqual(collapsed.visibleRows[1].originalDefinitionIndex, 0)
        XCTAssertEqual(collapsed.visibleRows[1].style, .standard)
        XCTAssertEqual(collapsed.visibleRows[2].originalDefinitionIndex, 1)
        XCTAssertEqual(collapsed.visibleRows[2].style, .standard)

        // Expanded shows all 5 in promoted order
        let expanded = LookupContextualPresentationPlanner.plan(
            definitions: sampleDefinitions,
            source: .offlineReference,
            contextualSense: sense,
            isLoading: false,
            isExpanded: true,
            selectionMode: .word,
            hasTopPhraseSwitch: false,
            canRetry: true
        )
        XCTAssertEqual(expanded.visibleRows.map(\.originalDefinitionIndex), [4, 0, 1, 2, 3])
        XCTAssertEqual(expanded.hiddenCount, 0)
        XCTAssertEqual(expanded.expandButtonTitle, "收合")
    }

    // MARK: - 4. Partial Nuance Reordering & Second-Line Nuance (#statePartialNuance)

    func testPartialNuanceBeyondThirdRowPromotesWithNuanceAndDowngradesIdenticalToExact() {
        let nuanceSense = makeSense(
            matchKind: .partialNuance,
            matchedIndex: 3,
            pos: "動",
            senseZh: "列隊集結"
        )

        let plan = LookupContextualPresentationPlanner.plan(
            definitions: sampleDefinitions,
            source: .offlineReference,
            contextualSense: nuanceSense,
            isLoading: false,
            isExpanded: false,
            selectionMode: .word,
            hasTopPhraseSwitch: false,
            canRetry: true
        )

        XCTAssertEqual(plan.allRows.count, 5)
        XCTAssertEqual(plan.visibleRows.count, 3)
        XCTAssertEqual(plan.visibleRows[0].style, .whiteBoxPartialNuance)
        XCTAssertEqual(plan.visibleRows[0].originalDefinitionIndex, 3)
        XCTAssertEqual(plan.visibleRows[0].zh, "（使）排成隊形")
        XCTAssertEqual(plan.visibleRows[0].nuanceZh, "列隊集結")
        XCTAssertEqual(plan.visibleRows[1].originalDefinitionIndex, 0)
        XCTAssertEqual(plan.visibleRows[2].originalDefinitionIndex, 1)

        // Identical nuance text cleanly degrades to whiteBoxExact without duplicate second line
        let identicalSense = makeSense(
            matchKind: .partialNuance,
            matchedIndex: 3,
            pos: "動",
            senseZh: "（使）排成隊形"
        )
        let degraded = LookupContextualPresentationPlanner.plan(
            definitions: sampleDefinitions,
            source: .offlineReference,
            contextualSense: identicalSense,
            isLoading: false,
            isExpanded: false,
            selectionMode: .word,
            hasTopPhraseSwitch: false,
            canRetry: true
        )
        XCTAssertEqual(degraded.visibleRows[0].style, .whiteBoxExact)
        XCTAssertNil(degraded.visibleRows[0].nuanceZh)
    }

    // MARK: - 5. New Sense & Out-of-Bounds Index Safeguard (#stateNewSense)

    func testNewSenseAndOutOfBoundsIndexInsertWhiteBoxAtTopAndWorkWithEmptyDictionary() {
        let twoDefs = Array(sampleDefinitions.prefix(2))
        let newSense = makeSense(
            matchKind: .newSense,
            matchedIndex: nil,
            pos: "名",
            senseZh: "時期、當年"
        )

        let plan = LookupContextualPresentationPlanner.plan(
            definitions: twoDefs,
            source: .offlineReference,
            contextualSense: newSense,
            isLoading: false,
            isExpanded: false,
            selectionMode: .word,
            hasTopPhraseSwitch: false,
            canRetry: true
        )

        XCTAssertEqual(plan.allRows.count, 3)
        XCTAssertEqual(plan.visibleRows.count, 3)
        XCTAssertFalse(plan.isCollapsible)
        XCTAssertEqual(plan.visibleRows[0].style, .whiteBoxNewSense)
        XCTAssertEqual(plan.visibleRows[0].pos, "名")
        XCTAssertEqual(plan.visibleRows[0].zh, "時期、當年")
        XCTAssertEqual(plan.visibleRows[1].originalDefinitionIndex, 0)
        XCTAssertEqual(plan.visibleRows[2].originalDefinitionIndex, 1)

        // Out-of-bounds matchedDefinitionIndex safely falls back to top new-sense white box
        let outOfBoundsSense = makeSense(
            matchKind: .exactMatch,
            matchedIndex: 99,
            pos: "動",
            senseZh: "形成"
        )
        let safePlan = LookupContextualPresentationPlanner.plan(
            definitions: twoDefs,
            source: .offlineReference,
            contextualSense: outOfBoundsSense,
            isLoading: false,
            isExpanded: false,
            selectionMode: .word,
            hasTopPhraseSwitch: false,
            canRetry: true
        )
        XCTAssertEqual(safePlan.visibleRows[0].style, .whiteBoxNewSense)
        XCTAssertEqual(safePlan.visibleRows[0].zh, "形成")

        // Empty offline dictionary (e.g., manual multi-word span / OOV) still renders white box
        let emptyDictPlan = LookupContextualPresentationPlanner.plan(
            definitions: [],
            source: .offlineReference,
            contextualSense: newSense,
            isLoading: false,
            isExpanded: false,
            selectionMode: .word,
            hasTopPhraseSwitch: false,
            canRetry: true
        )
        XCTAssertEqual(emptyDictPlan.visibleRows.count, 1)
        XCTAssertEqual(emptyDictPlan.visibleRows[0].style, .whiteBoxNewSense)
        XCTAssertTrue(emptyDictPlan.retryButtonVisible)
    }

    // MARK: - 6. Fallback Phrase Pill Display Conditions (#statePhraseFallback)

    func testFallbackPhrasePillShownOnlyInWordModeWithoutTopPhraseSwitch() {
        let fallback = ContextualFallbackPhrase(displayForm: "take in", lemma: "take in")
        let sense = makeSense(
            matchKind: .newSense,
            pos: "動",
            senseZh: "吸收、接納",
            fallbackPhrase: fallback
        )

        // Single-word mode + no top switch bar -> visible
        let visiblePlan = LookupContextualPresentationPlanner.plan(
            definitions: Array(sampleDefinitions.prefix(2)),
            source: .offlineReference,
            contextualSense: sense,
            isLoading: false,
            isExpanded: false,
            selectionMode: .word,
            hasTopPhraseSwitch: false,
            canRetry: true
        )
        XCTAssertTrue(visiblePlan.showFallbackPhrasePill)
        XCTAssertEqual(visiblePlan.visibleRows[0].fallbackPhrase, fallback)

        // Top phrase switch bar already present -> hidden
        let hiddenByTopBar = LookupContextualPresentationPlanner.plan(
            definitions: Array(sampleDefinitions.prefix(2)),
            source: .offlineReference,
            contextualSense: sense,
            isLoading: false,
            isExpanded: false,
            selectionMode: .word,
            hasTopPhraseSwitch: true,
            canRetry: true
        )
        XCTAssertFalse(hiddenByTopBar.showFallbackPhrasePill)
        XCTAssertNil(hiddenByTopBar.visibleRows[0].fallbackPhrase)

        // Already in phrase mode -> hidden
        let hiddenByPhraseMode = LookupContextualPresentationPlanner.plan(
            definitions: Array(sampleDefinitions.prefix(2)),
            source: .offlineReference,
            contextualSense: sense,
            isLoading: false,
            isExpanded: false,
            selectionMode: .phrase,
            hasTopPhraseSwitch: false,
            canRetry: true
        )
        XCTAssertFalse(hiddenByPhraseMode.showFallbackPhrasePill)
        XCTAssertNil(hiddenByPhraseMode.visibleRows[0].fallbackPhrase)
    }

    // MARK: - 7. Clicking Fallback Phrase Promotes Selection into Merged Phrase Mode

    func testSelectFallbackPhraseAlignsSentenceTokensAndSwitchesToPhraseMode() throws {
        let service = ReadingService(userDB: try UserDatabase(path: ":memory:"))
        let appState = AppState(service: service)
        let article = try service.importArticle(
            title: "Skepticism",
            rawBody: "Readers should take in different views before deciding."
        )
        let unit = article.focusUnits[1]
        let tokens = service.tokenize(unit: unit)
        let takeToken = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "take" }))
        let inToken = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "in" }))

        let initial = appState.selectReaderToken(
            articleId: article.id,
            focusIndex: unit.index,
            tokens: tokens,
            tokenId: takeToken.id
        )
        XCTAssertEqual(initial?.mode, .word)
        XCTAssertNil(initial?.matchedPhrase)

        let fallback = ContextualFallbackPhrase(displayForm: "take in", lemma: "take in")
        let promoted = appState.selectFallbackPhrase(fallback, tokens: tokens)
        XCTAssertEqual(promoted?.mode, .phrase)
        XCTAssertEqual(promoted?.matchedPhrase?.lemma, "take in")
        XCTAssertEqual(promoted?.matchedPhrase?.displayForm, "take in")
        XCTAssertEqual(promoted?.matchedPhraseTokenIds, [takeToken.id, inToken.id])
        XCTAssertEqual(promoted?.selectedTokenIds, Set([takeToken.id, inToken.id]))
        XCTAssertEqual(promoted?.singleWordSpan.wordTokenIds, [takeToken.id])

        // Can seamlessly toggle back to word and back to phrase via top capsule switch
        appState.switchReaderSelectionMode(to: .word)
        XCTAssertEqual(appState.readerSelection?.mode, .word)
        appState.switchReaderSelectionMode(to: .phrase)
        XCTAssertEqual(appState.readerSelection?.mode, .phrase)

        // When the same phrase repeats in a sentence, selectFallbackPhrase highlights the occurrence containing tappedWordIndex
        let repeatArticle = try service.importArticle(
            title: "Repeat",
            rawBody: "First take in ideas, then take in feedback carefully."
        )
        let repeatUnit = repeatArticle.focusUnits[1]
        let repeatTokens = service.tokenize(unit: repeatUnit)
        let takeOccurrences = repeatTokens.filter { $0.normalizedWord == "take" }
        let inOccurrences = repeatTokens.filter { $0.normalizedWord == "in" }
        XCTAssertEqual(takeOccurrences.count, 2)
        XCTAssertEqual(inOccurrences.count, 2)

        _ = appState.selectReaderToken(
            articleId: repeatArticle.id,
            focusIndex: repeatUnit.index,
            tokens: repeatTokens,
            tokenId: takeOccurrences[1].id
        )
        let secondPromoted = appState.selectFallbackPhrase(fallback, tokens: repeatTokens)
        XCTAssertEqual(secondPromoted?.matchedPhraseTokenIds, [takeOccurrences[1].id, inOccurrences[1].id])
    }

    // MARK: - 8. SwiftUI Render Smoke Test Across All #177 States & Themes

    func testLookupTrayRendersAllPhase74ContextualStatesAcrossThemes() throws {
        let service = ReadingService(userDB: try UserDatabase(path: ":memory:"))
        let appState = AppState(service: service)
        let entry = DictionaryEntry(
            lemma: "form",
            ipa: "/fɔːrm/",
            primaryPos: "名",
            zhBrief: "表格；形式；形成",
            definitions: sampleDefinitions,
            examples: [],
            inflections: [DictionaryInflection(label: "過去式", form: "formed")],
            wordFreq: 900,
            relatedGroups: RelatedWordGroups(),
            source: .offlineReference
        )
        let lookup = WordLookupResult(
            surfaceForm: "form",
            lemma: "form",
            inflectionLabel: nil,
            dictionaryEntry: entry,
            generalEntry: nil,
            properNounEntry: nil,
            isIgnored: false,
            extendedSourceLemma: nil,
            counterpartInfo: nil,
            showingProperNoun: false
        )

        let scenarios: [(Bool, ContextualWordSense?)] = [
            (false, nil), // offline
            (true, nil),  // loading
            (false, makeSense(matchKind: .exactMatch, matchedIndex: 3)),
            (false, makeSense(matchKind: .partialNuance, matchedIndex: 1, senseZh: "思考脈絡")),
            (false, makeSense(matchKind: .newSense, pos: "名", senseZh: "時期、當年")),
            (false, makeSense(
                matchKind: .newSense,
                pos: "動",
                senseZh: "吸收、接納",
                fallbackPhrase: ContextualFallbackPhrase(displayForm: "take in", lemma: "take in")
            ))
        ]

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 480),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }

        for theme in [AppTheme.paper, .light, .dark] {
            appState.preferences.theme = theme
            for (loading, sense) in scenarios {
                let tray = LookupTrayView(
                    appState: appState,
                    result: lookup,
                    history: LookupHistory(entries: [LookupItem(surfaceForm: "form", lemma: "form")]),
                    contextualSense: sense,
                    isContextualSenseLoading: loading,
                    onRetryContextualSense: {},
                    onSelectFallbackPhrase: { _ in },
                    selectionMode: .word,
                    availableWidth: 720,
                    onSelectHistoryIndex: { _ in },
                    onGoBack: {},
                    onLookupChained: { _ in },
                    onRefreshLookup: { _ in },
                    onClose: {}
                )
                let hosting = NSHostingView(rootView: tray.frame(width: 720))
                window.contentView = hosting
                window.layoutIfNeeded()
                hosting.layoutSubtreeIfNeeded()
                XCTAssertGreaterThan(hosting.fittingSize.height, 80)
            }
        }
    }
}
