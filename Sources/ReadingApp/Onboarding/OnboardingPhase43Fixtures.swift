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
    public let ipa: String
    public let targetTerm: String
    public let targetSequence: [String]
    public let targetUnitId: Int
    public let defaultModelLabel: String
    public let summaryZh: String
    public let targetDisplayText: String
    public let examples: [OnboardingLexiconExample]

    public init(
        pronoun: String,
        ipa: String = "",
        targetTerm: String,
        targetSequence: [String] = [],
        targetUnitId: Int,
        defaultModelLabel: String,
        summaryZh: String,
        targetDisplayText: String,
        examples: [OnboardingLexiconExample] = []
    ) {
        self.pronoun = pronoun
        self.ipa = ipa
        self.targetTerm = targetTerm
        self.targetSequence = targetSequence.isEmpty ? targetTerm.split(separator: " ").map(String.init) : targetSequence
        self.targetUnitId = targetUnitId
        self.defaultModelLabel = defaultModelLabel
        self.summaryZh = summaryZh
        self.targetDisplayText = targetDisplayText
        self.examples = examples
    }
}

// MARK: - Phase 4-3 / 7-6 Offline Fixtures (Zero Live Translation / Zero Quota)

public enum OnboardingPhase43Fixtures {
    // Unit 11: 第 5 句（專有名詞自動辨識與一般詞條雙向對照）
    public static let unit11English = "That is where the Transformer architecture shines: it weighs the whole passage together instead of guessing word by word."
    public static let unit11Zh = "這正是 Transformer 架構大放異彩的地方：它會把整段文章一起納入權衡，而不是逐字瞎猜。"

    public static let transformerProperNounSpec = OnboardingProperNounCardSpec(
        headword: "Transformer",
        ipa: "",
        badgeLabel: "專有名詞",
        explanationZh: "Transformer：Google 於 2017 年發表的深度學習神經網路架構，透過自注意力機制同時權衡整段上下文，是現代大語言模型的技術基石。",
        counterpartEnglish: "transformer",
        counterpartZhBrief: "變壓器；轉換器"
    )

    public static let properNounCalloutTitle = "專有名詞自動辨識"
    public static let properNounCalloutDetail = "遇到像 Transformer 這類領域專有詞時，Glossa 會自動標出並補上專有解釋，還能隨時對照「變壓器」等一般詞條，不讓不同語境互相打架。"

    // Unit 12: 第 6 句（跨句指代釐清視覺連線）
    public static let unit12English = "It turns tangled long-form essays into clear, readable stories you can actually enjoy from start to finish."
    public static let unit12Zh = "它能把錯綜複雜的長篇文章，轉化成從頭到尾都能真正享受的清晰故事。"

    public static let coreferenceSpec = OnboardingCoreferenceCardSpec(
        pronoun: "It",
        ipa: "/ɪt/",
        targetTerm: "Transformer architecture",
        targetSequence: ["Transformer", "architecture"],
        targetUnitId: 11,
        defaultModelLabel: "AI 範例",
        summaryZh: "此處的 It 指前文提到的「Transformer 架構（Transformer architecture）」。",
        targetDisplayText: "Transformer architecture",
        examples: [
            OnboardingLexiconExample(english: "Take this book and put it on the shelf.", highlightTerm: "it"),
            OnboardingLexiconExample(english: "Take each day as it comes.", highlightTerm: "it"),
            OnboardingLexiconExample(english: "I found a poor little cat. It seems to be half starving.", highlightTerm: "It")
        ]
    )

    public static let coreferenceCalloutTitle = "跨句指代釐清"
    public static let coreferenceCalloutDetail = "長文裡常出現 it、this、which 等代名詞。點一下就能直接畫線指回前文的真正對象，再也不用在段落間反覆回頭找主詞。"

    // 未接入 AI 時的右下角輕量補接按鈕文案
    public static let unconnectedAIReminderText = "未接入 AI 時此功能無法使用"
    public static let unconnectedAIConnectActionLabel = "接入 AI"

    // Unit 11 & Unit 12 動畫結束後的暖色說明卡停留時間（#215 砍半，維持節奏俐落）
    public static let unit11CalloutHoldMs: Int = 2600
    public static let unit12CalloutHoldMs: Int = 2750
    public static let lateAIResumeCalloutBufferMs: Int = 1100

