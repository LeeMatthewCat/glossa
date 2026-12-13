import Foundation
import Observation
import ReadingCore

public enum MainDestination: Equatable {
    case articles
    case reader(articleId: String)
    case vocab
    case quiz
    case settings
}


@MainActor @Observable
public final class AppState {
    public let service: ReadingService
    public let speechService: SystemSpeechService
    public let systemDictionarySheetPresenter: (any SystemDictionarySheetPresenting)?
    public var destination: MainDestination = .articles {
        didSet {
            if destination == .vocab && vocabTagsNeedSync {
                refreshVocabTags()
            }
        }
    }
    public var sidebarCollapsed: Bool = false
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
    public var dataRevision: Int = 0
    public var toastMessage: String? = nil
    public var pendingReaderFocusIndex: Int? = nil
    public var webImportPreview: ArticleImportPreview? = nil
    public var isFetchingWebPreview: Bool = false
    public var isImportingWebArticle: Bool = false
    public var webImportError: String? = nil

    /// 供外層宿主（例如 `OnboardingSandboxHost`）注入的「重播導覽」回呼接縫（#105）。
    @ObservationIgnored public var onReplayOnboarding: (@MainActor () -> Void)? = nil

    // MARK: - Flashcard Quiz State (#36, #37, #39, #41)

    public var dueActiveQuizCount: Int = 0
    public var quizHomeSummary: QuizHomeSummary = .init()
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
    var quizSessionHandedOffCramCount: Int = 0
    public var quizRoundWrongLemmas: [String] = []
    public var quizAccumulatedWrongLemmas: [String] = []
    var quizFailedDates: [String: Date] = [:]
    public var quizSessionGoodLemmas: [String] = []
    var cachedCheckpointPlan: QuizContinuationPlan? = nil


    public var palette: ThemePalette { ThemePalette.forTheme(preferences.theme) }

    public var isSpeaking: Bool { speechService.isSpeaking }
    public var speakingText: String? { speechService.currentText }

    private var toastTask: Task<Void, Never>?

    public init(systemDictionarySheetPresenter: (any SystemDictionarySheetPresenting)? = nil) {
        let userDBPath = Self.resolveUserDatabasePath()
        let refDBPath = Self.resolveReferenceDatabasePath()
        self.speechService = SystemSpeechService()
        self.systemDictionarySheetPresenter = systemDictionarySheetPresenter

        let sysDict = SystemDictionaryService()
        let webFetcher = URLSessionWebFetcher()
        let aiTransport = URLSessionAITransport()
        let apiKeyStore = KeychainAPIKeyStore()
        do {
            self.service = try ReadingService(
                userDBPath: userDBPath,
                referenceDBPath: refDBPath,
                systemDictionary: sysDict,
                webFetcher: webFetcher,
                aiTransport: aiTransport,
                apiKeyStore: apiKeyStore
            )
        } catch {
            // Fall back to in-memory DB if disk path fails unexpectedly.
            self.service = try! ReadingService(
                userDBPath: ":memory:",
                referenceDBPath: refDBPath,
                systemDictionary: sysDict,
                webFetcher: webFetcher,
                aiTransport: aiTransport,
                apiKeyStore: apiKeyStore
            )
        }

        self.preferences = (try? service.getPreferences()) ?? AppPreferences()
        self.aiSettings = (try? service.getAISettingsConfig()) ?? AISettingsConfig()
        self.speechService.speechRate = self.preferences.speechRate
        self.reloadAll()
    }

    public init(
        service: ReadingService,
        speechService: SystemSpeechService = SystemSpeechService(),
        systemDictionarySheetPresenter: (any SystemDictionarySheetPresenting)? = nil
    ) {
        self.service = service
        self.speechService = speechService
        self.systemDictionarySheetPresenter = systemDictionarySheetPresenter
        self.preferences = (try? service.getPreferences()) ?? AppPreferences()
        self.aiSettings = (try? service.getAISettingsConfig()) ?? AISettingsConfig()
        self.speechService.speechRate = self.preferences.speechRate
        self.reloadAll()
    }

    public func reloadAll(now: Date = Date()) {
        if let fetchedPrefs = try? service.getPreferences() {
            preferences = fetchedPrefs
        }
        aiSettings = (try? service.getAISettingsConfig()) ?? AISettingsConfig()
        speechService.speechRate = preferences.speechRate
        articles = (try? service.listArticles()) ?? []
        reloadVocabState(includeTags: true, includeQuizSummary: true, now: now)
    }

    public func refreshVocabTags() {
        vocabTags = (try? service.listTagsWithCounts()) ?? []
        vocabTagsNeedSync = false
    }

    /// Lightweight scoped refresh for vocab/tag/quiz mutations (avoids re-decoding all articles & preferences).
    public func reloadVocabState(
        includeTags: Bool = true,
        includeQuizSummary: Bool = true,
        now: Date = Date()
    ) {
        vocabCounts = (try? service.vocabCounts()) ?? .init()
        if includeTags {
            refreshVocabTags()
        } else {
            vocabTagsNeedSync = true
        }
        dueActiveQuizCount = (try? service.dueActiveQuizCount(now: now)) ?? 0
        if includeQuizSummary {
            quizHomeSummary = (try? service.quizHomeSummary(scope: quizScope, now: now)) ?? .init()
        }
        dataRevision += 1
    }

    public func openArticle(id: String, focusIndex: Int? = nil) {
        stopSpeaking()
        pendingReaderFocusIndex = focusIndex
        destination = .reader(articleId: id)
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
            showToast("導覽預覽將於正式整合後於主程式內開啟")
        }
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
        speechService.speechRate = updated.speechRate
        try? service.savePreferences(updated)
        dataRevision += 1
    }

    public func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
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
