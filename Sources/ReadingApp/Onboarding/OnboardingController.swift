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

/// Phase 4-1 ＋ Phase 4-2 固定導覽文章內容與順序：
/// - 4-1（Units 0~6）：英文標題（0）→ 正文第 1 句（1，朗讀語速試聽句）→ 作者的話 4 句（2~5）→ 設定結語句（6）
/// - 4-2（Units 7~10）：互動翻譯與切句（7）→ 點字查詳情與單字庫詞族（8）→ 多包一字補選片語（9）→ 離線翻車與 AI 語境升級（10）
public enum OnboardingArticleFixture {
    public static let titleEnglish = "Welcome to Glossa. Learn English naturally through reading."
    public static let titleTranslationZh = "歡迎使用 Glossa，從閱讀中輕鬆學英文！"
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

    public static let phase41Units: [OnboardingUnit] = [titleUnit, firstBodyUnit] + authorUnits + [closingUnit]
    public static let phase42Units: [OnboardingUnit] = [unit7, unit8, unit9, unit10]
    public static let allUnits: [OnboardingUnit] = phase41Units + phase42Units
}

/// Phase 4-1 ＋ Phase 4-2 導覽狀態機階段。
public enum OnboardingPhase: Int, CaseIterable, Comparable, Equatable, Sendable {
    case iconReveal = 1
    case morphToReader = 2
    case focusTranslateDemo = 3
    case themeSelection = 4
    case fontSizeSelection = 5
    case speechRateSelection = 6
    case closingNoteDemo = 7
    case phase41CompletedHold = 8
    case interactiveTranslatePrompt = 9
    case vocabLookupAndLibraryDemo = 10
    case manualPhraseExpandDemo = 11
    case aiTranslationPitchDemo = 12
    case aiOutcomeShowcase = 13
    case completed = 14

    public static func < (lhs: OnboardingPhase, rhs: OnboardingPhase) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// 是否處於 6 拍電影運鏡開場期間（不可快轉、隱藏左側欄與系統鼠標）。
    public var isIntroSequence: Bool {
        switch self {
        case .iconReveal, .morphToReader, .focusTranslateDemo:
            return true
        case .themeSelection,
             .fontSizeSelection,
             .speechRateSelection,
             .closingNoteDemo,
             .phase41CompletedHold,
             .interactiveTranslatePrompt,
             .vocabLookupAndLibraryDemo,
             .manualPhraseExpandDemo,
             .aiTranslationPitchDemo,
             .aiOutcomeShowcase,
             .completed:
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
             .fontSizeSelection,
             .speechRateSelection,
             .closingNoteDemo,
             .phase41CompletedHold,
             .completed:
            return false
        }
    }

    /// 是否處於全程自動運鏡動畫期間（開場與 4-1 收尾翻譯；4-2 第 2/3/4 句為前半自動運鏡、後半交由使用者互動）。
    public var isAutomatedCinema: Bool {
        isIntroSequence || self == .closingNoteDemo
    }

    /// 是否處於左側設定欄滑出引導的三個設定步驟。
    public var isSettingsStep: Bool {
        switch self {
        case .themeSelection, .fontSizeSelection, .speechRateSelection:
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
             .completed:
            return false
        }
    }

