import AppKit
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

private final class StubPhase74LateAITransport: AIHTTPTransport, @unchecked Sendable {
    let lock = NSLock()
    var requests: [URLRequest] = []
    let handler: @Sendable (URLRequest) throws -> AIHTTPResponse

    init(handler: @escaping @Sendable (URLRequest) throws -> AIHTTPResponse) {
        self.handler = handler
    }

    private func record(_ request: URLRequest) {
        lock.withLock {
            requests.append(request)
        }
    }

    func send(_ request: URLRequest) async throws -> AIHTTPResponse {
        record(request)
        return try handler(request)
    }
}

@MainActor
final class Phase74PhraseSelectionAndLateAITests: XCTestCase {

    private func makeReferenceDictionaryWithTakeIn() throws -> ReferenceDictionary {
        let db = try SQLiteDatabase(path: ":memory:")
        try db.execute("""
            CREATE TABLE entries (
                lemma TEXT PRIMARY KEY,
                ipa TEXT NOT NULL DEFAULT '',
                primary_pos TEXT NOT NULL DEFAULT '',
                zh_brief TEXT NOT NULL DEFAULT '',
                definitions_json TEXT NOT NULL DEFAULT '[]',
                examples_json TEXT NOT NULL DEFAULT '[]',
                inflections_json TEXT NOT NULL DEFAULT '[]',
                word_freq INTEGER NOT NULL DEFAULT 0
            );
            CREATE TABLE inflections (
                form TEXT NOT NULL,
                lemma TEXT NOT NULL,
                form_label TEXT NOT NULL DEFAULT '',
                PRIMARY KEY (form, lemma)
            );
            CREATE TABLE relations (
                lemma TEXT NOT NULL,
                relation_type TEXT NOT NULL,
                related_lemma TEXT NOT NULL,
                sort_order INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (lemma, relation_type, related_lemma)
            );
        """)
        try db.execute("""
            INSERT INTO entries (lemma, ipa, primary_pos, zh_brief, definitions_json, word_freq)
            VALUES
              ('take in', '/teɪk ɪn/', '片', '吸收；領會；接納', '[{"pos":"片","zh":"吸收；領會；接納","en":"absorb or understand"}]', 500),
              ('take', '/teɪk/', '動', '拿；取', '[{"pos":"動","zh":"拿；取","en":"take hold of"}]', 1000);
            INSERT INTO inflections (form, lemma, form_label) VALUES ('took', 'take', '過去式');
        """)
        return ReferenceDictionary(database: db)
    }

    // MARK: - 1. Layer 1 0ms Contiguous Phrase Merged Selection & Offline Capsule Switching (#statePhraseMerged)

    func testContiguousOfflinePhraseMergesSelectionAtZeroMsAndSupportsOfflineCapsuleToggle() throws {
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try makeReferenceDictionaryWithTakeIn(),
            aiTransport: nil,
            apiKeyStore: InMemoryAPIKeyStore()
        )
        let appState = AppState(service: service)
        // Offline / AI phrase detection OFF
        XCTAssertFalse(appState.aiSettings.effectivePhraseDetectionEnabled)

