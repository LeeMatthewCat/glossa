import Foundation

// MARK: - AI Settings, Multi-Provider Queue & Feature Orchestration (Phase 3-1: #60 ~ #64)

extension ReadingService {
    // MARK: - AI Settings & Key Isolation (#60)

    public func getAISettingsConfig() throws -> AISettingsConfig {
        try userDB.fetchAISettingsConfig()
    }

    public func saveAISettingsConfig(_ config: AISettingsConfig, now: Date = Date()) throws {
        try userDB.saveAISettingsConfig(config, now: now)
    }

    public func apiKey(for provider: AIProviderKind) throws -> String? {
        try aiOrchestrator.apiKey(for: provider)
    }

    public func setAPIKey(_ key: String?, for provider: AIProviderKind) throws {
        try aiOrchestrator.updateAPIKey(key, for: provider)
    }

    public func isProviderAuthInvalid(_ provider: AIProviderKind) -> Bool {
        aiOrchestrator.isProviderAuthInvalid(provider)
    }

    public func aiModelRuntimeStatus(for model: AIModelConfig) -> AIModelRuntimeStatus {
        aiOrchestrator.runtimeStatus(for: model)
    }

    public func hasEligibleAIModel() -> Bool {
        guard let config = try? userDB.fetchAISettingsConfig() else { return false }
        return aiOrchestrator.hasAnyEligibleModel(in: config)
    }

    /// Dynamically discovers available models & context limits from the provider's list-models API.
    /// Does not clear or overwrite stored keys on error so Settings can keep the user's draft input.
    public func discoverAIModels(
        provider: AIProviderKind,
        apiKeyOverride: String? = nil,
        customBaseURL: String? = nil
    ) async throws -> [AIDiscoveredModel] {
        let key: String?
        if let override = apiKeyOverride {
            key = override
        } else {
            key = try aiOrchestrator.apiKey(for: provider)
        }
        let baseURL: String?
        if let customBaseURL {
            baseURL = customBaseURL
        } else {
            baseURL = try userDB.fetchAISettingsConfig().customOpenAIBaseURL
        }
        return try await aiOrchestrator.discoverModels(
            provider: provider,
            apiKey: key,
            customBaseURL: baseURL
        )
    }

    // MARK: - Contextual Sentence Translation (#61)

    public struct AISentenceTranslationOutcome: Equatable, Sendable {
        public let translation: SentenceTranslation
        public let newlyInvalidProviders: [AIProviderKind]

        public init(translation: SentenceTranslation, newlyInvalidProviders: [AIProviderKind] = []) {
            self.translation = translation
            self.newlyInvalidProviders = newlyInvalidProviders
        }
    }

    /// Translates the specified focus unit into natural Traditional Chinese using strictly bounded context
    /// (article title + target sentence + up to ±2 surrounding sentences, auto-shrinking for small context windows).
    /// Persists the result to `sentence_translations` and supports re-translating with the next model in queue.
    public func translateFocusUnitWithAI(
        articleId: String,
        focusIndex: Int,
        skipModelId: String? = nil,
        forceRefresh: Bool = false
    ) async throws -> AISentenceTranslationOutcome {
        guard let article = try userDB.fetchArticle(id: articleId) else {
            throw ReadingCoreError.articleNotFound(articleId)
        }
        let units = article.focusUnits
        guard focusIndex >= 0 && focusIndex < units.count else {
            throw ReadingCoreError.invalidFocusIndex(focusIndex)
        }

        if !forceRefresh && skipModelId == nil,
           let cached = try userDB.fetchTranslation(articleId: articleId, focusIndex: focusIndex),
           cached.isAITranslation {
            return AISentenceTranslationOutcome(translation: cached)
        }

        let config = try userDB.fetchAISettingsConfig()
        let result = try await aiOrchestrator.executeTextTask(
            config: config,
            skipModelId: skipModelId,
            maxOutputTokens: 320,
            expectJSON: false
        ) { model in
            let window = AIContextWindow.build(
                articleTitle: article.title,
                focusUnits: units,
                focusIndex: focusIndex,
                inputTokenLimit: model.inputTokenLimit
            )
            let systemPrompt = """
            You are a precise English-to-Traditional-Chinese (Taiwan) reading translator.
            Translate ONLY the Target Sentence into natural, idiomatic Traditional Chinese (繁體中文，台灣用語).
            Use the article title and surrounding context strictly to disambiguate meaning, pronouns, and terminology.
            Output ONLY the translated Traditional Chinese sentence with no explanation, no quotes, and no prefix.
            """
            let userPrompt = window.formattedPromptBlock()
            return (systemPrompt, userPrompt, window.estimatedTokens)
        }

        let cleanedZh = Self.cleanSingleLineAIOutput(result.text)
        let saved = try saveTranslation(
            articleId: articleId,
            focusIndex: focusIndex,
            translatedZh: cleanedZh,
            provider: result.provider.rawValue,
            modelId: result.modelId,
            now: aiOrchestrator.currentDate
        )
        return AISentenceTranslationOutcome(
            translation: saved,
            newlyInvalidProviders: result.newlyInvalidProviders
        )
    }

