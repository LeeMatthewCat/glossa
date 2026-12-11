import Foundation
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// AI 網路「傳輸層」離線接線測試：真實的 `URLSessionAITransport` 搭配假網路，
/// 再往上接真實的 `AIProviderClient`，確認整條線的錯誤轉換正確，且完全不消耗 API 額度。
final class AITransportWiringTests: XCTestCase {
    private let request = URLRequest(url: URL(string: "https://ai.example.test/v1/generate")!)

    private func makeTransport(_ handler: @escaping FakeNetwork.Handler) -> (URLSessionAITransport, FakeNetwork) {
        let fake = FakeNetwork(handler: handler)
        addTeardownBlock { fake.invalidate() }
        return (URLSessionAITransport(session: fake.session), fake)
    }

    // MARK: 傳輸層本身

    func testSuccessReturnsStatusBodyAndHeaders() async throws {
        let (transport, _) = makeTransport { _ in
            .http(status: 200, headers: ["Retry-After": "7", "X-Trace": "abc"], body: Data("{\"ok\":true}".utf8))
        }
        let response = try await transport.send(request)

        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(String(data: response.data, encoding: .utf8), "{\"ok\":true}")
        XCTAssertEqual(response.headerValue(forCaseInsensitiveName: "retry-after"), "7")
        XCTAssertEqual(response.headerValue(forCaseInsensitiveName: "X-Trace"), "abc")
    }

    func testErrorStatusCodesAreReturnedNotThrown() async throws {
        for status in [401, 429, 500] {
            let (transport, _) = makeTransport { _ in .http(status: status, body: Data("err".utf8)) }
            let response = try await transport.send(request)
            XCTAssertEqual(response.statusCode, status, "傳輸層只負責搬運，狀態碼交給上層判斷")
        }
    }

    func testNonHTTPResponseThrowsNetworkError() async {
        let (transport, _) = makeTransport { _ in .nonHTTP(body: Data("x".utf8)) }
        do {
            _ = try await transport.send(request)
            XCTFail("應該要丟出錯誤")
        } catch let error as AIError {
            XCTAssertEqual(error, .networkError("收到無效的 HTTP 回應。"))
        } catch {
            XCTFail("非預期錯誤：\(error)")
        }
    }

    func testNetworkErrorsPassThroughUnchanged() async {
        for code in [URLError.Code.notConnectedToInternet, .timedOut, .cannotFindHost, .serverCertificateUntrusted] {
            let (transport, _) = makeTransport { _ in .failure(code) }
            do {
                _ = try await transport.send(request)
                XCTFail("應該要失敗：\(code)")
            } catch let error as URLError {
                XCTAssertEqual(error.code, code)
            } catch {
                XCTFail("非預期錯誤：\(error)")
            }
        }
    }

    func testRequestIsDeliveredIntact() async throws {
        var outgoing = request
        outgoing.httpMethod = "POST"
        outgoing.setValue("application/json", forHTTPHeaderField: "Content-Type")
        outgoing.setValue("secret-key", forHTTPHeaderField: "x-goog-api-key")
        let (transport, fake) = makeTransport { _ in .http() }
        _ = try await transport.send(outgoing)

        let seen = try XCTUnwrap(fake.requests.first)
        XCTAssertEqual(seen.httpMethod, "POST")
        XCTAssertEqual(seen.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(seen.value(forHTTPHeaderField: "x-goog-api-key"), "secret-key")
    }

    // MARK: 接上 AIProviderClient 的整條線

    private func generate(through transport: URLSessionAITransport) async throws -> AIProviderClient.RawGenerationResult {
        try await AIProviderClient().generateText(
            provider: .google,
            modelId: "wiring-test-model",
            apiKey: "FAKE-KEY",
            customBaseURL: nil,
            systemPrompt: "sys",
            userPrompt: "hi",
            transport: transport
        )
    }

    func testProviderClientDecodesGeminiReplyOverRealTransport() async throws {
        let body = #"{"candidates":[{"content":{"parts":[{"text":"hello"}]}}],"usageMetadata":{"totalTokenCount":9}}"#
        let (transport, fake) = makeTransport { _ in .http(body: Data(body.utf8)) }
        let result = try await generate(through: transport)

        XCTAssertEqual(result.text, "hello")
        XCTAssertEqual(result.totalTokens, 9)
        XCTAssertTrue(fake.requests.first?.url?.absoluteString.contains("wiring-test-model:generateContent") == true)
    }

    func testProviderClientMapsRateLimitWithRetryAfter() async {
        let (transport, _) = makeTransport { _ in .http(status: 429, headers: ["Retry-After": "30"], body: Data("{}".utf8)) }
        do {
            _ = try await generate(through: transport)
            XCTFail("應該要失敗")
        } catch let error as AIError {
            XCTAssertEqual(error, .rateLimited(provider: .google, modelId: "wiring-test-model", retryAfterSeconds: 30))
        } catch {
            XCTFail("非預期錯誤：\(error)")
        }
    }

    func testProviderClientMapsUnauthorizedToInvalidKey() async {
        let (transport, _) = makeTransport { _ in .http(status: 401, body: Data("{}".utf8)) }
        do {
            _ = try await generate(through: transport)
            XCTFail("應該要失敗")
        } catch let error as AIError {
            guard case .invalidAPIKey(let provider, _) = error else { return XCTFail("實際是 \(error)") }
            XCTAssertEqual(provider, .google)
        } catch {
            XCTFail("非預期錯誤：\(error)")
        }
    }

    func testProviderClientWrapsConnectionDropAsNetworkError() async {
        let (transport, _) = makeTransport { _ in .failure(.notConnectedToInternet) }
        do {
            _ = try await generate(through: transport)
            XCTFail("應該要失敗")
        } catch let error as AIError {
            guard case .networkError = error else { return XCTFail("實際是 \(error)") }
        } catch {
            XCTFail("非預期錯誤：\(error)")
        }
    }
}
