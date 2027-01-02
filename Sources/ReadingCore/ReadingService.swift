import Foundation

/// Unified pure-Swift facade powering all Phase 1 reading, lookup, vocab, translation, speech, and backup flows.
public final class ReadingService: @unchecked Sendable {
    private struct CompactIndexedUnit {
        let index: Int
        let isTitle: Bool
        let text: String
        let exemptRanges: [Range<Int>]?

        var hasLookupExemptions: Bool { !(exemptRanges?.isEmpty ?? true) }
    }

    private struct CompactMatchRef {
        let articleIdx: Int32
        let unitOffset: Int32
        let matchedSurfaceForms: [String]
    }

    private struct IndexedArticle {
        let id: String
        let title: String
        let units: [CompactIndexedUnit]
        let appearingSingleLemmas: Set<String>
    }

    private struct CorpusIndex {
        let version: UInt64
        let articles: [IndexedArticle]
        let articleIndexById: [String: Int]
        let globalSingleWordRefs: [String: [CompactMatchRef]]
        let unitLocsByTerm: [String: [UInt64]]
    }

    let userDB: UserDatabase
    let referenceDictionary: ReferenceDictionary?
    public let imageCache: ArticleImageCache
    public let aiOrchestrator: AIQueueOrchestrator
    private let adapterLock = NSLock()
    private let cacheLock = NSLock()
    let phraseFailureStore: PhraseScanFailureStore
    private var _corpusIndex: CorpusIndex?
    private var _cachedPrefs: (version: UInt64, prefs: AppPreferences)?
    private var _translator: (any SentenceTranslating)?
    private var _speaker: (any SpeechSpeaking)?
    private var _systemDictionary: (any SystemDictionaryLookingUp)?
    private var _webFetcher: (any WebContentFetching)?

    public var phraseRetryCooldownSeconds: TimeInterval {
        get { phraseFailureStore.retryCooldownSeconds }
        set { phraseFailureStore.retryCooldownSeconds = newValue }
    }

    public init(
        userDBPath: String,
        referenceDBPath: String? = nil,
        translator: (any SentenceTranslating)? = nil,
        speaker: (any SpeechSpeaking)? = nil,
        systemDictionary: (any SystemDictionaryLookingUp)? = nil,
        webFetcher: (any WebContentFetching)? = nil,
        aiTransport: (any AIHTTPTransport)? = nil,
        apiKeyStore: any APIKeyStoring = InMemoryAPIKeyStore(),
        now: @escaping @Sendable () -> Date = { Date() },
        imageCache: ArticleImageCache = ArticleImageCache(),
        phraseRetryCooldownSeconds: TimeInterval = 30
    ) throws {
        self.userDB = try UserDatabase(path: userDBPath)
        if let referenceDBPath {
            self.referenceDictionary = try ReferenceDictionary(path: referenceDBPath)
        } else {
            self.referenceDictionary = nil
        }
        self.imageCache = imageCache
        self.aiOrchestrator = AIQueueOrchestrator(transport: aiTransport, keyStore: apiKeyStore, now: now)
        self.phraseFailureStore = PhraseScanFailureStore(retryCooldownSeconds: phraseRetryCooldownSeconds)
        self._translator = translator
        self._speaker = speaker
        self._systemDictionary = systemDictionary
        self._webFetcher = webFetcher
    }

    public init(
        userDB: UserDatabase,
        referenceDictionary: ReferenceDictionary? = nil,
        translator: (any SentenceTranslating)? = nil,
        speaker: (any SpeechSpeaking)? = nil,
        systemDictionary: (any SystemDictionaryLookingUp)? = nil,
        webFetcher: (any WebContentFetching)? = nil,
        aiTransport: (any AIHTTPTransport)? = nil,
        apiKeyStore: any APIKeyStoring = InMemoryAPIKeyStore(),
        now: @escaping @Sendable () -> Date = { Date() },
        imageCache: ArticleImageCache = ArticleImageCache(),
        phraseRetryCooldownSeconds: TimeInterval = 30
    ) {
        self.userDB = userDB
        self.referenceDictionary = referenceDictionary
        self.imageCache = imageCache
        self.aiOrchestrator = AIQueueOrchestrator(transport: aiTransport, keyStore: apiKeyStore, now: now)
        self.phraseFailureStore = PhraseScanFailureStore(retryCooldownSeconds: phraseRetryCooldownSeconds)
        self._translator = translator
        self._speaker = speaker
        self._systemDictionary = systemDictionary
        self._webFetcher = webFetcher
    }

    public func setTranslator(_ translator: (any SentenceTranslating)?) { adapterLock.withLock { _translator = translator } }
    public func setSpeaker(_ speaker: (any SpeechSpeaking)?) { adapterLock.withLock { _speaker = speaker } }
    public func setSystemDictionary(_ systemDictionary: (any SystemDictionaryLookingUp)?) { adapterLock.withLock { _systemDictionary = systemDictionary } }
    public func setWebFetcher(_ webFetcher: (any WebContentFetching)?) { adapterLock.withLock { _webFetcher = webFetcher } }
    public func setAITransport(_ transport: (any AIHTTPTransport)?) { aiOrchestrator.setTransport(transport) }
    public func setAPIKeyStore(_ store: any APIKeyStoring) { aiOrchestrator.setKeyStore(store) }

    var webFetcher: (any WebContentFetching)? { adapterLock.withLock { _webFetcher } }
    private var translator: (any SentenceTranslating)? { adapterLock.withLock { _translator } }
    private var speaker: (any SpeechSpeaking)? { adapterLock.withLock { _speaker } }
    private var systemDictionary: (any SystemDictionaryLookingUp)? { adapterLock.withLock { _systemDictionary } }

    func insertPreparedArticle(_ article: Article) throws {
        try userDB.insertArticle(article)
    }

    func cachedPreferences() throws -> AppPreferences {
        let ver = userDB.preferencesVersion
        if let hit = cacheLock.withLock({ _cachedPrefs }), hit.version == ver {
            return hit.prefs
        }
        let prefs = try userDB.fetchPreferences()
        cacheLock.withLock { _cachedPrefs = (ver, prefs) }
        return prefs
    }

    func requireNormalizedLemma(_ raw: String) throws -> String {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { throw ReadingCoreError.invalidInput("Lemma cannot be empty.") }
        return normalized
    }

