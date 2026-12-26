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

    // MARK: - 9. Variant A Inline Quota Notice Planner & Render Smoke Test

    func testVariantAQuotaNoticeShownOnlyWhenIdleWithoutContextualSense() {
        let retryAt = Date().addingTimeInterval(25)

        let coolingPlan = LookupContextualPresentationPlanner.plan(
            definitions: sampleDefinitions,
            source: .offlineReference,
            contextualSense: nil,
            isLoading: false,
            quotaNotice: .coolingDown(retryAt: retryAt),
            isExpanded: false,
            selectionMode: .word,
            hasTopPhraseSwitch: false,
            canRetry: true
        )
        XCTAssertFalse(coolingPlan.showLoadingRow)
        XCTAssertEqual(coolingPlan.quotaNotice, .coolingDown(retryAt: retryAt))

        let exhaustedPlan = LookupContextualPresentationPlanner.plan(
            definitions: sampleDefinitions,
            source: .offlineReference,
            contextualSense: nil,
            isLoading: false,
            quotaNotice: .dailyExhausted,
            isExpanded: false,
            selectionMode: .word,
            hasTopPhraseSwitch: false,
            canRetry: true
        )
        XCTAssertEqual(exhaustedPlan.quotaNotice, .dailyExhausted)

        let failedPlan = LookupContextualPresentationPlanner.plan(
            definitions: sampleDefinitions,
            source: .offlineReference,
            contextualSense: nil,
            isLoading: false,
            quotaNotice: .failed(reason: "模型回傳內容為空"),
            isExpanded: false,
            selectionMode: .word,
            hasTopPhraseSwitch: false,
            canRetry: true
        )
        XCTAssertEqual(failedPlan.quotaNotice, .failed(reason: "模型回傳內容為空"))

        // Loading suppresses quota notice
        let loadingPlan = LookupContextualPresentationPlanner.plan(
            definitions: sampleDefinitions,
            source: .offlineReference,
            contextualSense: nil,
            isLoading: true,
            quotaNotice: .coolingDown(retryAt: retryAt),
            isExpanded: false,
            selectionMode: .word,
            hasTopPhraseSwitch: false,
            canRetry: true
        )
        XCTAssertTrue(loadingPlan.showLoadingRow)
        XCTAssertEqual(loadingPlan.quotaNotice, .none)

        // Resolved contextual sense suppresses quota notice
        let resolvedPlan = LookupContextualPresentationPlanner.plan(
            definitions: sampleDefinitions,
            source: .offlineReference,
            contextualSense: makeSense(matchKind: .exactMatch, matchedIndex: 0),
            isLoading: false,
            quotaNotice: .dailyExhausted,
            isExpanded: false,
            selectionMode: .word,
            hasTopPhraseSwitch: false,
            canRetry: true
        )
        XCTAssertEqual(resolvedPlan.quotaNotice, .none)
    }

    // MARK: - 10. Phase 7-4 (#186): All 8 States Preserve Examples, Related Words, Toolbar & Word-Root Drawer

    private func resolveSampleReferenceDBPath() throws -> String {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("data/sample_reference.sqlite")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate.path
            }
            dir = dir.deletingLastPathComponent()
        }
        throw NSError(
            domain: "Phase74LookupWhiteBoxTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate data/sample_reference.sqlite"]
        )
    }

    func testAllEightPhase74StatesPreserveExamplesRelatedWordsToolbarAndDrawerAcrossThemes() throws {
        let refDict = try ReferenceDictionary(path: try resolveSampleReferenceDBPath())
        let service = ReadingService(userDB: try UserDatabase(path: ":memory:"), referenceDictionary: refDict)
        let appState = AppState(service: service)

        // Collect `reject` so familiarity segmented control + tag editor render in active-word states
        let activeReject = try service.collectActiveWord(lemma: "reject", displayForm: "reject")
        _ = try service.addTag("精讀", toLemma: "reject", isProperNoun: false)

        let wordExamples = [
            DictionaryExample(en: "The committee decided to reject the proposal.", zh: "委員會決定否決這項提案。"),
            DictionaryExample(en: "She rejected every compromise offered.", zh: "她拒絕了所有提出的妥協方案。")
        ]
        let wordRelated = RelatedWordGroups(
            posFamily: [RelatedWordItem(lemma: "rejection", english: "rejection", zhBrief: "拒絕；駁回", pos: "名", relationType: .posFamily)],
            synonyms: [RelatedWordItem(lemma: "decline", english: "decline", zhBrief: "婉拒", pos: "動", relationType: .synonym)]
        )
        let wordEntry = DictionaryEntry(
            lemma: "reject",
            ipa: "/rɪˈdʒekt/",
            primaryPos: "動",
            zhBrief: "拒絕；駁回",
            definitions: sampleDefinitions,
            examples: wordExamples,
            inflections: [DictionaryInflection(label: "過去式", form: "rejected")],
            wordFreq: 850,
            relatedGroups: wordRelated,
            source: .offlineReference
        )
        let activeWordLookup = WordLookupResult(
            surfaceForm: "reject",
            lemma: "reject",
            inflectionLabel: nil,
            dictionaryEntry: wordEntry,
            generalEntry: activeReject,
            properNounEntry: nil,
            isIgnored: false,
            extendedSourceLemma: nil,
            counterpartInfo: nil,
            showingProperNoun: false,
            generalTags: ["精讀"]
        )

        let phraseExamples = [
            DictionaryExample(en: "It was a lot of information to take in at once.", zh: "一次要吸收的資訊太多了。")
        ]
        let phraseRelated = RelatedWordGroups(
            synonyms: [RelatedWordItem(lemma: "absorb", english: "absorb", zhBrief: "吸收", pos: "動", relationType: .synonym)]
        )
        let phraseEntry = DictionaryEntry(
            lemma: "take in",
            ipa: "/teɪk ɪn/",
            primaryPos: "片",
            zhBrief: "吸收；領會；接納",
            definitions: [
                DictionaryDefinition(pos: "片", zh: "吸收；領會；接納（觀點或資訊）", en: "absorb or understand"),
                DictionaryDefinition(pos: "片", zh: "收留；欺騙；改小（衣物）", en: "deceive or make smaller")
            ],
            examples: phraseExamples,
            inflections: [],
            wordFreq: 500,
            relatedGroups: phraseRelated,
            source: .offlineReference
        )
        let phraseLookup = WordLookupResult(
            surfaceForm: "take in",
            lemma: "take in",
            inflectionLabel: nil,
            dictionaryEntry: phraseEntry,
            generalEntry: nil,
            properNounEntry: nil,
            isIgnored: false,
            extendedSourceLemma: nil,
            counterpartInfo: nil,
            showingProperNoun: false
        )

        // Verify target highlighting works in both single-word (with inflection) and multi-word phrase examples
        let wordTokens = service.tokenize(wordExamples[1].en)
        let highlightedWordIds = ExampleHighlightHelper.matchedEnglishTokenIds(
            tokens: wordTokens,
            lemma: "reject",
            surfaceForms: ["reject"],
            inflections: ["rejected"],
            resolveLemma: { service.resolveLemma(for: $0).lemma }
        )
        XCTAssertEqual(
            wordTokens.filter { highlightedWordIds.contains($0.id) }.map(\.text),
            ["rejected"]
        )

        let phraseTokens = service.tokenize(phraseExamples[0].en)
        let highlightedPhraseIds = ExampleHighlightHelper.matchedEnglishTokenIds(
            tokens: phraseTokens,
            lemma: "take in",
            surfaceForms: ["take in"],
            inflections: [],
            resolveLemma: { service.resolveLemma(for: $0).lemma }
        )
        XCTAssertEqual(
            phraseTokens.filter { highlightedPhraseIds.contains($0.id) }.map(\.text),
            ["take", "in"]
        )

        let detectedTakeIn = DetectedPhrase(
            focusIndex: 1,
            lemma: "take in",
            displayForm: "take in",
            isDiscontinuous: false,
            wordPositions: [4, 5],
            provider: "offline",
            modelId: "layer1-dict"
        )

        struct StateFixture {
            let name: String
            let result: WordLookupResult
            let isLoading: Bool
            let sense: ContextualWordSense?
            let mode: ReadingTapMode
            let matchedPhrase: DetectedPhrase?
            let expandWordRoot: Bool
        }

        let allEightStates: [StateFixture] = [
            StateFixture(name: "stateLoading", result: activeWordLookup, isLoading: true, sense: nil, mode: .word, matchedPhrase: nil, expandWordRoot: false),
            StateFixture(name: "stateExactMatch", result: activeWordLookup, isLoading: false, sense: makeSense(matchKind: .exactMatch, matchedIndex: 2), mode: .word, matchedPhrase: nil, expandWordRoot: true),
            StateFixture(name: "statePartialNuance", result: activeWordLookup, isLoading: false, sense: makeSense(matchKind: .partialNuance, matchedIndex: 1, senseZh: "當句微調釋義"), mode: .word, matchedPhrase: nil, expandWordRoot: false),
            StateFixture(name: "stateNewSense", result: activeWordLookup, isLoading: false, sense: makeSense(matchKind: .newSense, pos: "名", senseZh: "時期、當年"), mode: .word, matchedPhrase: nil, expandWordRoot: false),
            StateFixture(name: "statePhraseMerged", result: phraseLookup, isLoading: false, sense: makeSense(matchKind: .exactMatch, matchedIndex: 0, pos: "片", senseZh: "吸收；領會；接納"), mode: .phrase, matchedPhrase: detectedTakeIn, expandWordRoot: false),
            StateFixture(name: "statePhraseLateAI", result: activeWordLookup, isLoading: false, sense: makeSense(matchKind: .exactMatch, matchedIndex: 0), mode: .word, matchedPhrase: detectedTakeIn, expandWordRoot: false),
            StateFixture(name: "statePhraseFallback", result: activeWordLookup, isLoading: false, sense: makeSense(matchKind: .newSense, pos: "動", senseZh: "吸收、接納", fallbackPhrase: ContextualFallbackPhrase(displayForm: "take in", lemma: "take in")), mode: .word, matchedPhrase: nil, expandWordRoot: false),
            StateFixture(name: "stateOffline", result: activeWordLookup, isLoading: false, sense: nil, mode: .word, matchedPhrase: nil, expandWordRoot: false)
        ]

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 760),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }

        var collapsedHeight: CGFloat = 0
        var expandedDrawerHeight: CGFloat = 0

        for theme in [AppTheme.paper, .light, .dark] {
            appState.preferences.theme = theme
            for fixture in allEightStates {
                appState.loadWordRootDrawer(forLemma: fixture.result.lemma, in: .readerLookup)
                if fixture.expandWordRoot {
                    appState.toggleWordRootDrawerExpanded(in: .readerLookup)
                    XCTAssertTrue(appState.readerWordRootDrawer.isExpanded)
                } else if fixture.mode == .phrase {
                    XCTAssertFalse(appState.readerWordRootDrawer.isVisible, "Multi-word phrase must hide word-root drawer")
                }

                let tray = LookupTrayView(
                    appState: appState,
                    result: fixture.result,
                    history: LookupHistory(entries: [LookupItem(surfaceForm: fixture.result.surfaceForm, lemma: fixture.result.lemma)]),
                    contextualSense: fixture.sense,
                    isContextualSenseLoading: fixture.isLoading,
                    canRetryContextualSense: true,
                    onRetryContextualSense: {},
                    onSelectFallbackPhrase: { _ in },
                    selectionMode: fixture.mode,
                    matchedPhrase: fixture.matchedPhrase,
                    clickedWordText: "take",
                    canExpandLeft: true,
                    canExpandRight: true,
                    availableWidth: 940,
                    onSelectHistoryIndex: { _ in },
                    onGoBack: {},
                    onLookupChained: { _ in },
                    onRefreshLookup: { _ in },
                    onSwitchSelectionMode: { _ in },
                    onExpandSelection: { _ in },
                    onClose: {}
                )
                let hosting = NSHostingView(rootView: tray.frame(width: 940))
                window.contentView = hosting
                window.layoutIfNeeded()
                hosting.layoutSubtreeIfNeeded()

                if fixture.expandWordRoot {
                    // Expand after initial appear (which resets to collapsed by design)
                    let staleToken = UUID()
                    appState.resetWordRootDrawer(in: .readerLookup, ownerToken: staleToken)
                    XCTAssertTrue(appState.readerWordRootDrawer.isVisible)
                    appState.toggleWordRootDrawerExpanded(in: .readerLookup)
                    XCTAssertTrue(appState.readerWordRootDrawer.isExpanded)
                    window.layoutIfNeeded()
                    hosting.layoutSubtreeIfNeeded()
                }

                let height = hosting.fittingSize.height
                XCTAssertGreaterThan(height, 140, "\(fixture.name) in \(theme) must render with examples, related words, and toolbar")
                if theme == .paper {
                    if fixture.name == "stateOffline" { collapsedHeight = height }
                    if fixture.name == "stateExactMatch" { expandedDrawerHeight = height }
                }
            }
        }

        XCTAssertGreaterThan(
            expandedDrawerHeight,
            collapsedHeight + 40,
            "#stateExactMatch with expanded word-root drawer should expand tray height beyond collapsed state"
        )
    }

    // MARK: - 11. Phase 7-4 (#187): Shared Inline AI Status Notice Row & Retry Capsule Button

    func testSharedInlineNoticeRowAndRetryCapsuleRenderAcrossAllQuotaStatesAndThemes() {
        let retryAt = Date().addingTimeInterval(18)
        let notices: [(String, LookupContextualQuotaNotice)] = [
            ("coolingDown", .coolingDown(retryAt: retryAt)),
            ("dailyExhausted", .dailyExhausted),
            ("failedWithReason", .failed(reason: "模型回傳內容為空")),
            ("failedEmptyReason", .failed(reason: ""))
        ]

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 320),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )

        for theme in AppTheme.allCases {
            let palette = ThemePalette.forTheme(theme)

            // Direct smoke test of shared inline notice row + retry capsule
            let sharedRow = LookupInlineNoticeRow(
                systemImage: "clock",
                iconColor: palette.hlLearningInk,
                message: "AI 額度冷卻中，約 18 秒後自動判斷…",
                messageColor: palette.hlLearningInk,
                monospacedDigits: true
            ) {
                LookupInlineRetryCapsuleButton(
                    palette: palette,
                    helpText: "立即重新嘗試 AI 語意判斷",
                    action: {}
                )
            }
            let rowHost = NSHostingView(rootView: sharedRow.frame(width: 560))
            window.contentView = rowHost
            window.layoutIfNeeded()
            rowHost.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(rowHost.fittingSize.height, 18, "Shared inline notice row must render cleanly in \(theme)")

            // Render all 3 Variant A notice rows via LookupUnifiedDefinitionsView
            for (label, notice) in notices {
                let view = LookupUnifiedDefinitionsView(
                    definitions: sampleDefinitions,
                    source: .offlineReference,
                    contextualSense: nil,
                    isLoading: false,
                    quotaNotice: notice,
                    selectionMode: .word,
                    hasTopPhraseSwitch: false,
                    canRetry: true,
                    showEnglishDefinitions: false,
                    resetKey: "run-\(label)",
                    palette: palette,
                    onRetryContextualSense: {},
                    onOpenAISettings: {}
                )
                let host = NSHostingView(rootView: view.frame(width: 560))
                window.contentView = host
                window.layoutIfNeeded()
                host.layoutSubtreeIfNeeded()
                XCTAssertGreaterThan(host.fittingSize.height, 60, "Unified view with notice \(label) must render in \(theme)")
            }
        }
    }
}