    static func stripCodeFence(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("```") else { return text }
        return text
            .components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func cleanSingleLineAIOutput(_ raw: String) -> String {
        var text = stripCodeFence(raw)
        if (text.hasPrefix("\"") && text.hasSuffix("\"")) || (text.hasPrefix("「") && text.hasSuffix("」")) {
            text = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return SystemDictionaryParser.convertToTaiwanTraditional(text)
    }

    // MARK: - Contextual Word Lookup Sense (#62)

    public struct ContextualWordSenseOutcome: Equatable, Sendable {
        public let sense: ContextualWordSense
        public let newlyInvalidProviders: [AIProviderKind]

        public init(sense: ContextualWordSense, newlyInvalidProviders: [AIProviderKind] = []) {
            self.sense = sense
            self.newlyInvalidProviders = newlyInvalidProviders
        }
    }

    public func cachedContextualWordSense(
        articleId: String,
        focusIndex: Int,
        lemma: String
    ) throws -> ContextualWordSense? {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return nil }
        return try userDB.fetchContextualWordSense(articleId: articleId, focusIndex: focusIndex, lemma: normalized)
    }

    /// Resolves the exact single-character POS (`名`/`動`/`形`/`副`…) and Traditional Chinese meaning
    /// of a word in the given focus sentence, caching per `(article_id, focus_index, lemma)`.
    public func lookupContextualWordSenseWithAI(
        articleId: String,
        focusIndex: Int,
        surfaceForm: String,
        lemma: String,
        skipModelId: String? = nil,
        forceRefresh: Bool = false
    ) async throws -> ContextualWordSenseOutcome {
        let normalized = try requireNormalizedLemma(lemma)
        guard let article = try userDB.fetchArticle(id: articleId) else {
            throw ReadingCoreError.articleNotFound(articleId)
        }
        let units = article.focusUnits
        guard focusIndex >= 0 && focusIndex < units.count else {
            throw ReadingCoreError.invalidFocusIndex(focusIndex)
        }

        if !forceRefresh && skipModelId == nil,
           let cached = try userDB.fetchContextualWordSense(articleId: articleId, focusIndex: focusIndex, lemma: normalized) {
            return ContextualWordSenseOutcome(sense: cached)
        }

        let config = try userDB.fetchAISettingsConfig()
        let result = try await aiOrchestrator.executeTextTask(
            config: config,
            skipModelId: skipModelId,
            maxOutputTokens: 160,
            expectJSON: true
        ) { model in
            let window = AIContextWindow.build(
                articleTitle: article.title,
                focusUnits: units,
                focusIndex: focusIndex,
                inputTokenLimit: model.inputTokenLimit
            )
            let systemPrompt = """
            You are an English-to-Traditional-Chinese (Taiwan) contextual dictionary assistant.
            Determine the exact part of speech and concise Traditional Chinese meaning of the target word/phrase as used in the Target Sentence.
            Respond strictly in JSON: {"pos": "<single Traditional Chinese char: 名/動/形/副/代/介/連/嘆/片>", "sense": "<concise Traditional Chinese gloss>"}.
            Keep "sense" brief (under 25 Chinese characters) and accurate to the sentence context.
            """
            let userPrompt = """
            Target Word: \(surfaceForm) (lemma: \(normalized))
            \(window.formattedPromptBlock())
            """
            return (systemPrompt, userPrompt, window.estimatedTokens)
        }

        let parsed = Self.parseContextualWordSense(result.text)
        let saved = try userDB.upsertContextualWordSense(
            ContextualWordSense(
                articleId: articleId,
                focusIndex: focusIndex,
                lemma: normalized,
                pos: parsed.pos,
                senseZh: parsed.sense,
                provider: result.provider.rawValue,
                modelId: result.modelId,
                updatedAt: aiOrchestrator.currentDate,
                lang: article.lang
            )
        )
        return ContextualWordSenseOutcome(
            sense: saved,
            newlyInvalidProviders: result.newlyInvalidProviders
        )
    }

    static func extractJSONObjectString(from raw: String) -> String {
        let text = stripCodeFence(raw)
        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") , start <= end {
            return String(text[start...end])
        }
        if let start = text.firstIndex(of: "["), let end = text.lastIndex(of: "]") , start <= end {
            return String(text[start...end])
        }
        return text
    }

