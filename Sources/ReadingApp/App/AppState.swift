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

/// Snapshot captured right before answering a quiz slot so `←` rewind-and-revise (#39)
/// can roll back SQLite FSRS state and in-memory counters without double-counting.
public struct QuizAnswerRecord: Equatable, Sendable {
    public let slotIndex: Int
    public let card: QuizCardItem
    public let preEntry: VocabEntry?
    public let chosenRating: QuizRating
    public let preFailedDate: Date?
    public let preWasInRoundWrong: Bool
    public let preWasInAccumulatedWrong: Bool
    public let preWasInSessionGood: Bool
    public let appendedWrapupSlotIndex: Int?
    public let answeredAt: Date

    public init(
        slotIndex: Int,
        card: QuizCardItem,
        preEntry: VocabEntry?,
        chosenRating: QuizRating,
        preFailedDate: Date?,
        preWasInRoundWrong: Bool,
        preWasInAccumulatedWrong: Bool,
        preWasInSessionGood: Bool,
        appendedWrapupSlotIndex: Int?,
        answeredAt: Date
    ) {
        self.slotIndex = slotIndex
        self.card = card
        self.preEntry = preEntry
        self.chosenRating = chosenRating
        self.preFailedDate = preFailedDate
        self.preWasInRoundWrong = preWasInRoundWrong
        self.preWasInAccumulatedWrong = preWasInAccumulatedWrong
        self.preWasInSessionGood = preWasInSessionGood
        self.appendedWrapupSlotIndex = appendedWrapupSlotIndex
        self.answeredAt = answeredAt
    }
}

public struct QuickPreviewCardItem: Identifiable, Equatable, Sendable {
    public var id: String { lemma }
    public let lemma: String
    public let displayForm: String
    public let ipa: String
    public let primaryPos: String
    public let zhBrief: String
    public let definitions: [DictionaryDefinition]
    public let examples: [DictionaryExample]
    public let inflections: [DictionaryInflection]
    public var stage: VocabStatusStage

    public init(
        lemma: String,
        displayForm: String,
        ipa: String = "",
        primaryPos: String = "",
        zhBrief: String = "",
        definitions: [DictionaryDefinition] = [],
        examples: [DictionaryExample] = [],
        inflections: [DictionaryInflection] = [],
        stage: VocabStatusStage = .cramStaged
    ) {
        self.lemma = lemma
        self.displayForm = displayForm
        self.ipa = ipa
        self.primaryPos = primaryPos
        self.zhBrief = zhBrief
        self.definitions = definitions
        self.examples = examples
        self.inflections = inflections
        self.stage = stage
    }
}

public struct QuickPreviewSession: Equatable, Sendable {
    public let tagName: String?
    public var items: [QuickPreviewCardItem]
    public var currentIndex: Int

    public var currentItem: QuickPreviewCardItem? {
        guard items.indices.contains(currentIndex) else { return nil }
        return items[currentIndex]
    }

    public var canGoPrevious: Bool { currentIndex > 0 }
    public var canGoNext: Bool { currentIndex + 1 < items.count }
    public var isLastCard: Bool { !items.isEmpty && currentIndex == items.count - 1 }

    public init(tagName: String?, items: [QuickPreviewCardItem], currentIndex: Int = 0) {
        self.tagName = tagName
        self.items = items
        self.currentIndex = currentIndex
    }
}

@MainActor @Observable
public final class AppState {
    public let service: ReadingService
    public let speechService: SystemSpeechService
    public let systemDictionarySheetPresenter: (any SystemDictionarySheetPresenting)?
    public var destination: MainDestination = .articles
    public var sidebarCollapsed: Bool = false
    public var preferences: AppPreferences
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
    public var isTagCramMode: Bool { quizActiveTagName != nil }
    private var quizSessionHandedOffCramCount: Int = 0
    public var quizRoundWrongLemmas: [String] = []
    public var quizAccumulatedWrongLemmas: [String] = []
    private var quizFailedDates: [String: Date] = [:]
    public var quizFailedTodayLemmas: Set<String> {
        let now = Date()
        return Set(quizFailedDates.compactMap { lemma, date in
            Calendar.current.isDate(date, inSameDayAs: now) ? lemma : nil
        })
    }
    public var quizSessionGoodLemmas: [String] = []

    /// Remaining unanswered cards in the current round (preserved for compatibility with existing callers/tests).
    public var quizQueue: [QuizCardItem] {
        guard quizActiveIndex < quizRoundCards.count else { return [] }
        return Array(quizRoundCards[quizActiveIndex...])
    }

    public var currentQuizCard: QuizCardItem? {
        guard quizRoundCards.indices.contains(quizViewIndex) else { return nil }
        return quizRoundCards[quizViewIndex]
    }

    public var quizRoundTotal: Int { quizRoundCards.count }

    public var isRevisingQuizCard: Bool {
        (quizStage == .card || quizStage == .wrapup) && quizViewIndex < quizActiveIndex
    }

    public var canRewindQuizCard: Bool {
        (quizStage == .card || quizStage == .wrapup) && quizViewIndex > 0
    }

    public var canJumpToActiveQuizCard: Bool {
        isRevisingQuizCard
    }

    public var currentQuizCardHistory: QuizAnswerRecord? {
        quizRoundHistory[quizViewIndex]
    }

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
        do {
            self.service = try ReadingService(
                userDBPath: userDBPath,
                referenceDBPath: refDBPath,
                systemDictionary: sysDict,
                webFetcher: webFetcher
            )
        } catch {
            // Fall back to in-memory DB if disk path fails unexpectedly.
            self.service = try! ReadingService(
                userDBPath: ":memory:",
                referenceDBPath: refDBPath,
                systemDictionary: sysDict,
                webFetcher: webFetcher
            )
        }

