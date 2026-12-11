import Foundation
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// 確認測試用的共用小幫手（假網路攔截器、本地金鑰讀取器）本身可靠，
/// 其他分層的測試才能放心依賴它們。
final class FakeNetworkTests: XCTestCase {
    private let url = URL(string: "https://example.test/page")!

    func testServesCannedHTTPResponseAndRecordsRequest() async throws {
        let fake = FakeNetwork { _ in .http(status: 201, headers: ["X-Test": "yes"], body: Data("hello".utf8)) }
        defer { fake.invalidate() }

        var request = URLRequest(url: url)
        request.setValue("abc", forHTTPHeaderField: "X-Custom")
        let (data, response) = try await fake.session.data(for: request)

        let http = try XCTUnwrap(response as? HTTPURLResponse)
        XCTAssertEqual(http.statusCode, 201)
        XCTAssertEqual(http.value(forHTTPHeaderField: "X-Test"), "yes")
        XCTAssertEqual(String(data: data, encoding: .utf8), "hello")
        XCTAssertEqual(fake.requests.count, 1)
        XCTAssertEqual(fake.requests.first?.value(forHTTPHeaderField: "X-Custom"), "abc")
    }

    func testSimulatesNetworkFailuresAsURLError() async {
        for code in [URLError.Code.notConnectedToInternet, .timedOut, .cannotFindHost, .serverCertificateUntrusted] {
            let fake = FakeNetwork { _ in .failure(code) }
            defer { fake.invalidate() }
            do {
                _ = try await fake.session.data(from: url)
                XCTFail("應該要失敗：\(code)")
            } catch let error as URLError {
                XCTAssertEqual(error.code, code)
            } catch {
                XCTFail("非預期錯誤：\(error)")
            }
        }
    }

    func testFollowsRedirectAndExposesFinalURL() async throws {
        let target = URL(string: "https://example.test/final")!
        let fake = FakeNetwork { request in
            request.url == target ? .http(body: Data("done".utf8)) : .redirect(to: target)
        }
        defer { fake.invalidate() }

        let (data, response) = try await fake.session.data(from: url)
        XCTAssertEqual(response.url, target)
        XCTAssertEqual(String(data: data, encoding: .utf8), "done")
        XCTAssertEqual(fake.requests.map(\.url), [url, target])
    }

    func testNonHTTPResponseIsNotAnHTTPURLResponse() async throws {
        let fake = FakeNetwork { _ in .nonHTTP(body: Data("x".utf8)) }
        defer { fake.invalidate() }
        let (_, response) = try await fake.session.data(from: url)
        XCTAssertNil(response as? HTTPURLResponse)
    }

    func testTwoFakeNetworksDoNotShareHandlers() async throws {
        let a = FakeNetwork { _ in .http(body: Data("A".utf8)) }
        let b = FakeNetwork { _ in .http(body: Data("B".utf8)) }
        defer { a.invalidate(); b.invalidate() }
        let (da, _) = try await a.session.data(from: url)
        let (db, _) = try await b.session.data(from: url)
        XCTAssertEqual(String(data: da, encoding: .utf8), "A")
        XCTAssertEqual(String(data: db, encoding: .utf8), "B")
        XCTAssertEqual(a.requests.count, 1)
        XCTAssertEqual(b.requests.count, 1)
    }
}

final class LocalTestEnvironmentTests: XCTestCase {
    private func makeEnvFile(_ content: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("env-\(UUID().uuidString)")
        try content.write(to: url, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testSwitchesDefaultToOffAndNeverTouchTheKeyFile() throws {
        let file = try makeEnvFile("GOOGLE_API_KEY=AIza-secret\n")
        var reads = 0
        let env = LocalTestEnvironment(processEnvironment: [:], envFileURL: file, fileReader: { url in
            reads += 1
            return try? String(contentsOf: url, encoding: .utf8)
        })

        XCTAssertFalse(env.isRealAIEnabled)
        XCTAssertFalse(env.isRealSystemEnabled)
        XCTAssertNil(env.realAIKey(for: .google))
        XCTAssertEqual(reads, 0, "開關沒開時不可讀取金鑰檔")
    }

    func testReadsKeysOnlyWhenRealAISwitchIsOn() throws {
        let file = try makeEnvFile("""
        # 註解
        GOOGLE_API_KEY=AIza-secret
        OPENAI_API_KEY = "sk-quoted"
        EMPTY_KEY=
        """)
        let env = LocalTestEnvironment(processEnvironment: ["READING_TEST_REAL_AI": "1"], envFileURL: file)

        XCTAssertTrue(env.isRealAIEnabled)
        XCTAssertEqual(env.realAIKey(for: .google), "AIza-secret")
        XCTAssertEqual(env.realAIKey(for: .openai), "sk-quoted")
        XCTAssertNil(env.value(forKey: "EMPTY_KEY"))
        XCTAssertNil(env.value(forKey: "NOT_THERE"))
    }

    func testMissingKeyFileIsHandledGracefully() {
        let env = LocalTestEnvironment(
            processEnvironment: ["READING_TEST_REAL_AI": "1"],
            envFileURL: URL(fileURLWithPath: "/nonexistent/.env.test.local")
        )
        XCTAssertNil(env.realAIKey(for: .google))
    }

    func testRealSystemSwitchIsIndependentFromRealAISwitch() {
        let env = LocalTestEnvironment(processEnvironment: ["READING_TEST_REAL_SYSTEM": "1"], envFileURL: nil)
        XCTAssertTrue(env.isRealSystemEnabled)
        XCTAssertFalse(env.isRealAIEnabled)
    }
}