    static func parseContextualWordSense(_ raw: String) -> (pos: String, sense: String) {
        let jsonStr = extractJSONObjectString(from: raw)
        if let data = jsonStr.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let rawPos = (obj["pos"] as? String) ?? ""
            let rawSense = ((obj["sense"] as? String) ?? (obj["zh"] as? String) ?? (obj["meaning"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !rawSense.isEmpty {
                return (
                    SingleCharPOSNormalizer.normalize(rawPos, fallback: "名"),
                    SystemDictionaryParser.convertToTaiwanTraditional(rawSense)
                )
            }
        }
        let cleaned = cleanSingleLineAIOutput(raw)
        return ("名", cleaned)
    }

    // MARK: - AI Proper Noun Detection & Focus-Arrival Auto-Collection (#63)

    public static let maxProperNounDetectionCandidates: Int = 1_000

    public struct ArticleProperNounDetectionOutcome: Equatable, Sendable {
        public let detected: [DetectedProperNoun]
        public let fromCache: Bool
        public let wasDisabled: Bool
        public let newlyInvalidProviders: [AIProviderKind]

        public init(
            detected: [DetectedProperNoun],
            fromCache: Bool = false,
            wasDisabled: Bool = false,
            newlyInvalidProviders: [AIProviderKind] = []
        ) {
            self.detected = detected
            self.fromCache = fromCache
            self.wasDisabled = wasDisabled
            self.newlyInvalidProviders = newlyInvalidProviders
        }
    }

    public func cachedProperNounDetections(articleId: String) throws -> [DetectedProperNoun]? {
        try userDB.fetchProperNounDetectionCache(articleId: articleId)?.detected
    }

    /// Convenience article-aware highlighter that automatically merges cached AI-detected proper nouns
    /// when proper-noun detection is enabled in Settings.
    public func highlightStylesByUnit(
        articleId: String,
        forTokenGroups tokenGroups: [Int: [TextToken]],
        showExtendedHighlights: Bool? = nil
    ) throws -> [Int: [Int: HighlightStyle]] {
        let detectionEnabled = (try? userDB.fetchAISettingsConfig().properNounDetectionMode) != .disabled
        let detected = detectionEnabled
            ? ((try? userDB.fetchProperNounDetectionCache(articleId: articleId)?.detected) ?? [])
            : []
        return try highlightStylesByUnit(
            forTokenGroups: tokenGroups,
            showExtendedHighlights: showExtendedHighlights,
            detectedProperNouns: detected
        )
    }

    /// Returns cached AI-detected multi-word proper noun lemmas for a given focus unit (empty when disabled).
    public func activeDetectedMultiWordProperNouns(articleId: String, focusIndex: Int) -> Set<String> {
        guard (try? userDB.fetchAISettingsConfig().properNounDetectionMode) != .disabled,
              let detected = try? userDB.fetchProperNounDetectionCache(articleId: articleId)?.detected else {
            return []
        }
        var set: Set<String> = []
        for item in detected where item.lemma.contains(" ") && item.unitIndices.contains(focusIndex) {
            set.insert(item.lemma)
        }
        return set
    }

    private static let properNounStopwords: Set<String> = [
        "the", "a", "an", "this", "that", "these", "those", "in", "on", "at", "for",
        "when", "while", "even", "modern", "unlike", "however", "moreover", "although",
        "because", "since", "if", "as", "it", "its", "they", "them", "their", "we", "our",
        "he", "his", "she", "her", "there", "here", "what", "how", "why", "where", "who",
        "many", "some", "most", "all", "each", "every", "after", "before", "during", "with",
        "without", "by", "from", "to", "of", "and", "or", "but", "yet", "so", "not", "no",
        "yes", "one", "two", "three", "first", "second", "third", "new", "old", "big", "small",
        "now", "then", "today", "yesterday", "tomorrow", "still", "just", "only", "also", "very",
        "engineers", "researchers", "scientists", "analysts", "teams", "users", "developers",
        "companies", "people", "models", "systems", "run", "scale"
    ]

    /// Local rule-based pre-filter extracting candidate domain proper nouns (single words, acronyms,
    /// mixed-case tech terms, and capitalized multi-word phrases), strictly capped at 1,000 candidates.
    public func extractProperNounCandidates(
        for article: Article,
        maxCandidates: Int = ReadingService.maxProperNounDetectionCandidates
    ) -> [DetectedProperNoun] {
        struct Acc {
            var display: String
            var unitIndices: Set<Int>
        }
        var accByLemma: [String: Acc] = [:]
        var orderedLemmas: [String] = []

        func record(term: String, unitIndex: Int) {
            let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
            let lemma = trimmed.lowercased()
            guard !lemma.isEmpty, lemma.count >= 2 else { return }
            guard !Self.properNounStopwords.contains(lemma) else { return }
            if var existing = accByLemma[lemma] {
                existing.unitIndices.insert(unitIndex)
                accByLemma[lemma] = existing
            } else {
                guard orderedLemmas.count < maxCandidates else { return }
                orderedLemmas.append(lemma)
                accByLemma[lemma] = Acc(display: trimmed, unitIndices: [unitIndex])
            }
        }

        for unit in article.focusUnits {
            let tokens = tokenize(unit: unit)
            var wordPositions: [Int] = []
            wordPositions.reserveCapacity(tokens.count / 2 + 1)
            for (pos, tok) in tokens.enumerated() where tok.isWord {
                wordPositions.append(pos)
            }
            var idx = 0
            while idx < wordPositions.count {
                let tok = tokens[wordPositions[idx]]
                let isFirstWord = (idx == 0)
                let looksProper = Self.isProperCandidateWord(tok.text, isSentenceInitial: isFirstWord, isTitle: unit.isTitle)
                if looksProper {
                    // Check consecutive capitalized words (up to 4 words) separated only by single spaces.
                    var phraseWords = [tok.text]
                    var scan = idx + 1
                    while scan < wordPositions.count && phraseWords.count < 4 {
                        let prevPos = wordPositions[scan - 1]
                        let nextPos = wordPositions[scan]
                        let nextTok = tokens[nextPos]
                        var isSpaceOnly = nextPos > prevPos + 1
                        if isSpaceOnly {
                            for mid in (prevPos + 1)..<nextPos {
                                if tokens[mid].text.isEmpty || !tokens[mid].text.allSatisfy({ $0 == " " }) {
                                    isSpaceOnly = false
                                    break
                                }
                            }
                        }
                        if isSpaceOnly && Self.isProperCandidateWord(nextTok.text, isSentenceInitial: false, isTitle: unit.isTitle) {
                            phraseWords.append(nextTok.text)
                            scan += 1
                        } else {
                            break
                        }
                    }

                    if phraseWords.count >= 2 {
                        let phrase = phraseWords.joined(separator: " ")
                        record(term: phrase, unitIndex: unit.index)
                        // Also record strong individual non-stopword tokens inside titles/phrases
                        for word in phraseWords where Self.isStrongSingleProperCandidate(word) {
                            record(term: word, unitIndex: unit.index)
                        }
                        idx = scan
                        continue
                    } else {
                        record(term: tok.text, unitIndex: unit.index)
                    }
                }
                idx += 1
            }
        }

        return orderedLemmas.compactMap { lemma in
            guard let acc = accByLemma[lemma] else { return nil }
            return DetectedProperNoun(term: acc.display, lemma: lemma, unitIndices: Array(acc.unitIndices))
        }
    }

    private static func isProperCandidateWord(_ raw: String, isSentenceInitial: Bool, isTitle: Bool) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return false }
        let lower = trimmed.lowercased()
        if properNounStopwords.contains(lower) { return false }

        let letters = trimmed.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard let first = letters.first else { return false }
        let startsUpper = CharacterSet.uppercaseLetters.contains(first)
        let hasInternalUpper = letters.dropFirst().contains { CharacterSet.uppercaseLetters.contains($0) }
        let allUpper = letters.count >= 2 && letters.allSatisfy { CharacterSet.uppercaseLetters.contains($0) }

        if allUpper || hasInternalUpper { return true }
        if !startsUpper { return false }
        // Sentence-initial words are only kept if not in stopwords (and for title words, stopwords already filtered).
        if isSentenceInitial && !isTitle {
            return trimmed.count >= 4
        }
        return true
    }

