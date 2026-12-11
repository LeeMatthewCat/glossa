import Foundation
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// 網頁抓取「傳輸層」離線接線測試：真實的 `URLSessionWebFetcher` 搭配假網路，
/// 驗證各種網路狀況會被轉成使用者看得懂的中文錯誤，且不會真的連網。
final class WebFetchTransportWiringTests: XCTestCase {
    private let pageURL = URL(string: "https://example.test/articles/1")!

    private func makeFetcher(_ handler: @escaping FakeNetwork.Handler) -> (URLSessionWebFetcher, FakeNetwork) {
        let fake = FakeNetwork(handler: handler)
        addTeardownBlock { fake.invalidate() }
        return (URLSessionWebFetcher(session: fake.session), fake)
    }

    private func assertNetworkFailure(
        _ code: URLError.Code,
        contains expected: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let (fetcher, _) = makeFetcher { _ in .failure(code) }
        do {
            _ = try await fetcher.fetch(url: pageURL)
            XCTFail("應該要失敗：\(code)", file: file, line: line)
        } catch let error as WebImportError {
            guard case .networkFailure(let message) = error else {
                return XCTFail("應轉成 networkFailure，實際是 \(error)", file: file, line: line)
            }
            XCTAssertTrue(message.contains(expected), "訊息「\(message)」應包含「\(expected)」", file: file, line: line)
            XCTAssertTrue(error.errorDescription?.hasPrefix("無法抓取網頁：") == true, file: file, line: line)
        } catch {
            XCTFail("非預期錯誤：\(error)", file: file, line: line)
        }
    }

    // MARK: 網路錯誤 → 友善中文

    func testNoInternetShowsFriendlyChineseMessage() async {
        await assertNetworkFailure(.notConnectedToInternet, contains: "沒有網路連線")
        await assertNetworkFailure(.networkConnectionLost, contains: "沒有網路連線")
    }

    func testTimeoutShowsFriendlyChineseMessage() async {
        await assertNetworkFailure(.timedOut, contains: "連線逾時")
    }

    func testDNSAndHostFailuresShowFriendlyChineseMessage() async {
        await assertNetworkFailure(.cannotFindHost, contains: "找不到此網址")
        await assertNetworkFailure(.dnsLookupFailed, contains: "找不到此網址")
        await assertNetworkFailure(.cannotConnectToHost, contains: "找不到此網址")
    }

    func testCertificateProblemsShowFriendlyChineseMessage() async {
        await assertNetworkFailure(.serverCertificateUntrusted, contains: "HTTPS 憑證異常")
        await assertNetworkFailure(.secureConnectionFailed, contains: "HTTPS 憑證異常")
    }

    // MARK: HTTP 狀態碼

    func testNonSuccessStatusCodesBecomeHTTPStatusError() async {
        for status in [301, 400, 403, 404, 429, 500, 503] {
            let (fetcher, _) = makeFetcher { _ in .http(status: status, body: Data("oops".utf8)) }
            do {
                _ = try await fetcher.fetch(url: pageURL)
                XCTFail("HTTP \(status) 應該要失敗")
            } catch let error as WebImportError {
                XCTAssertEqual(error, .httpStatus(status))
                XCTAssertTrue(error.errorDescription?.contains("HTTP \(status)") == true)
            } catch {
                XCTFail("非預期錯誤：\(error)")
            }
        }
    }

    func testSuccessReturnsBodyMimeTypeAndEncoding() async throws {
        let (fetcher, _) = makeFetcher { _ in
            .http(headers: ["Content-Type": "text/html; charset=utf-8"], body: Data("<p>你好</p>".utf8))
        }
        let response = try await fetcher.fetch(url: pageURL)
        XCTAssertEqual(response.decodedText(), "<p>你好</p>")
        XCTAssertEqual(response.mimeType, "text/html")
        XCTAssertEqual(response.textEncodingName?.lowercased(), "utf-8")
        XCTAssertEqual(response.finalURL, pageURL)
    }

    // MARK: 轉址

    func testRedirectKeepsFinalURL() async throws {
        let target = URL(string: "https://example.test/moved/here")!
        let (fetcher, fake) = makeFetcher { request in
            request.url == target ? .http(body: Data("ok".utf8)) : .redirect(to: target, status: 301)
        }
        let response = try await fetcher.fetch(url: pageURL)
        XCTAssertEqual(response.finalURL, target, "轉址後要保留最終網址，後續才能正確解析相對路徑圖片")
        XCTAssertEqual(fake.requests.map(\.url), [pageURL, target])
    }

    // MARK: 請求標頭

    func testRegularWebPageSendsBrowserLikeHeaders() async throws {
        let (fetcher, fake) = makeFetcher { _ in .http(body: Data("x".utf8)) }
        _ = try await fetcher.fetch(url: pageURL)

        let request = try XCTUnwrap(fake.requests.first)
        XCTAssertTrue(request.value(forHTTPHeaderField: "User-Agent")?.contains("Mozilla/5.0") == true)
        XCTAssertTrue(request.value(forHTTPHeaderField: "Accept")?.hasPrefix("text/html") == true)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept-Language"), "en-US,en;q=0.9")
        XCTAssertEqual(request.httpMethod, "GET")
    }

    func testXPostServiceRequestAsksForJSON() async throws {
        let apiURL = URL(string: "https://api.fxtwitter.com/someone/status/123")!
        let (fetcher, fake) = makeFetcher { _ in .http(body: Data("{}".utf8)) }
        _ = try await fetcher.fetch(url: apiURL)

        let request = try XCTUnwrap(fake.requests.first)
        XCTAssertTrue(request.value(forHTTPHeaderField: "Accept")?.hasPrefix("application/json") == true)
        XCTAssertTrue(request.value(forHTTPHeaderField: "User-Agent")?.contains("Mozilla/5.0") == true)
    }

    func testFetchingTwiceSendsTwoIndependentRequests() async throws {
        let (fetcher, fake) = makeFetcher { _ in .http(body: Data("x".utf8)) }
        _ = try await fetcher.fetch(url: pageURL)
        _ = try await fetcher.fetch(url: pageURL)
        XCTAssertEqual(fake.requests.count, 2)
    }
}
