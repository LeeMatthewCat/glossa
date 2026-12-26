import AppKit
import Foundation
import ReadingCore
import SwiftUI
import XCTest
@testable import ReadingApp

/// Phase 7-5.2 (#181): Settings Page Polish (Items 1–6 + Sliding Capsules + Overwrite Import Modal).
@MainActor
final class Phase75SettingsTests: XCTestCase {

    // MARK: - Test Doubles

    private final class StubSystemSpeechBackend: SystemSpeechBackend {
        func availableEnglishVoices() -> [SystemVoiceDescriptor] {
            [
                SystemVoiceDescriptor(id: "en-us-samantha", name: "Samantha", language: "en-US", qualityRank: 1),
                SystemVoiceDescriptor(id: "en-gb-daniel", name: "Daniel", language: "en-GB", qualityRank: 2)
            ]
        }

        func speak(text: String, voiceIdentifier: String?, rate: Float, onFinish: @escaping @Sendable () -> Void) {
            onFinish()
        }

        func stopImmediately() {}
    }

    private final class StubNeuralTTSBackend: NeuralTTSBackend {
        var initialState: NeuralTTSModelState
        var downloadedVoices: Set<String> = ["af_heart"]

        init(initialState: NeuralTTSModelState) {
            self.initialState = initialState
        }

        func inspectInitialModelState() -> NeuralTTSModelState { initialState }
        func downloadedVoiceIds() -> Set<String> { downloadedVoices }

        func downloadAndCompileBaseModel(
            onStateChange: @escaping @MainActor (NeuralTTSModelState) -> Void
        ) async throws -> Int64 {
            onStateChange(.ready(diskSizeBytes: 215_000_000))
            return 215_000_000
        }

        func deleteAllModelFiles() async throws {
            downloadedVoices = []
        }

        func ensureVoiceDownloaded(_ voiceId: String, onProgress: @escaping @MainActor (Double) -> Void) async throws {
            onProgress(1.0)
            downloadedVoices.insert(voiceId)
        }

        func cleanupUnusedVoices(keeping keptVoiceIds: Set<String>) {
            downloadedVoices = downloadedVoices.intersection(keptVoiceIds)
        }

        func synthesizeWAV(text: String, voiceId: String, speed: Float) async throws -> Data {
            Data()
        }

        func cleanupLoadedModels() async {}
        func playWAV(_ data: Data, onFinish: @escaping @Sendable () -> Void) throws { onFinish() }
        func stopAudioPlayback() {}
    }

    private static func makeAppState(
        neuralState: NeuralTTSModelState = .ready(diskSizeBytes: 215_000_000)
    ) throws -> AppState {
        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(userDB: userDB, referenceDictionary: nil)
        let speech = CompositeSpeechService(
            systemSpeech: SystemSpeechService(backend: StubSystemSpeechBackend()),
            neuralBackend: StubNeuralTTSBackend(initialState: neuralState),
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )
        return AppState(
            service: service,
            speechService: speech,
            updateController: AppUpdateController(
                driver: NoOpUpdateDriver(),
                settingsStore: InMemoryUpdateSettingsStore(),
                periodicScheduler: { _, _ in {} }
            )
        )
    }

    // MARK: - Item 2: SpeechDownloadProgressHelper

