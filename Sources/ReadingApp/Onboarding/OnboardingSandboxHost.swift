import Foundation
import Observation
import ReadingCore
import SwiftUI

/// Phase 4-3 導覽預覽隔離沙盒宿主（#105、#106）：
/// - 每次啟動皆於系統暫存目錄建立全新獨立沙盒資料庫（0 篇文章、0 筆單字庫詞條）與純記憶體金鑰儲存（絕不讀寫正式版資料庫與系統鑰匙圈）。
/// - 轉場進入沙盒主應用程式時，同步套用 4-1 調好的外觀主題、閱讀字級、朗讀語速與（若有設定的）AI 供應商／金鑰／模型設定。
/// - 提供設定頁「重播導覽」回呼接縫，讓使用者隨時從頭重播完整導覽流程。
@MainActor @Observable
public final class OnboardingSandboxHost {
    public let sandboxDirectory: URL
    public let controller: OnboardingController
    public let sandboxAppState: AppState
    public private(set) var didSyncToSandbox: Bool = false

    private let shouldCleanupOnDeinit: Bool
    private let persistOnboardingCompletion: Bool
    private let isPreviewSandbox: Bool

    public init(
        sandboxDirectory: URL,
        controller: OnboardingController,
        sandboxAppState: AppState,
        cleanupDirectoryOnDeinit: Bool = true,
        persistOnboardingCompletion: Bool = false,
        isPreviewSandbox: Bool = false
    ) {
        self.sandboxDirectory = sandboxDirectory
        self.controller = controller
        self.sandboxAppState = sandboxAppState
        self.shouldCleanupOnDeinit = cleanupDirectoryOnDeinit
        self.persistOnboardingCompletion = persistOnboardingCompletion
        self.isPreviewSandbox = isPreviewSandbox
        self.didSyncToSandbox = (controller.phase == .enteredMainApp)

        self.sandboxAppState.onReplayOnboarding = { [weak self] in
            self?.replayOnboarding()
        }
    }

    deinit {
        if shouldCleanupOnDeinit {
            let dir = sandboxDirectory
            try? FileManager.default.removeItem(at: dir)
        }
    }

    /// 建立獨立暫存沙盒宿主：永遠以全新空白資料庫（0 篇文章、0 筆單字）與純記憶體 `InMemoryAPIKeyStore` 啟動。
    public static func makePreviewHost(
        baseTempDirectory: URL = FileManager.default.temporaryDirectory,
        aiTransport: any AIHTTPTransport = URLSessionAITransport(),
        aiVerifier: (any OnboardingAIVerifying)? = nil,
        speechService: any SpeechSynthesizing = SystemSpeechService(),
        initialPhase: OnboardingPhase = .iconReveal,
        loadReferenceDictionary: Bool = true,
        cleanupDirectoryOnDeinit: Bool = true
    ) -> OnboardingSandboxHost {
        let fm = FileManager.default
        let sandboxDir = baseTempDirectory.appendingPathComponent(
            "glossa-onboarding-sandbox-\(UUID().uuidString)",
            isDirectory: true
        )
        try? fm.createDirectory(at: sandboxDir, withIntermediateDirectories: true)

        let dbPath = sandboxDir.appendingPathComponent("user.sqlite").path
        let userDB: UserDatabase
        do {
            userDB = try UserDatabase(path: dbPath)
        } catch {
            userDB = try! UserDatabase(path: ":memory:")
        }

        let refDict: ReferenceDictionary?
        if loadReferenceDictionary, let refPath = AppState.resolveReferenceDatabasePath() {
            refDict = try? ReferenceDictionary(path: refPath)
        } else {
            refDict = nil
        }

        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: refDict,
            systemDictionary: SystemDictionaryService(),
            webFetcher: URLSessionWebFetcher(),
            aiTransport: aiTransport,
            apiKeyStore: InMemoryAPIKeyStore(),
            imageCache: ArticleImageCache(rootDirectory: sandboxDir.appendingPathComponent("article-images", isDirectory: true))
        )
        let sandboxCompositeSpeech = CompositeSpeechService(
            systemSpeech: SystemSpeechService(),
            neuralBackend: MockSandboxNeuralTTSBackend(),
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )
        let appState = AppState(service: service, speechService: sandboxCompositeSpeech)
        let resolvedVerifier: any OnboardingAIVerifying = aiVerifier ?? ZeroQuotaOnboardingAIVerifier(transport: aiTransport)
        let mockDownloadController = MockSandboxOnboardingTTSDownloadController()
        let controller = OnboardingController(
            speechService: speechService,
            aiVerifier: resolvedVerifier,
            ttsDownloadController: mockDownloadController,
            initialPhase: initialPhase
        )

