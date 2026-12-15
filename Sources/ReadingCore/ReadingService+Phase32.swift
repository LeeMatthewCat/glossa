import Foundation

// MARK: - Phase 3-2: Lazy Chunked Phrase Scanning, Tap Arbitration & Coreference Resolution (#66 ~ #68)

final class PhraseScanFailureStore: @unchecked Sendable {
    struct Record {
        let range: ClosedRange<Int>
        let lastFailedModelId: String?
        let nextRetryAt: Date?
        let isAbandoned: Bool
    }

    private let lock = NSLock()
    private var recordsByArticle: [String: [Record]] = [:]
    private var _retryCooldownSeconds: TimeInterval

    init(retryCooldownSeconds: TimeInterval = 30) {
        self._retryCooldownSeconds = max(0, retryCooldownSeconds)
    }

    var retryCooldownSeconds: TimeInterval {
        get { lock.withLock { _retryCooldownSeconds } }
        set { lock.withLock { _retryCooldownSeconds = max(0, newValue) } }
    }

    func record(for articleId: String, covering focusIndex: Int) -> Record? {
        lock.withLock {
            recordsByArticle[articleId]?.first(where: { $0.range.contains(focusIndex) })
        }
    }

    func save(_ record: Record, for articleId: String) {
        lock.withLock {
            var list = recordsByArticle[articleId] ?? []
            list.removeAll { $0.range.overlaps(record.range) }
            list.append(record)
            recordsByArticle[articleId] = list
        }
    }

    func clear(for articleId: String, overlapping range: ClosedRange<Int>) {
        lock.withLock {
            guard var list = recordsByArticle[articleId] else { return }
            list.removeAll { $0.range.overlaps(range) }
            if list.isEmpty {
                recordsByArticle.removeValue(forKey: articleId)
            } else {
                recordsByArticle[articleId] = list
            }
        }
    }

    func removeAll(for articleId: String) {
        _ = lock.withLock { recordsByArticle.removeValue(forKey: articleId) }
    }
}

extension ReadingService {
    public enum PhraseScanFailureStage: Equatable, Sendable {
        case none
        case deferredRetryPending
        case abandoned
    }

    public struct ArticlePhraseScanOutcome: Equatable, Sendable {
        public let phrases: [DetectedPhrase]
        public let fromCache: Bool
        public let wasDisabled: Bool
        public let newlyInvalidProviders: [AIProviderKind]
        public let failureStage: PhraseScanFailureStage
        public let userNotice: String?

        public init(
            phrases: [DetectedPhrase],
            fromCache: Bool = false,
            wasDisabled: Bool = false,
            newlyInvalidProviders: [AIProviderKind] = [],
            failureStage: PhraseScanFailureStage = .none,
            userNotice: String? = nil
        ) {
            self.phrases = phrases
            self.fromCache = fromCache
            self.wasDisabled = wasDisabled
            self.newlyInvalidProviders = newlyInvalidProviders
            self.failureStage = failureStage
            self.userNotice = userNotice
        }
    }

    enum PhraseScanParseResult: Equatable, Sendable {
        case valid([DetectedPhrase])
        case invalidFormat
    }

    /// Dynamically chooses how many focus units to scan per batch based on the model's `inputTokenLimit`.
    public static func phraseScanChunkSize(for inputTokenLimit: Int?) -> Int {
        guard let limit = inputTokenLimit, limit > 0 else { return 24 }
        if limit <= 2_048 { return 4 }
        if limit <= 4_096 { return 8 }
        if limit <= 8_192 { return 12 }
        if limit <= 16_384 { return 16 }
        if limit <= 32_768 { return 24 }
        return 30
    }

    public func cachedPhrases(articleId: String, focusIndex: Int? = nil) throws -> [DetectedPhrase] {
        let chunks = try userDB.fetchPhraseScanChunks(articleId: articleId)
        var seenIds: Set<String> = []
        var result: [DetectedPhrase] = []
        for chunk in chunks {
            for phrase in chunk.phrases {
                if let focusIndex, phrase.focusIndex != focusIndex { continue }
                if seenIds.insert(phrase.id).inserted {
                    result.append(phrase)
                }
            }
        }
        return result
    }

