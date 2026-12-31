import Foundation
import ReadingCore

// MARK: - Phase 4-2 / 7-6 In-Memory Lexicon & Lookup Card Models

public struct OnboardingLexiconDefinition: Equatable, Sendable {
    public let pos: String
    public let zh: String
    public let en: String

    public init(pos: String, zh: String, en: String) {
        self.pos = pos
        self.zh = zh
        self.en = en
    }
}

public struct OnboardingLexiconInflection: Equatable, Sendable {
    public let label: String
    public let form: String

    public init(label: String, form: String) {
        self.label = label
        self.form = form
    }
}

public struct OnboardingLexiconRelatedWord: Identifiable, Equatable, Sendable {
    public var id: String { english }
    public let english: String
    public let zhBrief: String
    public let pos: String

    public init(english: String, zhBrief: String, pos: String) {
        self.english = english
        self.zhBrief = zhBrief
        self.pos = pos
    }
}

public struct OnboardingLexiconExample: Equatable, Sendable {
    public let english: String
    public let zh: String
    public let highlightTerm: String

    public init(english: String, zh: String = "", highlightTerm: String) {
        self.english = english
        self.zh = zh
        self.highlightTerm = highlightTerm
    }
}

public struct OnboardingLookupRootSpec: Equatable, Sendable {
    public let sectionTitle: String
    public let rootPillLabel: String
    public let affixPillLabel: String
    public let summaryGloss: String
    public let isExpandedByDefault: Bool
    public let highFreqWords: [(word: String, zh: String)]
    public let cognateVariants: [(label: String, isActive: Bool)]

    public static func == (lhs: OnboardingLookupRootSpec, rhs: OnboardingLookupRootSpec) -> Bool {
        lhs.sectionTitle == rhs.sectionTitle &&
        lhs.rootPillLabel == rhs.rootPillLabel &&
        lhs.affixPillLabel == rhs.affixPillLabel &&
        lhs.summaryGloss == rhs.summaryGloss &&
        lhs.isExpandedByDefault == rhs.isExpandedByDefault &&
        lhs.highFreqWords.count == rhs.highFreqWords.count &&
        zip(lhs.highFreqWords, rhs.highFreqWords).allSatisfy { $0.word == $1.word && $0.zh == $1.zh } &&
        lhs.cognateVariants.count == rhs.cognateVariants.count &&
        zip(lhs.cognateVariants, rhs.cognateVariants).allSatisfy { $0.label == $1.label && $0.isActive == $1.isActive }
    }

    public init(
        sectionTitle: String,
        rootPillLabel: String,
        affixPillLabel: String,
        summaryGloss: String,
        isExpandedByDefault: Bool,
        highFreqWords: [(word: String, zh: String)] = [],
        cognateVariants: [(label: String, isActive: Bool)] = []
    ) {
        self.sectionTitle = sectionTitle
        self.rootPillLabel = rootPillLabel
        self.affixPillLabel = affixPillLabel
        self.summaryGloss = summaryGloss
        self.isExpandedByDefault = isExpandedByDefault
        self.highFreqWords = highFreqWords
        self.cognateVariants = cognateVariants
    }
}

public struct OnboardingLookupCardSpec: Equatable, Sendable {
    public let headword: String
    public let ipa: String
    public let isPhrase: Bool
    public let definitions: [OnboardingLexiconDefinition]
    public let exampleEn: String
    public let exampleZh: String
    public let examples: [OnboardingLexiconExample]
    public let inflections: [OnboardingLexiconInflection]
    public let posFamily: [OnboardingLexiconRelatedWord]
    public let synonyms: [OnboardingLexiconRelatedWord]
    public let contextualSenseModel: String?
    public let contextualSensePos: String?
    public let contextualSenseZh: String?
    public let contextualNuanceZh: String?
    public let topHintBanner: String?
    public let showExpandButtons: Bool
    public let phraseCandidateDisplayForm: String?
    public let singleWordDisplayForm: String?
    public let showTagPill: Bool
    public let rootBreakdown: OnboardingLookupRootSpec?

