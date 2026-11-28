import Foundation

/// Unified pure-Swift facade powering all Phase 1 reading, lookup, vocab, translation, speech, and backup flows.
public final class ReadingService: @unchecked Sendable {
    private let userDB: UserDatabase
    private let referenceDictionary: ReferenceDictionary?
    private let adapterLock = NSLock()
    private var _translator: (any SentenceTranslating)?
    private var _speaker: (any SpeechSpeaking)?

    public init(
        userDBPath: String,
        referenceDBPath: String? = nil,
        translator: (any SentenceTranslating)? = nil,
        speaker: (any SpeechSpeaking)? = nil
    ) throws {
        self.userDB = try UserDatabase(path: userDBPath)
        if let referenceDBPath {
            self.referenceDictionary = try ReferenceDictionary(path: referenceDBPath)
        } else {
            self.referenceDictionary = nil
        }
        self._translator = translator
        self._speaker = speaker
    }

    public init(
        userDB: UserDatabase,
        referenceDictionary: ReferenceDictionary? = nil,
        translator: (any SentenceTranslating)? = nil,
        speaker: (any SpeechSpeaking)? = nil
    ) {
        self.userDB = userDB
        self.referenceDictionary = referenceDictionary
        self._translator = translator
        self._speaker = speaker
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

    // MARK: - Articles & Focus Units (#1, #3)

    public func splitArticle(rawBody: String) -> [[String]] {
        ArticleSplitter.splitArticle(rawBody: rawBody)
    }

    public func countSentences(rawBody: String) -> Int {
        ArticleSplitter.countSentences(rawBody: rawBody)
    }

    @discardableResult
    public func importArticle(title: String?, rawBody: String, now: Date = Date()) throws -> Article {
        let trimmedBody = rawBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBody.isEmpty else {
            throw ReadingCoreError.invalidInput("Article body cannot be empty.")
        }

        let paragraphs = ArticleSplitter.splitArticle(rawBody: trimmedBody)
        let sentenceCount = paragraphs.reduce(0) { $0 + $1.count }
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedTitle = trimmedTitle.isEmpty
            ? ArticleSplitter.extractTitle(from: trimmedBody, paragraphs: paragraphs)
            : trimmedTitle

        let article = Article(
            id: UUID().uuidString,
            title: resolvedTitle,
            rawBody: trimmedBody,
            paragraphs: paragraphs,
            sentenceCount: sentenceCount,
            farthestFocusIndex: 0,
            lastFocusIndex: 0,
            createdAt: now,
            updatedAt: now,
            lang: "en"
        )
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
            lang: existing.lang
        )
    }