        self.preferences = (try? service.getPreferences()) ?? AppPreferences()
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
        self.speechService.speechRate = self.preferences.speechRate
        self.reloadAll()
    }

    public func reloadAll(now: Date = Date()) {
        if let fetchedPrefs = try? service.getPreferences() {
            preferences = fetchedPrefs
        }
        speechService.speechRate = preferences.speechRate
        articles = (try? service.listArticles()) ?? []
        vocabCounts = (try? service.vocabCounts()) ?? .init()
        vocabTags = (try? service.listTagsWithCounts()) ?? []
        dueActiveQuizCount = (try? service.dueActiveQuizCount(now: now)) ?? 0
        quizHomeSummary = (try? service.quizHomeSummary(scope: quizScope, now: now)) ?? .init()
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

    // MARK: - Vocab Tag Operations (#49)

    @discardableResult
    public func addTag(
        _ tagName: String,
        toLemma lemma: String,
        isProperNoun: Bool = false,
        now: Date = Date()
    ) -> [String] {
        do {
            let updated = try service.addTag(tagName, toLemma: lemma, isProperNoun: isProperNoun, now: now)
            reloadAll(now: now)
            return updated
        } catch {
            showToast(error.localizedDescription)
            return (try? service.tags(forLemma: lemma, isProperNoun: isProperNoun)) ?? []
        }
    }

    @discardableResult
    public func removeTag(
        _ tagName: String,
        fromLemma lemma: String,
        isProperNoun: Bool = false,
        now: Date = Date()
    ) -> [String] {
        do {
            let updated = try service.removeTag(tagName, fromLemma: lemma, isProperNoun: isProperNoun, now: now)
            reloadAll(now: now)
            return updated
        } catch {
            showToast("移除標籤失敗")
            return (try? service.tags(forLemma: lemma, isProperNoun: isProperNoun)) ?? []
        }
    }

    public func renameTag(from oldName: String, to newName: String, now: Date = Date()) {
        do {
            try service.renameTag(from: oldName, to: newName, now: now)
            reloadAll(now: now)
            showToast("已將標籤「\(oldName)」更名為「\(ReadingService.normalizeTagName(newName))」")
        } catch {
            showToast("更名標籤失敗：\(error.localizedDescription)")
        }
    }

    public func deleteTag(named name: String, now: Date = Date()) {
        do {
            try service.deleteTag(named: name)
            reloadAll(now: now)
            showToast("已刪除標籤「\(name)」")
        } catch {
            showToast("刪除標籤失敗")
        }
    }

    // MARK: - Batch Import & 4-Way Cram Status Transitions (#50)

    @discardableResult
    public func batchImportCramWords(
        rawText: String,
        tagName: String?,
        now: Date = Date()
    ) -> BatchImportResult? {
        do {
            let result = try service.batchImportCramWords(rawText: rawText, tagName: tagName, now: now)
            reloadAll(now: now)
            if result.totalCount > 0 {
                let tagSuffix = result.tagName.map { "（#\($0)）" } ?? ""
                showToast("已批次處理 \(result.totalCount) 詞：新增 \(result.newEntries.count) 詞、補貼標籤 \(result.existingTaggedEntries.count) 詞\(tagSuffix)")
            }
            return result
        } catch {
            showToast("批次加入失敗：\(error.localizedDescription)")
            return nil
        }
    }

    @discardableResult
    public func setVocabStatusStage(
        lemma: String,
        stage: VocabStatusStage,
        displayForm: String? = nil,
        origin: VocabOrigin = .manual,
        now: Date = Date()
    ) -> VocabEntry? {
        do {
            let saved = try service.setVocabStatusStage(
                lemma: lemma,
                stage: stage,
                displayForm: displayForm,
                origin: origin,
                now: now
            )
            reloadAll(now: now)
            switch stage {
            case .cramStaged:
                showToast("已退回「考前暫存」")
            case .unknown:
                showToast("已轉正為主動單字「不會」（排於明天複習）")
            case .learning:
                showToast("已轉正為主動單字「不熟」")
            case .mastered:
                showToast("已轉正為主動單字「已掌握」")
            }
            return saved
        } catch {
            showToast("更新詞條狀態失敗")
            return nil
        }
    }

    // MARK: - Quick Preview Flow (#51)

    public func startQuickPreview(from result: BatchImportResult) {
        guard !result.newEntries.isEmpty else {
            quickPreviewSession = nil
            return
        }
        let cards: [QuickPreviewCardItem] = result.newEntries.map { entry in
            let detail = try? service.vocabDetail(lemma: entry.lemma, isProperNoun: false)
            let dict = detail?.dictionaryEntry
            return QuickPreviewCardItem(
                lemma: entry.lemma,
                displayForm: entry.displayForm,
                ipa: dict?.ipa ?? "",
                primaryPos: dict?.primaryPos ?? "",
                zhBrief: dict?.zhBrief ?? "",
                definitions: dict?.definitions ?? [],
                examples: dict?.examples ?? [],
                inflections: dict?.inflections ?? [],
                stage: .cramStaged
            )
        }
        quickPreviewSession = QuickPreviewSession(tagName: result.tagName, items: cards, currentIndex: 0)
    }

    public func setQuickPreviewStage(_ stage: VocabStatusStage, now: Date = Date()) {
        guard var session = quickPreviewSession,
              let item = session.currentItem else { return }
        if setVocabStatusStage(lemma: item.lemma, stage: stage, displayForm: item.displayForm, origin: .manual, now: now) != nil {
            session.items[session.currentIndex].stage = stage
            quickPreviewSession = session
        }
    }

    public func quickPreviewNext() {
        guard var session = quickPreviewSession, session.canGoNext else { return }
        stopSpeaking()
        session.currentIndex += 1
        quickPreviewSession = session
    }

    public func quickPreviewPrevious() {
        guard var session = quickPreviewSession, session.canGoPrevious else { return }
        stopSpeaking()
        session.currentIndex -= 1
        quickPreviewSession = session
    }

    public func finishQuickPreview() {
        stopSpeaking()
        quickPreviewSession = nil
    }

    // MARK: - Reader Lookup Shortcut Operations (#32)

    @discardableResult
    public func applyLookupFamiliarityShortcut(
        _ familiarity: Familiarity,
        for lookup: WordLookupResult,
        articleId: String? = nil,
        focusIndex: Int? = nil,
        now: Date = Date()
    ) -> WordLookupResult? {
        let wasActive = lookup.generalEntry?.entryKind == .active
        let display = lookup.lemma.isEmpty ? lookup.surfaceForm : lookup.lemma
        let origin: VocabOrigin = {
            if let articleId, let focusIndex {
                return .article(articleId: articleId, focusIndex: focusIndex)
            }
            return .manual
        }()
        do {
            _ = try service.setFamiliarity(
                lemma: lookup.lemma,
                familiarity: familiarity,
                displayForm: lookup.surfaceForm,
                origin: origin,
                now: now
            )
            reloadAll()
            if wasActive {
                showToast("已將「\(display)」設為「\(familiarity.displayTitle)」")
            } else {
                showToast("已收錄「\(display)」並設為「\(familiarity.displayTitle)」")
            }
            return try service.lookupWord(surfaceForm: lookup.surfaceForm, preferProperNoun: false)
        } catch {
            showToast("更新熟悉度失敗")
            return nil
        }
    }

    @discardableResult
    public func applyLookupRemoveShortcut(for lookup: WordLookupResult) -> WordLookupResult? {
        let display = lookup.lemma.isEmpty ? lookup.surfaceForm : lookup.lemma
        do {
            if lookup.showingProperNoun, lookup.properNounEntry != nil {
                try service.removeProperNoun(lemma: lookup.lemma)
                reloadAll()
                showToast("已移除專有名詞「\(lookup.properNounEntry?.displayForm ?? display)」")
                return try service.lookupWord(surfaceForm: lookup.surfaceForm, preferProperNoun: false)
            } else if lookup.generalEntry != nil {
                try service.removeGeneralEntry(lemma: lookup.lemma)
                reloadAll()
                showToast("已從單字庫移除「\(display)」")
                return try service.lookupWord(surfaceForm: lookup.surfaceForm, preferProperNoun: false)
            } else {
                showToast("「\(display)」尚未加入單字庫")
                return lookup
            }
        } catch {
            showToast("移除失敗")
            return nil
        }
    }

    // MARK: - Flashcard Quiz Operations (#36)

    public func refreshQuizSummary(now: Date = Date()) {
        vocabTags = (try? service.listTagsWithCounts()) ?? []
        dueActiveQuizCount = (try? service.dueActiveQuizCount(now: now)) ?? 0
        quizHomeSummary = (try? service.quizHomeSummary(scope: quizScope, now: now)) ?? .init()
    }

    public func setQuizIncludePosFamily(_ included: Bool, now: Date = Date()) {
        quizScope.includePosFamily = included
        refreshQuizSummary(now: now)
    }

    public func setQuizIncludeRelated(_ included: Bool, now: Date = Date()) {
        quizScope.includeRelated = included
        refreshQuizSummary(now: now)
    }

    public func startQuiz(now: Date = Date()) {
        stopSpeaking()
        do {
            let cards = try service.buildQuizRound(scope: quizScope, now: now)
            resetSessionStateForNewStart(cards: cards, isEarlyPractice: false)
            if cards.isEmpty {
                showToast("今日待複習已完成")
                refreshQuizSummary(now: now)
            }
        } catch {
            showToast("載入測驗題目失敗")
        }
    }

    public func startEarlyPracticeQuiz(now: Date = Date()) {
        stopSpeaking()
        do {
            let cards = try service.buildEarlyPracticeRound(scope: quizScope, now: now)
            if cards.isEmpty {
                showToast("目前單字庫還沒有可提前複習的單字")
                refreshQuizSummary(now: now)
                return
            }
            resetSessionStateForNewStart(cards: cards, isEarlyPractice: true, activeTagName: nil)
            showToast("已開啟提前複習（抽出最近快到期的 \(cards.count) 題）")
        } catch {
            showToast("載入提前複習題目失敗")
        }
    }

    public func startTagCramQuiz(tagName: String, now: Date = Date()) {
        stopSpeaking()
        do {
            let cards = try service.buildTagCramRound(tagName: tagName, now: now)
            if cards.isEmpty {
                showToast("標籤「#\(tagName)」目前沒有可刷題的詞條")
                refreshQuizSummary(now: now)
                return
            }
            resetSessionStateForNewStart(cards: cards, isEarlyPractice: false, activeTagName: tagName)
            reloadAll(now: now)
            showToast("已開啟「#\(tagName)」標籤刷題（共 \(cards.count) 題）")
        } catch {
            showToast("載入標籤刷題失敗")
        }
    }

    public func handOffTagToLongTermReview(tagName: String, now: Date = Date()) {
        do {
            try service.handOffTagToLongTermReview(tagName: tagName, now: now)
            reloadAll(now: now)
            showToast("已將「#\(tagName)」的考前暫存詞條轉入長期複習池（每日至多帶入 2 題）")
        } catch {
            showToast("轉入長期複習失敗")
        }
    }

    public func toggleQuizHint() {
        guard (quizStage == .card || quizStage == .wrapup), currentQuizCard != nil else {
            return
        }
        quizShowHint.toggle()
        if !quizShowHint {
            resetQuizHintTranslationState()
        }
    }

    /// Toggles the cloze Chinese translation (`T`) beneath the expanded quiz example (`E`).
    /// Returns an `OfflineBatchTranslationRequest` when Apple offline translation is needed.
    @discardableResult
    public func toggleQuizHintTranslation() -> OfflineBatchTranslationRequest? {
        guard (quizStage == .card || quizStage == .wrapup),
              quizShowHint,
              let card = currentQuizCard,
              let hint = card.hintSentence else {
            return nil
        }

        if quizShowHintTranslation {
            resetQuizHintTranslationState()
            return nil
        }

        quizShowHintTranslation = true
        quizHintTranslationError = nil

        let trimmedEn = hint.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        let enRanges = ExampleHighlightHelper.matchEnglishTargetRanges(
            in: trimmedEn,
            lemma: card.lemma,
            surfaceForms: hint.matchedSurfaceForms + [card.displayWord],
            inflections: card.dictionaryEntry?.inflections.map(\.form) ?? [],
            resolveLemma: { [service] word in service.resolveLemma(for: word).lemma }
        )
        let maskedEn = ExampleHighlightHelper.maskEnglishSentenceForCloze(trimmedEn, ranges: enRanges)
        let clozeCacheKey = "cloze::\(maskedEn)"

        let cachedMap = (try? service.cachedExampleTranslations(for: [trimmedEn, clozeCacheKey])) ?? [:]
        let builtInZh = hint.translationZh?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedFull = (builtInZh?.isEmpty == false) ? builtInZh : cachedMap[trimmedEn]

        if let resolvedFull, !resolvedFull.isEmpty {
            quizHintFullTranslation = resolvedFull
            let literalMatches = ExampleHighlightHelper.matchChineseTargetRanges(
                in: resolvedFull,
                definitions: card.definitions,
                zhBrief: card.dictionaryEntry?.zhBrief ?? ""
            )
            if !literalMatches.isEmpty || quizFlipped || maskedEn == trimmedEn {
                quizHintClozeTranslation = nil
                quizHintTranslationLoading = false
                return nil
            }
            if let cachedCloze = cachedMap[clozeCacheKey], !cachedCloze.isEmpty {
                quizHintClozeTranslation = cachedCloze
                quizHintTranslationLoading = false
                return nil
            }
            if AppleTranslationSupport.isAvailable {
                quizHintTranslationLoading = true
                return OfflineBatchTranslationRequest(
                    lemma: card.lemma,
                    displayForm: card.displayWord,
                    items: [OfflineTranslationBatchItem(key: clozeCacheKey, sourceText: maskedEn)]
                )
            } else {
                quizHintTranslationLoading = false
                return nil
            }
        }

        var items: [OfflineTranslationBatchItem] = [
            OfflineTranslationBatchItem(key: trimmedEn, sourceText: trimmedEn)
        ]
        if maskedEn != trimmedEn {
            items.append(OfflineTranslationBatchItem(key: clozeCacheKey, sourceText: maskedEn))
        }

        if AppleTranslationSupport.isAvailable {
            quizHintTranslationLoading = true
            return OfflineBatchTranslationRequest(
                lemma: card.lemma,
                displayForm: card.displayWord,
                items: items
            )
        } else {
            quizHintTranslationError = ExampleTranslationPresentation.unsupportedSystemNotice
            quizHintTranslationLoading = false
            return nil
        }
    }

    /// Resolves the current hint translation via an injected `SentenceTranslating` (used in headless tests).
    public func resolveQuizHintTranslation(using translator: any SentenceTranslating) async {
        guard (quizStage == .card || quizStage == .wrapup),
              quizShowHint,
              let card = currentQuizCard,
              let hint = card.hintSentence else { return }

        let trimmedEn = hint.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        let enRanges = ExampleHighlightHelper.matchEnglishTargetRanges(
            in: trimmedEn,
            lemma: card.lemma,
            surfaceForms: hint.matchedSurfaceForms + [card.displayWord],
            inflections: card.dictionaryEntry?.inflections.map(\.form) ?? [],
            resolveLemma: { [service] word in service.resolveLemma(for: word).lemma }
        )
        let maskedEn = ExampleHighlightHelper.maskEnglishSentenceForCloze(trimmedEn, ranges: enRanges)
        let clozeCacheKey = "cloze::\(maskedEn)"

        let _ = toggleQuizHintTranslation()
        guard quizShowHintTranslation else { return }

        do {
            var pairs: [(String, String)] = []
            if quizHintFullTranslation == nil {
                let fullZh = try await translator.translateToTraditionalChinese(trimmedEn)
                pairs.append((trimmedEn, fullZh))
            }
            if maskedEn != trimmedEn && quizHintClozeTranslation == nil {
                let clozeZh = try await translator.translateToTraditionalChinese(maskedEn)
                pairs.append((clozeCacheKey, clozeZh))
            }
            if !pairs.isEmpty {
                let req = OfflineBatchTranslationRequest(lemma: card.lemma, displayForm: card.displayWord, items: [])
                applyQuizHintTranslationCompletion(request: req, result: .success(pairs))
            }
        } catch {
            quizHintTranslationLoading = false
            quizHintTranslationError = ExampleTranslationPresentation.missingLanguagePackNotice
        }
    }

    public func applyQuizHintTranslationCompletion(
        request: OfflineBatchTranslationRequest,
        result: Result<[(String, String)], Error>
    ) {
        quizHintTranslationLoading = false
        switch result {
        case .success(let pairs):
            try? service.saveExampleTranslations(
                pairs.map { (sourceText: $0.0, translatedZh: $0.1) }
            )
            guard let card = currentQuizCard,
                  card.lemma.lowercased() == request.lemma.lowercased(),
                  let hint = card.hintSentence else { return }
            let trimmedEn = hint.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
            for (key, value) in pairs {
                if key == trimmedEn {
                    quizHintFullTranslation = value
                } else if key.hasPrefix("cloze::") {
                    quizHintClozeTranslation = value
                }
            }
            quizHintTranslationError = nil
        case .failure(let error):
            if error is CancellationError { return }
            quizHintTranslationError = ExampleTranslationPresentation.missingLanguagePackNotice
        }
    }

    private func resetQuizHintTranslationState() {
        quizShowHintTranslation = false
        quizHintFullTranslation = nil
        quizHintClozeTranslation = nil
        quizHintTranslationLoading = false
        quizHintTranslationError = nil
    }

    public func goToPreviousQuizCard() {
        guard canRewindQuizCard else { return }
        stopSpeaking()
        quizViewIndex -= 1
        quizFlipped = false
        quizShowHint = false
        resetQuizHintTranslationState()
    }

    public func jumpToActiveQuizCard() {
        guard canJumpToActiveQuizCard else { return }
        stopSpeaking()
        quizFlipped = false
        quizShowHint = false
        resetQuizHintTranslationState()
        if quizActiveIndex >= quizRoundCards.count {
            if quizStage == .wrapup {
                quizStage = .done
            } else if quizStage == .card {
                quizStage = .checkpoint
            }
            return
        }
        quizViewIndex = quizActiveIndex
    }

    public func revealQuizAnswer() {
        guard (quizStage == .card || quizStage == .wrapup), currentQuizCard != nil else {
            return
        }
        quizFlipped = true
    }

    @discardableResult
    public func rateCurrentQuizCard(_ rating: FSRSRating, now: Date = Date()) -> QuizRatingFeedback? {
        guard let card = currentQuizCard else { return nil }
        if !isTagCramMode && card.usesThreeKeyInitialRating {
            let mapped: QuizRating = (rating == .again) ? .again : .extendedLearning
            return rateCurrentQuizCard(quizRating: mapped, now: now)
        }
        return rateCurrentQuizCard(quizRating: rating == .again ? QuizRating.again : .good, now: now)
    }

    @discardableResult
    public func rateCurrentExtendedQuizCard(_ rating: ExtendedInitialRating, now: Date = Date()) -> QuizRatingFeedback? {
        let mapped: QuizRating
        switch rating {
        case .unknown: mapped = .again
        case .learning: mapped = .extendedLearning
        case .mastered: mapped = .extendedMastered
        }
        return rateCurrentQuizCard(quizRating: mapped, now: now)
    }

    @discardableResult
    public func rateCurrentQuizCard(quizRating rating: QuizRating, now: Date = Date()) -> QuizRatingFeedback? {
        guard (quizStage == .card || quizStage == .wrapup), let card = currentQuizCard else {
            return nil
        }
        stopSpeaking()

        if isRevisingQuizCard {
            return reviseViewedQuizCard(with: rating, now: now)
        }

        let slotIndex = quizActiveIndex
        let lemma = card.lemma
        let wasExtended = card.usesThreeKeyInitialRating
        let preEntry = try? service.vocabEntry(lemma: lemma, isProperNoun: card.entry.isProperNoun)
        let preFailedDate = quizFailedDates[lemma]
        let preWasInRoundWrong = quizRoundWrongLemmas.contains(lemma)
        let preWasInAccumulatedWrong = quizAccumulatedWrongLemmas.contains(lemma)
        let preWasInSessionGood = quizSessionGoodLemmas.contains(lemma)
        var appendedWrapupSlotIndex: Int? = nil

        let feedback: QuizRatingFeedback
        if isTagCramMode {
            guard let cramOutcome = applyTagCramRating(
                card: card,
                rating: rating,
                countTowardsTotal: true,
                now: now
            ) else {
                showToast("儲存標籤刷題結果失敗")
                return nil
            }
            appendedWrapupSlotIndex = cramOutcome.appendedSlotIndex
            feedback = cramOutcome.feedback
            reloadAll(now: now)
            showToast("標籤刷題「\(card.displayWord)」：\(cramOutcome.feedback.intervalLabel)")
        } else if card.isAnchor && rating == .good {
            quizTotalReviewed += 1
            feedback = QuizRatingFeedback(
                lemma: lemma,
                rating: .good,
                quizRating: .good,
                wasExtended: false,
                wasAnchor: true,
                updatedEntry: nil,
                outcome: nil,
                intervalLabel: "熟詞陪考（不變動排程）"
            )
            showToast("熟詞陪考通過（不重複延長 FSRS 間隔）")
        } else {
            let failedBeforeToday = hasFailedSameDay(entry: preEntry ?? card.entry, preFailedDate: preFailedDate, now: now)
            if rating.isWrong {
                quizFailedDates[lemma] = now
            }
            do {
                let (saved, outcome): (VocabEntry, FSRSReviewOutcome)
                let intervalLabel: String
                if wasExtended {
                    let extRating: ExtendedInitialRating = {
                        switch rating {
                        case .again: return .unknown
                        case .extendedLearning, .good: return .learning
                        case .extendedMastered: return .mastered
                        }
                    }()
                    (saved, outcome) = try service.recordExtendedQuizReview(
                        lemma: lemma,
                        rating: extRating,
                        now: now
                    )
                    intervalLabel = service.previewExtendedIntervalLabel(for: extRating)
                } else {
                    (saved, outcome) = try service.recordQuizReview(
                        lemma: lemma,
                        rating: rating.fsrsRating,
                        failedToday: failedBeforeToday,
                        now: now
                    )
                    if rating == .again {
                        intervalLabel = "留待重考"
                    } else if failedBeforeToday {
                        intervalLabel = "1 天後驗證"
                    } else {
                        let days = max(1, Int(outcome.intervalDays.rounded()))
                        intervalLabel = "\(days) 天後"
                    }
                }

                quizTotalReviewed += 1

                if quizStage == .card {
                    quizRoundAnswered += 1
                    if rating.isWrong {
                        quizRoundAgainCount += 1
                        if !quizRoundWrongLemmas.contains(lemma) {
                            quizRoundWrongLemmas.append(lemma)
                        }
                        if !quizAccumulatedWrongLemmas.contains(lemma) {
                            quizAccumulatedWrongLemmas.append(lemma)
                        }
                    } else {
                        quizRoundGoodCount += 1
                        quizAccumulatedWrongLemmas.removeAll { $0 == lemma }
                        quizSessionGoodLemmas.removeAll { $0 == lemma }
                        quizSessionGoodLemmas.insert(lemma, at: 0)
                    }
                } else if quizStage == .wrapup {
                    if rating.isWrong {
                        if !quizAccumulatedWrongLemmas.contains(lemma) {
                            quizAccumulatedWrongLemmas.append(lemma)
                        }
                        quizSessionGoodLemmas.removeAll { $0 == lemma }
                        if let refreshedCard = try? service.makeQuizCard(for: saved, isAnchor: false) {
                            appendedWrapupSlotIndex = quizRoundCards.count
                            quizRoundCards.append(refreshedCard)
                        }
                    } else {
                        quizAccumulatedWrongLemmas.removeAll { $0 == lemma }
                    }
                }

                feedback = QuizRatingFeedback(
                    lemma: lemma,
                    rating: rating.fsrsRating,
                    quizRating: rating,
                    wasExtended: wasExtended,
                    wasAnchor: card.isAnchor,
                    updatedEntry: saved,
                    outcome: outcome,
                    intervalLabel: intervalLabel
                )

                reloadAll(now: now)

                let famTitle = outcome.familiarity.displayTitle
                if wasExtended {
                    showToast("「\(card.displayWord)」轉為主動單字（\(famTitle) · \(intervalLabel)）")
                } else {
                    showToast("已評「\(rating.displayTitle)」→ 單字庫：\(famTitle)（\(intervalLabel)）")
                }
            } catch {
                showToast("儲存測驗結果失敗")
                return nil
            }
        }

        quizRoundHistory[slotIndex] = QuizAnswerRecord(
            slotIndex: slotIndex,
            card: card,
            preEntry: preEntry,
            chosenRating: rating,
            preFailedDate: preFailedDate,
            preWasInRoundWrong: preWasInRoundWrong,
            preWasInAccumulatedWrong: preWasInAccumulatedWrong,
            preWasInSessionGood: preWasInSessionGood,
            appendedWrapupSlotIndex: appendedWrapupSlotIndex,
            answeredAt: now
        )

        quizActiveIndex += 1
        quizViewIndex = quizActiveIndex

        // Always reset flip, hint, and hint-translation state when moving to the next card.
        quizFlipped = false
        quizShowHint = false
        resetQuizHintTranslationState()

        if quizActiveIndex >= quizRoundCards.count {
            if isTagCramMode {
                quizStage = .done
            } else if quizStage == .card {
                quizStage = .checkpoint
            } else if quizStage == .wrapup {
                quizStage = .done
            }
        }

        return feedback
    }

    private func reviseViewedQuizCard(with newRating: QuizRating, now: Date) -> QuizRatingFeedback? {
        let slotIndex = quizViewIndex
        guard let record = quizRoundHistory[slotIndex] else { return nil }
        let card = record.card
        let lemma = card.lemma
        let wasExtended = card.usesThreeKeyInitialRating

        // 1. Roll back SQLite verbatim to pre-answer snapshot (no double-counting reps/lapses).
        do {
            try service.restoreVocabEntrySnapshot(record.preEntry, lemma: lemma)
        } catch {
            showToast("回滾作答快照失敗")
            return nil
        }

        // 2. Roll back old rating's in-memory delta for this slot.
        let oldRating = record.chosenRating
        if quizStage == .card && !(card.isAnchor && oldRating == .good) {
            if oldRating.isWrong {
                quizRoundAgainCount = max(0, quizRoundAgainCount - 1)
            } else {
                quizRoundGoodCount = max(0, quizRoundGoodCount - 1)
            }
        }
        if let appendedIdx = record.appendedWrapupSlotIndex,
           appendedIdx >= quizActiveIndex,
           appendedIdx < quizRoundCards.count,
           quizRoundCards[appendedIdx].lemma == lemma {
            quizRoundCards.remove(at: appendedIdx)
            // Shift any later stored appendedWrapupSlotIndex values so subsequent revisions stay aligned.
            for (k, existingRec) in quizRoundHistory {
                if let laterIdx = existingRec.appendedWrapupSlotIndex, laterIdx > appendedIdx {
                    quizRoundHistory[k] = QuizAnswerRecord(
                        slotIndex: existingRec.slotIndex,
                        card: existingRec.card,
                        preEntry: existingRec.preEntry,
                        chosenRating: existingRec.chosenRating,
                        preFailedDate: existingRec.preFailedDate,
                        preWasInRoundWrong: existingRec.preWasInRoundWrong,
                        preWasInAccumulatedWrong: existingRec.preWasInAccumulatedWrong,
                        preWasInSessionGood: existingRec.preWasInSessionGood,
                        appendedWrapupSlotIndex: laterIdx - 1,
                        answeredAt: existingRec.answeredAt
                    )
                }
            }
        }

        // Restore lemma's prior membership in wrong/good/failed sets before applying new rating.
        quizFailedDates[lemma] = record.preFailedDate
        if !record.preWasInRoundWrong {
            quizRoundWrongLemmas.removeAll { $0 == lemma }
        } else if !quizRoundWrongLemmas.contains(lemma) {
            quizRoundWrongLemmas.append(lemma)
        }
        if !record.preWasInAccumulatedWrong {
            quizAccumulatedWrongLemmas.removeAll { $0 == lemma }
        } else if !quizAccumulatedWrongLemmas.contains(lemma) {
            quizAccumulatedWrongLemmas.append(lemma)
        }
        if !record.preWasInSessionGood {
            quizSessionGoodLemmas.removeAll { $0 == lemma }
        } else if !quizSessionGoodLemmas.contains(lemma) {
            quizSessionGoodLemmas.append(lemma)
        }

        // 3. Re-apply new rating on top of the restored snapshot.
        var newAppendedWrapupIdx: Int? = nil
        let feedback: QuizRatingFeedback
        if isTagCramMode {
            guard let cramOutcome = applyTagCramRating(
                card: card,
                rating: newRating,
                countTowardsTotal: false,
                now: now
            ) else {
                showToast("修正標籤刷題結果失敗")
                return nil
            }
            newAppendedWrapupIdx = cramOutcome.appendedSlotIndex
            feedback = cramOutcome.feedback
        } else if card.isAnchor && newRating == .good {
            feedback = QuizRatingFeedback(
                lemma: lemma,
                rating: .good,
                quizRating: .good,
                wasExtended: false,
                wasAnchor: true,
                updatedEntry: nil,
                outcome: nil,
                intervalLabel: "熟詞陪考（不變動排程）"
            )
        } else {
            let failedBeforeToday = hasFailedSameDay(entry: record.preEntry ?? card.entry, preFailedDate: record.preFailedDate, now: now)
            if newRating.isWrong {
                quizFailedDates[lemma] = now
            }
            do {
                let (saved, outcome): (VocabEntry, FSRSReviewOutcome)
                let intervalLabel: String
                if wasExtended {
                    let extRating: ExtendedInitialRating = {
                        switch newRating {
                        case .again: return .unknown
                        case .extendedLearning, .good: return .learning
                        case .extendedMastered: return .mastered
                        }
                    }()
                    (saved, outcome) = try service.recordExtendedQuizReview(
                        lemma: lemma,
                        rating: extRating,
                        now: now
                    )
                    intervalLabel = service.previewExtendedIntervalLabel(for: extRating)
                } else {
                    (saved, outcome) = try service.recordQuizReview(
                        lemma: lemma,
                        rating: newRating.fsrsRating,
                        failedToday: failedBeforeToday,
                        now: now
                    )
                    if newRating == .again {
                        intervalLabel = "留待重考"
                    } else if failedBeforeToday {
                        intervalLabel = "1 天後驗證"
                    } else {
                        let days = max(1, Int(outcome.intervalDays.rounded()))
                        intervalLabel = "\(days) 天後"
                    }
                }

                if quizStage == .card {
                    if newRating.isWrong {
                        quizRoundAgainCount += 1
                        if !quizRoundWrongLemmas.contains(lemma) {
                            quizRoundWrongLemmas.append(lemma)
                        }
                        if !quizAccumulatedWrongLemmas.contains(lemma) {
                            quizAccumulatedWrongLemmas.append(lemma)
                        }
                    } else {
                        quizRoundGoodCount += 1
                        quizAccumulatedWrongLemmas.removeAll { $0 == lemma }
                        quizSessionGoodLemmas.removeAll { $0 == lemma }
                        quizSessionGoodLemmas.insert(lemma, at: 0)
                    }
                } else if quizStage == .wrapup {
                    if newRating.isWrong {
                        if !quizAccumulatedWrongLemmas.contains(lemma) {
                            quizAccumulatedWrongLemmas.append(lemma)
                        }
                        quizSessionGoodLemmas.removeAll { $0 == lemma }
                        if let refreshedCard = try? service.makeQuizCard(for: saved, isAnchor: false) {
                            newAppendedWrapupIdx = quizRoundCards.count
                            quizRoundCards.append(refreshedCard)
                        }
                    } else {
                        quizAccumulatedWrongLemmas.removeAll { $0 == lemma }
                    }
                }

                feedback = QuizRatingFeedback(
                    lemma: lemma,
                    rating: newRating.fsrsRating,
                    quizRating: newRating,
                    wasExtended: wasExtended,
                    wasAnchor: card.isAnchor,
                    updatedEntry: saved,
                    outcome: outcome,
                    intervalLabel: intervalLabel
                )
            } catch {
                showToast("修正測驗結果失敗")
                return nil
            }
        }

        // Preserve original preEntry snapshot so repeated revisions never drift.
        quizRoundHistory[slotIndex] = QuizAnswerRecord(
            slotIndex: slotIndex,
            card: record.card,
            preEntry: record.preEntry,
            chosenRating: newRating,
            preFailedDate: record.preFailedDate,
            preWasInRoundWrong: record.preWasInRoundWrong,
            preWasInAccumulatedWrong: record.preWasInAccumulatedWrong,
            preWasInSessionGood: record.preWasInSessionGood,
            appendedWrapupSlotIndex: newAppendedWrapupIdx,
            answeredAt: now
        )

        reloadAll(now: now)
        showToast("已回滾快照並修正第 \(slotIndex + 1) 題「\(card.displayWord)」為「\(newRating.displayTitle)」")
        return feedback
    }

    private func applyTagCramRating(
        card: QuizCardItem,
        rating: QuizRating,
        countTowardsTotal: Bool,
        now: Date
    ) -> (feedback: QuizRatingFeedback, appendedSlotIndex: Int?)? {
        do {
            let result = try service.recordTagCramReview(
                lemma: card.lemma,
                isProperNoun: card.entry.isProperNoun,
                rating: rating.fsrsRating,
                now: now
            )
            if countTowardsTotal {
                quizTotalReviewed += 1
                quizRoundAnswered += 1
            }
            var appendedIdx: Int? = nil
            if rating.isWrong {
                quizRoundAgainCount += 1
                if result.shouldRequeueInRound {
                    let refreshed = (try? service.makeQuizCard(for: result.entry, isAnchor: false)) ?? card
                    appendedIdx = quizRoundCards.count
                    quizRoundCards.append(refreshed)
                }
            } else {
                quizRoundGoodCount += 1
            }
            let feedback = QuizRatingFeedback(
                lemma: card.lemma,
                rating: rating.fsrsRating,
                quizRating: rating,
                wasExtended: false,
                wasAnchor: false,
                updatedEntry: result.didMutateFSRS ? result.entry : nil,
                outcome: result.outcome,
                intervalLabel: result.intervalLabel
            )
            return (feedback, appendedIdx)
        } catch {
            return nil
        }
    }

    public func returnToQuizHome(now: Date = Date()) {
        stopSpeaking()
        quizRoundCards = []
        quizActiveIndex = 0
        quizViewIndex = 0
        quizRoundHistory = [:]
        quizFlipped = false
        quizShowHint = false
        resetQuizHintTranslationState()
        quizRoundNumber = 1
        quizRoundAnswered = 0
        quizRoundAgainCount = 0
        quizRoundGoodCount = 0
        quizTotalReviewed = 0
        quizIsEarlyPractice = false
        quizActiveTagName = nil
        quizSessionHandedOffCramCount = 0
        quizRoundWrongLemmas = []
        quizAccumulatedWrongLemmas = []
        quizSessionGoodLemmas = []
        quizStage = .home
        refreshQuizSummary(now: now)
    }

    private func hasFailedSameDay(entry: VocabEntry, preFailedDate: Date? = nil, now: Date) -> Bool {
        let cal = Calendar.current
        if let failedAt = preFailedDate ?? quizFailedDates[entry.lemma], cal.isDate(failedAt, inSameDayAs: now) {
            return true
        }
        if entry.fsrsLapses > 0,
           let lastReview = entry.fsrsLastReviewAt,
           cal.isDate(lastReview, inSameDayAs: now),
           entry.familiarity != .mastered
        {
            if let dueAt = entry.fsrsDueAt, dueAt <= now {
                return true
            }
            if entry.familiarity == .unknown {
                return true
            }
        }
        return false
    }

    // MARK: - Round 2+ Continuation, Wrapup & Done Restart (#37)

    /// Previews what the next continuation round will contain without mutating session state.
    public func previewNextQuizRoundPlan(now: Date = Date()) -> QuizContinuationPlan {
        let remainingCramBudget = max(0, ReadingService.maxHandedOffCramPerDailyRound - quizSessionHandedOffCramCount)
        return (try? service.buildContinuationRound(
            roundWrongLemmas: quizRoundWrongLemmas,
            accumulatedWrongLemmas: quizAccumulatedWrongLemmas,
            sessionGoodLemmas: Set(quizSessionGoodLemmas),
            scope: quizScope,
            maxHandedOffCramPerRound: remainingCramBudget,
            now: now
        )) ?? QuizContinuationPlan()
    }

    /// Starts the next 20-card round (infinite continuation): up to 5 highest-difficulty wrong cards
    /// interleaved into fresh due cards. Transitions to `.done` if no due or wrong cards remain.
    public func continueNextQuizRound(now: Date = Date()) {
        stopSpeaking()
        do {
            let remainingCramBudget = max(0, ReadingService.maxHandedOffCramPerDailyRound - quizSessionHandedOffCramCount)
            let plan = try service.buildContinuationRound(
                roundWrongLemmas: quizRoundWrongLemmas,
                accumulatedWrongLemmas: quizAccumulatedWrongLemmas,
                sessionGoodLemmas: Set(quizSessionGoodLemmas),
                scope: quizScope,
                maxHandedOffCramPerRound: remainingCramBudget,
                now: now
            )
            guard !plan.cards.isEmpty else {
                quizStage = .done
                refreshQuizSummary(now: now)
                return
            }
            quizSessionHandedOffCramCount += plan.cards.filter { $0.entry.entryKind == .cramStaged }.count
            quizRoundNumber += 1
            quizRoundAnswered = 0
            quizRoundAgainCount = 0
            quizRoundGoodCount = 0
            quizIsEarlyPractice = false
            quizRoundWrongLemmas = []
            quizRoundCards = plan.cards
            quizActiveIndex = 0
            quizViewIndex = 0
            quizRoundHistory = [:]
            quizFlipped = false
            quizShowHint = false
            resetQuizHintTranslationState()
            quizStage = .card
            showToast("進入第 \(quizRoundNumber) 輪：\(plan.freshDueLemmas.count) 題新到期＋\(plan.carryOverLemmas.count) 題上輪不會")
        } catch {
            showToast("載入下一輪失敗")
        }
    }

    /// Triggered by "先到這邊" on the checkpoint screen:
    /// - If no unresolved wrong words remain -> goes straight to `.done`.
    /// - Otherwise enters `.wrapup` mode with familiar anchor cards interleaved every 2 wrong cards.
    public func stopAndWrapupQuiz(now: Date = Date()) {
        stopSpeaking()
        guard !quizAccumulatedWrongLemmas.isEmpty else {
            quizRoundCards = []
            quizActiveIndex = 0
            quizViewIndex = 0
            quizRoundHistory = [:]
            quizFlipped = false
            quizShowHint = false
            resetQuizHintTranslationState()
            quizStage = .done
            refreshQuizSummary(now: now)
            return
        }
        do {
            let wrapupQueue = try service.buildWrapupQueue(
                wrongLemmas: quizAccumulatedWrongLemmas,
                anchorLemmas: quizSessionGoodLemmas
            )
            guard !wrapupQueue.isEmpty else {
                quizStage = .done
                refreshQuizSummary(now: now)
                return
            }
            let wrongCount = wrapupQueue.filter { !$0.isAnchor }.count
            let anchorCount = wrapupQueue.filter(\.isAnchor).count
            quizRoundCards = wrapupQueue
            quizActiveIndex = 0
            quizViewIndex = 0
            quizRoundHistory = [:]
            quizFlipped = false
            quizShowHint = false
            resetQuizHintTranslationState()
            quizStage = .wrapup
            showToast("進入錯題收尾模式：重考 \(wrongCount) 個不會單字（穿插 \(anchorCount) 個熟詞緩衝）")
        } catch {
            showToast("載入錯題收尾模式失敗")
        }
    }

    /// Triggered by "再次測驗" on the `.done` screen:
    /// Starts a fresh due round if due words exist; otherwise immediately starts early practice.
    public func restartQuizFromDone(now: Date = Date()) {
        if let activeTag = quizActiveTagName {
            startTagCramQuiz(tagName: activeTag, now: now)
            return
        }
        stopSpeaking()
        do {
            let dueCards = try service.buildQuizRound(scope: quizScope, now: now)
            if !dueCards.isEmpty {
                resetSessionStateForNewStart(cards: dueCards, isEarlyPractice: false)
                showToast("已再次開始測驗（本輪 \(dueCards.count) 題）")
                return
            }
            let earlyCards = try service.buildEarlyPracticeRound(scope: quizScope, now: now)
            if !earlyCards.isEmpty {
                resetSessionStateForNewStart(cards: earlyCards, isEarlyPractice: true)
                showToast("已再次開始測驗（提前複習 \(earlyCards.count) 題）")
                return
            }
            returnToQuizHome(now: now)
            showToast("目前單字庫還沒有可測驗的單字")
        } catch {
            showToast("重新開始測驗失敗")
        }
    }

    private func resetSessionStateForNewStart(
        cards: [QuizCardItem],
        isEarlyPractice: Bool,
        activeTagName: String? = nil
    ) {
        quizRoundNumber = 1
        quizRoundAnswered = 0
        quizRoundAgainCount = 0
        quizRoundGoodCount = 0
        quizTotalReviewed = 0
        quizIsEarlyPractice = isEarlyPractice
        quizActiveTagName = activeTagName
        quizSessionHandedOffCramCount = (activeTagName == nil && !isEarlyPractice)
            ? cards.filter { $0.entry.entryKind == .cramStaged }.count
            : 0
        quizRoundWrongLemmas = []
        quizAccumulatedWrongLemmas = []
        quizSessionGoodLemmas = []
        quizRoundCards = cards
        quizActiveIndex = 0
        quizViewIndex = 0
        quizRoundHistory = [:]
        quizFlipped = false
        quizShowHint = false
        resetQuizHintTranslationState()
        quizStage = cards.isEmpty ? .home : .card
    }

    // MARK: - Path Resolution

    private static func resolveUserDatabasePath() -> String {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let dir = appSupport.appendingPathComponent("EnglishReadingApp", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("user.sqlite").path
    }

    private static func resolveReferenceDatabasePath() -> String? {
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