    public init(
        headword: String,
        ipa: String,
        isPhrase: Bool = false,
        definitions: [OnboardingLexiconDefinition],
        exampleEn: String,
        exampleZh: String,
        examples: [OnboardingLexiconExample] = [],
        inflections: [OnboardingLexiconInflection] = [],
        posFamily: [OnboardingLexiconRelatedWord] = [],
        synonyms: [OnboardingLexiconRelatedWord] = [],
        contextualSenseModel: String? = nil,
        contextualSensePos: String? = nil,
        contextualSenseZh: String? = nil,
        contextualNuanceZh: String? = nil,
        topHintBanner: String? = nil,
        showExpandButtons: Bool = false,
        phraseCandidateDisplayForm: String? = nil,
        singleWordDisplayForm: String? = nil,
        showTagPill: Bool = false,
        rootBreakdown: OnboardingLookupRootSpec? = nil
    ) {
        self.headword = headword
        self.ipa = ipa
        self.isPhrase = isPhrase
        self.definitions = definitions
        self.exampleEn = exampleEn
        self.exampleZh = exampleZh
        self.examples = examples
        self.inflections = inflections
        self.posFamily = posFamily
        self.synonyms = synonyms
        self.contextualSenseModel = contextualSenseModel
        self.contextualSensePos = contextualSensePos
        self.contextualSenseZh = contextualSenseZh
        self.contextualNuanceZh = contextualNuanceZh
        self.topHintBanner = topHintBanner
        self.showExpandButtons = showExpandButtons
        self.phraseCandidateDisplayForm = phraseCandidateDisplayForm
        self.singleWordDisplayForm = singleWordDisplayForm
        self.showTagPill = showTagPill
        self.rootBreakdown = rootBreakdown
    }
}

// MARK: - Phase 4-2 AI Reassurance & Pluggable Verification Seam

public struct OnboardingAIReassuranceClause: Identifiable, Equatable, Sendable {
    public let id: Int
    public let title: String
    public let detail: String

    public init(id: Int, title: String, detail: String) {
        self.id = id
        self.title = title
        self.detail = detail
    }
}

public struct OnboardingAIConnectionRequest: Equatable, Sendable {
    public let provider: AIProviderKind
    public let apiKey: String
    public let customBaseURL: String

    public init(provider: AIProviderKind, apiKey: String, customBaseURL: String = "") {
        self.provider = provider
        self.apiKey = apiKey
        self.customBaseURL = customBaseURL
    }
}

public struct OnboardingAIConnectionOutcome: Equatable, Sendable {
    public let provider: AIProviderKind
    public let primaryModelId: String
    public let discoveredCount: Int
    public let primaryInputTokenLimit: Int?

    public init(
        provider: AIProviderKind,
        primaryModelId: String,
        discoveredCount: Int,
        primaryInputTokenLimit: Int? = nil
    ) {
        self.provider = provider
        self.primaryModelId = primaryModelId
        self.discoveredCount = discoveredCount
        self.primaryInputTokenLimit = primaryInputTokenLimit
    }
}

/// 導覽期間 AI 金鑰驗證與模型清單探索接縫：
/// 預覽階段預設注入零網路、零額度、零系統鑰匙圈寫入的 `SimulatedOnboardingAIVerifier`，
/// 正式 App 注入零生成消耗的 `ZeroQuotaOnboardingAIVerifier`。
@MainActor
public protocol OnboardingAIVerifying: AnyObject {
    func verifyAndConnect(_ request: OnboardingAIConnectionRequest) async throws -> OnboardingAIConnectionOutcome
}

@MainActor
public final class SimulatedOnboardingAIVerifier: OnboardingAIVerifying {
    public init() {}

    public func verifyAndConnect(_ request: OnboardingAIConnectionRequest) async throws -> OnboardingAIConnectionOutcome {
        OnboardingAIConnectionOutcome(
            provider: request.provider,
            primaryModelId: Self.defaultPrimaryModelId(for: request.provider),
            discoveredCount: 4
        )
    }

    public static func defaultPrimaryModelId(for provider: AIProviderKind) -> String {
        switch provider {
        case .google:
            return "gemini-2.5-flash"
        case .openai:
            return "gpt-4.1-mini"
        case .anthropic:
            return "claude-3-5-haiku"
        case .openrouter:
            return "google/gemini-2.5-flash"
        case .openaiCompatible:
            return "local-llm"
        }
    }
}