    public func deleteArticle(id: String) throws {
        try userDB.deleteArticle(id: id)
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

    public func tokenize(_ text: String) -> [TextToken] {
        WordTokenizer.tokenize(text)
    }

    public func resolveLemma(for surfaceForm: String) -> (lemma: String, inflectionLabel: String?) {
        if let referenceDictionary {
            return referenceDictionary.resolveSurfaceForm(surfaceForm)
        }
        return (WordTokenizer.normalizeSurfaceWord(surfaceForm), nil)
    }

    public func lookupWord(surfaceForm: String, preferProperNoun: Bool? = nil) throws -> WordLookupResult {
        let trimmed = surfaceForm.trimmingCharacters(in: .whitespacesAndNewlines)
        let (lemma, inflectionLabel) = resolveLemma(for: trimmed)

        let rawDictEntry = referenceDictionary?.entry(forLemma: lemma)
        let generalEntry = try userDB.fetchVocabEntry(lemma: lemma, isProperNoun: false)
        let properNounEntry = try userDB.fetchVocabEntry(lemma: lemma, isProperNoun: true)

        let isIgnored = generalEntry?.entryKind == .ignored
        let extendedSourceLemma = generalEntry?.entryKind == .extended ? generalEntry?.extendedSourceLemma : nil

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
                )
            )
        }

        let counterpartInfo = makeCounterpartItem(
            lemma: lemma,
            viewingProperNoun: showingProperNoun,
            generalEntry: generalEntry,
            properNounEntry: properNounEntry,
            dictEntry: rawDictEntry
        )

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
            showingProperNoun: showingProperNoun
        )
    }

    // MARK: - Vocab Collection, Familiarity, Proper Nouns & Ignored (#6, #7)

    @discardableResult
    public func collectActiveWord(lemma: String, displayForm: String? = nil, now: Date = Date()) throws -> VocabEntry {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else {
            throw ReadingCoreError.invalidInput("Lemma cannot be empty.")
        }
        let resolvedDisplay = (displayForm?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? normalized

        return try userDB.inTransaction {
            let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            let familiarity: Familiarity = (existing?.entryKind == .active)
                ? (existing?.familiarity ?? .unknown)
                : .unknown

            let candidate = VocabEntry(
                id: existing?.id ?? UUID().uuidString,
                lemma: normalized,
                displayForm: resolvedDisplay,
                isProperNoun: false,
                entryKind: .active,
                familiarity: familiarity,
                properNote: "",
                extendedSourceLemma: nil,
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

                    let existingTarget = try userDB.fetchVocabEntry(lemma: targetLemma, isProperNoun: false)
                    let targetEntry: VocabEntry

                    if let existingTarget {
                        // Do not overwrite active or ignored entries.
                        if existingTarget.entryKind == .ignored {
                            continue
                        }
                        targetEntry = existingTarget
                    } else {
                        let extendedCandidate = VocabEntry(
                            id: UUID().uuidString,
                            lemma: targetLemma,
                            displayForm: targetLemma,
                            isProperNoun: false,
                            entryKind: .extended,
                            familiarity: nil,
                            properNote: "",
                            extendedSourceLemma: normalized,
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
    public func setFamiliarity(lemma: String, familiarity: Familiarity, now: Date = Date()) throws -> VocabEntry {
        let normalized = lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else {
            throw ReadingCoreError.invalidInput("Lemma cannot be empty.")
        }

        return try userDB.inTransaction {
            let existing = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            if existing == nil || existing?.entryKind != .active {
                // Collect first so extended words and relations are created consistently, then apply requested familiarity.
                let collected = try collectActiveWord(lemma: normalized, displayForm: existing?.displayForm, now: now)
                if familiarity == .unknown {
                    return collected
                }
            }

            let current = try userDB.fetchVocabEntry(lemma: normalized, isProperNoun: false)
            let updated = VocabEntry(
                id: current?.id ?? UUID().uuidString,
                lemma: normalized,
                displayForm: current?.displayForm ?? normalized,
                isProperNoun: false,
                entryKind: .active,
                familiarity: familiarity,
                properNote: "",
                extendedSourceLemma: nil,
                createdAt: current?.createdAt ?? now,
                updatedAt: now
            )
            return try userDB.upsertVocabEntry(updated)
        }
    }

    @discardableResult
    public func markAsProperNoun(
        lemma: String,
        displayForm: String,
        note: String = "",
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
                let resolved = resolveLemma(for: token.text).lemma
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
        return result
    }

    // MARK: - Vocab Library, Source Sentences & Bidirectional Details (#8)

    public func vocabCounts() throws -> VocabFilterCounts {
        let entries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        var unknown = 0
        var learning = 0
        var mastered = 0
        var extended = 0
        var properNoun = 0

        for entry in entries {
            switch entry.entryKind {
            case .active:
                switch entry.familiarity ?? .unknown {
                case .unknown: unknown += 1
                case .learning: learning += 1
                case .mastered: mastered += 1
                }
            case .extended:
                extended += 1
            case .properNoun:
                properNoun += 1
            case .ignored:
                break
            }
        }

        return VocabFilterCounts(
            all: unknown + learning + mastered + extended + properNoun,
            unknown: unknown,
            learning: learning,
            mastered: mastered,
            extended: extended,
            properNoun: properNoun
        )
    }

    public func listVocab(filter: VocabFilter = .all, searchQuery: String = "") throws -> [VocabSummaryItem] {
        let entries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        var items: [VocabSummaryItem] = []
        items.reserveCapacity(entries.count)

        for entry in entries {
            guard matchesFilter(entry, filter: filter) else { continue }

            let dictEntry = referenceDictionary?.entry(forLemma: entry.lemma)
            let zhBrief: String
            let primaryPos: String

            if entry.isProperNoun {
                zhBrief = entry.properNote.isEmpty ? (dictEntry?.zhBrief ?? "") : entry.properNote
                primaryPos = "專"
            } else {
                zhBrief = dictEntry?.zhBrief ?? ""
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
                    updatedAt: entry.updatedAt
                )
            )
        }

        return items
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

        let rawDict = referenceDictionary?.entry(forLemma: normalized)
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
                relatedGroups: mergedGroups
            )
        }

        let sourceSentences = try findSourceSentences(forLemma: normalized)
        let displayForm = entry?.displayForm ?? rawDict?.lemma ?? normalized

        return VocabDetail(
            lemma: normalized,
            displayForm: displayForm,
            isProperNoun: isProperNoun,
            entry: entry,
            dictionaryEntry: enrichedDict,
            sourceSentences: sourceSentences,
            relatedGroups: mergedGroups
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
            case .extended:
                return showExtendedHighlights ? .extended : .none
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
        case .extended:
            return entry.entryKind == .extended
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

    private func findSourceSentences(forLemma targetLemma: String) throws -> [SourceSentenceMatch] {
        let articles = try userDB.fetchArticles()
        var matches: [SourceSentenceMatch] = []
        var resolutionCache: [String: String] = [:]

        for article in articles {
            for unit in article.focusUnits {
                let tokens = WordTokenizer.tokenize(unit.text)
                var matchedForms: [String] = []

                for token in tokens where token.isWord {
                    let norm = token.normalizedWord ?? WordTokenizer.normalizeSurfaceWord(token.text)
                    let resolved: String
                    if let cached = resolutionCache[norm] {
                        resolved = cached
                    } else {
                        let r = resolveLemma(for: token.text).lemma
                        resolutionCache[norm] = r
                        resolved = r
                    }
                    if resolved == targetLemma {
                        matchedForms.append(token.text)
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
