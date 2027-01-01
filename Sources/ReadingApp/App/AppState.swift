import AppKit
import Foundation
import Observation
import ReadingCore
import Security

public enum MainDestination: Equatable {
    case articles
    case reader(articleId: String)
    case vocab
    case rootLibrary
    case quiz
    case settings
}

public enum SettingsTab: String, CaseIterable, Hashable, Sendable, Identifiable {
    case appearance
    case speechAndQuiz
    case ai
    case dataBackup
    case helpAndGuide
    case about

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .appearance: return "外觀與閱讀"
        case .speechAndQuiz: return "朗讀與測驗"
        case .ai: return "AI 模型"
        case .dataBackup: return "資料與安全"
        case .helpAndGuide: return "說明與教學"
        case .about: return "關於"
        }
    }
}


public enum PendingQuizExitAction: Equatable {
    case navigate(MainDestination)
    case openImportArticleSheet
    case openSettingsTab(SettingsTab)

    public var destination: MainDestination {
        switch self {
        case .navigate(let destination):
            return destination
        case .openImportArticleSheet:
            return .articles
        case .openSettingsTab:
            return .settings
        }
    }

    public var settingsTab: SettingsTab? {
        if case .openSettingsTab(let tab) = self {
            return tab
        }
        return nil
    }
}

