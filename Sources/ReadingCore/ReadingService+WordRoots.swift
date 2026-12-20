import Foundation

// MARK: - Offline Word-Root Breakdown & Cognate Grouping (Phase 6-1, #128)

extension ReadingService {
    /// Returns the offline word-root breakdown for `lemma` (`decomposable` or `free_root`),
    /// or `nil` for `opaque_or_atomic`, missing words, or legacy databases without word-root tables.
    public func wordRootBreakdown(forLemma lemma: String) -> WordRootBreakdown? {
        referenceDictionary?.wordRootBreakdown(forLemma: lemma)
    }

    /// Batch-checks which lemmas are classified as `free_root` (本身即字根) with zero N+1 queries.
    public func freeRootLemmas(in lemmas: [String]) -> Set<String> {
        referenceDictionary?.freeRootLemmas(forLemmas: lemmas) ?? []
    }

    /// Returns offline affix metadata by `affixId`, or `nil` when missing or on legacy databases.
    public func affixInfo(forAffixId affixId: String) -> WordAffixInfo? {
        referenceDictionary?.affixInfo(forAffixId: affixId)
    }

    /// Builds the offline affix detail & representative words group for `affixId`:
    /// - Automatically merges all spelling variants sharing `affixId` (e.g. `-ic` / `-ical` / `-tic`).
    /// - Excludes `excludingLemma` and `.ignored` words.
    /// - Splits into `savedExamples` (familiarity sorted, max 6) and `dictionaryExamples` (wordFreq DESC, max 6).
    public func wordAffixDetail(
        forAffixId affixId: String,
        surface: String? = nil,
        excludingLemma: String? = nil
    ) throws -> WordAffixDetailGroup? {
        guard let refDict = referenceDictionary,
              refDict.supportsWordRoots,
              let affix = refDict.affixInfo(forAffixId: affixId) else {
            return nil
        }

        let excludedKey = excludingLemma?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rawExamples = refDict.affixExamples(forAffixId: affix.affixId)
            .filter { $0.lemma != excludedKey }

        let (saved, uncollected) = try partitionAndSortCognates(rawExamples)
        let resolvedSurface = surface.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            ?? affix.canonicalForm

        return WordAffixDetailGroup(
            affix: affix,
            displaySurface: resolvedSurface,
            savedExamples: Array(saved.prefix(WordAffixDetailGroup.maxSavedExamples)),
            dictionaryExamples: Array(uncollected.prefix(WordAffixDetailGroup.maxDictionaryExamples))
        )
    }

    /// Builds the same-spelling cognate group for `allomorphId`, cross-referenced with the user's vocab library:
    /// - Excludes `excludingLemma` (the currently viewed word) and any lemma marked `.ignored`.
    /// - Splits remaining cognates into `savedCognates` (sorted Mastered -> Learning -> Unknown -> CramStaged -> Extended -> Proper,
    ///   then wordFreq DESC, lemma ASC) and `dictionaryCognates` (uncollected words sorted wordFreq DESC, lemma ASC).
    /// - Includes all active allomorphs in the same etymological family (`familyAllomorphs`).
    public func wordRootCognateGroup(
        forAllomorphId allomorphId: String,
        excludingLemma: String? = nil
    ) throws -> WordRootCognateGroup? {
        guard let refDict = referenceDictionary,
              refDict.supportsWordRoots,
              let allomorph = refDict.rootAllomorph(forAllomorphId: allomorphId),
              let root = refDict.rootInfo(forRootId: allomorph.rootId) else {
            return nil
        }

        let excludedKey = excludingLemma?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rawCognates = refDict.cognates(forAllomorphId: allomorph.allomorphId)
            .filter { $0.lemma != excludedKey }

        let (saved, uncollected) = try partitionAndSortCognates(rawCognates)
        let familyAllomorphs = refDict.activeFamilyAllomorphs(forFamilyId: allomorph.familyId)

        return WordRootCognateGroup(
            root: root,
            allomorph: allomorph,
            savedCognates: saved,
            dictionaryCognates: uncollected,
            familyAllomorphs: familyAllomorphs
        )
    }

    private func partitionAndSortCognates(
        _ rawRecords: [WordRootCognateRecord]
    ) throws -> (saved: [SavedRootCognateItem], uncollected: [WordRootCognateRecord]) {
        let candidateLemmas = rawRecords.map(\.lemma)
        let userEntries = try userDB.fetchVocabEntries(forLemmas: candidateLemmas)

        // Index user entries by lemma, preferring general entries over proper-noun entries.
        var generalByLemma: [String: VocabEntry] = [:]
        var properByLemma: [String: VocabEntry] = [:]
        for entry in userEntries {
            let key = entry.lemma.lowercased()
            if entry.isProperNoun {
                properByLemma[key] = entry
            } else {
                generalByLemma[key] = entry
            }
        }

        var saved: [SavedRootCognateItem] = []
        var uncollected: [WordRootCognateRecord] = []

        for record in rawRecords {
            let key = record.lemma
            if let general = generalByLemma[key] {
                if general.entryKind == .ignored {
                    continue
                }
                saved.append(
                    SavedRootCognateItem(
                        lemma: key,
                        displayForm: general.displayForm,
                        isProperNoun: false,
                        zhBrief: record.zhBrief,
                        primaryPos: record.primaryPos,
                        entryKind: general.entryKind,
                        familiarity: general.familiarity,
                        wordFreq: record.wordFreq
                    )
                )
            } else if let proper = properByLemma[key], proper.entryKind != .ignored {
                saved.append(
                    SavedRootCognateItem(
                        lemma: key,
                        displayForm: proper.displayForm,
                        isProperNoun: true,
                        zhBrief: proper.properNote.isEmpty ? record.zhBrief : proper.properNote,
                        primaryPos: record.primaryPos,
                        entryKind: proper.entryKind,
                        familiarity: proper.familiarity,
                        wordFreq: record.wordFreq
                    )
                )
            } else {
                uncollected.append(record)
            }
        }

        saved.sort { lhs, rhs in
            let lRank = Self.savedCognateSortRank(entryKind: lhs.entryKind, familiarity: lhs.familiarity)
            let rRank = Self.savedCognateSortRank(entryKind: rhs.entryKind, familiarity: rhs.familiarity)
            if lRank != rRank { return lRank < rRank }
            if lhs.wordFreq != rhs.wordFreq { return lhs.wordFreq > rhs.wordFreq }
            return lhs.lemma < rhs.lemma
        }

        return (saved, uncollected)
    }

    private static func savedCognateSortRank(entryKind: VocabEntryKind, familiarity: Familiarity?) -> Int {
        switch entryKind {
        case .active:
            switch familiarity ?? .unknown {
            case .mastered: return 0
            case .learning: return 1
            case .unknown: return 2
            }
        case .cramStaged:
            return 3
        case .posFamily, .related:
            return 4
        case .properNoun:
            return 5
        case .ignored:
            return 6
        }
    }
}