// MARK: - Phase 7-6 Continuous Sentences (Units 7 ~ 10) & Lexicon Fixtures

public enum OnboardingPhase42Fixtures {
    // Unit 7: 第 1 句（親手試按：翻譯與切句）
    public static let unit7English = "Reading real English articles gets much easier when you can check any sentence without losing your rhythm."
    public static let unit7Zh = "當你能隨時查看任何一句的意思而不打斷閱讀節奏，讀真正的英文文章會輕鬆許多。"

    // Unit 8: 第 2 句（點字查詳情 ＋ 三段熟悉度螢光筆 ＋ 字根拆解 ＋ 單字庫／詞素庫）
    public static let unit8English = "Even a single critical word can stall a whole paragraph, unless you can unpack its meaning and roots right in place."
    public static let unit8Zh = "哪怕只是一個關鍵字，也可能卡住整個段落——除非你能就地拆解它的語境釋義與字根。"

    // Unit 9: 第 3 句（雙模式片語切換列 ＋ 手動「多包一字」補選片語）
    public static let unit9English = "Of course, words rarely work alone—you often need to figure out everyday phrases that mean something beyond each word."
    public static let unit9Zh = "當然，單字很少單獨運作——你經常需要弄懂那些意思超出字面的日常片語。"

    // Unit 10: 第 4 句（離線詞典直譯失敗 → 彈出精簡 AI 接入表單與雙儲存模式）
    public static let unit10English = "When a writer hides the real point between the lines, a rigid word-for-word translation quickly falls apart."
    public static let unit10OfflineBlunderZh = "當 一個 作家 隱藏 那個 真實 點 在 中間 那些 線條，一個 僵硬的 字對字 翻譯 很快 掉 分開 [CTX_LOST]"
    public static let unit10PitchPrompt = "內建離線翻譯無法理解弦外之音與上下文；接入 AI 即可解鎖精準語境翻譯！"
    public static let unit10AIContextualZh = "當作者把真正的重點藏在字裡行間，僵硬的逐字翻譯很快就會行不通。"
    public static let unit10OfflineReassuranceZh = "別擔心，就算沒接 AI，內建離線翻譯在大部分情況下依然準確，只是偶爾語境會有偏差。"

    // 導覽提示橫幅文案
    public static let vocabWordFamilyCallout = "收錄一個字時，系統會自動幫你把同字根的其他詞性與相近關聯字整理好，不用自己一個個查。"
    public static let manualPhraseHintBanner = "平常 Glossa 大多會自動幫你辨識片語，極少需要手動，這裡讓你看看手動微調有多方便。"

    // Unit 8 目標多義生字：critical（含展開的字根拆解抽屜與 Phase 7-4 白框語境釋義）
    public static let criticalLookupSpec = OnboardingLookupCardSpec(
        headword: "critical",
        ipa: "/ˈkrɪt.ɪ.kəl/",
        isPhrase: false,
        definitions: [
            OnboardingLexiconDefinition(
                pos: "形",
                zh: "批判性的；批評的",
                en: "involving careful analytical evaluation and judgment"
            )
        ],
        exampleEn: "Timing is critical when making a major decision.",
        exampleZh: "在做重大決定時，時機至關重要。",
        inflections: [],
        posFamily: [
            OnboardingLexiconRelatedWord(english: "critic", zhBrief: "評論家；批評者", pos: "n."),
            OnboardingLexiconRelatedWord(english: "criticize", zhBrief: "批評；評論", pos: "v."),
            OnboardingLexiconRelatedWord(english: "criticism", zhBrief: "批評；評論意見", pos: "n."),
            OnboardingLexiconRelatedWord(english: "critically", zhBrief: "關鍵地；批判地", pos: "adv.")
        ],
        synonyms: [
            OnboardingLexiconRelatedWord(english: "vital", zhBrief: "極其重要的", pos: "形"),
            OnboardingLexiconRelatedWord(english: "crucial", zhBrief: "至關重要的", pos: "形"),
            OnboardingLexiconRelatedWord(english: "decisive", zhBrief: "決定性的", pos: "形")
        ],
        contextualSenseModel: nil,
        contextualSensePos: "形",
        contextualSenseZh: "關鍵的；決定性的（在本句指能卡住段落的關鍵字）",
        topHintBanner: nil,
        showExpandButtons: false,
        showTagPill: true,
        rootBreakdown: OnboardingLookupRootSpec(
            sectionTitle: "字根拆解",
            rootPillLabel: "crit- 判斷、區分",
            affixPillLabel: "-ical 形容詞",
            summaryGloss: "做出判斷的 → 批判性的、關鍵的",
            isExpandedByDefault: true,
            highFreqWords: [
                ("crisis", "危機"),
                ("critic", "批評家"),
                ("criterion", "準則")
            ],
            cognateVariants: [
                ("crit (critical)", true),
                ("cern (concern / discern) →", false),
                ("cert (certain / certify) →", false)
            ]
        )
    )

