import CoreGraphics
import Foundation
import Observation
import ReadingCore

/// 獨立「Glossa 導覽預覽」展示 App 啟動識別與環境參數。
/// 採獨立 Bundle ID 與純記憶體狀態，不開啟正式資料庫、不影響主 App。
public enum OnboardingPreviewLaunch {
    public static let environmentKey = "GLOSSA_ONBOARDING_PREVIEW"
    public static let environmentValue = "1"
    public static let bundleIdentifier = "local.glossa.onboarding-preview"
    public static let appDisplayName = "Glossa 導覽預覽"
    public static let windowTitle = "Glossa"

    public static var isRequested: Bool {
        ProcessInfo.processInfo.environment[environmentKey] == environmentValue
    }
}

/// 導覽文章預覽用的柔和螢光筆與專有名詞標記型別。
public enum OnboardingHighlightKind: Equatable, Sendable {
    case unknown
    case learning
    case properNoun
}

public struct OnboardingTextHighlight: Equatable, Sendable {
    public let term: String
    public let kind: OnboardingHighlightKind

    public init(term: String, kind: OnboardingHighlightKind) {
        self.term = term
        self.kind = kind
    }
}

public struct OnboardingUnit: Identifiable, Equatable, Sendable {
    public let id: Int
    public let text: String
    public let isTitle: Bool
    public let isAuthorNote: Bool
    public let highlights: [OnboardingTextHighlight]

    public init(
        id: Int,
        text: String,
        isTitle: Bool,
        isAuthorNote: Bool,
        highlights: [OnboardingTextHighlight] = []
    ) {
        self.id = id
        self.text = text
        self.isTitle = isTitle
        self.isAuthorNote = isAuthorNote
        self.highlights = highlights
    }
}

/// Phase 4-1 ＋ Phase 4-2 ＋ Phase 4-3 固定導覽文章內容與順序：
/// - 4-1（Units 0~6）：英文標題（0）→ 正文第 1 句（1，朗讀語速試聽句）→ 作者的話 4 句（2~5）→ 設定結語句（6）
/// - 4-2（Units 7~10）：互動翻譯與切句（7）→ 點字查詳情與單字庫詞族（8）→ 多包一字補選片語（9）→ 離線翻車與 AI 語境升級（10）
/// - 4-3（Units 11~12）：專有名詞自動辨識（11）→ 跨句指代釐清（12）
public enum OnboardingArticleFixture {
    public static let titleEnglish = "Welcome to Glossa. Learn English naturally through reading."
    public static let titleTranslationZh = "歡迎使用 Glossa，從閱讀中自然學會英文！"
    public static let speechAuditionSentence = "Deep reading rewards patience, one clear sentence at a time."
    public static let closingSentenceEnglish = "Second thoughts? You can always change these in Settings later!"
    public static let closingSentenceTranslationZh = "後悔了嗎？之後還可以到設定裡改喔！"

    public static let titleUnit = OnboardingUnit(
        id: 0,
        text: titleEnglish,
        isTitle: true,
        isAuthorNote: false
    )

    public static let firstBodyUnit = OnboardingUnit(
        id: 1,
        text: speechAuditionSentence,
        isTitle: false,
        isAuthorNote: false,
        highlights: [
            OnboardingTextHighlight(term: "patience", kind: .learning)
        ]
    )

    public static let authorUnits: [OnboardingUnit] = [
        OnboardingUnit(
            id: 2,
            text: "Hi! I'm LeeMatthewCat, a college freshman from Taiwan.",
            isTitle: false,
            isAuthorNote: true,
            highlights: [
                OnboardingTextHighlight(term: "LeeMatthewCat", kind: .properNoun)
            ]
        ),
        OnboardingUnit(
            id: 3,
            text: "English has never been my strongest subject, yet I kept coming across great English posts and articles on X, which sparked the idea for an app that helps you learn English simply by reading.",
            isTitle: false,
            isAuthorNote: true,
            highlights: [
                OnboardingTextHighlight(term: "sparked", kind: .unknown)
            ]
        ),
        OnboardingUnit(
            id: 4,
            text: "This is the most complete software project I have ever built, created through vibecoding since my own coding skills alone wouldn't have carried it this far.",
            isTitle: false,
            isAuthorNote: true,
            highlights: [
                OnboardingTextHighlight(term: "complete", kind: .learning),
                OnboardingTextHighlight(term: "vibecoding", kind: .properNoun)
            ]
        ),
        OnboardingUnit(
            id: 5,
            text: "I hope you enjoy using Glossa, and don't forget to leave a star on GitHub!",
            isTitle: false,
            isAuthorNote: true,
            highlights: [
                OnboardingTextHighlight(term: "Glossa", kind: .properNoun)
            ]
        )
    ]

    public static let closingUnit = OnboardingUnit(
        id: 6,
        text: closingSentenceEnglish,
        isTitle: false,
        isAuthorNote: false
    )

    public static let unit7 = OnboardingUnit(
        id: 7,
        text: OnboardingPhase42Fixtures.unit7English,
        isTitle: false,
        isAuthorNote: false
    )

    public static let unit8 = OnboardingUnit(
        id: 8,
        text: OnboardingPhase42Fixtures.unit8English,
        isTitle: false,
        isAuthorNote: false
    )

    public static let unit9 = OnboardingUnit(
        id: 9,
        text: OnboardingPhase42Fixtures.unit9English,
        isTitle: false,
        isAuthorNote: false
    )

    public static let unit10 = OnboardingUnit(
        id: 10,
        text: OnboardingPhase42Fixtures.unit10English,
        isTitle: false,
        isAuthorNote: false
    )

    public static let unit11 = OnboardingUnit(
        id: 11,
        text: OnboardingPhase43Fixtures.unit11English,
        isTitle: false,
        isAuthorNote: false,
        highlights: [
            OnboardingTextHighlight(term: "Transformer", kind: .properNoun)
        ]
    )

    public static let unit12 = OnboardingUnit(
        id: 12,
        text: OnboardingPhase43Fixtures.unit12English,
        isTitle: false,
        isAuthorNote: false
    )

    public static let phase41Units: [OnboardingUnit] = [titleUnit, firstBodyUnit] + authorUnits + [closingUnit]
    public static let phase42Units: [OnboardingUnit] = [unit7, unit8, unit9, unit10]
    public static let phase43Units: [OnboardingUnit] = [unit11, unit12]
    public static let allUnits: [OnboardingUnit] = phase41Units + phase42Units + phase43Units
}

/// Phase 7-6 (#209): 導覽步驟 ④ 系統朗讀精選聲線選項。
public struct OnboardingSystemVoiceOption: Identifiable, Equatable, Sendable {
    public let id: String
    public let displayName: String
    public let regionLabel: String
    public let preferredNameMatch: String

    public init(id: String, displayName: String, regionLabel: String, preferredNameMatch: String) {
        self.id = id
        self.displayName = displayName
        self.regionLabel = regionLabel
        self.preferredNameMatch = preferredNameMatch
    }

    public static let canonicalTemplates: [(displayName: String, regionLabel: String, match: String, fallbackId: String)] = [
        ("Samantha", "美式 · en-US", "Samantha", "com.apple.voice.onboarding.samantha"),
        ("Alex", "美式 · en-US", "Alex", "com.apple.voice.onboarding.alex"),
        ("Daniel", "英式 · en-GB", "Daniel", "com.apple.voice.onboarding.daniel"),
        ("Ava (進階)", "美式 · en-US", "Ava", "com.apple.voice.onboarding.ava")
    ]
}

/// Phase 4-1 ＋ 4-2 ＋ 4-3 ＋ Phase 7-6 導覽狀態機階段。
public enum OnboardingPhase: Int, CaseIterable, Comparable, Equatable, Sendable {
    case iconReveal = 1
    case morphToReader = 2
    case focusTranslateDemo = 3
    case themeSelection = 4
    case interfaceZoomSelection = 5
    case fontSizeSelection = 6
    case voiceSelection = 7
    case closingNoteDemo = 8
    case phase41CompletedHold = 9
    case interactiveTranslatePrompt = 10
    case vocabLookupAndLibraryDemo = 11
    case manualPhraseExpandDemo = 12
    case aiTranslationPitchDemo = 13
    case aiOutcomeShowcase = 14
    case properNounDemo = 15
    case coreferenceDemo = 16
    case outroShowcase = 17
    case transitioningToMainApp = 18
    case enteredMainApp = 19

    /// 向後相容舊測試／呼叫端名稱：步驟 ④「語音」取代原「語速」。
    public static let speechRateSelection: OnboardingPhase = .voiceSelection

    public static func < (lhs: OnboardingPhase, rhs: OnboardingPhase) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// 是否處於 6 拍電影運鏡開場期間（不可快轉、隱藏左側欄與系統鼠標）。
    public var isIntroSequence: Bool {
        switch self {
        case .iconReveal, .morphToReader, .focusTranslateDemo:
            return true
        case .themeSelection,
             .interfaceZoomSelection,
             .fontSizeSelection,
             .voiceSelection,
             .closingNoteDemo,
             .phase41CompletedHold,
             .interactiveTranslatePrompt,
             .vocabLookupAndLibraryDemo,
             .manualPhraseExpandDemo,
             .aiTranslationPitchDemo,
             .aiOutcomeShowcase,
             .properNounDemo,
             .coreferenceDemo,
             .outroShowcase,
             .transitioningToMainApp,
             .enteredMainApp:
            return false
        }
    }

