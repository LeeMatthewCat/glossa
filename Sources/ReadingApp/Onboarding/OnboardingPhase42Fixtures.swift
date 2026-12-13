import Foundation
import ReadingCore

// MARK: - Phase 4-2 In-Memory Lexicon & Lookup Card Models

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

public struct OnboardingLookupCardSpec: Equatable, Sendable {
    public let headword: String
    public let ipa: String
    public let isPhrase: Bool
    public let definitions: [OnboardingLexiconDefinition]
    public let exampleEn: String
    public let exampleZh: String
    public let inflections: [OnboardingLexiconInflection]
    public let posFamily: [OnboardingLexiconRelatedWord]
    public let synonyms: [OnboardingLexiconRelatedWord]
    public let contextualSenseModel: String?
    public let contextualSensePos: String?
    public let contextualSenseZh: String?
    public let topHintBanner: String?
    public let showExpandButtons: Bool

    public init(
        headword: String,
        ipa: String,
        isPhrase: Bool = false,
        definitions: [OnboardingLexiconDefinition],
        exampleEn: String,
        exampleZh: String,
        inflections: [OnboardingLexiconInflection] = [],
        posFamily: [OnboardingLexiconRelatedWord] = [],
        synonyms: [OnboardingLexiconRelatedWord] = [],
        contextualSenseModel: String? = nil,
        contextualSensePos: String? = nil,
        contextualSenseZh: String? = nil,
        topHintBanner: String? = nil,
        showExpandButtons: Bool = false
    ) {
        self.headword = headword
        self.ipa = ipa
        self.isPhrase = isPhrase
        self.definitions = definitions
        self.exampleEn = exampleEn
        self.exampleZh = exampleZh
        self.inflections = inflections
        self.posFamily = posFamily
        self.synonyms = synonyms
        self.contextualSenseModel = contextualSenseModel
        self.contextualSensePos = contextualSensePos
        self.contextualSenseZh = contextualSenseZh
        self.topHintBanner = topHintBanner
        self.showExpandButtons = showExpandButtons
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
/// 日後併回主應用程式時可無縫替換為真實模型清單驗證與系統鑰匙圈儲存實作。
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

// MARK: - Phase 4-2 Fixed Sentences, Lexicon Fixtures & Reassurance Clauses

public enum OnboardingPhase42Fixtures {
    // Unit 7: 第 1 句（親手試按：翻譯與切句）
    public static let unit7English = "Need a quick check on any sentence? Tap Translate or press T anytime."
    public static let unit7Zh = "想快速確認任何一句的意思嗎？隨時點「翻譯」或按 T 鍵就能看懂。"

    // Unit 8: 第 2 句（點字查詳情 ＋ 三段熟悉度螢光筆 ＋ 單字庫與詞族）
    public static let unit8English = "When a critical word slows you down, tap it right in place to look it up and save it."
    public static let unit8Zh = "遇到關鍵生字卡住時，直接在文章裡輕點一下，就能查清楚並收進單字庫。"

    // Unit 9: 第 3 句（手動「多包一字」補選片語）
    public static let unit9English = "Some ideas only click when you read words together, so you can quickly figure out natural phrases."
    public static let unit9Zh = "有些意思要連著幾個字一起看才懂，多包一字就能輕鬆搞懂道地片語。"

    // Unit 10: 第 4 句（離線翻譯亂碼翻車 → 詢問接入 AI 與四條安心條款 → 雙分支結尾）
    public static let unit10English = "Never judge a book by its cover—the real meaning often lives between the lines."
    public static let unit10OfflineBlunderZh = "褠龤▓▒░#¤%@驐糴█▒讟?!§▓—¤囖羋░▒▓齌%#&@臸█░ERR_CTX!▓▒░"
    public static let unit10PitchPrompt = "內建離線翻譯有時抓不準上下文，要接入 AI 模型升級成語境翻譯嗎？"
    public static let unit10AIContextualZh = "別只看表面字義，真正的重點往往藏在字裡行間。"
    public static let unit10OfflineReassuranceZh = "別擔心，就算沒接 AI，內建離線翻譯在大部分情況下依然準確，只是偶爾語境會有偏差。"

    // 導覽提示橫幅文案
    public static let vocabWordFamilyCallout = "收錄一個字時，系統會自動幫你把同字根的其他詞性與相近關聯字整理好，不用自己一個個查。"
    public static let manualPhraseHintBanner = "平常 Glossa 大多會自動幫你辨識片語，極少需要手動，這裡讓你看看手動微調有多方便。"

    // Unit 8 目標多義生字：critical
    public static let criticalLookupSpec = OnboardingLookupCardSpec(
        headword: "critical",
        ipa: "/ˈkrɪtɪkəl/",
        isPhrase: false,
        definitions: [
            OnboardingLexiconDefinition(
                pos: "adj.",
                zh: "關鍵的；決定性的",
                en: "of decisive importance to the success or outcome of something"
            ),
            OnboardingLexiconDefinition(
                pos: "adj.",
                zh: "批判性的；審慎分析的",
                en: "involving careful analytical evaluation and judgment"
            ),
            OnboardingLexiconDefinition(
                pos: "adj.",
                zh: "危急的；嚴重的",
                en: "at a point of crisis or grave danger"
            )
        ],
        exampleEn: "Timing is critical when making a major decision.",
        exampleZh: "在做重大決定時，時機非常關鍵。",
        inflections: [
            OnboardingLexiconInflection(label: "比較級", form: "more critical"),
            OnboardingLexiconInflection(label: "最高級", form: "most critical")
        ],
        posFamily: [
            OnboardingLexiconRelatedWord(english: "critic", zhBrief: "評論家；批評者", pos: "n."),
            OnboardingLexiconRelatedWord(english: "criticize", zhBrief: "批評；評論", pos: "v."),
            OnboardingLexiconRelatedWord(english: "criticism", zhBrief: "批評；評論意見", pos: "n."),
            OnboardingLexiconRelatedWord(english: "critically", zhBrief: "關鍵地；批判地", pos: "adv.")
        ],
        synonyms: [
            OnboardingLexiconRelatedWord(english: "crucial", zhBrief: "至關重要的", pos: "adj."),
            OnboardingLexiconRelatedWord(english: "essential", zhBrief: "必不可少的；核心的", pos: "adj."),
            OnboardingLexiconRelatedWord(english: "vital", zhBrief: "極其重要的", pos: "adj.")
        ],
        contextualSenseModel: nil,
        contextualSensePos: nil,
        contextualSenseZh: nil,
        topHintBanner: nil,
        showExpandButtons: false
    )

    // Unit 9 起點單字（刻意呈現未自動框成片語）：figure
    public static let figureSingleWordLookupSpec = OnboardingLookupCardSpec(
        headword: "figure",
        ipa: "/ˈfɪɡjər/",
        isPhrase: false,
        definitions: [
            OnboardingLexiconDefinition(
                pos: "n.",
                zh: "數字；圖表；人物輪廓",
                en: "a number, statistical diagram, or person's shape"
            ),
            OnboardingLexiconDefinition(
                pos: "v.",
                zh: "認為；推算；扮演角色",
                en: "to think, calculate, or appear prominently"
            )
        ],
        exampleEn: "Sales figures rose steadily over the quarter.",
        exampleZh: "本季的銷售數字穩定成長。",
        inflections: [
            OnboardingLexiconInflection(label: "過去式", form: "figured"),
            OnboardingLexiconInflection(label: "進行式", form: "figuring"),
            OnboardingLexiconInflection(label: "複數", form: "figures")
        ],
        posFamily: [
            OnboardingLexiconRelatedWord(english: "figurative", zhBrief: "比喻的；象徵的", pos: "adj.")
        ],
        synonyms: [
            OnboardingLexiconRelatedWord(english: "estimate", zhBrief: "估計；推算", pos: "v.")
        ],
        contextualSenseModel: nil,
        contextualSensePos: nil,
        contextualSenseZh: nil,
        topHintBanner: manualPhraseHintBanner,
        showExpandButtons: true
    )

    // Unit 9 向右多包一字後的完整片語：figure out
    public static let figureOutPhraseLookupSpec = OnboardingLookupCardSpec(
        headword: "figure out",
        ipa: "/ˈfɪɡjər aʊt/",
        isPhrase: true,
        definitions: [
            OnboardingLexiconDefinition(
                pos: "片語",
                zh: "弄懂；想出；理解清楚",
                en: "to understand or solve something by thinking carefully"
            )
        ],
        exampleEn: "Give yourself a moment to figure out what the author really means.",
        exampleZh: "給自己一點時間，弄懂作者真正想表達的意思。",
        inflections: [
            OnboardingLexiconInflection(label: "過去式", form: "figured out"),
            OnboardingLexiconInflection(label: "進行式", form: "figuring out")
        ],
        posFamily: [],
        synonyms: [
            OnboardingLexiconRelatedWord(english: "work out", zhBrief: "想出；解決", pos: "片語"),
            OnboardingLexiconRelatedWord(english: "make sense of", zhBrief: "理解；搞懂", pos: "片語")
        ],
        contextualSenseModel: nil,
        contextualSensePos: nil,
        contextualSenseZh: nil,
        topHintBanner: nil,
        showExpandButtons: false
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

    // Issue #100 四條隱私與限流安心條款
    public static let aiReassuranceClauses: [OnboardingAIReassuranceClause] = [
        OnboardingAIReassuranceClause(
            id: 1,
            title: "金鑰不外洩",
            detail: "API 金鑰只存在這台 Mac 的系統鑰匙圈裡，直接從本機連線至所選服務商，不經任何第三方伺服器，也不會被打包進資料庫備份檔。"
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