    // Unit 9 單字模式（1:1 對齊 LookupTrayView Phase 7-4 雙模態膠囊＋折疊詞素拆解條）：figure
    public static let figureSingleWordLookupSpec = OnboardingLookupCardSpec(
        headword: "figure",
        ipa: "/ˈfɪɡɚ/",
        isPhrase: false,
        definitions: [
            OnboardingLexiconDefinition(
                pos: "名",
                zh: "人物；數字；形體",
                en: "a number, statistical diagram, or person's shape"
            )
        ],
        exampleEn: "a figure in bronze; a figure cut in marble.",
        exampleZh: "",
        examples: [
            OnboardingLexiconExample(english: "a figure in bronze; a figure cut in marble.", highlightTerm: "figure"),
            OnboardingLexiconExample(english: "I can't figure if he's telling the truth or lying.", highlightTerm: "figure")
        ],
        inflections: [
            OnboardingLexiconInflection(label: "複數", form: "figures"),
            OnboardingLexiconInflection(label: "過去式", form: "figured"),
            OnboardingLexiconInflection(label: "現在分詞", form: "figuring"),
            OnboardingLexiconInflection(label: "三單", form: "figures")
        ],
        posFamily: [
            OnboardingLexiconRelatedWord(english: "figurative", zhBrief: "比喻的", pos: "形"),
            OnboardingLexiconRelatedWord(english: "figurine", zhBrief: "", pos: "名")
        ],
        synonyms: [
            OnboardingLexiconRelatedWord(english: "work out", zhBrief: "想出", pos: "動"),
            OnboardingLexiconRelatedWord(english: "number", zhBrief: "數字", pos: "名")
        ],
        contextualSenseModel: nil,
        contextualSensePos: "動",
        contextualSenseZh: "計算；推算",
        contextualNuanceZh: "與 out 連用指「弄清楚、想出」",
        topHintBanner: nil,
        showExpandButtons: true,
        phraseCandidateDisplayForm: "figure out",
        singleWordDisplayForm: "figure",
        rootBreakdown: OnboardingLookupRootSpec(
            sectionTitle: "詞素拆解",
            rootPillLabel: "fig- 塑造；形狀；虛構",
            affixPillLabel: "-ure 動作、結果或狀態",
            summaryGloss: "經過捏塑成形（fig）所呈現的樣子（-ure），引申為形體、數字與人物。",
            isExpandedByDefault: false
        )
    )

    // Unit 9 切換至片語模式後的完整片語：figure out
    public static let figureOutPhraseLookupSpec = OnboardingLookupCardSpec(
        headword: "figure out",
        ipa: "",
        isPhrase: true,
        definitions: [
            OnboardingLexiconDefinition(
                pos: "動",
                zh: "弄清楚；發現解答；推斷出",
                en: "to understand or solve something by thinking carefully"
            )
        ],
        exampleEn: "As soon as I figure out what is wrong, I will fix it.",
        exampleZh: "",
        examples: [
            OnboardingLexiconExample(english: "As soon as I figure out what is wrong, I will fix it.", highlightTerm: "figure out"),
            OnboardingLexiconExample(english: "We'd already figured out the trip would cost $1,000.", highlightTerm: "figured out")
        ],
        inflections: [],
        posFamily: [],
        synonyms: [
            OnboardingLexiconRelatedWord(english: "work out", zhBrief: "想出", pos: "動"),
            OnboardingLexiconRelatedWord(english: "solve", zhBrief: "解決", pos: "動"),
            OnboardingLexiconRelatedWord(english: "work", zhBrief: "運作", pos: "動")
        ],
        contextualSenseModel: nil,
        contextualSensePos: "動",
        contextualSenseZh: "弄清楚；理解；想出辦法",
        contextualNuanceZh: "讀懂字面背後的真正含義",
        topHintBanner: nil,
        showExpandButtons: false,
        phraseCandidateDisplayForm: "figure out",
        singleWordDisplayForm: "figure"
    )

