import Foundation

// MARK: - Offline Word-Root Models (Phase 6-1, ADR-0011)

public enum WordMorphemeClassification: String, Codable, Hashable, Sendable {
    case decomposable
    case freeRoot = "free_root"
    case opaqueOrAtomic = "opaque_or_atomic"
}

public enum WordMorphemeSegmentKind: String, Codable, Hashable, Sendable {
    case prefix
    case root
    case suffix
}

public struct WordMorphemeSegment: Identifiable, Codable, Hashable, Sendable {
    public var id: String { "\(kind.rawValue)#\(morphemeId)#\(allomorphId ?? "")#\(surface)" }
    public let kind: WordMorphemeSegmentKind
    public let morphemeId: String
    public let allomorphId: String?
    public let surface: String
    public let meaningZh: String

    private enum CodingKeys: String, CodingKey {
        case kind
        case morphemeId = "morpheme_id"
        case allomorphId = "allomorph_id"
        case surface
        case meaningZh = "meaning_zh"
    }

    public init(
        kind: WordMorphemeSegmentKind,
        morphemeId: String,
        allomorphId: String? = nil,
        surface: String,
        meaningZh: String
    ) {
        self.kind = kind
        self.morphemeId = morphemeId
        self.allomorphId = allomorphId
        self.surface = surface
        self.meaningZh = meaningZh
    }
}

public struct WordRootInfo: Identifiable, Hashable, Sendable {
    public var id: String { rootId }
    public let rootId: String
    public let familyId: String
    public let canonicalForm: String
    public let origin: String
    public let coreMeaningZh: String
    public let allMeaningsZh: [String]
    public let explanationZh: String
    public let meaningEn: String
    public let etymologyNote: String

    public init(
        rootId: String,
        familyId: String,
        canonicalForm: String,
        origin: String = "",
        coreMeaningZh: String,
        allMeaningsZh: [String] = [],
        explanationZh: String = "",
        meaningEn: String = "",
        etymologyNote: String = ""
    ) {
        self.rootId = rootId
        self.familyId = familyId
        self.canonicalForm = canonicalForm
        self.origin = origin
        self.coreMeaningZh = coreMeaningZh
        self.allMeaningsZh = allMeaningsZh
        self.explanationZh = explanationZh
        self.meaningEn = meaningEn
        self.etymologyNote = etymologyNote
    }

    /// Traditional Chinese display label for the root's etymological origin (e.g. "Latin" -> "拉丁語").
    public var originDisplayZh: String {
        WordMorphemeOriginFormatter.displayZh(for: origin)
    }

    /// Concise origin + first etymon display for `free_root` origin chip (e.g. "拉丁語 portare").
    public var originChipDisplayZh: String {
        let baseOrigin = originDisplayZh
        guard !baseOrigin.isEmpty else { return "" }
        guard let etymon = firstCleanEtymon else { return baseOrigin }
        return "\(baseOrigin) \(etymon)"
    }