    func buildVocabEntry(
        id: String? = nil,
        lemma: String,
        displayForm: String,
        isProperNoun: Bool = false,
        entryKind: VocabEntryKind,
        familiarity: Familiarity? = nil,
        properNote: String = "",
        extendedSourceLemma: String? = nil,
        fsrs: FSRSCardState? = nil,
        lastFsrsUpgradeAt: Date? = nil,
        origin: VocabOrigin = .manual,
        createdAt: Date,
        updatedAt: Date
    ) -> VocabEntry {
        VocabEntry(
            id: id ?? UUID().uuidString,
            lemma: lemma,
            displayForm: displayForm,
            isProperNoun: isProperNoun,
            entryKind: entryKind,
            familiarity: familiarity,
            properNote: properNote,
            extendedSourceLemma: extendedSourceLemma,
            fsrsStability: fsrs?.stability ?? 0,
            fsrsDifficulty: fsrs?.difficulty ?? 0,
            fsrsDueAt: fsrs?.dueAt,
            fsrsReps: fsrs?.reps ?? 0,
            fsrsLapses: fsrs?.lapses ?? 0,
            fsrsLastReviewAt: fsrs?.lastReviewAt,
            lastFsrsUpgradeAt: lastFsrsUpgradeAt,
            originKind: origin.kind,
            originArticleId: origin.articleId,
            originFocusIndex: origin.focusIndex,
            originSourceLemma: origin.sourceLemma,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    func entryOrigin(_ entry: VocabEntry?, fallback: VocabOrigin = .manual) -> VocabOrigin {
        guard let e = entry else { return fallback }
        return VocabOrigin(
            kind: e.originKind,
            articleId: e.originArticleId,
            focusIndex: e.originFocusIndex,
            sourceLemma: e.originSourceLemma
        )
    }

    // MARK: - Articles & Focus Units (#1, #3)

    public func splitArticle(rawBody: String) -> [[String]] {
        ArticleSplitter.splitArticle(rawBody: rawBody)
    }

    public func countSentences(rawBody: String) -> Int {
        ArticleBlocks.sentenceCount(blocks: ArticlePreparer.blocks(fromPasted: rawBody))
    }

    @discardableResult
    public func importArticle(title: String?, rawBody: String, now: Date = Date()) throws -> Article {
        let trimmedBody = rawBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBody.isEmpty else {
            throw ReadingCoreError.invalidInput("Article body cannot be empty.")
        }

        let prepared = ArticlePreparer.prepare(
            title: title,
            rawBody: trimmedBody,
            blocks: ArticlePreparer.blocks(fromPasted: trimmedBody)
        )
        let article = makeArticle(from: prepared, id: UUID().uuidString, now: now)
        try userDB.insertArticle(article)
        return article
    }

    public func listArticles() throws -> [Article] {
        try userDB.fetchArticles()
    }

    public func listArticleSummaries() throws -> [Article] {
        try userDB.fetchArticleSummaries()
    }

    public func getArticle(id: String) throws -> Article? {
        try userDB.fetchArticle(id: id)
    }

    public func updateArticleFocusSummary(
        articleId: String,
        focusIndex: Int,
        now: Date = Date()
    ) throws -> (lastFocusIndex: Int, farthestFocusIndex: Int, updatedAt: Date) {
        guard let bounds = try userDB.fetchArticleFocusBounds(id: articleId) else {
            throw ReadingCoreError.articleNotFound(articleId)
        }
        let maxIndex = max(0, bounds.sentenceCount)
        let clamped = min(max(focusIndex, 0), maxIndex)
        let newFarthest = max(bounds.farthestFocusIndex, clamped)
        try userDB.updateArticleFocus(
            id: articleId,
            lastFocusIndex: clamped,
            farthestFocusIndex: newFarthest,
            updatedAt: now
        )
        return (clamped, newFarthest, now)
    }

    public func releaseIdleMemory() {
        cacheLock.withLock { _corpusIndex = nil }
        referenceDictionary?.trimCaches()
        userDB.shrinkMemory()
    }

    @discardableResult
    public func updateFocus(articleId: String, focusIndex: Int, now: Date = Date()) throws -> Article {
        guard let existing = try userDB.fetchArticle(id: articleId) else {
            throw ReadingCoreError.articleNotFound(articleId)
        }
        let maxIndex = max(0, existing.totalFocusUnits - 1)
        let clamped = min(max(focusIndex, 0), maxIndex)
        let newFarthest = max(existing.farthestFocusIndex, clamped)

        try userDB.updateArticleFocus(
            id: articleId,
            lastFocusIndex: clamped,
            farthestFocusIndex: newFarthest,
            updatedAt: now
        )
        return Article(
            id: existing.id,
            title: existing.title,
            rawBody: existing.rawBody,
            paragraphs: existing.paragraphs,
            sentenceCount: existing.sentenceCount,
            farthestFocusIndex: newFarthest,
            lastFocusIndex: clamped,
            createdAt: existing.createdAt,
            updatedAt: now,
            lang: existing.lang,
            blocks: existing.blocks,
            sourceURL: existing.sourceURL
        )
    }

    public func deleteArticle(id: String) throws {
        try userDB.deleteArticle(id: id)
        phraseFailureStore.removeAll(for: id)
        try? imageCache.deleteImages(for: id)
    }

    // MARK: - Sentence Translation & Speech (#4)

    public func cachedTranslation(articleId: String, focusIndex: Int) throws -> SentenceTranslation? {
        try userDB.fetchTranslation(articleId: articleId, focusIndex: focusIndex)
    }

    public func cachedTranslations(articleId: String) throws -> [Int: SentenceTranslation] {
        let items = try userDB.fetchTranslations(articleId: articleId)
        return Dictionary(uniqueKeysWithValues: items.map { ($0.focusIndex, $0) })
    }

    public func saveTranslation(
        articleId: String,
        focusIndex: Int,
        translatedZh: String,
        provider: String = "apple_offline",
        modelId: String = "",
        now: Date = Date()
    ) throws -> SentenceTranslation {
        guard let article = try userDB.fetchArticle(id: articleId) else {
            throw ReadingCoreError.articleNotFound(articleId)
        }
        let units = article.focusUnits
        guard focusIndex >= 0 && focusIndex < units.count else {
            throw ReadingCoreError.invalidFocusIndex(focusIndex)
        }
        let translation = SentenceTranslation(
            id: UUID().uuidString,
            articleId: articleId,
            focusIndex: focusIndex,
            sourceText: units[focusIndex].text,
            translatedZh: translatedZh,
            provider: provider,
            modelId: modelId,
            updatedAt: now,
            lang: article.lang
        )
        try userDB.upsertTranslation(translation)
        return try userDB.fetchTranslation(articleId: articleId, focusIndex: focusIndex) ?? translation
    }

    public func translateFocusUnit(
        articleId: String,
        focusIndex: Int,
        providerName: String = "apple_offline"
    ) async throws -> SentenceTranslation {
        if let cached = try userDB.fetchTranslation(articleId: articleId, focusIndex: focusIndex) {
            return cached
        }

        guard let article = try userDB.fetchArticle(id: articleId) else {
            throw ReadingCoreError.articleNotFound(articleId)
        }
        let units = article.focusUnits
        guard focusIndex >= 0 && focusIndex < units.count else {
            throw ReadingCoreError.invalidFocusIndex(focusIndex)
        }
        let sourceText = units[focusIndex].text

        guard let translator = self.translator else {
            throw ReadingCoreError.translationUnavailable
        }

        let translatedZh = try await translator.translateToTraditionalChinese(sourceText)
        let saved = SentenceTranslation(
            id: UUID().uuidString,
            articleId: articleId,
            focusIndex: focusIndex,
            sourceText: sourceText,
            translatedZh: translatedZh,
            provider: providerName,
            updatedAt: Date(),
            lang: article.lang
        )
        try userDB.upsertTranslation(saved)
        return try userDB.fetchTranslation(articleId: articleId, focusIndex: focusIndex) ?? saved
    }

    // MARK: - Dictionary Example Sentence Translations (#29)

    public func cachedExampleTranslations(for sentences: [String]) throws -> [String: String] {
        try userDB.fetchExampleTranslations(for: sentences)
    }

    public func pendingExampleTranslationTargets(for examples: [DictionaryExample]) throws -> [String] {
        let withoutBuiltIn = examples
            .filter { $0.zh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { $0.en.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !withoutBuiltIn.isEmpty else { return [] }
        let cached = try userDB.fetchExampleTranslations(for: withoutBuiltIn)
        var seen: Set<String> = []
        var pending: [String] = []
        for sentence in withoutBuiltIn where cached[sentence] == nil {
            if seen.insert(sentence).inserted {
                pending.append(sentence)
            }
        }
        return pending
    }

    public func saveExampleTranslations(
        _ pairs: [(sourceText: String, translatedZh: String)],
        provider: String = "apple_offline",
        now: Date = Date()
    ) throws {
        try userDB.inTransaction {
            for (source, rawZh) in pairs {
                let cleaned = SystemDictionaryParser.convertToTaiwanTraditional(
                    rawZh.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                guard !cleaned.isEmpty else { continue }
                try userDB.upsertExampleTranslation(
                    sourceText: source,
                    translatedZh: cleaned,
                    provider: provider,
                    now: now
                )
            }
        }
    }

    public func resolveExampleTranslations(
        for examples: [DictionaryExample],
        providerName: String = "apple_offline",
        now: Date = Date()
    ) async throws -> [String: String] {
        var resolved: [String: String] = [:]
        var missing: [String] = []
        var seenMissing: Set<String> = []

        for example in examples {
            let en = example.en.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !en.isEmpty else { continue }
            let zh = example.zh.trimmingCharacters(in: .whitespacesAndNewlines)
            if !zh.isEmpty {
                resolved[en] = zh
            } else if seenMissing.insert(en).inserted {
                missing.append(en)
            }
        }

        if !missing.isEmpty {
            let cached = try userDB.fetchExampleTranslations(for: missing)
            for (k, v) in cached {
                resolved[k] = v
            }
            let toTranslate = missing.filter { resolved[$0] == nil }
            if !toTranslate.isEmpty {
                guard let translator else {
                    throw ReadingCoreError.translationUnavailable
                }
                var newlyTranslated: [(sourceText: String, translatedZh: String)] = []
                for sentence in toTranslate {
                    let raw = try await translator.translateToTraditionalChinese(sentence)
                    let cleaned = SystemDictionaryParser.convertToTaiwanTraditional(
                        raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                    if !cleaned.isEmpty {
                        resolved[sentence] = cleaned
                        newlyTranslated.append((sourceText: sentence, translatedZh: cleaned))
                    }
                }
                if !newlyTranslated.isEmpty {
                    try saveExampleTranslations(newlyTranslated, provider: providerName, now: now)
                }
            }
        }

        return resolved
    }

    public func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        speaker?.speak(trimmed)
    }

    public func stopSpeaking() {
        speaker?.stop()
    }

    public var isSpeaking: Bool {
        speaker?.isSpeaking ?? false
    }

    // MARK: - Word Tokenization & Lookup (#5)

    public func tokenize(unit: FocusUnit) -> [TextToken] {
        WordTokenizer.tokenize(unit.text, lookupExempt: unit.lookupExemptRanges)
    }

    public func tokenize(_ text: String) -> [TextToken] {
        WordTokenizer.tokenize(text)
    }

    public func resolveLemma(for surfaceForm: String) -> (lemma: String, inflectionLabel: String?) {
        let trimmed = surfaceForm.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", nil) }

        if trimmed.contains(where: \.isWhitespace) {
            return resolveMultiWordLemma(for: trimmed)
        }
        return resolveSingleWordLemma(for: trimmed)
    }

    func resolveSingleWordLemma(for surfaceForm: String) -> (lemma: String, inflectionLabel: String?) {
        if let referenceDictionary {
            return referenceDictionary.resolveSurfaceForm(surfaceForm)
        }
        return (WordTokenizer.normalizeSurfaceWord(surfaceForm), nil)
    }

    private func resolveMultiWordLemma(for surfaceForm: String) -> (lemma: String, inflectionLabel: String?) {
        let parts = surfaceForm.split(whereSeparator: \.isWhitespace).map(String.init)
        guard parts.count >= 2 else {
            return resolveSingleWordLemma(for: surfaceForm)
        }
        let normalizedParts = parts.map(WordTokenizer.normalizeSurfaceWord)
        let exact = normalizedParts.joined(separator: " ")

        func existsAsPhrase(_ candidate: String) -> Bool {
            if referenceDictionary?.containsPhrase(candidate) == true {
                return true
            }
            if let g = try? userDB.fetchVocabEntry(lemma: candidate, isProperNoun: false), g.entryKind != .ignored {
                return true
            }
            if (try? userDB.fetchVocabEntry(lemma: candidate, isProperNoun: true)) != nil {
                return true
            }
            return false
        }

        if existsAsPhrase(exact) {
            return (exact, nil)
        }

        let (firstLemma, firstLabel) = resolveSingleWordLemma(for: parts[0])
        if !firstLemma.isEmpty && firstLemma != normalizedParts[0] {
            let firstLemmatized = ([firstLemma] + normalizedParts.dropFirst()).joined(separator: " ")
            if existsAsPhrase(firstLemmatized) {
                return (firstLemmatized, firstLabel)
            }
        }

        let allLemmatized = parts.map { resolveSingleWordLemma(for: $0).lemma }.joined(separator: " ")
        if allLemmatized != exact && existsAsPhrase(allLemmatized) {
            return (allLemmatized, firstLabel)
        }

        return (exact, nil)
    }

    // MARK: - Multi-Word Phrase Auto-Selection & Span Expansion (#14)

    /// Resolves a word tap inside a tokenized sentence, automatically framing the longest matching
    /// saved multi-word entry, AI-detected proper noun phrase, or dictionary phrasal verb/idiom without crossing punctuation.
    public func resolveTapInSentence(
        tokens: [TextToken],
        tappedTokenId: Int,
        extraMultiWordLemmas: Set<String> = [],
        includeNumericTokens: Bool = false
    ) throws -> TapResolution {
        let runs = Self.contiguousSpanRuns(in: tokens, includeNumeric: includeNumericTokens)
        guard let run = runs.first(where: { $0.contains(where: { $0.id == tappedTokenId }) }),
              let tappedPos = run.firstIndex(where: { $0.id == tappedTokenId }) else {
            let fallbackToken = tokens.first(where: { $0.id == tappedTokenId })
            let text = fallbackToken?.text ?? ""
            let span = TokenSpan(
                startTokenId: tappedTokenId,
                endTokenId: tappedTokenId,
                wordTokenIds: [tappedTokenId],
                surfaceText: text,
                matchedLemma: resolveLemma(for: text).lemma
            )
            return TapResolution(
                selectedSpan: span,
                singleWordSpan: span,
                autoPhraseSpan: nil,
                canExpandLeft: false,
                canExpandRight: false
            )
        }

        let tappedToken = run[tappedPos]
        let singleLemma = resolveSingleWordLemma(for: tappedToken.text).lemma
        let singleSpan = TokenSpan(
            startTokenId: tappedToken.id,
            endTokenId: tappedToken.id,
            wordTokenIds: [tappedToken.id],
            surfaceText: tappedToken.text,
            matchedLemma: singleLemma
        )

        // Collect saved non-ignored multi-word lemmas from user's vocab library via lightweight SQL query.
        var savedMultiWord = try userDB.fetchMultiWordVocabLemmas()
        if !extraMultiWordLemmas.isEmpty {
            savedMultiWord.formUnion(extraMultiWordLemmas.map { $0.lowercased() })
        }
        let maxSavedWords = savedMultiWord.reduce(0) { max($0, $1.split(separator: " ").count) }

        let maxPhraseWords = min(6, max(5, maxSavedWords))
        var autoPhraseSpan: TokenSpan? = nil
        let maxLen = min(maxPhraseWords, run.count)
        var lemmaCache: [String: String] = [:]

        if maxLen >= 2 {
            // Longest match first, earliest start breaks ties
            outer: for len in stride(from: maxLen, through: 2, by: -1) {
                let minStart = max(0, tappedPos - len + 1)
                let maxStart = min(tappedPos, run.count - len)
                guard minStart <= maxStart else { continue }
                for start in minStart...maxStart {
                    let slice = Array(run[start..<(start + len)])
                    if let matchedLemma = resolveMatchedPhraseKey(
                        wordSlice: slice,
                        lemmaCache: &lemmaCache,
                        predicate: { cand in
                            savedMultiWord.contains(cand) || referenceDictionary?.containsPhrase(cand) == true
                        }
                    ) {
                        let surface = Self.sliceSurfaceText(tokens: tokens, startId: slice.first!.id, endId: slice.last!.id)
                        autoPhraseSpan = TokenSpan(
                            startTokenId: slice.first!.id,
                            endTokenId: slice.last!.id,
                            wordTokenIds: slice.map(\.id),
                            surfaceText: surface,
                            matchedLemma: matchedLemma
                        )
                        break outer
                    }
                }
            }
        }

        let selected = autoPhraseSpan ?? singleSpan
        let expandFlags = expansionBounds(for: selected, in: run)
        return TapResolution(
            selectedSpan: selected,
            singleWordSpan: singleSpan,
            autoPhraseSpan: autoPhraseSpan,
            canExpandLeft: expandFlags.left,
            canExpandRight: expandFlags.right
        )
    }

    /// Expands a selected token span by one adjacent word to the left or right without crossing punctuation.
    public func expandSpan(
        tokens: [TextToken],
        currentSpan: TokenSpan,
        direction: SpanExpansionDirection
    ) -> (span: TokenSpan, canExpandLeft: Bool, canExpandRight: Bool)? {
        let includeNumeric = Self.spanContainsNumericToken(currentSpan, in: tokens)
        let runs = Self.contiguousSpanRuns(in: tokens, includeNumeric: includeNumeric)
        guard let run = runs.first(where: { $0.contains(where: { $0.id == currentSpan.startTokenId }) }),
              let startIdx = run.firstIndex(where: { $0.id == currentSpan.startTokenId }),
              let endIdx = run.firstIndex(where: { $0.id == currentSpan.endTokenId }),
              startIdx <= endIdx else {
            return nil
        }

        let maxManualWords = 6
        guard (endIdx - startIdx + 1) < maxManualWords else { return nil }

        let newStart: Int
        let newEnd: Int
        switch direction {
        case .left:
            guard startIdx > 0 else { return nil }
            newStart = startIdx - 1
            newEnd = endIdx
        case .right:
            guard endIdx + 1 < run.count else { return nil }
            newStart = startIdx
            newEnd = endIdx + 1
        }

        let slice = Array(run[newStart...newEnd])
        let surface = Self.sliceSurfaceText(tokens: tokens, startId: slice.first!.id, endId: slice.last!.id)
        let matchedLemma = resolveLemma(for: surface).lemma
        let nextSpan = TokenSpan(
            startTokenId: slice.first!.id,
            endTokenId: slice.last!.id,
            wordTokenIds: slice.map(\.id),
            surfaceText: surface,
            matchedLemma: matchedLemma
        )
        let bounds = expansionBounds(for: nextSpan, in: run)
        return (nextSpan, bounds.left, bounds.right)
    }

    public func canExpandSpan(tokens: [TextToken], currentSpan: TokenSpan) -> (left: Bool, right: Bool) {
        let includeNumeric = Self.spanContainsNumericToken(currentSpan, in: tokens)
        let runs = Self.contiguousSpanRuns(in: tokens, includeNumeric: includeNumeric)
        guard let run = runs.first(where: { $0.contains(where: { $0.id == currentSpan.startTokenId }) }) else {
            return (false, false)
        }
        return expansionBounds(for: currentSpan, in: run)
    }

    private static func spanContainsNumericToken(_ span: TokenSpan, in tokens: [TextToken]) -> Bool {
        let ids = Set(span.wordTokenIds)
        return tokens.contains { $0.isNumeric && (ids.contains($0.id) || $0.id == span.startTokenId || $0.id == span.endTokenId) }
    }

    private func expansionBounds(for span: TokenSpan, in run: [TextToken], maxWords: Int = 6) -> (left: Bool, right: Bool) {
        guard let startIdx = run.firstIndex(where: { $0.id == span.startTokenId }),
              let endIdx = run.firstIndex(where: { $0.id == span.endTokenId }),
              startIdx <= endIdx else {
            return (false, false)
        }
        let count = endIdx - startIdx + 1
        guard count < maxWords else { return (false, false) }
        return (left: startIdx > 0, right: endIdx + 1 < run.count)
    }

    /// Shared phrase-key matcher (exact -> first-word lemmatized -> all-words lemmatized)
    /// used consistently across tap framing, sentence highlighting, and source-sentence lookup.
    private func resolveMatchedPhraseKey(
        wordSlice: [TextToken],
        lemmaCache: inout [String: String],
        predicate: (String) -> Bool
    ) -> String? {
        let normalized = wordSlice.map { $0.normalizedWord ?? WordTokenizer.normalizeSurfaceWord($0.text) }
        let exact = normalized.joined(separator: " ")
        if predicate(exact) {
            return exact
        }

        func cachedLemma(for token: TextToken, norm: String) -> String {
            if let hit = lemmaCache[norm] { return hit }
            let resolved = resolveSingleWordLemma(for: token.text).lemma
            lemmaCache[norm] = resolved
            return resolved
        }

        let firstLemma = cachedLemma(for: wordSlice[0], norm: normalized[0])
        if !firstLemma.isEmpty && firstLemma != normalized[0] {
            let firstCandidate = ([firstLemma] + normalized.dropFirst()).joined(separator: " ")
            if predicate(firstCandidate) {
                return firstCandidate
            }
        }

        let allLemmas = zip(wordSlice, normalized).map { cachedLemma(for: $0.0, norm: $0.1) }.joined(separator: " ")
        if allLemmas != exact && predicate(allLemmas) {
            return allLemmas
        }

        return nil
    }

    /// Groups word (and optionally numeric version) tokens into contiguous runs separated strictly by whitespace (never crossing commas, periods, etc.).
    private static func contiguousWordRuns(in tokens: [TextToken]) -> [[TextToken]] {
        contiguousSpanRuns(in: tokens, includeNumeric: false)
    }

    static func contiguousSpanRuns(in tokens: [TextToken], includeNumeric: Bool) -> [[TextToken]] {
        var runs: [[TextToken]] = []
        var current: [TextToken] = []
        for token in tokens {
            if token.isWord || (includeNumeric && token.isNumeric) {
                current.append(token)
            } else {
                let isPureWhitespace = !token.text.isEmpty && token.text.allSatisfy(\.isWhitespace)
                if !isPureWhitespace {
                    if !current.isEmpty {
                        runs.append(current)
                        current.removeAll(keepingCapacity: true)
                    }
                }
            }
        }
        if !current.isEmpty {
            runs.append(current)
        }
        return runs
    }

    static func sliceSurfaceText(tokens: [TextToken], startId: Int, endId: Int) -> String {
        let startPos: Int
        let endPos: Int
        if startId >= 0 && endId < tokens.count && startId <= endId
            && tokens[startId].id == startId && tokens[endId].id == endId {
            startPos = startId
            endPos = endId
        } else {
            guard let s = tokens.firstIndex(where: { $0.id == startId }),
                  let e = tokens.firstIndex(where: { $0.id == endId }),
                  s <= e else {
                return ""
            }
            startPos = s
            endPos = e
        }
        return tokens[startPos...endPos].map(\.text).joined()
    }

    public func lookupWord(
        surfaceForm: String,
        preferProperNoun: Bool? = nil,
        bypassLemmatization: Bool = false
    ) throws -> WordLookupResult {
        let trimmed = surfaceForm.trimmingCharacters(in: .whitespacesAndNewlines)
        let (lemma, inflectionLabel): (String, String?) = bypassLemmatization
            ? (WordTokenizer.normalizeSurfaceWord(trimmed), nil)
            : resolveLemma(for: trimmed)

        let rawRefEntry = referenceDictionary?.entry(forLemma: lemma)
        let cachedFallback = try userDB.fetchFallbackEntry(lemma: lemma)
        let rawDictEntry = mergeDictionaryEntry(reference: rawRefEntry, fallback: cachedFallback)
        let generalEntry = try userDB.fetchVocabEntry(lemma: lemma, isProperNoun: false)
        let properNounEntry = try userDB.fetchVocabEntry(lemma: lemma, isProperNoun: true)

        let isIgnored = generalEntry?.entryKind == .ignored
        let extendedSourceLemma = (generalEntry?.entryKind.isExtended == true) ? generalEntry?.extendedSourceLemma : nil

        let showingProperNoun: Bool
        if let preferProperNoun {
            showingProperNoun = preferProperNoun
        } else if properNounEntry != nil {
            showingProperNoun = allowsProperNounPresentation(
                surfaceForm: trimmed,
                lemma: lemma,
                generalEntry: generalEntry
            )
        } else {
            showingProperNoun = false
        }

        let enrichedDictEntry = rawDictEntry.map { entry in
            DictionaryEntry(
                lemma: entry.lemma,
                ipa: entry.ipa,
                primaryPos: entry.primaryPos,
                zhBrief: entry.zhBrief,
                definitions: entry.definitions,
                examples: entry.examples,
                inflections: entry.inflections,
                wordFreq: entry.wordFreq,
                relatedGroups: enrichRelatedGroups(
                    entry.relatedGroups,
                    forLemma: lemma,
                    isProperNoun: showingProperNoun,
                    generalEntry: generalEntry,
                    properNounEntry: properNounEntry,
                    dictEntry: entry
                ),
                source: entry.source
            )
        }

        let counterpartInfo = makeCounterpartItem(
            lemma: lemma,
            viewingProperNoun: showingProperNoun,
            generalEntry: generalEntry,
            properNounEntry: properNounEntry,
            dictEntry: rawDictEntry
        )

        let compoundComponents = (rawRefEntry == nil)
            ? decomposeHyphenatedCompound(trimmed)
            : []

        let inflectionBaseLinks: [InflectionBaseLink] = (inflectionLabel == nil && rawRefEntry != nil)
            ? (referenceDictionary?.baseLemmaLinks(forSurfaceForm: trimmed, excludingLemma: lemma) ?? [])
            : []

        let generalTags: [String]
        if let generalEntry, generalEntry.entryKind != .ignored {
            generalTags = try userDB.fetchTags(forEntryId: generalEntry.id)
        } else {
            generalTags = []
        }
        let properNounTags: [String]
        if let properNounEntry {
            properNounTags = try userDB.fetchTags(forEntryId: properNounEntry.id)
        } else {
            properNounTags = []
        }

        return WordLookupResult(
            surfaceForm: trimmed,
            lemma: lemma,
            inflectionLabel: inflectionLabel,
            dictionaryEntry: enrichedDictEntry,
            generalEntry: generalEntry,
            properNounEntry: properNounEntry,
            isIgnored: isIgnored,
            extendedSourceLemma: extendedSourceLemma,
            counterpartInfo: counterpartInfo,
            showingProperNoun: showingProperNoun,
            compoundComponents: compoundComponents,
            inflectionBaseLinks: inflectionBaseLinks,
            hasStaleFallbackCache: isFallbackStale(reference: rawRefEntry, fallback: cachedFallback),
            generalTags: generalTags,
            properNounTags: properNounTags
        )
    }

    // MARK: - Offline System Dictionary & Translation Fallback Cache (#13)

    /// Saves a system-fallback definition/translation into the personal SQLite cache.
    @discardableResult
    public func saveFallbackLookup(
        lemma: String,
        displayForm: String? = nil,
        primaryPos: String = "",
        zhBrief: String,
        definitions: [DictionaryDefinition],
        examples: [DictionaryExample] = [],
        source: DictionarySource,
        formatVersion: Int = FallbackDictionaryRecord.currentFormatVersion,
        now: Date = Date()
    ) throws -> FallbackDictionaryRecord {
        let normalized = WordTokenizer.normalizeSurfaceWord(lemma)
        guard !normalized.isEmpty else {
            throw ReadingCoreError.invalidInput("Lemma cannot be empty.")
        }
        let record = FallbackDictionaryRecord(
            lemma: normalized,
            displayForm: (displayForm?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? normalized,
            primaryPos: primaryPos,
            zhBrief: zhBrief.trimmingCharacters(in: .whitespacesAndNewlines),
            definitions: definitions,
            examples: examples,
            source: source,
            formatVersion: formatVersion,
            updatedAt: now
        )
        return try userDB.upsertFallbackEntry(record)
    }

    /// Returns per-POS offline translation targets for any definitions still lacking Chinese (#18),
    /// or targets required to refresh a stale pre-#20 fallback cache (#20).
    /// Prefers translating each POS's English gloss rather than the bare headword so multi-POS entries
    /// receive accurate, POS-consistent translations.
    public func pendingOfflineTranslationTargets(for result: WordLookupResult) -> [FallbackTranslationTarget] {
        let queryTerm = (result.lemma.isEmpty ? result.surfaceForm : result.lemma)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !queryTerm.isEmpty else { return [] }

        // Ignore stale cached fallback glosses when determining which POS rows need fresh translation (#20)
        let dict = result.hasStaleFallbackCache
            ? referenceDictionary?.entry(forLemma: queryTerm)
            : result.dictionaryEntry

        guard let dict else {
            let defaultPos = queryTerm.contains(" ") ? "片" : ""
            return [FallbackTranslationTarget(pos: defaultPos, sourceText: queryTerm, isEnglishGloss: false)]
        }
        guard dict.hasMissingChineseDefinition else { return [] }

        if dict.definitions.isEmpty {
            return [FallbackTranslationTarget(pos: dict.primaryPos, sourceText: queryTerm, isEnglishGloss: false)]
        }

        return dict.missingChineseDefinitions.map { def in
            let en = def.en.trimmingCharacters(in: .whitespacesAndNewlines)
            if !en.isEmpty {
                return FallbackTranslationTarget(pos: def.pos, sourceText: en, isEnglishGloss: true)
            }
            return FallbackTranslationTarget(pos: def.pos, sourceText: queryTerm, isEnglishGloss: false)
        }
    }

    /// Persists one or more POS-aligned Apple offline translation fallback results (#18),
    /// preserving existing current-version cached POS entries and examples while replacing stale v1 entries (#20).
    @discardableResult
    public func saveOfflineTranslationFallbacks(
        lemma: String,
        displayForm: String? = nil,
        translatedByPos: [(pos: String, zh: String)],
        now: Date = Date()
    ) throws -> FallbackDictionaryRecord? {
        let normalized = WordTokenizer.normalizeSurfaceWord(lemma)
        guard !normalized.isEmpty else { return nil }

        let existingRef = referenceDictionary?.entry(forLemma: normalized)
        let rawCached = try userDB.fetchFallbackEntry(lemma: normalized)
        let existingCached = (rawCached?.isStaleFormat == true) ? nil : rawCached

        let incoming: [DictionaryDefinition] = translatedByPos.compactMap { item in
            let cleanedZh = SystemDictionaryParser.convertToTaiwanTraditional(
                item.zh.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            guard !cleanedZh.isEmpty else { return nil }
            let pos = item.pos.isEmpty ? (existingRef?.primaryPos ?? existingCached?.primaryPos ?? "") : item.pos
            let existingEn = existingRef?.definitions.first(where: { $0.pos == pos && !$0.en.isEmpty })?.en
                ?? existingCached?.definitions.first(where: { $0.pos == pos && !$0.en.isEmpty })?.en
                ?? ""
            return DictionaryDefinition(pos: pos, zh: cleanedZh, en: existingEn)
        }
        guard !incoming.isEmpty else { return nil }

        let mergedDefs = mergeFallbackDefinitions(existing: existingCached?.definitions ?? [], incoming: incoming)
        let primaryPos = existingRef?.primaryPos.isEmpty == false
            ? existingRef!.primaryPos
            : (mergedDefs.first?.pos ?? existingCached?.primaryPos ?? "")
        let firstZh = mergedDefs.first(where: { !$0.zh.isEmpty })?.zh ?? incoming[0].zh

        return try saveFallbackLookup(
            lemma: normalized,
            displayForm: displayForm ?? rawCached?.displayForm ?? normalized,
            primaryPos: primaryPos,
            zhBrief: Self.makeConciseBrief(firstZh),
            definitions: mergedDefs,
            examples: existingCached?.examples ?? [],
            source: .appleOfflineTranslation,
            now: now
        )
    }

    /// Persists a single Apple offline translation fallback result using consistent brief truncation and existing English gloss retention.
    @discardableResult
    public func saveOfflineTranslationFallback(
        lemma: String,
        displayForm: String? = nil,
        translatedZh: String,
        now: Date = Date()
    ) throws -> FallbackDictionaryRecord? {
        let normalized = WordTokenizer.normalizeSurfaceWord(lemma)
        let existingRef = referenceDictionary?.entry(forLemma: normalized)
        let pos = existingRef?.missingChineseDefinitions.first?.pos ?? existingRef?.primaryPos ?? ""
        return try saveOfflineTranslationFallbacks(
            lemma: lemma,
            displayForm: displayForm,
            translatedByPos: [(pos: pos, zh: translatedZh)],
            now: now
        )
    }

    /// Synchronously attempts silent lookup via macOS built-in system dictionary (when configured),
    /// parses POS-structured Traditional Chinese definitions & examples, and merges only missing POS slots (#16).
    @discardableResult
    public func trySystemDictionaryFallback(
        for surfaceForm: String,
        preferProperNoun: Bool? = nil,
        bypassLemmatization: Bool = false,
        now: Date = Date()
    ) throws -> WordLookupResult {
        let initial = try lookupWord(
            surfaceForm: surfaceForm,
            preferProperNoun: preferProperNoun,
            bypassLemmatization: bypassLemmatization
        )
        guard initial.needsFallbackLookup, let sysDict = systemDictionary else {
            return initial
        }

        let queryTerm = initial.lemma.isEmpty ? initial.surfaceForm : initial.lemma
        let existingCached = try userDB.fetchFallbackEntry(lemma: queryTerm)
        // Skip re-querying system dictionary only when a current-version fallback record already exists (#20)
        if let existingCached, !existingCached.isStaleFormat {
            return initial
        }

        guard let rawDef = sysDict.lookupDefinition(for: queryTerm)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !rawDef.isEmpty else {
            return initial
        }

        guard let parsed = SystemDictionaryParser.parse(raw: rawDef, headword: queryTerm) else {
            return initial
        }

        let refEntry = referenceDictionary?.entry(forLemma: queryTerm)
        let definitionsToSave: [DictionaryDefinition]
        if let refEntry {
            let missingPosList = refEntry.missingChineseDefinitions.map(\.pos)
            let isPhrase = queryTerm.contains(" ")
            var matched: [DictionaryDefinition] = []
            for missingPos in missingPosList {
                if let exact = parsed.definitions.first(where: { $0.pos == missingPos && !$0.zh.isEmpty }) {
                    matched.append(exact)
                } else if isPhrase && missingPos == "動",
                          let phraseDef = parsed.definitions.first(where: { ($0.pos == "片" || $0.pos.isEmpty) && !$0.zh.isEmpty }) {
                    matched.append(DictionaryDefinition(pos: missingPos, zh: phraseDef.zh, en: phraseDef.en))
                } else if refEntry.definitions.count == 1,
                          let plain = parsed.definitions.first(where: { $0.pos.isEmpty && !$0.zh.isEmpty }) {
                    matched.append(DictionaryDefinition(pos: missingPos, zh: plain.zh, en: plain.en))
                }
            }
            guard !matched.isEmpty else {
                // System dictionary did not have the missing POS -> hand off cleanly to Layer 3
                return initial
            }
            definitionsToSave = matched
        } else {
            definitionsToSave = parsed.definitions
        }

        let firstZh = definitionsToSave.first(where: { !$0.zh.isEmpty })?.zh ?? ""
        let zhBrief = Self.makeConciseBrief(firstZh)
        let refPrimaryPos = refEntry?.primaryPos
        let primaryPos = (refPrimaryPos?.isEmpty == false ? refPrimaryPos : nil)
            ?? definitionsToSave.first?.pos
            ?? ""

        try saveFallbackLookup(
            lemma: queryTerm,
            displayForm: initial.surfaceForm,
            primaryPos: primaryPos,
            zhBrief: zhBrief,
            definitions: definitionsToSave,
            examples: parsed.examples,
            source: .appleSystemDictionary,
            now: now
        )
        return try lookupWord(
            surfaceForm: surfaceForm,
            preferProperNoun: preferProperNoun,
            bypassLemmatization: bypassLemmatization
        )
    }

    /// Runs silent offline fallback chain: cache -> system dictionary -> per-POS offline translation, persisting hits (#16, #18).
    /// Gracefully preserves English glosses if offline translation is unavailable or fails.
    @discardableResult
    public func resolveFallbackLookup(
        for surfaceForm: String,
        preferProperNoun: Bool? = nil,
        now: Date = Date()
    ) async throws -> WordLookupResult {
        let afterSys = try trySystemDictionaryFallback(
            for: surfaceForm,
            preferProperNoun: preferProperNoun,
            now: now
        )
        let targets = pendingOfflineTranslationTargets(for: afterSys)
        guard !targets.isEmpty, let translator else {
            return afterSys
        }

        let queryTerm = afterSys.lemma.isEmpty ? afterSys.surfaceForm : afterSys.lemma
        guard !queryTerm.isEmpty else { return afterSys }

        var translatedByPos: [(pos: String, zh: String)] = []
        for target in targets {
            do {
                let translated = try await translator.translateToTraditionalChinese(target.sourceText)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !translated.isEmpty {
                    translatedByPos.append((pos: target.pos, zh: translated))
                }
            } catch {
                // Gracefully retain English gloss when offline translation is unavailable or missing language pack
                continue
            }
        }

        guard !translatedByPos.isEmpty,
              (try saveOfflineTranslationFallbacks(
                  lemma: queryTerm,
                  displayForm: afterSys.surfaceForm,
                  translatedByPos: translatedByPos,
                  now: now
              )) != nil else {
            return afterSys
        }
        return try lookupWord(surfaceForm: surfaceForm, preferProperNoun: preferProperNoun)
    }

    private func isFallbackStale(
        reference: DictionaryEntry?,
        fallback: FallbackDictionaryRecord?
    ) -> Bool {
        guard let fallback, fallback.isStaleFormat else { return false }
        guard let reference else { return true }
        return reference.hasMissingChineseDefinition
    }

    private func mergeFallbackDefinitions(
        existing: [DictionaryDefinition],
        incoming: [DictionaryDefinition]
    ) -> [DictionaryDefinition] {
        var result = existing
        for def in incoming {
            if let idx = result.firstIndex(where: { $0.pos == def.pos }) {
                if !def.zh.isEmpty {
                    result[idx] = DictionaryDefinition(
                        pos: def.pos,
                        zh: def.zh,
                        en: def.en.isEmpty ? result[idx].en : def.en
                    )
                }
            } else {
                result.append(def)
            }
        }
        return result
    }

    func mergeDictionaryEntry(
        reference: DictionaryEntry?,
        fallback: FallbackDictionaryRecord?
    ) -> DictionaryEntry? {
        guard let fallback else { return reference }
        guard let reference else {
            return DictionaryEntry(
                lemma: fallback.lemma,
                ipa: "",
                primaryPos: fallback.primaryPos,
                zhBrief: fallback.zhBrief,
                definitions: fallback.definitions,
                examples: fallback.examples,
                inflections: [],
                wordFreq: 0,
                relatedGroups: RelatedWordGroups(),
                source: fallback.source
            )
        }
        if !reference.hasMissingChineseDefinition {
            return reference
        }

        // Per-POS merge: fill only POS rows that lack Chinese without overwriting already-clean POS rows (#16)
        var didSupplement = false
        var mergedDefs: [DictionaryDefinition] = []
        for refDef in reference.definitions {
            if !refDef.zh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                mergedDefs.append(refDef)
                continue
            }
            let matchedFb = fallback.definitions.first(where: {
                $0.pos == refDef.pos && !$0.zh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }) ?? (
                reference.definitions.count == 1
                    ? fallback.definitions.first(where: { !$0.zh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                    : nil
            )
            if let matchedFb {
                didSupplement = true
                mergedDefs.append(
                    DictionaryDefinition(
                        pos: refDef.pos.isEmpty ? matchedFb.pos : refDef.pos,
                        zh: matchedFb.zh,
                        en: refDef.en.isEmpty ? matchedFb.en : refDef.en
                    )
                )
            } else {
                mergedDefs.append(refDef)
            }
        }

        if reference.definitions.isEmpty, !fallback.definitions.isEmpty {
            didSupplement = true
            mergedDefs = fallback.definitions
        }

        let resolvedBrief: String
        if !reference.zhBrief.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            resolvedBrief = reference.zhBrief
        } else if let firstFilledZh = mergedDefs.first(where: { !$0.zh.isEmpty })?.zh {
            resolvedBrief = Self.makeConciseBrief(firstFilledZh)
        } else {
            resolvedBrief = fallback.zhBrief
        }

        let mergedExamples = reference.examples.isEmpty ? fallback.examples : reference.examples

        return DictionaryEntry(
            lemma: reference.lemma,
            ipa: reference.ipa,
            primaryPos: reference.primaryPos,
            zhBrief: resolvedBrief,
            definitions: mergedDefs,
            examples: mergedExamples,
            inflections: reference.inflections,
            wordFreq: reference.wordFreq,
            relatedGroups: reference.relatedGroups,
            source: didSupplement ? fallback.source : reference.source
        )
    }

    private static func makeConciseBrief(_ text: String, maxLength: Int = 40) -> String {
        let singleLine = text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard singleLine.count > maxLength else { return singleLine }
        return String(singleLine.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    private func decomposeHyphenatedCompound(_ surfaceForm: String) -> [CompoundComponent] {
        guard surfaceForm.contains("-"), !surfaceForm.contains(" ") else { return [] }
        let parts = surfaceForm.split(separator: "-", omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 2 else { return [] }

        var components: [CompoundComponent] = []
        var anyResolved = false
        for part in parts {
            let (partLemma, partLabel) = resolveLemma(for: part)
            let entry = referenceDictionary?.entry(forLemma: partLemma)
            if entry != nil {
                anyResolved = true
            }
            components.append(
                CompoundComponent(
                    surfacePart: part,
                    lemma: partLemma.isEmpty ? part.lowercased() : partLemma,
                    inflectionLabel: partLabel,
                    primaryPos: entry?.primaryPos ?? "",
                    zhBrief: entry?.zhBrief ?? "",
                    enBrief: entry?.definitions.first(where: { !$0.en.isEmpty })?.en ?? ""
                )
            )
        }
        return anyResolved ? components : []
    }

    // MARK: - Vocab Collection, Familiarity, Proper Nouns & Ignored (#6, #7)

    @discardableResult
    public func collectActiveWord(
        lemma: String,
        displayForm: String? = nil,
        origin: VocabOrigin = .manual,
        now: Date = Date()
    ) throws -> VocabEntry {
        let normalized = try requireNormalizedLemma(lemma)
        let resolvedDisplay = (displayForm?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? normalized

        return try userDB.inTransaction {
            let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            let isAlreadyActive = existing?.entryKind == .active
            let familiarity: Familiarity = isAlreadyActive ? (existing?.familiarity ?? .unknown) : .unknown

            let fsrsState: FSRSCardState
            if let existing, isAlreadyActive, existing.fsrsDueAt != nil {
                fsrsState = FSRSCardState(entry: existing)
            } else {
                fsrsState = FSRSEngine.calibrateManualFamiliarity(
                    familiarity,
                    current: existing.map(FSRSCardState.init(entry:)),
                    now: now
                )
            }

            let resolvedOrigin: VocabOrigin = {
                if let existing, existing.entryKind == .active {
                    return entryOrigin(existing)
                }
                if let existing, existing.entryKind.isExtended, origin.kind != .article && origin.kind != .root {
                    return VocabOrigin(kind: .extended, sourceLemma: existing.originSourceLemma ?? existing.extendedSourceLemma)
                }
                return origin
            }()

            let activeEntry = try userDB.upsertVocabEntry(
                buildVocabEntry(
                    id: existing?.id,
                    lemma: normalized,
                    displayForm: resolvedDisplay,
                    entryKind: .active,
                    familiarity: familiarity,
                    fsrs: fsrsState,
                    lastFsrsUpgradeAt: existing?.lastFsrsUpgradeAt,
                    origin: resolvedOrigin,
                    createdAt: existing?.createdAt ?? now,
                    updatedAt: now
                )
            )

            // Auto-import curated extended words from reference dictionary:
            // all pos_family, top 3 synonyms, top 3 confusables.
            if let refGroups = referenceDictionary?.relatedGroups(forLemma: normalized) {
                let allRelated: [(RelatedWordItem, RelationType)] =
                    refGroups.posFamily.map { ($0, .posFamily) } +
                    refGroups.synonyms.prefix(3).map { ($0, .synonym) } +
                    refGroups.confusables.prefix(3).map { ($0, .confusable) }

                let targetLemmas = allRelated.map { $0.0.lemma.lowercased() }.filter { $0 != normalized }
                let existingMap = Dictionary(
                    try userDB.fetchVocabEntries(forLemmas: targetLemmas)
                        .filter { !$0.isProperNoun }
                        .map { ($0.lemma, $0) },
                    uniquingKeysWith: { first, _ in first }
                )
                var liveMap = existingMap

                for (related, relationType) in allRelated {
                    let targetLemma = related.lemma.lowercased()
                    guard targetLemma != normalized else { continue }
                    let desiredKind: VocabEntryKind = (relationType == .posFamily) ? .posFamily : .related

                    let targetEntry: VocabEntry
                    if let existingTarget = liveMap[targetLemma] {
                        if existingTarget.entryKind == .ignored { continue }
                        if existingTarget.entryKind == .related && desiredKind == .posFamily {
                            let upgraded = try userDB.upsertVocabEntry(
                                buildVocabEntry(
                                    id: existingTarget.id,
                                    lemma: existingTarget.lemma,
                                    displayForm: existingTarget.displayForm,
                                    entryKind: .posFamily,
                                    extendedSourceLemma: existingTarget.extendedSourceLemma ?? normalized,
                                    origin: VocabOrigin(kind: .extended, sourceLemma: existingTarget.originSourceLemma ?? existingTarget.extendedSourceLemma ?? normalized),
                                    createdAt: existingTarget.createdAt,
                                    updatedAt: now
                                )
                            )
                            liveMap[targetLemma] = upgraded
                            targetEntry = upgraded
                        } else {
                            targetEntry = existingTarget
                        }
                    } else {
                        let created = try userDB.upsertVocabEntry(
                            buildVocabEntry(
                                lemma: targetLemma,
                                displayForm: targetLemma,
                                entryKind: desiredKind,
                                extendedSourceLemma: normalized,
                                origin: VocabOrigin(kind: .extended, sourceLemma: normalized),
                                createdAt: now,
                                updatedAt: now
                            )
                        )
                        liveMap[targetLemma] = created
                        targetEntry = created
                    }

                    try userDB.upsertBidirectionalRelation(
                        sourceEntryId: activeEntry.id,
                        targetEntryId: targetEntry.id,
                        relationType: relationType,
                        now: now
                    )
                }
            }

            if let properCounterpart = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: true) {
                try userDB.upsertBidirectionalRelation(
                    sourceEntryId: activeEntry.id,
                    targetEntryId: properCounterpart.id,
                    relationType: .properCounterpart,
                    now: now
                )
            }

            return activeEntry
        }
    }

    @discardableResult
    public func setFamiliarity(
        lemma: String,
        familiarity: Familiarity,
        displayForm: String? = nil,
        origin: VocabOrigin = .manual,
        now: Date = Date()
    ) throws -> VocabEntry {
        let normalized = try requireNormalizedLemma(lemma)

        return try userDB.inTransaction {
            let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            if existing?.entryKind == .cramStaged {
                return try setVocabStatusStage(
                    lemma: normalized,
                    stage: VocabStatusStage(familiarity: familiarity),
                    displayForm: displayForm,
                    origin: origin,
                    now: now
                )
            }
            let resolvedDisplay = (displayForm?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
                ?? existing?.displayForm
                ?? normalized
            let current: VocabEntry?
            if existing == nil || existing?.entryKind != .active {
                let collected = try collectActiveWord(lemma: normalized, displayForm: resolvedDisplay, origin: origin, now: now)
                if familiarity == .unknown { return collected }
                current = collected
            } else {
                current = existing
            }

            let calibrated = FSRSEngine.calibrateManualFamiliarity(
                familiarity,
                current: current.map(FSRSCardState.init(entry:)),
                now: now
            )
            return try userDB.upsertVocabEntry(
                buildVocabEntry(
                    id: current?.id,
                    lemma: normalized,
                    displayForm: current?.displayForm ?? resolvedDisplay,
                    entryKind: .active,
                    familiarity: familiarity,
                    fsrs: calibrated,
                    lastFsrsUpgradeAt: current?.lastFsrsUpgradeAt ?? existing?.lastFsrsUpgradeAt,
                    origin: entryOrigin(current, fallback: origin),
                    createdAt: current?.createdAt ?? now,
                    updatedAt: now
                )
            )
        }
    }

    /// Applies an FSRS binary quiz review (`again` / `good`) to a vocab entry and persists all 6 FSRS fields.
    @discardableResult
    public func recordQuizReview(
        lemma: String,
        rating: FSRSRating,
        failedToday: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> (entry: VocabEntry, outcome: FSRSReviewOutcome) {
        let normalized = try requireNormalizedLemma(lemma)
        let desiredRetention = try cachedPreferences().desiredRetention

        return try userDB.inTransaction {
            let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            let initialCard = existing.map(FSRSCardState.init(entry:)) ?? FSRSCardState(entryKind: .active, familiarity: .unknown)
            let outcome = FSRSEngine.review(
                card: initialCard, rating: rating, desiredRetention: desiredRetention, failedToday: failedToday, now: now
            )
            let current = (existing == nil || existing?.entryKind != .active)
                ? try collectActiveWord(lemma: normalized, displayForm: existing?.displayForm, now: now)
                : existing
            let updatedUpgradeAt: Date? = (rating == .good && !failedToday) ? now : (current?.lastFsrsUpgradeAt ?? existing?.lastFsrsUpgradeAt)
            let fallbackOrigin = VocabOrigin(
                kind: existing?.originKind ?? .manual,
                articleId: existing?.originArticleId,
                focusIndex: existing?.originFocusIndex,
                sourceLemma: existing?.originSourceLemma ?? existing?.extendedSourceLemma
            )
            let saved = try userDB.upsertVocabEntry(
                buildVocabEntry(
                    id: current?.id ?? existing?.id,
                    lemma: normalized,
                    displayForm: current?.displayForm ?? existing?.displayForm ?? normalized,
                    entryKind: .active,
                    familiarity: outcome.familiarity,
                    fsrs: outcome.card,
                    lastFsrsUpgradeAt: updatedUpgradeAt,
                    origin: current != nil ? entryOrigin(current, fallback: fallbackOrigin) : fallbackOrigin,
                    createdAt: current?.createdAt ?? existing?.createdAt ?? now,
                    updatedAt: now
                )
            )
            try userDB.recordDailyQuizReview(
                dayKey: Self.localDayKey(for: now, calendar: calendar),
                lemma: normalized,
                channel: .daily,
                now: now
            )
            return (saved, outcome)
        }
    }

    /// Applies Phase 2.5 first-time 3-key rating (`1 不會` / `2 不熟` / `3 已掌握`) for an extended word (#41).
    @discardableResult
    public func recordExtendedQuizReview(
        lemma: String,
        rating: ExtendedInitialRating,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> (entry: VocabEntry, outcome: FSRSReviewOutcome) {
        let normalized = try requireNormalizedLemma(lemma)
        let desiredRetention = try cachedPreferences().desiredRetention

        return try userDB.inTransaction {
            let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            let outcome = FSRSEngine.reviewExtendedInitial(rating: rating, desiredRetention: desiredRetention, now: now)
            let current = (existing == nil || existing?.entryKind != .active)
                ? try collectActiveWord(lemma: normalized, displayForm: existing?.displayForm, now: now)
                : existing
            let fallbackOrigin = VocabOrigin(
                kind: existing?.originKind ?? .manual,
                articleId: existing?.originArticleId,
                focusIndex: existing?.originFocusIndex,
                sourceLemma: existing?.originSourceLemma ?? existing?.extendedSourceLemma
            )
            let saved = try userDB.upsertVocabEntry(
                buildVocabEntry(
                    id: current?.id ?? existing?.id,
                    lemma: normalized,
                    displayForm: current?.displayForm ?? existing?.displayForm ?? normalized,
                    entryKind: .active,
                    familiarity: outcome.familiarity,
                    fsrs: outcome.card,
                    lastFsrsUpgradeAt: current?.lastFsrsUpgradeAt ?? existing?.lastFsrsUpgradeAt,
                    origin: current != nil ? entryOrigin(current, fallback: fallbackOrigin) : fallbackOrigin,
                    createdAt: current?.createdAt ?? existing?.createdAt ?? now,
                    updatedAt: now
                )
            )
            try userDB.recordDailyQuizReview(
                dayKey: Self.localDayKey(for: now, calendar: calendar),
                lemma: normalized,
                channel: .daily,
                now: now
            )
            return (saved, outcome)
        }
    }

    /// Fetches a single persisted vocab entry (used for pre-answer snapshot capture in `#39`).
    public func vocabEntry(lemma: String, isProperNoun: Bool = false) throws -> VocabEntry? {
        try userDB.fetchVocabEntry(lemma: lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), isProperNoun: isProperNoun)
    }

    /// Restores a vocab entry verbatim from its pre-answer snapshot during quiz rewind-and-revise (`#39`).
    public func restoreVocabEntrySnapshot(_ snapshot: VocabEntry?, lemma: String) throws {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return }
        if let snapshot {
            _ = try userDB.upsertVocabEntry(snapshot)
        } else {
            try userDB.deleteVocabEntry(lemma: normalized, isProperNoun: false)
        }
    }

    @discardableResult
    public func markAsProperNoun(
        lemma: String,
        displayForm: String,
        note: String = "",
        origin: VocabOrigin = .manual,
        now: Date = Date()
    ) throws -> VocabEntry {
        let normalized = try requireNormalizedLemma(lemma)
        let cleanedDisplay = displayForm.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalDisplay = cleanedDisplay.isEmpty ? normalized : cleanedDisplay

        return try userDB.inTransaction {
            if let existingGeneral = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false),
               existingGeneral.entryKind == .ignored {
                try userDB.deleteVocabEntry(lemma: normalized, isProperNoun: false)
            }
            let existingProper = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: true)
            let savedProper = try userDB.upsertVocabEntry(
                buildVocabEntry(
                    id: existingProper?.id,
                    lemma: normalized,
                    displayForm: finalDisplay,
                    isProperNoun: true,
                    entryKind: .properNoun,
                    properNote: note,
                    origin: entryOrigin(existingProper, fallback: origin),
                    createdAt: existingProper?.createdAt ?? now,
                    updatedAt: now
                )
            )
            if let generalEntry = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false),
               generalEntry.entryKind != .ignored {
                try userDB.upsertBidirectionalRelation(
                    sourceEntryId: savedProper.id,
                    targetEntryId: generalEntry.id,
                    relationType: .properCounterpart,
                    now: now
                )
            }
            return savedProper
        }
    }

    @discardableResult
    public func updateProperNounNote(lemma: String, note: String, now: Date = Date()) throws -> VocabEntry {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: true)
        return try markAsProperNoun(lemma: normalized, displayForm: existing?.displayForm ?? normalized, note: note, now: now)
    }

    public func removeProperNoun(lemma: String) throws {
        try userDB.deleteVocabEntry(lemma: lemma.lowercased(), isProperNoun: true)
    }

    @discardableResult
    public func markAsIgnored(lemma: String, now: Date = Date()) throws -> VocabEntry {
        let normalized = try requireNormalizedLemma(lemma)
        return try userDB.inTransaction {
            try userDB.deleteVocabEntry(lemma: normalized, isProperNoun: true)
            let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            if let existing { try userDB.removeAllTags(forEntryId: existing.id) }
            return try userDB.upsertVocabEntry(
                buildVocabEntry(
                    id: existing?.id,
                    lemma: normalized,
                    displayForm: existing?.displayForm ?? normalized,
                    entryKind: .ignored,
                    createdAt: existing?.createdAt ?? now,
                    updatedAt: now
                )
            )
        }
    }

    public func unignore(lemma: String) throws {
        let normalized = lemma.lowercased()
        if let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false),
           existing.entryKind == .ignored {
            try userDB.deleteVocabEntry(lemma: normalized, isProperNoun: false)
        }
    }

    public func removeGeneralEntry(lemma: String) throws {
        try userDB.deleteVocabEntry(lemma: lemma.lowercased(), isProperNoun: false)
    }

    // MARK: - Highlight Resolution (#7)

    public func highlightStyle(forSurfaceForm surfaceForm: String, showExtendedHighlights: Bool? = nil) throws -> HighlightStyle {
        let showExtended = try showExtendedHighlights ?? cachedPreferences().showExtendedHighlights
        let (lemma, _) = resolveLemma(for: surfaceForm)
        guard !lemma.isEmpty else { return .none }
        let generalEntry = try userDB.fetchVocabEntry(lemma: lemma, isProperNoun: false)
        let properEntry = try userDB.fetchVocabEntry(lemma: lemma, isProperNoun: true)
        return resolveHighlightStyle(surfaceForm: surfaceForm, generalEntry: generalEntry, properEntry: properEntry, showExtendedHighlights: showExtended)
    }

    /// Batch highlighter for all word tokens in a sentence.
    public func highlightStyles(forTokens tokens: [TextToken], showExtendedHighlights: Bool? = nil) throws -> [Int: HighlightStyle] {
        try highlightStylesByUnit(forTokenGroups: [0: tokens], showExtendedHighlights: showExtendedHighlights)[0] ?? [:]
    }

    /// Batch highlighter across all focus units in an article using a single vocab fetch and batch lemma resolution.
    public func highlightStylesByUnit(
        forTokenGroups tokenGroups: [Int: [TextToken]],
        showExtendedHighlights: Bool? = nil,
        detectedProperNouns: [DetectedProperNoun] = []
    ) throws -> [Int: [Int: HighlightStyle]] {
        let showExtended = try showExtendedHighlights ?? cachedPreferences().showExtendedHighlights
        let allEntries = try userDB.fetchAllVocabEntries()
        guard !allEntries.isEmpty || !detectedProperNouns.isEmpty else { return [:] }

        var entriesByLemma: [String: (general: VocabEntry?, proper: VocabEntry?)] = [:]
        var multiWordByLemma: [String: (general: VocabEntry?, proper: VocabEntry?)] = [:]
        var maxPhraseWords = 0
        entriesByLemma.reserveCapacity(allEntries.count + detectedProperNouns.count)
        for entry in allEntries {
            var pair = entriesByLemma[entry.lemma] ?? (nil, nil)
            if entry.isProperNoun { pair.proper = entry } else { pair.general = entry }
            entriesByLemma[entry.lemma] = pair
            if entry.lemma.contains(" ") && entry.entryKind != .ignored {
                var mPair = multiWordByLemma[entry.lemma] ?? (nil, nil)
                if entry.isProperNoun { mPair.proper = entry } else { mPair.general = entry }
                multiWordByLemma[entry.lemma] = mPair
                let wc = entry.lemma.split(separator: " ").count
                if wc > maxPhraseWords { maxPhraseWords = wc }
            }
        }

        // Index AI-detected proper nouns per focus unit so they only highlight in their detected units
        // and only when surface casing looks like a proper noun (never lowercase general words).
        var detectedSingleByUnit: [Int: Set<String>] = [:]
        var detectedMultiByUnit: [Int: [String: VocabEntry]] = [:]
        var detectedMaxPhraseWords = 0
        let now = Date()
        for detected in detectedProperNouns {
            let key = detected.lemma.lowercased()
            guard !key.isEmpty else { continue }
            if entriesByLemma[key]?.general?.entryKind == .ignored { continue }
            if key.contains(" ") {
                let synthetic = VocabEntry(
                    id: "detected:\(key)", lemma: key, displayForm: detected.term,
                    isProperNoun: true, entryKind: .properNoun, familiarity: nil,
                    properNote: "", extendedSourceLemma: nil, createdAt: now, updatedAt: now
                )
                let wc = key.split(separator: " ").count
                if wc > detectedMaxPhraseWords { detectedMaxPhraseWords = wc }
                for uIdx in detected.unitIndices {
                    detectedMultiByUnit[uIdx, default: [:]][key] = synthetic
                }
            } else {
                for uIdx in detected.unitIndices {
                    detectedSingleByUnit[uIdx, default: []].insert(key)
                }
            }
        }

        // Batch-resolve all unique surface forms in one pass before scanning token groups.
        var uniqueSurfaces: [String] = []
        var seenSurfaces: Set<String> = []
        for tokens in tokenGroups.values {
            for token in tokens where token.isWord {
                let norm = token.normalizedWord ?? WordTokenizer.normalizeSurfaceWord(token.text)
                if seenSurfaces.insert(norm).inserted {
                    uniqueSurfaces.append(norm)
                }
            }
        }
        var lemmaCache: [String: String] = [:]
        lemmaCache.reserveCapacity(uniqueSurfaces.count)
        if let referenceDictionary, !uniqueSurfaces.isEmpty {
            let batch = referenceDictionary.resolveSurfaceForms(uniqueSurfaces)
            for (k, v) in batch { lemmaCache[k] = v.lemma }
        }

        // Pre-batch reference dictionary membership for all proper-noun lemmas so the unified case gate stays O(1) per token.
        let knownRefLemmas: Set<String>
        if let referenceDictionary {
            var properCheckKeys: Set<String> = []
            for entry in allEntries where entry.isProperNoun && !entry.lemma.contains(" ") {
                properCheckKeys.insert(entry.lemma)
            }
            for detected in detectedProperNouns where !detected.lemma.contains(" ") {
                properCheckKeys.insert(detected.lemma)
            }
            for key in Array(properCheckKeys) {
                if let resolved = lemmaCache[key] { properCheckKeys.insert(resolved) }
            }
            knownRefLemmas = properCheckKeys.isEmpty ? [] : referenceDictionary.containsEntries(forLemmas: Array(properCheckKeys))
        } else {
            knownRefLemmas = []
        }

        var result: [Int: [Int: HighlightStyle]] = [:]
        result.reserveCapacity(tokenGroups.count)

        for (unitIndex, tokens) in tokenGroups {
            var unitStyles: [Int: HighlightStyle] = [:]
            let unitDetectedSingles = detectedSingleByUnit[unitIndex]
            for token in tokens where token.isWord {
                let key = token.normalizedWord ?? WordTokenizer.normalizeSurfaceWord(token.text)
                let lemma = lemmaCache[key] ?? {
                    let r = resolveSingleWordLemma(for: token.text).lemma
                    lemmaCache[key] = r
                    return r
                }()
                guard !lemma.isEmpty else { continue }

                if let pair = entriesByLemma[lemma] {
                    let isDetectedHere = unitDetectedSingles?.contains(lemma) == true
                        || unitDetectedSingles?.contains(key) == true
                    if pair.proper == nil && isDetectedHere
                        && allowsProperNounPresentation(
                            surfaceForm: token.text,
                            lemma: lemma,
                            generalEntry: pair.general,
                            knownReferenceLemmas: knownRefLemmas
                        ) {
                        unitStyles[token.id] = .properNoun
                    } else {
                        let style = resolveHighlightStyle(
                            surfaceForm: token.text,
                            generalEntry: pair.general,
                            properEntry: pair.proper,
                            showExtendedHighlights: showExtended,
                            knownReferenceLemmas: knownRefLemmas
                        )
                        if style != .none {
                            unitStyles[token.id] = style
                        }
                    }
                } else if let unitDetectedSingles,
                          (unitDetectedSingles.contains(lemma) || unitDetectedSingles.contains(key)),
                          allowsProperNounPresentation(
                              surfaceForm: token.text,
                              lemma: lemma,
                              generalEntry: nil,
                              knownReferenceLemmas: knownRefLemmas
                          ) {
                    unitStyles[token.id] = .properNoun
                }
            }

            let unitDetectedMulti = detectedMultiByUnit[unitIndex]
            if !multiWordByLemma.isEmpty || (unitDetectedMulti != nil && !unitDetectedMulti!.isEmpty) {
                var combinedMulti = multiWordByLemma
                if let unitDetectedMulti {
                    for (k, v) in unitDetectedMulti {
                        var pair = combinedMulti[k] ?? (nil, nil)
                        if pair.proper == nil { pair.proper = v }
                        combinedMulti[k] = pair
                    }
                }
                applyMultiWordHighlights(
                    tokens: tokens,
                    multiWordByLemma: combinedMulti,
                    maxWords: max(maxPhraseWords, detectedMaxPhraseWords),
                    showExtendedHighlights: showExtended,
                    lemmaCache: &lemmaCache,
                    into: &unitStyles
                )
            }

            if !unitStyles.isEmpty {
                result[unitIndex] = unitStyles
            }
        }
        return result
    }

    private func applyMultiWordHighlights(
        tokens: [TextToken],
        multiWordByLemma: [String: (general: VocabEntry?, proper: VocabEntry?)],
        maxWords: Int,
        showExtendedHighlights: Bool,
        lemmaCache: inout [String: String],
        into styles: inout [Int: HighlightStyle]
    ) {
        guard maxWords >= 2 else { return }
        var firstWords: Set<String> = []
        firstWords.reserveCapacity(multiWordByLemma.count)
        for key in multiWordByLemma.keys {
            if let sp = key.firstIndex(of: " ") {
                firstWords.insert(String(key[..<sp]))
            }
        }
        let runs = Self.contiguousSpanRuns(in: tokens, includeNumeric: true)
        var claimedTokenIds: Set<Int> = []

        for run in runs where run.count >= 2 {
            let cap = min(maxWords, run.count)
            for len in stride(from: cap, through: 2, by: -1) {
                for start in 0...(run.count - len) {
                    let firstTok = run[start]
                    let firstNorm = firstTok.normalizedWord ?? WordTokenizer.normalizeSurfaceWord(firstTok.text)
                    let firstLemma = lemmaCache[firstNorm] ?? firstNorm
                    if !firstWords.contains(firstNorm) && !firstWords.contains(firstLemma) {
                        continue
                    }
                    let slice = Array(run[start..<(start + len)])
                    if slice.contains(where: { claimedTokenIds.contains($0.id) }) {
                        continue
                    }

                    guard let matchedKey = resolveMatchedPhraseKey(
                        wordSlice: slice,
                        lemmaCache: &lemmaCache,
                        predicate: { multiWordByLemma[$0] != nil }
                    ), let pair = multiWordByLemma[matchedKey] else {
                        continue
                    }
                    let surface = Self.sliceSurfaceText(tokens: tokens, startId: slice.first!.id, endId: slice.last!.id)
                    let style = resolveHighlightStyle(
                        surfaceForm: surface,
                        generalEntry: pair.general,
                        properEntry: pair.proper,
                        showExtendedHighlights: showExtendedHighlights
                    )
                    for tok in slice {
                        claimedTokenIds.insert(tok.id)
                        if style == .none {
                            styles.removeValue(forKey: tok.id)
                        } else {
                            styles[tok.id] = style
                        }
                    }
                }
            }
        }
    }

    // MARK: - Vocab Library, Source Sentences & Bidirectional Details (#8)

    public func vocabCounts() throws -> VocabFilterCounts {
        tallyVocabCounts(try userDB.fetchAllVocabEntries(includeIgnored: false))
    }

    private func tallyVocabCounts(_ entries: [VocabEntry]) -> VocabFilterCounts {
        var unknown = 0, learning = 0, mastered = 0, posFamily = 0, related = 0, properNoun = 0, cramStaged = 0
        for entry in entries {
            switch entry.entryKind {
            case .active:
                switch entry.familiarity ?? .unknown {
                case .unknown: unknown += 1
                case .learning: learning += 1
                case .mastered: mastered += 1
                }
            case .cramStaged: cramStaged += 1
            case .posFamily: posFamily += 1
            case .related: related += 1
            case .properNoun: properNoun += 1
            case .ignored: break
            }
        }
        return VocabFilterCounts(
            all: unknown + learning + mastered + posFamily + related + properNoun + cramStaged,
            unknown: unknown, learning: learning, mastered: mastered,
            posFamily: posFamily, related: related, properNoun: properNoun, cramStaged: cramStaged
        )
    }

    public func listVocab(filter: VocabFilter = .all, searchQuery: String = "") throws -> [VocabSummaryItem] {
        try queryVocab(filter: filter, criteria: VocabListCriteria(searchQuery: searchQuery)).items
    }

    /// Queries the vocab library with 4-dimensional filters (date, origin, article, tag) + search query (#43, #49),
    /// using batch dictionary & fallback lookups and cached article corpus index.
    public func queryVocab(
        filter: VocabFilter = .all,
        criteria: VocabListCriteria = VocabListCriteria(),
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> VocabListSnapshot {
        let entries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        let entryTagMap = try userDB.fetchAllEntryTagMap()
        let query = criteria.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // Precompute date range bounds once outside the entry loop.
        let dateBounds = makeDateFilterBounds(filter: criteria.dateFilter, now: now, calendar: calendar)
        let targetTagLower: String? = {
            if case .tag(let name) = criteria.tagFilter {
                let norm = UserDatabase.normalizeTagName(name).lowercased()
                return norm.isEmpty ? nil : norm
            }
            return nil
        }()

        // Compute article lemma presence from cached corpus index only when articleFilter is active.
        var appearedLemmasForFilter: Set<String>? = nil
        switch criteria.articleFilter {
        case .all:
            break
        case .article(let articleId):
            let targetPhrases = Set(entries.map(\.lemma).filter { $0.contains(" ") })
            appearedLemmasForFilter = try extractAppearingLemmas(articleId: articleId, targetPhrases: targetPhrases)
        case .none:
            let targetPhrases = Set(entries.map(\.lemma).filter { $0.contains(" ") })
            appearedLemmasForFilter = try extractAppearingLemmas(articleId: nil, targetPhrases: targetPhrases)
        }

        // First pass: apply cheap in-memory filters (date, origin, tag, article) before touching dictionary.
        var candidates: [(entry: VocabEntry, tags: [String])] = []
        candidates.reserveCapacity(entries.count)
        for entry in entries {
            let entryTags = entryTagMap[entry.id] ?? []
            switch criteria.formFilter {
            case .all: break
            case .word: guard entry.entryForm == .word else { continue }
            case .phrase: guard entry.entryForm == .phrase else { continue }
            }
            guard matchesDateBounds(entry.createdAt, bounds: dateBounds) else { continue }
            guard matchesOriginFilter(entry.originKind, filter: criteria.originFilter) else { continue }
            switch criteria.tagFilter {
            case .all: break
            case .untagged: guard entryTags.isEmpty else { continue }
            case .tag:
                if let targetTagLower {
                    guard entryTags.contains(where: { $0.lowercased() == targetTagLower }) else { continue }
                }
            }
            if let appearedSet = appearedLemmasForFilter {
                let appears = appearedSet.contains(entry.lemma)
                if case .article = criteria.articleFilter, !appears { continue }
                if case .none = criteria.articleFilter, appears { continue }
            }
            candidates.append((entry, entryTags))
        }

        // Batch-fetch lightweight reference summaries, free-root flags & fallback cache in O(1) SQLite round-trips.
        let candidateLemmas = candidates.map { $0.entry.lemma }
        let briefMap = referenceDictionary?.briefRecords(forLemmas: candidateLemmas, includeDefinitions: !query.isEmpty) ?? [:]
        let freeRootSet = referenceDictionary?.freeRootLemmas(forLemmas: candidateLemmas) ?? []
        let fallbackMap = try userDB.fetchFallbackEntries(forLemmas: candidateLemmas)

        var matchedEntries: [VocabEntry] = []
        matchedEntries.reserveCapacity(candidates.count)
        var items: [VocabSummaryItem] = []
        items.reserveCapacity(candidates.count)

        for (entry, entryTags) in candidates {
            let ref = briefMap[entry.lemma]
            let fb = fallbackMap[entry.lemma]

            let mergedZh: String = {
                if let r = ref, !r.zhBrief.isEmpty { return r.zhBrief }
                if let f = fb, !f.zhBrief.isEmpty { return f.zhBrief }
                return ""
            }()
            let mergedPos: String = {
                if let r = ref, !r.primaryPos.isEmpty { return r.primaryPos }
                if let f = fb, !f.primaryPos.isEmpty { return f.primaryPos }
                return ""
            }()
            let mergedDefs: [DictionaryDefinition] = {
                if !query.isEmpty || mergedZh.isEmpty {
                    let rDefs = ref?.definitions ?? []
                    let fDefs = fb?.definitions ?? []
                    return rDefs.isEmpty ? fDefs : (fDefs.isEmpty ? rDefs : mergeFallbackDefinitions(existing: rDefs, incoming: fDefs))
                }
                return []
            }()

            let zhBrief: String
            let primaryPos: String
            if entry.isProperNoun {
                zhBrief = entry.properNote.isEmpty ? mergedZh : entry.properNote
                primaryPos = "專"
            } else {
                zhBrief = mergedZh.isEmpty ? (mergedDefs.first(where: { !$0.en.isEmpty })?.en ?? "") : mergedZh
                primaryPos = mergedPos.isEmpty && entry.entryForm == .phrase ? "片" : mergedPos
            }

            if !query.isEmpty {
                let englishMatches = entry.lemma.contains(query) || Self.containsCaseInsensitive(entry.displayForm, lowercasedQuery: query)
                let noteMatches = !entry.properNote.isEmpty && Self.containsCaseInsensitive(entry.properNote, lowercasedQuery: query)
                let zhMatches = (!zhBrief.isEmpty && Self.containsCaseInsensitive(zhBrief, lowercasedQuery: query)) ||
                    mergedDefs.contains(where: {
                        Self.containsCaseInsensitive($0.zh, lowercasedQuery: query) ||
                        Self.containsCaseInsensitive($0.en, lowercasedQuery: query)
                    })
                guard englishMatches || noteMatches || zhMatches else { continue }
            }

            matchedEntries.append(entry)
            guard matchesFilter(entry, filter: filter) else { continue }

            items.append(
                VocabSummaryItem(
                    id: entry.id,
                    lemma: entry.lemma,
                    displayForm: entry.displayForm,
                    isProperNoun: entry.isProperNoun,
                    entryKind: entry.entryKind,
                    entryForm: entry.entryForm,
                    familiarity: entry.familiarity,
                    zhBrief: zhBrief,
                    primaryPos: primaryPos,
                    properNote: entry.properNote,
                    extendedSourceLemma: entry.extendedSourceLemma,
                    updatedAt: entry.updatedAt,
                    createdAt: entry.createdAt,
                    originKind: entry.originKind,
                    originArticleId: entry.originArticleId,
                    originFocusIndex: entry.originFocusIndex,
                    originSourceLemma: entry.originSourceLemma,
                    tags: entryTags,
                    isFreeRoot: !entry.isProperNoun && freeRootSet.contains(entry.lemma)
                )
            )
        }

        return VocabListSnapshot(items: items, counts: tallyVocabCounts(matchedEntries))
    }

    /// Zero-allocation UTF-8 ASCII case-insensitive substring match with safe Unicode fallback.
    private static func containsCaseInsensitive(_ haystack: String, lowercasedQuery: String) -> Bool {
        guard !lowercasedQuery.isEmpty else { return true }
        guard !haystack.isEmpty else { return false }
        let needleUTF8 = Array(lowercasedQuery.utf8)
        guard needleUTF8.allSatisfy({ $0 < 128 }) else {
            return haystack.lowercased().contains(lowercasedQuery)
        }
        let hayUTF8 = Array(haystack.utf8)
        let nLen = needleUTF8.count
        let hLen = hayUTF8.count
        guard nLen <= hLen else { return false }
        let firstNeedle = needleUTF8[0]
        let limit = hLen - nLen
        var i = 0
        while i <= limit {
            var b = hayUTF8[i]
            if b >= 65 && b <= 90 { b &+= 32 }
            if b == firstNeedle {
                var j = 1
                while j < nLen {
                    var hb = hayUTF8[i + j]
                    if hb >= 65 && hb <= 90 { hb &+= 32 }
                    if hb != needleUTF8[j] { break }
                    j += 1
                }
                if j == nLen { return true }
            }
            i += 1
        }
        return false
    }

    /// Groups `sourceSentences` by article, pinning the origin article first and selecting its
    /// `originFocusIndex` sentence as the primary visible sentence (#42).
    public static func groupSourceSentences(
        _ matches: [SourceSentenceMatch],
        entry: VocabEntry?
    ) -> [SourceArticleGroup] {
        guard !matches.isEmpty else { return [] }

        var order: [String] = []
        var grouped: [String: [SourceSentenceMatch]] = [:]
        for match in matches {
            if grouped[match.articleId] == nil {
                order.append(match.articleId)
            }
            grouped[match.articleId, default: []].append(match)
        }

        let originArtId: String? = (entry?.originKind == .article) ? entry?.originArticleId : nil
        let originFocusIdx: Int? = (entry?.originKind == .article) ? entry?.originFocusIndex : nil

        if let originArtId, let idx = order.firstIndex(of: originArtId), idx > 0 {
            order.remove(at: idx)
            order.insert(originArtId, at: 0)
        }

        return order.compactMap { articleId in
            guard let sentences = grouped[articleId], let first = sentences.first else { return nil }
            let isOriginArticle = (originArtId == articleId)
            var primary = first
            var isPrimaryOriginSentence = false
            if isOriginArticle, let targetIdx = originFocusIdx,
               let exact = sentences.first(where: { $0.focusIndex == targetIdx }) {
                primary = exact
                isPrimaryOriginSentence = true
            }
            let remaining = sentences.filter { $0.id != primary.id }
            return SourceArticleGroup(
                articleId: articleId,
                articleTitle: primary.articleTitle,
                isOriginArticle: isOriginArticle,
                primarySentence: primary,
                isPrimaryOriginSentence: isPrimaryOriginSentence,
                remainingSentences: remaining
            )
        }
    }

    private struct DateFilterBounds {
        let lowerInclusive: Date?
        let upperExclusive: Date?
    }

    private func makeDateFilterBounds(filter: VocabDateFilter, now: Date, calendar: Calendar) -> DateFilterBounds? {
        let todayStart = calendar.startOfDay(for: now)
        let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart)
        switch filter {
        case .all:
            return nil
        case .today:
            return DateFilterBounds(lowerInclusive: todayStart, upperExclusive: tomorrowStart)
        case .yesterday:
            let yStart = calendar.date(byAdding: .day, value: -1, to: todayStart)
            return DateFilterBounds(lowerInclusive: yStart, upperExclusive: todayStart)
        case .last7Days:
            let start = calendar.date(byAdding: .day, value: -6, to: todayStart)
            return DateFilterBounds(lowerInclusive: start, upperExclusive: tomorrowStart)
        case .olderThan7Days:
            let cutoff = calendar.date(byAdding: .day, value: -6, to: todayStart)
            return DateFilterBounds(lowerInclusive: nil, upperExclusive: cutoff)
        case .custom(let from, let to):
            let s = min(calendar.startOfDay(for: from), calendar.startOfDay(for: to))
            let e = max(calendar.startOfDay(for: from), calendar.startOfDay(for: to))
            let endExclusive = calendar.date(byAdding: .day, value: 1, to: e)
            return DateFilterBounds(lowerInclusive: s, upperExclusive: endExclusive)
        }
    }

    private func matchesDateBounds(_ createdAt: Date, bounds: DateFilterBounds?) -> Bool {
        guard let bounds else { return true }
        if let lo = bounds.lowerInclusive, createdAt < lo { return false }
        if let hi = bounds.upperExclusive, createdAt >= hi { return false }
        return true
    }

    private func matchesOriginFilter(_ originKind: VocabOriginKind, filter: VocabOriginFilter) -> Bool {
        switch filter {
        case .all: return true
        case .article: return originKind == .article
        case .extended: return originKind == .extended
        case .manual: return originKind == .manual
        case .root: return originKind == .root
        }
    }

    private func corpusIndex() throws -> CorpusIndex {
        let version = userDB.articlesVersion
        if let existing = cacheLock.withLock({ _corpusIndex }), existing.version == version {
            return existing
        }

        let articles = try userDB.fetchArticles()
        var tokenizedArticles: [(article: Article, units: [CompactIndexedUnit], tokensByUnit: [[TextToken]])] = []
        tokenizedArticles.reserveCapacity(articles.count)
        var uniqueSurfaces: [String] = []
        var seenSurfaces: Set<String> = []

        for article in articles {
            let fullUnits = article.focusUnits
            var compactUnits: [CompactIndexedUnit] = []
            compactUnits.reserveCapacity(fullUnits.count)
            var tokensByUnit: [[TextToken]] = []
            tokensByUnit.reserveCapacity(fullUnits.count)
            for unit in fullUnits {
                let exempt = unit.lookupExemptRanges
                compactUnits.append(CompactIndexedUnit(
                    index: unit.index,
                    isTitle: unit.isTitle,
                    text: unit.text,
                    exemptRanges: exempt.isEmpty ? nil : exempt
                ))
                let tokens = WordTokenizer.tokenize(unit.text, lookupExempt: exempt)
                tokensByUnit.append(tokens)
                for token in tokens where token.isWord {
                    let norm = token.normalizedWord ?? WordTokenizer.normalizeSurfaceWord(token.text)
                    if seenSurfaces.insert(norm).inserted {
                        uniqueSurfaces.append(norm)
                    }
                }
            }
            tokenizedArticles.append((article, compactUnits, tokensByUnit))
        }

        var lemmaMap: [String: String] = [:]
        lemmaMap.reserveCapacity(uniqueSurfaces.count)
        var inflectionBasesMap: [String: [String]] = [:]
        if let referenceDictionary, !uniqueSurfaces.isEmpty {
            let resolved = referenceDictionary.resolveSurfaceForms(uniqueSurfaces)
            for (k, v) in resolved { lemmaMap[k] = v.lemma }
            inflectionBasesMap = referenceDictionary.inflectionBaseLemmas(forSurfaceForms: uniqueSurfaces)
        }

        var indexedList: [IndexedArticle] = []
        indexedList.reserveCapacity(tokenizedArticles.count)
        var indexById: [String: Int] = [:]
        indexById.reserveCapacity(tokenizedArticles.count)
        var globalRefs: [String: [CompactMatchRef]] = [:]
        var unitLocsByTerm: [String: [UInt64]] = [:]

        for (artOffset, entry) in tokenizedArticles.enumerated() {
            let article = entry.article
            let units = entry.units
            let tokensByUnit = entry.tokensByUnit
            var appearing: Set<String> = []
            let artIdx32 = Int32(artOffset)

            for uIdx in 0..<units.count {
                let loc = (UInt64(artOffset) << 32) | UInt64(uIdx)
                let tokens = tokensByUnit[uIdx]
                var formsByLemma: [String: [String]] = [:]
                for token in tokens where token.isWord || token.isNumeric {
                    let norm = token.normalizedWord ?? WordTokenizer.normalizeSurfaceWord(token.text)
                    if !norm.isEmpty {
                        if unitLocsByTerm[norm]?.last != loc {
                            unitLocsByTerm[norm, default: []].append(loc)
                        }
                    }
                    guard token.isWord else { continue }
                    let lemma = lemmaMap[norm] ?? {
                        let r = resolveSingleWordLemma(for: token.text).lemma
                        lemmaMap[norm] = r
                        return r
                    }()
                    if !lemma.isEmpty && lemma != norm {
                        if unitLocsByTerm[lemma]?.last != loc {
                            unitLocsByTerm[lemma, default: []].append(loc)
                        }
                    }
                    appearing.insert(lemma)
                    appearing.insert(norm)
                    formsByLemma[lemma, default: []].append(token.text)
                    if let baseLemmas = inflectionBasesMap[norm] {
                        for base in baseLemmas where !base.isEmpty && base != lemma {
                            if unitLocsByTerm[base]?.last != loc {
                                unitLocsByTerm[base, default: []].append(loc)
                            }
                            appearing.insert(base)
                            if !formsByLemma[base, default: []].contains(token.text) {
                                formsByLemma[base, default: []].append(token.text)
                            }
                        }
                    }
                }
                let unitOffset32 = Int32(uIdx)
                for (lemma, forms) in formsByLemma {
                    globalRefs[lemma, default: []].append(CompactMatchRef(
                        articleIdx: artIdx32,
                        unitOffset: unitOffset32,
                        matchedSurfaceForms: forms
                    ))
                }
            }
            let indexed = IndexedArticle(
                id: article.id,
                title: article.title,
                units: units,
                appearingSingleLemmas: appearing
            )
            indexedList.append(indexed)
            indexById[article.id] = artOffset
        }

        let built = CorpusIndex(
            version: version,
            articles: indexedList,
            articleIndexById: indexById,
            globalSingleWordRefs: globalRefs,
            unitLocsByTerm: unitLocsByTerm
        )
        cacheLock.withLock { _corpusIndex = built }
        return built
    }

    private static func intersectSortedLocs(_ lists: [[UInt64]], restrictArticleIndex: Int?) -> [UInt64] {
        guard !lists.isEmpty else { return [] }
        let sortedLists = lists.sorted { $0.count < $1.count }
        var current: [UInt64]
        if let restrictArticleIndex {
            let prefix = UInt64(restrictArticleIndex) << 32
            let mask: UInt64 = 0xFFFFFFFF_00000000
            current = sortedLists[0].filter { ($0 & mask) == prefix }
        } else {
            current = sortedLists[0]
        }
        guard !current.isEmpty else { return [] }
        for next in sortedLists.dropFirst() {
            guard !next.isEmpty else { return [] }
            var out: [UInt64] = []
            out.reserveCapacity(min(current.count, next.count))
            var i = 0
            var j = 0
            while i < current.count && j < next.count {
                let a = current[i]
                let b = next[j]
                if a == b {
                    out.append(a)
                    i += 1
                    j += 1
                } else if a < b {
                    i += 1
                } else {
                    j += 1
                }
            }
            current = out
            if current.isEmpty { return [] }
        }
        return current
    }

    private func extractAppearingLemmas(articleId: String?, targetPhrases: Set<String>) throws -> Set<String> {
        let index = try corpusIndex()
        let restrictArtIdx: Int?
        let scopeArticles: [IndexedArticle]
        if let articleId {
            guard let artIdx = index.articleIndexById[articleId] else { return [] }
            restrictArtIdx = artIdx
            scopeArticles = [index.articles[artIdx]]
        } else {
            restrictArtIdx = nil
            scopeArticles = index.articles
        }

        var found: Set<String> = []
        for art in scopeArticles {
            found.formUnion(art.appearingSingleLemmas)
        }

        guard !targetPhrases.isEmpty else { return found }
        let discontinuousPhrases = targetPhrases.filter { PhraseNormalizer.isDiscontinuousPattern($0) }
        let continuousPhrases = targetPhrases.subtracting(discontinuousPhrases)

        var resolutionCache: [String: String] = [:]
        var tokenCache: [UInt64: [TextToken]] = [:]
        if !continuousPhrases.isEmpty {
            for phrase in continuousPhrases where !found.contains(phrase) {
                let parts = phrase.split(separator: " ").map { WordTokenizer.normalizeSurfaceWord(String($0)) }.filter { !$0.isEmpty }
                guard parts.count >= 2 else { continue }
                var lists: [[UInt64]] = []
                lists.reserveCapacity(parts.count)
                var possible = true
                for part in parts {
                    guard let locs = index.unitLocsByTerm[part], !locs.isEmpty else {
                        possible = false
                        break
                    }
                    lists.append(locs)
                }
                guard possible else { continue }
                let candidates = Self.intersectSortedLocs(lists, restrictArticleIndex: restrictArtIdx)
                let len = parts.count
                for loc in candidates {
                    let tokens: [TextToken]
                    if let cached = tokenCache[loc] {
                        tokens = cached
                    } else {
                        let artIdx = Int(loc >> 32)
                        let unitIdx = Int(loc & 0xFFFFFFFF)
                        let unit = index.articles[artIdx].units[unitIdx]
                        let built = WordTokenizer.tokenize(unit.text, lookupExempt: unit.exemptRanges ?? [])
                        tokenCache[loc] = built
                        tokens = built
                    }
                    let runs = Self.contiguousSpanRuns(in: tokens, includeNumeric: true)
                    var matchedHere = false
                    for run in runs where run.count >= len {
                        for start in 0...(run.count - len) {
                            let slice = Array(run[start..<(start + len)])
                            if let matched = resolveMatchedPhraseKey(
                                wordSlice: slice,
                                lemmaCache: &resolutionCache,
                                predicate: { $0 == phrase }
                            ) {
                                found.insert(matched)
                                matchedHere = true
                                break
                            }
                        }
                        if matchedHere { break }
                    }
                    if matchedHere { break }
                }
            }
        }
        if !discontinuousPhrases.isEmpty {
            for art in scopeArticles {
                for unit in art.units {
                    for phrase in discontinuousPhrases where !found.contains(phrase) {
                        let ranges = ExampleHighlightHelper.matchEnglishTargetRanges(
                            in: unit.text,
                            lemma: phrase,
                            resolveLemma: { [self] w in self.resolveSingleWordLemma(for: w).lemma }
                        )
                        if !ranges.isEmpty {
                            found.insert(phrase)
                        }
                    }
                }
            }
        }
        return found
    }

    public func searchUncollectedDictionary(query: String, limit: Int = 8) throws -> [DictionarySearchCandidate] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, limit > 0 else { return [] }
        guard WordTokenizer.containsASCIILetter(trimmed) && !WordTokenizer.containsCJK(trimmed) else { return [] }

        let normalizedQuery = trimmed
            .split(whereSeparator: \.isWhitespace)
            .map { WordTokenizer.normalizeSurfaceWord(String($0)) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !normalizedQuery.isEmpty else { return [] }

        let savedEntries = try userDB.fetchAllVocabEntries(includeIgnored: true)
        let collectedGeneralLemmas = Set(savedEntries.filter { !$0.isProperNoun }.map(\.lemma))

        var results: [DictionarySearchCandidate] = []
        var seen: Set<String> = []

        let (resolvedLemma, inflectionLabel) = resolveLemma(for: trimmed)
        let effectiveLemma = resolvedLemma.isEmpty ? normalizedQuery : resolvedLemma

        if !collectedGeneralLemmas.contains(effectiveLemma) {
            if let refSummary = referenceDictionary?.briefSummary(forLemma: effectiveLemma) {
                let fallback = try userDB.fetchFallbackEntry(lemma: effectiveLemma)
                let zh = !refSummary.zhBrief.isEmpty ? refSummary.zhBrief : (fallback?.zhBrief ?? "")
                let pos = !refSummary.primaryPos.isEmpty ? refSummary.primaryPos : (fallback?.primaryPos ?? "")
                let matchedSurface = (effectiveLemma != normalizedQuery) ? trimmed : nil
                results.append(DictionarySearchCandidate(
                    lemma: effectiveLemma, displayForm: effectiveLemma, zhBrief: zh, primaryPos: pos,
                    matchedFromSurface: matchedSurface,
                    inflectionLabel: matchedSurface != nil ? inflectionLabel : nil,
                    isInReferenceDictionary: true
                ))
                seen.insert(effectiveLemma)
            } else if let fallback = try userDB.fetchFallbackEntry(lemma: effectiveLemma) {
                let matchedSurface = (effectiveLemma != normalizedQuery) ? trimmed : nil
                results.append(DictionarySearchCandidate(
                    lemma: effectiveLemma,
                    displayForm: fallback.displayForm.isEmpty ? effectiveLemma : fallback.displayForm,
                    zhBrief: fallback.zhBrief, primaryPos: fallback.primaryPos,
                    matchedFromSurface: matchedSurface,
                    inflectionLabel: matchedSurface != nil ? inflectionLabel : nil,
                    isInReferenceDictionary: false
                ))
                seen.insert(effectiveLemma)
            }
        }

        if let referenceDictionary, results.count < limit {
            let maxNeeded = limit + collectedGeneralLemmas.count + 4
            var fetchLimit = min(maxNeeded, max(limit * 4, 32))
            while results.count < limit {
                let prefixMatches = referenceDictionary.searchEntries(prefix: normalizedQuery, limit: fetchLimit)
                for match in prefixMatches {
                    guard results.count < limit else { break }
                    guard !collectedGeneralLemmas.contains(match.lemma), seen.insert(match.lemma).inserted else { continue }
                    results.append(DictionarySearchCandidate(
                        lemma: match.lemma, displayForm: match.lemma, zhBrief: match.zhBrief, primaryPos: match.primaryPos,
                        isInReferenceDictionary: true
                    ))
                }
                if prefixMatches.count < fetchLimit || fetchLimit >= maxNeeded { break }
                fetchLimit = min(maxNeeded, fetchLimit * 4)
            }
        }

        let exactCovered = collectedGeneralLemmas.contains(normalizedQuery)
            || collectedGeneralLemmas.contains(effectiveLemma)
            || seen.contains(normalizedQuery)
            || seen.contains(effectiveLemma)
        if !exactCovered && (results.isEmpty || (normalizedQuery.count >= 2 && results.count < limit)) {
            results.append(DictionarySearchCandidate(
                lemma: normalizedQuery, displayForm: trimmed, zhBrief: "", primaryPos: "", isInReferenceDictionary: false
            ))
        }
        return results
    }

    public func vocabDetail(lemma: String, isProperNoun: Bool = false) throws -> VocabDetail {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let entry = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: isProperNoun)
        let generalEntry = isProperNoun
            ? try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            : entry
        let properEntry = isProperNoun
            ? entry
            : try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: true)

        let refEntry = referenceDictionary?.entry(forLemma: normalized)
        let cachedFallback = try userDB.fetchFallbackEntry(lemma: normalized)
        let rawDict = mergeDictionaryEntry(
            reference: refEntry,
            fallback: cachedFallback
        )
        let baseGroups = rawDict?.relatedGroups ?? RelatedWordGroups()

        // Merge reference relations + persisted user vocab_relations + bidirectional proper counterpart.
        let mergedGroups = try buildDetailRelatedGroups(
            lemma: normalized,
            isProperNoun: isProperNoun,
            currentEntry: entry,
            generalEntry: generalEntry,
            properEntry: properEntry,
            dictEntry: rawDict,
            referenceGroups: baseGroups
        )

        let enrichedDict = rawDict.map { d in
            DictionaryEntry(
                lemma: d.lemma,
                ipa: d.ipa,
                primaryPos: d.primaryPos,
                zhBrief: d.zhBrief,
                definitions: d.definitions,
                examples: d.examples,
                inflections: d.inflections,
                wordFreq: d.wordFreq,
                relatedGroups: mergedGroups,
                source: d.source
            )
        }

        let sourceSentences = try findSourceSentences(forLemma: normalized)
        let displayForm = entry?.displayForm ?? rawDict?.lemma ?? normalized
        let originArticleTitle: String? = {
            guard entry?.originKind == .article, let artId = entry?.originArticleId else { return nil }
            return (try? userDB.fetchArticle(id: artId))?.title
        }()

        let tags: [String]
        if let entry, entry.entryKind != .ignored {
            tags = try userDB.fetchTags(forEntryId: entry.id)
        } else {
            tags = []
        }

        return VocabDetail(
            lemma: normalized,
            displayForm: displayForm,
            isProperNoun: isProperNoun,
            entry: entry,
            linkedProperNoun: isProperNoun ? nil : properEntry,
            dictionaryEntry: enrichedDict,
            sourceSentences: sourceSentences,
            relatedGroups: mergedGroups,
            hasStaleFallbackCache: isFallbackStale(reference: refEntry, fallback: cachedFallback),
            originArticleTitle: originArticleTitle,
            tags: tags
        )
    }

    // MARK: - Preferences, Licenses & Backup (#9)

    public func getPreferences() throws -> AppPreferences {
        try cachedPreferences()
    }

    public func savePreferences(_ preferences: AppPreferences) throws {
        try userDB.savePreferences(preferences)
    }

    public func getOnboardingCompleted() throws -> Bool? {
        try userDB.fetchOnboardingCompleted()
    }

    public func saveOnboardingCompleted(_ completed: Bool) throws {
        try userDB.saveOnboardingCompleted(completed)
    }

    public func dictionaryLicenses() -> [LicenseAttribution] {
        referenceDictionary?.licenses() ?? []
    }

    public func exportBackup(to destinationURL: URL) throws {
        try userDB.exportBackup(to: destinationURL)
    }

    public func importBackup(from sourceURL: URL) throws {
        try userDB.importBackup(from: sourceURL)
    }

    // MARK: - Private Helpers

    private func resolveHighlightStyle(
        surfaceForm: String,
        generalEntry: VocabEntry?,
        properEntry: VocabEntry?,
        showExtendedHighlights: Bool,
        knownReferenceLemmas: Set<String>? = nil
    ) -> HighlightStyle {
        if generalEntry?.entryKind == .ignored {
            return .none
        }

        let generalStyle: HighlightStyle = {
            guard let generalEntry else { return .none }
            switch generalEntry.entryKind {
            case .active:
                switch generalEntry.familiarity ?? .unknown {
                case .unknown: return .unknown
                case .learning: return .learning
                case .mastered: return .mastered
                }
            case .cramStaged:
                return .cramStaged
            case .posFamily:
                return showExtendedHighlights ? .posFamily : .none
            case .related:
                return showExtendedHighlights ? .related : .none
            case .properNoun:
                return .properNoun
            case .ignored:
                return .none
            }
        }()

        if let properEntry {
            if allowsProperNounPresentation(
                surfaceForm: surfaceForm,
                lemma: properEntry.lemma,
                generalEntry: generalEntry,
                knownReferenceLemmas: knownReferenceLemmas
            ) {
                return .properNoun
            }
            return generalStyle
        }

        return generalStyle
    }

    /// Unified proper-noun presentation gate shared across reader highlights, tap arbitration, and word lookup (#88).
    /// - Ignored entries never present as proper nouns.
    /// - Capitalized / mixed-case surface forms always pass when backed by a saved or AI-detected proper noun.
    /// - Pure-lowercase surface forms pass ONLY when no user general entry exists AND the term is OOV in the reference dictionary.
    func allowsProperNounPresentation(
        surfaceForm: String,
        lemma: String,
        generalEntry: VocabEntry?,
        knownReferenceLemmas: Set<String>? = nil
    ) -> Bool {
        if generalEntry?.entryKind == .ignored {
            return false
        }
        if isProperNounSurfaceCasing(surfaceForm) {
            return true
        }
        if generalEntry != nil {
            return false
        }
        if isKnownGeneralWordInReferenceDictionary(
            surfaceForm: surfaceForm,
            lemma: lemma,
            knownReferenceLemmas: knownReferenceLemmas
        ) {
            return false
        }
        return true
    }

    func isKnownGeneralWordInReferenceDictionary(
        surfaceForm: String,
        lemma: String,
        knownReferenceLemmas: Set<String>? = nil
    ) -> Bool {
        guard let referenceDictionary else { return false }
        let normSurface = WordTokenizer.normalizeSurfaceWord(surfaceForm)
        let normLemma = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        func hasSingle(_ key: String) -> Bool {
            guard !key.isEmpty else { return false }
            if let knownReferenceLemmas, knownReferenceLemmas.contains(key) {
                return true
            }
            return referenceDictionary.containsEntry(forLemma: key)
        }

        if normLemma.contains(" ") {
            if referenceDictionary.containsPhrase(normLemma) { return true }
            let parts = normLemma.split(separator: " ").map(String.init)
            let alphaParts = parts.filter { WordTokenizer.containsASCIILetter($0) }
            guard !alphaParts.isEmpty else { return true }
            return alphaParts.allSatisfy { part in
                hasSingle(part) || hasSingle(referenceDictionary.resolveSurfaceForm(part).lemma)
            }
        }

        if hasSingle(normLemma) || hasSingle(normSurface) {
            return true
        }
        let resolved = referenceDictionary.resolveSurfaceForm(normSurface).lemma
        return hasSingle(resolved)
    }

    func isProperNounSurfaceCasing(_ surfaceForm: String) -> Bool {
        let trimmed = surfaceForm.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return false }
        if first.isUppercase { return true }
        // Mixed camelCase proper nouns like "iPhone" / "macOS"
        return trimmed.contains(where: { $0.isUppercase })
    }

    private func matchesFilter(_ entry: VocabEntry, filter: VocabFilter) -> Bool {
        switch filter {
        case .all:
            return entry.entryKind != .ignored
        case .unknown:
            return entry.entryKind == .active && (entry.familiarity ?? .unknown) == .unknown
        case .learning:
            return entry.entryKind == .active && entry.familiarity == .learning
        case .mastered:
            return entry.entryKind == .active && entry.familiarity == .mastered
        case .cramStaged:
            return entry.entryKind == .cramStaged
        case .posFamily:
            return entry.entryKind == .posFamily
        case .related:
            return entry.entryKind == .related
        case .properNoun:
            return entry.entryKind == .properNoun
        }
    }

    private func makeCounterpartItem(
        lemma: String,
        viewingProperNoun: Bool,
        generalEntry: VocabEntry?,
        properNounEntry: VocabEntry?,
        dictEntry: DictionaryEntry?
    ) -> RelatedWordItem? {
        if viewingProperNoun {
            // Always show the same-spelling general word counterpart (even if not yet collected).
            let zh = dictEntry?.zhBrief ?? ""
            let pos = dictEntry?.primaryPos ?? ""
            let effectiveGeneral = (generalEntry?.entryKind == .ignored) ? nil : generalEntry
            if dictEntry != nil || effectiveGeneral != nil {
                return RelatedWordItem(
                    lemma: lemma,
                    english: effectiveGeneral?.displayForm ?? lemma,
                    zhBrief: zh,
                    pos: pos,
                    relationType: .properCounterpart,
                    isProperNoun: false,
                    userEntryKind: effectiveGeneral?.entryKind,
                    familiarity: effectiveGeneral?.familiarity
                )
            }
            return RelatedWordItem(
                lemma: lemma,
                english: lemma,
                zhBrief: "",
                pos: "",
                relationType: .properCounterpart,
                isProperNoun: false,
                userEntryKind: nil,
                familiarity: nil
            )
        } else if let properNounEntry {
            return RelatedWordItem(
                lemma: properNounEntry.lemma,
                english: properNounEntry.displayForm,
                zhBrief: properNounEntry.properNote.isEmpty ? "專有名詞" : properNounEntry.properNote,
                pos: "專",
                relationType: .properCounterpart,
                isProperNoun: true,
                userEntryKind: .properNoun,
                familiarity: nil
            )
        }
        return nil
    }

    private func enrichRelatedGroups(
        _ base: RelatedWordGroups,
        forLemma lemma: String,
        isProperNoun: Bool,
        generalEntry: VocabEntry?,
        properNounEntry: VocabEntry?,
        dictEntry: DictionaryEntry?
    ) -> RelatedWordGroups {
        let allBaseItems = base.posFamily + base.synonyms + base.confusables
        var userMap: [String: (general: VocabEntry?, proper: VocabEntry?)] = [:]
        if !allBaseItems.isEmpty, let fetched = try? userDB.fetchVocabEntries(forLemmas: allBaseItems.map(\.lemma)) {
            for e in fetched {
                var pair = userMap[e.lemma] ?? (nil, nil)
                if e.isProperNoun { pair.proper = e } else { pair.general = e }
                userMap[e.lemma] = pair
            }
        }
        func attachUserState(_ items: [RelatedWordItem]) -> [RelatedWordItem] {
            items.map { item in
                let pair = userMap[item.lemma.lowercased()]
                let userEntry = item.isProperNoun ? pair?.proper : pair?.general
                return RelatedWordItem(
                    lemma: item.lemma, english: item.english, zhBrief: item.zhBrief, pos: item.pos,
                    relationType: item.relationType, isProperNoun: item.isProperNoun,
                    userEntryKind: userEntry?.entryKind, familiarity: userEntry?.familiarity
                )
            }
        }

        var counterparts: [RelatedWordItem] = []
        if let counterpart = makeCounterpartItem(
            lemma: lemma, viewingProperNoun: isProperNoun,
            generalEntry: generalEntry, properNounEntry: properNounEntry, dictEntry: dictEntry
        ) {
            counterparts.append(counterpart)
        }

        return RelatedWordGroups(
            posFamily: attachUserState(base.posFamily),
            synonyms: attachUserState(base.synonyms),
            confusables: attachUserState(base.confusables),
            properCounterparts: counterparts
        )
    }

    private func buildDetailRelatedGroups(
        lemma: String,
        isProperNoun: Bool,
        currentEntry: VocabEntry?,
        generalEntry: VocabEntry?,
        properEntry: VocabEntry?,
        dictEntry: DictionaryEntry?,
        referenceGroups: RelatedWordGroups
    ) throws -> RelatedWordGroups {
        var posFamily: [RelatedWordItem] = []
        var synonyms: [RelatedWordItem] = []
        var confusables: [RelatedWordItem] = []
        var counterparts: [RelatedWordItem] = []
        var seen: Set<String> = []

        func appendItem(_ item: RelatedWordItem) {
            guard seen.insert(item.id).inserted else { return }
            switch item.relationType {
            case .posFamily: posFamily.append(item)
            case .synonym: synonyms.append(item)
            case .confusable: confusables.append(item)
            case .properCounterpart: counterparts.append(item)
            }
        }

        if let counterpart = makeCounterpartItem(
            lemma: lemma, viewingProperNoun: isProperNoun,
            generalEntry: generalEntry, properNounEntry: properEntry, dictEntry: dictEntry
        ) {
            appendItem(counterpart)
        }

        if !isProperNoun {
            let enriched = enrichRelatedGroups(
                referenceGroups, forLemma: lemma, isProperNoun: false,
                generalEntry: generalEntry, properNounEntry: properEntry, dictEntry: dictEntry
            )
            for item in enriched.posFamily + enriched.synonyms + enriched.confusables { appendItem(item) }
        }

        if let currentEntry {
            let dbRelations = try userDB.fetchRelatedEntries(forEntryId: currentEntry.id)
            let lookupLemmas = dbRelations.compactMap { ($0.entry.isProperNoun && $0.relationType == .properCounterpart) ? nil : $0.entry.lemma }
            let briefMap = referenceDictionary?.briefRecords(forLemmas: lookupLemmas) ?? [:]
            for (target, relType) in dbRelations {
                let isProperCounter = (relType == .properCounterpart && target.isProperNoun)
                let summary = isProperCounter ? nil : briefMap[target.lemma]
                let brief = isProperCounter ? (target.properNote.isEmpty ? "專有名詞" : target.properNote) : (summary?.zhBrief ?? "")
                let pos = isProperCounter ? "專" : (summary?.primaryPos ?? "")
                appendItem(RelatedWordItem(
                    lemma: target.lemma, english: target.displayForm, zhBrief: brief, pos: pos,
                    relationType: relType, isProperNoun: target.isProperNoun,
                    userEntryKind: target.entryKind, familiarity: target.familiarity
                ))
            }
        }

        return RelatedWordGroups(
            posFamily: posFamily, synonyms: synonyms, confusables: confusables, properCounterparts: counterparts
        )
    }

    func findSourceSentences(forLemma targetLemma: String) throws -> [SourceSentenceMatch] {
        let index = try corpusIndex()
        if PhraseNormalizer.isDiscontinuousPattern(targetLemma) {
            var matches: [SourceSentenceMatch] = []
            for art in index.articles {
                for unit in art.units {
                    let ranges = ExampleHighlightHelper.matchEnglishTargetRanges(
                        in: unit.text,
                        lemma: targetLemma,
                        resolveLemma: { [self] w in self.resolveSingleWordLemma(for: w).lemma }
                    )
                    if !ranges.isEmpty {
                        let forms = ranges.map { String(unit.text[$0]) }
                        matches.append(SourceSentenceMatch(
                            articleId: art.id, articleTitle: art.title, focusIndex: unit.index,
                            isTitle: unit.isTitle, sentenceText: unit.text, matchedSurfaceForms: forms
                        ))
                    }
                }
            }
            return matches
        }

        let targetWords = targetLemma.split(separator: " ").map { WordTokenizer.normalizeSurfaceWord(String($0)) }.filter { !$0.isEmpty }
        guard targetWords.count >= 2 else {
            guard let refs = index.globalSingleWordRefs[targetLemma] else { return [] }
            return refs.map { ref in
                let art = index.articles[Int(ref.articleIdx)]
                let unit = art.units[Int(ref.unitOffset)]
                return SourceSentenceMatch(
                    articleId: art.id,
                    articleTitle: art.title,
                    focusIndex: unit.index,
                    isTitle: unit.isTitle,
                    sentenceText: unit.text,
                    matchedSurfaceForms: ref.matchedSurfaceForms
                )
            }
        }

        var lists: [[UInt64]] = []
        lists.reserveCapacity(targetWords.count)
        for word in targetWords {
            guard let locs = index.unitLocsByTerm[word], !locs.isEmpty else { return [] }
            lists.append(locs)
        }
        let candidates = Self.intersectSortedLocs(lists, restrictArticleIndex: nil)
        guard !candidates.isEmpty else { return [] }

        var matches: [SourceSentenceMatch] = []
        var resolutionCache: [String: String] = [:]
        let len = targetWords.count
        for loc in candidates {
            let art = index.articles[Int(loc >> 32)]
            let unit = art.units[Int(loc & 0xFFFFFFFF)]
            let tokens = WordTokenizer.tokenize(unit.text, lookupExempt: unit.exemptRanges ?? [])
            var matchedForms: [String] = []
            for run in Self.contiguousWordRuns(in: tokens) where run.count >= len {
                for start in 0...(run.count - len) {
                    let slice = Array(run[start..<(start + len)])
                    if resolveMatchedPhraseKey(
                        wordSlice: slice,
                        lemmaCache: &resolutionCache,
                        predicate: { $0 == targetLemma }
                    ) != nil {
                        matchedForms.append(Self.sliceSurfaceText(tokens: tokens, startId: slice.first!.id, endId: slice.last!.id))
                    }
                }
            }
            if !matchedForms.isEmpty {
                matches.append(SourceSentenceMatch(
                    articleId: art.id, articleTitle: art.title, focusIndex: unit.index,
                    isTitle: unit.isTitle, sentenceText: unit.text, matchedSurfaceForms: matchedForms
                ))
            }
        }
        return matches
    }
}