    /// Lazily scans only the uncached chunk covering `focusIndex` using the primary text AI priority queue
    /// (lowest thinking level, automatic 429 fallback). Never batch-backfills dictionary definitions.
    /// Malformed JSON is never written to SQLite and follows a 3-stage retry flow with plain Chinese notices.
    public func scanPhrasesForProgressIfNeeded(
        articleId: String,
        focusIndex: Int
    ) async throws -> ArticlePhraseScanOutcome {
        let config = try getAISettingsConfig()
        guard config.phraseDetectionEnabled else {
            return ArticlePhraseScanOutcome(phrases: [], fromCache: false, wasDisabled: true)
        }
        guard !config.isFeatureLocked(.phraseDetection) else {
            return ArticlePhraseScanOutcome(phrases: [], fromCache: false, wasDisabled: false)
        }

        guard let article = try userDB.fetchArticle(id: articleId) else {
            throw ReadingCoreError.articleNotFound(articleId)
        }
        guard focusIndex >= 0 && focusIndex < article.focusUnits.count else {
            throw ReadingCoreError.invalidFocusIndex(focusIndex)
        }

        if let cachedChunk = try userDB.fetchPhraseScanChunk(articleId: articleId, coveringFocusIndex: focusIndex),
           AICacheVersion.isUpToDate(cachedChunk.cacheVersion, target: AICacheVersion.phraseTarget) {
            return ArticlePhraseScanOutcome(phrases: cachedChunk.phrases, fromCache: true)
        }

        let priorFailure = phraseFailureStore.record(for: articleId, covering: focusIndex)
        if let priorFailure {
            if priorFailure.isAbandoned {
                return ArticlePhraseScanOutcome(phrases: [], failureStage: .abandoned)
            }
            if let retryAt = priorFailure.nextRetryAt, aiOrchestrator.currentDate < retryAt {
                return ArticlePhraseScanOutcome(phrases: [], failureStage: .deferredRetryPending)
            }
        }

        guard aiOrchestrator.firstEligibleModel(in: config) != nil else {
            return ArticlePhraseScanOutcome(phrases: [])
        }

        let existingChunks = try userDB.fetchPhraseScanChunks(articleId: articleId)
            .filter { AICacheVersion.isUpToDate($0.cacheVersion, target: AICacheVersion.phraseTarget) }

        do {
            if let priorFailure {
                return try await runDeferredPhraseScanRetry(
                    article: article,
                    focusIndex: focusIndex,
                    config: config,
                    existingChunks: existingChunks,
                    priorFailure: priorFailure
                )
            }
            return try await runInitialPhraseScan(
                article: article,
                focusIndex: focusIndex,
                config: config,
                existingChunks: existingChunks
            )
        } catch let error as AIError {
            if case .noAvailableModel(let invalid) = error {
                return ArticlePhraseScanOutcome(phrases: [], newlyInvalidProviders: invalid)
            }
            throw error
        }
    }

    private struct PhraseScanAttemptOutcome {
        let response: AITextGenerationResponse
        let range: ClosedRange<Int>
        let parseResult: PhraseScanParseResult
        let accumulatedInvalid: [AIProviderKind]
    }

    private func runInitialPhraseScan(
        article: Article,
        focusIndex: Int,
        config: AISettingsConfig,
        existingChunks: [ArticlePhraseScanChunk]
    ) async throws -> ArticlePhraseScanOutcome {
        let first = try await executePhraseScanAttempt(
            article: article,
            focusIndex: focusIndex,
            config: config,
            existingChunks: existingChunks,
            preferSkipModelId: nil
        )
        if case .valid(let parsed) = first.parseResult {
            return try persistPhraseScanChunk(
                article: article,
                phrases: parsed,
                range: first.range,
                response: first.response,
                invalidProviders: first.accumulatedInvalid
            )
        }

        // Stage 2: First attempt returned malformed JSON -> immediately retry once,
        // preferring a fallback model if available, otherwise retrying with the same model.
        let secondResult: PhraseScanAttemptOutcome?
        var secondInvalid: [AIProviderKind] = []
        do {
            secondResult = try await executePhraseScanAttempt(
                article: article,
                focusIndex: focusIndex,
                config: config,
                existingChunks: existingChunks,
                preferSkipModelId: first.response.modelId
            )
        } catch AIError.noAvailableModel(let invalid) {
            secondInvalid = invalid
            secondResult = nil
        }

        let mergedInvalid = Self.mergeInvalidProviders(
            first.accumulatedInvalid,
            secondResult?.accumulatedInvalid ?? secondInvalid
        )

        if let second = secondResult, case .valid(let parsed) = second.parseResult {
            return try persistPhraseScanChunk(
                article: article,
                phrases: parsed,
                range: second.range,
                response: second.response,
                invalidProviders: mergedInvalid
            )
        }

        let failedRange = secondResult?.range ?? first.range
        let lastModelId = secondResult?.response.modelId ?? first.response.modelId
        let retryAt = aiOrchestrator.currentDate.addingTimeInterval(phraseFailureStore.retryCooldownSeconds)
        phraseFailureStore.save(
            PhraseScanFailureStore.Record(
                range: failedRange,
                lastFailedModelId: lastModelId,
                nextRetryAt: retryAt,
                isAbandoned: false
            ),
            for: article.id
        )
        return ArticlePhraseScanOutcome(
            phrases: [],
            newlyInvalidProviders: mergedInvalid,
            failureStage: .deferredRetryPending,
            userNotice: "這段片語掃描暫時失敗，稍後會自動重試一次。"
        )
    }

    private func runDeferredPhraseScanRetry(
        article: Article,
        focusIndex: Int,
        config: AISettingsConfig,
        existingChunks: [ArticlePhraseScanChunk],
        priorFailure: PhraseScanFailureStore.Record
    ) async throws -> ArticlePhraseScanOutcome {
        let third = try await executePhraseScanAttempt(
            article: article,
            focusIndex: focusIndex,
            config: config,
            existingChunks: existingChunks,
            preferSkipModelId: priorFailure.lastFailedModelId
        )
        switch third.parseResult {
        case .valid(let parsed):
            return try persistPhraseScanChunk(
                article: article,
                phrases: parsed,
                range: third.range,
                response: third.response,
                invalidProviders: third.accumulatedInvalid
            )
        case .invalidFormat:
            phraseFailureStore.save(
                PhraseScanFailureStore.Record(
                    range: priorFailure.range,
                    lastFailedModelId: third.response.modelId,
                    nextRetryAt: nil,
                    isAbandoned: true
                ),
                for: article.id
            )
            return ArticlePhraseScanOutcome(
                phrases: [],
                newlyInvalidProviders: third.accumulatedInvalid,
                failureStage: .abandoned,
                userNotice: "這段片語掃描重試後仍失敗，本次閱讀先略過此段片語偵測。"
            )
        }
    }

