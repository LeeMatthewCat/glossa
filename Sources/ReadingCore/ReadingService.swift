import Foundation

/// Unified pure-Swift facade powering all Phase 1 reading, lookup, vocab, translation, speech, and backup flows.
public final class ReadingService: @unchecked Sendable {
    let userDB: UserDatabase
    let referenceDictionary: ReferenceDictionary?
    public let imageCache: ArticleImageCache
    private let adapterLock = NSLock()
    private var _translator: (any SentenceTranslating)?
    private var _speaker: (any SpeechSpeaking)?
    private var _systemDictionary: (any SystemDictionaryLookingUp)?
    private var _webFetcher: (any WebContentFetching)?

    public init(
        userDBPath: String,
        referenceDBPath: String? = nil,
        translator: (any SentenceTranslating)? = nil,
        speaker: (any SpeechSpeaking)? = nil,
        systemDictionary: (any SystemDictionaryLookingUp)? = nil,
        webFetcher: (any WebContentFetching)? = nil,
        imageCache: ArticleImageCache = ArticleImageCache()
    ) throws {
        self.userDB = try UserDatabase(path: userDBPath)
        if let referenceDBPath {
            self.referenceDictionary = try ReferenceDictionary(path: referenceDBPath)
        } else {
            self.referenceDictionary = nil
        }
        self.imageCache = imageCache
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
        imageCache: ArticleImageCache = ArticleImageCache()
    ) {
        self.userDB = userDB
        self.referenceDictionary = referenceDictionary
        self.imageCache = imageCache
        self._translator = translator
        self._speaker = speaker
        self._systemDictionary = systemDictionary
        self._webFetcher = webFetcher
    }

    public func setTranslator(_ translator: (any SentenceTranslating)?) {
        adapterLock.lock()
        defer { adapterLock.unlock() }
        _translator = translator
    }

    public func setSpeaker(_ speaker: (any SpeechSpeaking)?) {
        adapterLock.lock()
        defer { adapterLock.unlock() }
        _speaker = speaker
    }

    public func setSystemDictionary(_ systemDictionary: (any SystemDictionaryLookingUp)?) {
        adapterLock.lock()
        defer { adapterLock.unlock() }
        _systemDictionary = systemDictionary
    }

    public func setWebFetcher(_ webFetcher: (any WebContentFetching)?) {
        adapterLock.lock()
        defer { adapterLock.unlock() }
        _webFetcher = webFetcher
    }

    var webFetcher: (any WebContentFetching)? {
        adapterLock.lock()
        defer { adapterLock.unlock() }
        return _webFetcher
    }

    func insertPreparedArticle(_ article: Article) throws {
        try userDB.insertArticle(article)
    }

    private var translator: (any SentenceTranslating)? {
        adapterLock.lock()
        defer { adapterLock.unlock() }
        return _translator
    }

    private var speaker: (any SpeechSpeaking)? {
        adapterLock.lock()
        defer { adapterLock.unlock() }
        return _speaker
    }

