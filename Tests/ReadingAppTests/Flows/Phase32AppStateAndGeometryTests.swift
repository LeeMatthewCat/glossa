import Foundation
import CoreGraphics
import XCTest
@testable import ReadingApp
@testable import ReadingCore

private final class StubPhase32AITransport: AIHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [URLRequest] = []
    private let handler: @Sendable (URLRequest) async throws -> AIHTTPResponse

    init(handler: @escaping @Sendable (URLRequest) async throws -> AIHTTPResponse) {
        self.handler = handler
    }

    var requests: [URLRequest] {
        lock.withLock { _requests }
    }

    func send(_ request: URLRequest) async throws -> AIHTTPResponse {
        lock.withLock { _requests.append(request) }
        return try await handler(request)
    }
}

@MainActor
final class Phase32AppStateAndGeometryTests: XCTestCase {

    // MARK: - #66, #67, #68 AppState Four-Tier Arbitration, Capsule Switch & Toggle

    func testAppStateFourTierTapArbitrationCapsuleSwitchAndPhraseToggleImmediateEffect() async throws {
        let transport = StubPhase32AITransport { req in
            let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if body.contains("Target Pronoun:") {
                let payload = #"{"kind":"span","target_focus_index":1,"target_word_positions":[3,4,5],"target_text":"a race condition","summary_zh":"指前文提到的競態條件。"}"#
                let escaped = String(data: try JSONEncoder().encode(payload), encoding: .utf8)!
                return AIHTTPResponse(statusCode: 200, data: Data(#"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}]}"#.utf8))
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let userDB = try UserDatabase(path: ":memory:")
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
        let service = ReadingService(userDB: userDB, aiTransport: transport, apiKeyStore: keyStore)
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash", inputTokenLimit: 128_000))
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-decision-1", inputTokenLimit: 128_000), queue: .decision)

        let article = try service.importArticle(
            title: "Resilient Systems",
            rawBody: """
            The compiler flagged a race condition, and it halted the release. Junior engineers take his generous mentorship for granted. Elena came up with a checklist for Machine Learning pipelines.
            """
        )

        // Seed phrase & proper noun caches
        _ = try userDB.upsertPhraseScanChunk(ArticlePhraseScanChunk(
            articleId: article.id,
            chunkStartIndex: 0,
            chunkEndIndex: 3,
            phrases: [
                DetectedPhrase(
                    focusIndex: 2,
                    lemma: "take ... for granted",
                    displayForm: "take ... for granted",
                    isDiscontinuous: true,
                    wordPositions: [2, 6, 7],
                    provider: "google",
                    modelId: "gemini-2.5-flash"
                ),
                DetectedPhrase(
                    focusIndex: 3,
                    lemma: "come up",
                    wordPositions: [1, 2],
                    provider: "google",
                    modelId: "gemini-2.5-flash"
                ),
                DetectedPhrase(
                    focusIndex: 3,
                    lemma: "come up with",
                    wordPositions: [1, 2, 3],
                    provider: "google",
                    modelId: "gemini-2.5-flash"
                ),
                DetectedPhrase(
                    focusIndex: 3,
                    lemma: "for machine learning",
                    wordPositions: [6, 7, 8],
                    provider: "google",
                    modelId: "gemini-2.5-flash"
                )
            ],
            provider: "google",
            modelId: "gemini-2.5-flash"
        ))
        _ = try userDB.upsertProperNounDetectionCache(ArticleProperNounDetectionCache(
            articleId: article.id,
            decisionModel: "gemini-decision-1",
            detected: [DetectedProperNoun(term: "Machine Learning", lemma: "machine learning", unitIndices: [3])]
        ))

        // 1. Proper Noun beats Phrase
        let u3Tokens = service.tokenize(unit: article.focusUnits[3])
        let machineTok = try XCTUnwrap(u3Tokens.first(where: { $0.normalizedWord == "machine" }))
        let selProper = appState.selectReaderToken(articleId: article.id, focusIndex: 3, tokens: u3Tokens, tokenId: machineTok.id)
        XCTAssertEqual(selProper?.mode, .properNoun)
        XCTAssertEqual(selProper?.activeSpan.matchedLemma, "machine learning")

        // 2. Longest Phrase beats shorter overlapping phrase & supports 1-click capsule switch without re-scanning
        let upTok = try XCTUnwrap(u3Tokens.first(where: { $0.normalizedWord == "up" }))
        let selPhrase = appState.selectReaderToken(articleId: article.id, focusIndex: 3, tokens: u3Tokens, tokenId: upTok.id)
        XCTAssertEqual(selPhrase?.mode, .phrase)
        XCTAssertEqual(selPhrase?.matchedPhrase?.lemma, "come up with")
        XCTAssertEqual(selPhrase?.selectedTokenIds.count, 3)

        let reqsBeforeSwitch = transport.requests.count
        appState.switchReaderSelectionMode(to: .word)
        XCTAssertEqual(appState.readerSelection?.mode, .word)
        XCTAssertEqual(appState.readerSelection?.selectedTokenIds, [upTok.id])
        XCTAssertEqual(transport.requests.count, reqsBeforeSwitch, "Switching capsule must not trigger network scan")

        appState.switchReaderSelectionMode(to: .phrase)
        XCTAssertEqual(appState.readerSelection?.mode, .phrase)
        XCTAssertEqual(appState.readerSelection?.selectedTokenIds.count, 3)

        // 3. Discontinuous phrase: bridge token IDs populated in phrase mode and cleared when switching to word mode
        let u2Tokens = service.tokenize(unit: article.focusUnits[2])
        let grantedTok = try XCTUnwrap(u2Tokens.first(where: { $0.normalizedWord == "granted" }))
        let selDisc = appState.selectReaderToken(articleId: article.id, focusIndex: 2, tokens: u2Tokens, tokenId: grantedTok.id)
        XCTAssertEqual(selDisc?.mode, .phrase)
        XCTAssertEqual(selDisc?.matchedPhrase?.lemma, "take ... for granted")
        XCTAssertEqual(selDisc?.activeBridgeTokenIds.count, 3)

        appState.switchReaderSelectionMode(to: .word)
        XCTAssertTrue(appState.readerSelection?.activeBridgeTokenIds.isEmpty == true)

        // 4. Turning OFF phrase detection immediately downgrades/suppresses cached phrases
        appState.switchReaderSelectionMode(to: .phrase)
        appState.setPhraseDetectionEnabled(false)
        XCTAssertFalse(appState.aiSettings.phraseDetectionEnabled)
        XCTAssertFalse(try service.getAISettingsConfig().phraseDetectionEnabled)
        XCTAssertEqual(appState.readerSelection?.mode, .word, "Disabling phrase toggle must immediately downgrade active phrase selection")

        let selAfterOff = appState.selectReaderToken(articleId: article.id, focusIndex: 2, tokens: u2Tokens, tokenId: grantedTok.id)
        XCTAssertEqual(selAfterOff?.mode, .word)
        XCTAssertNil(selAfterOff?.matchedPhrase)

        // 5. Whitelisted pronoun triggers coreference mode and loads resolution
        let u1Tokens = service.tokenize(unit: article.focusUnits[1])
        let itTok = try XCTUnwrap(u1Tokens.first(where: { $0.normalizedWord == "it" }))
        let selCoref = appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: u1Tokens, tokenId: itTok.id)
        XCTAssertEqual(selCoref?.mode, .coreference)
        let resolved = await appState.resolveActiveCoreference(articleId: article.id, focusIndex: 1, wordIndex: try XCTUnwrap(selCoref?.tappedWordIndex))
        XCTAssertEqual(resolved?.targetText, "a race condition")
        XCTAssertEqual(appState.readerSelection?.coreferenceResolution?.targetText, "a race condition")
    }

    // MARK: - Manual Multi-Word Expansion (0ms Immediate Selection + 500ms Debounce Cancels Prior Task)

    func testAppStateManualExpandImmediateUIAndDebouncedAICancelsPriorRequest() async throws {
        let transport = StubPhase32AITransport { req in
            let body = req.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if body.contains("Target Word: tight release deadlines") {
                let ok = #"{"candidates":[{"content":{"parts":[{"text":"{\"pos\":\"片\",\"sense\":\"緊迫的發布期限\"}"}]}}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
            }
            return AIHTTPResponse(statusCode: 500, data: Data())
        }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"])
        let service = ReadingService(userDB: try UserDatabase(path: ":memory:"), aiTransport: transport, apiKeyStore: keyStore)
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash"))

        let article = try service.importArticle(title: "Release", rawBody: "Teams face tight release deadlines every quarter.")
        let tokens = service.tokenize(unit: article.focusUnits[1])
        let tightTok = try XCTUnwrap(tokens.first(where: { $0.normalizedWord == "tight" }))

        _ = appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: tokens, tokenId: tightTok.id)

        // Rapidly expand twice within 20ms (using 120ms debounce window in test; production default is 500ms)
        appState.expandReaderManualSelection(
            articleId: article.id,
            focusIndex: 1,
            tokens: tokens,
            direction: .right,
            debounceNanoseconds: 120_000_000
        )
        XCTAssertEqual(appState.readerSelection?.activeSpan.surfaceText, "tight release")
        XCTAssertEqual(appState.readerSelection?.isManualExpandPending, true)
        XCTAssertEqual(transport.requests.count, 0, "AI call must wait for debounce")

        try await Task.sleep(nanoseconds: 25_000_000)

        appState.expandReaderManualSelection(
            articleId: article.id,
            focusIndex: 1,
            tokens: tokens,
            direction: .right,
            debounceNanoseconds: 120_000_000
        )
        XCTAssertEqual(appState.readerSelection?.activeSpan.surfaceText, "tight release deadlines")
        XCTAssertEqual(appState.readerSelection?.isManualExpandPending, true)
        XCTAssertEqual(transport.requests.count, 0, "Previous debounce timer must be cancelled")

        // Wait past 120ms debounce window
        try await Task.sleep(nanoseconds: 240_000_000)

        XCTAssertEqual(transport.requests.count, 1, "Only the final expanded span should trigger 1 AI request")
        XCTAssertEqual(appState.readerSelection?.isManualExpandPending, false)
        XCTAssertEqual(appState.readerSelection?.manualContextualSense?.senseZh, "緊迫的發布期限")
    }

    // MARK: - #67, #68, #70 Pure Connector Geometry & Far-Coreference 4-State Visibility Machine

    func testCoreferenceVisibilityStateMachineFourStatesLabelTruncationAndConnectorGeometry() {
        let stageHeight: CGFloat = 600
        let leftGutterX: CGFloat = 180

        // 1. Both visible — Same-line top flat bracket with arrow
        let sameLine = CoreferenceOverlayPlanner.plan(
            pronounRect: CGRect(x: 420, y: 200, width: 24, height: 24),
            targetFirstLineRect: CGRect(x: 240, y: 200, width: 140, height: 24),
            targetBoundingRect: CGRect(x: 240, y: 200, width: 140, height: 24),
            isSingleLineTarget: true,
            sameUnit: true,
            stageHeight: stageHeight,
            leftGutterX: leftGutterX,
            pronounWord: "it",
            targetText: "a subtle race condition"
        )
        XCTAssertEqual(sameLine.visibility, .bothVisible)
        XCTAssertEqual(sameLine.connectorStyle, .sameLineTopBracket)
        XCTAssertTrue(sameLine.showsArrowhead)
        XCTAssertNil(sameLine.topEdgeButton)
        XCTAssertNil(sameLine.bottomEdgeButton)

        // 2. Both visible — Adjacent line in same unit with tight gap (< 16pt) omits arrowhead
        let adjTight = CoreferenceOverlayPlanner.plan(
            pronounRect: CGRect(x: 300, y: 236, width: 28, height: 24),
            targetFirstLineRect: CGRect(x: 220, y: 200, width: 200, height: 24), // gap = 236 - 224 = 12 < 16
            targetBoundingRect: CGRect(x: 220, y: 200, width: 200, height: 24),
            isSingleLineTarget: true,
            sameUnit: true,
            stageHeight: stageHeight,
            leftGutterX: leftGutterX,
            pronounWord: "which",
            targetText: "automated alerts had been muted"
        )
        XCTAssertEqual(adjTight.connectorStyle, .adjacentLineGap)
        XCTAssertFalse(adjTight.showsArrowhead, "Gap < 16pt must omit arrowhead")

        // Adjacent line with >= 16pt gap includes arrowhead
        let adjRoomy = CoreferenceOverlayPlanner.plan(
            pronounRect: CGRect(x: 300, y: 244, width: 28, height: 24),
            targetFirstLineRect: CGRect(x: 220, y: 200, width: 200, height: 24), // gap = 244 - 224 = 20 >= 16
            targetBoundingRect: CGRect(x: 220, y: 200, width: 200, height: 24),
            isSingleLineTarget: true,
            sameUnit: true,
            stageHeight: stageHeight,
            leftGutterX: leftGutterX,
            pronounWord: "which",
            targetText: "automated alerts had been muted"
        )
        XCTAssertEqual(adjRoomy.connectorStyle, .adjacentLineGap)
        XCTAssertTrue(adjRoomy.showsArrowhead)

        // 3. State 2: pronVisible && !targetVisible (target above) -> fading dashed line + top circular arrow with targetText
        let pronOnly = CoreferenceOverlayPlanner.plan(
            pronounRect: CGRect(x: 260, y: 380, width: 32, height: 24),
            targetFirstLineRect: CGRect(x: 260, y: -180, width: 220, height: 24),
            targetBoundingRect: CGRect(x: 260, y: -180, width: 220, height: 24),
            isSingleLineTarget: true,
            sameUnit: false,
            stageHeight: stageHeight,
            leftGutterX: leftGutterX,
            pronounWord: "this",
            targetText: "the zero-downtime migration protocol"
        )
        XCTAssertEqual(pronOnly.visibility, .pronounOnlyVisible)
        XCTAssertEqual(pronOnly.connectorStyle, .fadingDashedToEdge)
        XCTAssertEqual(pronOnly.topEdgeButton?.kind, .target)
        XCTAssertEqual(pronOnly.topEdgeButton?.wordText, "the zero-downtime migration protocol")
        XCTAssertEqual(pronOnly.topEdgeButton?.centerX, leftGutterX)
        XCTAssertEqual(pronOnly.topEdgeButton?.maxLabelWidth, 146) // 180 - 34 = 146
        XCTAssertNil(pronOnly.bottomEdgeButton)

        // 4. State 3: !pronVisible && targetVisible (pronoun below) -> fading dashed line + bottom return arrow with pronounWord
        let targetOnly = CoreferenceOverlayPlanner.plan(
            pronounRect: CGRect(x: 260, y: 780, width: 32, height: 24),
            targetFirstLineRect: CGRect(x: 260, y: 120, width: 220, height: 24),
            targetBoundingRect: CGRect(x: 260, y: 120, width: 220, height: 24),
            isSingleLineTarget: true,
            sameUnit: false,
            stageHeight: stageHeight,
            leftGutterX: leftGutterX,
            pronounWord: "this",
            targetText: "the zero-downtime migration protocol"
        )
        XCTAssertEqual(targetOnly.visibility, .targetOnlyVisible)
        XCTAssertEqual(targetOnly.connectorStyle, .fadingDashedToEdge)
        XCTAssertNil(targetOnly.topEdgeButton)
        XCTAssertEqual(targetOnly.bottomEdgeButton?.kind, .origin)
        XCTAssertEqual(targetOnly.bottomEdgeButton?.wordText, "this")

        // 5. State 4: !pronVisible && !targetVisible (straddling viewport) -> continuous dashed rail + BOTH edge buttons
        let bothOff = CoreferenceOverlayPlanner.plan(
            pronounRect: CGRect(x: 260, y: 820, width: 32, height: 24),
            targetFirstLineRect: CGRect(x: 260, y: -220, width: 220, height: 24),
            targetBoundingRect: CGRect(x: 260, y: -220, width: 220, height: 24),
            isSingleLineTarget: true,
            sameUnit: false,
            stageHeight: stageHeight,
            leftGutterX: leftGutterX,
            pronounWord: "this",
            targetText: "the zero-downtime migration protocol"
        )
        XCTAssertEqual(bothOff.visibility, .bothOffscreen)
        XCTAssertEqual(bothOff.connectorStyle, .dashedRail)
        XCTAssertEqual(bothOff.topEdgeButton?.kind, .target)
        XCTAssertEqual(bothOff.bottomEdgeButton?.kind, .origin)

        // 6. Narrow left gutter automatically hides label text (keeps circular arrow button)
        let narrow = CoreferenceOverlayPlanner.plan(
            pronounRect: CGRect(x: 120, y: 380, width: 32, height: 24),
            targetFirstLineRect: CGRect(x: 120, y: -180, width: 160, height: 24),
            targetBoundingRect: CGRect(x: 120, y: -180, width: 160, height: 24),
            isSingleLineTarget: true,
            sameUnit: false,
            stageHeight: stageHeight,
            leftGutterX: 60, // availW = 26 < 52 -> hide label
            pronounWord: "this",
            targetText: "the zero-downtime migration protocol"
        )
        XCTAssertNotNil(narrow.topEdgeButton)
        XCTAssertNil(narrow.topEdgeButton?.maxLabelWidth, "Narrow gutter must hide text label while preserving circular arrow")

        // 7. Discontinuous phrase connector geometry (same-line U-bracket vs wrapped inter-line gap)
        let sameLinePhrase = DiscontinuousPhraseConnectorPlanner.plan(
            leftRect: CGRect(x: 200, y: 100, width: 42, height: 24),
            rightRect: CGRect(x: 380, y: 100, width: 96, height: 24)
        )
        XCTAssertEqual(sameLinePhrase.kind, .sameLineUnderBracket)
        XCTAssertEqual(sameLinePhrase.points.count, 4)

        let wrappedPhrase = DiscontinuousPhraseConnectorPlanner.plan(
            leftRect: CGRect(x: 520, y: 100, width: 42, height: 24),
            rightRect: CGRect(x: 180, y: 140, width: 96, height: 24)
        )
        XCTAssertEqual(wrappedPhrase.kind, .wrappedInterLineGap)
        XCTAssertEqual(wrappedPhrase.points.count, 4)
        XCTAssertEqual(wrappedPhrase.points[1].y, (124 + 140) / 2, accuracy: 0.5)

        // 8. Cross-sentence co-framing block-centering math (includes expanded LookupTray height)
        let coFrame = CoreferenceScrollPlanner.evaluate(
            focusCardRect: CGRect(x: 80, y: 420, width: 800, height: 240), // includes tall LookupTray
            targetCardRect: CGRect(x: 80, y: 260, width: 800, height: 60),
            stageHeight: 600
        )
        // Combined block [260..660] height = 400 <= 544 -> fits, needs centering with focus card near bottom half
        if case .coFrameCenter(let anchorY) = coFrame {
            XCTAssertGreaterThan(anchorY, 0.55)
            XCTAssertLessThan(anchorY, 0.90)
        } else {
            XCTFail("Expected coFrameCenter, got \(coFrame)")
        }

        let tooFar = CoreferenceScrollPlanner.evaluate(
            focusCardRect: CGRect(x: 80, y: 900, width: 800, height: 240),
            targetCardRect: CGRect(x: 80, y: 100, width: 800, height: 60),
            stageHeight: 600
        )
        XCTAssertEqual(tooFar, .tooFarToCoFrame)
    }
}
