import Foundation

// MARK: - AI Settings, Multi-Provider Queue & Feature Orchestration (Phase 3-1: #60 ~ #64)

extension ReadingService {
    // MARK: - AI Settings & Key Isolation (#60)

    public func getAISettingsConfig() throws -> AISettingsConfig {
        var config = try userDB.fetchAISettingsConfig()
        if config.needsLegacyDecisionMigration {
            config.needsLegacyDecisionMigration = false
            config.schemaVersion = AISettingsConfig.currentSchemaVersion
            if config.properNounDetectionEnabled && config.decisionModels.isEmpty && !aiOrchestrator.keyStoreRequiresDeferredUnlock {
                if let googleKey = try? aiOrchestrator.apiKey(for: .google),
                   !googleKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    config.decisionModels = [
                        AIModelConfig(provider: .google, modelId: "gemini-decision-1", inputTokenLimit: 128_000)
                    ]
                }
            }
            try? userDB.saveAISettingsConfig(config, now: aiOrchestrator.currentDate)
        }
        return config
    }

    public func saveAISettingsConfig(_ config: AISettingsConfig, now: Date = Date()) throws {
        var persisted = config
        persisted.schemaVersion = AISettingsConfig.currentSchemaVersion
        persisted.needsLegacyDecisionMigration = false
        try userDB.saveAISettingsConfig(persisted, now: now)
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

    public func hasEligibleAIModel(in queue: AIModelQueueKind = .text) -> Bool {
        guard let config = try? getAISettingsConfig() else { return false }
        return aiOrchestrator.hasAnyEligibleModel(in: config, queue: queue)
    }

    public func hasEligibleAIModel(for feature: AIFeatureKind) -> Bool {
        guard let config = try? getAISettingsConfig() else { return false }
        guard config.isFeatureEffectiveEnabled(feature) else { return false }
        return aiOrchestrator.hasAnyEligibleModel(in: config, queue: feature.requiredQueue)
    }

    public func aiAvailabilityStatus(
        for feature: AIFeatureKind,
        estimatedTokens: Int = 0
    ) -> AIQueueAvailabilityStatus {
        guard let config = try? getAISettingsConfig(),
              config.isFeatureEffectiveEnabled(feature) else {
            return .unavailable
        }
        return aiOrchestrator.availabilityStatus(
            in: config,
            queue: feature.requiredQueue,
            estimatedTokens: estimatedTokens
        )
    }

    public func lastAIFailureSummary(for feature: AIFeatureKind) -> String? {
        aiOrchestrator.lastFailureSummary(in: feature.requiredQueue)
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

        let config = try getAISettingsConfig()
        guard config.isFeatureEffectiveEnabled(.translation) else {
            throw AIError.noAvailableModel(newlyInvalidProviders: [])
        }

        if !forceRefresh && skipModelId == nil,
           let cached = try userDB.fetchTranslation(articleId: articleId, focusIndex: focusIndex),
           cached.isAITranslation {
            return AISentenceTranslationOutcome(translation: cached)
        }

        let result = try await aiOrchestrator.executeTextTask(
            config: config,
            skipModelId: skipModelId,
            maxOutputTokens: 1024,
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

    struct ParsedContextualWordSense: Equatable, Sendable {
        let matchKind: ContextualSenseMatchKind
        let matchedDefinitionIndex: Int?
        let pos: String
        let senseZh: String
        let fallbackPhrase: ContextualFallbackPhrase?
    }

    /// Resolves the contextual meaning of a word or phrase against offline dictionary definitions
    /// (3-state matching: `exact_match`, `partial_nuance`, `new_sense`), caching per `(article_id, focus_index, lemma)`
    /// and supporting circular polling retry across enabled text models (`1 -> 2 -> 3 -> ... -> 1`).
    public func lookupContextualWordSenseWithAI(
        articleId: String,
        focusIndex: Int,
        surfaceForm: String,
        lemma: String,
        dictionaryDefinitions: [DictionaryDefinition]? = nil,
        isPhraseLookup: Bool? = nil,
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

        let config = try getAISettingsConfig()
        guard config.isFeatureEffectiveEnabled(.lookupAndBackfill) else {
            throw AIError.noAvailableModel(newlyInvalidProviders: [])
        }

        if !forceRefresh && skipModelId == nil,
           let cached = try userDB.fetchContextualWordSense(articleId: articleId, focusIndex: focusIndex, lemma: normalized) {
            return ContextualWordSenseOutcome(sense: cached)
        }

        let resolvedDefinitions: [DictionaryDefinition]
        if let dictionaryDefinitions {
            resolvedDefinitions = dictionaryDefinitions
        } else {
            let refEntry = referenceDictionary?.entry(forLemma: normalized)
            let fallbackEntry = try? userDB.fetchFallbackEntry(lemma: normalized)
            resolvedDefinitions = mergeDictionaryEntry(reference: refEntry, fallback: fallbackEntry)?.definitions ?? []
        }

        let isSingleWordMode = !(isPhraseLookup ?? (normalized.contains(where: \.isWhitespace) || PhraseNormalizer.isDiscontinuousPattern(normalized)))
        let numberedDefinitions: [String] = resolvedDefinitions.enumerated().compactMap { index, def in
            let zh = def.zh.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !zh.isEmpty else { return nil }
            let pos = SingleCharPOSNormalizer.normalize(def.pos, fallback: "名")
            return "[\(index)] \(pos)：\(zh)"
        }
        let definitionsText = numberedDefinitions.joined(separator: "\n")

        let result = try await aiOrchestrator.executeTextTask(
            config: config,
            skipModelId: skipModelId,
            maxOutputTokens: 1024,
            expectJSON: true
        ) { model in
            let window = AIContextWindow.build(
                articleTitle: article.title,
                focusUnits: units,
                focusIndex: focusIndex,
                inputTokenLimit: model.inputTokenLimit
            )
            var systemLines: [String] = [
                "You are an English-to-Traditional-Chinese (Taiwan) contextual dictionary assistant.",
                "Compare how the target word/phrase is used in the Target Sentence against the numbered Offline Dictionary Definitions (0-based index).",
                "Respond strictly in JSON using ONE of these three formats:",
                "1. Exact match (an offline definition already fits accurately): {\"match_type\":\"exact_match\",\"matched_index\":<0-based int>}",
                "2. Partial nuance (an offline definition is close, but context adds a specific nuance): {\"match_type\":\"partial_nuance\",\"matched_index\":<0-based int>,\"sense\":\"<concise Traditional Chinese nuance gloss, <=20 chars>\"}",
                "3. New sense (none of the offline definitions fit, or none are listed): {\"match_type\":\"new_sense\",\"pos\":\"<single Traditional Chinese char: 名/動/形/副/代/介/連/嘆/片>\",\"sense\":\"<concise Traditional Chinese gloss, <=25 chars>\"}",
                "Always use Traditional Chinese (繁體中文，台灣用語). Keep \"sense\" concise with no extra commentary."
            ]
            if isSingleWordMode {
                systemLines.append(
                    "OPTIONAL: ONLY if the target word is part of a genuine multi-word English phrase, phrasal verb, or idiom in the Target Sentence, include \"fallback_phrase\":{\"display\":\"<surface phrase in sentence>\",\"lemma\":\"<canonical lowercase phrase lemma using ... for discontinuous gaps>\"}. Otherwise omit \"fallback_phrase\"."
                )
            }
            let systemPrompt = systemLines.joined(separator: "\n")

            var userLines: [String] = [
                "Target Word: \(surfaceForm) (lemma: \(normalized))"
            ]
            if !numberedDefinitions.isEmpty {
                userLines.append("Offline Dictionary Definitions (0-based index):")
                userLines.append(contentsOf: numberedDefinitions)
            } else {
                userLines.append("Offline Dictionary Definitions: (none)")
            }
            userLines.append(window.formattedPromptBlock())
            let userPrompt = userLines.joined(separator: "\n")
            let estimatedTokens = window.estimatedTokens + max(0, definitionsText.count / 3)
            return (systemPrompt, userPrompt, estimatedTokens)
        }

        let parsed = Self.parseContextualWordSense(
            result.text,
            definitions: resolvedDefinitions,
            allowFallbackPhrase: isSingleWordMode
        )
        let saved = try userDB.upsertContextualWordSense(
            ContextualWordSense(
                articleId: articleId,
                focusIndex: focusIndex,
                lemma: normalized,
                pos: parsed.pos,
                senseZh: parsed.senseZh,
                provider: result.provider.rawValue,
                modelId: result.modelId,
                updatedAt: aiOrchestrator.currentDate,
                lang: article.lang,
                matchKind: parsed.matchKind,
                matchedDefinitionIndex: parsed.matchedDefinitionIndex,
                fallbackPhrase: parsed.fallbackPhrase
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

    static func parseContextualWordSense(
        _ raw: String,
        definitions: [DictionaryDefinition] = [],
        allowFallbackPhrase: Bool = false
    ) -> ParsedContextualWordSense {
        let jsonStr = extractJSONObjectString(from: raw)
        guard let data = jsonStr.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ParsedContextualWordSense(
                matchKind: .newSense,
                matchedDefinitionIndex: nil,
                pos: "名",
                senseZh: cleanSingleLineAIOutput(raw),
                fallbackPhrase: nil
            )
        }

        let fallbackPhrase = allowFallbackPhrase ? parseContextualFallbackPhrase(from: obj) : nil
        let rawType = ((obj["match_type"] as? String) ?? (obj["matchType"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let rawPos = (obj["pos"] as? String)
            ?? (obj["part_of_speech"] as? String)
            ?? (obj["partOfSpeech"] as? String)
            ?? ""
        let jsonPos = SingleCharPOSNormalizer.normalize(rawPos, fallback: "名")
        let rawSense = [
            obj["sense"] as? String,
            obj["nuance"] as? String,
            obj["nuance_zh"] as? String,
            obj["sense_zh"] as? String,
            obj["zh"] as? String,
            obj["meaning"] as? String
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .first(where: { !$0.isEmpty }) ?? ""
        let convertedSense = rawSense.isEmpty
            ? ""
            : SystemDictionaryParser.convertToTaiwanTraditional(rawSense)

        let rawIndexValue: Any? = obj["matched_index"]
            ?? obj["matchedIndex"]
            ?? obj["matched_def_index"]
            ?? obj["definition_index"]
            ?? obj["index"]
        let parsedIndex = parseJSONInt(rawIndexValue)

        func validDefinition(at index: Int?) -> (index: Int, pos: String, zh: String)? {
            guard let index, index >= 0, index < definitions.count else { return nil }
            let def = definitions[index]
            let zh = def.zh.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !zh.isEmpty else { return nil }
            let pos = SingleCharPOSNormalizer.normalize(def.pos, fallback: "名")
            return (index, pos, zh)
        }

        func firstValidDefinition() -> (index: Int, pos: String, zh: String)? {
            for (idx, def) in definitions.enumerated() {
                let zh = def.zh.trimmingCharacters(in: .whitespacesAndNewlines)
                if !zh.isEmpty {
                    return (idx, SingleCharPOSNormalizer.normalize(def.pos, fallback: "名"), zh)
                }
            }
            return nil
        }

        func degradedNewSense() -> ParsedContextualWordSense {
            if !convertedSense.isEmpty {
                return ParsedContextualWordSense(
                    matchKind: .newSense,
                    matchedDefinitionIndex: nil,
                    pos: jsonPos,
                    senseZh: convertedSense,
                    fallbackPhrase: fallbackPhrase
                )
            }
            if let firstDef = firstValidDefinition() {
                return ParsedContextualWordSense(
                    matchKind: .exactMatch,
                    matchedDefinitionIndex: firstDef.index,
                    pos: firstDef.pos,
                    senseZh: firstDef.zh,
                    fallbackPhrase: fallbackPhrase
                )
            }
            return ParsedContextualWordSense(
                matchKind: .newSense,
                matchedDefinitionIndex: nil,
                pos: "名",
                senseZh: cleanSingleLineAIOutput(raw),
                fallbackPhrase: fallbackPhrase
            )
        }

        switch rawType {
        case "exact_match", "exactmatch", "exact":
            if let matched = validDefinition(at: parsedIndex) {
                return ParsedContextualWordSense(
                    matchKind: .exactMatch,
                    matchedDefinitionIndex: matched.index,
                    pos: matched.pos,
                    senseZh: matched.zh,
                    fallbackPhrase: fallbackPhrase
                )
            }
            return degradedNewSense()

        case "partial_nuance", "partialnuance", "partial", "nuance":
            if let matched = validDefinition(at: parsedIndex) {
                let normalizedMatchedZh = SystemDictionaryParser.convertToTaiwanTraditional(matched.zh)
                if convertedSense.isEmpty || convertedSense == matched.zh || convertedSense == normalizedMatchedZh {
                    return ParsedContextualWordSense(
                        matchKind: .exactMatch,
                        matchedDefinitionIndex: matched.index,
                        pos: matched.pos,
                        senseZh: matched.zh,
                        fallbackPhrase: fallbackPhrase
                    )
                }
                return ParsedContextualWordSense(
                    matchKind: .partialNuance,
                    matchedDefinitionIndex: matched.index,
                    pos: matched.pos,
                    senseZh: convertedSense,
                    fallbackPhrase: fallbackPhrase
                )
            }
            return degradedNewSense()

        case "new_sense", "newsense", "new", "":
            return degradedNewSense()

        default:
            return degradedNewSense()
        }
    }

    private static func parseJSONInt(_ value: Any?) -> Int? {
        guard let value, !(value is NSNull) else { return nil }
        if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() { return nil }
            let d = num.doubleValue
            guard d.isFinite, d.rounded() == d else { return nil }
            return Int(d)
        }
        if let intVal = value as? Int {
            return intVal
        }
        if let str = value as? String {
            return Int(str.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    private static func parseContextualFallbackPhrase(from obj: [String: Any]) -> ContextualFallbackPhrase? {
        let candidateValue: Any? = [
            obj["fallback_phrase"],
            obj["fallbackPhrase"],
            obj["detected_phrase"],
            obj["phrase_hint"]
        ].compactMap { value -> Any? in
            guard let value, !(value is NSNull) else { return nil }
            return value
        }.first

        guard let candidateValue else { return nil }

        let rawDisplay: String
        let rawLemma: String
        if let dict = candidateValue as? [String: Any] {
            let display = [
                dict["display"] as? String,
                dict["display_form"] as? String,
                dict["displayForm"] as? String,
                dict["surface"] as? String,
                dict["text"] as? String
            ]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? ""

            let lemma = [
                dict["lemma"] as? String,
                dict["phrase"] as? String,
                dict["canonical"] as? String
            ]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? ""

            guard !display.isEmpty || !lemma.isEmpty else { return nil }
            rawDisplay = display.isEmpty ? lemma : display
            rawLemma = lemma.isEmpty ? display : lemma
        } else if let str = candidateValue as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            rawDisplay = trimmed
            rawLemma = trimmed
        } else {
            return nil
        }

        let phrase = ContextualFallbackPhrase(displayForm: rawDisplay, lemma: rawLemma)
        let normalized = phrase.lemma
        let isMultiWord = normalized.contains(" ") || PhraseNormalizer.isDiscontinuousPattern(normalized)
        let wordParts = normalized.split(separator: " ").filter { $0 != "..." }
        let hasASCIILetter = normalized.unicodeScalars.contains { scalar in
            (scalar.value >= 65 && scalar.value <= 90) || (scalar.value >= 97 && scalar.value <= 122)
        }
        guard isMultiWord, wordParts.count >= 2, hasASCIILetter else {
            return nil
        }
        return phrase
    }

    // MARK: - AI Proper Noun Detection & Focus-Arrival Auto-Collection (#63, #87)

    public static let maxProperNounDetectionCandidates: Int = 2_000
    public static let properNounDecisionBatchSize: Int = 80
    public static let maxProperNounDecisionConcurrency: Int = 3
    public static let properNounDecisionProbabilityThreshold: Double = 0.5

    enum ProperNounParseResult: Equatable, Sendable {
        case valid([String])
        case invalidFormat
    }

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
        let detectionEnabled = (try? getAISettingsConfig().isFeatureEffectiveEnabled(.properNounDetection)) ?? false
        let detected = detectionEnabled
            ? ((try? userDB.fetchProperNounDetectionCache(articleId: articleId)?.detected) ?? [])
            : []
        return try highlightStylesByUnit(
            forTokenGroups: tokenGroups,
            showExtendedHighlights: showExtendedHighlights,
            detectedProperNouns: detected
        )
    }

    /// Returns cached AI-detected multi-word proper noun lemmas for a given focus unit (empty when disabled or locked).
    public func activeDetectedMultiWordProperNouns(articleId: String, focusIndex: Int) -> Set<String> {
        guard (try? getAISettingsConfig().isFeatureEffectiveEnabled(.properNounDetection)) == true,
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
        "which", "whom", "whose", "is", "are", "was", "were", "be", "been", "being",
        "have", "has", "had", "do", "does", "did", "will", "would", "shall", "should",
        "can", "could", "may", "might", "must", "into", "onto", "over", "under", "about",
        "many", "some", "most", "all", "each", "every", "after", "before", "during", "with",
        "without", "by", "from", "to", "of", "and", "or", "but", "yet", "so", "not", "no",
        "yes", "one", "two", "three", "first", "second", "third", "new", "old", "big", "small",
        "now", "then", "today", "yesterday", "tomorrow", "still", "just", "only", "also", "very",
        "engineers", "researchers", "scientists", "analysts", "teams", "users", "developers",
        "companies", "people", "models", "systems", "run", "scale"
    ]

    /// Local rule-based pre-filter extracting candidate domain proper nouns (capitalized, acronyms,
    /// camelCase, multi-word phrases, and pure-lowercase OOV technical terms not in the reference dictionary).
    /// Prioritizes capitalized/camelCase/versioned phrases over lowercase OOV, capped at `maxCandidates` (2,000).
    public func extractProperNounCandidates(
        for article: Article,
        maxCandidates: Int = ReadingService.maxProperNounDetectionCandidates
    ) -> [DetectedProperNoun] {
        struct Acc {
            var display: String
            var unitIndices: Set<Int>
            var isPrimary: Bool
        }
        var accByLemma: [String: Acc] = [:]
        var primaryOrdered: [String] = []
        var secondaryOrdered: [String] = []

        func record(term: String, unitIndex: Int, isPrimary: Bool) {
            let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
            let lemma = trimmed.lowercased()
            guard !lemma.isEmpty, lemma.count >= 2 else { return }
            guard !Self.properNounStopwords.contains(lemma) else { return }
            if var existing = accByLemma[lemma] {
                existing.unitIndices.insert(unitIndex)
                if isPrimary && !existing.isPrimary {
                    existing.isPrimary = true
                    existing.display = trimmed
                    primaryOrdered.append(lemma)
                }
                accByLemma[lemma] = existing
            } else {
                if isPrimary {
                    primaryOrdered.append(lemma)
                } else {
                    secondaryOrdered.append(lemma)
                }
                accByLemma[lemma] = Acc(display: trimmed, unitIndices: [unitIndex], isPrimary: isPrimary)
            }
        }

        // Track pure-lowercase tokens for batched OOV resolution when a reference dictionary is available.
        var lowercaseOccurrences: [(base: String, unitIndex: Int)] = []
        var uniqueLowercaseBases: Set<String> = []
        var uniqueHyphenSegments: Set<String> = []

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
                    var lastTokenPos = wordPositions[idx]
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
                            lastTokenPos = nextPos
                            scan += 1
                        } else {
                            break
                        }
                    }

                    // Trailing version number attachment (#89): e.g. "Gemini Decision 1", "Llama 3", "Claude 3.5".
                    // Strictly attaches forward only across pure spaces (truncates at punctuation like "," / ":" / ".")
                    // and never emits number-leading pairs like "1 that".
                    if lastTokenPos + 2 < tokens.count {
                        let sepTok = tokens[lastTokenPos + 1]
                        let numTok = tokens[lastTokenPos + 2]
                        if !sepTok.text.isEmpty,
                           sepTok.text.allSatisfy({ $0 == " " }),
                           numTok.isNumeric,
                           Self.isPlausibleTrailingVersionNumber(numTok.text) {
                            phraseWords.append(numTok.text)
                        }
                    }

                    if phraseWords.count >= 2 {
                        let phrase = phraseWords.joined(separator: " ")
                        record(term: phrase, unitIndex: unit.index, isPrimary: true)
                        // Also record strong individual non-stopword alphabetic tokens inside titles/phrases
                        for word in phraseWords where Self.isStrongSingleProperCandidate(word) {
                            record(term: word, unitIndex: unit.index, isPrimary: true)
                        }
                        idx = scan
                        continue
                    } else {
                        record(term: tok.text, unitIndex: unit.index, isPrimary: true)
                    }
                } else if referenceDictionary != nil, let lowerBase = Self.extractLowercaseOOVProbe(tok.text) {
                    lowercaseOccurrences.append((base: lowerBase, unitIndex: unit.index))
                    uniqueLowercaseBases.insert(lowerBase)
                    if lowerBase.contains("-") {
                        for seg in lowerBase.split(separator: "-") where !seg.isEmpty {
                            uniqueHyphenSegments.insert(String(seg))
                        }
                    }
                }
                idx += 1
            }
        }

        // Batch-check pure-lowercase tokens against the built-in reference dictionary to pick ONLY OOV terms.
        if let refDict = referenceDictionary, !uniqueLowercaseBases.isEmpty {
            let probeList = Array(uniqueLowercaseBases.union(uniqueHyphenSegments))
            let resolvedMap = refDict.resolveSurfaceForms(probeList)
            var lemmasToVerify: Set<String> = Set(probeList)
            for (_, resolved) in resolvedMap where !resolved.lemma.isEmpty {
                lemmasToVerify.insert(resolved.lemma.lowercased())
            }
            let knownEntries = refDict.containsEntries(forLemmas: Array(lemmasToVerify))

            func isKnown(_ word: String) -> Bool {
                if Self.properNounStopwords.contains(word) { return true }
                if knownEntries.contains(word) { return true }
                if let resolved = resolvedMap[word]?.lemma.lowercased(), knownEntries.contains(resolved) {
                    return true
                }
                return false
            }

            var oovBases: Set<String> = []
            for base in uniqueLowercaseBases {
                if isKnown(base) { continue }
                if base.contains("-") {
                    let parts = base.split(separator: "-").map(String.init).filter { !$0.isEmpty }
                    if !parts.isEmpty && parts.allSatisfy({ isKnown($0) }) {
                        continue
                    }
                }
                oovBases.insert(base)
            }

            for occ in lowercaseOccurrences where oovBases.contains(occ.base) {
                record(term: occ.base, unitIndex: occ.unitIndex, isPrimary: false)
            }
        }

        // Merge with strict priority: primary (capitalized / camelCase / versioned) first, lowercase OOV second.
        var finalLemmas: [String] = []
        finalLemmas.reserveCapacity(min(maxCandidates, accByLemma.count))
        var emitted: Set<String> = []

        for lemma in primaryOrdered {
            guard finalLemmas.count < maxCandidates else { break }
            if emitted.insert(lemma).inserted {
                finalLemmas.append(lemma)
            }
        }
        for lemma in secondaryOrdered {
            guard finalLemmas.count < maxCandidates else { break }
            if emitted.insert(lemma).inserted {
                finalLemmas.append(lemma)
            }
        }

        return finalLemmas.compactMap { lemma in
            guard let acc = accByLemma[lemma] else { return nil }
            return DetectedProperNoun(term: acc.display, lemma: lemma, unitIndices: Array(acc.unitIndices))
        }
    }

    private static func extractLowercaseOOVProbe(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return nil }
        // Must have no uppercase letters (capitalized/mixed-case words are already handled by primary path).
        guard !trimmed.contains(where: { $0.isUppercase }) else { return nil }
        let normalized = WordTokenizer.normalizeSurfaceWord(trimmed)
        let base: String
        if normalized.hasSuffix("'s"), normalized.count > 3 {
            base = String(normalized.dropLast(2))
        } else if normalized.contains("'") {
            return nil
        } else {
            base = normalized
        }
        guard base.count >= 2,
              !properNounStopwords.contains(base),
              WordTokenizer.containsASCIILetter(base) else {
            return nil
        }
        return base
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
        let hasDigit = trimmed.utf8.contains { $0 >= 48 && $0 <= 57 }

        if allUpper || hasInternalUpper || hasDigit { return true }
        if !startsUpper { return false }
        // Sentence-initial words are only kept if not in stopwords (and for title words, stopwords already filtered).
        if isSentenceInitial && !isTitle {
            return trimmed.count >= 4
        }
        return true
    }

    private static func isPlausibleTrailingVersionNumber(_ raw: String) -> Bool {
        guard !raw.isEmpty, raw.count <= 8 else { return false }
        let dotCount = raw.filter { $0 == "." }.count
        guard dotCount <= 2 else { return false }
        return raw.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || $0 == 46 }
    }

    private static func isStrongSingleProperCandidate(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        guard raw.count >= 2, !properNounStopwords.contains(lower) else { return false }
        let letters = raw.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard !letters.isEmpty else { return false }
        let hasInternalUpper = letters.dropFirst().contains { CharacterSet.uppercaseLetters.contains($0) }
        let allUpper = letters.count >= 2 && letters.allSatisfy { CharacterSet.uppercaseLetters.contains($0) }
        let hasDigit = raw.utf8.contains { $0 >= 48 && $0 <= 57 }
        return allUpper || hasInternalUpper || hasDigit || raw.count >= 6
    }

    /// Runs batched concurrent decision-queue calls (80 candidates/batch, max 3 concurrent, capped at 2,000)
    /// strictly using `decisionModels` (never falling back to `textModels`), and caches results with `cache_version = "3-3"`
    /// only when candidates are empty or at least one batch succeeds.
    public func detectArticleProperNounsIfNeeded(articleId: String) async throws -> ArticleProperNounDetectionOutcome {
        let config = try getAISettingsConfig()
        guard config.properNounDetectionEnabled else {
            return ArticleProperNounDetectionOutcome(detected: [], fromCache: false, wasDisabled: true)
        }
        guard !config.isFeatureLocked(.properNounDetection) else {
            return ArticleProperNounDetectionOutcome(detected: [], fromCache: false, wasDisabled: false)
        }

        if let cached = try userDB.fetchProperNounDetectionCache(articleId: articleId),
           AICacheVersion.isUpToDate(cached.cacheVersion, target: AICacheVersion.properNounTarget) {
            return ArticleProperNounDetectionOutcome(detected: cached.detected, fromCache: true)
        }

        guard let article = try userDB.fetchArticle(id: articleId) else {
            throw ReadingCoreError.articleNotFound(articleId)
        }

        let candidates = extractProperNounCandidates(for: article, maxCandidates: Self.maxProperNounDetectionCandidates)
        let primaryDecisionModelId = config.decisionModels.first(where: \.isEnabled)?.modelId ?? ""
        guard !candidates.isEmpty else {
            _ = try userDB.upsertProperNounDetectionCache(
                ArticleProperNounDetectionCache(
                    articleId: articleId,
                    decisionModel: primaryDecisionModelId,
                    detected: [],
                    cacheVersion: AICacheVersion.properNounTarget,
                    updatedAt: aiOrchestrator.currentDate,
                    lang: article.lang
                )
            )
            return ArticleProperNounDetectionOutcome(detected: [], fromCache: false)
        }

        // Pre-verify credentials once up front so key-read errors or invalid auth never storm across concurrent batches.
        try await aiOrchestrator.ensureDecisionQueueCredentialsReadyAsync(in: config)

        let batchSize = max(1, Self.properNounDecisionBatchSize)
        var batches: [[DetectedProperNoun]] = []
        batches.reserveCapacity((candidates.count + batchSize - 1) / batchSize)
        var start = 0
        while start < candidates.count {
            let end = min(candidates.count, start + batchSize)
            batches.append(Array(candidates[start..<end]))
            start = end
        }

        let systemPrompt = """
        You are a domain proper-noun classifier for an English reading assistant.
        Given an article title and a batch of candidate terms, select ONLY genuine domain proper nouns:
        - Classify brands, frameworks, protocols, libraries, databases, developer tools, AI models, products, organizations, and institutions as proper nouns regardless of capitalization (including lowercase technical proper nouns like "kubernetes", "nginx", "sqlite", "pytorch", and versioned names like "GPT-4o", "Web3", "Gemini Decision 1", "Llama 3").
        - Ignore and exclude pure code variables, function or method names, file paths, ordinary person names, generic words, sentence-start common words, and noise.
        Respond strictly in JSON: {"proper_nouns": ["Term1", "Term2"]}. If none match, return {"proper_nouns": []}.
        """

        enum BatchOutcome: Sendable {
            case success(selected: [String], modelId: String, newlyInvalid: [AIProviderKind])
            case failure(error: any Error, newlyInvalid: [AIProviderKind], shouldAbortAll: Bool)
            case cancelled
        }

        let orchestrator = self.aiOrchestrator
        let articleTitle = article.title
        let focusUnitTextsByIndex: [Int: String] = Dictionary(
            uniqueKeysWithValues: article.focusUnits.map { ($0.index, $0.text) }
        )
        let maxConcurrency = max(1, min(Self.maxProperNounDecisionConcurrency, batches.count))

        var selectedLower: Set<String> = []
        var succeededBatches = 0
        var lastUsedModelId = primaryDecisionModelId
        var newlyInvalidProviders: [AIProviderKind] = []
        var lastError: (any Error)? = nil
        var abortError: (any Error)? = nil
        var abortedDueToAuthOrKey = false

        await withTaskGroup(of: BatchOutcome.self) { group in
            var nextBatchIndex = 0

            func enqueueNext() {
                guard !abortedDueToAuthOrKey, nextBatchIndex < batches.count else { return }
                let batch = batches[nextBatchIndex]
                nextBatchIndex += 1
                let candidateTerms = batch.map(\.term)
                let candidateLines = batch.enumerated().map { "\($0.offset + 1). \($0.element.term)" }.joined(separator: "\n")
                let userPrompt = """
                Article Title: \(articleTitle)
                Candidates (\(batch.count)):
                \(candidateLines)
                """
                let jsonEstimatedTokens = max(64, (systemPrompt.count + userPrompt.count) / 3)

                // Build compact shared article context for Google Decisions API (title + unique sentences containing batch candidates)
                let relevantUnitIndices = Array(Set(batch.flatMap(\.unitIndices))).sorted()
                var contextLines: [String] = ["Article Title: \(articleTitle)"]
                var charCount = articleTitle.count + 20
                let maxSharedInputChars = 48_000
                for unitIdx in relevantUnitIndices {
                    guard let text = focusUnitTextsByIndex[unitIdx], !text.isEmpty else { continue }
                    if charCount + text.count + 2 > maxSharedInputChars { break }
                    contextLines.append(text)
                    charCount += text.count + 1
                }
                let sharedDecisionInput = contextLines.joined(separator: "\n")
                let nativeQuestions: [GoogleDecisionNoulQuestion] = batch.enumerated().map { offset, candidate in
                    GoogleDecisionNoulQuestion(
                        id: "c\(offset)",
                        instructions: """
                        In this article, is "\(candidate.term)" a genuine domain proper noun (brand, framework, protocol, library, database, developer tool, AI model, product, organization, institution, or versioned product/model name, regardless of capitalization), rather than a generic word, code variable, function name, file path, or ordinary person name?
                        """
                    )
                }
                let nativeEstimatedTokens = max(64, (sharedDecisionInput.count + nativeQuestions.count * 120) / 3)

                group.addTask {
                    do {
                        try Task.checkCancellation()
                        let response = try await orchestrator.executeDecisionClassificationTask(
                            config: config,
                            candidateTerms: candidateTerms,
                            probabilityThreshold: Self.properNounDecisionProbabilityThreshold,
                            invalidFormatMessage: "專有名詞決策模型回傳格式無效。",
                            nativeDecisionBuilder: { _ in
                                (sharedDecisionInput, nativeQuestions, nativeEstimatedTokens)
                            },
                            jsonPromptBuilder: { _ in
                                (systemPrompt, userPrompt, jsonEstimatedTokens)
                            },
                            jsonParser: { rawText in
                                switch Self.parseProperNounListResult(rawText) {
                                case .valid(let terms): return terms
                                case .invalidFormat: return nil
                                }
                            }
                        )
                        return .success(
                            selected: response.selectedTerms,
                            modelId: response.modelId,
                            newlyInvalid: response.newlyInvalidProviders
                        )
                    } catch is CancellationError {
                        return .cancelled
                    } catch let error as AIError {
                        switch error {
                        case .noAvailableModel(let invalid):
                            return .failure(error: error, newlyInvalid: invalid, shouldAbortAll: true)
                        case .invalidAPIKey(let provider, _):
                            return .failure(error: error, newlyInvalid: [provider], shouldAbortAll: true)
                        case .missingAPIKey:
                            return .failure(error: error, newlyInvalid: [], shouldAbortAll: true)
                        default:
                            return .failure(error: error, newlyInvalid: [], shouldAbortAll: false)
                        }
                    } catch {
                        // Non-AIError (e.g. Keychain / credential store read failure) aborts remaining batches immediately.
                        return .failure(error: error, newlyInvalid: [], shouldAbortAll: true)
                    }
                }
            }

            for _ in 0..<maxConcurrency {
                enqueueNext()
            }

            while let outcome = await group.next() {
                switch outcome {
                case .success(let terms, let usedModelId, let invalid):
                    succeededBatches += 1
                    lastUsedModelId = usedModelId
                    for term in terms {
                        selectedLower.insert(term.lowercased())
                    }
                    for provider in invalid where !newlyInvalidProviders.contains(provider) {
                        newlyInvalidProviders.append(provider)
                    }
                    enqueueNext()
                case .failure(let error, let invalid, let shouldAbortAll):
                    lastError = error
                    for provider in invalid where !newlyInvalidProviders.contains(provider) {
                        newlyInvalidProviders.append(provider)
                    }
                    if shouldAbortAll {
                        abortedDueToAuthOrKey = true
                        if abortError == nil { abortError = error }
                        group.cancelAll()
                    } else {
                        enqueueNext()
                    }
                case .cancelled:
                    break
                }
            }
        }

        // Cache poisoning guard: if every batch failed, NEVER write an empty "3-3" record.
        guard succeededBatches > 0 else {
            if !newlyInvalidProviders.isEmpty {
                throw AIError.noAvailableModel(newlyInvalidProviders: newlyInvalidProviders)
            }
            if let abortError {
                throw abortError
            }
            throw lastError ?? AIError.decodingError("專有名詞決策模型所有批次皆失敗。")
        }

        let matched = candidates.filter { selectedLower.contains($0.lemma) }
        _ = try userDB.upsertProperNounDetectionCache(
            ArticleProperNounDetectionCache(
                articleId: articleId,
                decisionModel: lastUsedModelId,
                detected: matched,
                cacheVersion: AICacheVersion.properNounTarget,
                updatedAt: aiOrchestrator.currentDate,
                lang: article.lang
            )
        )
        return ArticleProperNounDetectionOutcome(
            detected: matched,
            fromCache: false,
            newlyInvalidProviders: newlyInvalidProviders
        )
    }

    static func parseProperNounList(_ raw: String) -> [String] {
        switch parseProperNounListResult(raw) {
        case .valid(let items):
            return items
        case .invalidFormat:
            return []
        }
    }

    static func parseProperNounListResult(_ raw: String) -> ProperNounParseResult {
        func extractStrings(_ rawArr: [Any]) -> ProperNounParseResult {
            if rawArr.isEmpty { return .valid([]) }
            guard let strArr = rawArr as? [String] else { return .invalidFormat }
            return .valid(strArr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
        }
        let jsonStr = extractJSONObjectString(from: raw)
        guard let data = jsonStr.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) else {
            return .invalidFormat
        }
        if let arr = parsed as? [Any] {
            return extractStrings(arr)
        }
        if let dict = parsed as? [String: Any] {
            for key in ["proper_nouns", "properNouns", "terms", "items"] {
                if let rawArr = dict[key] as? [Any] {
                    return extractStrings(rawArr)
                }
            }
        }
        return .invalidFormat
    }

    /// Collects AI-detected proper nouns into `單字庫 → 專有名詞` ONLY for the specified reached `focusIndex`.
    /// Unread sentences are never pre-collected, and ignored entries are respected.
    @discardableResult
    public func collectProperNounsOnFocusArrival(
        articleId: String,
        focusIndex: Int,
        now: Date? = nil
    ) throws -> [VocabEntry] {
        guard try getAISettingsConfig().isFeatureEffectiveEnabled(.properNounDetection) else {
            return []
        }
        guard let detected = try userDB.fetchProperNounDetectionCache(articleId: articleId)?.detected,
              !detected.isEmpty else {
            return []
        }
        let timestamp = now ?? aiOrchestrator.currentDate
        var newlyCollected: [VocabEntry] = []

        for item in detected where item.unitIndices.contains(focusIndex) {
            if let general = try userDB.fetchVocabEntry(lemma: item.lemma, isProperNoun: false) {
                if general.entryKind == .ignored {
                    continue
                }
                // Never override a user's manually saved general word with a lowercase AI-detected proper noun (#88).
                if !isProperNounSurfaceCasing(item.term) {
                    continue
                }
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
        let config = try getAISettingsConfig()
        guard config.isFeatureEffectiveEnabled(.lookupAndBackfill) else {
            throw AIError.noAvailableModel(newlyInvalidProviders: [])
        }

        let result = try await aiOrchestrator.executeTextTask(
            config: config,
            skipModelId: nil,
            maxOutputTokens: 1024,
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

        let config = try getAISettingsConfig()
        guard config.isFeatureEffectiveEnabled(.lookupAndBackfill) else {
            throw AIError.noAvailableModel(newlyInvalidProviders: [])
        }
        let missingPOSHints: [String] = existingRef?.missingChineseDefinitions.map { def in
            let enPart = def.en.isEmpty ? "" : " (\(def.en))"
            return "\(def.pos)\(enPart)"
        } ?? []

        let result = try await aiOrchestrator.executeTextTask(
            config: config,
            skipModelId: nil,
            maxOutputTokens: 1024,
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
