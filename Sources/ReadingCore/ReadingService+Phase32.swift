import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

// MARK: - Phase 3-2 / Phase 7-4: Two-Layer Phrase Detection, Tap Arbitration & Coreference Resolution (#66 ~ #68, #176)

private final class PhraseAlignmentLemmatizer: @unchecked Sendable {
    static let shared = PhraseAlignmentLemmatizer()
    private let lock = NSLock()
    private var cache: [String: String] = [:]
    #if canImport(NaturalLanguage)
    private let tagger = NLTagger(tagSchemes: [.lemma])
    #endif

    func lemmatize(_ word: String) -> String {
        let norm = WordTokenizer.normalizeSurfaceWord(word)
        guard norm.count > 1, !norm.contains(" "), !norm.contains("-"),
              !norm.utf8.contains(where: { $0 >= 48 && $0 <= 57 }) else {
            return norm
        }
        if let hit = lock.withLock({ cache[norm] }) {
            return hit
        }
        var resolved = norm
        #if canImport(NaturalLanguage)
        resolved = lock.withLock {
            func tag(_ text: String, range: Range<String.Index>) -> String? {
                tagger.string = text
                tagger.setLanguage(.english, range: text.startIndex..<text.endIndex)
                let (t, _) = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma)
                let raw = t?.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return (raw?.isEmpty == false) ? raw : nil
            }
            if let bare = tag(norm, range: norm.startIndex..<norm.endIndex), bare != norm {
                return bare
            }
            let framed = "They \(norm) it."
            if let r = framed.range(of: norm),
               let contextual = tag(framed, range: r),
               contextual != norm {
                return contextual
            }
            return norm
        }
        #endif
        lock.withLock {
            if cache.count >= 4_096 { cache.removeAll(keepingCapacity: false) }
            cache[norm] = resolved
        }
        return resolved
    }
}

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

    /// Fixed 5-sentence chunk size for Layer 2 phrase auditing (ADR-0017 / #176).
    public static let fixedPhraseScanChunkSize: Int = 5

    /// Returns the fixed 5-sentence chunk size regardless of model `inputTokenLimit`.
    public static func phraseScanChunkSize(for inputTokenLimit: Int?) -> Int {
        fixedPhraseScanChunkSize
    }

    public func hasUpToDatePhraseCache(articleId: String, focusIndex: Int) throws -> Bool {
        guard let chunk = try userDB.fetchPhraseScanChunk(articleId: articleId, coveringFocusIndex: focusIndex) else {
            return false
        }
        return AICacheVersion.isUpToDate(chunk.cacheVersion, target: AICacheVersion.phraseTarget)
    }

    public func cachedPhrases(articleId: String, focusIndex: Int? = nil) throws -> [DetectedPhrase] {
        let chunks = try userDB.fetchPhraseScanChunks(articleId: articleId)
            .filter { AICacheVersion.isUpToDate($0.cacheVersion, target: AICacheVersion.phraseTarget) }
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

    func resolvePhraseWordLemma(for surface: String) -> String {
        let norm = WordTokenizer.normalizeSurfaceWord(surface)
        guard !norm.isEmpty else { return "" }
        let resolved = resolveSingleWordLemma(for: surface).lemma
        if !resolved.isEmpty && resolved != norm {
            return resolved
        }
        return PhraseAlignmentLemmatizer.shared.lemmatize(norm)
    }

    static func fallbackAlignmentLemma(for surface: String) -> String {
        PhraseAlignmentLemmatizer.shared.lemmatize(surface)
    }

    // MARK: - Layer 1: 0ms Offline Dictionary & User-Saved Phrase Matching (#176)

    /// Sentence-level Layer 1 detector matching user-saved phrases (continuous & discontinuous)
    /// and clean offline reference dictionary phrases at 0ms without hitting the network.
    public func detectLayer1Phrases(
        focusIndex: Int,
        tokens: [TextToken]
    ) throws -> (all: [DetectedPhrase], savedProtected: [DetectedPhrase]) {
        let wordTokens = tokens.filter(\.isWord)
        guard wordTokens.count >= 2 else { return ([], []) }

        var tokenIdToWordIndex: [Int: Int] = [:]
        tokenIdToWordIndex.reserveCapacity(wordTokens.count)
        for (idx, tok) in wordTokens.enumerated() {
            tokenIdToWordIndex[tok.id] = idx
        }

        let savedRaw = try userDB.fetchSavedPhraseLemmas()
        var savedContinuous: Set<String> = []
        var savedDiscontinuous: [String] = []
        for raw in savedRaw {
            if PhraseNormalizer.isDiscontinuousPattern(raw) {
                let normalized = PhraseNormalizer.normalize(raw)
                if !normalized.isEmpty {
                    savedDiscontinuous.append(normalized)
                }
            } else {
                let words = raw
                    .split(whereSeparator: \.isWhitespace)
                    .map { WordTokenizer.normalizeSurfaceWord(String($0)) }
                    .filter { !$0.isEmpty }
                if words.count >= 2 {
                    savedContinuous.insert(words.joined(separator: " "))
                }
            }
        }
        savedDiscontinuous.sort()

        let dictCandidates = referenceDictionary?.candidatePhraseSet() ?? []
        let dictMaxWords = referenceDictionary?.maxPhraseWordCount ?? 0
        let savedMaxWords = savedContinuous.reduce(0) { max($0, $1.split(separator: " ").count) }
        let maxContinuousLen = min(8, max(dictMaxWords, savedMaxWords))

        var lemmaCache: [String: String] = [:]
        func cachedWordLemma(for token: TextToken, norm: String) -> String {
            if let hit = lemmaCache[norm] { return hit }
            let resolved = resolvePhraseWordLemma(for: token.text)
            lemmaCache[norm] = resolved
            return resolved
        }

        func matchContinuousKey(wordSlice: [TextToken], in candidates: Set<String>) -> String? {
            guard !candidates.isEmpty else { return nil }
            let normalized = wordSlice.map { $0.normalizedWord ?? WordTokenizer.normalizeSurfaceWord($0.text) }
            let exact = normalized.joined(separator: " ")
            if candidates.contains(exact) { return exact }

            let firstLemma = cachedWordLemma(for: wordSlice[0], norm: normalized[0])
            if !firstLemma.isEmpty && firstLemma != normalized[0] {
                let firstCandidate = ([firstLemma] + normalized.dropFirst()).joined(separator: " ")
                if candidates.contains(firstCandidate) { return firstCandidate }
            }

            let allLemmas = zip(wordSlice, normalized)
                .map { cachedWordLemma(for: $0.0, norm: $0.1) }
                .joined(separator: " ")
            if allLemmas != exact && candidates.contains(allLemmas) {
                return allLemmas
            }
            return nil
        }

        var savedProtected: [DetectedPhrase] = []
        var allMatches: [DetectedPhrase] = []
        var seenAllIds: Set<String> = []
        var seenSavedIds: Set<String> = []
        var savedPositionsSet: Set<[Int]> = []

        // 1. Contiguous matching within punctuation-free word runs
        if maxContinuousLen >= 2 {
            let runs = Self.contiguousSpanRuns(in: tokens, includeNumeric: false)
            for run in runs where run.count >= 2 {
                let upperLen = min(maxContinuousLen, run.count)
                for len in stride(from: upperLen, through: 2, by: -1) {
                    for start in 0...(run.count - len) {
                        let slice = Array(run[start..<(start + len)])
                        let positions = slice.compactMap { tokenIdToWordIndex[$0.id] }
                        guard positions.count == len else { continue }
                        let surface = Self.sliceSurfaceText(tokens: tokens, startId: slice.first!.id, endId: slice.last!.id)

                        if let savedLemma = matchContinuousKey(wordSlice: slice, in: savedContinuous) {
                            let phrase = DetectedPhrase(
                                focusIndex: focusIndex,
                                lemma: savedLemma,
                                displayForm: surface,
                                isDiscontinuous: false,
                                wordPositions: positions,
                                bridgePositions: [],
                                provider: DetectedPhrase.offlineProvider,
                                modelId: DetectedPhrase.layer1SavedModelId
                            )
                            savedPositionsSet.insert(positions)
                            if seenSavedIds.insert(phrase.id).inserted {
                                savedProtected.append(phrase)
                            }
                            if seenAllIds.insert(phrase.id).inserted {
                                allMatches.append(phrase)
                            }
                            continue
                        }

                        if !savedPositionsSet.contains(positions),
                           let dictLemma = matchContinuousKey(wordSlice: slice, in: dictCandidates) {
                            let phrase = DetectedPhrase(
                                focusIndex: focusIndex,
                                lemma: dictLemma,
                                displayForm: surface,
                                isDiscontinuous: false,
                                wordPositions: positions,
                                bridgePositions: [],
                                provider: DetectedPhrase.offlineProvider,
                                modelId: DetectedPhrase.layer1DictModelId
                            )
                            if seenAllIds.insert(phrase.id).inserted {
                                allMatches.append(phrase)
                            }
                        }
                    }
                }
            }
        }

        // 2. Discontinuous user-saved phrases (e.g. "take ... for granted")
        if !savedDiscontinuous.isEmpty {
            for savedLemma in savedDiscontinuous {
                let segments = PhraseNormalizer.discontinuousSegments(of: savedLemma)
                guard segments.count >= 2 else { continue }
                var claimed: Set<[Int]> = []
                while let positions = Self.alignPhraseSegmentsToWordPositions(
                    segments: segments,
                    in: wordTokens,
                    excluding: claimed,
                    maxBridgeWords: 10,
                    resolveLemma: { self.resolvePhraseWordLemma(for: $0) }
                ) {
                    claimed.insert(positions)
                    let bridge = PhraseNormalizer.computeBridgePositions(for: positions)
                    let phrase = DetectedPhrase(
                        focusIndex: focusIndex,
                        lemma: savedLemma,
                        displayForm: savedLemma,
                        isDiscontinuous: true,
                        wordPositions: positions,
                        bridgePositions: bridge,
                        provider: DetectedPhrase.offlineProvider,
                        modelId: DetectedPhrase.layer1SavedModelId
                    )
                    if savedPositionsSet.insert(positions).inserted {
                        allMatches.removeAll {
                            $0.wordPositions == positions && $0.modelId == DetectedPhrase.layer1DictModelId
                        }
                    }
                    if seenSavedIds.insert(phrase.id).inserted {
                        savedProtected.append(phrase)
                    }
                    if seenAllIds.insert(phrase.id).inserted {
                        allMatches.append(phrase)
                    }
                }
            }
        }

        return (allMatches, savedProtected)
    }

    // MARK: - Programmatic Text-Span-to-Token-Index Alignment (#176)

    /// Aligns a phrase described by surface `text`, discontinuous `segments`, or normalized `lemma`
    /// back to 0-based indices into `tokens.filter(\.isWord)`.
    /// When `coveringWordIndex` is provided, prefers an occurrence covering that word index.
    public func alignPhraseTextToWordPositions(
        text: String?,
        segments: [String]?,
        lemma: String,
        in tokens: [TextToken],
        coveringWordIndex: Int? = nil
    ) -> [Int]? {
        let words = tokens.filter(\.isWord)
        let lemmatizer: (String) -> String = { self.resolvePhraseWordLemma(for: $0) }
        guard let coveringWordIndex else {
            return Self.alignPhraseTextToWordPositions(
                text: text,
                segments: segments,
                lemma: lemma,
                in: words,
                excluding: [],
                resolveLemma: lemmatizer
            )
        }

        var claimed: Set<[Int]> = []
        var firstMatch: [Int]? = nil
        while let candidate = Self.alignPhraseTextToWordPositions(
            text: text,
            segments: segments,
            lemma: lemma,
            in: words,
            excluding: claimed,
            resolveLemma: lemmatizer
        ) {
            if firstMatch == nil { firstMatch = candidate }
            if candidate.contains(coveringWordIndex) {
                return candidate
            }
            if !claimed.insert(candidate).inserted {
                break
            }
        }
        return firstMatch
    }

    private static func tokenizeAlignmentSegmentWords(_ raw: String) -> [String] {
        WordTokenizer.tokenize(raw)
            .filter(\.isWord)
            .map { $0.normalizedWord ?? WordTokenizer.normalizeSurfaceWord($0.text) }
            .filter { !$0.isEmpty }
    }

    private static func parseCandidateAlignmentSegments(
        text: String?,
        segments: [String]?,
        lemma: String
    ) -> [[[String]]] {
        var candidates: [[[String]]] = []

        if let segments, !segments.isEmpty {
            let parsed = segments.map(tokenizeAlignmentSegmentWords).filter { !$0.isEmpty }
            if parsed.reduce(0, { $0 + $1.count }) >= 2 {
                candidates.append(parsed)
            }
        } else if let text {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let pieces: [String]
                if trimmed.contains("...") || trimmed.contains("…") {
                    pieces = trimmed
                        .replacingOccurrences(of: "…", with: "...")
                        .components(separatedBy: "...")
                } else {
                    pieces = [trimmed]
                }
                let parsed = pieces.map(tokenizeAlignmentSegmentWords).filter { !$0.isEmpty }
                if parsed.reduce(0, { $0 + $1.count }) >= 2 {
                    candidates.append(parsed)
                }
            }
        }

        let normLemma = PhraseNormalizer.normalize(lemma)
        if !normLemma.isEmpty {
            let lemmaSegs = PhraseNormalizer.discontinuousSegments(of: normLemma)
            if lemmaSegs.reduce(0, { $0 + $1.count }) >= 2,
               !candidates.contains(where: { $0 == lemmaSegs }) {
                candidates.append(lemmaSegs)
            }
        }

        return candidates
    }

    static func alignPhraseTextToWordPositions(
        text: String?,
        segments: [String]?,
        lemma: String,
        in words: [TextToken],
        excluding claimedRanges: Set<[Int]> = [],
        resolveLemma: (String) -> String
    ) -> [Int]? {
        let candidates = parseCandidateAlignmentSegments(text: text, segments: segments, lemma: lemma)
        for segs in candidates {
            if let aligned = alignPhraseSegmentsToWordPositions(
                segments: segs,
                in: words,
                excluding: claimedRanges,
                maxBridgeWords: 10,
                resolveLemma: resolveLemma
            ) {
                return aligned
            }
        }
        return nil
    }

    static func alignPhraseSegmentsToWordPositions(
        segments: [[String]],
        in words: [TextToken],
        excluding claimedRanges: Set<[Int]> = [],
        maxBridgeWords: Int = 10,
        resolveLemma: (String) -> String
    ) -> [Int]? {
        let totalSegmentWords = segments.reduce(0) { $0 + $1.count }
        guard !segments.isEmpty, totalSegmentWords >= 2, words.count >= totalSegmentWords else {
            return nil
        }

        let wordNorms = words.map { $0.normalizedWord ?? WordTokenizer.normalizeSurfaceWord($0.text) }
        var cachedWordLemmas: [String]? = nil
        func getWordLemmas() -> [String] {
            if let existing = cachedWordLemmas { return existing }
            let computed = wordNorms.map(resolveLemma)
            cachedWordLemmas = computed
            return computed
        }

        func findStarts(for segWords: [String], exactOnly: Bool) -> [Int] {
            let k = segWords.count
            guard k > 0, k <= wordNorms.count else { return [] }
            var starts: [Int] = []
            if exactOnly {
                for start in 0...(wordNorms.count - k) {
                    var matched = true
                    for offset in 0..<k {
                        if wordNorms[start + offset] != segWords[offset] {
                            matched = false
                            break
                        }
                    }
                    if matched { starts.append(start) }
                }
            } else {
                let segLemmas = segWords.map(resolveLemma)
                let wLemmas = getWordLemmas()
                for start in 0...(wordNorms.count - k) {
                    var matched = true
                    for offset in 0..<k {
                        if wordNorms[start + offset] != segWords[offset]
                            && wLemmas[start + offset] != segLemmas[offset] {
                            matched = false
                            break
                        }
                    }
                    if matched { starts.append(start) }
                }
            }
            return starts
        }

        if segments.count == 1 {
            let seg = segments[0]
            let k = seg.count
            for exactOnly in [true, false] {
                for start in findStarts(for: seg, exactOnly: exactOnly) {
                    let candidate = Array(start..<(start + k))
                    if !claimedRanges.contains(candidate) {
                        return candidate
                    }
                }
            }
            return nil
        }

        func findBestChain(exactOnly: Bool) -> [Int]? {
            var startsPerSeg: [[Int]] = []
            startsPerSeg.reserveCapacity(segments.count)
            for seg in segments {
                let starts = findStarts(for: seg, exactOnly: exactOnly)
                guard !starts.isEmpty else { return nil }
                startsPerSeg.append(starts)
            }

            var bestPositions: [Int]? = nil
            var bestSpan = Int.max
            var visitedNodes = 0
            let maxVisitedNodes = 512
            var chosenStarts: [Int] = []
            chosenStarts.reserveCapacity(segments.count)

            func dfs(segIdx: Int, prevEndExclusive: Int) {
                guard visitedNodes < maxVisitedNodes else { return }
                visitedNodes += 1

                if segIdx == segments.count {
                    var positions: [Int] = []
                    positions.reserveCapacity(totalSegmentWords)
                    for (idx, start) in chosenStarts.enumerated() {
                        positions.append(contentsOf: start..<(start + segments[idx].count))
                    }
                    guard !claimedRanges.contains(positions),
                          let first = positions.first,
                          let last = positions.last else {
                        return
                    }
                    let span = last - first
                    if span < bestSpan
                        || (span == bestSpan && first < (bestPositions?.first ?? Int.max)) {
                        bestSpan = span
                        bestPositions = positions
                    }
                    return
                }

                let segLen = segments[segIdx].count
                for start in startsPerSeg[segIdx] {
                    if segIdx > 0 {
                        let gap = start - prevEndExclusive
                        if gap < 0 { continue }
                        if gap > maxBridgeWords { break }
                    }
                    chosenStarts.append(start)
                    dfs(segIdx: segIdx + 1, prevEndExclusive: start + segLen)
                    chosenStarts.removeLast()
                }
            }

            dfs(segIdx: 0, prevEndExclusive: 0)
            return bestPositions
        }

        if let exact = findBestChain(exactOnly: true) {
            return exact
        }
        return findBestChain(exactOnly: false)
    }

    static func mergeSavedProtectedPhrases(
        _ savedProtected: [DetectedPhrase],
        into basePhrases: [DetectedPhrase]
    ) -> [DetectedPhrase] {
        guard !savedProtected.isEmpty else { return basePhrases }
        var merged = basePhrases
        var coveredPositions = Set(basePhrases.map {
            "\($0.focusIndex)::\($0.wordPositions.map(String.init).joined(separator: ","))"
        })

        for saved in savedProtected {
            let posKey = "\(saved.focusIndex)::\(saved.wordPositions.map(String.init).joined(separator: ","))"
            if coveredPositions.contains(posKey) {
                continue
            }
            merged.append(saved)
            coveredPositions.insert(posKey)
        }
        return merged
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
            let fullTokens = tokenize(unit: unit)
            let words: [TextToken]
            if let cachedWords = wordTokensByUnit[unit.index] {
                words = cachedWords
            } else {
                let tokenized = fullTokens.filter(\.isWord)
                wordTokensByUnit[unit.index] = tokenized
                words = tokenized
            }
            guard !words.isEmpty else { continue }

            let layer1 = (try? detectLayer1Phrases(focusIndex: unit.index, tokens: fullTokens)) ?? (all: [], savedProtected: [])
            var seenCandLemmas: Set<String> = []
            let candidateLabels = layer1.all.compactMap { phrase -> String? in
                seenCandLemmas.insert(phrase.lemma).inserted ? phrase.lemma : nil
            }
            if candidateLabels.isEmpty {
                sentenceLines.append("[\(unit.index)] \(unit.text)")
            } else {
                let formatted = candidateLabels.map { "\"\($0)\"" }.joined(separator: ", ")
                sentenceLines.append("[\(unit.index)] \(unit.text)\nOffline candidates: \(formatted)")
            }
        }

        let blockText = sentenceLines.joined(separator: "\n")
        let systemPrompt = """
        You are an English phrase and idiom detector and auditor for an English reading app.
        For each sentence below:
        1. Audit any listed Offline candidates: keep genuine contextual phrases, phrasal verbs, fixed collocations, or idioms, and discard literal/non-idiomatic false positives in that sentence.
        2. Add any genuine multi-word English phrases, phrasal verbs, fixed collocations, or idioms missed by the offline candidates, including discontinuous phrases with intervening objects/modifiers (e.g. "take ... for granted").
        3. Do NOT include proper nouns, ordinary free noun phrases, or single words.
        4. Do NOT count token indices. Return ONLY "focus_index", the exact matched surface text from the sentence ("text" for continuous phrases, or "segments" array of exact surface pieces in order for discontinuous phrases), and normalized "lemma" (using "..." for discontinuous gaps).
        Respond strictly in JSON:
        {"phrases":[{"focus_index":0,"text":"take in","lemma":"take in"},{"focus_index":2,"segments":["took","for granted"],"lemma":"take ... for granted"}]}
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
                maxOutputTokens: 2048,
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
            modelId: response.modelId,
            resolveLemma: { self.resolvePhraseWordLemma(for: $0) }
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
        var savedProtectedForRange: [DetectedPhrase] = []
        for idx in range where idx >= 0 && idx < article.focusUnits.count {
            let unit = article.focusUnits[idx]
            let tokens = tokenize(unit: unit)
            let (_, saved) = try detectLayer1Phrases(focusIndex: unit.index, tokens: tokens)
            savedProtectedForRange.append(contentsOf: saved)
        }
        let protectedPhrases = Self.mergeSavedProtectedPhrases(savedProtectedForRange, into: phrases)

        _ = try userDB.upsertPhraseScanChunk(ArticlePhraseScanChunk(
            articleId: article.id,
            chunkStartIndex: range.lowerBound,
            chunkEndIndex: range.upperBound,
            phrases: protectedPhrases,
            provider: response.provider.rawValue,
            modelId: response.modelId,
            cacheVersion: AICacheVersion.phraseTarget,
            updatedAt: aiOrchestrator.currentDate,
            lang: article.lang
        ))
        phraseFailureStore.clear(for: article.id, overlapping: range)
        return ArticlePhraseScanOutcome(
            phrases: protectedPhrases,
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
        modelId: String,
        resolveLemma: (String) -> String = { ReadingService.fallbackAlignmentLemma(for: $0) }
    ) -> [DetectedPhrase] {
        switch parseDetectedPhrasesResult(
            raw: raw,
            validFocusRange: validFocusRange,
            wordTokensByUnit: wordTokensByUnit,
            provider: provider,
            modelId: modelId,
            resolveLemma: resolveLemma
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
        modelId: String,
        resolveLemma: (String) -> String = { ReadingService.fallbackAlignmentLemma(for: $0) }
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
        var claimedByFocusAndKey: [String: Set<[Int]>] = [:]
        var results: [DetectedPhrase] = []

        for item in rawItems {
            guard let focusIndex = jsonInt(in: item, keys: ["focus_index", "focusIndex"]),
                  validFocusRange.contains(focusIndex),
                  let words = wordTokensByUnit[focusIndex],
                  !words.isEmpty else {
                continue
            }

            let rawSegments: [String]? = (item["segments"] as? [Any])
                .map { arr in
                    arr.compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                }
                .flatMap { $0.isEmpty ? nil : $0 }

            let rawText: String? = ["text", "span", "surface", "matched_text", "matchedText"]
                .compactMap { (item[$0] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }

            let rawLemma = ((item["lemma"] as? String) ?? (item["phrase"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            let hasTextOrSegments = (rawSegments != nil) || (rawText != nil)
            let hasExplicitWordPositionsKey = item["word_positions"] != nil || item["wordPositions"] != nil

            let normalizedClaimKey: String = {
                if !rawLemma.isEmpty {
                    let norm = PhraseNormalizer.normalize(rawLemma)
                    if !norm.isEmpty { return "\(focusIndex)::\(norm)" }
                }
                if let rawText { return "\(focusIndex)::\(rawText.lowercased())" }
                if let rawSegments { return "\(focusIndex)::\(rawSegments.joined(separator: " ... ").lowercased())" }
                return "\(focusIndex)::"
            }()

            let validPositions: [Int]
            if hasTextOrSegments {
                let claimed = claimedByFocusAndKey[normalizedClaimKey] ?? []
                guard let aligned = alignPhraseTextToWordPositions(
                    text: rawText,
                    segments: rawSegments,
                    lemma: rawLemma,
                    in: words,
                    excluding: claimed,
                    resolveLemma: resolveLemma
                ), aligned.count >= 2 else {
                    continue
                }
                validPositions = aligned
            } else if hasExplicitWordPositionsKey {
                // Backward-compatible legacy fallback when payload provides explicit word_positions without text/segments
                let rawPositions = jsonIntArray(in: item, keys: ["word_positions", "wordPositions"])
                let filtered = Array(Set(rawPositions.filter { $0 >= 0 && $0 < words.count })).sorted()
                guard filtered.count >= 2 else { continue }
                validPositions = filtered
            } else if !rawLemma.isEmpty {
                let claimed = claimedByFocusAndKey[normalizedClaimKey] ?? []
                guard let aligned = alignPhraseTextToWordPositions(
                    text: nil,
                    segments: nil,
                    lemma: rawLemma,
                    in: words,
                    excluding: claimed,
                    resolveLemma: resolveLemma
                ), aligned.count >= 2 else {
                    continue
                }
                validPositions = aligned
            } else {
                continue
            }

            let bridge = PhraseNormalizer.computeBridgePositions(for: validPositions)
            let explicitDisc = (item["is_discontinuous"] as? Bool) ?? (item["isDiscontinuous"] as? Bool)
            let isDiscontinuous: Bool
            if hasTextOrSegments {
                isDiscontinuous = !bridge.isEmpty
                    || (rawSegments?.count ?? 0) >= 2
                    || PhraseNormalizer.isDiscontinuousPattern(rawLemma)
            } else {
                isDiscontinuous = explicitDisc ?? (!bridge.isEmpty || PhraseNormalizer.isDiscontinuousPattern(rawLemma))
            }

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
                if let trimmedDisplay = rawDisplay?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmedDisplay.isEmpty {
                    displayForm = trimmedDisplay
                } else if let rawText, !rawText.isEmpty {
                    displayForm = rawText
                } else {
                    displayForm = derivedLemma
                }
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
            claimedByFocusAndKey[normalizedClaimKey, default: []].insert(validPositions)
            if seenIds.insert(phrase.id).inserted {
                results.append(phrase)
            }
        }

        return .valid(results)
    }

    // MARK: - Unified Tap Arbitration (ADR-0008: Proper Noun > Longest Phrase > Coreference > Word)

    public struct ResolvedTapPhrase: Equatable, Sendable {
        public let phrase: DetectedPhrase
        public let tokenIds: [Int]
        public let bridgeTokenIds: [Int]

        public init(phrase: DetectedPhrase, tokenIds: [Int], bridgeTokenIds: [Int]) {
            self.phrase = phrase
            self.tokenIds = tokenIds
            self.bridgeTokenIds = bridgeTokenIds
        }
    }

    /// Resolves the longest phrase covering `tappedWordIndex` in `tokens`, using the authoritative
    /// `"7-4"` AI cache (+ permanently protected saved phrases) when available and enabled, or
    /// 0ms Layer 1 (offline dictionary + user-saved phrases) otherwise.
    public func resolveBestPhraseForTap(
        articleId: String,
        focusIndex: Int,
        tokens: [TextToken],
        tappedWordIndex: Int
    ) throws -> ResolvedTapPhrase? {
        let wordTokens = tokens.filter(\.isWord)
        guard tappedWordIndex >= 0 && tappedWordIndex < wordTokens.count else { return nil }
        let config = try getAISettingsConfig()
        return try resolveBestPhraseForTap(
            articleId: articleId,
            focusIndex: focusIndex,
            tokens: tokens,
            wordTokens: wordTokens,
            tappedWordIndex: tappedWordIndex,
            config: config
        )
    }

    private func resolveBestPhraseForTap(
        articleId: String,
        focusIndex: Int,
        tokens: [TextToken],
        wordTokens: [TextToken],
        tappedWordIndex: Int,
        config: AISettingsConfig
    ) throws -> ResolvedTapPhrase? {
        let unitPhrases: [DetectedPhrase]
        if config.isFeatureEffectiveEnabled(.phraseDetection),
           try hasUpToDatePhraseCache(articleId: articleId, focusIndex: focusIndex) {
            let cached = try cachedPhrases(articleId: articleId, focusIndex: focusIndex)
            let (_, savedProtected) = try detectLayer1Phrases(focusIndex: focusIndex, tokens: tokens)
            unitPhrases = Self.mergeSavedProtectedPhrases(savedProtected, into: cached)
        } else {
            unitPhrases = try detectLayer1Phrases(focusIndex: focusIndex, tokens: tokens).all
        }

        let matching = unitPhrases.filter { $0.wordPositions.contains(tappedWordIndex) }
        guard let winner = matching.sorted(by: { lhs, rhs in
            if lhs.wordPositions.count != rhs.wordPositions.count {
                return lhs.wordPositions.count > rhs.wordPositions.count
            }
            let lhsSpan = (lhs.wordPositions.last ?? 0) - (lhs.wordPositions.first ?? 0)
            let rhsSpan = (rhs.wordPositions.last ?? 0) - (rhs.wordPositions.first ?? 0)
            if lhsSpan != rhsSpan { return lhsSpan > rhsSpan }
            if lhs.isLayer1Saved != rhs.isLayer1Saved { return lhs.isLayer1Saved }
            return (lhs.wordPositions.first ?? 0) < (rhs.wordPositions.first ?? 0)
        }).first else {
            return nil
        }

        let tokenIds = winner.wordPositions.compactMap { pos in
            (pos >= 0 && pos < wordTokens.count) ? wordTokens[pos].id : nil
        }
        guard !tokenIds.isEmpty else { return nil }
        let bridgeTokenIds = winner.bridgePositions.compactMap { pos in
            (pos >= 0 && pos < wordTokens.count) ? wordTokens[pos].id : nil
        }
        return ResolvedTapPhrase(phrase: winner, tokenIds: tokenIds, bridgeTokenIds: bridgeTokenIds)
    }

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

        // 2. Second priority: Longest matching phrase
        //    - When AI phrase detection is enabled AND up-to-date "7-4" cache exists:
        //      use authoritative AI cache merged with current saved-protected phrases.
        //    - Otherwise (not yet scanned, stale "3-2" cache, offline, no AI key, or AI toggle OFF):
        //      run 0ms Layer 1 (offline dictionary + user-saved phrases).
        let resolvedPhrase = try resolveBestPhraseForTap(
            articleId: articleId,
            focusIndex: focusIndex,
            tokens: tokens,
            wordTokens: wordTokens,
            tappedWordIndex: tappedWordIndex,
            config: config
        )
        let bestPhrase = resolvedPhrase?.phrase
        let bestPhraseTokenIds = resolvedPhrase?.tokenIds ?? []
        let bestPhraseBridgeTokenIds = resolvedPhrase?.bridgeTokenIds ?? []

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
            maxOutputTokens: 1024,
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
