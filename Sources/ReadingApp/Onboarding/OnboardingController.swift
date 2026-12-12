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

/// Phase 4-1 固定文章內容與順序：
/// 英文標題（Unit 0）→ 正文第 1 句（Unit 1，朗讀語速試聽句）→ 作者的話 4 句（Units 2~5）→ 設定結語句（Unit 6）。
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

    public static let allUnits: [OnboardingUnit] = [titleUnit, firstBodyUnit] + authorUnits + [closingUnit]
}

/// Phase 4-1 導覽狀態機階段。
public enum OnboardingPhase: Int, CaseIterable, Equatable, Sendable {
    case iconReveal = 1
    case morphToReader = 2
    case focusTranslateDemo = 3
    case themeSelection = 4
    case fontSizeSelection = 5
    case speechRateSelection = 6
    case closingNoteDemo = 7
    case completed = 8

    /// 是否處於 6 拍電影運鏡開場期間（不可快轉、隱藏左側欄與系統鼠標）。
    public var isIntroSequence: Bool {
        switch self {
        case .iconReveal, .morphToReader, .focusTranslateDemo:
            return true
        case .themeSelection, .fontSizeSelection, .speechRateSelection, .closingNoteDemo, .completed:
            return false
        }
    }

    /// 是否處於自動運鏡動畫期間（開場或收尾翻譯運鏡，期間隱藏真實鼠標與略過鈕）。
    public var isAutomatedCinema: Bool {
        isIntroSequence || self == .closingNoteDemo
    }