    private static func isStrongSingleProperCandidate(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        guard raw.count >= 2, !properNounStopwords.contains(lower) else { return false }
        let letters = raw.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        let hasInternalUpper = letters.dropFirst().contains { CharacterSet.uppercaseLetters.contains($0) }
        let allUpper = letters.count >= 2 && letters.allSatisfy { CharacterSet.uppercaseLetters.contains($0) }
        return allUpper || hasInternalUpper || raw.count >= 6
    }

    /// Runs a single batched `Gemini Decision 1` call (up to 1,000 locally pre-filtered candidates) on first article open
    /// and caches results in SQLite. Respects the Settings toggle (`off` = skipped).
    public func detectArticleProperNounsIfNeeded(articleId: String) async throws -> ArticleProperNounDetectionOutcome {
        let config = try userDB.fetchAISettingsConfig()
        if config.properNounDetectionMode == .disabled {
            return ArticleProperNounDetectionOutcome(detected: [], fromCache: false, wasDisabled: true)
        }

        if let cached = try userDB.fetchProperNounDetectionCache(articleId: articleId) {
            return ArticleProperNounDetectionOutcome(detected: cached.detected, fromCache: true)
        }

        guard let article = try userDB.fetchArticle(id: articleId) else {
            throw ReadingCoreError.articleNotFound(articleId)
        }

        let candidates = extractProperNounCandidates(for: article, maxCandidates: Self.maxProperNounDetectionCandidates)
        guard !candidates.isEmpty else {
            _ = try userDB.upsertProperNounDetectionCache(
                ArticleProperNounDetectionCache(
                    articleId: articleId,
                    decisionModel: config.properNounDetectionMode.rawValue,
                    detected: [],
                    updatedAt: aiOrchestrator.currentDate,
                    lang: article.lang
                )
            )
            return ArticleProperNounDetectionOutcome(detected: [], fromCache: false)
        }

        let candidateLines = candidates.enumerated().map { "\($0.offset + 1). \($0.element.term)" }.joined(separator: "\n")
        let systemPrompt = """
        You are a domain proper-noun classifier for an English reading assistant.
        Given an article title and a list of candidate terms, select ONLY domain-specific proper nouns, technical architectures, frameworks, products, organizations, or institutions worth learning as proper nouns.
        Exclude ordinary person names, generic words, sentence-start common words, and noise.
        Respond strictly in JSON: {"proper_nouns": ["Term1", "Term2"]}.
        """
        let userPrompt = """
        Article Title: \(article.title)
        Candidates (max \(Self.maxProperNounDetectionCandidates)):
        \(candidateLines)
        """

        let response = try await aiOrchestrator.executeDecisionModel(
            modelId: config.properNounDetectionMode.rawValue,
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            maxOutputTokens: 1024
        )

        let selectedLower = Set(Self.parseProperNounList(response.text).map { $0.lowercased() })
        let matched = candidates.filter { selectedLower.contains($0.lemma) }
        _ = try userDB.upsertProperNounDetectionCache(
            ArticleProperNounDetectionCache(
                articleId: articleId,
                decisionModel: config.properNounDetectionMode.rawValue,
                detected: matched,
                updatedAt: aiOrchestrator.currentDate,
                lang: article.lang
            )
        )
        return ArticleProperNounDetectionOutcome(
            detected: matched,
            fromCache: false,
            newlyInvalidProviders: response.newlyInvalidProviders
        )
    }

