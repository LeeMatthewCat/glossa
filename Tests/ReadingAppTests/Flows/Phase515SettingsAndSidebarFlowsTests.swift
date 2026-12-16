import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 5-1.5 端對端流程與介面渲染測試（#114、#116）：
/// - #116：優先順序常駐「+ 加入模型」與無「N 個模型」、開啟自動讀取、無憑證不觸發、
///         自訂供應商選單切換與自動重讀、目標清單能力過濾（文字模型排除決策模型）
/// - #114：主側邊欄左上角平面分層向量圖示於三主題下渲染與收合展開
@MainActor
final class Phase515SettingsAndSidebarFlowsTests: XCTestCase {

    private static func makeService(
        aiTransport: (any AIHTTPTransport)? = nil,
        apiKeyStore: any APIKeyStoring = InMemoryAPIKeyStore()
    ) throws -> ReadingService {
        let userDB = try UserDatabase(path: ":memory:")
        return ReadingService(
            userDB: userDB,
            referenceDictionary: nil,
            aiTransport: aiTransport,
            apiKeyStore: apiKeyStore
        )
    }

    private static func makeDiscoveryTransport() -> FakeNetwork {
        FakeNetwork { req in
            let url = req.url?.absoluteString ?? ""
            if url.contains("generativelanguage.googleapis.com") && url.contains("/models") {
                let body = """
                {
                  "models": [
                    {
                      "name": "models/gemini-2.5-flash",
                      "displayName": "Gemini 2.5 Flash",
                      "inputTokenLimit": 1048576,
                      "supportedGenerationMethods": ["generateContent"]
                    },
                    {
                      "name": "models/gemini-decision-1",
                      "displayName": "Gemini Decision 1",
                      "inputTokenLimit": 131072,
                      "supportedGenerationMethods": ["createDecision"]
                    },
                    {
                      "name": "models/gemini-decision-2",
                      "displayName": "Gemini Decision 2",
                      "inputTokenLimit": 262144,
                      "supportedGenerationMethods": ["decisions"]
                    }
                  ]
                }
                """
                return .http(status: 200, headers: ["Content-Type": "application/json"], body: Data(body.utf8))
            }
            if url.contains("api.openai.com/v1/models") {
                let body = """
                {
                  "data": [
                    { "id": "gpt-4.1-mini", "context_window": 1048576 },
                    { "id": "gpt-4.1-nano", "context_window": 1048576 }
                  ]
                }
                """
                return .http(status: 200, headers: ["Content-Type": "application/json"], body: Data(body.utf8))
            }
            return .http(status: 404, headers: [:], body: Data())
        }
    }

    // MARK: - #116 Auto-Fetch on Open, Silent When Unconfigured, Provider Switching & Capability Filter

