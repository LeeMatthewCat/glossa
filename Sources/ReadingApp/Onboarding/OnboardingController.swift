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
/// 英文標題（Unit 0）→ 正文第 1 句（Unit 1，亦為朗讀語速試聽句）→ 作者的話 4 句（Units 2~5）。
public enum OnboardingArticleFixture {
    public static let titleEnglish = "Welcome to Glossa. Learn English naturally through reading."
    public static let titleTranslationZh = "歡迎使用 Glossa，從閱讀中輕鬆學英文！"
    public static let speechAuditionSentence = "Deep reading rewards patience, one clear sentence at a time."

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

    public static let allUnits: [OnboardingUnit] = [titleUnit, firstBodyUnit] + authorUnits
}

/// Phase 4-1 導覽狀態機階段（對齊 Spec #91）。
public enum OnboardingPhase: Int, CaseIterable, Equatable, Sendable {
    case iconReveal = 1
    case morphToReader = 2
    case focusTranslateDemo = 3
    case themeSelection = 4
    case fontSizeSelection = 5
    case speechRateSelection = 6
    case completed = 7

    /// 是否處於 6 拍電影運鏡開場期間（不可快轉、隱藏左側欄）。
    public var isIntroSequence: Bool {
        switch self {
        case .iconReveal, .morphToReader, .focusTranslateDemo:
            return true
        case .themeSelection, .fontSizeSelection, .speechRateSelection, .completed:
            return false
        }
    }

    /// 是否處於左側設定欄滑出引導的三個設定步驟。
    public var isSettingsStep: Bool {
        switch self {
        case .themeSelection, .fontSizeSelection, .speechRateSelection:
            return true
        case .iconReveal, .morphToReader, .focusTranslateDemo, .completed:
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

/// Phase 4-1 導覽狀態控制器（純記憶體隔離，透過 `SpeechSynthesizing` 接縫支援離線測試）。
@MainActor @Observable
public final class OnboardingController {
    public private(set) var phase: OnboardingPhase
    public private(set) var introBeat: OnboardingIntroBeat
    public private(set) var selectedTheme: AppTheme = .paper
    public private(set) var selectedFontSize: ReaderFontSize = .standard
    public private(set) var selectedSpeechRate: SpeechRate = .standard
    public private(set) var isSpeaking: Bool = false
    public private(set) var didSkip: Bool = false
    public private(set) var isTitleTranslationVisible: Bool
    public private(set) var replayGeneration: Int = 0

    private let speechService: any SpeechSynthesizing

    public init(
        speechService: any SpeechSynthesizing = SystemSpeechService(),
        initialPhase: OnboardingPhase = .iconReveal
    ) {
        self.speechService = speechService
        self.phase = initialPhase
        self.introBeat = Self.defaultIntroBeat(for: initialPhase)
        self.isTitleTranslationVisible = !initialPhase.isIntroSequence
        self.speechService.speechRate = .standard
        self.speechService.onSpeakingStateChanged = { [weak self] speaking in
            self?.isSpeaking = speaking
        }
    }

    public var palette: ThemePalette {
        ThemePalette.forTheme(selectedTheme)
    }

    /// 左側設定欄僅於三個設定步驟出現；開場與完成摘要階段全程隱藏。
    public var isLeftSidebarVisible: Bool {
        phase.isSettingsStep
    }

    /// 右上角低調「略過」按鈕於開場與設定階段皆可用，完成後隱藏。
    public var isSkipAvailable: Bool {
        phase != .completed
    }

    /// 當前聚焦句索引：開場翻譯特寫與外觀設定聚焦標題（0）；語速步驟自動聚焦正文第 1 句（1）。
    public var focusedUnitIndex: Int? {
        switch phase {
        case .focusTranslateDemo, .themeSelection, .fontSizeSelection:
            return 0
        case .speechRateSelection:
            return 1
        case .iconReveal, .morphToReader, .completed:
            return nil
        }
    }

    // MARK: - Intro Sequence Controls

    /// 開場 6 拍播放期間不開放點擊或空白鍵／Enter 快轉。
    public func handleIntroTapOrConfirmKey() {
        // 刻意不執行任何動作：開場動畫期間維持完整運鏡節奏，僅右上角「略過」可用。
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
        case .themeSelection, .fontSizeSelection, .speechRateSelection, .completed:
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
        case .titleTranslationExpanded:
            phase = .focusTranslateDemo
            isTitleTranslationVisible = true
        case .pullBackToFullPage:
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
        case .iconReveal, .morphToReader, .focusTranslateDemo, .completed:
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
        case .iconReveal, .morphToReader, .focusTranslateDemo, .themeSelection, .completed:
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

    // MARK: - Finish / Skip / Replay / Window Lifecycle

    public func finish() {
        stopSpeech()
        didSkip = false
        phase = .completed
    }

    public func skip() {
        stopSpeech()
        didSkip = true
        phase = .completed
    }

    public func handleWindowCloseOrDisappear() {
        stopSpeech()
    }

    public func replayFromBeginning() {
        stopSpeech()
        didSkip = false
        isTitleTranslationVisible = false
        introBeat = .iconCentered
        phase = .iconReveal
        replayGeneration += 1
    }

    public func returnToSettings() {
        stopSpeech()
        didSkip = false
        isTitleTranslationVisible = true
        phase = .themeSelection
    }

    private static func defaultIntroBeat(for phase: OnboardingPhase) -> OnboardingIntroBeat {
        switch phase {
        case .iconReveal: return .iconCentered
        case .morphToReader: return .morphingToReader
        case .focusTranslateDemo: return .zoomToTitle
        case .themeSelection, .fontSizeSelection, .speechRateSelection, .completed:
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

    /// 步驟 ③ 句下微光節奏底線單次掃描週期（秒）。
    var onboardingPulseCycleSeconds: Double {
        switch self {
        case .slow: return 3.6
        case .slightlySlow: return 3.0
        case .standard: return 2.4
        case .slightlyFast: return 1.85
        case .fast: return 1.4
        }
    }
}
