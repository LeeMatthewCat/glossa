import Foundation
import ReadingCore

// MARK: - Phase 4-3 Proper Noun & Coreference Lookup Specs

public struct OnboardingProperNounCardSpec: Equatable, Sendable {
    public let headword: String
    public let ipa: String
    public let badgeLabel: String
    public let explanationZh: String
    public let counterpartEnglish: String
    public let counterpartZhBrief: String

    public init(
        headword: String,
        ipa: String,
        badgeLabel: String,
        explanationZh: String,
        counterpartEnglish: String,
        counterpartZhBrief: String
    ) {
        self.headword = headword
        self.ipa = ipa
        self.badgeLabel = badgeLabel
        self.explanationZh = explanationZh
        self.counterpartEnglish = counterpartEnglish
        self.counterpartZhBrief = counterpartZhBrief
    }
}

public struct OnboardingCoreferenceCardSpec: Equatable, Sendable {
    public let pronoun: String
    public let targetTerm: String
    public let targetUnitId: Int
    public let defaultModelLabel: String
    public let summaryZh: String
    public let targetDisplayText: String

    public init(
        pronoun: String,
        targetTerm: String,
        targetUnitId: Int,
        defaultModelLabel: String,
        summaryZh: String,
        targetDisplayText: String
    ) {
        self.pronoun = pronoun
        self.targetTerm = targetTerm
        self.targetUnitId = targetUnitId
        self.defaultModelLabel = defaultModelLabel
        self.summaryZh = summaryZh
        self.targetDisplayText = targetDisplayText
    }
}

// MARK: - Phase 4-3 Offline Fixtures (Zero Live Translation / Zero Quota)

public enum OnboardingPhase43Fixtures {
    // Unit 11: 第 5 句（專有名詞自動辨識與一般詞條雙向對照）
    public static let unit11English = "Modern Transformer architectures reshaped how language tools understand context."
    public static let unit11Zh = "現代 Transformer 架構徹底改變了語言工具理解上下文的方式。"

    public static let transformerProperNounSpec = OnboardingProperNounCardSpec(
        headword: "Transformer",
        ipa: "/trænsˈfɔːrmər/",
        badgeLabel: "專有名詞",
        explanationZh: "Google 於 2017 年發表的深度學習神經網路架構，透過注意力機制掌握整段文字的前後文關聯，是現代大型語言模型的核心基礎。",
        counterpartEnglish: "transformer",
        counterpartZhBrief: "變壓器；轉換器"
    )

    public static let properNounCalloutTitle = "專有名詞自動辨識"
    public static let properNounCalloutDetail = "遇到像 Transformer 這類領域專有詞時，Glossa 會自動標出並補上專有解釋，還能隨時對照「變壓器」等一般詞條，不讓不同語境互相打架。"

    // Unit 12: 第 6 句（跨句指代釐清視覺連線）
    public static let unit12English = "It lets readers follow whole passages instead of memorizing isolated words."
    public static let unit12Zh = "它讓讀者能順著整段文章掌握語意，而不必死背零散的單字。"

    public static let coreferenceSpec = OnboardingCoreferenceCardSpec(
        pronoun: "It",
        targetTerm: "Transformer",
        targetUnitId: 11,
        defaultModelLabel: "AI 範例",
        summaryZh: "這裡的「It」指回上一句提到的「Modern Transformer architectures（現代 Transformer 架構）」，說明這項架構如何讓語言工具協助讀者看懂整段文章。",
        targetDisplayText: "Transformer"
    )

    public static let coreferenceCalloutTitle = "跨句指代釐清"
    public static let coreferenceCalloutDetail = "長文裡常出現 it、this、which 等代名詞。點一下就能直接畫線指回前文的真正對象，再也不用在段落間反覆回頭找主詞。"

    // 未接入 AI 時的右下角輕量補接按鈕文案
    public static let unconnectedAIReminderText = "未接入 AI 時此功能無法使用"
    public static let unconnectedAIConnectActionLabel = "接入 AI"
}