    func testProviderConfigSheetAutoFetchesWhenConfiguredStaysSilentWhenUnconfiguredAndSwitchesProviderCleanly() async throws {
        let fakeNet = Self.makeDiscoveryTransport()
        defer { fakeNet.invalidate() }

        let keyStore = InMemoryAPIKeyStore(initialKeys: [
            .google: "AIza-google-valid",
            .openai: "sk-openai-valid"
        ])
        let service = try Self.makeService(
            aiTransport: URLSessionAITransport(session: fakeNet.session),
            apiKeyStore: keyStore
        )
        let appState = AppState(service: service)

        // Pre-populate 1 model in each queue to prove adding a 2nd backup model works smoothly
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash"), queue: .text)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-decision-1"), queue: .decision)

        // 1. Open from Priority Queue with configured Google -> auto-fetches immediately
        let sheetModel = AIProviderConfigSheetModel(
            appState: appState,
            initialProvider: .google,
            initialTargetQueue: .text,
            allowProviderSwitching: true
        )
        await sheetModel.loadInitialStateAndAutoFetchIfNeeded()

        XCTAssertTrue(sheetModel.hasFetchedOnce)
        XCTAssertFalse(sheetModel.isFetchingModels)
        XCTAssertNil(sheetModel.fetchErrorMessage)
        XCTAssertEqual(sheetModel.discoveredModels.count, 3)

        // 2. When targetQueue == .text, decisionOnly models (gemini-decision-1, gemini-decision-2) are hidden
        //    AND typing a decision-only model ID must NOT offer direct-add into textModels (ADR-0010)
        let textSearch = sheetModel.searchResult
        XCTAssertEqual(textSearch.filteredModels.map(\.id), ["gemini-2.5-flash"])
        XCTAssertEqual(textSearch.hiddenDecisionOnlyCount, 2)

        sheetModel.searchQuery = "gemini-decision-2"
        XCTAssertNil(sheetModel.searchResult.directAddModelId, "Decision-only models must not be direct-addable into textModels")
        sheetModel.addModel(modelId: "gemini-decision-2", inputTokenLimit: 262_144, capability: .decisionOnly)
        XCTAssertEqual(appState.aiSettings.textModels.map(\.modelId), ["gemini-2.5-flash"], "textModels must reject decision-only models")
        sheetModel.searchQuery = ""

        // Method-detected Google decision model (non-gemini-decision* name) preserves capability into AIModelConfig
        let methodDetected = AIModelConfig(
            provider: .google,
            modelId: "gemini-classifier-preview",
            inputTokenLimit: 128_000,
            capability: .decisionOnly
        )
        XCTAssertTrue(methodDetected.isGoogleNativeDecisionModel)
        XCTAssertEqual(methodDetected.decisionExecutionModeLabel, "Decisions API")
        appState.addModelToAIQueue(methodDetected, queue: .text)
        XCTAssertEqual(appState.aiSettings.textModels.map(\.modelId), ["gemini-2.5-flash"], "Method-detected decision-only model must not enter textModels")

        // 3. Switching targetQueue to .decision exposes both decisionOnly and textGeneration models
        sheetModel.targetQueue = .decision
        let decisionSearch = sheetModel.searchResult
        XCTAssertEqual(decisionSearch.filteredModels.map(\.id), ["gemini-2.5-flash", "gemini-decision-1", "gemini-decision-2"])
        XCTAssertEqual(decisionSearch.hiddenDecisionOnlyCount, 0)

        // Add a 2nd backup decision model (gemini-decision-2) even though 1 model is already in queue
        sheetModel.addModel(modelId: "gemini-decision-2", inputTokenLimit: 262_144)
        XCTAssertEqual(appState.aiSettings.decisionModels.map(\.modelId), ["gemini-decision-1", "gemini-decision-2"])
        XCTAssertEqual(appState.aiSettings.decisionModels[0].decisionExecutionModeLabel, "Decisions API")

        // 4. Switch provider via custom popover to configured OpenAI -> auto-loads drafts & auto-fetches OpenAI models
        sheetModel.isProviderMenuOpen = true
        await sheetModel.selectProvider(.openai)
        XCTAssertFalse(sheetModel.isProviderMenuOpen)
        XCTAssertEqual(sheetModel.selectedProvider, .openai)
        XCTAssertEqual(sheetModel.apiKeyDraft, "sk-openai-valid")
        XCTAssertTrue(sheetModel.hasFetchedOnce)
        XCTAssertEqual(sheetModel.discoveredModels.map(\.id), ["gpt-4.1-mini", "gpt-4.1-nano"])

        // Add OpenAI model as 2nd backup to text queue and 3rd backup to decision queue
        sheetModel.targetQueue = .text
        sheetModel.addModel(modelId: "gpt-4.1-mini", inputTokenLimit: 1_048_576)
        XCTAssertEqual(appState.aiSettings.textModels.map(\.modelId), ["gemini-2.5-flash", "gpt-4.1-mini"])

        sheetModel.targetQueue = .decision
        sheetModel.addModel(modelId: "gpt-4.1-nano", inputTokenLimit: 1_048_576)
        XCTAssertEqual(appState.aiSettings.decisionModels.last?.decisionExecutionModeLabel, "JSON 分類")

        // 5. Switch provider to UNCONFIGURED Anthropic -> does NOT auto-fetch and does NOT show error
        let requestsBeforeUnconfigured = fakeNet.requests.count
        await sheetModel.selectProvider(.anthropic)
        XCTAssertEqual(sheetModel.selectedProvider, .anthropic)
        XCTAssertEqual(sheetModel.apiKeyDraft, "")
        XCTAssertFalse(sheetModel.hasFetchedOnce)
        XCTAssertFalse(sheetModel.isFetchingModels)
        XCTAssertNil(sheetModel.fetchErrorMessage)
        XCTAssertTrue(sheetModel.discoveredModels.isEmpty)
        XCTAssertEqual(fakeNet.requests.count, requestsBeforeUnconfigured, "Unconfigured provider must not trigger network fetch")
    }

    func testAISettingsHeaderHasNoModelCountTextAndRendersPermanentAddButtonAndCustomProviderPopoverAcrossThemes() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let keyStore = InMemoryAPIKeyStore(initialKeys: [.google: "AIza-test"])
        let service = try Self.makeService(apiKeyStore: keyStore)
        let appState = AppState(service: service)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-2.5-flash", inputTokenLimit: 1_000_000), queue: .text)
        appState.addModelToAIQueue(AIModelConfig(provider: .google, modelId: "gemini-decision-1", inputTokenLimit: 128_000), queue: .decision)
        appState.addModelToAIQueue(AIModelConfig(provider: .openai, modelId: "gpt-4.1-nano", inputTokenLimit: 1_000_000), queue: .decision)

        // Verify custom OpenAI-compatible stored-credential check & model subtitle formatting
        XCTAssertTrue(appState.hasStoredCredentials(for: .google))
        XCTAssertFalse(appState.hasStoredCredentials(for: .anthropic))
        XCTAssertFalse(appState.hasStoredCredentials(for: .openaiCompatible))
        appState.saveProviderConfiguration(provider: .openaiCompatible, apiKey: "", customBaseURL: "http://localhost:11434/v1")
        XCTAssertTrue(appState.hasStoredCredentials(for: .openaiCompatible))

        let decModel = AIDiscoveredModel(id: "gemini-decision-2", provider: .google, inputTokenLimit: 262_144, capability: .decisionOnly)
        let txtModel = AIDiscoveredModel(id: "gemini-2.5-flash", provider: .google, inputTokenLimit: 1_048_576, capability: .textGeneration)
        XCTAssertTrue(AIProviderModelPickerHelper.modelSubtitle(for: decModel, targetQueue: .decision).contains("Decisions API"))
        XCTAssertTrue(AIProviderModelPickerHelper.modelSubtitle(for: txtModel, targetQueue: .decision).contains("JSON 分類"))
        XCTAssertTrue(AIProviderModelPickerHelper.modelSubtitle(for: txtModel, targetQueue: .text).contains("文字生成"))

        // Verify AISettingsSectionView source has no "個模型" header count regression and renders across all themes
        let aiSettingsSource = try String(
            contentsOfFile: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Sources/ReadingApp/Views/Settings/AISettingsSectionView.swift").path,
            encoding: .utf8
        )
        XCTAssertTrue(aiSettingsSource.contains("+ 加入模型"))
        XCTAssertFalse(aiSettingsSource.contains("個模型"))

        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }

            let settingsHost = NSHostingView(
                rootView: AISettingsSectionView(appState: appState, palette: appState.palette)
                    .frame(width: 760)
                    .preferredColorScheme(appState.palette.colorScheme)
            )
            settingsHost.frame = NSRect(origin: .zero, size: NSSize(width: 760, height: 820))
            settingsHost.layoutSubtreeIfNeeded()
            settingsHost.displayIfNeeded()
            XCTAssertGreaterThan(settingsHost.fittingSize.height, 0)

            // Render sheet in queue mode (with provider switcher) and single-provider mode
            for allowSwitching in [true, false] {
                let sheetHost = NSHostingView(
                    rootView: AIProviderConfigSheet(
                        appState: appState,
                        palette: appState.palette,
                        provider: .google,
                        initialTargetQueue: .decision,
                        allowProviderSwitching: allowSwitching,
                        onDismiss: {}
                    )
                )
                sheetHost.frame = NSRect(origin: .zero, size: NSSize(width: 560, height: 560))
                sheetHost.layoutSubtreeIfNeeded()
                sheetHost.displayIfNeeded()
                XCTAssertGreaterThan(sheetHost.fittingSize.height, 0)
            }
        }
    }

    // MARK: - #114 Main Sidebar Flat Layered Vector App Icon Across All Three Themes

    func testRootShellSidebarRendersFlatAppIconAcrossAllThreeThemesAndCollapseExpandStates() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        // Single-source flat layered vector assets must composite cleanly for both light and dark modes
        let lightArtwork = try XCTUnwrap(OnboardingFlatIconAssetLoader.compositedArtwork(isDark: false))
        let darkArtwork = try XCTUnwrap(OnboardingFlatIconAssetLoader.compositedArtwork(isDark: true))
        XCTAssertGreaterThan(lightArtwork.size.width, 0)
        XCTAssertGreaterThan(darkArtwork.size.width, 0)
        XCTAssertNotEqual(lightArtwork.tiffRepresentation, darkArtwork.tiffRepresentation)

        // RootShellView must use OnboardingFlatIconView instead of legacy hardcoded Text("G")
        let rootShellSource = try String(
            contentsOfFile: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Sources/ReadingApp/Views/RootShellView.swift").path,
            encoding: .utf8
        )
        XCTAssertTrue(rootShellSource.contains("OnboardingFlatIconView"))
        XCTAssertFalse(rootShellSource.contains(#"Text("G")"#))

        let service = try Self.makeService()
        let appState = AppState(service: service)

        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }
            for collapsed in [false, true, false] {
                appState.sidebarCollapsed = collapsed
                let host = NSHostingView(
                    rootView: RootShellView(appState: appState)
                        .preferredColorScheme(appState.palette.colorScheme)
                )
                host.frame = NSRect(origin: .zero, size: NSSize(width: 1080, height: 740))
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()
                XCTAssertGreaterThan(host.fittingSize.width, 0)
                XCTAssertGreaterThan(host.fittingSize.height, 0)
            }
        }
    }
}