    private static func clippedPhraseScanRange(
        focusIndex: Int,
        unitCount: Int,
        inputTokenLimit: Int?,
        existingChunks: [ArticlePhraseScanChunk]
    ) -> ClosedRange<Int>? {
        let chunkSize = phraseScanChunkSize(for: inputTokenLimit)
        let rawStart = (focusIndex / chunkSize) * chunkSize
        let rawEnd = min(unitCount - 1, rawStart + chunkSize - 1)
        var chunkStart = rawStart
        var chunkEnd = rawEnd
        for existing in existingChunks {
            if existing.chunkEndIndex < focusIndex {
                chunkStart = max(chunkStart, existing.chunkEndIndex + 1)
            } else if existing.chunkStartIndex > focusIndex {
                chunkEnd = min(chunkEnd, existing.chunkStartIndex - 1)
            }
        }
        guard chunkStart <= chunkEnd else { return nil }
        return chunkStart...chunkEnd
    }

    private func buildPhraseScanPrompt(
        article: Article,
        focusIndex: Int,
        inputTokenLimit: Int?,
        existingChunks: [ArticlePhraseScanChunk],
        wordTokensByUnit: inout [Int: [TextToken]]
    ) -> (range: ClosedRange<Int>, systemPrompt: String, userPrompt: String, estimatedTokens: Int) {
        let units = article.focusUnits
        let range = Self.clippedPhraseScanRange(
            focusIndex: focusIndex,
            unitCount: units.count,
            inputTokenLimit: inputTokenLimit,
            existingChunks: existingChunks
        ) ?? (focusIndex...focusIndex)

        var sentenceLines: [String] = []
        sentenceLines.reserveCapacity(range.count)
        for idx in range {
            let unit = units[idx]
            let words: [TextToken]
            if let cachedWords = wordTokensByUnit[unit.index] {
                words = cachedWords
            } else {
                let tokenized = tokenize(unit: unit).filter(\.isWord)
                wordTokensByUnit[unit.index] = tokenized
                words = tokenized
            }
            guard !words.isEmpty else { continue }
            let indexedWords = words.enumerated().map { "\($0.offset):\($0.element.text)" }.joined(separator: " ")
            sentenceLines.append("[\(unit.index)] \(unit.text)\nWords: \(indexedWords)")
        }

        let blockText = sentenceLines.joined(separator: "\n")
        let systemPrompt = """
        You are an English phrase and idiom detector for an English reading app.
        Identify meaningful multi-word English phrases, phrasal verbs, fixed collocations, and idioms (including discontinuous phrases with intervening objects/modifiers like "take ... for granted").
        Do NOT include proper nouns, ordinary free noun phrases, or single words.
        For discontinuous phrases, normalize "lemma" using "..." for the gap (e.g. "take ... for granted") and list ONLY the constituent word indices in "word_positions" (0-based from the sentence's Words list).
        Respond strictly in JSON:
        {"phrases":[{"focus_index":2,"lemma":"in light of","word_positions":[0,1,2],"is_discontinuous":false}]}
        If none are found, return {"phrases":[]}.
        """
        let userPrompt = """
        Article Title: \(article.title)
        Sentences (focus_index in brackets):
        \(blockText)
        """
        return (range, systemPrompt, userPrompt, max(96, userPrompt.count / 3 + 180))
    }

    private func executePhraseScanAttempt(
        article: Article,
        focusIndex: Int,
        config: AISettingsConfig,
        existingChunks: [ArticlePhraseScanChunk],
        preferSkipModelId: String?
    ) async throws -> PhraseScanAttemptOutcome {
        var wordTokensByUnit: [Int: [TextToken]] = [:]
        var activeRangeByModelId: [String: ClosedRange<Int>] = [:]

        func runQueue(skipModelId: String?) async throws -> AITextGenerationResponse {
            try await aiOrchestrator.executeTextTask(
                config: config,
                skipModelId: skipModelId,
                maxOutputTokens: 1024,
                expectJSON: true
            ) { model in
                // Dynamically rescale chunk per attempting model's `inputTokenLimit` (ADR-0005),
                // so a 429 fallback to a smaller-context model shrinks the chunk cleanly.
                let spec = buildPhraseScanPrompt(
                    article: article,
                    focusIndex: focusIndex,
                    inputTokenLimit: model.inputTokenLimit,
                    existingChunks: existingChunks,
                    wordTokensByUnit: &wordTokensByUnit
                )
                activeRangeByModelId[model.modelId] = spec.range
                return (spec.systemPrompt, spec.userPrompt, spec.estimatedTokens)
            }
        }

        let enabledCount = config.textModels.filter(\.isEnabled).count
        var accumulatedInvalid: [AIProviderKind] = []
        let response: AITextGenerationResponse
        if let skipId = preferSkipModelId, !skipId.isEmpty, enabledCount > 1 {
            do {
                response = try await runQueue(skipModelId: skipId)
            } catch AIError.noAvailableModel(let invalid) {
                accumulatedInvalid.append(contentsOf: invalid)
                response = try await runQueue(skipModelId: nil)
            }
        } else {
            response = try await runQueue(skipModelId: nil)
        }
        accumulatedInvalid = Self.mergeInvalidProviders(accumulatedInvalid, response.newlyInvalidProviders)

        let resolvedRange = activeRangeByModelId[response.modelId] ?? (focusIndex...focusIndex)
        let parseResult = Self.parseDetectedPhrasesResult(
            raw: response.text,
            validFocusRange: resolvedRange,
            wordTokensByUnit: wordTokensByUnit,
            provider: response.provider.rawValue,
            modelId: response.modelId
        )
        return PhraseScanAttemptOutcome(
            response: response,
            range: resolvedRange,
            parseResult: parseResult,
            accumulatedInvalid: accumulatedInvalid
        )
    }