        return OnboardingSandboxHost(
            sandboxDirectory: sandboxDir,
            controller: controller,
            sandboxAppState: appState,
            cleanupDirectoryOnDeinit: cleanupDirectoryOnDeinit,
            persistOnboardingCompletion: false,
            isPreviewSandbox: true
        )
    }

    /// 建立正式 App 宿主：僅於首次開啟時播放導覽，非首次則直接進入主畫面並保留原有資料與設定。
    public static func makeMainAppHost(
        appState: AppState,
        aiTransport: any AIHTTPTransport = URLSessionAITransport(),
        aiVerifier: (any OnboardingAIVerifying)? = nil,
        speechService: any SpeechSynthesizing = SystemSpeechService(),
        forceShowOnboarding: Bool? = nil
    ) -> OnboardingSandboxHost {
        let shouldShow = forceShowOnboarding ?? appState.shouldShowOnboardingOnLaunch()
        let resolvedVerifier: any OnboardingAIVerifying = aiVerifier ?? ZeroQuotaOnboardingAIVerifier(transport: aiTransport)
        let liveDownloadController: (any OnboardingTTSDownloadControlling)? = (speechService as? CompositeSpeechService).map {
            LiveOnboardingTTSDownloadController(speechService: $0)
        }
        let controller = OnboardingController(
            speechService: speechService,
            aiVerifier: resolvedVerifier,
            ttsDownloadController: liveDownloadController,
            initialPhase: shouldShow ? .iconReveal : .enteredMainApp
        )
        controller.applyInitialPreferences(appState.preferences)
        controller.applyInitialAPIKeyStorageMode(appState.apiKeyStorageMode)

        return OnboardingSandboxHost(
            sandboxDirectory: FileManager.default.temporaryDirectory,
            controller: controller,
            sandboxAppState: appState,
            cleanupDirectoryOnDeinit: false,
            persistOnboardingCompletion: true
        )
    }

    /// 將導覽期間選定的外觀主題、閱讀字級、朗讀語速與已驗證的 AI 設定同步至隔離沙盒主應用程式；
    /// 刻意不帶入任何導覽示範詞條或文章，確保以 0 篇文章、0 筆單字庫開局。
    public func syncOnboardingChoicesToSandboxIfNeeded() {
        guard !didSyncToSandbox else { return }
        didSyncToSandbox = true

        sandboxAppState.updatePreferences { prefs in
            prefs.theme = controller.selectedTheme
            prefs.interfaceZoom = controller.selectedInterfaceZoom
            prefs.fontSize = controller.selectedFontSize
            prefs.speechRate = controller.selectedSpeechRate
            prefs.speechEngine = (controller.supportsLocalNeuralTTS && controller.kokoroDownloadState.isReady)
                ? controller.selectedSpeechEngine
                : .system
            prefs.systemSpeechVoiceId = controller.selectedSystemVoiceId
            prefs.neuralSpeechVoiceId = controller.selectedKokoroVoiceId
        }

        if !controller.isReplayMode, case let .connected(outcome) = controller.aiChoiceResult {
            sandboxAppState.applyInitialOnboardingAPIKeyStorageMode(controller.selectedAPIKeyStorageMode)
            let creds = controller.verifiedAIConnectionRequest
            if let apiKey = creds?.apiKey, !apiKey.isEmpty {
                sandboxAppState.saveAPIKey(apiKey, for: outcome.provider)
            }
            var updatedAI = sandboxAppState.aiSettings
            if outcome.provider.supportsCustomBaseURL,
               let customURL = creds?.customBaseURL,
               !customURL.isEmpty {
                updatedAI.customOpenAIBaseURL = customURL
            }
            let modelConfig = AIModelConfig(
                provider: outcome.provider,
                modelId: outcome.primaryModelId,
                inputTokenLimit: outcome.primaryInputTokenLimit
            )
            updatedAI.queue.removeAll { $0.id == modelConfig.id }
            updatedAI.queue.insert(modelConfig, at: 0)
            sandboxAppState.saveAISettings(updatedAI)
        }

        sandboxAppState.sidebarCollapsed = false
        sandboxAppState.destination = .articles
        if persistOnboardingCompletion {
            sandboxAppState.markOnboardingCompleted()
        }

        if controller.shouldHandOffKokoroDownloadToMainApp {
            let appState = sandboxAppState
            let sandboxReadyHook: (@MainActor () -> Void)?
            if isPreviewSandbox {
                sandboxReadyHook = { @MainActor [weak appState] in
                    appState?.compositeSpeechService?.applySimulatedModelReadyForSandbox()
                }
            } else {
                sandboxReadyHook = nil
            }
            sandboxAppState.beginOnboardingKokoroHandoff(
                downloadController: controller.downloadControllerForHandoff,
                onReadyForSandbox: sandboxReadyHook
            )
        } else {
            sandboxAppState.endOnboardingKokoroHandoff()
        }
    }

    /// 由主程式或沙盒「設定」頁的「重播導覽」按鈕觸發，從頭重播完整導覽流程。
    public func replayOnboarding() {
        sandboxAppState.stopSpeaking()
        sandboxAppState.endOnboardingKokoroHandoff()
        controller.applyInitialPreferences(sandboxAppState.preferences)
        controller.applyInitialAPIKeyStorageMode(sandboxAppState.apiKeyStorageMode)
        didSyncToSandbox = false
        controller.replayFromBeginning()
    }
}