    /// 是否處於 Phase 4-2 文章內核心功能導覽階段（Units 7~10）。
    public var isPhase42: Bool {
        switch self {
        case .interactiveTranslatePrompt,
             .vocabLookupAndLibraryDemo,
             .manualPhraseExpandDemo,
             .aiTranslationPitchDemo,
             .aiOutcomeShowcase:
            return true
        case .iconReveal,
             .morphToReader,
             .focusTranslateDemo,
             .themeSelection,
             .interfaceZoomSelection,
             .fontSizeSelection,
             .voiceSelection,
             .closingNoteDemo,
             .phase41CompletedHold,
             .properNounDemo,
             .coreferenceDemo,
             .outroShowcase,
             .transitioningToMainApp,
             .enteredMainApp:
            return false
        }
    }

    /// 是否處於 Phase 4-3 進階 AI 閱讀輔助導覽階段（Units 11~12）。
    public var isPhase43: Bool {
        self == .properNounDemo || self == .coreferenceDemo
    }

    /// 是否處於全程自動運鏡動畫期間（開場、4-1 收尾翻譯與 4-3 收尾滑過 README／結尾畫面）。
    public var isAutomatedCinema: Bool {
        isIntroSequence || self == .closingNoteDemo || self == .outroShowcase
    }

    /// 是否處於左側設定欄滑出引導的四個設定步驟（① 主題 → ② 縮放 → ③ 字級 → ④ 語音）。
    public var isSettingsStep: Bool {
        switch self {
        case .themeSelection, .interfaceZoomSelection, .fontSizeSelection, .voiceSelection:
            return true
        case .iconReveal,
             .morphToReader,
             .focusTranslateDemo,
             .closingNoteDemo,
             .phase41CompletedHold,
             .interactiveTranslatePrompt,
             .vocabLookupAndLibraryDemo,
             .manualPhraseExpandDemo,
             .aiTranslationPitchDemo,
             .aiOutcomeShowcase,
             .properNounDemo,
             .coreferenceDemo,
             .outroShowcase,
             .transitioningToMainApp,
             .enteredMainApp:
            return false
        }
    }

    /// 設定進度條序號（1 = 主題、2 = 縮放、3 = 字級、4 = 語音）。
    public var settingsStepIndex: Int? {
        switch self {
        case .themeSelection: return 1
        case .interfaceZoomSelection: return 2
        case .fontSizeSelection: return 3
        case .voiceSelection: return 4
        default: return nil
        }
    }
}

/// 6 拍開場運鏡的細部時間軸節拍。
public enum OnboardingIntroBeat: Int, Equatable, Sendable {
    case iconCentered = 0
    case wordmarkRevealed = 1
    case wordmarkRetracted = 2
    case morphingToReader = 3
    case zoomToTitle = 4
    case cursorApproaching = 5
    case cursorClickingTranslate = 6
    case titleTranslationExpanded = 7
    case pullBackToFullPage = 8
}

/// 語速設定完成後的收尾運鏡節拍：帶過作者短文 → 聚焦結語句 → 模擬鼠標點翻譯展開中文。
public enum OnboardingClosingBeat: Int, Equatable, Sendable {
    case idle = 0
    case glidingUnit2 = 1
    case glidingUnit3 = 2
    case glidingUnit4 = 3
    case glidingUnit5 = 4
    case focusedClosingUnit = 5
    case cursorApproaching = 6
    case cursorClickingTranslate = 7
    case translationExpanded = 8
}

// MARK: - Phase 4-2 Sub-States & Timeline Beats

/// 導覽舞台右側主內容區模式（閱讀器 vs. 單字庫 vs. 詞素庫主頁 vs. 詞素庫字卡拆解）。
public enum OnboardingWorkspaceMode: Equatable, Sendable {
    case reader
    case vocabLibrary
    case morphemeLibraryHome
    case morphemeCardBrowse
}

/// 階段三步驟 ④（`#1 critical`）目前選取的互動詞素方塊。
public enum OnboardingMorphemeBrowseTile: Equatable, Sendable {
    case rootCrit
    case affixIcal
}

/// Phase 4-2 ＋ 7-6 階段三：點字查詳情、1/2/3 熟悉度，與四步「單字庫 → 詞素庫」深入導覽節拍。
public enum OnboardingVocabDemoBeat: Int, CaseIterable, Comparable, Equatable, Sendable {
    case focusArrived = 0
    case cursorApproachingTranslate = 1
    case cursorClickingTranslate = 2
    case translationExpanded = 3
    case cursorApproachingWord = 4
    case cursorClickingWord = 5
    case lookupOpened = 6
    case cursorApproachingAddVocab = 7
    case cursorClickingAddVocab = 8
    case familiarityUnknown1 = 9
    case familiarityLearning2 = 10
    case familiarityMastered3 = 11
    case familiaritySavedAsUnknown = 12
    case mainSidebarSlidingOut = 13
    case awaitingVocabNavClick = 14
    case showingVocabLibrary = 15
    case highlightingWordFamily = 16
    case focusingRootDrawer = 17
    case enteredMorphemeLibraryHome = 18
    case enteredMorphemeCardBrowse = 19
    case awaitingArticlesNavClick = 20
    case returnedToReader = 21

    public static func < (lhs: OnboardingVocabDemoBeat, rhs: OnboardingVocabDemoBeat) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Phase 4-2 第 3 句（Unit 9）：手動「多包一字」補選片語與使用者親手操作節拍。
public enum OnboardingPhraseDemoBeat: Int, CaseIterable, Comparable, Equatable, Sendable {
    case focusArrived = 0
    case cursorApproachingTranslate = 1
    case cursorClickingTranslate = 2
    case translationExpanded = 3
    case cursorApproachingFirstWord = 4
    case cursorClickingFirstWord = 5
    case singleWordLookupOpened = 6
    case awaitingUserExpandRight = 7
    case phraseExpanded = 8

    public static func < (lhs: OnboardingPhraseDemoBeat, rhs: OnboardingPhraseDemoBeat) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Phase 4-2 第 4 句（Unit 10）：離線翻譯翻車與彈出 AI 接入畫面節拍。
public enum OnboardingAIPitchBeat: Int, CaseIterable, Comparable, Equatable, Sendable {
    case focusArrived = 0
    case cursorApproachingTranslate = 1
    case cursorClickingTranslate = 2
    case offlineBlunderRevealed = 3
    case pitchPromptVisible = 4
    case presentingAISheet = 5

    public static func < (lhs: OnboardingAIPitchBeat, rhs: OnboardingAIPitchBeat) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Phase 4-2 第 4 句使用者在 AI 接入畫面的選擇結果。
public enum OnboardingAIChoiceResult: Equatable, Sendable {
    case none
    case connected(OnboardingAIConnectionOutcome)
    case declinedOffline
}

// MARK: - Phase 4-3 Sub-States & Timeline Beats

/// Phase 4-3 第 5 句（Unit 11）：專有名詞自動辨識運鏡節拍。
public enum OnboardingProperNounDemoBeat: Int, CaseIterable, Comparable, Equatable, Sendable {
    case focusArrived = 0
    case cursorApproachingTranslate = 1
    case cursorClickingTranslate = 2
    case translationExpanded = 3
    case cursorApproachingProperNoun = 4
    case cursorClickingProperNoun = 5
    case properNounLookupOpened = 6
    case calloutRevealed = 7

    public static func < (lhs: OnboardingProperNounDemoBeat, rhs: OnboardingProperNounDemoBeat) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Phase 4-3 第 6 句（Unit 12）：指代釐清跨句連線運鏡節拍。
public enum OnboardingCoreferenceDemoBeat: Int, CaseIterable, Comparable, Equatable, Sendable {
    case focusArrived = 0
    case cursorApproachingTranslate = 1
    case cursorClickingTranslate = 2
    case translationExpanded = 3
    case cursorApproachingPronoun = 4
    case cursorClickingPronoun = 5
    case coreferenceResolved = 6
    case calloutRevealed = 7

    public static func < (lhs: OnboardingCoreferenceDemoBeat, rhs: OnboardingCoreferenceDemoBeat) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Phase 4-3 收尾運鏡節拍：快速滑過英文 README 文字 → 上浮柔光轉場至結尾品牌頁（「導覽結束！」）→ 再次上浮柔光回主程式。
public enum OnboardingOutroBeat: Int, CaseIterable, Comparable, Equatable, Sendable {
    case idle = 0
    case glidingReadme = 1
    case liftingReaderToGlow = 2
    case revealingFarewellCard = 3
    case farewellIconCentered = 4
    case farewellWordmarkRevealed = 5
    case farewellWordmarkRetracted = 6

    public static func < (lhs: OnboardingOutroBeat, rhs: OnboardingOutroBeat) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Phase 4-3 方案 C「紙頁上浮＋柔光過渡」轉場節拍。
public enum OnboardingTransitionBeat: Int, CaseIterable, Comparable, Equatable, Sendable {
    case idle = 0
    case paperLifting = 1
    case glowRevealingApp = 2
    case settlingFocus = 3

