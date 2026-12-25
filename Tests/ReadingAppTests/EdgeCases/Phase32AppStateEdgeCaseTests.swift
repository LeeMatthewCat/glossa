import CoreGraphics
import Foundation
import ReadingTestSupport
import XCTest
@testable import ReadingApp
@testable import ReadingCore

private final class EdgeCaseAppAITransport: AIHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _callCount = 0
    private let handler: @Sendable (URLRequest, Int) async throws -> AIHTTPResponse

    init(handler: @escaping @Sendable (URLRequest, Int) async throws -> AIHTTPResponse) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> AIHTTPResponse {
        let index: Int = lock.withLock {
            let current = _callCount
            _callCount += 1
            return current
        }
        return try await handler(request, index)
    }

    static func geminiTextResponse(_ text: String) throws -> AIHTTPResponse {
        let escaped = String(data: try JSONEncoder().encode(text), encoding: .utf8)!
        let body = #"{"candidates":[{"content":{"parts":[{"text":\#(escaped)}]}}]}"#
        return AIHTTPResponse(statusCode: 200, data: Data(body.utf8))
    }
}

/// 第 3-2 階段 AppState 與閱讀器視覺幾何防呆測試（#77 類別 4 — ReadingApp 層）。
@MainActor
final class Phase32AppStateEdgeCaseTests: XCTestCase {

    func testAppStateGracefullyDowngradesOnDirtyPhraseAndCoreferenceResponses() async throws {
        // 依序回傳：1) 畸形片語 JSON、2) 畸形指代 JSON、3) 負數與第 99 字指代索引、4) 不存在的目標句 99
        let payloads = [
            "not-valid-json {{{",
            "broken coref json ][",
            #"{"kind":"span","target_focus_index":1,"target_word_positions":[-4,99],"target_text":"phantom words","summary_zh":"越界索引"}"#,
            #"{"kind":"span","target_focus_index":99,"target_word_positions":[0,1],"target_text":"the compiler","summary_zh":"不存在的目標句"}"#
        ]

        let transport = EdgeCaseAppAITransport { _, idx in
            let text = idx < payloads.count ? payloads[idx] : "{}"
            return try EdgeCaseAppAITransport.geminiTextResponse(text)
        }

        let userDB = try UserDatabase(path: ":memory:")
        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-app-edge"])
        let service = ReadingService(userDB: userDB, aiTransport: transport, apiKeyStore: keyStore)
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash", inputTokenLimit: 16_384))

        let article = try service.importArticle(
            title: "Resilience",
            rawBody: "The compiler caught a bug, and it blocked the deploy cleanly."
        )

        // 1. 片語掃描收到畸形 JSON：回傳空陣列、不閃退
        let scanned = await appState.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        XCTAssertTrue(scanned.isEmpty)

        // 2. 點擊代名詞 "it" 後連續面對 3 種髒指代回應：皆安全降級為 `.word` 模式、停止載入狀態、不閃退
        let tokens = service.tokenize(unit: article.focusUnits[1])
        let itToken = try XCTUnwrap(tokens.first { $0.normalizedWord == "it" })

        for attempt in 1...3 {
            let selection = try XCTUnwrap(
                appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: tokens, tokenId: itToken.id)
            )
            XCTAssertEqual(selection.mode, .coreference, "第 \(attempt) 次點擊代名詞應先進入指代模式")
            XCTAssertTrue(selection.isCoreferenceLoading)

            let resolved = await appState.resolveActiveCoreference(
                articleId: article.id,
                focusIndex: 1,
                wordIndex: selection.tappedWordIndex
            )
            XCTAssertNil(resolved, "第 \(attempt) 次髒回應不可產出非法指代結果")
            XCTAssertEqual(appState.readerSelection?.isCoreferenceLoading, false)
            XCTAssertNil(appState.readerSelection?.coreferenceResolution)
            XCTAssertEqual(
                appState.readerSelection?.mode,
                .word,
                "第 \(attempt) 次指代釐清失敗或被過濾後，閱讀器必須優雅降級回單字查詞模式"
            )
        }