    private func persistPhraseScanChunk(
        article: Article,
        phrases: [DetectedPhrase],
        range: ClosedRange<Int>,
        response: AITextGenerationResponse,
        invalidProviders: [AIProviderKind]
    ) throws -> ArticlePhraseScanOutcome {
        _ = try userDB.upsertPhraseScanChunk(ArticlePhraseScanChunk(
            articleId: article.id,
            chunkStartIndex: range.lowerBound,
            chunkEndIndex: range.upperBound,
            phrases: phrases,
            provider: response.provider.rawValue,
            modelId: response.modelId,
            cacheVersion: AICacheVersion.phraseTarget,
            updatedAt: aiOrchestrator.currentDate,
            lang: article.lang
        ))
        phraseFailureStore.clear(for: article.id, overlapping: range)
        return ArticlePhraseScanOutcome(
            phrases: phrases,
            newlyInvalidProviders: invalidProviders
        )
    }

    private static func mergeInvalidProviders(_ lhs: [AIProviderKind], _ rhs: [AIProviderKind]) -> [AIProviderKind] {
        var out = lhs
        for item in rhs where !out.contains(item) {
            out.append(item)
        }
        return out
    }

    private static func strictJSONInt(_ raw: Any) -> Int? {
        if let num = raw as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return nil
            }
            let doubleValue = num.doubleValue
            guard doubleValue.isFinite, doubleValue.rounded() == doubleValue else { return nil }
            return num.intValue
        }
        return nil
    }

    private static func containsASCIILetter(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (scalar.value >= 65 && scalar.value <= 90) || (scalar.value >= 97 && scalar.value <= 122)
        }
    }

    private static func jsonInt(in dict: [String: Any], keys: [String]) -> Int? {
        for key in keys {
            guard let raw = dict[key] else { continue }
            if let value = strictJSONInt(raw) { return value }
            if let str = raw as? String, let value = Int(str) { return value }
        }
        return nil
    }

    private static func jsonIntArray(in dict: [String: Any], keys: [String]) -> [Int] {
        for key in keys {
            if let rawArray = dict[key] as? [Any] {
                return rawArray.compactMap(strictJSONInt)
            }
        }
        return []
    }

    static func parseDetectedPhrases(
        raw: String,
        validFocusRange: ClosedRange<Int>,
        wordTokensByUnit: [Int: [TextToken]],
        provider: String,
        modelId: String
    ) -> [DetectedPhrase] {
        switch parseDetectedPhrasesResult(
            raw: raw,
            validFocusRange: validFocusRange,
            wordTokensByUnit: wordTokensByUnit,
            provider: provider,
            modelId: modelId
        ) {
        case .valid(let phrases):
            return phrases
        case .invalidFormat:
            return []
        }
    }

    static func parseDetectedPhrasesResult(
        raw: String,
        validFocusRange: ClosedRange<Int>,
        wordTokensByUnit: [Int: [TextToken]],
        provider: String,
        modelId: String
    ) -> PhraseScanParseResult {
        let jsonStr = extractJSONObjectString(from: raw)
        guard let data = jsonStr.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) else {
            return .invalidFormat
        }

        let rawArray: [Any]
        if let dict = parsed as? [String: Any] {
            guard let candidate = (dict["phrases"] as? [Any]) ?? (dict["items"] as? [Any]) else {
                return .invalidFormat
            }
            rawArray = candidate
        } else if let arr = parsed as? [Any] {
            rawArray = arr
        } else {
            return .invalidFormat
        }
        if rawArray.isEmpty {
            return .valid([])
        }
        let rawItems = rawArray.compactMap { $0 as? [String: Any] }
        guard !rawItems.isEmpty else {
            return .invalidFormat
        }

        var seenIds: Set<String> = []
        var results: [DetectedPhrase] = []

        for item in rawItems {
            guard let focusIndex = jsonInt(in: item, keys: ["focus_index", "focusIndex"]),
                  validFocusRange.contains(focusIndex),
                  let words = wordTokensByUnit[focusIndex],
                  !words.isEmpty else {
                continue
            }

            let rawPositions = jsonIntArray(in: item, keys: ["word_positions", "wordPositions"])

            let validPositions = Array(Set(rawPositions.filter { $0 >= 0 && $0 < words.count })).sorted()
            guard validPositions.count >= 2 else { continue }

            let rawLemma = ((item["lemma"] as? String) ?? (item["phrase"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let bridge = PhraseNormalizer.computeBridgePositions(for: validPositions)
            let explicitDisc = (item["is_discontinuous"] as? Bool) ?? (item["isDiscontinuous"] as? Bool)
            let isDiscontinuous = explicitDisc ?? !bridge.isEmpty

            let derivedLemma: String
            if !rawLemma.isEmpty {
                derivedLemma = PhraseNormalizer.normalize(rawLemma)
            } else {
                let segments = PhraseNormalizer.contiguousPositionSegments(for: validPositions)
                derivedLemma = segments
                    .map { seg in seg.map { words[$0].normalizedWord ?? WordTokenizer.normalizeSurfaceWord(words[$0].text) }.joined(separator: " ") }
                    .joined(separator: " ... ")
            }
            guard !derivedLemma.isEmpty, Self.containsASCIILetter(derivedLemma) else { continue }

            let displayForm: String
            if isDiscontinuous {
                displayForm = derivedLemma
            } else {
                let rawDisplay = (item["display_form"] as? String) ?? (item["displayForm"] as? String)
                displayForm = rawDisplay?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                    ? rawDisplay!.trimmingCharacters(in: .whitespacesAndNewlines)
                    : derivedLemma
            }

            let phrase = DetectedPhrase(
                focusIndex: focusIndex,
                lemma: derivedLemma,
                displayForm: displayForm,
                isDiscontinuous: isDiscontinuous,
                wordPositions: validPositions,
                bridgePositions: bridge,
                provider: provider,
                modelId: modelId
            )
            if seenIds.insert(phrase.id).inserted {
                results.append(phrase)
            }
        }

        return .valid(results)
    }

    // MARK: - Unified Tap Arbitration (ADR-0008: Proper Noun > Longest Phrase > Coreference > Word)

    /// Pure data-layer arbitration for tapping a word token in a reading focus unit.
    public func resolveReadingTap(
        articleId: String,
        focusIndex: Int,
        tokens: [TextToken],
        tappedTokenId: Int
    ) throws -> ReadingTapArbitrationResult {
        let wordTokens = tokens.filter(\.isWord)
        guard let tappedWordIndex = wordTokens.firstIndex(where: { $0.id == tappedTokenId }) else {
            let tappedTok = tokens.first(where: { $0.id == tappedTokenId })
            if let tappedTok, tappedTok.isNumeric {
                let config = try getAISettingsConfig()
                if let properSpan = try resolveProperNounSpan(
                    articleId: articleId,
                    focusIndex: focusIndex,
                    tokens: tokens,
                    tappedTokenId: tappedTokenId,
                    config: config
                ) {
                    let anchorWordIdx = properSpan.wordTokenIds.compactMap { tid in
                        wordTokens.firstIndex(where: { $0.id == tid })
                    }.first ?? 0
                    let anchorWordTok = anchorWordIdx < wordTokens.count ? wordTokens[anchorWordIdx] : tappedTok
                    let singleSpan = TokenSpan(
                        startTokenId: anchorWordTok.id,
                        endTokenId: anchorWordTok.id,
                        wordTokenIds: [anchorWordTok.id],
                        surfaceText: anchorWordTok.text,
                        matchedLemma: resolveLemma(for: anchorWordTok.text).lemma
                    )
                    let bounds = canExpandSpan(tokens: tokens, currentSpan: properSpan)
                    return ReadingTapArbitrationResult(
                        primaryMode: .properNoun,
                        tappedWordIndex: anchorWordIdx,
                        selectedSpan: properSpan,
                        singleWordSpan: singleSpan,
                        matchedProperNounSpan: properSpan,
                        canExpandLeft: bounds.left,
                        canExpandRight: bounds.right
                    )
                }
            }
            let fallbackText = tappedTok?.text ?? ""
            let span = TokenSpan(
                startTokenId: tappedTokenId,
                endTokenId: tappedTokenId,
                wordTokenIds: [tappedTokenId],
                surfaceText: fallbackText,
                matchedLemma: resolveLemma(for: fallbackText).lemma
            )
            return ReadingTapArbitrationResult(
                primaryMode: .word,
                tappedWordIndex: 0,
                selectedSpan: span,
                singleWordSpan: span
            )
        }

        let tappedToken = wordTokens[tappedWordIndex]
        let singleLemma = resolveLemma(for: tappedToken.text).lemma
        let singleSpan = TokenSpan(
            startTokenId: tappedToken.id,
            endTokenId: tappedToken.id,
            wordTokenIds: [tappedToken.id],
            surfaceText: tappedToken.text,
            matchedLemma: singleLemma
        )
        let singleBounds = canExpandSpan(tokens: tokens, currentSpan: singleSpan)
        let config = try getAISettingsConfig()

        // 1. Highest priority: Proper Noun (user-saved or cached AI-detected)
        let properSpan = try resolveProperNounSpan(
            articleId: articleId,
            focusIndex: focusIndex,
            tokens: tokens,
            tappedTokenId: tappedTokenId,
            config: config
        )

        // 2. Second priority: Longest matching detected phrase (skipped when phrase detection is off or locked)
        var bestPhrase: DetectedPhrase? = nil
        var bestPhraseTokenIds: [Int] = []
        var bestPhraseBridgeTokenIds: [Int] = []

        if config.isFeatureEffectiveEnabled(.phraseDetection) {
            let unitPhrases = try cachedPhrases(articleId: articleId, focusIndex: focusIndex)
            let matching = unitPhrases.filter { $0.wordPositions.contains(tappedWordIndex) }
            if let winner = matching.sorted(by: { lhs, rhs in
                if lhs.wordPositions.count != rhs.wordPositions.count {
                    return lhs.wordPositions.count > rhs.wordPositions.count
                }
                let lhsSpan = (lhs.wordPositions.last ?? 0) - (lhs.wordPositions.first ?? 0)
                let rhsSpan = (rhs.wordPositions.last ?? 0) - (rhs.wordPositions.first ?? 0)
                if lhsSpan != rhsSpan { return lhsSpan > rhsSpan }
                return (lhs.wordPositions.first ?? 0) < (rhs.wordPositions.first ?? 0)
            }).first {
                bestPhrase = winner
                bestPhraseTokenIds = winner.wordPositions.compactMap { pos in
                    (pos >= 0 && pos < wordTokens.count) ? wordTokens[pos].id : nil
                }
                bestPhraseBridgeTokenIds = winner.bridgePositions.compactMap { pos in
                    (pos >= 0 && pos < wordTokens.count) ? wordTokens[pos].id : nil
                }
            }
        }

        // 3. Third priority: Whitelisted coreference pronoun (disabled when coreference switch is off or locked)
        let normWord = tappedToken.normalizedWord ?? WordTokenizer.normalizeSurfaceWord(tappedToken.text)
        let isCorefCandidate = config.isFeatureEffectiveEnabled(.coreference) && CoreferencePronounWhitelist.contains(normWord)

        if let properSpan {
            let bounds = canExpandSpan(tokens: tokens, currentSpan: properSpan)
            return ReadingTapArbitrationResult(
                primaryMode: .properNoun,
                tappedWordIndex: tappedWordIndex,
                selectedSpan: properSpan,
                singleWordSpan: singleSpan,
                matchedProperNounSpan: properSpan,
                matchedPhrase: bestPhrase,
                matchedPhraseTokenIds: bestPhraseTokenIds,
                matchedPhraseBridgeTokenIds: bestPhraseBridgeTokenIds,
                isCoreferenceCandidate: isCorefCandidate,
                canExpandLeft: bounds.left,
                canExpandRight: bounds.right
            )
        }

        if let bestPhrase, !bestPhraseTokenIds.isEmpty {
            let phraseSpan = TokenSpan(
                startTokenId: bestPhraseTokenIds.first!,
                endTokenId: bestPhraseTokenIds.last!,
                wordTokenIds: bestPhraseTokenIds,
                surfaceText: bestPhrase.displayForm,
                matchedLemma: bestPhrase.lemma
            )
            return ReadingTapArbitrationResult(
                primaryMode: .phrase,
                tappedWordIndex: tappedWordIndex,
                selectedSpan: phraseSpan,
                singleWordSpan: singleSpan,
                matchedProperNounSpan: nil,
                matchedPhrase: bestPhrase,
                matchedPhraseTokenIds: bestPhraseTokenIds,
                matchedPhraseBridgeTokenIds: bestPhraseBridgeTokenIds,
                isCoreferenceCandidate: isCorefCandidate,
                canExpandLeft: singleBounds.left,
                canExpandRight: singleBounds.right
            )
        }

        if isCorefCandidate {
            return ReadingTapArbitrationResult(
                primaryMode: .coreference,
                tappedWordIndex: tappedWordIndex,
                selectedSpan: singleSpan,
                singleWordSpan: singleSpan,
                matchedProperNounSpan: nil,
                matchedPhrase: nil,
                isCoreferenceCandidate: true,
                canExpandLeft: singleBounds.left,
                canExpandRight: singleBounds.right
            )
        }

        return ReadingTapArbitrationResult(
            primaryMode: .word,
            tappedWordIndex: tappedWordIndex,
            selectedSpan: singleSpan,
            singleWordSpan: singleSpan,
            matchedProperNounSpan: nil,
            matchedPhrase: nil,
            isCoreferenceCandidate: false,
            canExpandLeft: singleBounds.left,
            canExpandRight: singleBounds.right
        )
    }

    private func resolveProperNounSpan(
        articleId: String,
        focusIndex: Int,
        tokens: [TextToken],
        tappedTokenId: Int,
        config: AISettingsConfig
    ) throws -> TokenSpan? {
        let extraProperMultiWord = activeDetectedMultiWordProperNouns(articleId: articleId, focusIndex: focusIndex)
        let savedEntries = try userDB.fetchAllVocabEntries(includeIgnored: true)
        var generalByLemma: [String: VocabEntry] = [:]
        var properLemmas: Set<String> = []
        for entry in savedEntries {
            if entry.isProperNoun && entry.entryKind == .properNoun {
                properLemmas.insert(entry.lemma)
            } else if !entry.isProperNoun {
                generalByLemma[entry.lemma] = entry
            }
        }
        if config.isFeatureEffectiveEnabled(.properNounDetection),
           let detected = try userDB.fetchProperNounDetectionCache(articleId: articleId)?.detected {
            for item in detected where item.unitIndices.contains(focusIndex) {
                properLemmas.insert(item.lemma)
            }
        }
        properLemmas.formUnion(extraProperMultiWord)
        guard !properLemmas.isEmpty else { return nil }

        let multiWordProper = properLemmas.filter { $0.contains(" ") }
        if !multiWordProper.isEmpty {
            let tap = try resolveTapInSentence(
                tokens: tokens,
                tappedTokenId: tappedTokenId,
                extraMultiWordLemmas: multiWordProper,
                includeNumericTokens: true
            )
            if let auto = tap.autoPhraseSpan,
               multiWordProper.contains(auto.matchedLemma),
               allowsProperNounPresentation(
                   surfaceForm: auto.surfaceText,
                   lemma: auto.matchedLemma,
                   generalEntry: generalByLemma[auto.matchedLemma]
               ) {
                return auto
            }
        }

        if let tok = tokens.first(where: { $0.id == tappedTokenId }) {
            let norm = tok.normalizedWord ?? WordTokenizer.normalizeSurfaceWord(tok.text)
            let resolved = resolveLemma(for: tok.text).lemma
            if properLemmas.contains(norm) || properLemmas.contains(resolved) {
                let matched = properLemmas.contains(norm) ? norm : resolved
                if allowsProperNounPresentation(
                    surfaceForm: tok.text,
                    lemma: matched,
                    generalEntry: generalByLemma[matched] ?? generalByLemma[resolved]
                ) {
                    return TokenSpan(
                        startTokenId: tok.id,
                        endTokenId: tok.id,
                        wordTokenIds: [tok.id],
                        surfaceText: tok.text,
                        matchedLemma: matched
                    )
                }
            }
        }
        return nil
    }

    // MARK: - Coreference Resolution (#68)

    public struct CoreferenceResolutionOutcome: Equatable, Sendable {
        public let resolution: CoreferenceResolution?
        public let fromCache: Bool
        public let newlyInvalidProviders: [AIProviderKind]

        public init(
            resolution: CoreferenceResolution?,
            fromCache: Bool = false,
            newlyInvalidProviders: [AIProviderKind] = []
        ) {
            self.resolution = resolution
            self.fromCache = fromCache
            self.newlyInvalidProviders = newlyInvalidProviders
        }
    }

    public func cachedCoreferenceResolution(
        articleId: String,
        focusIndex: Int,
        wordIndex: Int
    ) throws -> CoreferenceResolution? {
        guard let cached = try userDB.fetchCoreferenceResolution(articleId: articleId, focusIndex: focusIndex, tokenIndex: wordIndex),
              AICacheVersion.isUpToDate(cached.cacheVersion, target: AICacheVersion.coreferenceTarget) else {
            return nil
        }
        return cached
    }

    /// Resolves what a whitelisted pronoun/referring expression points to using an asymmetric context window
    /// (article title + up to 5 preceding sentences + focus sentence + 1 following sentence, auto-shrinking for small models).
    /// Strictly cached per `(article_id, focus_index, token_index)`.
    public func resolveCoreferenceWithAI(
        articleId: String,
        focusIndex: Int,
        wordIndex: Int,
        forceRefresh: Bool = false
    ) async throws -> CoreferenceResolutionOutcome {
        guard let article = try userDB.fetchArticle(id: articleId) else {
            throw ReadingCoreError.articleNotFound(articleId)
        }
        let units = article.focusUnits
        guard focusIndex >= 0 && focusIndex < units.count else {
            throw ReadingCoreError.invalidFocusIndex(focusIndex)
        }
        let focusWords = tokenize(unit: units[focusIndex]).filter(\.isWord)
        guard wordIndex >= 0 && wordIndex < focusWords.count else {
            return CoreferenceResolutionOutcome(resolution: nil)
        }

        let pronounToken = focusWords[wordIndex]
        let normPronoun = pronounToken.normalizedWord ?? WordTokenizer.normalizeSurfaceWord(pronounToken.text)
        guard CoreferencePronounWhitelist.contains(normPronoun) else {
            return CoreferenceResolutionOutcome(resolution: nil)
        }

        let config = try getAISettingsConfig()
        guard config.coreferenceEnabled else {
            return CoreferenceResolutionOutcome(resolution: nil)
        }

        if !forceRefresh,
           let cached = try userDB.fetchCoreferenceResolution(articleId: articleId, focusIndex: focusIndex, tokenIndex: wordIndex),
           AICacheVersion.isUpToDate(cached.cacheVersion, target: AICacheVersion.coreferenceTarget) {
            return CoreferenceResolutionOutcome(resolution: cached, fromCache: true)
        }

        var wordsByUnitIndex: [Int: [TextToken]] = [:]

        let result = try await aiOrchestrator.executeTextTask(
            config: config,
            skipModelId: nil,
            maxOutputTokens: 320,
            expectJSON: true
        ) { model in
            let window = CoreferenceContextWindow.build(
                articleTitle: article.title,
                focusUnits: units,
                focusIndex: focusIndex,
                inputTokenLimit: model.inputTokenLimit
            )

            func formatIndexed(_ sentence: CoreferenceContextWindow.IndexedSentence) -> String {
                let words: [TextToken]
                if let cachedWords = wordsByUnitIndex[sentence.focusIndex] {
                    words = cachedWords
                } else {
                    let tokenized = tokenize(unit: units[sentence.focusIndex]).filter(\.isWord)
                    wordsByUnitIndex[sentence.focusIndex] = tokenized
                    words = tokenized
                }
                let wordList = words.enumerated().map { "\($0.offset):\($0.element.text)" }.joined(separator: " ")
                return "[\(sentence.focusIndex)] \(sentence.text)\nWords: \(wordList)"
            }

            var lines: [String] = []
            if !window.articleTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("Article Title: \(window.articleTitle)")
            }
            if !window.precedingSentences.isEmpty {
                lines.append("Preceding Context:")
                for s in window.precedingSentences { lines.append(formatIndexed(s)) }
            }
            lines.append("Target Sentence:")
            lines.append(formatIndexed(window.targetSentence))
            if !window.followingSentences.isEmpty {
                lines.append("Following Context:")
                for s in window.followingSentences { lines.append(formatIndexed(s)) }
            }
            lines.append("Target Pronoun: \"\(pronounToken.text)\" (focus_index: \(focusIndex), word_index: \(wordIndex))")

            let systemPrompt = """
            You are a precise English coreference resolver for an English reading app.
            Identify the exact antecedent (noun phrase "span" or whole event/clause "clause") that the Target Pronoun refers to, using the provided context sentences.
            Respond strictly in JSON:
            {
              "kind": "span" or "clause",
              "target_focus_index": <integer focus_index of antecedent sentence>,
              "target_word_positions": [<0-based word indices from that sentence's Words list>],
              "target_text": "<exact English antecedent text from that sentence>",
              "summary_zh": "<1-sentence plain Traditional Chinese (Taiwan) explanation of what the pronoun refers to>"
            }
            If the pronoun is pleonastic/expletive (e.g. dummy "it is important") or has no clear textual antecedent, return {"kind":"none"}.
            """
            return (systemPrompt, lines.joined(separator: "\n"), window.estimatedTokens)
        }

        guard let parsed = Self.parseCoreferenceResolution(
            raw: result.text,
            articleId: articleId,
            focusIndex: focusIndex,
            wordIndex: wordIndex,
            pronounWord: pronounToken.text,
            units: units,
            wordsProvider: { idx in
                if let cached = wordsByUnitIndex[idx] { return cached }
                let tokenized = tokenize(unit: units[idx]).filter(\.isWord)
                wordsByUnitIndex[idx] = tokenized
                return tokenized
            },
            provider: result.provider.rawValue,
            modelId: result.modelId,
            now: aiOrchestrator.currentDate,
            lang: article.lang
        ) else {
            return CoreferenceResolutionOutcome(resolution: nil, fromCache: false, newlyInvalidProviders: result.newlyInvalidProviders)
        }

        let saved = try userDB.upsertCoreferenceResolution(parsed)
        return CoreferenceResolutionOutcome(
            resolution: saved,
            fromCache: false,
            newlyInvalidProviders: result.newlyInvalidProviders
        )
    }

    static func parseCoreferenceResolution(
        raw: String,
        articleId: String,
        focusIndex: Int,
        wordIndex: Int,
        pronounWord: String,
        units: [FocusUnit],
        wordsProvider: (Int) -> [TextToken],
        provider: String,
        modelId: String,
        now: Date,
        lang: String
    ) -> CoreferenceResolution? {
        let jsonStr = extractJSONObjectString(from: raw)
        guard let data = jsonStr.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let rawKind = ((obj["kind"] as? String) ?? "span").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if rawKind == "none" || rawKind == "null" { return nil }
        let kind: CoreferenceTargetKind = (rawKind == "clause" || rawKind == "event") ? .clause : .span

        guard let targetFocusIndex = jsonInt(in: obj, keys: ["target_focus_index", "targetFocusIndex"]),
              targetFocusIndex >= 0 && targetFocusIndex < units.count else {
            return nil
        }

        let targetWords = wordsProvider(targetFocusIndex)
        guard !targetWords.isEmpty else { return nil }

        let rawPositions = jsonIntArray(in: obj, keys: ["target_word_positions", "targetWordPositions"])

        var validPositions = Array(Set(rawPositions.filter { $0 >= 0 && $0 < targetWords.count })).sorted()
        let rawTargetText = ((obj["target_text"] as? String) ?? (obj["targetText"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Fallback alignment by target_text if positions were empty
        if validPositions.isEmpty && !rawTargetText.isEmpty {
            let queryNorms = rawTargetText
                .split(whereSeparator: \.isWhitespace)
                .map { WordTokenizer.normalizeSurfaceWord(String($0)) }
                .filter { !$0.isEmpty }
            if !queryNorms.isEmpty && queryNorms.count <= targetWords.count {
                let targetNorms = targetWords.map { $0.normalizedWord ?? WordTokenizer.normalizeSurfaceWord($0.text) }
                for start in 0...(targetNorms.count - queryNorms.count) {
                    if Array(targetNorms[start..<(start + queryNorms.count)]) == queryNorms {
                        validPositions = Array(start..<(start + queryNorms.count))
                        break
                    }
                }
            }
        }
        guard !validPositions.isEmpty else { return nil }

        let resolvedTargetText: String
        if !rawTargetText.isEmpty {
            resolvedTargetText = rawTargetText
        } else {
            resolvedTargetText = validPositions.map { targetWords[$0].text }.joined(separator: " ")
        }

        let rawSummary = ((obj["summary_zh"] as? String) ?? (obj["summaryZh"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawSummary.isEmpty else { return nil }
        let summaryZh = SystemDictionaryParser.convertToTaiwanTraditional(rawSummary)

        return CoreferenceResolution(
            articleId: articleId,
            focusIndex: focusIndex,
            tokenIndex: wordIndex,
            pronounWord: pronounWord,
            kind: kind,
            targetFocusIndex: targetFocusIndex,
            targetWordPositions: validPositions,
            targetText: resolvedTargetText,
            summaryZh: summaryZh,
            provider: provider,
            modelId: modelId,
            cacheVersion: AICacheVersion.coreferenceTarget,
            updatedAt: now,
            lang: lang
        )
    }
}