    private var firstCleanEtymon: String? {
        var text = etymologyNote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        // Strip leading English language prefix if present (e.g. "Latin portare (carry)" -> "portare (carry)")
        for prefix in ["Old English ", "Middle English ", "Old French ", "Latin ", "Greek ", "French ", "German ", "English "] {
            if text.lowercased().hasPrefix(prefix.lowercased()) {
                text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        // Take first token before delimiters (, / ; ( ~ whitespace)
        let delimiters = CharacterSet(charactersIn: " ,/;(~")
        let token = text.components(separatedBy: delimiters).first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard token.count >= 2, token.count <= 18,
              token.unicodeScalars.allSatisfy({ CharacterSet.letters.contains($0) || $0 == "-" }) else {
            return nil
        }
        return token
    }
}

public struct WordRootAllomorph: Identifiable, Hashable, Sendable {
    public var id: String { allomorphId }
    public let allomorphId: String
    public let rootId: String
    public let familyId: String
    public let surfaceForm: String
    public let isCanonical: Bool
    public let noteZh: String
    public let activeWordCount: Int
    public let sampleLemmas: [String]

    public init(
        allomorphId: String,
        rootId: String,
        familyId: String,
        surfaceForm: String,
        isCanonical: Bool = false,
        noteZh: String = "",
        activeWordCount: Int = 0,
        sampleLemmas: [String] = []
    ) {
        self.allomorphId = allomorphId
        self.rootId = rootId
        self.familyId = familyId
        self.surfaceForm = surfaceForm
        self.isCanonical = isCanonical
        self.noteZh = noteZh
        self.activeWordCount = activeWordCount
        self.sampleLemmas = sampleLemmas
    }
}

public struct WordRootEntryRef: Identifiable, Hashable, Sendable {
    public var id: String { "\(root.rootId)#\(allomorphId)" }
    public let root: WordRootInfo
    public let allomorphId: String
    public let allomorphSurfaceForm: String

    public init(root: WordRootInfo, allomorphId: String, allomorphSurfaceForm: String) {
        self.root = root
        self.allomorphId = allomorphId
        self.allomorphSurfaceForm = allomorphSurfaceForm
    }
}

public struct WordRootBreakdown: Hashable, Sendable {
    public let lemma: String
    public let classification: WordMorphemeClassification
    public let segments: [WordMorphemeSegment]
    public let primaryRoot: WordRootInfo
    public let primaryAllomorphId: String
    public let primaryAllomorphSurfaceForm: String
    public let roots: [WordRootEntryRef]
    public let bridgeZh: String

    public var isFreeRoot: Bool { classification == .freeRoot }
    public var hasMultipleRoots: Bool { roots.count > 1 }

    public init(
        lemma: String,
        classification: WordMorphemeClassification,
        segments: [WordMorphemeSegment],
        primaryRoot: WordRootInfo,
        primaryAllomorphId: String,
        primaryAllomorphSurfaceForm: String,
        roots: [WordRootEntryRef],
        bridgeZh: String
    ) {
        self.lemma = lemma
        self.classification = classification
        self.segments = segments
        self.primaryRoot = primaryRoot
        self.primaryAllomorphId = primaryAllomorphId
        self.primaryAllomorphSurfaceForm = primaryAllomorphSurfaceForm
        self.roots = roots
        self.bridgeZh = bridgeZh
    }
}

public struct WordRootCognateRecord: Identifiable, Hashable, Sendable {
    public var id: String { lemma }
    public let lemma: String
    public let primaryPos: String
    public let zhBrief: String
    public let wordFreq: Double
    public let classification: WordMorphemeClassification

    public init(
        lemma: String,
        primaryPos: String,
        zhBrief: String,
        wordFreq: Double,
        classification: WordMorphemeClassification
    ) {
        self.lemma = lemma
        self.primaryPos = primaryPos
        self.zhBrief = zhBrief
        self.wordFreq = wordFreq
        self.classification = classification
    }
}

public struct SavedRootCognateItem: Identifiable, Hashable, Sendable {
    public var id: String { "\(lemma)#\(isProperNoun ? "proper" : "general")" }
    public let lemma: String
    public let displayForm: String
    public let isProperNoun: Bool
    public let zhBrief: String
    public let primaryPos: String
    public let entryKind: VocabEntryKind
    public let familiarity: Familiarity?
    public let wordFreq: Double

    public init(
        lemma: String,
        displayForm: String,
        isProperNoun: Bool = false,
        zhBrief: String,
        primaryPos: String,
        entryKind: VocabEntryKind,
        familiarity: Familiarity?,
        wordFreq: Double
    ) {
        self.lemma = lemma
        self.displayForm = displayForm
        self.isProperNoun = isProperNoun
        self.zhBrief = zhBrief
        self.primaryPos = primaryPos
        self.entryKind = entryKind
        self.familiarity = familiarity
        self.wordFreq = wordFreq
    }
}

public struct WordRootCognateGroup: Hashable, Sendable {
    public let root: WordRootInfo
    public let allomorph: WordRootAllomorph
    public let savedCognates: [SavedRootCognateItem]
    public let dictionaryCognates: [WordRootCognateRecord]
    public let familyAllomorphs: [WordRootAllomorph]

    public var totalCognateCount: Int { savedCognates.count + dictionaryCognates.count }
    public var hasAnyCognates: Bool { totalCognateCount > 0 }
    public var hasOtherActiveAllomorphs: Bool { familyAllomorphs.count > 1 }

    public init(
        root: WordRootInfo,
        allomorph: WordRootAllomorph,
        savedCognates: [SavedRootCognateItem],
        dictionaryCognates: [WordRootCognateRecord],
        familyAllomorphs: [WordRootAllomorph]
    ) {
        self.root = root
        self.allomorph = allomorph
        self.savedCognates = savedCognates
        self.dictionaryCognates = dictionaryCognates
        self.familyAllomorphs = familyAllomorphs
    }
}

// MARK: - Offline Affix Detail Models (Phase 6-1.5, #131 / #132)

public enum WordMorphemeOriginFormatter {
    public static func displayZh(for rawOrigin: String) -> String {
        let trimmed = rawOrigin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        switch trimmed.lowercased() {
        case "latin": return "拉丁語"
        case "greek": return "希臘語"
        case "old english": return "古英語"
        case "middle english": return "中古英語"
        case "english": return "英語"
        case "french": return "法語"
        case "old french": return "古法語"
        case "german": return "德語"
        case "irish": return "愛爾蘭語"
        case "italian": return "義大利語"
        case "latin / greek": return "拉丁／希臘語"
        case "greek / latin": return "希臘／拉丁語"
        case "english / latin": return "英語／拉丁語"
        case "french / latin": return "法語／拉丁語"
        case "greek / english": return "希臘／英語"
        case "latin / italian": return "拉丁／義大利語"
        case "latin (from greek)": return "拉丁語（源自希臘語）"
        default: return trimmed
        }
    }
}

public enum WordAffixKind: String, Codable, Hashable, Sendable {
    case prefix
    case suffix

    public var labelZh: String {
        switch self {
        case .prefix: return "前綴"
        case .suffix: return "後綴"
        }
    }

    /// Normalizes a raw affix spelling so prefixes end with `-` (`in-`) and suffixes start with `-` (`-ic`).
    public func formattedSurface(_ raw: String) -> String {
        let core = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        guard !core.isEmpty else { return "" }
        switch self {
        case .prefix: return "\(core)-"
        case .suffix: return "-\(core)"
        }
    }
}

public struct WordAffixInfo: Identifiable, Hashable, Sendable {
    public var id: String { affixId }
    public let affixId: String
    public let kind: WordAffixKind
    public let canonicalForm: String
    public let surfaceForms: [String]
    public let origin: String
    public let categoriesZh: [String]
    public let coreMeaningZh: String
    public let allMeaningsZh: [String]
    public let explanationZh: String
    public let meaningEn: String

    public init(
        affixId: String,
        kind: WordAffixKind,
        canonicalForm: String,
        surfaceForms: [String],
        origin: String = "",
        categoriesZh: [String] = [],
        coreMeaningZh: String = "",
        allMeaningsZh: [String] = [],
        explanationZh: String = "",
        meaningEn: String = ""
    ) {
        self.affixId = affixId
        self.kind = kind
        self.canonicalForm = canonicalForm

        var normalizedForms: [String] = []
        var seen: Set<String> = []
        for raw in surfaceForms {
            let formatted = kind.formattedSurface(raw)
            if !formatted.isEmpty, seen.insert(formatted).inserted {
                normalizedForms.append(formatted)
            }
        }
        if normalizedForms.isEmpty {
            let fallback = kind.formattedSurface(canonicalForm)
            if !fallback.isEmpty {
                normalizedForms.append(fallback)
            }
        }
        self.surfaceForms = normalizedForms
        self.origin = origin
        self.categoriesZh = categoriesZh.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        self.coreMeaningZh = coreMeaningZh
        self.allMeaningsZh = allMeaningsZh
        self.explanationZh = explanationZh
        self.meaningEn = meaningEn
    }

    public var originDisplayZh: String {
        WordMorphemeOriginFormatter.displayZh(for: origin)
    }

    public var hasMultipleSurfaceForms: Bool {
        surfaceForms.count > 1
    }

    public var surfaceFormsDisplayText: String {
        surfaceForms.joined(separator: " · ")
    }

    public func headerTitle(forSurface surface: String? = nil) -> String {
        let formattedSelected = surface.map { kind.formattedSurface($0) } ?? ""
        let chosen = !formattedSelected.isEmpty
            ? formattedSelected
            : (kind.formattedSurface(canonicalForm).isEmpty ? surfaceForms.first ?? "" : kind.formattedSurface(canonicalForm))
        return chosen.isEmpty ? kind.labelZh : "\(kind.labelZh) · \(chosen)"
    }
}

public struct WordAffixDetailGroup: Hashable, Sendable {
    public static let maxSavedExamples = 6
    public static let maxDictionaryExamples = 6

    public let affix: WordAffixInfo
    public let displaySurface: String
    public let savedExamples: [SavedRootCognateItem]
    public let dictionaryExamples: [WordRootCognateRecord]

    public var showsSavedSection: Bool { !savedExamples.isEmpty }
    public var showsDictionarySection: Bool { !dictionaryExamples.isEmpty }
    public var showsCommonSurfaceForms: Bool { affix.hasMultipleSurfaceForms }

    public init(
        affix: WordAffixInfo,
        displaySurface: String,
        savedExamples: [SavedRootCognateItem],
        dictionaryExamples: [WordRootCognateRecord]
    ) {
        self.affix = affix
        let normalized = affix.kind.formattedSurface(displaySurface)
        self.displaySurface = normalized.isEmpty ? affix.kind.formattedSurface(affix.canonicalForm) : normalized
        self.savedExamples = savedExamples
        self.dictionaryExamples = dictionaryExamples
    }
}