    // Unit 10 接入 AI 後的查詞區「當句語境」預覽：between the lines
    public static let betweenTheLinesContextualSpec = OnboardingLookupCardSpec(
        headword: "between the lines",
        ipa: "/bɪˈtwiːn ðə laɪnz/",
        isPhrase: true,
        definitions: [
            OnboardingLexiconDefinition(
                pos: "片語",
                zh: "字裡行間；隱含而未明說的意思",
                en: "an implicit meaning not directly stated in the text"
            )
        ],
        exampleEn: "If you read between the lines, her letter sounds hopeful.",
        exampleZh: "如果你讀出字裡行間的意思，她的信其實充滿希望。",
        inflections: [],
        posFamily: [],
        synonyms: [
            OnboardingLexiconRelatedWord(english: "subtext", zhBrief: "潛台詞；言外之意", pos: "n."),
            OnboardingLexiconRelatedWord(english: "implication", zhBrief: "隱含意義；暗示", pos: "n.")
        ],
        contextualSenseModel: "gemini-2.5-flash",
        contextualSensePos: "片語",
        contextualSenseZh: "言外之意；字裡行間隱含的真意",
        topHintBanner: nil,
        showExpandButtons: false
    )

    public static func contextualBetweenTheLinesSpec(modelId: String) -> OnboardingLookupCardSpec {
        OnboardingLookupCardSpec(
            headword: betweenTheLinesContextualSpec.headword,
            ipa: betweenTheLinesContextualSpec.ipa,
            isPhrase: betweenTheLinesContextualSpec.isPhrase,
            definitions: betweenTheLinesContextualSpec.definitions,
            exampleEn: betweenTheLinesContextualSpec.exampleEn,
            exampleZh: betweenTheLinesContextualSpec.exampleZh,
            inflections: betweenTheLinesContextualSpec.inflections,
            posFamily: betweenTheLinesContextualSpec.posFamily,
            synonyms: betweenTheLinesContextualSpec.synonyms,
            contextualSenseModel: modelId,
            contextualSensePos: betweenTheLinesContextualSpec.contextualSensePos,
            contextualSenseZh: betweenTheLinesContextualSpec.contextualSenseZh,
            topHintBanner: nil,
            showExpandButtons: false
        )
    }

    // 四條安心條款（保留公開常數供既有測試相容）
    public static let aiReassuranceClauses: [OnboardingAIReassuranceClause] = [
        OnboardingAIReassuranceClause(
            id: 1,
            title: "金鑰不外洩",
            detail: "API 金鑰只存在這台 Mac 的系統鑰匙圈或本機加密檔，直接從本機連線至所選服務商，不經任何第三方伺服器，也不會被打包進資料庫備份檔。"
        ),
        OnboardingAIReassuranceClause(
            id: 2,
            title: "不刷爆每日額度",
            detail: "可自訂每日呼叫上限（於太平洋時間午夜自動歸零），每次翻譯只送標題與前後各兩句上下文，絕不送出整篇文章。"
        ),
        OnboardingAIReassuranceClause(
            id: 3,
            title: "不碰每分鐘限制",
            detail: "在每日額度還夠的情況下，系統會自動於每分鐘上限保留安全緩衝（上限減 1），接近上限時自動排隊等待避免觸發限流。"
        ),
        OnboardingAIReassuranceClause(
            id: 4,
            title: "驗證零消耗",
            detail: "驗證金鑰時只會讀取可用模型清單，不會花掉任何翻譯或文字生成額度。"
        )
    ]
}
