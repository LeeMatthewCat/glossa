import Foundation
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// 手動開關控制的「真實接軌」冒煙測試。
/// 預設全部略過：不連真實網路、不消耗 API 額度、不跳出 Mac 密碼視窗。
///
/// - 真實 AI：`READING_TEST_REAL_AI=1 swift test --filter RealAISmokeTests`
///   金鑰放在專案根目錄 `.env.test.local`（已被 Git 排除），例如：
///   `GOOGLE_API_KEY=...`、選填 `GOOGLE_TEST_MODEL=gemini-2.5-flash-lite`
/// - 真實 Mac 系統：`READING_TEST_REAL_SYSTEM=1 swift test --filter RealSystemSmokeTests`
final class RealAISmokeTests: XCTestCase {
    func testRealProviderAnswersATinyRequest() async throws {
        let env = LocalTestEnvironment()
        try XCTSkipUnless(env.isRealAIEnabled, "未開啟 READING_TEST_REAL_AI=1，略過真實 AI 測試（零額度消耗）")

        let defaultModels: [AIProviderKind: String] = [
            .google: "gemini-2.5-flash-lite",
            .openai: "gpt-4o-mini",
            .anthropic: "claude-3-5-haiku-latest"
        ]
        let candidates = AIProviderKind.allCases.compactMap { provider -> (AIProviderKind, String, String)? in
            guard let key = env.realAIKey(for: provider) else { return nil }
            let model = env.value(forKey: "\(provider.rawValue.uppercased())_TEST_MODEL") ?? defaultModels[provider]
            guard let model else { return nil }
            return (provider, key, model)
        }
        guard let (provider, key, model) = candidates.first else {
            throw XCTSkip(".env.test.local 尚未備妥可用金鑰或測試模型，略過真實 AI 測試（零額度消耗）")
        }

        let result = try await AIProviderClient().generateText(
            provider: provider,
            modelId: model,
            apiKey: key,
            customBaseURL: nil,
            systemPrompt: "Reply with one word.",
            userPrompt: "Say OK.",
            maxOutputTokens: 16,
            transport: URLSessionAITransport()
        )
        XCTAssertFalse(result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}

final class RealSystemSmokeTests: XCTestCase {
    private func requireRealSystem() throws {
        try XCTSkipUnless(
            LocalTestEnvironment().isRealSystemEnabled,
            "未開啟 READING_TEST_REAL_SYSTEM=1，略過真實 Mac 系統測試（不碰密碼本、不跳授權視窗）"
        )
    }

    func testKeychainRoundTripUsesIsolatedNamespaceAndLeavesNothingBehind() throws {
        try requireRealSystem()
        let service = "com.englishreadingapp.apikeys.tests.\(UUID().uuidString)"
        let store = KeychainAPIKeyStore(serviceName: service)
        addTeardownBlock { try? store.setAPIKey(nil, for: .openai) }

        XCTAssertNil(try store.apiKey(for: .openai))
        try store.setAPIKey("sk-first", for: .openai)
        XCTAssertEqual(try store.apiKey(for: .openai), "sk-first")
        try store.setAPIKey("sk-second", for: .openai)
        XCTAssertEqual(try store.apiKey(for: .openai), "sk-second")
        try store.setAPIKey(nil, for: .openai)
        XCTAssertNil(try store.apiKey(for: .openai), "刪除後不可殘留測試資料")
    }

    func testSystemDictionaryLooksUpCommonWordAndRejectsEmptyInput() throws {
        try requireRealSystem()
        let service = SystemDictionaryService()

        XCTAssertNotNil(service.lookupDefinition(for: "run"))
        XCTAssertNil(service.lookupDefinition(for: ""))
        XCTAssertNil(service.lookupDefinition(for: "   \n"))
    }
}