    public static func < (lhs: OnboardingTransitionBeat, rhs: OnboardingTransitionBeat) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Phase 7-6 (#211 / #215): Kokoro-82M 導覽列小卡跨畫面停靠位置與自適應寬度（高處 ↔ 低處平滑位移）。
public enum OnboardingKokoroNoticePlacement: Equatable, Sendable {
    case settingsSidebar
    case floatingBottomLeft
    case mainSidebar

    public var cardBaseWidth: CGFloat {
        switch self {
        case .settingsSidebar:
            return 240
        case .floatingBottomLeft, .mainSidebar:
            return SidebarNoticeMotionTokens.cardWidth
        }
    }

    public var leadingPadding: CGFloat {
        switch self {
        case .settingsSidebar: return 20
        case .floatingBottomLeft: return 16
        case .mainSidebar: return 12
        }
    }

    public var bottomPadding: CGFloat {
        switch self {
        case .settingsSidebar: return 68
        case .floatingBottomLeft: return 16
        case .mainSidebar: return 71
        }
    }
}

/// Phase 4-1 ＋ Phase 4-2 ＋ Phase 4-3 導覽狀態控制器（透過 `SpeechSynthesizing`、`OnboardingAIVerifying` 與 `OnboardingTTSDownloadControlling` 接縫支援離線測試）。
@MainActor @Observable
public final class OnboardingController {
    public private(set) var phase: OnboardingPhase { didSet { syncDerivedState() } }
    public private(set) var introBeat: OnboardingIntroBeat
    public private(set) var closingBeat: OnboardingClosingBeat { didSet { syncDerivedState() } }
    public private(set) var selectedTheme: AppTheme = .paper
    public private(set) var selectedInterfaceZoom: InterfaceZoom = .default
    public private(set) var selectedFontSize: ReaderFontSize = .standard
    public private(set) var selectedSpeechRate: SpeechRate = .standard
    public private(set) var selectedSpeechEngine: SpeechEngineKind = .system
    public private(set) var selectedSystemVoiceId: String? = nil
    public private(set) var selectedKokoroVoiceId: String = AppPreferences.defaultNeuralSpeechVoiceId
    public private(set) var isReplayMode: Bool = false
    public let platformCapabilities: SpeechPlatformCapabilities
    public var supportsLocalNeuralTTS: Bool { platformCapabilities.supportsLocalNeuralTTS }
    public private(set) var isSpeaking: Bool = false
    // Phase 7-6 (#211) Kokoro-82M 背景下載與取消確認狀態
    public private(set) var kokoroDownloadState: OnboardingKokoroDownloadState = .notInstalled
    public private(set) var isCancelKokoroConfirmPresented: Bool = false { didSet { syncDerivedState() } }
    public private(set) var isPausedForKokoroCancelConfirm: Bool = false { didSet { syncDerivedState() } }
    public private(set) var didSkip: Bool = false
    public private(set) var isTitleTranslationVisible: Bool
    public private(set) var isClosingTranslationVisible: Bool
    public private(set) var replayGeneration: Int = 0

    // Phase 4-2 狀態屬性
    public private(set) var workspaceMode: OnboardingWorkspaceMode = .reader
    public private(set) var selectedMorphemeBrowseTile: OnboardingMorphemeBrowseTile = .rootCrit
    public private(set) var isMainNavSidebarVisible: Bool = false
    public private(set) var vocabDemoBeat: OnboardingVocabDemoBeat = .focusArrived { didSet { syncDerivedState() } }
    public private(set) var phraseDemoBeat: OnboardingPhraseDemoBeat = .focusArrived { didSet { syncDerivedState() } }
    public private(set) var aiPitchBeat: OnboardingAIPitchBeat = .focusArrived
    public private(set) var isUnit7TranslationVisible: Bool
    public private(set) var isUnit8TranslationVisible: Bool
    public private(set) var isUnit9TranslationVisible: Bool
    public private(set) var unit10DisplayedTranslation: String? = nil
    public private(set) var isUnit10BlunderStyle: Bool = false
    public private(set) var criticalFamiliarity: Familiarity? = nil
    public private(set) var savedOnboardingVocabLemma: String? = nil
    public private(set) var isPhraseExpandedToFigureOut: Bool = false
    public private(set) var isAIPitchSheetPresented: Bool = false { didSet { syncDerivedState() } }
    public private(set) var selectedAIProvider: AIProviderKind = .google
    public private(set) var selectedAPIKeyStorageMode: APIKeyStorageMode = .keychain
    public var aiKeyDraft: String = ""
    public var aiCustomBaseURLDraft: String = ""
    public private(set) var isVerifyingAI: Bool = false
    public private(set) var aiVerificationError: String? = nil
    public private(set) var aiChoiceResult: OnboardingAIChoiceResult = .none { didSet { syncDerivedState() } }
    public private(set) var verifiedAIConnectionRequest: OnboardingAIConnectionRequest? = nil
    public private(set) var phase42Generation: Int = 0

    // Phase 4-3 狀態屬性
    public private(set) var properNounDemoBeat: OnboardingProperNounDemoBeat = .focusArrived { didSet { syncDerivedState() } }
    public private(set) var coreferenceDemoBeat: OnboardingCoreferenceDemoBeat = .focusArrived { didSet { syncDerivedState() } }
    public private(set) var outroBeat: OnboardingOutroBeat = .idle { didSet { syncDerivedState() } }
    public private(set) var readmeGlideAnchorIndex: Int? = nil
    public private(set) var transitionBeat: OnboardingTransitionBeat = .idle
    public private(set) var stepSkipBeat: OnboardingTransitionBeat = .idle { didSet { syncDerivedState() } }
    public private(set) var pendingStepSkipTarget: OnboardingPhase? = nil
    public private(set) var isUnit11TranslationVisible: Bool
    public private(set) var isUnit12TranslationVisible: Bool
    public private(set) var isPausedForLateAIConnect: Bool = false { didSet { syncDerivedState() } }

    /// 是否正在呈現「導覽結束！」結尾品牌畫面（含第一次上浮柔光切換進場與第二次上浮柔光離開進主程式）。
    public var isShowingOutroFarewell: Bool {
        (phase == .outroShowcase && outroBeat >= .liftingReaderToGlow)
            || (phase == .transitioningToMainApp && !didSkip && outroBeat >= .farewellIconCentered)
    }

    /// 左側設定欄僅於三個設定步驟出現；開場、收尾運鏡、4-2、4-3 與轉場後全程隱藏。
    public private(set) var isLeftSidebarVisible: Bool = false
    /// 自動運鏡期間隱藏真實系統鼠標；以儲存屬性快取，僅於實際翻轉時通知觀察者，避免節拍細微推進重繪整頁。
    public private(set) var isCursorHidden: Bool = true
    /// 略過按鈕僅於 Phase 4-3（專有名詞與指代釐清）且「真實鼠標可見」、未開啟 AI 彈窗與非步驟轉場中時才浮現。
    public private(set) var isSkipAvailable: Bool = false
    /// 當前聚焦句索引：僅在焦點實際移動到不同句子時通知觀察者。
    public private(set) var focusedUnitIndex: Int? = nil
    /// 第 5 句／第 6 句未接入 AI 時，畫面右下角補接小按鈕是否顯示。
    public private(set) var isLateAIConnectButtonVisible: Bool = false

    private var skippedFromUnitIndex: Int? = nil { didSet { syncDerivedState() } }
    private var kokoroPauseResumeContinuations: [UUID: CheckedContinuation<Void, Never>] = [:]
    private let speechService: any SpeechSynthesizing
    private let aiVerifier: any OnboardingAIVerifying
    private let ttsDownloadController: any OnboardingTTSDownloadControlling
    var downloadControllerForHandoff: any OnboardingTTSDownloadControlling { ttsDownloadController }

    public var hasConnectedAI: Bool {
        if case .connected = aiChoiceResult { return true }
        return false
    }

    public init(
        speechService: any SpeechSynthesizing = SystemSpeechService(),
        aiVerifier: any OnboardingAIVerifying = SimulatedOnboardingAIVerifier(),
        ttsDownloadController: (any OnboardingTTSDownloadControlling)? = nil,
        initialPhase: OnboardingPhase = .iconReveal,
        platformCapabilities: SpeechPlatformCapabilities = .current,
        isReplayMode: Bool = false
    ) {
        self.speechService = speechService
        self.aiVerifier = aiVerifier
        self.ttsDownloadController = ttsDownloadController ?? NoOpOnboardingTTSDownloadController()
        self.platformCapabilities = platformCapabilities
        self.isReplayMode = isReplayMode
        self.phase = initialPhase
        self.introBeat = Self.defaultIntroBeat(for: initialPhase)
        self.closingBeat = initialPhase >= .phase41CompletedHold ? .translationExpanded : .idle
        self.isTitleTranslationVisible = !initialPhase.isIntroSequence
        self.isClosingTranslationVisible = initialPhase >= .phase41CompletedHold
        self.isUnit7TranslationVisible = initialPhase > .interactiveTranslatePrompt
        self.isUnit8TranslationVisible = initialPhase > .vocabLookupAndLibraryDemo
        self.isUnit9TranslationVisible = initialPhase > .manualPhraseExpandDemo
        self.isUnit11TranslationVisible = initialPhase > .properNounDemo
        self.isUnit12TranslationVisible = initialPhase > .coreferenceDemo
        if initialPhase > .vocabLookupAndLibraryDemo {
            self.criticalFamiliarity = .unknown
            self.savedOnboardingVocabLemma = "critical"
        }
        if initialPhase > .manualPhraseExpandDemo {
            self.isPhraseExpandedToFigureOut = true
        }
        if initialPhase >= .aiOutcomeShowcase {
            self.unit10DisplayedTranslation = OnboardingPhase42Fixtures.unit10OfflineReassuranceZh
        }
        self.speechService.speechRate = .standard
        self.speechService.onSpeakingStateChanged = { [weak self] speaking in
            self?.isSpeaking = speaking
        }
        if let voiceProvider = speechService as? any OnboardingSystemVoiceProviding {
            self.selectedSystemVoiceId = voiceProvider.selectedSystemVoiceId
        }
        self.ttsDownloadController.onDownloadStateChanged = { [weak self] newState in
            self?.handleKokoroDownloadStateChanged(newState)
        }
        self.ttsDownloadController.refreshInstalledState()
        self.kokoroDownloadState = self.ttsDownloadController.downloadState
        self.syncDerivedState()
    }

    /// 小卡在 4-1 設定側欄（高）、全寬閱讀階段（低）、Unit 8 主側欄（高）之間平滑切換。
    public var kokoroNoticePlacement: OnboardingKokoroNoticePlacement {
        if phase.isSettingsStep { return .settingsSidebar }
        if isMainNavSidebarVisible { return .mainSidebar }
        return .floatingBottomLeft
    }

    /// 導覽列下載小卡是否顯示（已完成於進入導覽前之重播狀態不彈下載進度卡）。
    public var isKokoroNoticeCardVisible: Bool {
        guard supportsLocalNeuralTTS, phase >= .voiceSelection, phase < .outroShowcase else {
            return false
        }
        return kokoroDownloadState.shouldDisplayInNoticeCard
    }

    /// 導覽結束進入主畫面時是否需要無縫接手 Kokoro-82M 下載進度或就緒小卡。
    public var shouldHandOffKokoroDownloadToMainApp: Bool {
        guard supportsLocalNeuralTTS else { return false }
        return kokoroDownloadState.shouldDisplayInNoticeCard
    }

    private func handleKokoroDownloadStateChanged(_ newState: OnboardingKokoroDownloadState) {
        kokoroDownloadState = newState
        if case .failed = newState {
            // 失敗時自動降級回 macOS 系統朗讀
            selectedSpeechEngine = .system
        }
        if !newState.isBusy && (isCancelKokoroConfirmPresented || isPausedForKokoroCancelConfirm) {
            isCancelKokoroConfirmPresented = false
            isPausedForKokoroCancelConfirm = false
            resumeKokoroPauseWaiters()
        }
        // 注意：導覽中途完成時刻意不切換朗讀引擎、不開啟聲線浮層，待進入主畫面才啟用。
    }

    /// 步驟 ④ 點選 Kokoro-82M 啟動非阻塞背景下載（若本機已安裝則不重複下載 425 MB）。
    public func startKokoroDownload() {
        guard supportsLocalNeuralTTS else { return }
        ttsDownloadController.refreshInstalledState()
        if ttsDownloadController.downloadState.isReady {
            kokoroDownloadState = ttsDownloadController.downloadState
            return
        }
        guard !kokoroDownloadState.isBusy else { return }
        ttsDownloadController.startDownload()
    }

    /// 錯誤態小卡點擊「重試」重新發起下載。
    public func retryKokoroDownload() {
        guard supportsLocalNeuralTTS, !kokoroDownloadState.isBusy else { return }
        ttsDownloadController.retryDownload()
    }

    /// 點擊下載小卡右上角 `×`：真正暫停導覽時間軸並彈出 `GlossaConfirmModal` 二次確認，不重設當前階段。
    public func requestCancelKokoroDownload() {
        guard kokoroDownloadState.isBusy, !isCancelKokoroConfirmPresented else { return }
        isCancelKokoroConfirmPresented = true
        isPausedForKokoroCancelConfirm = true
    }

    /// 確認取消下載：中止背景下載、退回系統朗讀並從原進度／原節拍續播導覽。
    public func confirmCancelKokoroDownload() {
        ttsDownloadController.cancelDownload()
        kokoroDownloadState = .notInstalled
        selectedSpeechEngine = .system
        isCancelKokoroConfirmPresented = false
        isPausedForKokoroCancelConfirm = false
        resumeKokoroPauseWaiters()
    }

    /// 關閉取消確認視窗並保留背景下載，從原進度／原節拍續播導覽。
    public func dismissCancelKokoroConfirm() {
        guard isCancelKokoroConfirmPresented || isPausedForKokoroCancelConfirm else { return }
        isCancelKokoroConfirmPresented = false
        isPausedForKokoroCancelConfirm = false
        resumeKokoroPauseWaiters()
    }

    /// 暫停中掛起等待取消確認視窗關閉；若任務取消則安全退出不洩漏 continuation。
    public func waitWhilePausedForKokoroCancelConfirm() async {
        while isPausedForKokoroCancelConfirm && !Task.isCancelled {
            let waiterId = UUID()
            await withTaskCancellationHandler {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    guard isPausedForKokoroCancelConfirm, !Task.isCancelled else {
                        continuation.resume()
                        return
                    }
                    kokoroPauseResumeContinuations[waiterId] = continuation
                }
            } onCancel: {
                Task { @MainActor [weak self] in
                    self?.cancelKokoroPauseWaiter(id: waiterId)
                }
            }
        }
    }

    /// 可暫停／續播的導覽等待輔助函式：分段睡滿剩餘毫秒，取消確認開啟時於原節拍與剩餘秒數原地凍結。
    public func sleepWhileChoreographyActive(
        phase expected: OnboardingPhase,
        generation: Int,
        milliseconds: Int,
        sliceMilliseconds: Int = 50,
        sleep: @escaping @Sendable (Int) async throws -> Void = { ms in
            try await Task.sleep(for: .milliseconds(ms))
        }
    ) async -> Bool {
        var remaining = max(0, milliseconds)
        let chunk = max(1, sliceMilliseconds)
        while true {
            if isPausedForKokoroCancelConfirm {
                await waitWhilePausedForKokoroCancelConfirm()
            }
            guard !Task.isCancelled, phase == expected, phase42Generation == generation else {
                return false
            }
            if remaining <= 0 {
                return true
            }
            let step = min(remaining, chunk)
            do {
                try await sleep(step)
            } catch {
                return false
            }
            remaining -= step
        }
    }

    private func resumeKokoroPauseWaiters() {
        guard !kokoroPauseResumeContinuations.isEmpty else { return }
        let waiters = Array(kokoroPauseResumeContinuations.values)
        kokoroPauseResumeContinuations.removeAll()
        for waiter in waiters {
            waiter.resume()
        }
    }

    private func cancelKokoroPauseWaiter(id: UUID) {
        if let waiter = kokoroPauseResumeContinuations.removeValue(forKey: id) {
            waiter.resume()
        }
    }

    /// 步驟 ④ 顯示的 4 組系統英文聲線（優先配對本機已安裝同名最高品質聲線，找不到則回傳穩定預設 ID）。
    public var onboardingSystemVoiceOptions: [OnboardingSystemVoiceOption] {
        let installed = (speechService as? any OnboardingSystemVoiceProviding)?.availableOnboardingSystemVoices() ?? []
        return OnboardingSystemVoiceOption.canonicalTemplates.map { template in
            let matched = installed
                .filter { !SystemSpeechService.isNoveltyVoice($0) && $0.name.localizedCaseInsensitiveContains(template.match) }
                .sorted { lhs, rhs in
                    if lhs.qualityRank != rhs.qualityRank { return lhs.qualityRank > rhs.qualityRank }
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                }
                .first
            return OnboardingSystemVoiceOption(
                id: matched?.id ?? template.fallbackId,
                displayName: template.displayName,
                regionLabel: template.regionLabel,
                preferredNameMatch: template.match
            )
        }
    }

    /// 目前實際選取的系統聲線 ID（若尚未指定則預設對齊第一項 Samantha）。
    public var resolvedOnboardingSystemVoiceId: String {
        let options = onboardingSystemVoiceOptions
        if let selectedSystemVoiceId, !selectedSystemVoiceId.isEmpty {
            return selectedSystemVoiceId
        }
        return options.first?.id ?? OnboardingSystemVoiceOption.canonicalTemplates[0].fallbackId
    }

    /// 目前選取的系統聲線顯示名稱（供步驟 ④ 下載中卡片顯示暫代聲線）。
    public var resolvedOnboardingSystemVoiceDisplayName: String {
        let resolvedId = resolvedOnboardingSystemVoiceId
        if let option = onboardingSystemVoiceOptions.first(where: { $0.id == resolvedId }) {
            return "\(option.displayName) (\(option.regionLabel.replacingOccurrences(of: "美式 · ", with: "").replacingOccurrences(of: "英式 · ", with: "")))"
        }
        return "Samantha (en-US)"
    }

    public var palette: ThemePalette {
        ThemePalette.forTheme(selectedTheme)
    }

    private func syncDerivedState() {
        let nextLeftSidebar = phase.isSettingsStep
        if isLeftSidebarVisible != nextLeftSidebar {
            isLeftSidebarVisible = nextLeftSidebar
        }

        let nextCursorHidden: Bool = {
            if isCancelKokoroConfirmPresented { return false }
            return switch phase {
            case .iconReveal, .morphToReader, .focusTranslateDemo, .closingNoteDemo, .outroShowcase:
                true
            case .vocabLookupAndLibraryDemo:
                vocabDemoBeat < .awaitingVocabNavClick
            case .manualPhraseExpandDemo:
                phraseDemoBeat < .awaitingUserExpandRight
            case .aiTranslationPitchDemo:
                !isAIPitchSheetPresented
            case .properNounDemo:
                properNounDemoBeat < .properNounLookupOpened && !isAIPitchSheetPresented
            case .coreferenceDemo:
                coreferenceDemoBeat < .coreferenceResolved && !isAIPitchSheetPresented
            case .themeSelection,
                 .interfaceZoomSelection,
                 .fontSizeSelection,
                 .voiceSelection,
                 .phase41CompletedHold,
                 .interactiveTranslatePrompt,
                 .aiOutcomeShowcase,
                 .transitioningToMainApp,
                 .enteredMainApp:
                false
            }
        }()
        if isCursorHidden != nextCursorHidden {
            isCursorHidden = nextCursorHidden
        }

        let nextSkipAvailable = !nextCursorHidden && phase.isPhase43 && !isAIPitchSheetPresented && stepSkipBeat == .idle
        if isSkipAvailable != nextSkipAvailable {
            isSkipAvailable = nextSkipAvailable
        }

        let nextLateAIButtonVisible = !nextCursorHidden && phase.isPhase43 && !hasConnectedAI && !isAIPitchSheetPresented && stepSkipBeat == .idle
        if isLateAIConnectButtonVisible != nextLateAIButtonVisible {
            isLateAIConnectButtonVisible = nextLateAIButtonVisible
        }

        let nextFocused: Int? = switch phase {
        case .iconReveal:
            nil
        case .morphToReader, .focusTranslateDemo, .themeSelection, .interfaceZoomSelection, .fontSizeSelection:
            0
        case .voiceSelection:
            1
        case .closingNoteDemo:
            switch closingBeat {
            case .idle: 1
            case .glidingUnit2: 2
            case .glidingUnit3: 3
            case .glidingUnit4: 4
            case .glidingUnit5: 5
            case .focusedClosingUnit, .cursorApproaching, .cursorClickingTranslate, .translationExpanded:
                6
            }
        case .phase41CompletedHold:
            6
        case .interactiveTranslatePrompt:
            7
        case .vocabLookupAndLibraryDemo:
            8
        case .manualPhraseExpandDemo:
            9
        case .aiTranslationPitchDemo, .aiOutcomeShowcase:
            10
        case .properNounDemo:
            11
        case .coreferenceDemo:
            12
        case .outroShowcase:
            nil
        case .transitioningToMainApp, .enteredMainApp:
            skippedFromUnitIndex ?? 12
        }
        if focusedUnitIndex != nextFocused {
            focusedUnitIndex = nextFocused
        }
    }

    // MARK: - Intro Sequence Controls

    /// 自動運鏡期間不開放點擊或空白鍵／Enter 快轉。
    public func handleIntroTapOrConfirmKey() {
        // 刻意不執行任何動作：維持完整運鏡節奏。
    }

    /// 由電影運鏡時間軸自動推進開場階段。
    public func advanceIntroPhase() {
        switch phase {
        case .iconReveal:
            phase = .morphToReader
            introBeat = .morphingToReader
        case .morphToReader:
            phase = .focusTranslateDemo
            introBeat = .zoomToTitle
        case .focusTranslateDemo:
            isTitleTranslationVisible = true
            introBeat = .pullBackToFullPage
            phase = .themeSelection
        case .themeSelection,
             .interfaceZoomSelection,
             .fontSizeSelection,
             .voiceSelection,
             .closingNoteDemo,
             .phase41CompletedHold,
             .interactiveTranslatePrompt,
             .vocabLookupAndLibraryDemo,
             .manualPhraseExpandDemo,
             .aiTranslationPitchDemo,
             .aiOutcomeShowcase,
             .properNounDemo,
             .coreferenceDemo,
             .outroShowcase,
             .transitioningToMainApp,
             .enteredMainApp:
            break
        }
    }

    /// 同步細部開場節拍，供 SwiftUI 運鏡時間軸驅動各拍轉場。
    public func applyIntroBeat(_ beat: OnboardingIntroBeat) {
        guard phase.isIntroSequence else { return }
        introBeat = beat
        switch beat {
        case .iconCentered, .wordmarkRevealed, .wordmarkRetracted:
            phase = .iconReveal
        case .morphingToReader:
            phase = .morphToReader
        case .zoomToTitle, .cursorApproaching, .cursorClickingTranslate:
            phase = .focusTranslateDemo
        case .titleTranslationExpanded, .pullBackToFullPage:
            phase = .focusTranslateDemo
            isTitleTranslationVisible = true
        }
    }

    // MARK: - Settings Steps ① ② ③ ④

    public func selectTheme(_ theme: AppTheme) {
        selectedTheme = theme
    }

    public func selectInterfaceZoom(_ zoom: InterfaceZoom) {
        selectedInterfaceZoom = zoom
    }

    public func zoomInInterface() {
        selectedInterfaceZoom = selectedInterfaceZoom.zoomedIn()
    }

    public func zoomOutInterface() {
        selectedInterfaceZoom = selectedInterfaceZoom.zoomedOut()
    }

    public func resetInterfaceZoom() {
        selectedInterfaceZoom = .default
    }

    public func selectFontSize(_ fontSize: ReaderFontSize) {
        selectedFontSize = fontSize
    }

    /// 靜默套用主程式既有偏好（不觸發朗讀），供正式 App 初始化與設定頁重播導覽同步初始值。
    public func applyInitialPreferences(_ prefs: AppPreferences) {
        selectedTheme = prefs.theme
        selectedInterfaceZoom = prefs.interfaceZoom
        selectedFontSize = prefs.fontSize
        selectedSpeechRate = prefs.speechRate
        selectedSpeechEngine = supportsLocalNeuralTTS ? prefs.speechEngine : .system
        selectedSystemVoiceId = prefs.systemSpeechVoiceId
        selectedKokoroVoiceId = prefs.neuralSpeechVoiceId
        speechService.speechRate = prefs.speechRate
        if let voiceProvider = speechService as? any OnboardingSystemVoiceProviding {
            voiceProvider.selectedSystemVoiceId = prefs.systemSpeechVoiceId
        }
    }

    public func goToNextSettingsStep() {
        switch phase {
        case .themeSelection:
            phase = .interfaceZoomSelection
        case .interfaceZoomSelection:
            phase = .fontSizeSelection
        case .fontSizeSelection:
            phase = .voiceSelection
        case .voiceSelection:
            finish()
        case .iconReveal,
             .morphToReader,
             .focusTranslateDemo,
             .closingNoteDemo,
             .phase41CompletedHold,
             .interactiveTranslatePrompt,
             .vocabLookupAndLibraryDemo,
             .manualPhraseExpandDemo,
             .aiTranslationPitchDemo,
             .aiOutcomeShowcase,
             .properNounDemo,
             .coreferenceDemo,
             .outroShowcase,
             .transitioningToMainApp,
             .enteredMainApp:
            break
        }
    }

    public func goToPreviousSettingsStep() {
        switch phase {
        case .interfaceZoomSelection:
            phase = .themeSelection
        case .fontSizeSelection:
            phase = .interfaceZoomSelection
        case .voiceSelection:
            stopSpeech()
            phase = .fontSizeSelection
        case .iconReveal,
             .morphToReader,
             .focusTranslateDemo,
             .themeSelection,
             .closingNoteDemo,
             .phase41CompletedHold,
             .interactiveTranslatePrompt,
             .vocabLookupAndLibraryDemo,
             .manualPhraseExpandDemo,
             .aiTranslationPitchDemo,
             .aiOutcomeShowcase,
             .properNounDemo,
             .coreferenceDemo,
             .outroShowcase,
             .transitioningToMainApp,
             .enteredMainApp:
            break
        }
    }

    public func jumpToSettingsStep(_ target: OnboardingPhase) {
        guard target.isSettingsStep else { return }
        guard phase.isSettingsStep || phase == .phase41CompletedHold || phase == .enteredMainApp else { return }
        if phase == .voiceSelection && target != .voiceSelection {
            stopSpeech()
        }
        resetPhase42State(resetDrafts: false)
        isTitleTranslationVisible = true
        isClosingTranslationVisible = false
        closingBeat = .idle
        didSkip = false
        phase = target
        phase42Generation += 1
    }

    // MARK: - Speech Audition Lifecycle

    /// 切換 macOS 系統英文聲線並立即以該聲線試聽正文第 1 句（先停再播）。
    public func selectSystemVoiceAndAudition(_ voiceId: String) {
        selectedSpeechEngine = .system
        selectedSystemVoiceId = voiceId
        speechService.stop()
        speechService.speechRate = selectedSpeechRate
        speakOnboardingSentenceWithSystemVoice(OnboardingArticleFixture.speechAuditionSentence)
        isSpeaking = speechService.isSpeaking
    }

    /// 切換語速檔位並立即以該倍率朗讀正文第 1 句（先停再播，確保切換俐落無殘音）。
    public func selectSpeechRateAndAudition(_ rate: SpeechRate) {
        selectedSpeechRate = rate
        speechService.stop()
        speechService.speechRate = rate
        speakOnboardingSentenceWithSystemVoice(OnboardingArticleFixture.speechAuditionSentence)
        isSpeaking = speechService.isSpeaking
    }

    public func toggleSpeechAudition() {
        if isSpeaking || speechService.isSpeaking {
            stopSpeech()
        } else {
            speechService.speechRate = selectedSpeechRate
            speakOnboardingSentenceWithSystemVoice(OnboardingArticleFixture.speechAuditionSentence)
            isSpeaking = speechService.isSpeaking
        }
    }

    private func speakOnboardingSentenceWithSystemVoice(_ text: String) {
        if let voiceProvider = speechService as? any OnboardingSystemVoiceProviding {
            voiceProvider.speakWithSystemVoice(text, voiceIdentifier: resolvedOnboardingSystemVoiceId)
        } else {
            speechService.speak(text)
        }
    }

    public func stopSpeech() {
        speechService.stop()
        isSpeaking = false
    }

    // MARK: - Closing Note Demo & 4-1 -> 4-2 Transition

    /// 步驟 ③ 按下「完成設定」：停音、收起左側設定欄、進入帶過作者短文與結語句翻譯的收尾運鏡。
    public func finish() {
        stopSpeech()
        didSkip = false
        resetPhase42State(resetDrafts: false)
        isTitleTranslationVisible = true
        isClosingTranslationVisible = false
        closingBeat = .idle
        phase = .closingNoteDemo
        phase42Generation += 1
    }

    /// 推進收尾運鏡節拍（帶過 Units 2~5 → 聚焦 Unit 6 → 模擬鼠標點擊翻譯 → 展開中文）。
    public func applyClosingBeat(_ beat: OnboardingClosingBeat) {
        guard phase == .closingNoteDemo else { return }
        closingBeat = beat
        if beat == .translationExpanded {
            isClosingTranslationVisible = true
        }
    }

    /// 結束 4-1 收尾運鏡：顯示結語句譯文、恢復真實鼠標並浮現右上角「略過」按鈕，停留片刻後無縫銜接 4-2。
    public func completeClosingDemo() {
        guard phase == .closingNoteDemo else { return }
        closingBeat = .translationExpanded
        isClosingTranslationVisible = true
        didSkip = false
        skippedFromUnitIndex = nil
        phase = .phase41CompletedHold
    }

    /// 從 4-1 結語句停留階段（Unit 6）無縫推進至 Phase 4-2 第 1 句（Unit 7）。
    public func advanceFromPhase41HoldToPhase42() {
        guard phase == .phase41CompletedHold else { return }
        resetPhase42State(resetDrafts: false)
        isTitleTranslationVisible = true
        isClosingTranslationVisible = true
        didSkip = false
        phase = .interactiveTranslatePrompt
        phase42Generation += 1
    }

    // MARK: - Phase 4-2 Controls (Units 7 ~ 10)

    /// 預覽專用「從 4-2 開始」／「從 4-2 重播」跳轉入口：
    /// 立即停音、保留 4-1 已展開的標題與結語句譯文、重設 4-2 狀態並進入 Unit 7 互動翻譯提示。
    public func jumpToPhase42Start() {
        stopSpeech()
        didSkip = false
        introBeat = .pullBackToFullPage
        closingBeat = .translationExpanded
        isTitleTranslationVisible = true
        isClosingTranslationVisible = true
        resetPhase42State(resetDrafts: true)
        phase = .interactiveTranslatePrompt
        phase42Generation += 1
    }

    /// Unit 7：使用者親手點擊「翻譯」鈕或按 `T` 鍵展開第 1 句中文翻譯。
    public func triggerInteractiveUnit7Translation() {
        guard phase == .interactiveTranslatePrompt else { return }
        isUnit7TranslationVisible = true
    }

    /// Unit 7：使用者點擊「朗讀」鈕或按 `R` 鍵試聽／停止朗讀第 1 句。
    public func toggleInteractiveUnit7Speech() {
        guard phase == .interactiveTranslatePrompt else { return }
        if isSpeaking || speechService.isSpeaking {
            stopSpeech()
        } else {
            speechService.speechRate = selectedSpeechRate
            speakOnboardingSentenceWithSystemVoice(OnboardingPhase42Fixtures.unit7English)
            isSpeaking = speechService.isSpeaking
        }
    }

    /// Unit 7 -> Unit 8：必須先展開第 1 句中文翻譯，才允許按 `↓` 或點擊下一句推進至第 2 句。
    public func advanceFromInteractiveUnit7ToUnit8() {
        guard phase == .interactiveTranslatePrompt, isUnit7TranslationVisible else { return }
        stopSpeech()
        vocabDemoBeat = .focusArrived
        isUnit8TranslationVisible = false
        criticalFamiliarity = nil
        savedOnboardingVocabLemma = nil
        isMainNavSidebarVisible = false
        workspaceMode = .reader
        phase = .vocabLookupAndLibraryDemo
    }

    /// Unit 8：推進查詞、1/2/3 三段熟悉度與單字庫詞族展示節拍。
    public func applyVocabDemoBeat(_ beat: OnboardingVocabDemoBeat) {
        guard phase == .vocabLookupAndLibraryDemo else { return }
        vocabDemoBeat = beat
        isUnit8TranslationVisible = beat >= .translationExpanded

        switch beat {
        case .focusArrived,
             .cursorApproachingTranslate,
             .cursorClickingTranslate,
             .translationExpanded,
             .cursorApproachingWord,
             .cursorClickingWord,
             .lookupOpened,
             .cursorApproachingAddVocab,
             .cursorClickingAddVocab:
            criticalFamiliarity = nil
            savedOnboardingVocabLemma = nil
        case .familiarityUnknown1:
            criticalFamiliarity = .unknown
            savedOnboardingVocabLemma = "critical"
        case .familiarityLearning2:
            criticalFamiliarity = .learning
            savedOnboardingVocabLemma = "critical"
        case .familiarityMastered3:
            criticalFamiliarity = .mastered
            savedOnboardingVocabLemma = "critical"
        case .familiaritySavedAsUnknown,
             .mainSidebarSlidingOut,
             .awaitingVocabNavClick,
             .showingVocabLibrary,
             .highlightingWordFamily,
             .focusingRootDrawer,
             .enteredMorphemeLibraryHome,
             .enteredMorphemeCardBrowse,
             .awaitingArticlesNavClick,
             .returnedToReader:
            criticalFamiliarity = .unknown
            savedOnboardingVocabLemma = "critical"
        }

        isMainNavSidebarVisible = beat >= .mainSidebarSlidingOut
        switch beat {
        case .showingVocabLibrary, .highlightingWordFamily, .focusingRootDrawer, .awaitingArticlesNavClick:
            workspaceMode = .vocabLibrary
        case .enteredMorphemeLibraryHome:
            workspaceMode = .morphemeLibraryHome
        case .enteredMorphemeCardBrowse:
            workspaceMode = .morphemeCardBrowse
        default:
            workspaceMode = .reader
        }
    }

    /// 階段三 步驟 ① → 步驟 ②：從「其他詞性與關聯字」推進至全寬「字根拆解」。
    public func advanceVocabShowcaseToRootDrawer() {
        guard phase == .vocabLookupAndLibraryDemo,
              vocabDemoBeat == .showingVocabLibrary || vocabDemoBeat == .highlightingWordFamily else {
            return
        }
        applyVocabDemoBeat(.focusingRootDrawer)
    }

    /// 階段三 步驟 ② → 步驟 ③：從單字庫字根抽屜進入詞素庫 `crit` 主頁。
    public func openMorphemeLibraryFromVocabRootDrawer() {
        guard phase == .vocabLookupAndLibraryDemo, vocabDemoBeat == .focusingRootDrawer else { return }
        applyVocabDemoBeat(.enteredMorphemeLibraryHome)
    }

    /// 階段三 步驟 ③ 返回列：返回單字庫 `critical` 字根拆解步驟。
    public func returnToVocabFromMorphemeHome() {
        guard phase == .vocabLookupAndLibraryDemo, vocabDemoBeat == .enteredMorphemeLibraryHome else { return }
        applyVocabDemoBeat(.focusingRootDrawer)
    }

    /// 階段三 步驟 ③ → 步驟 ④：點進 `#1 critical` 互動詞素字卡拆解瀏覽頁。
    public func openMorphemeCardBrowseFromHome() {
        guard phase == .vocabLookupAndLibraryDemo, vocabDemoBeat == .enteredMorphemeLibraryHome else { return }
        selectedMorphemeBrowseTile = .rootCrit
        applyVocabDemoBeat(.enteredMorphemeCardBrowse)
    }

    /// 階段三 步驟 ④ 返回列：返回詞素庫 `crit` 主頁。
    public func returnToMorphemeHomeFromCardBrowse() {
        guard phase == .vocabLookupAndLibraryDemo, vocabDemoBeat == .enteredMorphemeCardBrowse else { return }
        applyVocabDemoBeat(.enteredMorphemeLibraryHome)
    }

    /// 階段三 步驟 ④ 互動：切換展開 `crit` 字根詳情或 `-ical` 詞綴詳情。
    public func selectMorphemeBrowseTile(_ tile: OnboardingMorphemeBrowseTile) {
        selectedMorphemeBrowseTile = tile
    }

    /// 階段三 步驟 ④ 完成：直接返回閱讀區並銜接 Unit 9（不進入任何測驗階段）。
    public func returnToReaderFromMorphemeTour() {
        guard phase == .vocabLookupAndLibraryDemo else { return }
        applyVocabDemoBeat(.returnedToReader)
        advanceFromVocabDemoToPhraseDemo()
    }

    /// Unit 8（使用者親手操作）：點擊左側主導覽列「單字庫」進入單字庫頁面。
    public func openVocabLibraryFromSidebar() {
        guard phase == .vocabLookupAndLibraryDemo, vocabDemoBeat == .awaitingVocabNavClick else { return }
        applyVocabDemoBeat(.showingVocabLibrary)
    }

    /// Unit 8（使用者親手操作）：看完單字庫／詞素庫後，點擊左側主導覽列「文章庫」回到文章閱讀頁。
    public func returnToReaderFromVocabLibrary() {
        guard phase == .vocabLookupAndLibraryDemo,
              vocabDemoBeat == .showingVocabLibrary
                || vocabDemoBeat == .highlightingWordFamily
                || vocabDemoBeat == .focusingRootDrawer
                || vocabDemoBeat == .enteredMorphemeLibraryHome
                || vocabDemoBeat == .enteredMorphemeCardBrowse
                || vocabDemoBeat == .awaitingArticlesNavClick else {
            return
        }
        applyVocabDemoBeat(.returnedToReader)
    }

    /// Unit 8 -> Unit 9：使用者點回文章庫後，收起左側主選單列並推進至第 3 句手動多包一字示範。
    public func advanceFromVocabDemoToPhraseDemo() {
        guard phase == .vocabLookupAndLibraryDemo, vocabDemoBeat == .returnedToReader else { return }
        isUnit8TranslationVisible = true
        criticalFamiliarity = .unknown
        savedOnboardingVocabLemma = "critical"
        isMainNavSidebarVisible = false
        workspaceMode = .reader
        phraseDemoBeat = .focusArrived
        isUnit9TranslationVisible = false
        isPhraseExpandedToFigureOut = false
        phase = .manualPhraseExpandDemo
    }

    /// Unit 9：推進單字查詞與等待使用者親手「多包一字 →」補選完整片語節拍。
    public func applyPhraseDemoBeat(_ beat: OnboardingPhraseDemoBeat) {
        guard phase == .manualPhraseExpandDemo else { return }
        phraseDemoBeat = beat
        isUnit9TranslationVisible = beat >= .translationExpanded
        isPhraseExpandedToFigureOut = beat >= .phraseExpanded
    }

    /// Unit 9（使用者親手操作）：點擊「多包一字 →」或按 `→` 鍵，將 `figure` 向右多包一字成完整片語 `figure out`。
    public func triggerInteractivePhraseExpandRight() {
        guard phase == .manualPhraseExpandDemo, phraseDemoBeat == .awaitingUserExpandRight else { return }
        applyPhraseDemoBeat(.phraseExpanded)
    }

    /// Unit 9 -> Unit 10：必須先親手多包一字展開 `figure out`，才推進至第 4 句離線翻車與 AI 接入引導。
    public func advanceFromPhraseDemoToAIPitch() {
        guard phase == .manualPhraseExpandDemo, isPhraseExpandedToFigureOut else { return }
        isUnit9TranslationVisible = true
        isPhraseExpandedToFigureOut = true
        aiPitchBeat = .focusArrived
        unit10DisplayedTranslation = nil
        isUnit10BlunderStyle = false
        isAIPitchSheetPresented = false
        isVerifyingAI = false
        aiVerificationError = nil
        phase = .aiTranslationPitchDemo
    }

    /// Unit 10：推進離線翻譯翻車與彈出 AI 接入畫面節拍。
    public func applyAIPitchBeat(_ beat: OnboardingAIPitchBeat) {
        guard phase == .aiTranslationPitchDemo else { return }
        aiPitchBeat = beat
        if beat >= .offlineBlunderRevealed {
            unit10DisplayedTranslation = OnboardingPhase42Fixtures.unit10OfflineBlunderZh
            isUnit10BlunderStyle = true
        } else {
            unit10DisplayedTranslation = nil
            isUnit10BlunderStyle = false
        }
        isAIPitchSheetPresented = !isReplayMode && (beat == .presentingAISheet)
    }

    public func selectAIProvider(_ provider: AIProviderKind) {
        selectedAIProvider = provider
        aiVerificationError = nil
    }

    public func selectAPIKeyStorageMode(_ mode: APIKeyStorageMode) {
        selectedAPIKeyStorageMode = mode
        aiVerificationError = nil
    }

    public func applyInitialAPIKeyStorageMode(_ mode: APIKeyStorageMode) {
        selectedAPIKeyStorageMode = mode
    }

    /// 重播導覽時於 Unit 10 展示離線直譯對比後略過 AI 表單，直接前進至 Unit 11（專有名詞），不碰觸既有金鑰與儲存模式。
    public func advanceUnit10ReplaySkipToProperNoun() {
        guard phase == .aiTranslationPitchDemo, isReplayMode else { return }
        isAIPitchSheetPresented = false
        isVerifyingAI = false
        aiVerificationError = nil
        aiChoiceResult = .none
        verifiedAIConnectionRequest = nil
        skippedFromUnitIndex = nil
        isMainNavSidebarVisible = false
        workspaceMode = .reader
        properNounDemoBeat = .focusArrived
        isUnit11TranslationVisible = false
        phase = .properNounDemo
        phase42Generation += 1
    }

    public func updateAIKeyDraft(_ key: String) {
        aiKeyDraft = key
        aiVerificationError = nil
    }

    public func updateAICustomBaseURLDraft(_ url: String) {
        aiCustomBaseURLDraft = url
        aiVerificationError = nil
    }

    /// Unit 10 分支 A 或 4-3 右下角補接入口（驗證並接入）：透過可注入 `OnboardingAIVerifying` 接縫驗證並記錄憑證與結果。
    public func confirmAIConnection() async {
        let isValidContext = phase == .aiTranslationPitchDemo || (phase.isPhase43 && isPausedForLateAIConnect)
        guard isValidContext, !isVerifyingAI else { return }
        let startPhase = phase
        let generation = phase42Generation
        isVerifyingAI = true
        aiVerificationError = nil

        let request = OnboardingAIConnectionRequest(
            provider: selectedAIProvider,
            apiKey: aiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines),
            customBaseURL: aiCustomBaseURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        do {
            let outcome = try await aiVerifier.verifyAndConnect(request)
            guard phase42Generation == generation, phase == startPhase else {
                isVerifyingAI = false
                return
            }
            isVerifyingAI = false
            aiVerificationError = nil
            aiChoiceResult = .connected(outcome)
            verifiedAIConnectionRequest = request
            isAIPitchSheetPresented = false
            isUnit10BlunderStyle = false
            unit10DisplayedTranslation = OnboardingPhase42Fixtures.unit10AIContextualZh
            if startPhase == .aiTranslationPitchDemo {
                phase = .aiOutcomeShowcase
            } else {
                isPausedForLateAIConnect = false
                phase42Generation += 1
            }
        } catch {
            guard phase42Generation == generation, phase == startPhase else {
                isVerifyingAI = false
                return
            }
            isVerifyingAI = false
            aiVerificationError = error.localizedDescription
        }
    }

    /// Unit 10 分支 B 或 4-3 右下角補接入口（先不用，維持離線翻譯）：關閉彈窗並依所在階段續播。
    public func declineAIConnection() {
        let isValidContext = phase == .aiTranslationPitchDemo || (phase.isPhase43 && isPausedForLateAIConnect)
        guard isValidContext else { return }
        isVerifyingAI = false
        aiVerificationError = nil
        aiChoiceResult = .declinedOffline
        isAIPitchSheetPresented = false
        isUnit10BlunderStyle = false
        unit10DisplayedTranslation = OnboardingPhase42Fixtures.unit10OfflineReassuranceZh
        if phase == .aiTranslationPitchDemo {
            phase = .aiOutcomeShowcase
        } else {
            isPausedForLateAIConnect = false
            phase42Generation += 1
        }
    }

    // MARK: - Phase 4-3 Controls (Units 11 ~ 12 & Plan C Transition)

    /// Unit 10 展示完成後，跨過主題分隔線進入 Phase 4-3 第 5 句（專有名詞自動辨識）。
    public func advanceFromPhase42ToPhase43() {
        guard phase == .aiOutcomeShowcase else { return }
        skippedFromUnitIndex = nil
        isMainNavSidebarVisible = false
        workspaceMode = .reader
        properNounDemoBeat = .focusArrived
        isUnit11TranslationVisible = false
        isPausedForLateAIConnect = false
        phase = .properNounDemo
    }

    /// 預覽專用「從 4-3 開始」跳轉入口：
    /// 立即停音、保留 4-1／4-2 已展開狀態並直接進入第 5 句（Unit 11 專有名詞辨識）。
    public func jumpToPhase43Start() {
        stopSpeech()
        didSkip = false
        skippedFromUnitIndex = nil
        introBeat = .pullBackToFullPage
        closingBeat = .translationExpanded
        isTitleTranslationVisible = true
        isClosingTranslationVisible = true
        isUnit7TranslationVisible = true
        isUnit8TranslationVisible = true
        isUnit9TranslationVisible = true
        criticalFamiliarity = .unknown
        savedOnboardingVocabLemma = "critical"
        isPhraseExpandedToFigureOut = true
        isUnit10BlunderStyle = false
        if unit10DisplayedTranslation == nil {
            unit10DisplayedTranslation = hasConnectedAI
                ? OnboardingPhase42Fixtures.unit10AIContextualZh
                : OnboardingPhase42Fixtures.unit10OfflineReassuranceZh
        }
        workspaceMode = .reader
        isMainNavSidebarVisible = false
        isAIPitchSheetPresented = false
        isVerifyingAI = false
        aiVerificationError = nil
        isPausedForLateAIConnect = false
        properNounDemoBeat = .focusArrived
        coreferenceDemoBeat = .focusArrived
        outroBeat = .idle
        readmeGlideAnchorIndex = nil
        transitionBeat = .idle
        stepSkipBeat = .idle
        pendingStepSkipTarget = nil
        isUnit11TranslationVisible = false
        isUnit12TranslationVisible = false
        phase = .properNounDemo
        phase42Generation += 1
    }

    /// Unit 11：推進專有名詞自動辨識運鏡節拍。
    public func applyProperNounDemoBeat(_ beat: OnboardingProperNounDemoBeat) {
        guard phase == .properNounDemo else { return }
        properNounDemoBeat = beat
        isUnit11TranslationVisible = beat >= .translationExpanded
    }

    /// Unit 11 -> Unit 12：推進至第 6 句跨句指代釐清示範。
    public func advanceFromProperNounDemoToCoreferenceDemo() {
        guard phase == .properNounDemo else { return }
        isUnit11TranslationVisible = true
        coreferenceDemoBeat = .focusArrived
        isUnit12TranslationVisible = false
        isPausedForLateAIConnect = false
        phase = .coreferenceDemo
    }

    /// Unit 12：推進跨句指代釐清運鏡節拍。
    public func applyCoreferenceDemoBeat(_ beat: OnboardingCoreferenceDemoBeat) {
        guard phase == .coreferenceDemo else { return }
        coreferenceDemoBeat = beat
        isUnit12TranslationVisible = beat >= .translationExpanded
    }

    /// 第 5 句或第 6 句右下角補接 AI 小按鈕：暫停當前自動節拍並彈出既有 AI API 接入視窗。
    public func presentLateAIConnectSheet() {
        guard phase.isPhase43, !hasConnectedAI, !isAIPitchSheetPresented else { return }
        isPausedForLateAIConnect = true
        aiVerificationError = nil
        isAIPitchSheetPresented = true
        phase42Generation += 1
    }

    /// 第 6 句演繹完畢後，進入收尾運鏡：快速滑過英文 README → 上浮柔光切換至「導覽結束！」畫面。
    public func beginOutroShowcase() {
        guard phase == .coreferenceDemo else { return }
        stopSpeech()
        isAIPitchSheetPresented = false
        isPausedForLateAIConnect = false
        isVerifyingAI = false
        aiVerificationError = nil
        isUnit12TranslationVisible = true
        skippedFromUnitIndex = nil
        didSkip = false
        readmeGlideAnchorIndex = nil
        outroBeat = .glidingReadme
        transitionBeat = .idle
        phase = .outroShowcase
        phase42Generation += 1
    }

    /// 推進快速滑過英文 README 時的捲動目標段落索引。
    public func applyReadmeGlideAnchorIndex(_ index: Int?) {
        guard phase == .outroShowcase else { return }
        readmeGlideAnchorIndex = index
    }

    /// 推進收尾運鏡節拍（快速滑過 README → 第一次上浮柔光轉場 → 結尾品牌頁「導覽結束！」滑出與收回）。
    public func applyOutroBeat(_ beat: OnboardingOutroBeat) {
        guard phase == .outroShowcase else { return }
        outroBeat = beat
    }

    /// 第 6 句或收尾結尾品牌頁完畢後，進入方案 C「紙頁上浮＋柔光過渡」轉場回到主程式。
    public func beginTransitionToMainApp() {
        guard phase == .coreferenceDemo || phase == .outroShowcase else { return }
        let fromOutro = (phase == .outroShowcase)
        stopSpeech()
        isAIPitchSheetPresented = false
        isPausedForLateAIConnect = false
        isVerifyingAI = false
        aiVerificationError = nil
        isUnit12TranslationVisible = true
        skippedFromUnitIndex = nil
        didSkip = false
        if !fromOutro {
            outroBeat = .idle
            readmeGlideAnchorIndex = nil
        }
        transitionBeat = .idle
        phase = .transitioningToMainApp
        phase42Generation += 1
    }

    /// 推進方案 C「紙頁上浮＋柔光過渡」三拍轉場節拍。
    public func applyTransitionBeat(_ beat: OnboardingTransitionBeat) {
        guard phase == .transitioningToMainApp else { return }
        transitionBeat = beat
    }

    /// 轉場光暈收束完成，正式交由全新空白主應用程式接管畫面。
    public func completeTransitionToMainApp() {
        guard phase == .transitioningToMainApp else { return }
        transitionBeat = .settlingFocus
        phase = .enteredMainApp
    }

    // MARK: - Skip, Replay & Lifecycle

    /// 略過僅於專有名詞（Unit 11）與指代釐清（Unit 12）生效：
    /// 透過「紙頁上浮＋柔光過渡」跳過當前步驟（專有名詞 → 指代釐清；指代釐清 → 快速掠過 README 收尾）。
    public func skip() {
        guard isSkipAvailable else { return }
        let target: OnboardingPhase
        switch phase {
        case .properNounDemo:
            target = .coreferenceDemo
        case .coreferenceDemo:
            target = .outroShowcase
        default:
            return
        }
        stopSpeech()
        isAIPitchSheetPresented = false
        isPausedForLateAIConnect = false
        isVerifyingAI = false
        aiVerificationError = nil
        pendingStepSkipTarget = target
        stepSkipBeat = .paperLifting
        phase42Generation += 1
    }

    /// 步驟略過柔光轉場中點：在柔光覆蓋下切換至目標步驟（指代釐清或快速掠過 README）。
    public func commitPendingStepSkip() {
        guard let target = pendingStepSkipTarget else { return }
        switch target {
        case .coreferenceDemo:
            isUnit11TranslationVisible = true
            coreferenceDemoBeat = .focusArrived
            isUnit12TranslationVisible = false
            phase = .coreferenceDemo
        case .outroShowcase:
            isUnit12TranslationVisible = true
            skippedFromUnitIndex = nil
            didSkip = false
            readmeGlideAnchorIndex = nil
            outroBeat = .glidingReadme
            transitionBeat = .idle
            phase = .outroShowcase
        default:
            return
        }
        stepSkipBeat = .glowRevealingApp
    }

    /// 推進步驟略過的上浮柔光轉場節拍。
    public func applyStepSkipBeat(_ beat: OnboardingTransitionBeat) {
        guard pendingStepSkipTarget != nil || stepSkipBeat != .idle else { return }
        stepSkipBeat = beat
    }

    /// 步驟略過柔光收束完畢，恢復正常運鏡時間軸。
    public func completeStepSkipTransition() {
        pendingStepSkipTarget = nil
        stepSkipBeat = .idle
        phase42Generation += 1
    }

    public func handleWindowCloseOrDisappear() {
        stopSpeech()
        isCancelKokoroConfirmPresented = false
        isPausedForKokoroCancelConfirm = false
        resumeKokoroPauseWaiters()
    }

    public func replayFromBeginning() {
        stopSpeech()
        isReplayMode = true
        isCancelKokoroConfirmPresented = false
        isPausedForKokoroCancelConfirm = false
        resumeKokoroPauseWaiters()
        ttsDownloadController.onDownloadStateChanged = { [weak self] newState in
            self?.handleKokoroDownloadStateChanged(newState)
        }
        ttsDownloadController.refreshInstalledState()
        kokoroDownloadState = ttsDownloadController.downloadState
        didSkip = false
        resetPhase42State(resetDrafts: true)
        isTitleTranslationVisible = false
        isClosingTranslationVisible = false
        introBeat = .iconCentered
        closingBeat = .idle
        phase = .iconReveal
        replayGeneration += 1
        phase42Generation += 1
    }

    public func returnToSettings() {
        stopSpeech()
        didSkip = false
        resetPhase42State(resetDrafts: false)
        isTitleTranslationVisible = true
        isClosingTranslationVisible = false
        closingBeat = .idle
        phase = .themeSelection
        phase42Generation += 1
    }

    private func resetPhase42State(resetDrafts: Bool) {
        workspaceMode = .reader
        selectedMorphemeBrowseTile = .rootCrit
        isMainNavSidebarVisible = false
        vocabDemoBeat = .focusArrived
        phraseDemoBeat = .focusArrived
        aiPitchBeat = .focusArrived
        isUnit7TranslationVisible = false
        isUnit8TranslationVisible = false
        isUnit9TranslationVisible = false
        unit10DisplayedTranslation = nil
        isUnit10BlunderStyle = false
        criticalFamiliarity = nil
        savedOnboardingVocabLemma = nil
        isPhraseExpandedToFigureOut = false
        isAIPitchSheetPresented = false
        isVerifyingAI = false
        aiVerificationError = nil
        aiChoiceResult = .none
        verifiedAIConnectionRequest = nil
        properNounDemoBeat = .focusArrived
        coreferenceDemoBeat = .focusArrived
        outroBeat = .idle
        readmeGlideAnchorIndex = nil
        transitionBeat = .idle
        stepSkipBeat = .idle
        pendingStepSkipTarget = nil
        isUnit11TranslationVisible = false
        isUnit12TranslationVisible = false
        isPausedForLateAIConnect = false
        skippedFromUnitIndex = nil
        if resetDrafts {
            selectedAIProvider = .google
            aiKeyDraft = ""
            aiCustomBaseURLDraft = ""
        }
    }

    private static func defaultIntroBeat(for phase: OnboardingPhase) -> OnboardingIntroBeat {
        switch phase {
        case .iconReveal: return .iconCentered
        case .morphToReader: return .morphingToReader
        case .focusTranslateDemo: return .zoomToTitle
        case .themeSelection,
             .interfaceZoomSelection,
             .fontSizeSelection,
             .voiceSelection,
             .closingNoteDemo,
             .phase41CompletedHold,
             .interactiveTranslatePrompt,
             .vocabLookupAndLibraryDemo,
             .manualPhraseExpandDemo,
             .aiTranslationPitchDemo,
             .aiOutcomeShowcase,
             .properNounDemo,
             .coreferenceDemo,
             .outroShowcase,
             .transitioningToMainApp,
             .enteredMainApp:
            return .pullBackToFullPage
        }
    }
}

public extension AppTheme {
    var onboardingSubtitle: String {
        switch self {
        case .paper: return "預設溫潤書房"
        case .light: return "瑞士冷灰紙面"
        case .dark: return "石墨極簡夜讀"
        }
    }
}

public extension SpeechRate {
    var onboardingMultiplierLabel: String {
        String(format: "%.2f×", rateMultiplier)
    }

    /// 對應各段語速的聲波角速度（rad/s），讓慢速到快速在視覺上有明顯流速對比。
    var onboardingWaveFrequency: Double {
        switch self {
        case .slow: return 2.8
        case .slightlySlow: return 4.2
        case .standard: return 5.8
        case .slightlyFast: return 7.8
        case .fast: return 10.4
        }
    }
}