    /// 是否處於左側設定欄滑出引導的三個設定步驟。
    public var isSettingsStep: Bool {
        switch self {
        case .themeSelection, .fontSizeSelection, .speechRateSelection:
            return true
        case .iconReveal, .morphToReader, .focusTranslateDemo, .closingNoteDemo, .completed:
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

/// Phase 4-1 導覽狀態控制器（純記憶體隔離，透過 `SpeechSynthesizing` 接縫支援離線測試）。
@MainActor @Observable
public final class OnboardingController {
    public private(set) var phase: OnboardingPhase
    public private(set) var introBeat: OnboardingIntroBeat
    public private(set) var closingBeat: OnboardingClosingBeat
    public private(set) var selectedTheme: AppTheme = .paper
    public private(set) var selectedFontSize: ReaderFontSize = .standard
    public private(set) var selectedSpeechRate: SpeechRate = .standard
    public private(set) var isSpeaking: Bool = false
    public private(set) var didSkip: Bool = false
    public private(set) var isTitleTranslationVisible: Bool
    public private(set) var isClosingTranslationVisible: Bool
    public private(set) var replayGeneration: Int = 0

    private let speechService: any SpeechSynthesizing

    public init(
        speechService: any SpeechSynthesizing = SystemSpeechService(),
        initialPhase: OnboardingPhase = .iconReveal
    ) {
        self.speechService = speechService
        self.phase = initialPhase
        self.introBeat = Self.defaultIntroBeat(for: initialPhase)
        self.closingBeat = initialPhase == .completed ? .translationExpanded : .idle
        self.isTitleTranslationVisible = !initialPhase.isIntroSequence
        self.isClosingTranslationVisible = initialPhase == .completed
        self.speechService.speechRate = .standard
        self.speechService.onSpeakingStateChanged = { [weak self] speaking in
            self?.isSpeaking = speaking
        }
    }

    public var palette: ThemePalette {
        ThemePalette.forTheme(selectedTheme)
    }

    /// 左側設定欄僅於三個設定步驟出現；開場、收尾運鏡與完成階段全程隱藏。
    public var isLeftSidebarVisible: Bool {
        phase.isSettingsStep
    }

    /// 自動運鏡期間（開場與收尾翻譯）隱藏真實系統鼠標，避免干擾動畫與模擬鼠標。
    public var isCursorHidden: Bool {
        phase.isAutomatedCinema
    }

    /// 略過按鈕於設定與收尾翻譯完成前不可略過，且凡真實鼠標隱藏時同步隱藏；直到顯示完收尾句譯文並恢復鼠標後才浮現。
    public var isSkipAvailable: Bool {
        phase == .completed && !isCursorHidden
    }

    /// 當前聚焦句索引：開場與主題／字級聚焦標題（0）；語速聚焦首句（1）；收尾運鏡依序滑過作者短文（2~5）後停在結語句（6）。
    public var focusedUnitIndex: Int? {
        switch phase {
        case .morphToReader, .focusTranslateDemo, .themeSelection, .fontSizeSelection:
            return 0
        case .speechRateSelection:
            return 1
        case .closingNoteDemo:
            switch closingBeat {
            case .idle: return 1
            case .glidingUnit2: return 2
            case .glidingUnit3: return 3
            case .glidingUnit4: return 4
            case .glidingUnit5: return 5
            case .focusedClosingUnit, .cursorApproaching, .cursorClickingTranslate, .translationExpanded:
                return 6
            }
        case .completed:
            return 6
        case .iconReveal:
            return nil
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
        case .themeSelection, .fontSizeSelection, .speechRateSelection, .closingNoteDemo, .completed:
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
        case .iconReveal, .morphToReader, .focusTranslateDemo, .closingNoteDemo, .completed:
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
        case .iconReveal, .morphToReader, .focusTranslateDemo, .themeSelection, .closingNoteDemo, .completed:
            break
        }
    }

    public func jumpToSettingsStep(_ target: OnboardingPhase) {
        guard target.isSettingsStep else { return }
        guard phase.isSettingsStep || phase == .completed else { return }
        if phase == .speechRateSelection && target != .speechRateSelection {
            stopSpeech()
        }
        isTitleTranslationVisible = true
        isClosingTranslationVisible = false
        closingBeat = .idle
        didSkip = false
        phase = target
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

    // MARK: - Closing Note Demo & Completion

    /// 步驟 ③ 按下「完成設定」：停音、收起左側設定欄、進入帶過作者短文與結語句翻譯的收尾運鏡。
    public func finish() {
        stopSpeech()
        didSkip = false
        isTitleTranslationVisible = true
        isClosingTranslationVisible = false
        closingBeat = .idle
        phase = .closingNoteDemo
    }

    /// 推進收尾運鏡節拍（帶過 Units 2~5 → 聚焦 Unit 6 → 模擬鼠標點擊翻譯 → 展開中文）。
    public func applyClosingBeat(_ beat: OnboardingClosingBeat) {
        guard phase == .closingNoteDemo else { return }
        closingBeat = beat
        if beat == .translationExpanded {
            isClosingTranslationVisible = true
        }
    }

    /// 結束收尾運鏡：顯示結語句譯文、恢復真實鼠標並浮現右上角「略過」按鈕。
    public func completeClosingDemo() {
        guard phase == .closingNoteDemo else { return }
        closingBeat = .translationExpanded
        isClosingTranslationVisible = true
        didSkip = false
        phase = .completed
    }

    /// 略過僅於收尾結語句翻譯完成、真實鼠標恢復後才生效（前期外觀設定非教學段落不可略過）。
    public func skip() {
        guard isSkipAvailable else { return }
        stopSpeech()
        didSkip = true
    }

    public func handleWindowCloseOrDisappear() {
        stopSpeech()
    }

    public func replayFromBeginning() {
        stopSpeech()
        didSkip = false
        isTitleTranslationVisible = false
        isClosingTranslationVisible = false
        introBeat = .iconCentered
        closingBeat = .idle
        phase = .iconReveal
        replayGeneration += 1
    }

    public func returnToSettings() {
        stopSpeech()
        didSkip = false
        isTitleTranslationVisible = true
        isClosingTranslationVisible = false
        closingBeat = .idle
        phase = .themeSelection
    }

    private static func defaultIntroBeat(for phase: OnboardingPhase) -> OnboardingIntroBeat {
        switch phase {
        case .iconReveal: return .iconCentered
        case .morphToReader: return .morphingToReader
        case .focusTranslateDemo: return .zoomToTitle
        case .themeSelection, .fontSizeSelection, .speechRateSelection, .closingNoteDemo, .completed:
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