    /// 設定進度點序號（1 = 主題、2 = 字級、3 = 語速）。
    public var settingsStepIndex: Int? {
        switch self {
        case .themeSelection: return 1
        case .fontSizeSelection: return 2
        case .speechRateSelection: return 3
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

/// 導覽舞台右側主內容區模式（閱讀器 vs. 單字庫詞族展示）。
public enum OnboardingWorkspaceMode: Equatable, Sendable {
    case reader
    case vocabLibrary
}

/// Phase 4-2 第 2 句（Unit 8）：點字查詳情、點擊「加入單字庫」、1/2/3 三段熟悉度與單字庫詞族互動節拍。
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
    case awaitingArticlesNavClick = 17
    case returnedToReader = 18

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

/// Phase 4-1 ＋ Phase 4-2 導覽狀態控制器（純記憶體隔離，透過 `SpeechSynthesizing` 與 `OnboardingAIVerifying` 接縫支援離線測試）。
@MainActor @Observable
public final class OnboardingController {
    public private(set) var phase: OnboardingPhase { didSet { syncDerivedState() } }
    public private(set) var introBeat: OnboardingIntroBeat
    public private(set) var closingBeat: OnboardingClosingBeat { didSet { syncDerivedState() } }
    public private(set) var selectedTheme: AppTheme = .paper
    public private(set) var selectedFontSize: ReaderFontSize = .standard
    public private(set) var selectedSpeechRate: SpeechRate = .standard
    public private(set) var isSpeaking: Bool = false
    public private(set) var didSkip: Bool = false
    public private(set) var isTitleTranslationVisible: Bool
    public private(set) var isClosingTranslationVisible: Bool
    public private(set) var replayGeneration: Int = 0

    // Phase 4-2 狀態屬性
    public private(set) var workspaceMode: OnboardingWorkspaceMode = .reader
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
    public var aiKeyDraft: String = ""
    public var aiCustomBaseURLDraft: String = ""
    public private(set) var isVerifyingAI: Bool = false
    public private(set) var aiVerificationError: String? = nil
    public private(set) var aiChoiceResult: OnboardingAIChoiceResult = .none
    public private(set) var phase42Generation: Int = 0

    /// 左側設定欄僅於三個設定步驟出現；開場、收尾運鏡、4-2 與完成階段全程隱藏。
    public private(set) var isLeftSidebarVisible: Bool = false
    /// 自動運鏡期間隱藏真實系統鼠標；以儲存屬性快取，僅於實際翻轉時通知觀察者，避免節拍細微推進重繪整頁。
    public private(set) var isCursorHidden: Bool = true
    /// 略過按鈕僅於 4-1 收尾結語句翻譯完成起至 4-2 結束前，且「真實鼠標可見」時才浮現。
    public private(set) var isSkipAvailable: Bool = false
    /// 當前聚焦句索引：僅在焦點實際移動到不同句子時通知觀察者。
    public private(set) var focusedUnitIndex: Int? = nil

    private var skippedFromPhase41Hold: Bool = false { didSet { syncDerivedState() } }
    private let speechService: any SpeechSynthesizing
    private let aiVerifier: any OnboardingAIVerifying

    public init(
        speechService: any SpeechSynthesizing = SystemSpeechService(),
        aiVerifier: any OnboardingAIVerifying = SimulatedOnboardingAIVerifier(),
        initialPhase: OnboardingPhase = .iconReveal
    ) {
        self.speechService = speechService
        self.aiVerifier = aiVerifier
        self.phase = initialPhase
        self.introBeat = Self.defaultIntroBeat(for: initialPhase)
        self.closingBeat = initialPhase >= .phase41CompletedHold ? .translationExpanded : .idle
        self.isTitleTranslationVisible = !initialPhase.isIntroSequence
        self.isClosingTranslationVisible = initialPhase >= .phase41CompletedHold
        self.isUnit7TranslationVisible = initialPhase > .interactiveTranslatePrompt
        self.isUnit8TranslationVisible = initialPhase > .vocabLookupAndLibraryDemo
        self.isUnit9TranslationVisible = initialPhase > .manualPhraseExpandDemo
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
        self.syncDerivedState()
    }

    public var palette: ThemePalette {
        ThemePalette.forTheme(selectedTheme)
    }

    private func syncDerivedState() {
        let nextLeftSidebar = phase.isSettingsStep
        if isLeftSidebarVisible != nextLeftSidebar {
            isLeftSidebarVisible = nextLeftSidebar
        }

        let nextCursorHidden: Bool = switch phase {
        case .iconReveal, .morphToReader, .focusTranslateDemo, .closingNoteDemo:
            true
        case .vocabLookupAndLibraryDemo:
            vocabDemoBeat < .awaitingVocabNavClick
        case .manualPhraseExpandDemo:
            phraseDemoBeat < .awaitingUserExpandRight
        case .aiTranslationPitchDemo:
            !isAIPitchSheetPresented
        case .themeSelection,
             .fontSizeSelection,
             .speechRateSelection,
             .phase41CompletedHold,
             .interactiveTranslatePrompt,
             .aiOutcomeShowcase,
             .completed:
            false
        }
        if isCursorHidden != nextCursorHidden {
            isCursorHidden = nextCursorHidden
        }

        let nextSkipAvailable = !nextCursorHidden && (phase == .phase41CompletedHold || phase.isPhase42)
        if isSkipAvailable != nextSkipAvailable {
            isSkipAvailable = nextSkipAvailable
        }

        let nextFocused: Int? = switch phase {
        case .iconReveal:
            nil
        case .morphToReader, .focusTranslateDemo, .themeSelection, .fontSizeSelection:
            0
        case .speechRateSelection:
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
        case .completed:
            skippedFromPhase41Hold ? 6 : 10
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
             .fontSizeSelection,
             .speechRateSelection,
             .closingNoteDemo,
             .phase41CompletedHold,
             .interactiveTranslatePrompt,
             .vocabLookupAndLibraryDemo,
             .manualPhraseExpandDemo,
             .aiTranslationPitchDemo,
             .aiOutcomeShowcase,
             .completed:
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

    // MARK: - Settings Steps ① ② ③

    public func selectTheme(_ theme: AppTheme) {
        selectedTheme = theme
    }

    public func selectFontSize(_ fontSize: ReaderFontSize) {
        selectedFontSize = fontSize
    }

    public func goToNextSettingsStep() {
        switch phase {
        case .themeSelection:
            phase = .fontSizeSelection
        case .fontSizeSelection:
            phase = .speechRateSelection
        case .speechRateSelection:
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
             .completed:
            break
        }
    }

    public func goToPreviousSettingsStep() {
        switch phase {
        case .fontSizeSelection:
            phase = .themeSelection
        case .speechRateSelection:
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
             .completed:
            break
        }
    }

    public func jumpToSettingsStep(_ target: OnboardingPhase) {
        guard target.isSettingsStep else { return }
        guard phase.isSettingsStep || phase == .phase41CompletedHold || phase == .completed else { return }
        if phase == .speechRateSelection && target != .speechRateSelection {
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

    /// 切換語速檔位並立即以該倍率朗讀正文第 1 句（先停再播，確保切換俐落無殘音）。
    public func selectSpeechRateAndAudition(_ rate: SpeechRate) {
        selectedSpeechRate = rate
        speechService.stop()
        speechService.speechRate = rate
        speechService.speak(OnboardingArticleFixture.speechAuditionSentence)
        isSpeaking = speechService.isSpeaking
    }

    public func toggleSpeechAudition() {
        if isSpeaking || speechService.isSpeaking {
            stopSpeech()
        } else {
            speechService.speechRate = selectedSpeechRate
            speechService.speak(OnboardingArticleFixture.speechAuditionSentence)
            isSpeaking = speechService.isSpeaking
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
        skippedFromPhase41Hold = false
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
            speechService.speak(OnboardingPhase42Fixtures.unit7English)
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
             .awaitingArticlesNavClick,
             .returnedToReader:
            criticalFamiliarity = .unknown
            savedOnboardingVocabLemma = "critical"
        }

        isMainNavSidebarVisible = beat >= .mainSidebarSlidingOut
        if beat >= .showingVocabLibrary && beat < .returnedToReader {
            workspaceMode = .vocabLibrary
        } else {
            workspaceMode = .reader
        }
    }

    /// Unit 8（使用者親手操作）：點擊左側主導覽列「單字庫」進入單字庫頁面。
    public func openVocabLibraryFromSidebar() {
        guard phase == .vocabLookupAndLibraryDemo, vocabDemoBeat == .awaitingVocabNavClick else { return }
        applyVocabDemoBeat(.showingVocabLibrary)
    }

    /// Unit 8（使用者親手操作）：看完單字庫後，點擊左側主導覽列「文章庫」回到文章閱讀頁。
    public func returnToReaderFromVocabLibrary() {
        guard phase == .vocabLookupAndLibraryDemo,
              vocabDemoBeat == .showingVocabLibrary
                || vocabDemoBeat == .highlightingWordFamily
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
        isAIPitchSheetPresented = (beat == .presentingAISheet)
    }

    public func selectAIProvider(_ provider: AIProviderKind) {
        selectedAIProvider = provider
        aiVerificationError = nil
    }

    public func updateAIKeyDraft(_ key: String) {
        aiKeyDraft = key
        aiVerificationError = nil
    }

    public func updateAICustomBaseURLDraft(_ url: String) {
        aiCustomBaseURLDraft = url
        aiVerificationError = nil
    }

    /// Unit 10 分支 A（驗證並接入）：透過可注入 `OnboardingAIVerifying` 接縫驗證並切換為語境精準譯文。
    public func confirmAIConnection() async {
        guard phase == .aiTranslationPitchDemo, !isVerifyingAI else { return }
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
            guard phase42Generation == generation, phase == .aiTranslationPitchDemo else {
                isVerifyingAI = false
                return
            }
            isVerifyingAI = false
            aiVerificationError = nil
            aiChoiceResult = .connected(outcome)
            isAIPitchSheetPresented = false
            isUnit10BlunderStyle = false
            unit10DisplayedTranslation = OnboardingPhase42Fixtures.unit10AIContextualZh
            phase = .aiOutcomeShowcase
        } catch {
            guard phase42Generation == generation, phase == .aiTranslationPitchDemo else {
                isVerifyingAI = false
                return
            }
            isVerifyingAI = false
            aiVerificationError = error.localizedDescription
        }
    }

    /// Unit 10 分支 B（先不用，維持離線翻譯）：關閉彈窗並呈現暖心離線安心提示。
    public func declineAIConnection() {
        guard phase == .aiTranslationPitchDemo else { return }
        isVerifyingAI = false
        aiVerificationError = nil
        aiChoiceResult = .declinedOffline
        isAIPitchSheetPresented = false
        isUnit10BlunderStyle = false
        unit10DisplayedTranslation = OnboardingPhase42Fixtures.unit10OfflineReassuranceZh
        phase = .aiOutcomeShowcase
    }

    /// Unit 10 展示完成後進入最終完成摘要階段。
    public func completePhase42() {
        guard phase == .aiOutcomeShowcase else { return }
        skippedFromPhase41Hold = false
        phase = .completed
    }

    // MARK: - Skip, Replay & Lifecycle

    /// 略過僅於 4-1 收尾結語句翻譯完成（`phase41CompletedHold`）起至 4-2 結束前生效；
    /// 立即停音、收起彈窗與左側選單、切回閱讀模式、標記 `didSkip` 並進入 `completed`（同時遞增 `phase42Generation` 中斷進行中動畫）。
    public func skip() {
        guard isSkipAvailable else { return }
        let wasAtPhase41Hold = (phase == .phase41CompletedHold)
        stopSpeech()
        isAIPitchSheetPresented = false
        isVerifyingAI = false
        aiVerificationError = nil
        isMainNavSidebarVisible = false
        workspaceMode = .reader
        didSkip = true
        skippedFromPhase41Hold = wasAtPhase41Hold
        phase = .completed
        phase42Generation += 1
    }

    public func handleWindowCloseOrDisappear() {
        stopSpeech()
    }

    public func replayFromBeginning() {
        stopSpeech()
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
        skippedFromPhase41Hold = false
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
             .fontSizeSelection,
             .speechRateSelection,
             .closingNoteDemo,
             .phase41CompletedHold,
             .interactiveTranslatePrompt,
             .vocabLookupAndLibraryDemo,
             .manualPhraseExpandDemo,
             .aiTranslationPitchDemo,
             .aiOutcomeShowcase,
             .completed:
            return .pullBackToFullPage
        }
    }
}

public extension AppTheme {
    var onboardingSubtitle: String {
        switch self {
        case .paper: return "預設溫潤書房"
        case .light: return "純白清透紙面"
        case .dark: return "夜間低眩光"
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