    static func parseProperNounList(_ raw: String) -> [String] {
        let jsonStr = extractJSONObjectString(from: raw)
        guard let data = jsonStr.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }
        if let arr = parsed as? [String] {
            return arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        if let dict = parsed as? [String: Any] {
            for key in ["proper_nouns", "properNouns", "terms", "items"] {
                if let arr = dict[key] as? [String] {
                    return arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                }
            }
        }
        return []
    }

    /// Collects AI-detected proper nouns into `單字庫 → 專有名詞` ONLY for the specified reached `focusIndex`.
    /// Unread sentences are never pre-collected, and ignored entries are respected.
    @discardableResult
    public func collectProperNounsOnFocusArrival(
        articleId: String,
        focusIndex: Int,
        now: Date? = nil
    ) throws -> [VocabEntry] {
        guard try userDB.fetchAISettingsConfig().properNounDetectionMode != .disabled else {
            return []
        }
        guard let detected = try userDB.fetchProperNounDetectionCache(articleId: articleId)?.detected,
              !detected.isEmpty else {
            return []
        }
        let timestamp = now ?? aiOrchestrator.currentDate
        var newlyCollected: [VocabEntry] = []

        for item in detected where item.unitIndices.contains(focusIndex) {
            if let general = try userDB.fetchVocabEntry(lemma: item.lemma, isProperNoun: false),
               general.entryKind == .ignored {
                continue
            }
            if try userDB.fetchVocabEntry(lemma: item.lemma, isProperNoun: true) != nil {
                continue
            }
            let entry = try markAsProperNoun(
                lemma: item.lemma,
                displayForm: item.term,
                note: "",
                origin: .article(articleId: articleId, focusIndex: focusIndex),
                now: timestamp
            )
            newlyCollected.append(entry)
        }
        return newlyCollected
    }