    // 結尾品牌卡字標
    public static let outroFarewellWordmark = "導覽結束！"

    // 4-3 收尾滑過的英文 README 純文字內容（排除圖片、GIF、SVG 與導覽連結，與 README.en.md 同步）
    public static let readmeAppendixBlocks: [OnboardingReadmeBlock] = [
        OnboardingReadmeBlock(
            id: 0,
            kind: .paragraph,
            text: "Glossa is a native macOS English reading and vocabulary workbench built with Swift 6 and SwiftUI. It brings focus-unit deep reading, zero-latency offline lookup, FSRS spaced repetition, and flexible multi-model AI together in one calm local window."
        ),
        OnboardingReadmeBlock(id: 1, kind: .heading2, text: "Core Features"),
        OnboardingReadmeBlock(
            id: 2,
            kind: .bullet,
            leadBold: "Focus-Unit Reading",
            text: "Move through articles one sentence at a time with full keyboard control (arrow keys to navigate, Space to toggle lookup, T for translation, R for speech, 1/2/3 to rate familiarity) without breaking reading flow."
        ),
        OnboardingReadmeBlock(
            id: 3,
            kind: .bullet,
            leadBold: "Rich Multi-Source Import",
            text: "Paste plain text or Markdown, extract clean articles and images directly from web URLs, or import X (Twitter) threads and long-form Articles—preserving headings, quotes, lists, and a local image cache."
        ),
        OnboardingReadmeBlock(
            id: 4,
            kind: .bullet,
            leadBold: "Phrases & Coreference Resolution",
            text: "Handles both contiguous and discontinuous phrases (such as take ... for granted) using deterministic tap arbitration (Proper Noun > Longest Phrase > Coreference > Word). Clicking a pronoun draws a non-overlapping polyline to its in-sentence or cross-sentence antecedent, with edge jump buttons when the target is off-screen."
        ),
        OnboardingReadmeBlock(
            id: 5,
            kind: .bullet,
            leadBold: "Proper Noun Detection & Separation",
            text: "Automatically detects technical terms, acronyms, and versioned names (SQLite, GPT-4o, Claude 3.5), stored independently from identically spelled common words."
        ),
        OnboardingReadmeBlock(
            id: 6,
            kind: .bullet,
            leadBold: "Zero-Latency Offline Dictionary",
            text: "Bundles a local SQLite reference dictionary with silent fallback to macOS System Dictionary and Apple offline translation, keeping lookups instant even with no internet connection."
        ),
        OnboardingReadmeBlock(
            id: 7,
            kind: .bullet,
            leadBold: "Automatic Lemmatization",
            text: "Clicking inflected verbs, plurals, or comparatives resolves cleanly to the base lemma so your vocabulary library stays duplicate-free."
        ),
        OnboardingReadmeBlock(
            id: 8,
            kind: .bullet,
            leadBold: "POS Siblings & Related Word Families",
            text: "Saving an active word automatically surfaces other parts of speech (e.g., subtle → subtlety, subtly) plus curated synonyms and confusables, subtly highlighted in future articles to build a connected lexical network."
        ),
        OnboardingReadmeBlock(
            id: 9,
            kind: .bullet,
            leadBold: "Source Sentence Backlinks",
            text: "Every saved entry tracks every article sentence where it appeared—click once to jump straight back to that exact sentence in the reader."
        ),
        OnboardingReadmeBlock(
            id: 10,
            kind: .bullet,
            leadBold: "FSRS Spaced Repetition",
            text: "Flashcard quizzes use FSRS (Free Spaced Repetition Scheduler) to track stability, difficulty, and due intervals with configurable desired retention, wrong-answer wrap-ups, anchor cards, and instant rewind-and-revise."
        ),
        OnboardingReadmeBlock(
            id: 11,
            kind: .bullet,
            leadBold: "Vocabulary Tags & Exam Cram Staging",
            text: "Organize entries with many-to-many tags (e.g., #Midterm, #GSAT) and bulk import. Bulk-imported words enter a neutral-gray Cram Staged state so you can drill them intensively via Tag Cram without flooding tomorrow's daily FSRS queue—while existing active words remain synced with FSRS to avoid duplicate reviews on the same day."
        ),
        OnboardingReadmeBlock(
            id: 12,
            kind: .bullet,
            leadBold: "Smooth Post-Exam Handoff",
            text: "Staged cram tags automatically graduate into long-term FSRS review after 7 days (or earlier on demand), trickling in at a controlled daily cap (at most 2 cards per day) so exam prep turns into lasting retention effortlessly."
        ),
        OnboardingReadmeBlock(
            id: 13,
            kind: .bullet,
            leadBold: "Multi-Provider Priority Queue",
            text: "Plug in Google Gemini, OpenAI, Anthropic, OpenRouter, or any OpenAI-compatible endpoint (including local Ollama and LM Studio), with custom priority ordering and dynamic model discovery."
        ),
        OnboardingReadmeBlock(
            id: 14,
            kind: .bullet,
            leadBold: "Automatic Rate-Limit Failover",
            text: "When your primary model hits an HTTP 429 rate limit, the orchestrator puts it on cooldown and seamlessly falls back to the next available model in the queue."
        ),
        OnboardingReadmeBlock(
            id: 15,
            kind: .bullet,
            leadBold: "Keychain Isolation & Zero-AI Mode",
            text: "API keys live exclusively in macOS Keychain and are never exported with SQLite database backups. With zero AI keys configured, the offline dictionary, Apple offline translation, speech synthesis, and FSRS quizzes still work in full."
        ),
        OnboardingReadmeBlock(id: 16, kind: .heading2, text: "Architecture & Design"),
        OnboardingReadmeBlock(
            id: 17,
            kind: .paragraph,
            text: "Glossa is built as a pure Swift 6 two-target package with zero third-party dependencies, linking directly against system sqlite3 and native Apple frameworks."
        ),
        OnboardingReadmeBlock(id: 18, kind: .heading3, text: "Module Structure"),
        OnboardingReadmeBlock(
            id: 19,
            kind: .bullet,
            leadBold: "ReadingCore (Sources/ReadingCore/)",
            text: "Data & domain layer: SQLite persistence, sentence splitting and unified rich-block parsing, offline dictionary & lemmatization, FSRS engine, dual-track tag/cram scheduling, multi-provider AI queue orchestrator, and versioned caches."
        ),
        OnboardingReadmeBlock(
            id: 20,
            kind: .bullet,
            leadBold: "ReadingApp (Sources/ReadingApp/)",
            text: "Native macOS SwiftUI shell: focus-unit reader and connector overlay (ReaderConnectorOverlayCanvas), inline lookup tray, 4-dimensional vocabulary filtering, flashcard quiz UI, three themes (Light / Warm Paper / Dark), Keychain integration, and isolated dev sandbox."
        ),
        OnboardingReadmeBlock(id: 21, kind: .heading3, text: "Key Engineering Decisions"),
        OnboardingReadmeBlock(
            id: 22,
            kind: .bullet,
            leadBold: "1. Three-Layer Data Isolation & Safe Backups",
            text: "Read-Only Reference Dictionary (reference.sqlite) bundled for instant offline lookup, lemmatization, and word-family expansion; Personal Database (user.sqlite) for articles, reading progress, familiarity and FSRS states, vocabulary tags, and AI caches with single-file backup; Credentials & Image Cache stored exclusively in macOS Keychain and local article image cache."
        ),
        OnboardingReadmeBlock(
            id: 23,
            kind: .bullet,
            leadBold: "2. Unified Rich-Text Pipeline & Tap Arbitration",
            text: "Plain text, Markdown, web extractions, and X threads / long-form Articles (FxTwitterParser) all normalize into a single ArticleBlock representation before splitting into styled FocusUnit items. Word taps follow a strict arbitration hierarchy—Proper Noun > Longest Phrase > Coreference > Word—keeping phrases visually clean during normal reading."
        ),
        OnboardingReadmeBlock(
            id: 24,
            kind: .bullet,
            leadBold: "3. FSRS Engine & Dual-Track Cram Isolation",
            text: "Each active word stores full FSRS state (stability, difficulty, dueAt, reps, lapses, lastReviewAt) plus lastFsrsUpgradeAt so tag-cram sessions and daily reviews never double-upgrade a word on the same day. cramStaged entries stay isolated until a tag crosses the 7-day inactivity threshold or is manually handed off."
        ),
        OnboardingReadmeBlock(
            id: 25,
            kind: .bullet,
            leadBold: "4. Bounded-Context AI & Independent Cache Versioning",
            text: "Sentence translations, contextual word senses, and coreference lookups send a bounded sliding context window (AIContextWindow) that auto-shrinks for smaller model context limits, paired with lazy chunked phrase scanning and independent cache_version tracking."
        ),
        OnboardingReadmeBlock(
            id: 26,
            kind: .bullet,
            leadBold: "5. Native Polish & Isolated Developer Sandboxes",
            text: "Packaging scripts ship dual-track app icons: the flat macOS 15 icon (AppIcon.icns) and the macOS 26+ Liquid Glass icon (Assets.car). Built-in sandbox launchers run under a separate Bundle ID, isolated cache directory, and scripted mock AI transport."
        ),
        OnboardingReadmeBlock(id: 27, kind: .heading2, text: "Getting Started"),
        OnboardingReadmeBlock(id: 28, kind: .heading3, text: "Option 1: Download Installer (End Users)"),
        OnboardingReadmeBlock(
            id: 29,
            kind: .bullet,
            leadBold: "Requirements",
            text: "macOS 15.0 (Sequoia) or later (no Xcode or developer tools required)."
        ),
        OnboardingReadmeBlock(
            id: 30,
            kind: .bullet,
            leadBold: "Download",
            text: "Prebuilt .dmg / .app packages are being finalized and will be published on this repository's GitHub Releases page."
        ),
        OnboardingReadmeBlock(id: 31, kind: .heading3, text: "Option 2: Build & Package from Source (Developers)"),
        OnboardingReadmeBlock(
            id: 32,
            kind: .paragraph,
            text: "Only needed if you want to compile the latest source yourself or contribute. Build Requirements: macOS 15.0+ and the Swift 6.0 toolchain (Xcode or Apple Command Line Tools via xcode-select --install)."
        ),
        OnboardingReadmeBlock(
            id: 33,
            kind: .codeBlock,
            text: """
            # 1. Clone the repository
            git clone https://github.com/LeeMatthewCat/glossa.git
            cd glossa

            # 2. Build and package a standard macOS app bundle (outputs to dist/Glossa.app)
            bash scripts/package-mac-app.sh

            # 3. Launch Glossa
            open dist/Glossa.app
            """
        ),
        OnboardingReadmeBlock(
            id: 34,
            kind: .quote,
            leadBold: "Offline Dictionary Note",
            text: "data/reference.sqlite (~42 MB) is excluded from Git due to file size; a lightweight sample dictionary (data/sample_reference.sqlite) is included in the repository for quick local testing and development."
        ),
        OnboardingReadmeBlock(id: 35, kind: .heading3, text: "Developer Sandbox & Onboarding Preview"),
        OnboardingReadmeBlock(
            id: 36,
            kind: .paragraph,
            text: "To try the full phrase/coreference flow or onboarding walkthrough offline without touching your real library:"
        ),
        OnboardingReadmeBlock(
            id: 37,
            kind: .codeBlock,
            text: """
            # Launch the isolated dev sandbox
            bash scripts/run-dev-sandbox.sh

            # Preview the first-launch onboarding flow
            bash scripts/run-onboarding-preview.sh
            """
        ),
        OnboardingReadmeBlock(id: 38, kind: .heading2, text: "License"),
        OnboardingReadmeBlock(
            id: 39,
            kind: .paragraph,
            text: "This project is licensed under the GNU General Public License v3.0 (GPL v3)."
        )
    ]

    /// 快速滑過英文 README 時的均勻捲動錨點序列（由開頭一路滑至末尾 License，全程於 1 秒內完成）。
    public static let readmeGlideWaypointIndices: [Int] = [0, 8, 16, 24, 32, 39]
    public static let readmeGlideLeadInMs: Int = 80
    public static let readmeGlideStepIntervalMs: Int = 115
    public static let readmeGlideSettleMs: Int = 80
    public static var readmeGlideTotalDurationMs: Int {
        readmeGlideLeadInMs + readmeGlideWaypointIndices.count * readmeGlideStepIntervalMs + readmeGlideSettleMs
    }
}

public struct OnboardingReadmeBlock: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case heading2
        case heading3
        case paragraph
        case bullet
        case quote
        case codeBlock
    }

    public let id: Int
    public let kind: Kind
    public let leadBold: String?
    public let text: String

    public init(id: Int, kind: Kind, leadBold: String? = nil, text: String) {
        self.id = id
        self.kind = kind
        self.leadBold = leadBold
        self.text = text
    }
}