    private var systemDictionary: (any SystemDictionaryLookingUp)? {
        adapterLock.lock()
        defer { adapterLock.unlock() }
        return _systemDictionary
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

    public func getArticle(id: String) throws -> Article? {
        try userDB.fetchArticle(id: id)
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

    private func resolveSingleWordLemma(for surfaceForm: String) -> (lemma: String, inflectionLabel: String?) {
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
    /// saved multi-word entry or dictionary phrasal verb/idiom without crossing punctuation.
    public func resolveTapInSentence(tokens: [TextToken], tappedTokenId: Int) throws -> TapResolution {
        let runs = Self.contiguousWordRuns(in: tokens)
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

        // Collect saved non-ignored multi-word lemmas from user's vocab library
        let savedEntries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        var savedMultiWord: Set<String> = []
        var maxSavedWords = 0
        for entry in savedEntries where entry.lemma.contains(" ") {
            savedMultiWord.insert(entry.lemma.lowercased())
            let wc = entry.lemma.split(separator: " ").count
            if wc > maxSavedWords { maxSavedWords = wc }
        }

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
        let runs = Self.contiguousWordRuns(in: tokens)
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
        let runs = Self.contiguousWordRuns(in: tokens)
        guard let run = runs.first(where: { $0.contains(where: { $0.id == currentSpan.startTokenId }) }) else {
            return (false, false)
        }
        return expansionBounds(for: currentSpan, in: run)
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

    /// Groups word tokens into contiguous runs separated strictly by whitespace (never crossing commas, periods, etc.).
    private static func contiguousWordRuns(in tokens: [TextToken]) -> [[TextToken]] {
        var runs: [[TextToken]] = []
        var current: [TextToken] = []
        for token in tokens {
            if token.isWord {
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

    private static func sliceSurfaceText(tokens: [TextToken], startId: Int, endId: Int) -> String {
        guard let startPos = tokens.firstIndex(where: { $0.id == startId }),
              let endPos = tokens.firstIndex(where: { $0.id == endId }),
              startPos <= endPos else {
            return ""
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
            if generalEntry == nil || generalEntry?.entryKind == .ignored {
                showingProperNoun = true
            } else {
                showingProperNoun = isProperNounSurfaceCasing(trimmed)
            }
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
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else {
            throw ReadingCoreError.invalidInput("Lemma cannot be empty.")
        }
        let resolvedDisplay = (displayForm?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? normalized

        return try userDB.inTransaction {
            let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            let isAlreadyActive = existing?.entryKind == .active
            let familiarity: Familiarity = isAlreadyActive
                ? (existing?.familiarity ?? .unknown)
                : .unknown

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
                    return VocabOrigin(
                        kind: existing.originKind,
                        articleId: existing.originArticleId,
                        focusIndex: existing.originFocusIndex,
                        sourceLemma: existing.originSourceLemma
                    )
                }
                if let existing, existing.entryKind.isExtended, origin.kind != .article {
                    return VocabOrigin(
                        kind: .extended,
                        articleId: nil,
                        focusIndex: nil,
                        sourceLemma: existing.originSourceLemma ?? existing.extendedSourceLemma
                    )
                }
                return origin
            }()

            let candidate = VocabEntry(
                id: existing?.id ?? UUID().uuidString,
                lemma: normalized,
                displayForm: resolvedDisplay,
                isProperNoun: false,
                entryKind: .active,
                familiarity: familiarity,
                properNote: "",
                extendedSourceLemma: nil,
                fsrsStability: fsrsState.stability,
                fsrsDifficulty: fsrsState.difficulty,
                fsrsDueAt: fsrsState.dueAt,
                fsrsReps: fsrsState.reps,
                fsrsLapses: fsrsState.lapses,
                fsrsLastReviewAt: fsrsState.lastReviewAt,
                lastFsrsUpgradeAt: existing?.lastFsrsUpgradeAt,
                originKind: resolvedOrigin.kind,
                originArticleId: resolvedOrigin.articleId,
                originFocusIndex: resolvedOrigin.focusIndex,
                originSourceLemma: resolvedOrigin.sourceLemma,
                createdAt: existing?.createdAt ?? now,
                updatedAt: now
            )
            let activeEntry = try userDB.upsertVocabEntry(candidate)

            // Auto-import curated extended words from reference dictionary:
            // all pos_family, top 3 synonyms, top 3 confusables.
            if let refGroups = referenceDictionary?.relatedGroups(forLemma: normalized) {
                let allRelated: [(RelatedWordItem, RelationType)] =
                    refGroups.posFamily.map { ($0, .posFamily) } +
                    refGroups.synonyms.prefix(3).map { ($0, .synonym) } +
                    refGroups.confusables.prefix(3).map { ($0, .confusable) }

                for (related, relationType) in allRelated {
                    let targetLemma = related.lemma.lowercased()
                    guard targetLemma != normalized else { continue }
                    let desiredKind: VocabEntryKind = (relationType == .posFamily) ? .posFamily : .related

                    let existingTarget = try userDB.fetchVocabEntry(lemma: targetLemma, isProperNoun: false)
                    let targetEntry: VocabEntry

                    if let existingTarget {
                        // Do not overwrite active or ignored entries.
                        if existingTarget.entryKind == .ignored {
                            continue
                        }
                        // Upgrade existing `related` -> `pos_family` when a pos_family relation is discovered.
                        if existingTarget.entryKind == .related && desiredKind == .posFamily {
                            let upgradedCandidate = VocabEntry(
                                id: existingTarget.id,
                                lemma: existingTarget.lemma,
                                displayForm: existingTarget.displayForm,
                                isProperNoun: false,
                                entryKind: .posFamily,
                                familiarity: nil,
                                properNote: "",
                                extendedSourceLemma: existingTarget.extendedSourceLemma ?? normalized,
                                originKind: .extended,
                                originSourceLemma: existingTarget.originSourceLemma ?? existingTarget.extendedSourceLemma ?? normalized,
                                createdAt: existingTarget.createdAt,
                                updatedAt: now
                            )
                            targetEntry = try userDB.upsertVocabEntry(upgradedCandidate)
                        } else {
                            targetEntry = existingTarget
                        }
                    } else {
                        let extendedCandidate = VocabEntry(
                            id: UUID().uuidString,
                            lemma: targetLemma,
                            displayForm: targetLemma,
                            isProperNoun: false,
                            entryKind: desiredKind,
                            familiarity: nil,
                            properNote: "",
                            extendedSourceLemma: normalized,
                            originKind: .extended,
                            originSourceLemma: normalized,
                            createdAt: now,
                            updatedAt: now
                        )
                        targetEntry = try userDB.upsertVocabEntry(extendedCandidate)
                    }

                    try userDB.upsertBidirectionalRelation(
                        sourceEntryId: activeEntry.id,
                        targetEntryId: targetEntry.id,
                        relationType: relationType,
                        now: now
                    )
                }
            }

            // Link bidirectionally with same-spelling proper noun if it exists.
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
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else {
            throw ReadingCoreError.invalidInput("Lemma cannot be empty.")
        }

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
            if existing == nil || existing?.entryKind != .active {
                // Collect first so pos_family/related words and relations are created consistently, then apply requested familiarity.
                let collected = try collectActiveWord(lemma: normalized, displayForm: resolvedDisplay, origin: origin, now: now)
                if familiarity == .unknown {
                    return collected
                }
            }

            let current = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            let calibrated = FSRSEngine.calibrateManualFamiliarity(
                familiarity,
                current: current.map(FSRSCardState.init(entry:)),
                now: now
            )
            let updated = VocabEntry(
                id: current?.id ?? UUID().uuidString,
                lemma: normalized,
                displayForm: current?.displayForm ?? resolvedDisplay,
                isProperNoun: false,
                entryKind: .active,
                familiarity: familiarity,
                properNote: "",
                extendedSourceLemma: nil,
                fsrsStability: calibrated.stability,
                fsrsDifficulty: calibrated.difficulty,
                fsrsDueAt: calibrated.dueAt,
                fsrsReps: calibrated.reps,
                fsrsLapses: calibrated.lapses,
                fsrsLastReviewAt: calibrated.lastReviewAt,
                lastFsrsUpgradeAt: current?.lastFsrsUpgradeAt ?? existing?.lastFsrsUpgradeAt,
                originKind: current?.originKind ?? origin.kind,
                originArticleId: current?.originArticleId ?? origin.articleId,
                originFocusIndex: current?.originFocusIndex ?? origin.focusIndex,
                originSourceLemma: current?.originSourceLemma ?? origin.sourceLemma,
                createdAt: current?.createdAt ?? now,
                updatedAt: now
            )
            return try userDB.upsertVocabEntry(updated)
        }
    }

    /// Applies an FSRS binary quiz review (`again` / `good`) to a vocab entry and persists all 6 FSRS fields.
    @discardableResult
    public func recordQuizReview(
        lemma: String,
        rating: FSRSRating,
        failedToday: Bool = false,
        now: Date = Date()
    ) throws -> (entry: VocabEntry, outcome: FSRSReviewOutcome) {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else {
            throw ReadingCoreError.invalidInput("Lemma cannot be empty.")
        }

        let desiredRetention = try userDB.fetchPreferences().desiredRetention

        return try userDB.inTransaction {
            let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            let initialCard = existing.map(FSRSCardState.init(entry:)) ?? FSRSCardState(
                entryKind: .active,
                familiarity: .unknown
            )
            let outcome = FSRSEngine.review(
                card: initialCard,
                rating: rating,
                desiredRetention: desiredRetention,
                failedToday: failedToday,
                now: now
            )

            // If promoting an uncollected or extended word into active vocab, ensure relations are created.
            if existing == nil || existing?.entryKind != .active {
                _ = try collectActiveWord(lemma: normalized, displayForm: existing?.displayForm, now: now)
            }
            let current = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)

            let updatedUpgradeAt: Date? = (rating == .good && !failedToday)
                ? now
                : (current?.lastFsrsUpgradeAt ?? existing?.lastFsrsUpgradeAt)
            let updated = VocabEntry(
                id: current?.id ?? existing?.id ?? UUID().uuidString,
                lemma: normalized,
                displayForm: current?.displayForm ?? existing?.displayForm ?? normalized,
                isProperNoun: false,
                entryKind: .active,
                familiarity: outcome.familiarity,
                properNote: "",
                extendedSourceLemma: nil,
                fsrsStability: outcome.card.stability,
                fsrsDifficulty: outcome.card.difficulty,
                fsrsDueAt: outcome.card.dueAt,
                fsrsReps: outcome.card.reps,
                fsrsLapses: outcome.card.lapses,
                fsrsLastReviewAt: outcome.card.lastReviewAt,
                lastFsrsUpgradeAt: updatedUpgradeAt,
                originKind: current?.originKind ?? existing?.originKind ?? .manual,
                originArticleId: current?.originArticleId ?? existing?.originArticleId,
                originFocusIndex: current?.originFocusIndex ?? existing?.originFocusIndex,
                originSourceLemma: current?.originSourceLemma ?? existing?.originSourceLemma ?? existing?.extendedSourceLemma,
                createdAt: current?.createdAt ?? existing?.createdAt ?? now,
                updatedAt: now
            )
            let saved = try userDB.upsertVocabEntry(updated)
            return (saved, outcome)
        }
    }

    /// Applies Phase 2.5 first-time 3-key rating (`1 不會` / `2 不熟` / `3 已掌握`) for an extended word (#41).
    @discardableResult
    public func recordExtendedQuizReview(
        lemma: String,
        rating: ExtendedInitialRating,
        now: Date = Date()
    ) throws -> (entry: VocabEntry, outcome: FSRSReviewOutcome) {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else {
            throw ReadingCoreError.invalidInput("Lemma cannot be empty.")
        }

        let desiredRetention = try userDB.fetchPreferences().desiredRetention

        return try userDB.inTransaction {
            let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            let outcome = FSRSEngine.reviewExtendedInitial(
                rating: rating,
                desiredRetention: desiredRetention,
                now: now
            )

            if existing == nil || existing?.entryKind != .active {
                _ = try collectActiveWord(lemma: normalized, displayForm: existing?.displayForm, now: now)
            }
            let current = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)

            let updated = VocabEntry(
                id: current?.id ?? existing?.id ?? UUID().uuidString,
                lemma: normalized,
                displayForm: current?.displayForm ?? existing?.displayForm ?? normalized,
                isProperNoun: false,
                entryKind: .active,
                familiarity: outcome.familiarity,
                properNote: "",
                extendedSourceLemma: nil,
                fsrsStability: outcome.card.stability,
                fsrsDifficulty: outcome.card.difficulty,
                fsrsDueAt: outcome.card.dueAt,
                fsrsReps: outcome.card.reps,
                fsrsLapses: outcome.card.lapses,
                fsrsLastReviewAt: outcome.card.lastReviewAt,
                lastFsrsUpgradeAt: current?.lastFsrsUpgradeAt ?? existing?.lastFsrsUpgradeAt,
                originKind: current?.originKind ?? existing?.originKind ?? .manual,
                originArticleId: current?.originArticleId ?? existing?.originArticleId,
                originFocusIndex: current?.originFocusIndex ?? existing?.originFocusIndex,
                originSourceLemma: current?.originSourceLemma ?? existing?.originSourceLemma ?? existing?.extendedSourceLemma,
                createdAt: current?.createdAt ?? existing?.createdAt ?? now,
                updatedAt: now
            )
            let saved = try userDB.upsertVocabEntry(updated)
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
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else {
            throw ReadingCoreError.invalidInput("Lemma cannot be empty.")
        }
        let cleanedDisplay = displayForm.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalDisplay = cleanedDisplay.isEmpty ? normalized : cleanedDisplay

        return try userDB.inTransaction {
            // If general entry was previously ignored, clear ignored status so the proper noun is active & visible.
            if let existingGeneral = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false),
               existingGeneral.entryKind == .ignored {
                try userDB.deleteVocabEntry(lemma: normalized, isProperNoun: false)
            }

            let existingProper = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: true)
            let candidate = VocabEntry(
                id: existingProper?.id ?? UUID().uuidString,
                lemma: normalized,
                displayForm: finalDisplay,
                isProperNoun: true,
                entryKind: .properNoun,
                familiarity: nil,
                properNote: note,
                extendedSourceLemma: nil,
                originKind: existingProper?.originKind ?? origin.kind,
                originArticleId: existingProper?.originArticleId ?? origin.articleId,
                originFocusIndex: existingProper?.originFocusIndex ?? origin.focusIndex,
                originSourceLemma: existingProper?.originSourceLemma ?? origin.sourceLemma,
                createdAt: existingProper?.createdAt ?? now,
                updatedAt: now
            )
            let savedProper = try userDB.upsertVocabEntry(candidate)

            // Link bidirectionally if a general entry already exists.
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
        let displayForm = existing?.displayForm ?? normalized
        return try markAsProperNoun(lemma: normalized, displayForm: displayForm, note: note, now: now)
    }

    public func removeProperNoun(lemma: String) throws {
        try userDB.deleteVocabEntry(lemma: lemma.lowercased(), isProperNoun: true)
    }

    @discardableResult
    public func markAsIgnored(lemma: String, now: Date = Date()) throws -> VocabEntry {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else {
            throw ReadingCoreError.invalidInput("Lemma cannot be empty.")
        }

        return try userDB.inTransaction {
            // Remove any proper noun entry so ignored word is excluded from all highlights and counts.
            try userDB.deleteVocabEntry(lemma: normalized, isProperNoun: true)

            let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            if let existing {
                try userDB.removeAllTags(forEntryId: existing.id)
            }
            let candidate = VocabEntry(
                id: existing?.id ?? UUID().uuidString,
                lemma: normalized,
                displayForm: existing?.displayForm ?? normalized,
                isProperNoun: false,
                entryKind: .ignored,
                familiarity: nil,
                properNote: "",
                extendedSourceLemma: nil,
                createdAt: existing?.createdAt ?? now,
                updatedAt: now
            )
            return try userDB.upsertVocabEntry(candidate)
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
        let showExtended: Bool
        if let showExtendedHighlights {
            showExtended = showExtendedHighlights
        } else {
            showExtended = try userDB.fetchPreferences().showExtendedHighlights
        }

        let (lemma, _) = resolveLemma(for: surfaceForm)
        guard !lemma.isEmpty else { return .none }

        let generalEntry = try userDB.fetchVocabEntry(lemma: lemma, isProperNoun: false)
        let properEntry = try userDB.fetchVocabEntry(lemma: lemma, isProperNoun: true)
        return resolveHighlightStyle(
            surfaceForm: surfaceForm,
            generalEntry: generalEntry,
            properEntry: properEntry,
            showExtendedHighlights: showExtended
        )
    }

    /// Batch highlighter for all word tokens in a sentence (avoids repeated preference queries).
    public func highlightStyles(forTokens tokens: [TextToken], showExtendedHighlights: Bool? = nil) throws -> [Int: HighlightStyle] {
        let showExtended: Bool
        if let showExtendedHighlights {
            showExtended = showExtendedHighlights
        } else {
            showExtended = try userDB.fetchPreferences().showExtendedHighlights
        }

        var result: [Int: HighlightStyle] = [:]
        var lemmaCache: [String: String] = [:]
        var entryCache: [String: (general: VocabEntry?, proper: VocabEntry?)] = [:]

        for token in tokens where token.isWord {
            let key = token.normalizedWord ?? WordTokenizer.normalizeSurfaceWord(token.text)
            let lemma: String
            if let cached = lemmaCache[key] {
                lemma = cached
            } else {
                let resolved = resolveSingleWordLemma(for: token.text).lemma
                lemmaCache[key] = resolved
                lemma = resolved
            }
            guard !lemma.isEmpty else { continue }

            let entries: (general: VocabEntry?, proper: VocabEntry?)
            if let cached = entryCache[lemma] {
                entries = cached
            } else {
                let g = try userDB.fetchVocabEntry(lemma: lemma, isProperNoun: false)
                let p = try userDB.fetchVocabEntry(lemma: lemma, isProperNoun: true)
                entries = (g, p)
                entryCache[lemma] = entries
            }

            result[token.id] = resolveHighlightStyle(
                surfaceForm: token.text,
                generalEntry: entries.general,
                properEntry: entries.proper,
                showExtendedHighlights: showExtended
            )
        }

        // Longest saved multi-word phrase/proper-noun overrides shorter single-word highlights
        let allEntries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        var multiWordByLemma: [String: (general: VocabEntry?, proper: VocabEntry?)] = [:]
        var maxWords = 0
        for entry in allEntries where entry.lemma.contains(" ") {
            var pair = multiWordByLemma[entry.lemma] ?? (nil, nil)
            if entry.isProperNoun { pair.proper = entry } else { pair.general = entry }
            multiWordByLemma[entry.lemma] = pair
            let wc = entry.lemma.split(separator: " ").count
            if wc > maxWords { maxWords = wc }
        }
        if !multiWordByLemma.isEmpty {
            applyMultiWordHighlights(
                tokens: tokens,
                multiWordByLemma: multiWordByLemma,
                maxWords: maxWords,
                showExtendedHighlights: showExtended,
                lemmaCache: &lemmaCache,
                into: &result
            )
        }

        return result
    }

    /// Batch highlighter across all focus units in an article using a single vocab table fetch and shared lemma cache.
    public func highlightStylesByUnit(
        forTokenGroups tokenGroups: [Int: [TextToken]],
        showExtendedHighlights: Bool? = nil
    ) throws -> [Int: [Int: HighlightStyle]] {
        let showExtended: Bool
        if let showExtendedHighlights {
            showExtended = showExtendedHighlights
        } else {
            showExtended = try userDB.fetchPreferences().showExtendedHighlights
        }

        let allEntries = try userDB.fetchAllVocabEntries()
        guard !allEntries.isEmpty else { return [:] }

        var entriesByLemma: [String: (general: VocabEntry?, proper: VocabEntry?)] = [:]
        var multiWordByLemma: [String: (general: VocabEntry?, proper: VocabEntry?)] = [:]
        var maxPhraseWords = 0
        entriesByLemma.reserveCapacity(allEntries.count)
        for entry in allEntries {
            var pair = entriesByLemma[entry.lemma] ?? (nil, nil)
            if entry.isProperNoun {
                pair.proper = entry
            } else {
                pair.general = entry
            }
            entriesByLemma[entry.lemma] = pair
            if entry.lemma.contains(" ") && entry.entryKind != .ignored {
                var mPair = multiWordByLemma[entry.lemma] ?? (nil, nil)
                if entry.isProperNoun { mPair.proper = entry } else { mPair.general = entry }
                multiWordByLemma[entry.lemma] = mPair
                let wc = entry.lemma.split(separator: " ").count
                if wc > maxPhraseWords { maxPhraseWords = wc }
            }
        }

        var result: [Int: [Int: HighlightStyle]] = [:]
        result.reserveCapacity(tokenGroups.count)
        var lemmaCache: [String: String] = [:]

        for (unitIndex, tokens) in tokenGroups {
            var unitStyles: [Int: HighlightStyle] = [:]
            for token in tokens where token.isWord {
                let key = token.normalizedWord ?? WordTokenizer.normalizeSurfaceWord(token.text)
                let lemma: String
                if let cached = lemmaCache[key] {
                    lemma = cached
                } else {
                    let resolved = resolveSingleWordLemma(for: token.text).lemma
                    lemmaCache[key] = resolved
                    lemma = resolved
                }
                guard !lemma.isEmpty, let pair = entriesByLemma[lemma] else { continue }

                let style = resolveHighlightStyle(
                    surfaceForm: token.text,
                    generalEntry: pair.general,
                    properEntry: pair.proper,
                    showExtendedHighlights: showExtended
                )
                if style != .none {
                    unitStyles[token.id] = style
                }
            }

            if !multiWordByLemma.isEmpty {
                applyMultiWordHighlights(
                    tokens: tokens,
                    multiWordByLemma: multiWordByLemma,
                    maxWords: maxPhraseWords,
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
        let runs = Self.contiguousWordRuns(in: tokens)
        var claimedTokenIds: Set<Int> = []

        for run in runs where run.count >= 2 {
            let cap = min(maxWords, run.count)
            for len in stride(from: cap, through: 2, by: -1) {
                for start in 0...(run.count - len) {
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
        let entries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        var unknown = 0
        var learning = 0
        var mastered = 0
        var posFamily = 0
        var related = 0
        var properNoun = 0
        var cramStaged = 0

        for entry in entries {
            switch entry.entryKind {
            case .active:
                switch entry.familiarity ?? .unknown {
                case .unknown: unknown += 1
                case .learning: learning += 1
                case .mastered: mastered += 1
                }
            case .cramStaged:
                cramStaged += 1
            case .posFamily:
                posFamily += 1
            case .related:
                related += 1
            case .properNoun:
                properNoun += 1
            case .ignored:
                break
            }
        }

        return VocabFilterCounts(
            all: unknown + learning + mastered + posFamily + related + properNoun + cramStaged,
            unknown: unknown,
            learning: learning,
            mastered: mastered,
            posFamily: posFamily,
            related: related,
            properNoun: properNoun,
            cramStaged: cramStaged
        )
    }

    public func listVocab(filter: VocabFilter = .all, searchQuery: String = "") throws -> [VocabSummaryItem] {
        let entries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        let entryTagMap = try userDB.fetchAllEntryTagMap()
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        var items: [VocabSummaryItem] = []
        items.reserveCapacity(entries.count)

        for entry in entries {
            guard matchesFilter(entry, filter: filter) else { continue }

            let dictEntry = mergeDictionaryEntry(
                reference: referenceDictionary?.entry(forLemma: entry.lemma),
                fallback: try userDB.fetchFallbackEntry(lemma: entry.lemma)
            )
            let zhBrief: String
            let primaryPos: String

            if entry.isProperNoun {
                zhBrief = entry.properNote.isEmpty ? (dictEntry?.zhBrief ?? "") : entry.properNote
                primaryPos = "專"
            } else {
                let rawZh = dictEntry?.zhBrief ?? ""
                zhBrief = rawZh.isEmpty ? (dictEntry?.definitions.first(where: { !$0.en.isEmpty })?.en ?? "") : rawZh
                primaryPos = dictEntry?.primaryPos ?? ""
            }

            if !query.isEmpty {
                let englishMatches = entry.lemma.lowercased().contains(query) ||
                    entry.displayForm.lowercased().contains(query)
                let noteMatches = entry.properNote.lowercased().contains(query)
                let zhMatches = zhBrief.lowercased().contains(query) ||
                    (dictEntry?.definitions.contains(where: { $0.zh.lowercased().contains(query) || $0.en.lowercased().contains(query) }) ?? false)

                guard englishMatches || noteMatches || zhMatches else { continue }
            }

            items.append(
                VocabSummaryItem(
                    id: entry.id,
                    lemma: entry.lemma,
                    displayForm: entry.displayForm,
                    isProperNoun: entry.isProperNoun,
                    entryKind: entry.entryKind,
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
                    tags: entryTagMap[entry.id] ?? []
                )
            )
        }

        return items
    }

    /// Queries the vocab library with 4-dimensional filters (date, origin, article, tag) + search query (#43, #49),
    /// returning both the category-filtered items and live category tab counts across the filtered pool.
    public func queryVocab(
        filter: VocabFilter = .all,
        criteria: VocabListCriteria = VocabListCriteria(),
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> VocabListSnapshot {
        let entries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        let entryTagMap = try userDB.fetchAllEntryTagMap()
        let query = criteria.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // Compute article lemma presence once only when articleFilter is active.
        var appearedLemmasForFilter: Set<String>? = nil
        switch criteria.articleFilter {
        case .all:
            appearedLemmasForFilter = nil
        case .article(let articleId):
            if let article = try userDB.fetchArticle(id: articleId) {
                let targetPhrases = Set(entries.map(\.lemma).filter { $0.contains(" ") })
                appearedLemmasForFilter = extractAppearingLemmas(in: [article], targetPhrases: targetPhrases)
            } else {
                appearedLemmasForFilter = []
            }
        case .none:
            let allArticles = try userDB.fetchArticles()
            let targetPhrases = Set(entries.map(\.lemma).filter { $0.contains(" ") })
            appearedLemmasForFilter = extractAppearingLemmas(in: allArticles, targetPhrases: targetPhrases)
        }

        var unknown = 0
        var learning = 0
        var mastered = 0
        var posFamily = 0
        var related = 0
        var properNoun = 0
        var cramStaged = 0
        var items: [VocabSummaryItem] = []

        for entry in entries {
            let entryTags = entryTagMap[entry.id] ?? []
            guard matchesDateFilter(entry.createdAt, filter: criteria.dateFilter, now: now, calendar: calendar) else { continue }
            guard matchesOriginFilter(entry.originKind, filter: criteria.originFilter) else { continue }
            guard matchesTagFilter(entryTags, filter: criteria.tagFilter) else { continue }

            if let appearedSet = appearedLemmasForFilter {
                let appears = appearedSet.contains(entry.lemma)
                switch criteria.articleFilter {
                case .all:
                    break
                case .article:
                    guard appears else { continue }
                case .none:
                    guard !appears else { continue }
                }
            }

            let dictEntry = mergeDictionaryEntry(
                reference: referenceDictionary?.entry(forLemma: entry.lemma),
                fallback: try userDB.fetchFallbackEntry(lemma: entry.lemma)
            )
            let zhBrief: String
            let primaryPos: String
            if entry.isProperNoun {
                zhBrief = entry.properNote.isEmpty ? (dictEntry?.zhBrief ?? "") : entry.properNote
                primaryPos = "專"
            } else {
                let rawZh = dictEntry?.zhBrief ?? ""
                zhBrief = rawZh.isEmpty ? (dictEntry?.definitions.first(where: { !$0.en.isEmpty })?.en ?? "") : rawZh
                primaryPos = dictEntry?.primaryPos ?? ""
            }

            if !query.isEmpty {
                let englishMatches = entry.lemma.lowercased().contains(query) ||
                    entry.displayForm.lowercased().contains(query)
                let noteMatches = entry.properNote.lowercased().contains(query)
                let zhMatches = zhBrief.lowercased().contains(query) ||
                    (dictEntry?.definitions.contains(where: { $0.zh.lowercased().contains(query) || $0.en.lowercased().contains(query) }) ?? false)
                guard englishMatches || noteMatches || zhMatches else { continue }
            }

            // Count toward live category tabs before applying `filter`.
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

            guard matchesFilter(entry, filter: filter) else { continue }

            items.append(
                VocabSummaryItem(
                    id: entry.id,
                    lemma: entry.lemma,
                    displayForm: entry.displayForm,
                    isProperNoun: entry.isProperNoun,
                    entryKind: entry.entryKind,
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
                    tags: entryTags
                )
            )
        }

        let counts = VocabFilterCounts(
            all: unknown + learning + mastered + posFamily + related + properNoun + cramStaged,
            unknown: unknown,
            learning: learning,
            mastered: mastered,
            posFamily: posFamily,
            related: related,
            properNoun: properNoun,
            cramStaged: cramStaged
        )
        return VocabListSnapshot(items: items, counts: counts)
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

    private func matchesDateFilter(_ createdAt: Date, filter: VocabDateFilter, now: Date, calendar: Calendar) -> Bool {
        let entryDay = calendar.startOfDay(for: createdAt)
        let todayStart = calendar.startOfDay(for: now)
        switch filter {
        case .all:
            return true
        case .today:
            return entryDay == todayStart
        case .yesterday:
            let diff = calendar.dateComponents([.day], from: entryDay, to: todayStart).day ?? Int.max
            return diff == 1
        case .last7Days:
            let diff = calendar.dateComponents([.day], from: entryDay, to: todayStart).day ?? Int.max
            return diff >= 0 && diff <= 6
        case .olderThan7Days:
            let diff = calendar.dateComponents([.day], from: entryDay, to: todayStart).day ?? Int.min
            return diff >= 7
        case .custom(let from, let to):
            let startDay = min(calendar.startOfDay(for: from), calendar.startOfDay(for: to))
            let endDay = max(calendar.startOfDay(for: from), calendar.startOfDay(for: to))
            return entryDay >= startDay && entryDay <= endDay
        }
    }

    private func matchesOriginFilter(_ originKind: VocabOriginKind, filter: VocabOriginFilter) -> Bool {
        switch filter {
        case .all: return true
        case .article: return originKind == .article
        case .extended: return originKind == .extended
        case .manual: return originKind == .manual
        }
    }

    private func matchesTagFilter(_ tags: [String], filter: VocabTagFilter) -> Bool {
        switch filter {
        case .all:
            return true
        case .untagged:
            return tags.isEmpty
        case .tag(let name):
            let target = UserDatabase.normalizeTagName(name).lowercased()
            guard !target.isEmpty else { return true }
            return tags.contains { $0.lowercased() == target }
        }
    }

    private func extractAppearingLemmas(in articles: [Article], targetPhrases: Set<String>) -> Set<String> {
        var found: Set<String> = []
        var resolutionCache: [String: String] = [:]
        let phraseLengths = Set(targetPhrases.map { $0.split(separator: " ").count }).sorted()

        for article in articles {
            for unit in article.focusUnits {
                let tokens = tokenize(unit: unit)
                for token in tokens where token.isWord {
                    let norm = token.normalizedWord ?? WordTokenizer.normalizeSurfaceWord(token.text)
                    let resolved: String
                    if let cached = resolutionCache[norm] {
                        resolved = cached
                    } else {
                        let r = resolveSingleWordLemma(for: token.text).lemma
                        resolutionCache[norm] = r
                        resolved = r
                    }
                    found.insert(resolved)
                    found.insert(norm)
                }

                if !phraseLengths.isEmpty {
                    let runs = Self.contiguousWordRuns(in: tokens)
                    for len in phraseLengths where len >= 2 {
                        for run in runs where run.count >= len {
                            for start in 0...(run.count - len) {
                                let slice = Array(run[start..<(start + len)])
                                if let matched = resolveMatchedPhraseKey(
                                    wordSlice: slice,
                                    lemmaCache: &resolutionCache,
                                    predicate: { targetPhrases.contains($0) }
                                ) {
                                    found.insert(matched)
                                }
                            }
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

        // Only query the English dictionary when the input looks like an English word/phrase (ASCII letters, no CJK).
        let hasASCIILetter = trimmed.unicodeScalars.contains { ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) }
        let hasCJK = trimmed.unicodeScalars.contains { ($0.value >= 0x4E00 && $0.value <= 0x9FFF) || ($0.value >= 0x3400 && $0.value <= 0x4DBF) }
        guard hasASCIILetter && !hasCJK else { return [] }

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

        // 1. Exact or lemmatized hit (supports inflected forms like "went" -> "go" or "gave up" -> "give up")
        let (resolvedLemma, inflectionLabel) = resolveLemma(for: trimmed)
        let effectiveLemma = resolvedLemma.isEmpty ? normalizedQuery : resolvedLemma

        if !collectedGeneralLemmas.contains(effectiveLemma) {
            if let refSummary = referenceDictionary?.briefSummary(forLemma: effectiveLemma) {
                let fallback = try userDB.fetchFallbackEntry(lemma: effectiveLemma)
                let zh = !refSummary.zhBrief.isEmpty ? refSummary.zhBrief : (fallback?.zhBrief ?? "")
                let pos = !refSummary.primaryPos.isEmpty ? refSummary.primaryPos : (fallback?.primaryPos ?? "")
                let matchedSurface = (effectiveLemma != normalizedQuery) ? trimmed : nil
                results.append(
                    DictionarySearchCandidate(
                        lemma: effectiveLemma,
                        displayForm: effectiveLemma,
                        zhBrief: zh,
                        primaryPos: pos,
                        matchedFromSurface: matchedSurface,
                        inflectionLabel: matchedSurface != nil ? inflectionLabel : nil,
                        isInReferenceDictionary: true
                    )
                )
                seen.insert(effectiveLemma)
            } else if let fallback = try userDB.fetchFallbackEntry(lemma: effectiveLemma) {
                results.append(
                    DictionarySearchCandidate(
                        lemma: effectiveLemma,
                        displayForm: fallback.displayForm.isEmpty ? effectiveLemma : fallback.displayForm,
                        zhBrief: fallback.zhBrief,
                        primaryPos: fallback.primaryPos,
                        matchedFromSurface: (effectiveLemma != normalizedQuery) ? trimmed : nil,
                        inflectionLabel: (effectiveLemma != normalizedQuery) ? inflectionLabel : nil,
                        isInReferenceDictionary: false
                    )
                )
                seen.insert(effectiveLemma)
            }
        }

        // 2. Prefix matches from offline reference dictionary (over-fetch slightly to account for collected exclusions)
        if let referenceDictionary, results.count < limit {
            let prefixMatches = referenceDictionary.searchEntries(prefix: normalizedQuery, limit: limit + collectedGeneralLemmas.count + 4)
            for match in prefixMatches {
                guard results.count < limit else { break }
                guard !collectedGeneralLemmas.contains(match.lemma), seen.insert(match.lemma).inserted else {
                    continue
                }
                results.append(
                    DictionarySearchCandidate(
                        lemma: match.lemma,
                        displayForm: match.lemma,
                        zhBrief: match.zhBrief,
                        primaryPos: match.primaryPos,
                        isInReferenceDictionary: true
                    )
                )
            }
        }

        // 3. Direct lookup/collect candidate when exact English term is neither collected nor matched directly in dictionary
        let exactCovered = collectedGeneralLemmas.contains(normalizedQuery)
            || collectedGeneralLemmas.contains(effectiveLemma)
            || seen.contains(normalizedQuery)
            || seen.contains(effectiveLemma)
        if !exactCovered && (results.isEmpty || (normalizedQuery.count >= 2 && results.count < limit)) {
            results.append(
                DictionarySearchCandidate(
                    lemma: normalizedQuery,
                    displayForm: trimmed,
                    zhBrief: "",
                    primaryPos: "",
                    isInReferenceDictionary: false
                )
            )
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
        try userDB.fetchPreferences()
    }

    public func savePreferences(_ preferences: AppPreferences) throws {
        try userDB.savePreferences(preferences)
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
        showExtendedHighlights: Bool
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

        if properEntry != nil {
            if generalEntry != nil {
                // Both general entry and proper noun exist: use surface casing to distinguish
                // e.g. "Transformer" -> .properNoun, "transformer" -> general state.
                return isProperNounSurfaceCasing(surfaceForm) ? .properNoun : generalStyle
            }
            return .properNoun
        }

        return generalStyle
    }

    private func isProperNounSurfaceCasing(_ surfaceForm: String) -> Bool {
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
        func attachUserState(_ items: [RelatedWordItem]) -> [RelatedWordItem] {
            items.map { item in
                let userEntry = try? userDB.fetchVocabEntry(lemma: item.lemma, isProperNoun: item.isProperNoun)
                return RelatedWordItem(
                    lemma: item.lemma,
                    english: item.english,
                    zhBrief: item.zhBrief,
                    pos: item.pos,
                    relationType: item.relationType,
                    isProperNoun: item.isProperNoun,
                    userEntryKind: userEntry?.entryKind,
                    familiarity: userEntry?.familiarity
                )
            }
        }

        var counterparts: [RelatedWordItem] = []
        if let counterpart = makeCounterpartItem(
            lemma: lemma,
            viewingProperNoun: isProperNoun,
            generalEntry: generalEntry,
            properNounEntry: properNounEntry,
            dictEntry: dictEntry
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

        // 1. Always add bidirectional proper counterpart first when applicable.
        if let counterpart = makeCounterpartItem(
            lemma: lemma,
            viewingProperNoun: isProperNoun,
            generalEntry: generalEntry,
            properNounEntry: properEntry,
            dictEntry: dictEntry
        ) {
            appendItem(counterpart)
        }

        // 2. Include reference dictionary relations first to preserve curated rank ordering.
        if !isProperNoun {
            let enriched = enrichRelatedGroups(
                referenceGroups,
                forLemma: lemma,
                isProperNoun: false,
                generalEntry: generalEntry,
                properNounEntry: properEntry,
                dictEntry: dictEntry
            )
            for item in enriched.posFamily { appendItem(item) }
            for item in enriched.synonyms { appendItem(item) }
            for item in enriched.confusables { appendItem(item) }
        }

        // 3. Include persisted user vocab relations (captures reverse links, e.g. extended -> active source).
        if let currentEntry {
            let dbRelations = try userDB.fetchRelatedEntries(forEntryId: currentEntry.id)
            for (target, relType) in dbRelations {
                if relType == .properCounterpart {
                    let brief: String
                    let pos: String
                    if target.isProperNoun {
                        brief = target.properNote.isEmpty ? "專有名詞" : target.properNote
                        pos = "專"
                    } else {
                        let summary = referenceDictionary?.briefSummary(forLemma: target.lemma)
                        brief = summary?.zhBrief ?? ""
                        pos = summary?.primaryPos ?? ""
                    }
                    appendItem(
                        RelatedWordItem(
                            lemma: target.lemma,
                            english: target.displayForm,
                            zhBrief: brief,
                            pos: pos,
                            relationType: .properCounterpart,
                            isProperNoun: target.isProperNoun,
                            userEntryKind: target.entryKind,
                            familiarity: target.familiarity
                        )
                    )
                } else {
                    let summary = referenceDictionary?.briefSummary(forLemma: target.lemma)
                    appendItem(
                        RelatedWordItem(
                            lemma: target.lemma,
                            english: target.displayForm,
                            zhBrief: summary?.zhBrief ?? "",
                            pos: summary?.primaryPos ?? "",
                            relationType: relType,
                            isProperNoun: target.isProperNoun,
                            userEntryKind: target.entryKind,
                            familiarity: target.familiarity
                        )
                    )
                }
            }
        }

        return RelatedWordGroups(
            posFamily: posFamily,
            synonyms: synonyms,
            confusables: confusables,
            properCounterparts: counterparts
        )
    }

    func findSourceSentences(forLemma targetLemma: String) throws -> [SourceSentenceMatch] {
        let articles = try userDB.fetchArticles()
        var matches: [SourceSentenceMatch] = []
        var resolutionCache: [String: String] = [:]
        let targetWords = targetLemma.split(separator: " ").map(String.init)
        let isPhraseTarget = targetWords.count >= 2

        for article in articles {
            for unit in article.focusUnits {
                let tokens = tokenize(unit: unit)
                var matchedForms: [String] = []

                if isPhraseTarget {
                    let len = targetWords.count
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
                } else {
                    for token in tokens where token.isWord {
                        let norm = token.normalizedWord ?? WordTokenizer.normalizeSurfaceWord(token.text)
                        let resolved: String
                        if let cached = resolutionCache[norm] {
                            resolved = cached
                        } else {
                            let r = resolveSingleWordLemma(for: token.text).lemma
                            resolutionCache[norm] = r
                            resolved = r
                        }
                        if resolved == targetLemma {
                            matchedForms.append(token.text)
                        }
                    }
                }

                if !matchedForms.isEmpty {
                    matches.append(
                        SourceSentenceMatch(
                            articleId: article.id,
                            articleTitle: article.title,
                            focusIndex: unit.index,
                            isTitle: unit.isTitle,
                            sentenceText: unit.text,
                            matchedSurfaceForms: matchedForms
                        )
                    )
                }
            }
        }

        return matches
    }
}