    /// Generates a concise Traditional Chinese domain explanation for a proper noun using the text AI priority queue
    /// and saves it to `proper_note`.
    public func generateProperNounExplanationWithAI(
        articleId: String,
        focusIndex: Int,
        lemma: String,
        displayForm: String
    ) async throws -> (entry: VocabEntry, newlyInvalidProviders: [AIProviderKind]) {
        let normalized = try requireNormalizedLemma(lemma)
        guard let article = try userDB.fetchArticle(id: articleId) else {
            throw ReadingCoreError.articleNotFound(articleId)
        }
        let units = article.focusUnits
        let safeIndex = min(max(focusIndex, 0), max(0, units.count - 1))
        let config = try userDB.fetchAISettingsConfig()

        let result = try await aiOrchestrator.executeTextTask(
            config: config,
            skipModelId: nil,
            maxOutputTokens: 240,
            expectJSON: false
        ) { model in
            let window = AIContextWindow.build(
                articleTitle: article.title,
                focusUnits: units,
                focusIndex: safeIndex,
                inputTokenLimit: model.inputTokenLimit
            )
            let systemPrompt = """
            You are a concise encyclopedia assistant for an English reading app.
            Write a clear, factual 1-to-2 sentence explanation of the proper noun in Traditional Chinese (繁體中文，台灣用語) relevant to the article's domain.
            Output ONLY the plain explanation text with no bullet points, no markdown, and no prefix.
            """
            let userPrompt = """
            Proper Noun: \(displayForm)
            \(window.formattedPromptBlock())
            """
            return (systemPrompt, userPrompt, window.estimatedTokens)
        }

        let explanation = Self.cleanSingleLineAIOutput(result.text)
        let saved = try updateProperNounNote(lemma: normalized, note: explanation, now: aiOrchestrator.currentDate)
        return (saved, result.newlyInvalidProviders)
    }