    func testSpeechDownloadProgressHelperClampsFractionAndFormatsPercentage() {
        XCTAssertEqual(SpeechDownloadProgressHelper.clampedFraction(-0.5), 0.0, accuracy: 1e-9)
        XCTAssertEqual(SpeechDownloadProgressHelper.clampedFraction(0.0), 0.0, accuracy: 1e-9)
        XCTAssertEqual(SpeechDownloadProgressHelper.clampedFraction(0.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(SpeechDownloadProgressHelper.clampedFraction(1.0), 1.0, accuracy: 1e-9)
        XCTAssertEqual(SpeechDownloadProgressHelper.clampedFraction(1.75), 1.0, accuracy: 1e-9)
        XCTAssertEqual(SpeechDownloadProgressHelper.clampedFraction(.nan), 0.0, accuracy: 1e-9)
        XCTAssertEqual(SpeechDownloadProgressHelper.clampedFraction(.infinity), 0.0, accuracy: 1e-9)
        XCTAssertEqual(SpeechDownloadProgressHelper.clampedFraction(-.infinity), 0.0, accuracy: 1e-9)

        XCTAssertEqual(SpeechDownloadProgressHelper.percentageText(-0.2), "0%")
        XCTAssertEqual(SpeechDownloadProgressHelper.percentageText(0.0), "0%")
        XCTAssertEqual(SpeechDownloadProgressHelper.percentageText(0.424), "42%")
        XCTAssertEqual(SpeechDownloadProgressHelper.percentageText(0.5), "50%")
        XCTAssertEqual(SpeechDownloadProgressHelper.percentageText(1.0), "100%")
        XCTAssertEqual(SpeechDownloadProgressHelper.percentageText(2.5), "100%")
        XCTAssertEqual(SpeechDownloadProgressHelper.percentageText(.nan), "0%")
        XCTAssertEqual(SpeechDownloadProgressHelper.percentageText(.infinity), "0%")
    }

    // MARK: - Item 4: Keyboard Shortcuts 4-Group Catalog & Legacy Compatibility

    func testShortcutGroupsMatchFourScenarioCardsAndPreserveLegacyCatalog() throws {
        let groups = SettingsView.shortcutGroups
        XCTAssertEqual(groups.count, 4)
        XCTAssertEqual(
            groups.map(\.title),
            ["閱讀與導覽", "查詞與單字操作", "字卡測驗", "視窗與全域"]
        )

        for group in groups {
            XCTAssertEqual(group.items.count, 5, "Group \(group.title) should contain 5 shortcuts")
        }

        let groupKeys = Set(groups.flatMap { $0.items.flatMap(\.keys) })
        XCTAssertTrue(groupKeys.contains("Space"))
        XCTAssertTrue(groupKeys.contains("⌘ + T"))
        XCTAssertTrue(groupKeys.contains("⌘ + R"))
        XCTAssertTrue(groupKeys.contains("Esc"))
        XCTAssertTrue(groupKeys.contains("⌘,"))
        XCTAssertTrue(groupKeys.contains("⌘N"))
        XCTAssertTrue(groupKeys.contains("⌘\\"))

        // Legacy SettingsView.shortcuts computed catalog compatibility
        let legacyKeys = Set(SettingsView.shortcuts.flatMap(\.keys))
        for expected in [
            "↑", "↓", "←", "→", "T", "R", "Space", "⌘ + T", "⌘ + R",
            "0", "1", "2", "3", "E", "Esc", "⌘,", "⌘N", "⌘\\",
            "⌘1", "⌘2", "⌘3", "⌘4", "⌘+", "⌘-", "⌘0"
        ] {
            XCTAssertTrue(legacyKeys.contains(expected), "Legacy shortcuts catalog missing key: \(expected)")
        }

        let quizEntry = try XCTUnwrap(SettingsView.shortcuts.first(where: { $0.description.contains("字卡測驗") }))
        XCTAssertEqual(quizEntry.keys, ["Space", "E", "T", "←", "1", "2"])
    }

    // MARK: - Item 3: AIProviderConfigSheet Skeleton Loading & Loaded States Across Themes

    func testAIProviderConfigSheetRendersLoadingSkeletonAndLoadedStatesWithoutHeightJumpAcrossThemes() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)

        let appState = try Self.makeAppState()
        XCTAssertEqual(AIProviderConfigSheet.modelListContainerHeight, 220)

        for theme in [AppTheme.light, AppTheme.paper, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }

            let loadingModel = AIProviderConfigSheetModel(
                appState: appState,
                initialProvider: .google,
                initialTargetQueue: .text,
                allowProviderSwitching: true
            )
            loadingModel.isFetchingModels = true

            let loadedModel = AIProviderConfigSheetModel(
                appState: appState,
                initialProvider: .google,
                initialTargetQueue: .text,
                allowProviderSwitching: true
            )
            loadedModel.isFetchingModels = false
            loadedModel.hasFetchedOnce = true
            loadedModel.discoveredModels = [
                AIDiscoveredModel(id: "gemini-2.5-flash", provider: .google, inputTokenLimit: 1_048_576, capability: .textGeneration),
                AIDiscoveredModel(id: "gemini-2.5-pro", provider: .google, inputTokenLimit: 1_048_576, capability: .textGeneration),
                AIDiscoveredModel(id: "gemini-2.0-flash", provider: .google, inputTokenLimit: 1_048_576, capability: .textGeneration),
                AIDiscoveredModel(id: "gemini-2.0-flash-lite", provider: .google, inputTokenLimit: 1_048_576, capability: .textGeneration)
            ]

            let loadingHost = NSHostingView(
                rootView: AIProviderConfigSheet(
                    model: loadingModel,
                    palette: appState.palette,
                    onDismiss: {}
                )
            )
            loadingHost.layoutSubtreeIfNeeded()
            loadingHost.displayIfNeeded()

            let loadedHost = NSHostingView(
                rootView: AIProviderConfigSheet(
                    model: loadedModel,
                    palette: appState.palette,
                    onDismiss: {}
                )
            )
            loadedHost.layoutSubtreeIfNeeded()
            loadedHost.displayIfNeeded()

            XCTAssertGreaterThan(loadingHost.fittingSize.width, 0)
            XCTAssertGreaterThan(loadedHost.fittingSize.width, 0)
            XCTAssertEqual(
                loadingHost.fittingSize.height,
                loadedHost.fittingSize.height,
                accuracy: 2.0,
                "AIProviderConfigSheet height should remain stable between skeleton loading and loaded states in \(theme)"
            )
        }
    }

    // MARK: - Items 2, 5, 6: SpeechSettingsSectionView & AboutSettingsSectionView Across All Themes

    func testSpeechAndAboutSettingsSectionsRenderAcrossStatesAndAllThemes() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)

        let neuralStates: [NeuralTTSModelState] = [
            .notDownloaded,
            .downloading(progress: 0.5, bytesReceived: 212_500_000, bytesTotal: 425_000_000),
            .compiling(progress: 0.65),
            .ready(diskSizeBytes: 215_000_000),
            .failed(message: "網路連線逾時")
        ]

        for neuralState in neuralStates {
            let appState = try Self.makeAppState(neuralState: neuralState)
            for theme in [AppTheme.light, AppTheme.paper, AppTheme.dark] {
                appState.updatePreferences { $0.theme = theme }
                for expanded in [false, true] {
                    let speechHost = NSHostingView(
                        rootView: SpeechSettingsSectionView(
                            appState: appState,
                            palette: appState.palette,
                            initiallyExpanded: expanded
                        )
                        .preferredColorScheme(appState.palette.colorScheme)
                    )
                    speechHost.frame = NSRect(origin: .zero, size: NSSize(width: 780, height: 920))
                    speechHost.layoutSubtreeIfNeeded()
                    speechHost.displayIfNeeded()
                    XCTAssertGreaterThan(speechHost.fittingSize.width, 0)
                    XCTAssertGreaterThan(speechHost.fittingSize.height, 0)
                }
            }
        }

        let aboutAppState = try Self.makeAppState()
        for theme in [AppTheme.light, AppTheme.paper, AppTheme.dark] {
            aboutAppState.updatePreferences { $0.theme = theme }
            for expanded in [false, true] {
                let aboutHost = NSHostingView(
                    rootView: AboutSettingsSectionView(
                        appState: aboutAppState,
                        palette: aboutAppState.palette,
                        initiallyExpandedLicenses: expanded
                    )
                    .preferredColorScheme(aboutAppState.palette.colorScheme)
                )
                aboutHost.frame = NSRect(origin: .zero, size: NSSize(width: 780, height: 1000))
                aboutHost.layoutSubtreeIfNeeded()
                aboutHost.displayIfNeeded()
                XCTAssertGreaterThan(aboutHost.fittingSize.width, 0)
                XCTAssertGreaterThan(aboutHost.fittingSize.height, 0)
            }
        }
    }
}