// MARK: - Plan C "紙頁上浮＋柔光過渡" Host View (#105)

/// 導覽預覽與獨立沙盒主應用程式的頂層宿主視圖：
/// - 導覽期間呈現 `OnboardingPreviewRootView`
/// - 進入 `.transitioningToMainApp` 時同步設定並播放方案 C「紙頁上浮＋柔光過渡」三拍轉場
/// - 進入 `.enteredMainApp` 後完全交由真實可操作的空白沙盒主應用程式 `RootShellView` 接管
public struct OnboardingPreviewHostView: View {
    @Bindable var host: OnboardingSandboxHost
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var zoomKeyMonitor: Any? = nil

    public init(host: OnboardingSandboxHost) {
        self.host = host
    }

    private var controller: OnboardingController { host.controller }
    private var palette: ThemePalette { controller.palette }

    public var body: some View {
        ZStack {
            if controller.phase == .transitioningToMainApp || controller.phase == .enteredMainApp {
                mainAppUnderlay
            }

            if controller.phase != .enteredMainApp {
                onboardingOverlay
            }

            if controller.phase == .transitioningToMainApp {
                OnboardingPaperGlowVeilView(
                    beat: controller.transitionBeat,
                    theme: controller.selectedTheme,
                    palette: palette
                )
                .allowsHitTesting(false)
                .zIndex(40)
            }
        }
        .interfaceZoomEnvironment(controller.phase == .enteredMainApp ? host.sandboxAppState.interfaceZoom : controller.selectedInterfaceZoom)
        .onChange(of: host.sandboxAppState.interfaceZoom) { _, newZoom in
            if controller.phase != .enteredMainApp {
                controller.selectInterfaceZoom(newZoom)
            }
        }
        .onChange(of: controller.phase) { _, newPhase in
            if newPhase == .transitioningToMainApp || newPhase == .enteredMainApp {
                host.syncOnboardingChoicesToSandboxIfNeeded()
            }
            if newPhase == .enteredMainApp {
                OnboardingTransientCachePurger.purge()
            }
        }
        .onAppear {
            installZoomKeyMonitorIfNeeded()
            if controller.phase == .transitioningToMainApp || controller.phase == .enteredMainApp {
                host.syncOnboardingChoicesToSandboxIfNeeded()
            }
            if controller.phase == .enteredMainApp {
                OnboardingTransientCachePurger.purge()
            }
        }
        .onDisappear {
            removeZoomKeyMonitor()
        }
    }