    // MARK: - On-Demand Dictionary AI Backfill (#64)

    public struct DictionaryBackfillOutcome: Equatable, Sendable {
        public let record: FallbackDictionaryRecord
        public let fromCache: Bool
        public let newlyInvalidProviders: [AIProviderKind]

        public init(
            record: FallbackDictionaryRecord,
            fromCache: Bool = false,
            newlyInvalidProviders: [AIProviderKind] = []
        ) {
            self.record = record
            self.fromCache = fromCache
            self.newlyInvalidProviders = newlyInvalidProviders
        }
    }

    /// Returns true if the term is missing from the offline reference dictionary OR lacks Traditional Chinese
    /// definitions AND does not yet have a current-version AI backfill record in `fallback_dictionary_cache`.
    public func needsOnDemandAIDictionaryBackfill(lemma: String) throws -> Bool {
        let normalized = WordTokenizer.normalizeSurfaceWord(lemma)
        guard !normalized.isEmpty else { return false }
        let refEntry = referenceDictionary?.entry(forLemma: normalized)
        let cached = try userDB.fetchFallbackEntry(lemma: normalized)
        let merged = mergeDictionaryEntry(reference: refEntry, fallback: cached)
        if let merged, !merged.hasMissingChineseDefinition {
            // Already has complete Traditional Chinese definitions (either from reference dict or cached fallback)
            if let cached, cached.isStaleFormat { return true }
            return false
        }
        return true
    }