@MainActor @Observable
public final class AppState {
    public let service: ReadingService
    public let speechService: any SpeechSynthesizing
    public let systemDictionarySheetPresenter: (any SystemDictionarySheetPresenting)?
    public var destination: MainDestination = .articles {
        didSet {
            if oldValue == .settings && destination != .settings {
                cleanupTemporaryNeuralVoices(stopActivePreview: true)
            }
            switch destination {
            case .reader(let articleId):
                lastOpenedArticleId = articleId
            case .vocab:
                isInArticleFontSizeAdjusting = false
                if vocabTagsNeedSync {
                    refreshVocabTags()
                }
            case .rootLibrary:
                isInArticleFontSizeAdjusting = false
                refreshRootLibrary()
            case .articles, .quiz, .settings:
                isInArticleFontSizeAdjusting = false
            }
        }
    }
    public var selectedSettingsTab: SettingsTab = .appearance {
        didSet {
            if oldValue == .speechAndQuiz && selectedSettingsTab != .speechAndQuiz {
                cleanupTemporaryNeuralVoices(stopActivePreview: true)
            }
        }
    }
    public var lastOpenedArticleId: String? = nil
    public var isInArticleFontSizeAdjusting: Bool = false
    public var isShowingImportArticleSheet: Bool = false
    public var sidebarCollapsed: Bool = false
    public let sidebarNotices = SidebarNoticeQueue()
    public let updateController: AppUpdateController
    public internal(set) var dismissedUpdatePromoVersion: String? = nil
    public internal(set) var isTrackingOnboardingKokoroHandoff: Bool = false
    public internal(set) var kokoroHandoffDownloadState: OnboardingKokoroDownloadState = .notInstalled
    public var isKokoroVoicePickerPresented: Bool = false
    public var kokoroVoicePickerFilter: KokoroVoiceAccentFilter = .all
    public var kokoroVoicePickerSelectedVoiceId: String = NeuralVoiceCatalog.defaultVoiceId
    public var isCancelKokoroDownloadConfirmPresented: Bool = false
    @ObservationIgnored var kokoroHandoffDownloadController: (any OnboardingTTSDownloadControlling)? = nil
    @ObservationIgnored var onKokoroHandoffReadyForSandbox: (@MainActor () -> Void)? = nil
    @ObservationIgnored var kokoroNoticeWaveToken: Int = 0
    @ObservationIgnored var kokoroNoticeShakeToken: Int = 0
    public let dualAPIKeyStore: DualModeAPIKeyStore
    public var apiKeyStorageMode: APIKeyStorageMode = .keychain
    public var keychainSyncGuideState: KeychainSyncGuideState = .hidden
    public var keychainDeniedFallbackContext: KeychainDeniedFallbackContext? = nil
    public var isSwitchingAPIKeyStorageMode: Bool = false
    @ObservationIgnored var activeKeychainAuthTask: Task<Bool, Never>? = nil
    @ObservationIgnored var activeKeychainAuthWaiterBox: KeychainAuthWaiterBox? = nil
    @ObservationIgnored var activeKeychainAuthTaskID: UUID? = nil
    @ObservationIgnored var lastKeychainAuthError: APIKeyStorageError? = nil
    @ObservationIgnored var preKeychainPromptYieldNanoseconds: UInt64 = 30_000_000
    @ObservationIgnored var postCheck1SettleNanoseconds: UInt64 = 250_000_000
    @ObservationIgnored var keychainAuthSleep: @Sendable (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) }
    public var preferences: AppPreferences
    public var aiSettings: AISettingsConfig = AISettingsConfig()
    public var aiRuntimeRevision: Int = 0
    public var readerSelection: ReaderSelectionState? = nil
    @ObservationIgnored var manualExpandDebounceTask: Task<Void, Never>? = nil
    public var articles: [Article] = []
    public var vocabCounts: VocabFilterCounts = .init(
        all: 0,
        unknown: 0,
        learning: 0,
        mastered: 0,
        posFamily: 0,
        related: 0,
        properNoun: 0
    )
    public var vocabTags: [VocabTagSummary] = []
    @ObservationIgnored var vocabTagsNeedSync: Bool = false
    public var pendingVocabTagFilter: VocabTagFilter? = nil
    public var pendingStartTagCramName: String? = nil
    public var quickPreviewSession: QuickPreviewSession? = nil
    public var readerWordRootDrawer: WordRootDrawerState = .init()
    public var vocabWordRootDrawer: WordRootDrawerState = .init()
    @ObservationIgnored var wordRootDrawerOwnerTokens: [WordRootDrawerSlot: UUID] = [:]

    // MARK: - Morpheme & Root Library State (Phase 6-2 / 6-3, #136, #145)

    public var morphemeRoute: MorphemeLibraryRoute = .hub
    public var morphemeDetailReturnOrigin: MorphemeLibraryRoute = .rootAtlas
    public var morphemeLibraryTotalCount: Int = 0
    public var morphemeHubSnapshot: MorphemeHubSnapshot = .init()
    public var morphemeGlobalSearch: String = ""
    public var morphemeGlobalSearchSnapshot: MorphemeSearchSnapshot = .init()
    public var prefixAtlasSearch: String = ""
    public var suffixAtlasSearch: String = ""
    public var prefixAtlasSnapshot: MorphemeAffixAtlasSnapshot = .init(kind: .prefix)
    public var suffixAtlasSnapshot: MorphemeAffixAtlasSnapshot = .init(kind: .suffix)
    public var selectedAffixId: String? = nil
    public var affixDetailSnapshot: MorphemeAffixDetailSnapshot? = nil

    public var rootLibraryTotalCount: Int = 0
    public var rootLibraryFilter: WordRootLibraryFilter = .all
    public var rootLibrarySort: WordRootLibrarySort = .highFrequency
    public var rootLibrarySearch: String = ""
    public var rootLibraryLetterFilter: String? = nil
    public var rootLibrarySnapshot: WordRootLibrarySnapshot = .init()
    public var selectedRootAllomorphId: String? = nil
    public var rootDetailSnapshot: WordRootDetailSnapshot? = nil
    public var rootLibraryMode: RootLibrarySubMode = .home
    public var rootCardMorphemeSelection: RootCardMorphemeSelection = .none
    public var rootCardAffixDetail: WordAffixDetailGroup? = nil
    public var rootCardRootCognateGroup: WordRootCognateGroup? = nil
    public var rootCardShowAllDictCognates: Bool = false
    public var rootCardDictionaryEntry: DictionaryEntry? = nil
    public var rootCardClickableAffixIds: Set<String> = []
    public var rootLibraryHighlightedLemma: String? = nil
    public var rootLibraryHighlightBadge: String? = nil

    // MARK: - Cross-Page Context Navigation Stack (Phase 6-2.3, #138)

    public var crossPageReturnStack: [CrossPageReturnEntry] = []
    public var pendingVocabTarget: PendingVocabTarget? = nil
    public var pendingVocabRestoreSnapshot: VocabLibraryReturnSnapshot? = nil
    public var dataRevision: Int = 0
    public var pendingReaderFocusIndex: Int? = nil
    public var webImportPreview: ArticleImportPreview? = nil
    public var isFetchingWebPreview: Bool = false
    public var isImportingWebArticle: Bool = false
    public var webImportError: String? = nil

    /// 供外層宿主（例如 `OnboardingSandboxHost`）注入的「重播導覽」回呼接縫（#105）。
    @ObservationIgnored public var onReplayOnboarding: (@MainActor () -> Void)? = nil
    /// 本次啟動開啟 SQLite 前，正式資料庫檔案是否已存在（用來辨識更新前就已使用過的老使用者）。
    @ObservationIgnored public let didUserDatabaseExistBeforeLaunch: Bool

    // MARK: - Flashcard Quiz State (#36, #37, #39, #41)

    public var dueActiveQuizCount: Int = 0
    public var quizHomeSummary: QuizHomeSummary = .init()
    public var rootQuizHomeSummary: RootQuizHomeSummary = .init()
    public var quizStage: QuizStage = .home
    public var quizScope: QuizScopeOptions = .init()
    public var quizRoundCards: [QuizCardItem] = []
    public var quizActiveIndex: Int = 0
    public var quizViewIndex: Int = 0
    public var quizRoundHistory: [Int: QuizAnswerRecord] = [:]
    public var quizFlipped: Bool = false
    public var quizShowHint: Bool = false
    public var quizShowHintTranslation: Bool = false
    public var quizHintFullTranslation: String? = nil
    public var quizHintClozeTranslation: String? = nil
    public var quizHintTranslationLoading: Bool = false
    public var quizHintTranslationError: String? = nil
    public var quizRoundNumber: Int = 1
    public var quizRoundAnswered: Int = 0
    public var quizRoundAgainCount: Int = 0
    public var quizRoundGoodCount: Int = 0
    public var quizTotalReviewed: Int = 0
    public var quizIsEarlyPractice: Bool = false
    public var quizActiveTagName: String? = nil
    public var quizActiveRootAllomorphId: String? = nil
    public var quizActiveRootSurfaceForm: String? = nil
    public var quizActiveRootScopeMode: RootQuizScopeMode = .collectedOnly
    public var quizActiveRootCommonWordCount: Int = 0
    public var quizActiveRootScopeWordLimit: Int = 0
    public var quizActiveRootFromLibrary: Bool = false
    public var quizActiveRootCollectedCount: Int = 0
    public var quizActiveRootAllWordsCount: Int = 0
    public var quizActiveRootExcludedByDailyCount: Int = 0
    public var quizActivePriorAnsweredCount: Int = 0
    public var showQuizExitConfirmModal: Bool = false
    public var pendingQuizExitAction: PendingQuizExitAction? = nil
    @ObservationIgnored var activeInvalidAPIKeyProviders: [AIProviderKind] = []
    @ObservationIgnored var lastInvalidAPIKeyDegradedToOffline: Bool = false
    public var showRootQuizExitConfirmModal: Bool {
        get { showQuizExitConfirmModal && isRootQuizMode }
        set { showQuizExitConfirmModal = newValue }
    }
    var quizSessionHandedOffCramCount: Int = 0
    public var quizRoundWrongLemmas: [String] = []
    public var quizAccumulatedWrongLemmas: [String] = []
    var quizFailedDates: [String: Date] = [:]
    public var quizSessionGoodLemmas: [String] = []
    var cachedCheckpointPlan: QuizContinuationPlan? = nil

    // MARK: - Independent Morpheme Quiz State (Phase 6-3.5, #148)

    public var morphemeQuizHomeSummary: MorphemeQuizHomeSummary = .init()
    public var morphemeQuizStage: MorphemeQuizStage = .inactive
    public var morphemeQuizMode: MorphemeQuizMode = .highFreqNew
    public var morphemeQuizScope: MorphemeQuizScope = .all
    public var morphemeQuizQuestions: [MorphemeQuizQuestion] = []
    public var morphemeQuizCurrentIndex: Int = 0
    public var morphemeQuizPriorAnsweredCount: Int = 0
    public var morphemeQuizPriorCorrectCount: Int = 0
    public var morphemeQuizSessionAnsweredCount: Int = 0
    public var morphemeQuizSessionCorrectCount: Int = 0
    public var morphemeQuizTotalCount: Int = 0
    public var morphemeQuizLastAnswerResult: MorphemeQuizAnswerResult? = nil
    public var morphemeQuizLaunchedFromLibrary: Bool = false
    public var showMorphemeQuizExitConfirmModal: Bool = false


    public var palette: ThemePalette { ThemePalette.forTheme(preferences.theme) }

    public var isSpeaking: Bool { speechService.isSpeaking }
    public var speakingText: String? { speechService.currentText }
    public var compositeSpeechService: CompositeSpeechService? { speechService as? CompositeSpeechService }
    public var supportsLocalNeuralTTS: Bool {
        compositeSpeechService?.platformCapabilities.supportsLocalNeuralTTS
            ?? SpeechPlatformCapabilities.current.supportsLocalNeuralTTS
    }
    public var neuralTTSModelState: NeuralTTSModelState {
        compositeSpeechService?.modelState ?? .notDownloaded
    }
    public var effectiveSpeechEngine: SpeechEngineKind {
        compositeSpeechService?.effectiveEngine ?? .system
    }

    @ObservationIgnored private let idleHideReleaseDelaySeconds: TimeInterval
    @ObservationIgnored private var pendingHideReleaseTask: Task<Void, Never>? = nil
    @ObservationIgnored private nonisolated(unsafe) var didHideObserver: (any NSObjectProtocol)? = nil
    @ObservationIgnored private nonisolated(unsafe) var didUnhideObserver: (any NSObjectProtocol)? = nil
    @ObservationIgnored private nonisolated(unsafe) var didBecomeActiveObserver: (any NSObjectProtocol)? = nil
    @ObservationIgnored private nonisolated(unsafe) var memoryPressureSource: (any DispatchSourceMemoryPressure)? = nil

    deinit {
        if let observer = didHideObserver { NotificationCenter.default.removeObserver(observer) }
        if let observer = didUnhideObserver { NotificationCenter.default.removeObserver(observer) }
        if let observer = didBecomeActiveObserver { NotificationCenter.default.removeObserver(observer) }
        memoryPressureSource?.cancel()
    }

    private func installMemoryLifecycleObservers() {
        didHideObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didHideNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleIdleMemoryReleaseAfterHide()
            }
        }
        let cancelPendingRelease: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pendingHideReleaseTask?.cancel()
                self?.pendingHideReleaseTask = nil
            }
        }
        didUnhideObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didUnhideNotification,
            object: nil,
            queue: .main,
            using: cancelPendingRelease
        )
        didBecomeActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main,
            using: cancelPendingRelease
        )
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        pressure.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.releaseIdleMemory()
            }
        }
        pressure.resume()
        memoryPressureSource = pressure
    }

    private func scheduleIdleMemoryReleaseAfterHide() {
        pendingHideReleaseTask?.cancel()
        let delay = idleHideReleaseDelaySeconds
        guard delay > 0 else {
            releaseIdleMemory()
            return
        }
        pendingHideReleaseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.releaseIdleMemory()
        }
    }

    public func releaseIdleMemory() {
        service.releaseIdleMemory()
        ArticleNSImageCache.clear()
        OfflineRichSnapshotCache.clear()
        ReaderRenderCache.clear()
        ExampleHighlightRenderer.clearCache()
    }

    public init(systemDictionarySheetPresenter: (any SystemDictionarySheetPresenting)? = nil) {
        let userDBPath = Self.resolveUserDatabasePath()
        let refDBPath = Self.resolveReferenceDatabasePath()
        self.didUserDatabaseExistBeforeLaunch = FileManager.default.fileExists(atPath: userDBPath)
        self.idleHideReleaseDelaySeconds = 45.0
        self.speechService = CompositeSpeechService.makeDefault()
        self.systemDictionarySheetPresenter = systemDictionarySheetPresenter
        self.updateController = AppUpdateController(
            driver: SparkleUpdateDriver.makeProductionIfSupported(),
            settingsStore: UserDefaultsUpdateSettingsStore()
        )

        let sysDict = SystemDictionaryService()
        let webFetcher = URLSessionWebFetcher()
        let aiTransport = URLSessionAITransport()
        let dualStore = DualModeAPIKeyStore(
            keychainStore: KeychainAPIKeyStore(),
            localFileStore: LocalEncryptedAPIKeyStore(fileURL: LocalEncryptedAPIKeyStore.defaultFileURL()),
            preferencesStore: UserDefaultsAPIKeyStoragePreferencesStore(),
            currentAppVersion: AppVersion.resolveCurrent().rawValue
        )
        self.dualAPIKeyStore = dualStore
        self.apiKeyStorageMode = dualStore.currentMode
        do {
            self.service = try ReadingService(
                userDBPath: userDBPath,
                referenceDBPath: refDBPath,
                systemDictionary: sysDict,
                webFetcher: webFetcher,
                aiTransport: aiTransport,
                apiKeyStore: dualStore
            )
        } catch {
            // Fall back to in-memory DB if disk path fails unexpectedly.
            self.service = try! ReadingService(
                userDBPath: ":memory:",
                referenceDBPath: refDBPath,
                systemDictionary: sysDict,
                webFetcher: webFetcher,
                aiTransport: aiTransport,
                apiKeyStore: dualStore
            )
        }

        self.preferences = (try? service.getPreferences()) ?? AppPreferences()
        self.aiSettings = (try? service.getAISettingsConfig()) ?? AISettingsConfig()
        self.syncSpeechPreferences()
        self.reloadAll()
        self.installMemoryLifecycleObservers()
        self.bindUpdateControllerToSidebarNotices()
        self.bindAPIKeyStorageCallbacks()
        self.checkLocalEncryptedFileHealthIfNeeded()
        self.updateController.startLifecycle()
    }

    public init(
        service: ReadingService,
        speechService: any SpeechSynthesizing = CompositeSpeechService.makeDefault(),
        systemDictionarySheetPresenter: (any SystemDictionarySheetPresenting)? = nil,
        updateController: AppUpdateController? = nil,
        apiKeyStorageStore: DualModeAPIKeyStore? = nil,
        didUserDatabaseExistBeforeLaunch: Bool = false,
        idleHideReleaseDelaySeconds: TimeInterval = 0
    ) {
        self.service = service
        self.speechService = speechService
        self.systemDictionarySheetPresenter = systemDictionarySheetPresenter
        self.updateController = updateController ?? AppUpdateController(
            driver: NoOpUpdateDriver(),
            settingsStore: InMemoryUpdateSettingsStore()
        )
        let resolvedStore = apiKeyStorageStore ?? DualModeAPIKeyStore.makeIsolatedFallback()
        self.dualAPIKeyStore = resolvedStore
        self.apiKeyStorageMode = resolvedStore.currentMode
        if let injectedStore = apiKeyStorageStore {
            service.setAPIKeyStore(injectedStore)
        }
        self.didUserDatabaseExistBeforeLaunch = didUserDatabaseExistBeforeLaunch
        self.idleHideReleaseDelaySeconds = idleHideReleaseDelaySeconds
        self.preferences = (try? service.getPreferences()) ?? AppPreferences()
        self.aiSettings = (try? service.getAISettingsConfig()) ?? AISettingsConfig()
        self.syncSpeechPreferences()
        self.reloadAll()
        self.installMemoryLifecycleObservers()
        self.bindUpdateControllerToSidebarNotices()
        if apiKeyStorageStore != nil {
            self.bindAPIKeyStorageCallbacks()
            self.checkLocalEncryptedFileHealthIfNeeded()
        }
    }

    public func reloadAll(now: Date = Date()) {
        if let fetchedPrefs = try? service.getPreferences() {
            preferences = fetchedPrefs
        }
        aiSettings = (try? service.getAISettingsConfig()) ?? AISettingsConfig()
        syncSpeechPreferences()
        articles = (try? service.listArticleSummaries()) ?? []
        let hub = (try? service.morphemeHubSnapshot(now: now)) ?? MorphemeHubSnapshot()
        morphemeHubSnapshot = hub
        morphemeLibraryTotalCount = hub.totalActiveMorphemeCount
        rootLibraryTotalCount = hub.rootPillar.totalCount
        reloadVocabState(includeTags: true, includeQuizSummary: true, now: now)
    }

    public func updateArticleFocusInPlace(articleId: String, focusIndex: Int, now: Date = Date()) {
        guard let result = try? service.updateArticleFocusSummary(articleId: articleId, focusIndex: focusIndex, now: now) else {
            return
        }
        guard let idx = articles.firstIndex(where: { $0.id == articleId }) else { return }
        let old = articles[idx]
        guard old.lastFocusIndex != result.lastFocusIndex || old.farthestFocusIndex != result.farthestFocusIndex else {
            return
        }
        articles[idx] = Article(
            id: old.id,
            title: old.title,
            rawBody: old.rawBody,
            paragraphs: old.paragraphs,
            sentenceCount: old.sentenceCount,
            farthestFocusIndex: result.farthestFocusIndex,
            lastFocusIndex: result.lastFocusIndex,
            createdAt: old.createdAt,
            updatedAt: result.updatedAt,
            lang: old.lang,
            blocks: old.blocks,
            sourceURL: old.sourceURL,
            precomputedPreview: old.precomputedPreview
        )
    }

    public func refreshVocabTags() {
        vocabTags = (try? service.listTagsWithCounts()) ?? []
        vocabTagsNeedSync = false
    }

    /// Lightweight scoped refresh for vocab/tag/quiz mutations (avoids re-decoding all articles & preferences).
    public func reloadVocabState(
        includeTags: Bool = true,
        includeQuizSummary: Bool = true,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        vocabCounts = (try? service.vocabCounts()) ?? .init()
        if includeTags {
            refreshVocabTags()
        } else {
            vocabTagsNeedSync = true
        }
        if includeQuizSummary {
            syncQuizSummaries(now: now, calendar: calendar)
        } else {
            dueActiveQuizCount = (try? service.dueActiveQuizCount(now: now, calendar: calendar)) ?? 0
        }
        dataRevision += 1
    }

    public func openArticle(id: String, focusIndex: Int? = nil) {
        stopSpeaking()
        lastOpenedArticleId = id
        pendingReaderFocusIndex = focusIndex
        destination = .reader(articleId: id)
    }

    public var canAdjustFontSizeInArticle: Bool {
        !articles.isEmpty
    }

    /// 由設定頁「外觀與閱讀 → 在文章中調整」觸發：優先開啟目前閱讀中或上次閱讀的文章並浮出右下角字級膠囊（#110）。
    @discardableResult
    public func openInArticleFontSizeAdjustment() -> Bool {
        guard !articles.isEmpty else {
            showSidebarToast(
                badge: .warning,
                title: "尚未匯入文章",
                description: "文章庫尚未匯入任何文章，請先匯入文章後再調整。",
                duration: .long
            )
            return false
        }
        let targetArticleId: String
        if case .reader(let currentId) = destination,
           articles.contains(where: { $0.id == currentId }) {
            targetArticleId = currentId
        } else if let lastId = lastOpenedArticleId,
                  articles.contains(where: { $0.id == lastId }) {
            targetArticleId = lastId
        } else {
            targetArticleId = articles[0].id
        }

        stopSpeaking()
        lastOpenedArticleId = targetArticleId
        pendingReaderFocusIndex = nil
        isInArticleFontSizeAdjusting = true
        destination = .reader(articleId: targetArticleId)
        return true
    }

    /// 確認文章內即時字級調整：持久化目前字級、收起右下角膠囊並直接停留在該文章繼續閱讀（#110）。
    public func confirmInArticleFontSizeAdjustment() {
        let currentSize = preferences.fontSize
        updatePreferences { $0.fontSize = currentSize }
        isInArticleFontSizeAdjusting = false
        showSidebarToast(
            badge: .info,
            title: "文字大小已套用",
            description: "已套用「\(currentSize.labelZh)」文字大小，可直接繼續閱讀。",
            duration: .short
        )
    }

    public func speakLookupWordIfAutoEnabled(_ text: String) {
        guard preferences.autoSpeakOnLookup else { return }
        let cleaned = text
            .replacingOccurrences(of: " ... ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        speak(cleaned)
    }

    public func openVocabLibrary() {
        stopSpeaking()
        destination = .vocab
    }

    /// 由設定頁「重播導覽」按鈕觸發：停止朗讀並透過外層宿主回呼接縫重新啟動導覽流程。
    public func triggerReplayOnboarding() {
        stopSpeaking()
        if let onReplayOnboarding {
            onReplayOnboarding()
        } else {
            showSidebarToast(
                badge: .info,
                title: "導覽預覽提示",
                description: "導覽預覽將於正式整合後於主程式內開啟。",
                duration: .long
            )
        }
    }

    /// 判斷正式版首次開啟是否應自動播放導覽（既有用戶升級前已有資料庫者不重複打擾）。
    public func shouldShowOnboardingOnLaunch() -> Bool {
        if let completed = try? service.getOnboardingCompleted() {
            return !completed
        }
        if didUserDatabaseExistBeforeLaunch {
            try? service.saveOnboardingCompleted(true)
            return false
        }
        try? service.saveOnboardingCompleted(false)
        return true
    }

    public func markOnboardingCompleted() {
        try? service.saveOnboardingCompleted(true)
    }

    // MARK: - Web URL Import Preview & Confirm (#33)

    public func resetWebImportState() {
        webImportPreview = nil
        isFetchingWebPreview = false
        isImportingWebArticle = false
        webImportError = nil
    }

    @discardableResult
    public func fetchWebPreview(urlString: String) async -> ArticleImportPreview? {
        webImportError = nil
        webImportPreview = nil
        isFetchingWebPreview = true
        defer { isFetchingWebPreview = false }
        do {
            let preview = try await service.previewWebArticle(urlString: urlString)
            webImportPreview = preview
            return preview
        } catch {
            webImportError = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    public func confirmWebImport(titleOverride: String? = nil) async -> Article? {
        guard let preview = webImportPreview else { return nil }
        webImportError = nil
        isImportingWebArticle = true
        defer { isImportingWebArticle = false }
        do {
            let article = try await service.importWebArticle(preview: preview, titleOverride: titleOverride)
            reloadAll()
            webImportPreview = nil
            openArticle(id: article.id, focusIndex: 0)
            return article
        } catch {
            webImportError = "無法匯入文章：\(error.localizedDescription)"
            return nil
        }
    }

    public func updatePreferences(_ mutate: (inout AppPreferences) -> Void) {
        var updated = preferences
        mutate(&updated)
        preferences = updated
        syncSpeechPreferences()
        try? service.savePreferences(updated)
        dataRevision += 1
    }

    // MARK: - Overall Interface Zoom (Phase 7-3.3, #170 / ADR-0016)

    public var interfaceZoom: InterfaceZoom {
        preferences.interfaceZoom
    }

    public var canZoomInInterface: Bool {
        preferences.interfaceZoom.canZoomIn
    }

    public var canZoomOutInterface: Bool {
        preferences.interfaceZoom.canZoomOut
    }

    public var canResetInterfaceZoom: Bool {
        !preferences.interfaceZoom.isDefault
    }

    public func setInterfaceZoom(_ zoom: InterfaceZoom) {
        guard preferences.interfaceZoom != zoom else { return }
        updatePreferences { $0.interfaceZoom = zoom }
    }

    public func zoomInInterface() {
        setInterfaceZoom(preferences.interfaceZoom.zoomedIn())
    }

    public func zoomOutInterface() {
        setInterfaceZoom(preferences.interfaceZoom.zoomedOut())
    }

    public func resetInterfaceZoom() {
        setInterfaceZoom(.default)
    }

    private func syncSpeechPreferences() {
        speechService.speechRate = preferences.speechRate
        if let composite = compositeSpeechService {
            composite.applyPreferences(preferences)
        } else if let system = speechService as? SystemSpeechService {
            system.selectedVoiceIdentifier = preferences.systemSpeechVoiceId
        }
    }

    // MARK: - Dual Speech Engine & Voice Controls (#121, #123, #124)

    public func selectSpeechEngine(_ engine: SpeechEngineKind) {
        if engine == .localNeural {
            guard supportsLocalNeuralTTS, neuralTTSModelState.isReady else { return }
        }
        stopSpeaking()
        updatePreferences { $0.speechEngine = engine }
    }

    public func startNeuralTTSModelDownload() {
        guard let composite = compositeSpeechService else { return }
        composite.startModelDownload { [weak self] in
            guard let self else { return }
            self.updatePreferences { $0.speechEngine = .localNeural }
            self.showSidebarToast(
                badge: .success,
                title: "TTS 模型已就緒",
                description: "本機 TTS 朗讀模型已就緒，已自動切換為 TTS 朗讀。",
                duration: .long
            )
        }
    }

    public func cancelNeuralTTSModelDownload() {
        compositeSpeechService?.cancelModelDownload()
    }

    public func deleteNeuralTTSModel() {
        guard let composite = compositeSpeechService else { return }
        composite.deleteDownloadedModel { [weak self] in
            guard let self else { return }
            self.updatePreferences { $0.speechEngine = .system }
            self.showSidebarToast(
                badge: .info,
                title: "已刪除 TTS 模型",
                description: "已刪除本機 TTS 朗讀模型並切回系統朗讀。",
                duration: .long
            )
        }
    }

    public func selectSystemSpeechVoice(_ voiceId: String?, previewText: String? = nil) {
        let normalized = voiceId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = (normalized?.isEmpty == false) ? normalized : nil
        updatePreferences { $0.systemSpeechVoiceId = resolved }
        if let sample = previewText, !sample.isEmpty {
            if let composite = compositeSpeechService {
                composite.previewSystemVoice(resolved, sampleText: sample)
            } else if let system = speechService as? SystemSpeechService {
                system.speak(sample, voiceOverride: resolved)
            } else {
                speechService.speak(sample)
            }
        }
    }

    public func selectNeuralSpeechVoice(_ voiceId: String, previewText: String? = nil) {
        guard let composite = compositeSpeechService else {
            updatePreferences { $0.neuralSpeechVoiceId = voiceId }
            return
        }
        if let sample = previewText, !sample.isEmpty {
            composite.selectAndPreviewNeuralVoice(voiceId, sampleText: sample) { [weak self] selected in
                self?.updatePreferences { $0.neuralSpeechVoiceId = selected }
            }
        } else {
            updatePreferences { $0.neuralSpeechVoiceId = voiceId }
        }
    }

    public func cleanupTemporaryNeuralVoices(stopActivePreview: Bool = true) {
        compositeSpeechService?.cleanupTemporaryNeuralVoices(stopActivePreview: stopActivePreview)
    }

    // MARK: - Unified Sidebar Notice Toasts (Phase 7-2, #164)

    public static let invalidAPIKeyNoticeId = "glossa.ai.invalidKey"
    public static let resetAPIKeyNoticeId = "glossa.ai.resetEncryptedKeyFile"

    /// Presents an auto-dismissing toast card in the shared left-sidebar notice container (no `×` button).
    public func showSidebarToast(
        badge: SidebarNoticeBadgeKind,
        title: String,
        description: String,
        duration: SidebarNoticeAutoDismissDuration = .short
    ) {
        sidebarNotices.presentEphemeralToast(
            badge: badge,
            title: title,
            description: description,
            duration: duration
        )
    }

    /// Jumps directly to "設定 → AI 模型" (respects unfinished quiz exit protection, #160, #164).
    public func openAISettings() {
        openSettingsTab(.ai)
    }

    /// Jumps directly to "設定 → 說明與教學" (respects unfinished quiz exit protection, #168).
    public func openHelpAndGuideSettings() {
        openSettingsTab(.helpAndGuide)
    }

    func clearPendingQuizExitAction() {
        pendingQuizExitAction = nil
    }

    func consumePendingQuizExitAction() -> PendingQuizExitAction? {
        defer { pendingQuizExitAction = nil }
        return pendingQuizExitAction
    }

    func executePendingQuizExitAction(
        _ action: PendingQuizExitAction,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        switch action {
        case .navigate(let target):
            performSidebarNavigation(to: target, now: now, calendar: calendar)
        case .openImportArticleSheet:
            performSidebarNavigation(to: .articles, now: now, calendar: calendar)
            isShowingImportArticleSheet = true
        case .openSettingsTab(let tab):
            selectedSettingsTab = tab
            performSidebarNavigation(to: .settings, now: now, calendar: calendar)
        }
    }

    /// Switches to 文章庫 and opens the article import sheet from any tab (respects unfinished quiz exit protection, #168).
    public func requestOpenImportArticleSheet(
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        if destination == .quiz {
            if isMorphemeQuizActive {
                requestExitMorphemeQuiz(pendingAction: .openImportArticleSheet, now: now, calendar: calendar)
                return
            }
            if hasUnfinishedActiveQuizProgress {
                requestExitActiveQuiz(pendingAction: .openImportArticleSheet, now: now, calendar: calendar)
                return
            }
        }
        clearPendingQuizExitAction()
        executePendingQuizExitAction(.openImportArticleSheet, now: now, calendar: calendar)
    }

    func openSettingsTab(_ tab: SettingsTab) {
        if destination == .quiz {
            if isMorphemeQuizActive {
                requestExitMorphemeQuiz(pendingAction: .openSettingsTab(tab))
                return
            }
            if hasUnfinishedActiveQuizProgress {
                requestExitActiveQuiz(pendingAction: .openSettingsTab(tab))
                return
            }
        }
        clearPendingQuizExitAction()
        executePendingQuizExitAction(.openSettingsTab(tab))
    }

    /// Presents a persistent error notice with `×` and a "前往設定" CTA button for invalid AI API keys (#164).
    public func presentInvalidAPIKeyNotice(providerNames: String, degradedToOffline: Bool) {
        lastInvalidAPIKeyDegradedToOffline = degradedToOffline
        let description = degradedToOffline
            ? "\(providerNames) 金鑰無效，已暫停呼叫並切換為離線模式。"
            : "\(providerNames) 金鑰無效，已暫停呼叫並自動切換至下一供應商。"
        let item = SidebarNoticeItem(
            id: Self.invalidAPIKeyNoticeId,
            payload: .toast(
                badge: .error,
                title: "API 金鑰無效",
                description: description,
                action: SidebarNoticeAction(id: "open-ai-settings", title: "前往設定", isPrimary: false),
                autoDismissSeconds: nil
            )
        )
        sidebarNotices.upsert(
            item,
            handlers: SidebarNoticeActionHandlers(
                onDismiss: { [weak self] in
                    self?.activeInvalidAPIKeyProviders.removeAll()
                },
                onSecondaryAction: { [weak self] in
                    self?.openAISettings()
                }
            ),
            atFront: true
        )
    }

    public func dismissInvalidAPIKeyNotice() {
        activeInvalidAPIKeyProviders.removeAll()
        sidebarNotices.dismiss(id: Self.invalidAPIKeyNoticeId, notify: false)
    }

    // @elyx .scratch/phase7-5.5-api-key-storage/phase7-5.5-api-key-storage.elyx#sidebarNoticeShowcase
    /// Presents a persistent error notice with `×` and "前往設定" when the local encrypted key file
    /// cannot be decrypted on this device or account (ADR-0020).
    public func presentResetAPIKeyNotice() {
        let item = SidebarNoticeItem(
            id: Self.resetAPIKeyNoticeId,
            payload: .toast(
                badge: .error,
                title: "請重設 API",
                description: "本機加密檔無法於此裝置解開，已切回離線閱讀，請重新設定金鑰。",
                action: SidebarNoticeAction(id: "open-ai-settings", title: "前往設定", isPrimary: false),
                autoDismissSeconds: nil
            )
        )
        sidebarNotices.upsert(
            item,
            handlers: SidebarNoticeActionHandlers(
                onSecondaryAction: { [weak self] in
                    self?.openAISettings()
                }
            ),
            atFront: true
        )
    }

    public func dismissResetAPIKeyNotice() {
        sidebarNotices.dismiss(id: Self.resetAPIKeyNoticeId, notify: false)
    }

    func bindAPIKeyStorageCallbacks() {
        dualAPIKeyStore.setOnLocalFileDecryptionFailed { [weak self] in
            Task { @MainActor [weak self] in
                self?.presentResetAPIKeyNotice()
            }
        }
        service.aiOrchestrator.setKeyStoreUnlockHandler { [weak self] in
            guard let self else {
                throw APIKeyStorageError.keychainAccessDenied(status: errSecAuthFailed)
            }
            try await self.performPostUpdateKeychainAuthorizationForUnlockHandler()
        }
    }

    public func checkLocalEncryptedFileHealthIfNeeded() {
        guard apiKeyStorageMode == .localEncryptedFile,
              dualAPIKeyStore.localFileStore.fileExists else {
            return
        }
        do {
            _ = try dualAPIKeyStore.localFileStore.loadAllKeys()
        } catch APIKeyStorageError.localFileDecryptionFailed {
            presentResetAPIKeyNotice()
        } catch {
            // Leave non-decryption I/O errors to surface when the user actually accesses keys.
        }
    }

    public func speak(_ text: String) {
        speechService.speak(text)
    }

    public func toggleSpeak(_ text: String) {
        speechService.toggleSpeak(text)
    }

    public func stopSpeaking() {
        speechService.stop()
    }


    // MARK: - Path Resolution

    private static func resolveUserDatabasePath() -> String {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let dir = appSupport.appendingPathComponent("Glossa", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("user.sqlite").path
    }

    static func resolveReferenceDatabasePath() -> String? {
        let fm = FileManager.default

        // 1. Inside app bundle Resources
        for name in ["reference", "sample_reference"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "sqlite"),
               fm.fileExists(atPath: url.path) {
                return url.path
            }
        }

        // 2. Relative to current working directory
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        for rel in ["data/reference.sqlite", "data/sample_reference.sqlite"] {
            let candidate = cwd.appendingPathComponent(rel)
            if fm.fileExists(atPath: candidate.path) {
                return candidate.path
            }
        }

        // 3. Walk up from Bundle.main.executableURL (handles swift run / .build/debug)
        if var current = Bundle.main.executableURL?.deletingLastPathComponent() {
            for _ in 0..<8 {
                for rel in ["data/reference.sqlite", "data/sample_reference.sqlite"] {
                    let candidate = current.appendingPathComponent(rel)
                    if fm.fileExists(atPath: candidate.path) {
                        return candidate.path
                    }
                }
                let parent = current.deletingLastPathComponent()
                if parent.path == current.path { break }
                current = parent
            }
        }

        return nil
    }
}