        let article = try service.importArticle(
            title: "Skepticism",
            rawBody: "Keep a healthy dose of skepticism and take in different views."
        )
        let unit = article.focusUnits[1]
        let tokens = service.tokenize(unit: unit)
        let takeToken = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "take" }))
        let inToken = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "in" }))

        let selection = try XCTUnwrap(appState.selectReaderToken(
            articleId: article.id,
            focusIndex: unit.index,
            tokens: tokens,
            tokenId: takeToken.id
        ))

        XCTAssertEqual(selection.mode, .phrase)
        XCTAssertEqual(selection.matchedPhrase?.lemma, "take in")
        XCTAssertEqual(selection.matchedPhrase?.isDiscontinuous, false)
        XCTAssertEqual(selection.matchedPhrase?.contiguousSegments.count, 1)
        XCTAssertEqual(selection.matchedPhraseTokenIds, [takeToken.id, inToken.id])
        XCTAssertEqual(selection.selectedTokenIds, Set([takeToken.id, inToken.id]))
        XCTAssertEqual(selection.singleWordSpan.wordTokenIds, [takeToken.id])

        // Toggle seamlessly between word and phrase while offline
        appState.switchReaderSelectionMode(to: .word)
        XCTAssertEqual(appState.readerSelection?.mode, .word)
        XCTAssertEqual(appState.readerSelection?.selectedTokenIds, Set([takeToken.id]))
        XCTAssertEqual(appState.readerSelection?.matchedPhrase?.lemma, "take in")

        appState.switchReaderSelectionMode(to: .phrase)
        XCTAssertEqual(appState.readerSelection?.mode, .phrase)
        XCTAssertEqual(appState.readerSelection?.selectedTokenIds, Set([takeToken.id, inToken.id]))

        // Turning off AI phrase toggle must NOT downgrade an offline Layer 1 phrase
        appState.setPhraseDetectionEnabled(false)
        XCTAssertEqual(appState.readerSelection?.mode, .phrase)
        XCTAssertEqual(appState.readerSelection?.matchedPhrase?.lemma, "take in")
    }

    // MARK: - 2. Non-Invasive Late-AI Background Scan Update (#statePhraseLateAI)

    func testBackgroundLayer2ScanUpdatesCapsuleNonInvasivelyWithoutForcingModeSwitch() async throws {
        let transport = StubPhase74LateAITransport { _ in
            let payload = """
            {"phrases":[{"focus_index":1,"segments":["take","for granted"],"lemma":"take ... for granted"}]}
            """
            let escaped = String(data: try JSONEncoder().encode(payload), encoding: .utf8)!
            let responseJSON = #"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}]}"#
            return AIHTTPResponse(statusCode: 200, data: Data(responseJSON.utf8))
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try makeReferenceDictionaryWithTakeIn(),
            aiTransport: transport,
            apiKeyStore: keyStore
        )
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash"))

        let article = try service.importArticle(
            title: "Health",
            rawBody: "People often take good health for granted every day."
        )
        let unit = article.focusUnits[1]
        let tokens = service.tokenize(unit: unit)
        let takeToken = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "take" }))
        let forToken = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "for" }))
        let grantedToken = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "granted" }))

        // 1. User taps "take" BEFORE Layer 2 scan completes -> opens in single-word mode, no phrase yet
        let initial = try XCTUnwrap(appState.selectReaderToken(
            articleId: article.id,
            focusIndex: unit.index,
            tokens: tokens,
            tokenId: takeToken.id
        ))
        XCTAssertEqual(initial.mode, .word)
        XCTAssertNil(initial.matchedPhrase)
        XCTAssertEqual(initial.activeSpan, initial.singleWordSpan)

        // 2. Background Layer 2 5-sentence scan finishes while lookup tray is open
        let scanned = await appState.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: unit.index)
        XCTAssertEqual(scanned.map(\.lemma), ["take ... for granted"])

        // 3. Selection MUST remain in .word mode with untouched activeSpan, while matchedPhrase fades in
        let afterScan = try XCTUnwrap(appState.readerSelection)
        XCTAssertEqual(afterScan.mode, .word, "Background scan must NOT force-switch active lookup mode")
        XCTAssertEqual(afterScan.activeSpan, initial.singleWordSpan, "Active span must remain unchanged")
        XCTAssertEqual(afterScan.selectedTokenIds, Set([takeToken.id]))
        XCTAssertEqual(afterScan.matchedPhrase?.lemma, "take ... for granted")
        XCTAssertEqual(afterScan.matchedPhraseTokenIds, [takeToken.id, forToken.id, grantedToken.id])
        XCTAssertEqual(afterScan.matchedPhraseBridgeTokenIds.count, 2, "'good' and 'health' are bridge tokens")

        // 4. User clicks the newly faded-in phrase capsule -> cleanly switches to phrase mode
        appState.switchReaderSelectionMode(to: .phrase)
        let switched = try XCTUnwrap(appState.readerSelection)
        XCTAssertEqual(switched.mode, .phrase)
        XCTAssertEqual(switched.activeSpan.matchedLemma, "take ... for granted")
        XCTAssertEqual(switched.selectedTokenIds, Set([takeToken.id, forToken.id, grantedToken.id]))
        XCTAssertEqual(switched.activeBridgeTokenIds.count, 2)
    }

    // MARK: - 3. Reconcile Cleans Rejected Layer 1 Candidate Only in Word Mode (Never Yanks Active Phrase)

    func testReconcileDoesNotYankActivePhraseAndCleansRejectedCandidateInWordMode() async throws {
        let transport = StubPhase74LateAITransport { _ in
            let responseJSON = #"{"candidates":[{"content":{"parts":[{"text":"{\"phrases\":[]}"}]}}]}"#
            return AIHTTPResponse(statusCode: 200, data: Data(responseJSON.utf8))
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try makeReferenceDictionaryWithTakeIn(),
            aiTransport: transport,
            apiKeyStore: keyStore
        )
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash"))

        let article = try service.importArticle(
            title: "Reject Test",
            rawBody: "Please take in the boxes right now."
        )
        let unit = article.focusUnits[1]
        let tokens = service.tokenize(unit: unit)
        let takeToken = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "take" }))

        // Scenario A: User is actively reading in `.phrase` mode (matched by Layer 1) when AI rejects it
        let activePhraseSel = try XCTUnwrap(appState.selectReaderToken(
            articleId: article.id,
            focusIndex: unit.index,
            tokens: tokens,
            tokenId: takeToken.id
        ))
        XCTAssertEqual(activePhraseSel.mode, .phrase)

        _ = await appState.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: unit.index)
        XCTAssertEqual(appState.readerSelection?.mode, .phrase, "Must not yank active phrase view while user is reading it")
        XCTAssertEqual(appState.readerSelection?.matchedPhrase?.lemma, "take in")

        // Scenario B: User switches to `.word` mode; subsequent reconcile against audited empty cache cleans stale bar
        appState.switchReaderSelectionMode(to: .word)
        let didClean = appState.reconcileActiveSelectionWithScannedPhrases(articleId: article.id, tokensOverride: tokens)
        XCTAssertTrue(didClean)
        XCTAssertEqual(appState.readerSelection?.mode, .word)
        XCTAssertNil(appState.readerSelection?.matchedPhrase)
    }

    func testReconcileDoesNotDesyncActivePhraseWhenLayer2FindsDifferentLongerPhrase() async throws {
        let transport = StubPhase74LateAITransport { _ in
            let payload = """
            {"phrases":[{"focus_index":1,"text":"take in stride","lemma":"take in stride"}]}
            """
            let escaped = String(data: try JSONEncoder().encode(payload), encoding: .utf8)!
            let responseJSON = #"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}]}"#
            return AIHTTPResponse(statusCode: 200, data: Data(responseJSON.utf8))
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try makeReferenceDictionaryWithTakeIn(),
            aiTransport: transport,
            apiKeyStore: keyStore
        )
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash"))

        let article = try service.importArticle(
            title: "Stride",
            rawBody: "Great teams take in stride every unexpected setback."
        )
        let unit = article.focusUnits[1]
        let tokens = service.tokenize(unit: unit)
        let takeToken = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "take" }))

        // User tapped "take" -> Layer 1 opened `.phrase` mode for "take in"
        let initial = try XCTUnwrap(appState.selectReaderToken(
            articleId: article.id,
            focusIndex: unit.index,
            tokens: tokens,
            tokenId: takeToken.id
        ))
        XCTAssertEqual(initial.mode, .phrase)
        XCTAssertEqual(initial.matchedPhrase?.lemma, "take in")

        // Background Layer 2 discovers longer "take in stride" -> must NOT mutate active `.phrase` out from under open "take in" tray
        let scanned = await appState.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: unit.index)
        XCTAssertEqual(scanned.map(\.lemma), ["take in stride"])
        XCTAssertEqual(appState.readerSelection?.mode, .phrase)
        XCTAssertEqual(appState.readerSelection?.matchedPhrase?.lemma, "take in")
        XCTAssertEqual(appState.readerSelection?.matchedPhraseTokenIds, initial.matchedPhraseTokenIds)
    }

    // MARK: - 4. Render Smoke Test for #statePhraseMerged & #statePhraseLateAI Across Themes

    func testLookupTrayRendersPhraseMergedAndLateAIStatesAcrossThemes() throws {
        let refDict = try makeReferenceDictionaryWithTakeIn()
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: refDict
        )
        let appState = AppState(service: service)
        let phraseLookup = try service.lookupWord(surfaceForm: "take in", preferProperNoun: false)
        let wordLookup = try service.lookupWord(surfaceForm: "take", preferProperNoun: false)
        let phrase = DetectedPhrase(
            focusIndex: 1,
            lemma: "take in",
            displayForm: "take in",
            isDiscontinuous: false,
            wordPositions: [6, 7],
            provider: "offline",
            modelId: "layer1-dict"
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 480),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }

        for theme in [AppTheme.paper, .light, .dark] {
            appState.preferences.theme = theme
            // #statePhraseMerged (phrase active)
            let mergedTray = LookupTrayView(
                appState: appState,
                result: phraseLookup,
                history: LookupHistory(entries: [LookupItem(surfaceForm: "take in", lemma: "take in")]),
                selectionMode: .phrase,
                matchedPhrase: phrase,
                clickedWordText: "take",
                availableWidth: 720,
                onSelectHistoryIndex: { _ in },
                onGoBack: {},
                onLookupChained: { _ in },
                onRefreshLookup: { _ in },
                onSwitchSelectionMode: { _ in },
                onClose: {}
            )
            let h1 = NSHostingView(rootView: mergedTray.frame(width: 720))
            window.contentView = h1
            window.layoutIfNeeded()
            h1.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(h1.fittingSize.height, 80)

            // #statePhraseLateAI (word active, phrase capsule faded in)
            let lateAITray = LookupTrayView(
                appState: appState,
                result: wordLookup,
                history: LookupHistory(entries: [LookupItem(surfaceForm: "take", lemma: "take")]),
                selectionMode: .word,
                matchedPhrase: phrase,
                clickedWordText: "take",
                canExpandLeft: true,
                canExpandRight: true,
                availableWidth: 720,
                onSelectHistoryIndex: { _ in },
                onGoBack: {},
                onLookupChained: { _ in },
                onRefreshLookup: { _ in },
                onSwitchSelectionMode: { _ in },
                onExpandSelection: { _ in },
                onClose: {}
            )
            let h2 = NSHostingView(rootView: lateAITray.frame(width: 720))
            window.contentView = h2
            window.layoutIfNeeded()
            h2.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(h2.fittingSize.height, 80)
        }
    }
}