    /// On-demand AI dictionary backfill triggered ONLY when a user explicitly opens a missing word/phrase
    /// or clicks into a missing POS-family / related word. Persists results to `fallback_dictionary_cache`.
    /// Never runs as a background batch scan.
    public func backfillDictionaryEntryWithAI(
        lemma: String,
        displayForm: String? = nil,
        contextSentence: String? = nil
    ) async throws -> DictionaryBackfillOutcome {
        let normalized = WordTokenizer.normalizeSurfaceWord(lemma)
        guard !normalized.isEmpty else {
            throw ReadingCoreError.invalidInput("Lemma cannot be empty.")
        }

        let existingRef = referenceDictionary?.entry(forLemma: normalized)
        if let existingCached = try userDB.fetchFallbackEntry(lemma: normalized),
           !existingCached.isStaleFormat,
           existingCached.source == .aiBackfill,
           !existingCached.definitions.isEmpty {
            return DictionaryBackfillOutcome(record: existingCached, fromCache: true)
        }

        if let existingRef, !existingRef.hasMissingChineseDefinition {
            let record = FallbackDictionaryRecord(
                lemma: existingRef.lemma,
                displayForm: displayForm ?? existingRef.lemma,
                primaryPos: existingRef.primaryPos,
                zhBrief: existingRef.zhBrief,
                definitions: existingRef.definitions,
                examples: existingRef.examples,
                source: existingRef.source
            )
            return DictionaryBackfillOutcome(record: record, fromCache: true)
        }

        let config = try userDB.fetchAISettingsConfig()
        let missingPOSHints: [String] = existingRef?.missingChineseDefinitions.map { def in
            let enPart = def.en.isEmpty ? "" : " (\(def.en))"
            return "\(def.pos)\(enPart)"
        } ?? []

        let result = try await aiOrchestrator.executeTextTask(
            config: config,
            skipModelId: nil,
            maxOutputTokens: 480,
            expectJSON: true
        ) { _ in
            let systemPrompt = """
            You are an English-to-Traditional-Chinese (Taiwan) lexicographer.
            Provide concise, accurate Traditional Chinese (繁體中文，台灣用語) dictionary definitions and 1 natural example sentence for the given English word or phrase.
            Every POS MUST be a single Traditional Chinese character: 名, 動, 形, 副, 代, 介, 連, 嘆, or 片.
            Respond strictly in JSON:
            {
              "primary_pos": "名",
              "definitions": [{"pos": "名", "zh": "繁中釋義", "en": "short English gloss"}],
              "examples": [{"en": "One concise English example sentence.", "zh": "對應繁體中文例句翻譯。"}]
            }
            """
            var lines = ["Term: \(displayForm ?? normalized) (lemma: \(normalized))"]
            if !missingPOSHints.isEmpty {
                lines.append("Missing POS slots to fill: \(missingPOSHints.joined(separator: "; "))")
            }
            if let ctx = contextSentence?.trimmingCharacters(in: .whitespacesAndNewlines), !ctx.isEmpty {
                lines.append("Example context: \(ctx)")
            }
            let userPrompt = lines.joined(separator: "\n")
            return (systemPrompt, userPrompt, max(64, userPrompt.count / 3 + 140))
        }

        let parsed = Self.parseDictionaryBackfillPayload(result.text, lemma: normalized, existingRef: existingRef)
        guard !parsed.definitions.isEmpty else {
            throw AIError.decodingError("AI 詞典補全未回傳有效釋義。")
        }

        let primaryPos = existingRef?.primaryPos.isEmpty == false
            ? existingRef!.primaryPos
            : (parsed.primaryPos.isEmpty ? (parsed.definitions.first?.pos ?? "名") : parsed.primaryPos)
        let firstZh = parsed.definitions.first(where: { !$0.zh.isEmpty })?.zh ?? ""
        let brief = firstZh.count > 40 ? String(firstZh.prefix(40)) + "…" : firstZh

        let saved = try saveFallbackLookup(
            lemma: normalized,
            displayForm: displayForm ?? normalized,
            primaryPos: primaryPos,
            zhBrief: brief,
            definitions: parsed.definitions,
            examples: parsed.examples,
            source: .aiBackfill,
            formatVersion: FallbackDictionaryRecord.currentFormatVersion,
            now: aiOrchestrator.currentDate
        )
        return DictionaryBackfillOutcome(
            record: saved,
            fromCache: false,
            newlyInvalidProviders: result.newlyInvalidProviders
        )
    }

    static func parseDictionaryBackfillPayload(
        _ raw: String,
        lemma: String,
        existingRef: DictionaryEntry?
    ) -> (primaryPos: String, definitions: [DictionaryDefinition], examples: [DictionaryExample]) {
        let jsonStr = extractJSONObjectString(from: raw)
        guard let data = jsonStr.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ("", [], [])
        }

        let fallbackPOS = lemma.contains(" ") ? "片" : (existingRef?.primaryPos.isEmpty == false ? existingRef!.primaryPos : "名")
        let rawDefs = obj["definitions"] as? [[String: Any]] ?? []
        let definitions: [DictionaryDefinition] = rawDefs.compactMap { item in
            let zh = SystemDictionaryParser.convertToTaiwanTraditional(
                ((item["zh"] as? String) ?? (item["def"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            )
            guard !zh.isEmpty else { return nil }
            let pos = SingleCharPOSNormalizer.normalize((item["pos"] as? String) ?? "", fallback: fallbackPOS)
            let en = ((item["en"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return DictionaryDefinition(pos: pos, zh: zh, en: en)
        }

        let rawExamples = obj["examples"] as? [[String: Any]] ?? []
        let examples: [DictionaryExample] = rawExamples.compactMap { item in
            let en = ((item["en"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !en.isEmpty else { return nil }
            let zh = SystemDictionaryParser.convertToTaiwanTraditional(
                ((item["zh"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            )
            return DictionaryExample(en: en, zh: zh)
        }

        let rawPrimary = (obj["primary_pos"] as? String) ?? (obj["primaryPos"] as? String) ?? definitions.first?.pos ?? fallbackPOS
        let primaryPos = SingleCharPOSNormalizer.normalize(rawPrimary, fallback: fallbackPOS)
        return (primaryPos, definitions, examples)
    }
}