    private func installZoomKeyMonitorIfNeeded() {
        guard zoomKeyMonitor == nil else { return }
        zoomKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard AppMenuCommandRouter.isUnshiftedZoomInKeyEquivalent(
                charactersIgnoringModifiers: event.charactersIgnoringModifiers,
                modifiers: event.modifierFlags
            ) else {
                return event
            }
            if host.sandboxAppState.canZoomInInterface {
                host.sandboxAppState.zoomInInterface()
                if controller.phase != .enteredMainApp {
                    controller.selectInterfaceZoom(host.sandboxAppState.interfaceZoom)
                }
            }
            return nil
        }
    }

    private func removeZoomKeyMonitor() {
        if let monitor = zoomKeyMonitor {
            NSEvent.removeMonitor(monitor)
            zoomKeyMonitor = nil
        }
    }

    @ViewBuilder
    private var mainAppUnderlay: some View {
        let isTransitioning = controller.phase == .transitioningToMainApp
        if !isTransitioning {
            RootShellView(appState: host.sandboxAppState)
        } else {
            let beat = controller.transitionBeat
            let opacity: Double = {
                switch beat {
                case .idle: return 0.0
                case .paperLifting: return 0.24
                case .glowRevealingApp: return 0.84
                case .settlingFocus: return 1.0
                }
            }()
            let scale: CGFloat = {
                guard !reduceMotion else { return 1.0 }
                switch beat {
                case .idle, .paperLifting: return 0.985
                case .glowRevealingApp: return 0.996
                case .settlingFocus: return 1.0
                }
            }()
            let blurRadius: CGFloat = {
                switch beat {
                case .idle, .paperLifting: return 6.0
                case .glowRevealingApp: return 1.8
                case .settlingFocus: return 0.0
                }
            }()

            RootShellView(appState: host.sandboxAppState)
                .opacity(opacity)
                .scaleEffect(scale)
                .blur(radius: blurRadius)
                .allowsHitTesting(false)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.48), value: beat)
        }
    }

    private var onboardingOverlay: some View {
        let isTransitioning = controller.phase == .transitioningToMainApp
        let beat = controller.transitionBeat
        let liftOffset: CGFloat = (isTransitioning && !reduceMotion && beat >= .paperLifting) ? -28 : 0
        let scale: CGFloat = (isTransitioning && !reduceMotion && beat >= .paperLifting) ? 0.985 : 1.0
        let blurRadius: CGFloat = (isTransitioning && beat >= .paperLifting) ? 4.5 : 0
        let opacity: Double = {
            guard isTransitioning else { return 1.0 }
            switch beat {
            case .idle: return 1.0
            case .paperLifting: return 0.22
            case .glowRevealingApp, .settlingFocus: return 0.0
            }
        }()

        return OnboardingPreviewRootView(controller: controller)
            .offset(y: liftOffset)
            .scaleEffect(scale)
            .blur(radius: blurRadius)
            .opacity(opacity)
            .allowsHitTesting(!isTransitioning)
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.46), value: beat)
    }
}

/// 方案 C 暖紙柔光光暈層：隨三拍轉場綻放、包覆並優雅收束，依深淺／暖紙主題自動調整色溫與亮度。
struct OnboardingPaperGlowVeilView: View {
    let beat: OnboardingTransitionBeat
    let theme: AppTheme
    let palette: ThemePalette

    private var glowOpacity: Double {
        switch beat {
        case .idle: return 0.0
        case .paperLifting: return 0.62
        case .glowRevealingApp: return 0.44
        case .settlingFocus: return 0.0
        }
    }

    private var glowScale: CGFloat {
        switch beat {
        case .idle: return 0.88
        case .paperLifting: return 1.04
        case .glowRevealingApp: return 1.12
        case .settlingFocus: return 1.20
        }
    }

    private var warmCoreColor: Color {
        switch theme {
        case .paper:
            return Color(red: 0.98, green: 0.93, blue: 0.84)
        case .light:
            return Color(red: 0.945, green: 0.953, blue: 0.961)
        case .dark:
            return Color(red: 0.145, green: 0.145, blue: 0.161)
        }
    }

    private var warmHaloColor: Color {
        switch theme {
        case .paper:
            return Color(red: 0.91, green: 0.77, blue: 0.58).opacity(0.45)
        case .light:
            return palette.accent.opacity(0.18)
        case .dark:
            return palette.accent.opacity(0.24)
        }
    }

    var body: some View {
        ZStack {
            warmCoreColor.opacity(glowOpacity * 0.78)
                .ignoresSafeArea()

            RadialGradient(
                colors: [
                    warmCoreColor.opacity(glowOpacity),
                    warmHaloColor.opacity(glowOpacity * 0.85),
                    Color.clear
                ],
                center: .center,
                startRadius: 36,
                endRadius: 560
            )
            .scaleEffect(glowScale)
            .ignoresSafeArea()
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.46), value: beat)
    }
}