        // 3. 點擊不存在的 tokenId（負數與超大值）：安全回傳單字降級狀態而不閃退
        let negativeTap = appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: tokens, tokenId: -1)
        XCTAssertEqual(negativeTap?.mode, .word)
        let hugeTap = appState.selectReaderToken(articleId: article.id, focusIndex: 1, tokens: tokens, tokenId: 99_999)
        XCTAssertEqual(hugeTap?.mode, .word)
    }

    func testCoreferenceGeometryAndPathBuildersHandleDegenerateAndExtremeInputs() {
        // 1. 零寬高矩形、極窄留白、空文字、負視窗高度不應產生 NaN 或閃退
        let degeneratePlan = CoreferenceOverlayPlanner.plan(
            pronounRect: .zero,
            targetFirstLineRect: .zero,
            targetBoundingRect: .zero,
            isSingleLineTarget: false,
            sameUnit: true,
            stageHeight: 0,
            leftGutterX: 0,
            pronounWord: "",
            targetText: "   "
        )
        for pt in degeneratePlan.points {
            XCTAssertTrue(pt.x.isFinite && pt.y.isFinite, "折線座標不可出現 NaN 或無限大：\(pt)")
        }
        XCTAssertNil(CoreferenceOverlayPlanner.computeLabelMaxWidth(leftGutterX: 10, wordText: "it"))
        XCTAssertNil(CoreferenceOverlayPlanner.computeLabelMaxWidth(leftGutterX: 200, wordText: "   "))

        // 2. 捲動同框計算遇上負高度與超大目標矩形不閃退
        let scrollDecision = CoreferenceScrollPlanner.evaluate(
            focusCardRect: CGRect(x: 0, y: 100, width: 300, height: 120),
            targetCardRect: CGRect(x: 0, y: -500, width: 300, height: 200),
            stageHeight: 50
        )
        XCTAssertEqual(scrollDecision, .tooFarToCoFrame)

        // 3. 路徑建構器處理空點、單點與重合點
        XCTAssertTrue(RoundedPolylinePathBuilder.polylinePath(points: [], radius: 6).isEmpty)
        XCTAssertTrue(RoundedPolylinePathBuilder.polylinePath(points: [CGPoint(x: 10, y: 10)], radius: 6).isEmpty)
        let coincident = [CGPoint(x: 20, y: 20), CGPoint(x: 20, y: 20), CGPoint(x: 20, y: 20)]
        _ = RoundedPolylinePathBuilder.polylinePath(points: coincident, radius: 6)
        XCTAssertTrue(
            RoundedPolylinePathBuilder.arrowheadPath(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 10, y: 10)).isEmpty,
            "起終點重合時箭頭路徑應安全回傳空路徑，不可除以零"
        )
    }

    func testPhraseScanFailureNoticesSurfaceThroughAppStateToast() async throws {
        final class AlwaysMalformedTransport: AIHTTPTransport, @unchecked Sendable {
            func send(_ request: URLRequest) async throws -> AIHTTPResponse {
                let body = #"{"candidates":[{"content":{"parts":[{"text":"corrupted-non-json"}]}}],"usageMetadata":{"totalTokenCount":12}}"#
                return AIHTTPResponse(statusCode: 200, data: Data(body.utf8))
            }
        }
        let clock = MutableClock(Date(timeIntervalSince1970: 1_762_000_000))
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            aiTransport: AlwaysMalformedTransport(),
            apiKeyStore: InMemoryAPIKeyStore(initialKeys: [.google: "AIza-ok"]),
            now: { clock.now },
            phraseRetryCooldownSeconds: 10
        )
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash", inputTokenLimit: 16_384))
        let article = try service.importArticle(
            title: "Toast Check",
            rawBody: "In light of tight deadlines, engineers prepared carefully."
        )

        // Stage 2 failure shows deferred retry sidebar notice
        _ = await appState.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        if case .toast(let badge, _, let description, nil, let seconds) = appState.sidebarNotices.items.first?.payload {
            XCTAssertEqual(badge, .warning)
            XCTAssertTrue(description.contains("重試"))
            XCTAssertEqual(seconds, SidebarNoticeAutoDismissDuration.long.seconds)
        } else {
            XCTFail("Expected warning sidebar notice for phrase scan retry")
        }

        // Stage 3 failure after cooldown shows session-abandon sidebar notice
        clock.advance(by: 15)
        _ = await appState.scanPhrasesForProgressIfNeeded(articleId: article.id, focusIndex: 1)
        if case .toast(let badge, _, let description, nil, let seconds) = appState.sidebarNotices.items.first?.payload {
            XCTAssertEqual(badge, .warning)
            XCTAssertTrue(description.contains("略過"))
            XCTAssertEqual(seconds, SidebarNoticeAutoDismissDuration.long.seconds)
        } else {
            XCTFail("Expected warning sidebar notice for phrase scan skip")
        }
    }
}
