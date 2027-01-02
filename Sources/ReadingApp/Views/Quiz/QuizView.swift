import AppKit
import SwiftUI
import ReadingCore

// MARK: - Testable Keyboard Router for Flashcard Quiz (#36, #39, #41)

public enum QuizKeyboardAction: Equatable {
    case revealAnswer
    case toggleHint
    case toggleHintTranslation
    case speakWord
    case goPreviousCard
    case jumpToActiveCard
    case rateAgain
    case rateGood
    case rateThird
    case requestExit
    case dismissExitModal
    case swallowWhileModalOpen
    case passthrough
}

public enum QuizKeyboardRouter {
    public static func route(
        keyCode: UInt16,
        charactersIgnoringModifiers: String?,
        modifiers: NSEvent.ModifierFlags,
        stage: QuizStage,
        isFlipped: Bool,
        hasCurrentCard: Bool,
        isHintVisible: Bool = false,
        isExtendedCard: Bool = false,
        canRewind: Bool = false,
        canJumpToActive: Bool = false,
        isEditingTextInput: Bool = false,
        isExitModalPresented: Bool = false
    ) -> QuizKeyboardAction {
        guard (stage == .card || stage == .wrapup), hasCurrentCard, !isEditingTextInput else {
            return .passthrough
        }

        let relevantModifiers = modifiers.intersection([.command, .option, .control, .shift])
        guard relevantModifiers.isEmpty else {
            return .passthrough
        }

        if isExitModalPresented {
            return keyCode == 53 ? .dismissExitModal : .swallowWhileModalOpen
        }

        // `Esc` -> Request exit (opens confirmation modal when unfinished)
        if keyCode == 53 {
            return .requestExit
        }

        let lower = charactersIgnoringModifiers?.lowercased() ?? ""

        // `1` -> Again (active: 不會; extended: 不會)
        if keyCode == 18 || keyCode == 83 || lower == "1" {
            return .rateAgain
        }
        // `2` -> Good / Extended Learning (active: 會; extended: 不熟)
        if keyCode == 19 || keyCode == 84 || lower == "2" {
            return .rateGood
        }
        // `3` -> Extended Mastered (only when extended card; active card ignores `3`)
        if keyCode == 20 || keyCode == 85 || lower == "3" {
            return isExtendedCard ? .rateThird : .passthrough
        }
        // `Space` -> Flip / reveal answer
        if keyCode == 49 || lower == " " {
            return isFlipped ? .passthrough : .revealAnswer
        }
        // `E` -> Toggle contextual sentence hint
        if keyCode == 14 || lower == "e" {
            return .toggleHint
        }
        // `T` -> Toggle cloze Chinese translation (only when `E` hint is visible)
        if keyCode == 17 || lower == "t" {
            return isHintVisible ? .toggleHintTranslation : .passthrough
        }
        // `R` -> Speak current quiz card word (#134)
        if keyCode == 15 || lower == "r" {
            return .speakWord
        }
        // `←` -> Rewind to previous answered card in current round
        if keyCode == 123 {
            return canRewind ? .goPreviousCard : .passthrough
        }
        // `→` -> Jump directly back to current unanswered card
        if keyCode == 124 {
            return canJumpToActive ? .jumpToActiveCard : .passthrough
        }

        return .passthrough
    }
}

// MARK: - Flashcard Quiz View (#36)

public struct QuizView: View {
    @Bindable var appState: AppState
    private let fixedReferenceDate: Date?
    @State private var keyMonitor: Any? = nil
    @State private var hintTranslationRequest: OfflineBatchTranslationRequest? = nil
    @Environment(\.interfaceScale) private var uiScale

    public init(appState: AppState, referenceDate: Date? = nil) {
        self.appState = appState
        self.fixedReferenceDate = referenceDate
    }

    private var palette: ThemePalette { appState.palette }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }
    private var currentNow: Date { fixedReferenceDate ?? Date() }

    private var isShowingHomeStage: Bool {
        switch appState.quizStage {
        case .home:
            return true
        case .card, .wrapup:
            return appState.currentQuizCard == nil
        case .checkpoint, .done:
            return false
        }
    }

    public var body: some View {
        Group {
            if appState.isMorphemeQuizActive {
                MorphemeQuizView(appState: appState, referenceDate: fixedReferenceDate)
            } else if isShowingHomeStage {
                GeometryReader { geo in
                    let isCompactHomeWidth = geo.size.width < s.pt(700)
                    ScrollView {
                        quizHomeStage(isCompactWidth: isCompactHomeWidth)
                            .frame(maxWidth: s.pt(760), alignment: .leading)
                            .padding(.horizontal, isCompactHomeWidth ? s.pt(24) : s.pt(44))
                            .padding(.top, s.pt(40))
                            .padding(.bottom, s.pt(110))
                            .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
            } else {
                GeometryReader { geo in
                    let isCompactWidth = geo.size.width < s.pt(700)
                    let isCompactHeight = geo.size.height < s.pt(560)
                    let outerHPad = isCompactWidth ? s.pt(16) : s.pt(36)
                    let outerVPad = isCompactHeight ? s.pt(16) : s.pt(32)

                    ScrollView {
                        VStack {
                            switch appState.quizStage {
                            case .home:
                                quizHomeStage(isCompactWidth: isCompactWidth)
                            case .card, .wrapup:
                                if let card = appState.currentQuizCard {
                                    quizCardStage(card: card, availableSize: geo.size)
                                } else {
                                    quizHomeStage(isCompactWidth: isCompactWidth)
                                }
                            case .checkpoint:
                                quizCheckpointStage(availableSize: geo.size)
                            case .done:
                                quizDoneStage(availableSize: geo.size)
                            }
                        }
                        .padding(.horizontal, outerHPad)
                        .padding(.vertical, outerVPad)
                        .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .center)
                    }
                }
            }
        }
        .background(palette.bgCanvas)
        .overlay {
            if appState.showQuizExitConfirmModal {
                quizExitConfirmModalOverlay
            }
        }
        .onAppear {
            appState.refreshQuizSummary(now: currentNow)
            installKeyboardMonitor()
            if let pendingTag = appState.pendingStartTagCramName {
                appState.pendingStartTagCramName = nil
                appState.startTagCramQuiz(tagName: pendingTag, now: currentNow)
            }
        }
        .onChange(of: appState.pendingStartTagCramName) { _, pendingTag in
            guard let pendingTag else { return }
            appState.pendingStartTagCramName = nil
            appState.startTagCramQuiz(tagName: pendingTag, now: currentNow)
        }
        .onDisappear {
            removeKeyboardMonitor()
            appState.stopSpeaking()
        }
        .offlineBatchTranslationTask(request: $hintTranslationRequest) { req, result in
            appState.applyQuizHintTranslationCompletion(request: req, result: result)
        }
    }

    // MARK: - Home Screen ("每日複習" + "標籤刷題") (#54)

    private func quizHomeStage(isCompactWidth: Bool) -> some View {
        VStack(alignment: .leading, spacing: s.pt(28)) {
            HStack(alignment: .center, spacing: s.pt(10)) {
                SidebarToggleButton(appState: appState)

                Text("測驗")
                    .font(s.font(26, weight: .bold))
                    .tracking(-0.5 * s.scale)
                    .foregroundStyle(palette.inkPrimary)
            }

            dailyReviewSection

            rootQuizSection

            morphemeQuizSection(isCompactWidth: isCompactWidth)

            tagCramSection(isCompactWidth: isCompactWidth)
        }
    }

    static func dailyReviewSubtitle(summary: QuizHomeSummary, excludedByRootQuizCount: Int) -> String {
        let excludedNote = excludedByRootQuizCount > 0
            ? " · 自動避開今日已在字根測驗考過之單字"
            : ""
        if summary.totalDailyDueCount > 0 {
            return "今日到期 \(summary.totalDailyDueCount) 題\(excludedNote)"
        }
        if summary.nextRoundCount > 0 {
            return "本輪可測 \(summary.nextRoundCount) 題\(excludedNote)"
        }
        return "今日待複習已完成"
    }

    static func showsHintToggleButton(isFlipped: Bool) -> Bool {
        !isFlipped
    }

    /// Returns up to 2 dictionary examples for the back of a quiz card, omitting any sentence
    /// already displayed in the expanded front hint box to prevent duplicate example rendering (#141).
    static func visibleBackExamples(card: QuizCardItem, isHintVisible: Bool) -> [DictionaryExample] {
        let displayedHintSentence: String? = {
            guard isHintVisible, let hint = card.hintSentence, !hint.isFromArticle else { return nil }
            return hint.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        }()
        let filtered = card.examples.filter { example in
            guard let displayedHintSentence else { return true }
            return example.en.trimmingCharacters(in: .whitespacesAndNewlines) != displayedHintSentence
        }
        return Array(filtered.prefix(2))
    }

    static func rootQuizScopeCaption(
        fromLibrary: Bool,
        commonWordCount: Int,
        scopeWordLimit: Int,
        excludedByDailyCount: Int
    ) -> String? {
        let excludedSuffix = excludedByDailyCount > 0
            ? "（已排除今日複習 \(excludedByDailyCount) 字）"
            : ""
        if fromLibrary {
            let extra = max(0, scopeWordLimit - commonWordCount)
            let base = extra > 0
                ? "已自動帶入字根庫目前瀏覽範圍（常用 \(commonWordCount) + 較不常用 \(extra) = \(scopeWordLimit) 字）"
                : "已自動帶入字根庫目前瀏覽範圍（常用 \(commonWordCount) 字）"
            return base + excludedSuffix
        }
        guard excludedByDailyCount > 0 else { return nil }
        return "已排除今日複習 \(excludedByDailyCount) 字"
    }

    private var dailyReviewSection: some View {
        VStack(spacing: s.pt(12)) {
            if let inProgressDaily = appState.quizHomeSummary.inProgressDailySession {
                inProgressDailyQuizCard(inProgressDaily)
            }
            dailyReviewHeroCard
        }
    }

    private func inProgressQuizBanner(
        title: String,
        retentionText: String,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .center, spacing: s.pt(16)) {
            VStack(alignment: .leading, spacing: s.pt(5)) {
                Text(title)
                    .font(s.font(15, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(retentionText)
                    .font(s.font(12.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: s.pt(16))

            QuizHomePrimaryButton(title: buttonTitle, palette: palette, action: action)
        }
        .padding(.horizontal, s.pt(22))
        .padding(.vertical, s.pt(16))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.hlLearningBg.opacity(0.45), in: RoundedRectangle(cornerRadius: s.pt(13), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(13), style: .continuous)
                .stroke(palette.hlLearningDot.opacity(0.6), lineWidth: 1)
        )
    }

    private func inProgressRetentionText<S: UnfinishedQuizSessionExpiring>(
        savedPrefix: String,
        graceLabel: String = "跨午夜緩衝",
        session: S
    ) -> String {
        let expiryLabel = session.expiryClockHHmm()
        if session.isMidnightGrace() {
            return "\(savedPrefix)，\(graceLabel)保留至 \(expiryLabel)"
        }
        return "\(savedPrefix)，保留至今日結束（\(expiryLabel)）"
    }

    private func inProgressDailyQuizCard(_ session: FormalQuizSessionRecord) -> some View {
        let modeTitle: String = {
            if session.stage == .wrapup { return "錯題收尾" }
            if session.isEarlyPractice { return "提前複習" }
            return "每日複習（第 \(session.roundNumber) 輪）"
        }()

        return inProgressQuizBanner(
            title: "未完成進度：\(modeTitle)（已完成 \(session.answeredCount) / \(session.totalCount) 題，剩餘 \(session.remainingCount) 題）",
            retentionText: inProgressRetentionText(savedPrefix: "已作答題目已即時寫入 FSRS", session: session),
            buttonTitle: "繼續未完成測驗"
        ) {
            _ = appState.resumeDailyQuizSession(now: currentNow)
        }
    }

    private var dailyReviewHeroCard: some View {
        let summary = appState.quizHomeSummary
        let hasDue = summary.totalDailyDueCount > 0 || summary.nextRoundCount > 0

        return VStack(spacing: 0) {
            HStack(alignment: .center, spacing: s.pt(20)) {
                VStack(alignment: .leading, spacing: s.pt(6)) {
                    Text("每日複習")
                        .font(s.font(18, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)

                    Text(
                        Self.dailyReviewSubtitle(
                            summary: summary,
                            excludedByRootQuizCount: appState.rootQuizHomeSummary.dailyExcludedByRootQuizCount
                        )
                    )
                        .font(s.font(14))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: s.pt(16))

                if hasDue {
                    QuizHomePrimaryButton(title: "開始每日複習", palette: palette) {
                        appState.startQuiz(now: currentNow)
                    }
                } else {
                    QuizHomeSecondaryButton(
                        title: "提前複習",
                        isDisabled: summary.earlyPracticeAvailableCount == 0,
                        palette: palette
                    ) {
                        appState.startEarlyPracticeQuiz(now: currentNow)
                    }
                }
            }
            .padding(.horizontal, s.pt(26))
            .padding(.vertical, s.pt(24))

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)

            HStack(spacing: s.pt(18)) {
                QuizHomeScopeToggle(
                    title: "包含其他詞性",
                    count: summary.posFamilyAvailableCount,
                    dotColor: palette.hlPosFamilyDot,
                    isChecked: appState.quizScope.includePosFamily,
                    palette: palette
                ) {
                    appState.setQuizIncludePosFamily(!appState.quizScope.includePosFamily, now: currentNow)
                }

                QuizHomeScopeToggle(
                    title: "包含關聯字",
                    count: summary.relatedAvailableCount,
                    dotColor: palette.hlRelatedDot,
                    isChecked: appState.quizScope.includeRelated,
                    palette: palette
                ) {
                    appState.setQuizIncludeRelated(!appState.quizScope.includeRelated, now: currentNow)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, s.pt(26))
            .padding(.vertical, s.pt(12))
            .background(palette.bgSurfaceSoft)
        }
        .background(palette.bgSurface)
        .clipShape(RoundedRectangle(cornerRadius: s.pt(14), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(14), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(
            color: palette.cardShadow,
            radius: s.pt(palette.colorScheme == .dark ? 6 : 3),
            x: 0,
            y: s.pt(palette.colorScheme == .dark ? 2 : 1)
        )
    }

    // MARK: - Root Quiz Section on Home (#quizHomeWithRoots, #137)

    @ViewBuilder
    private var rootQuizSection: some View {
        let rootHome = appState.rootQuizHomeSummary
        if !rootHome.inProgressSessions.isEmpty || !rootHome.unlockedRoots.isEmpty || !rootHome.lockedRoots.isEmpty {
            VStack(alignment: .leading, spacing: s.pt(12)) {
                HStack(alignment: .firstTextBaseline) {
                    Text("字根測驗")
                        .font(s.font(14, weight: .semibold))
                        .foregroundStyle(palette.inkSecondary)

                    Spacer(minLength: s.pt(12))

                    Text("僅已看完常用字的字根可開考 · 與每日複習當日雙向去重")
                        .font(s.font(12))
                        .foregroundStyle(palette.inkMuted)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(spacing: s.pt(10)) {
                    ForEach(rootHome.inProgressSessions) { session in
                        inProgressRootQuizCard(session)
                    }

                    ForEach(Array(rootHome.unlockedRoots.enumerated()), id: \.element.id) { idx, deck in
                        unlockedRootQuizDeckCard(deck, isPrimary: idx == 0 && rootHome.inProgressSessions.isEmpty)
                    }

                    ForEach(rootHome.lockedRoots) { deck in
                        lockedRootQuizDeckCard(deck)
                    }
                }
            }
        }
    }

    private func inProgressRootQuizCard(_ session: RootQuizSessionRecord) -> some View {
        inProgressQuizBanner(
            title: "未完成進度：\(session.surfaceForm) 字根測驗（已完成 \(session.answeredCount) / \(session.totalCount) 題，剩餘 \(session.remainingCount) 題）",
            retentionText: inProgressRetentionText(savedPrefix: "已作答題目已即時寫入 FSRS", session: session),
            buttonTitle: "繼續未完成測驗"
        ) {
            _ = appState.resumeRootQuizSession(allomorphId: session.allomorphId, now: currentNow)
        }
    }

    private func unlockedRootQuizDeckCard(_ deck: RootQuizDeckItem, isPrimary: Bool) -> some View {
        let subtitle: String = {
            if deck.excludedByDailyTodayCount > 0 {
                return "常用 \(deck.commonWordCount) 字已看完 · 單字庫 \(deck.savedWordCount) 字（今日 \(deck.excludedByDailyTodayCount) 字已於每日複習考過自動排除）"
            }
            return "常用 \(deck.commonWordCount) 字已看完 · 單字庫 \(deck.savedWordCount) 字 · 可選僅考單字庫或全部都考"
        }()

        return HStack(alignment: .center, spacing: s.pt(16)) {
            VStack(alignment: .leading, spacing: s.pt(5)) {
                HStack(spacing: s.pt(7)) {
                    Circle()
                        .fill(palette.hlMasteredDot)
                        .frame(width: s.pt(7.5), height: s.pt(7.5))
                    Text("\(deck.surfaceForm) · \(deck.coreMeaningZh)")
                        .font(s.font(15.5, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                }

                Text(subtitle)
                    .font(s.font(12.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: s.pt(16))

            if isPrimary {
                QuizHomePrimaryButton(title: "開始測驗", palette: palette) {
                    _ = appState.startRootQuiz(
                        allomorphId: deck.allomorphId,
                        scopeMode: .collectedOnly,
                        launchedFromRootLibrary: false,
                        now: currentNow
                    )
                }
            } else {
                QuizHomeSecondaryButton(title: "開始測驗", palette: palette) {
                    _ = appState.startRootQuiz(
                        allomorphId: deck.allomorphId,
                        scopeMode: .collectedOnly,
                        launchedFromRootLibrary: false,
                        now: currentNow
                    )
                }
            }
        }
        .padding(.horizontal, s.pt(22))
        .padding(.vertical, s.pt(16))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(13), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(13), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(
            color: palette.cardShadow,
            radius: s.pt(palette.colorScheme == .dark ? 6 : 3),
            x: 0,
            y: s.pt(palette.colorScheme == .dark ? 2 : 1)
        )
    }

    private func lockedRootQuizDeckCard(_ deck: RootQuizDeckItem) -> some View {
        let subtitle: String = {
            if deck.viewedCommonCount > 0 {
                return "常用字進度 \(deck.viewedCommonCount) / \(deck.commonWordCount)，看完剩餘 \(deck.remainingCommonWordCount) 個常用字即可解鎖字根測驗"
            }
            return "尚未開始瀏覽常用字（共 \(deck.commonWordCount) 字），看完常用字即可解鎖字根測驗"
        }()

        return HStack(alignment: .center, spacing: s.pt(16)) {
            VStack(alignment: .leading, spacing: s.pt(5)) {
                Text("\(deck.surfaceForm) · \(deck.coreMeaningZh)（尚未解鎖）")
                    .font(s.font(15, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(1)

                Text(subtitle)
                    .font(s.font(12.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: s.pt(16))

            QuizHomeSecondaryButton(title: "前往詞素庫", palette: palette) {
                appState.openRootLibrary(allomorphId: deck.allomorphId)
            }
        }
        .padding(.horizontal, s.pt(22))
        .padding(.vertical, s.pt(15))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(13), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(13), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    // MARK: - Independent Morpheme Quiz Section on Home (Phase 6-3.5, #148)

    private func morphemeQuizSection(isCompactWidth: Bool) -> some View {
        let summary = appState.morphemeQuizHomeSummary
        let dueCount = summary.dueTotalCount

        let infoColumn = VStack(alignment: .leading, spacing: s.pt(5)) {
            HStack(spacing: s.pt(7)) {
                Circle()
                    .fill(dueCount > 0 ? palette.affixInk : palette.inkMuted.opacity(0.5))
                    .frame(width: s.pt(7.5), height: s.pt(7.5))
                Text(dueCount > 0 ? "今日詞素到期複習：\(dueCount) 個" : "今日尚無到期詞素")
                    .font(s.font(15.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)
            }

            Text(
                dueCount > 0
                    ? "字根 \(summary.dueRootCount) · 前綴 \(summary.duePrefixCount) · 後綴 \(summary.dueSuffixCount) · 四選一辨識測驗（採獨立詞素 FSRS，不計入左側測驗紅點）"
                    : "字根、前綴與後綴四選一辨識測驗 · 採獨立詞素 FSRS，不計入左側測驗紅點"
            )
            .font(s.font(12.5))
            .monospacedDigit()
            .foregroundStyle(palette.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
        }

        let newQuizButton = QuizHomeSecondaryButton(
            title: "抽考高頻新詞素（\(summary.defaultNewQuizCount) 題）",
            palette: palette
        ) {
            _ = appState.startMorphemeQuiz(
                mode: .highFreqNew,
                scope: .all,
                launchedFromMorphemeLibrary: false,
                now: currentNow
            )
        }

        let dueReviewButton = QuizHomePrimaryButton(
            title: "開始到期複習（\(dueCount)）",
            isDisabled: dueCount == 0,
            palette: palette
        ) {
            _ = appState.startMorphemeQuiz(
                mode: .dueReview,
                scope: .all,
                launchedFromMorphemeLibrary: false,
                now: currentNow
            )
        }

        return VStack(alignment: .leading, spacing: s.pt(12)) {
            HStack(alignment: .firstTextBaseline) {
                Text("詞素測驗")
                    .font(s.font(14, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)

                Spacer(minLength: s.pt(12))

                Text("採獨立詞素 FSRS，不計入左側測驗紅點")
                    .font(s.font(12))
                    .foregroundStyle(palette.inkMuted)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: s.pt(10)) {
                if let session = summary.activeSession {
                    unfinishedMorphemeQuizBanner(session)
                }

                Group {
                    if isCompactWidth {
                        VStack(alignment: .leading, spacing: s.pt(12)) {
                            infoColumn
                            WrappingFlowLayout(horizontalSpacing: s.pt(8), verticalSpacing: s.pt(8)) {
                                newQuizButton
                                dueReviewButton
                            }
                        }
                    } else {
                        HStack(alignment: .center, spacing: s.pt(16)) {
                            infoColumn
                            Spacer(minLength: s.pt(16))
                            HStack(spacing: s.pt(8)) {
                                newQuizButton
                                dueReviewButton
                            }
                        }
                    }
                }
                .padding(.horizontal, s.pt(22))
                .padding(.vertical, s.pt(18))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(13), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(13), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
                .shadow(
                    color: palette.cardShadow,
                    radius: s.pt(palette.colorScheme == .dark ? 6 : 3),
                    x: 0,
                    y: s.pt(palette.colorScheme == .dark ? 2 : 1)
                )
            }
        }
    }

    private func unfinishedMorphemeQuizBanner(_ session: MorphemeQuizSessionRecord) -> some View {
        inProgressQuizBanner(
            title: "未完成進度：\(session.mode.displayTitle) · \(session.scope.displayTitle)（已完成 \(session.answeredCount) / \(session.totalCount) 題，剩餘 \(session.remainingCount) 題）",
            retentionText: inProgressRetentionText(
                savedPrefix: "已作答題目已即時寫入獨立詞素 FSRS",
                graceLabel: "跨午夜 +1 小時保護",
                session: session
            ),
            buttonTitle: "繼續作答 →"
        ) {
            _ = appState.resumeMorphemeQuiz(
                launchedFromMorphemeLibrary: false,
                now: currentNow
            )
        }
    }

    private func tagCramSection(isCompactWidth: Bool) -> some View {
        let inProgressTagSessions = appState.quizHomeSummary.inProgressTagCramSessions

        return VStack(alignment: .leading, spacing: s.pt(12)) {
            Text("標籤刷題")
                .font(s.font(14, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            if !inProgressTagSessions.isEmpty {
                VStack(spacing: s.pt(10)) {
                    ForEach(inProgressTagSessions) { session in
                        inProgressTagCramQuizCard(session)
                    }
                }
            }

            if appState.vocabTags.isEmpty {
                tagEmptyCard
            } else {
                VStack(spacing: s.pt(10)) {
                    ForEach(appState.vocabTags) { tag in
                        tagDeckCard(tag, isCompactWidth: isCompactWidth)
                    }
                }
            }
        }
    }

    private func inProgressTagCramQuizCard(_ session: FormalQuizSessionRecord) -> some View {
        let tagName = session.tagName ?? ""
        return inProgressQuizBanner(
            title: "未完成進度：標籤刷題 #\(tagName)（已完成 \(session.answeredCount) / \(session.totalCount) 題，剩餘 \(session.remainingCount) 題）",
            retentionText: inProgressRetentionText(savedPrefix: "已作答題目已即時同步", session: session),
            buttonTitle: "繼續未完成刷題"
        ) {
            _ = appState.resumeTagCramQuizSession(tagName: tagName, now: currentNow)
        }
    }

    private func tagDeckCard(_ tag: VocabTagSummary, isCompactWidth: Bool) -> some View {
        let metaText = tag.cramCount > 0
            ? "\(tag.entryCount) 詞 · 考前暫存 \(tag.cramCount) 詞"
            : "\(tag.entryCount) 詞"
        let showHandoff = tag.cramCount > 0 && !tag.isHandedOff(at: currentNow)

        let infoColumn = VStack(alignment: .leading, spacing: s.pt(5)) {
            Text("# \(tag.name)")
                .font(s.font(16, weight: .semibold))
                .foregroundStyle(palette.inkPrimary)
                .lineLimit(1)

            Text(metaText)
                .font(s.font(13))
                .monospacedDigit()
                .foregroundStyle(palette.inkMuted)
        }

        return Group {
            if isCompactWidth && showHandoff {
                VStack(alignment: .leading, spacing: s.pt(12)) {
                    infoColumn
                    WrappingFlowLayout(horizontalSpacing: s.pt(8), verticalSpacing: s.pt(8)) {
                        QuizHomeSecondaryButton(title: "轉入長期複習", palette: palette) {
                            appState.handOffTagToLongTermReview(tagName: tag.name, now: currentNow)
                        }
                        QuizHomePrimaryButton(title: "開始刷題", palette: palette) {
                            appState.startTagCramQuiz(tagName: tag.name, now: currentNow)
                        }
                    }
                }
            } else {
                HStack(alignment: .center, spacing: s.pt(16)) {
                    infoColumn

                    Spacer(minLength: s.pt(16))

                    HStack(spacing: s.pt(8)) {
                        if showHandoff {
                            QuizHomeSecondaryButton(title: "轉入長期複習", palette: palette) {
                                appState.handOffTagToLongTermReview(tagName: tag.name, now: currentNow)
                            }
                        }

                        QuizHomePrimaryButton(title: "開始刷題", palette: palette) {
                            appState.startTagCramQuiz(tagName: tag.name, now: currentNow)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, s.pt(22))
        .padding(.vertical, s.pt(18))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(13), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(13), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(
            color: palette.cardShadow,
            radius: s.pt(palette.colorScheme == .dark ? 6 : 3),
            x: 0,
            y: s.pt(palette.colorScheme == .dark ? 2 : 1)
        )
    }

    private var tagEmptyCard: some View {
        HStack(alignment: .center, spacing: s.pt(16)) {
            VStack(alignment: .leading, spacing: s.pt(4)) {
                Text("尚未建立詞條標籤")
                    .font(s.font(15, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)

                Text("在單字庫批次加入或替詞條貼上標籤後，即可在這裡刷題")
                    .font(s.font(13))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: s.pt(16))

            QuizHomeSecondaryButton(title: "前往單字庫", palette: palette) {
                appState.openVocabLibrary()
            }
        }
        .padding(.horizontal, s.pt(24))
        .padding(.vertical, s.pt(26))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(13), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(13), style: .continuous)
                .stroke(palette.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [s.pt(5), s.pt(4)]))
        )
    }

    // MARK: - Flashcard Stage (Layout B: side arrows + revision banner, no keycaps)

    // @elyx .scratch/phase6-2-root-library-quiz/root-quiz-complete-flow.elyx#quizCardFront
    private func quizCardStage(card: QuizCardItem, availableSize: CGSize) -> some View {
        let isCompactWidth = availableSize.width < s.pt(700)
        let isCompactHeight = availableSize.height < s.pt(560)
        let outerVPad = isCompactHeight ? s.pt(16) : s.pt(32)
        let arrowSpacing = isCompactWidth ? s.pt(10) : s.pt(18)
        let topBarHorizontalPad = isCompactWidth ? (s.pt(42) + arrowSpacing) : s.pt(62)
        let cardHorizontalPad = isCompactWidth ? s.pt(24) : s.pt(40)
        let cardVerticalPad = isCompactHeight ? s.pt(22) : s.pt(34)
        let cardMinHeight = isCompactHeight
            ? min(s.pt(400), max(s.pt(280), availableSize.height - outerVPad * 2 - s.pt(90)))
            : s.pt(400)

        let priorOffset = appState.quizActivePriorAnsweredCount
        let totalCount = appState.activeQuizOverallTotalCount
        let currentNum = min(priorOffset + appState.quizViewIndex + 1, max(1, totalCount))
        let progressText: String = switch appState.activeFlashcardQuizMode {
        case .root(_, let surface):
            "字根測驗 \(surface) · \(currentNum) / \(totalCount)"
        case .tagCram(let tagName):
            "標籤刷題 #\(tagName) · \(currentNum) / \(totalCount)"
        case .dailyWrapup:
            appState.isRevisingQuizCard
                ? "錯題收尾 · 檢視第 \(priorOffset + appState.quizViewIndex + 1) 題"
                : "錯題收尾 · 剩餘 \(appState.quizQueue.count) 題"
        case .dailyEarlyPractice, .daily:
            "第 \(appState.quizRoundNumber) 輪 · \(currentNum) / \(totalCount)"
        }

        let isFromRootReturn = appState.isRootQuizMode && appState.hasRootLibraryReturnEntry

        let backButton = Button {
            appState.requestExitActiveQuiz(now: currentNow)
        } label: {
            if isFromRootReturn, let returnEntry = appState.activeCrossPageReturnEntry {
                Text(returnEntry.quizBackButtonLabel)
                    .font(s.font(13, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, s.pt(12))
                    .padding(.vertical, s.pt(5))
                    .background(palette.bgSurfaceSoft, in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(palette.rootBorder, lineWidth: 1)
                    )
            } else {
                HStack(spacing: s.pt(5)) {
                    Image(systemName: "chevron.left")
                        .font(s.icon(12, weight: .semibold))
                    Text("返回測驗首頁")
                        .font(s.font(13.5, weight: .medium))
                }
                .foregroundStyle(palette.inkSecondary)
                .padding(.horizontal, s.pt(8))
                .padding(.vertical, s.pt(5))
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .pointingHandHover()

        return VStack(spacing: s.pt(14)) {
            // Top bar
            VStack(spacing: s.pt(8)) {
                HStack(spacing: s.pt(10)) {
                    SidebarToggleButton(appState: appState)

                    backButton

                    Spacer()

                    if appState.isRootQuizMode && !isCompactWidth {
                        rootQuizScopeToggleBar
                    }

                    Text(progressText)
                        .font(s.font(13.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                }

                if appState.isRootQuizMode && isCompactWidth {
                    rootQuizScopeToggleBar
                }
            }
            .padding(.horizontal, topBarHorizontalPad)

            // Layout B: Left arrow + (Revision Banner + Centered Flashcard) + Right arrow
            HStack(alignment: .center, spacing: arrowSpacing) {
                sideArrowButton(
                    symbol: "arrow.left",
                    enabled: appState.canRewindQuizCard,
                    highlighted: false,
                    helpText: "上一題（←）"
                ) {
                    appState.goToPreviousQuizCard()
                }

                VStack(spacing: s.pt(10)) {
                    if appState.isRevisingQuizCard, let hist = appState.currentQuizCardHistory {
                        revisionBanner(record: hist, priorOffset: priorOffset)
                    }

                    // Centered flashcard surface
                    VStack(spacing: 0) {
                        // Micro-badge + monochrome system speaker button
                        HStack(spacing: s.pt(10)) {
                            sourceBadge(for: card)
                            Spacer()
                            Button {
                                appState.toggleSpeak(card.displayWord)
                            } label: {
                                let isActive = appState.isSpeaking && appState.speakingText == card.displayWord
                                Image(systemName: "speaker.wave.2")
                                    .font(s.icon(15, weight: .medium))
                                    .foregroundStyle(isActive ? palette.accent : palette.inkSecondary)
                                    .frame(width: s.pt(34), height: s.pt(34))
                                    .background(
                                        isActive ? palette.accentSoft : palette.bgSurfaceSoft,
                                        in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                            .pointingHandHover()
                            .help("朗讀單字發音（R）")
                        }

                        // Centered English headword + IPA (aligns front 42pt vs flipped 38pt hierarchy with Root Quiz #163)
                        VStack(spacing: s.pt(appState.quizFlipped ? 6 : 8)) {
                            Text(card.displayWord)
                                .font(s.customFont("Georgia", size: appState.quizFlipped ? 38 : 42).weight(.semibold))
                                .foregroundStyle(palette.inkPrimary)
                                .multilineTextAlignment(.center)
                                .glossaTextSelection(hitSlop: EdgeInsets(top: 8, leading: 12, bottom: 6, trailing: 12))

                            if !card.ipa.isEmpty {
                                Text(card.ipa)
                                    .font(s.font(appState.quizFlipped ? 14 : 15))
                                    .foregroundStyle(palette.inkMuted)
                                    .glossaTextSelection(hitSlop: EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 4))
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, s.pt(appState.quizFlipped ? 16 : 22))

                        // Hint actions & cloze/revealed example box (persists across Space reveal)
                        hintSection(card: card)

                        if appState.quizFlipped {
                            backAnswerSection(card: card)
                        }

                        Spacer(minLength: s.pt(isCompactHeight ? 16 : 24))

                        // Bottom action area: optional reveal + 2-key or 3-key rating row (no keycaps)
                        VStack(spacing: s.pt(10)) {
                            if !appState.quizFlipped {
                                Button {
                                    appState.revealQuizAnswer()
                                } label: {
                                    Text("顯示答案")
                                        .font(s.font(14.5, weight: .semibold))
                                        .foregroundStyle(palette.inkPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, s.pt(10))
                                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                                                .stroke(palette.borderStrong, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                                .pointingHandHover()
                            }

                            ratingButtonRow(for: card)
                        }
                    }
                    .padding(.horizontal, cardHorizontalPad)
                    .padding(.vertical, cardVerticalPad)
                    .frame(maxWidth: .infinity, minHeight: cardMinHeight, alignment: .top)
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(18), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(18), style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
                    .shadow(color: palette.cardShadow, radius: s.pt(18), x: 0, y: s.pt(8))

                    if appState.isRootQuizMode,
                       let scopeCaption = Self.rootQuizScopeCaption(
                           fromLibrary: appState.quizActiveRootFromLibrary,
                           commonWordCount: appState.quizActiveRootCommonWordCount,
                           scopeWordLimit: appState.quizActiveRootScopeWordLimit,
                           excludedByDailyCount: appState.quizActiveRootExcludedByDailyCount
                       ) {
                        Text(scopeCaption)
                            .font(s.font(12))
                            .monospacedDigit()
                            .foregroundStyle(palette.inkMuted)
                            .multilineTextAlignment(.center)
                            .padding(.top, s.pt(2))
                    }
                }
                .frame(maxWidth: s.pt(680))

                sideArrowButton(
                    symbol: "arrow.right",
                    enabled: appState.canJumpToActiveQuizCard,
                    highlighted: appState.isRevisingQuizCard,
                    helpText: "回到第 \(priorOffset + appState.quizActiveIndex + 1) 題（→）"
                ) {
                    appState.jumpToActiveQuizCard()
                }
            }
        }
        .frame(maxWidth: s.pt(800))
    }

    private var rootQuizScopeToggleBar: some View {
        HStack(spacing: s.pt(3)) {
            scopeSegmentButton(
                mode: .collectedOnly,
                title: "僅考單字庫 \(appState.quizActiveRootCollectedCount)"
            )
            scopeSegmentButton(
                mode: .allWords,
                title: "全部都考 \(appState.quizActiveRootAllWordsCount)"
            )
        }
        .padding(s.pt(3))
        .background(palette.bgSurfaceSoft, in: Capsule())
        .overlay(
            Capsule()
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private func scopeSegmentButton(mode: RootQuizScopeMode, title: String) -> some View {
        let isSelected = appState.quizActiveRootScopeMode == mode
        return Button {
            appState.switchRootQuizScopeMode(mode, now: currentNow)
        } label: {
            Text(title)
                .font(s.font(12, weight: isSelected ? .semibold : .medium))
                .monospacedDigit()
                .foregroundStyle(isSelected ? palette.accent : palette.inkMuted)
                .padding(.horizontal, s.pt(10))
                .padding(.vertical, s.pt(4))
                .background(
                    isSelected ? palette.bgSurface : Color.clear,
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    private func sideArrowButton(
        symbol: String,
        enabled: Bool,
        highlighted: Bool,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(s.icon(15, weight: .semibold))
                .foregroundStyle(highlighted ? palette.accent : (enabled ? palette.inkPrimary : palette.inkMuted.opacity(0.45)))
                .frame(width: s.pt(42), height: s.pt(42))
                .background(
                    Circle()
                        .fill(highlighted ? palette.accentSoft : palette.bgSurface)
                )
                .overlay(
                    Circle()
                        .stroke(highlighted ? palette.accent : palette.borderHairline, lineWidth: highlighted ? max(1, s.pt(1.4)) : 1)
                )
                .shadow(color: enabled ? palette.cardShadow : .clear, radius: s.pt(8), x: 0, y: s.pt(3))
        }
        .buttonStyle(.plain)
        .pointingHandHover()
        .disabled(!enabled)
        .opacity(enabled ? 1.0 : 0.45)
        .help(helpText)
    }

    private func revisionBanner(record: QuizAnswerRecord, priorOffset: Int) -> some View {
        let viewingNumber = priorOffset + appState.quizViewIndex + 1
        let activeNumber = priorOffset + appState.quizActiveIndex + 1

        return HStack(spacing: s.pt(12)) {
            Text("正在檢視／修正第 \(viewingNumber) 題（原評為「\(record.chosenRating.displayTitle)」）")
                .font(s.font(13, weight: .medium))
                .foregroundStyle(palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: s.pt(8))

            Button {
                appState.jumpToActiveQuizCard()
            } label: {
                Text("回到第 \(activeNumber) 題")
                    .font(s.font(12.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, s.pt(10))
                    .padding(.vertical, s.pt(5))
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                            .stroke(palette.accent.opacity(0.45), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .pointingHandHover()
        }
        .padding(.horizontal, s.pt(14))
        .padding(.vertical, s.pt(9))
        .frame(maxWidth: .infinity)
        .background(palette.hlLearningBg, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                .stroke(palette.hlLearningDot.opacity(0.45), lineWidth: 1)
        )
    }

    /// Unified front-vs-flipped status badge text across Daily Quiz, Tag Cram Quiz, and Root Quiz (#163).
    static func sourceBadgeText(
        card: QuizCardItem,
        isFlipped: Bool,
        isRootQuizMode: Bool,
        rootSurfaceForm: String? = nil,
        isTagCramMode: Bool = false,
        tagName: String? = nil,
        quizStage: QuizStage = .card,
        isEarlyPractice: Bool = false
    ) -> String {
        if isRootQuizMode {
            let surface = rootSurfaceForm ?? ""
            if card.isUncollectedInRootQuiz {
                return isFlipped
                    ? "未加入單字庫 · 純練習不進入演算法"
                    : "字根測驗 · 未加入單字庫（純練習）"
            }
            let fam = card.entry.familiarity ?? .unknown
            return isFlipped
                ? "主動單字 · \(fam.displayTitle)（直接進 FSRS，無冷卻期）"
                : "字根測驗 \(surface) · 已在單字庫（\(fam.displayTitle) · 直接進 FSRS）"
        }

        if isTagCramMode {
            let tagPrefix = tagName.map { "#\($0)" } ?? "標籤"
            switch card.entry.entryKind {
            case .cramStaged:
                return isFlipped
                    ? "考前暫存 · 不寫入 FSRS（可於首頁轉入長期複習）"
                    : "標籤刷題 \(tagPrefix) · 考前暫存（不寫入 FSRS）"
            case .active:
                let fam = card.entry.familiarity ?? .unknown
                return isFlipped
                    ? "主動單字 · \(fam.displayTitle)（\(tagPrefix) 標籤刷題 · 同步進 FSRS）"
                    : "標籤刷題 \(tagPrefix) · 主動單字（\(fam.displayTitle) · 同步進 FSRS）"
            case .posFamily:
                let src = card.entry.extendedSourceLemma.map { " · 來自 \($0)" } ?? ""
                return isFlipped
                    ? "其他詞性\(src) · 標籤刷題（不寫入 FSRS）"
                    : "標籤刷題 \(tagPrefix) · 其他詞性\(src)"
            case .related:
                let src = card.entry.extendedSourceLemma.map { " · 來自 \($0)" } ?? ""
                return isFlipped
                    ? "關聯字\(src) · 標籤刷題（不寫入 FSRS）"
                    : "標籤刷題 \(tagPrefix) · 關聯字\(src)"
            case .properNoun:
                return "專有名詞"
            case .ignored:
                return "已忽略"
            }
        }

        if card.isAnchor {
            let fam = card.entry.familiarity ?? .mastered
            return isFlipped
                ? "主動單字 · \(fam.displayTitle)（熟詞緩衝 · 答會不改 FSRS）"
                : "錯題收尾 · 熟詞穿插緩衝"
        }
        if quizStage == .wrapup {
            let fam = card.entry.familiarity ?? .unknown
            return isFlipped
                ? "主動單字 · \(fam.displayTitle)（錯題重考 · 寫入 FSRS）"
                : "錯題收尾 · 重考前面答不會的單字"
        }

        switch card.entry.entryKind {
        case .posFamily:
            let src = card.entry.extendedSourceLemma.map { " · 來自 \($0)" } ?? ""
            return isFlipped
                ? "其他詞性\(src) · 評分後轉為主動單字進 FSRS"
                : "每日複習 · 其他詞性\(src)（評分後轉主動）"
        case .related:
            let src = card.entry.extendedSourceLemma.map { " · 來自 \($0)" } ?? ""
            return isFlipped
                ? "關聯字\(src) · 評分後轉為主動單字進 FSRS"
                : "每日複習 · 關聯字\(src)（評分後轉主動）"
        case .active:
            let fam = card.entry.familiarity ?? .unknown
            let earlyTag = isEarlyPractice ? " · 提前複習" : ""
            if isFlipped {
                return "主動單字 · \(fam.displayTitle)（直接進 FSRS\(earlyTag)）"
            }
            return isEarlyPractice
                ? "提前複習 · 主動單字（\(fam.displayTitle)）"
                : "每日複習 · 主動單字（\(fam.displayTitle)）"
        case .cramStaged:
            return isFlipped
                ? "考前暫存 · 評分後轉為主動單字進 FSRS"
                : "每日複習 · 考前暫存（評分後轉主動）"
        case .properNoun:
            return "專有名詞"
        case .ignored:
            return "已忽略"
        }
    }

    private func sourceBadge(for card: QuizCardItem) -> some View {
        let dotColor: Color = {
            if appState.isRootQuizMode && card.isUncollectedInRootQuiz {
                return palette.inkMuted.opacity(0.65)
            }
            if card.isAnchor {
                return palette.hlMasteredDot
            }
            if appState.quizStage == .wrapup {
                return palette.hlUnknownDot
            }
            return palette.vocabStatusDotColor(
                entryKind: card.entry.entryKind,
                familiarity: card.entry.familiarity
            )
        }()

        let label = Self.sourceBadgeText(
            card: card,
            isFlipped: appState.quizFlipped,
            isRootQuizMode: appState.isRootQuizMode,
            rootSurfaceForm: appState.quizActiveRootSurfaceForm,
            isTagCramMode: appState.isTagCramMode,
            tagName: appState.quizActiveTagName,
            quizStage: appState.quizStage,
            isEarlyPractice: appState.quizIsEarlyPractice
        )

        return HStack(spacing: s.pt(6)) {
            Circle()
                .fill(dotColor)
                .frame(width: s.pt(7.5), height: s.pt(7.5))
            Text(label)
                .font(s.font(13))
                .foregroundStyle(palette.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .glossaTextSelection(hitSlop: EdgeInsets(top: 3, leading: 5, bottom: 3, trailing: 5))
        }
    }

    private func hintSection(card: QuizCardItem) -> some View {
        let showToggle = Self.showsHintToggleButton(isFlipped: appState.quizFlipped)
        let showExpandedControls = appState.quizShowHint && card.hintSentence != nil

        return Group {
            if showToggle || appState.quizShowHint {
                VStack(spacing: s.pt(12)) {
                    if showToggle || showExpandedControls {
                        HStack(spacing: s.pt(8)) {
                            if showToggle {
                                Button {
                                    appState.toggleQuizHint()
                                } label: {
                                    Text(appState.quizShowHint ? "隱藏例句" : "顯示例句")
                                        .font(s.font(13.5, weight: .medium))
                                        .foregroundStyle(palette.inkSecondary)
                                        .padding(.horizontal, s.pt(14))
                                        .padding(.vertical, s.pt(7))
                                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                                                .stroke(palette.borderHairline, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                            }

                            if showExpandedControls, let hint = card.hintSentence {
                                Button {
                                    if let req = appState.toggleQuizHintTranslation() {
                                        hintTranslationRequest = req
                                    }
                                } label: {
                                    Text(appState.quizShowHintTranslation ? "隱藏翻譯" : "翻譯例句")
                                        .font(s.font(13.5, weight: .medium))
                                        .foregroundStyle(appState.quizShowHintTranslation ? palette.accent : palette.inkSecondary)
                                        .padding(.horizontal, s.pt(14))
                                        .padding(.vertical, s.pt(7))
                                        .background(
                                            appState.quizShowHintTranslation ? palette.accentSoft : palette.bgSurfaceSoft,
                                            in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                                                .stroke(appState.quizShowHintTranslation ? palette.accent.opacity(0.45) : palette.borderHairline, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)

                                Button {
                                    appState.toggleSpeak(hint.sentence)
                                } label: {
                                    Text("朗讀例句")
                                        .font(s.font(13.5, weight: .medium))
                                        .foregroundStyle(palette.inkSecondary)
                                        .padding(.horizontal, s.pt(14))
                                        .padding(.vertical, s.pt(7))
                                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                                                .stroke(palette.borderHairline, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, s.pt(22))
                    }

                    if appState.quizShowHint {
                        if let hint = card.hintSentence {
                            VStack(alignment: .leading, spacing: s.pt(8)) {
                                Text(
                                    ExampleHighlightRenderer.englishAttributedString(
                                        hint.sentence,
                                        lemma: card.lemma,
                                        surfaceForms: hint.matchedSurfaceForms + [card.displayWord],
                                        inflections: card.dictionaryEntry?.inflections.map(\.form) ?? [],
                                        resolveLemma: { appState.service.resolveLemma(for: $0).lemma },
                                        font: s.customFont("Georgia", size: 17),
                                        highlightFont: s.customFont("Georgia", size: 17).weight(.semibold),
                                        baseColor: palette.inkPrimary,
                                        palette: palette
                                    )
                                )
                                .lineSpacing(s.pt(5))
                                .fixedSize(horizontal: false, vertical: true)
                                .glossaTextSelection()

                                if appState.quizShowHintTranslation {
                                    hintTranslationContent(card: card)
                                }

                                Text(hint.sourceLabel)
                                    .font(s.font(12))
                                    .foregroundStyle(palette.inkMuted)
                                    .glossaTextSelection()
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, s.pt(16))
                            .padding(.vertical, s.pt(14))
                            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                                    .stroke(palette.borderHairline, lineWidth: 1)
                            )
                        } else {
                            Text("此詞目前尚無出處文章原句或詞典例句。")
                                .font(s.font(13))
                                .foregroundStyle(palette.inkMuted)
                                .padding(.top, s.pt(4))
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func hintTranslationContent(card: QuizCardItem) -> some View {
        if appState.quizHintTranslationLoading {
            HStack(spacing: s.pt(6)) {
                ProgressView()
                    .controlSize(.mini)
                Text("正在翻譯例句…")
                    .font(s.font(13))
                    .foregroundStyle(palette.inkMuted)
            }
        } else if let error = appState.quizHintTranslationError, !error.isEmpty {
            Text(error)
                .font(s.font(12.5))
                .foregroundStyle(palette.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            let mode: ExampleRenderMode = appState.quizFlipped ? .highlighted : .clozeBlank
            let zhText: String? = {
                if appState.quizFlipped {
                    return appState.quizHintFullTranslation ?? appState.quizHintClozeTranslation
                }
                if let full = appState.quizHintFullTranslation {
                    let literalHits = ExampleHighlightHelper.matchChineseTargetRanges(
                        in: full,
                        definitions: card.definitions,
                        zhBrief: card.dictionaryEntry?.zhBrief ?? ""
                    )
                    if !literalHits.isEmpty {
                        return full
                    }
                }
                return appState.quizHintClozeTranslation ?? appState.quizHintFullTranslation
            }()

            if let zhText, !zhText.isEmpty {
                Text(
                    ExampleHighlightRenderer.chineseAttributedString(
                        zhText,
                        definitions: card.definitions,
                        zhBrief: card.dictionaryEntry?.zhBrief ?? "",
                        mode: mode,
                        font: s.font(14.5),
                        highlightFont: s.font(14.5, weight: .semibold),
                        baseColor: palette.inkSecondary,
                        palette: palette
                    )
                )
                .lineSpacing(s.pt(4))
                .fixedSize(horizontal: false, vertical: true)
                .glossaTextSelection()
            }
        }
    }

    private func backAnswerSection(card: QuizCardItem) -> some View {
        VStack(alignment: .leading, spacing: s.pt(14)) {
            Divider()
                .overlay(palette.borderHairline)
                .padding(.top, s.pt(20))

            if !card.definitions.isEmpty {
                CollapsibleDefinitionsView(
                    definitions: card.definitions,
                    source: card.dictionaryEntry?.source ?? .offlineReference,
                    showEnglishDefinitions: appState.preferences.showEnglishDefinitions,
                    zhFontSize: 16,
                    zhFontWeight: .medium,
                    rowSpacing: 8,
                    palette: palette
                )
            } else if let brief = card.dictionaryEntry?.zhBrief, !brief.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                    if let pos = card.dictionaryEntry?.primaryPos, !pos.isEmpty {
                        Text(pos)
                            .font(s.font(12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, s.pt(6))
                            .padding(.vertical, s.pt(2))
                            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(4)))
                            .glossaTextSelection(hitSlop: EdgeInsets(top: 3, leading: 5, bottom: 3, trailing: 5))
                    }
                    Text(brief)
                        .font(s.font(16, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .glossaTextSelection()
                }
            } else {
                Text("離線詞典尚無此詞釋義。")
                    .font(s.font(14))
                    .foregroundStyle(palette.inkMuted)
            }

            if let breakdown = card.wordRootBreakdown {
                quizBackRootBreakdownBlock(
                    breakdown: breakdown,
                    masteredAnchors: card.masteredRootAnchors
                )
            }

            if !appState.quizShowHint, let hint = card.hintSentence, hint.isFromArticle {
                VStack(alignment: .leading, spacing: s.pt(4)) {
                    Text(
                        ExampleHighlightRenderer.englishAttributedString(
                            hint.sentence,
                            lemma: card.lemma,
                            surfaceForms: hint.matchedSurfaceForms + [card.displayWord],
                            inflections: card.dictionaryEntry?.inflections.map(\.form) ?? [],
                            resolveLemma: { appState.service.resolveLemma(for: $0).lemma },
                            font: s.customFont("Georgia", size: 15.5),
                            highlightFont: s.customFont("Georgia", size: 15.5).weight(.semibold),
                            baseColor: palette.inkPrimary,
                            palette: palette
                        )
                    )
                    .lineSpacing(s.pt(4))
                    .fixedSize(horizontal: false, vertical: true)
                    .glossaTextSelection()
                    Text(hint.sourceLabel)
                        .font(s.font(12))
                        .foregroundStyle(palette.inkMuted)
                        .glossaTextSelection()
                }
                .padding(.horizontal, s.pt(13))
                .padding(.vertical, s.pt(10))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
            }

            let backExamples = Self.visibleBackExamples(card: card, isHintVisible: appState.quizShowHint)
            if !backExamples.isEmpty {
                VStack(alignment: .leading, spacing: s.pt(8)) {
                    ForEach(Array(backExamples.enumerated()), id: \.offset) { _, example in
                        VStack(alignment: .leading, spacing: s.pt(2)) {
                            Text(
                                ExampleHighlightRenderer.englishAttributedString(
                                    example.en,
                                    lemma: card.lemma,
                                    surfaceForms: [card.displayWord],
                                    inflections: card.dictionaryEntry?.inflections.map(\.form) ?? [],
                                    resolveLemma: { appState.service.resolveLemma(for: $0).lemma },
                                    font: s.customFont("Georgia", size: 15),
                                    highlightFont: s.customFont("Georgia", size: 15).weight(.semibold),
                                    baseColor: palette.inkSecondary,
                                    palette: palette
                                )
                            )
                            .fixedSize(horizontal: false, vertical: true)
                            .glossaTextSelection()
                            if !example.zh.isEmpty {
                                Text(
                                    ExampleHighlightRenderer.chineseAttributedString(
                                        example.zh,
                                        definitions: card.definitions,
                                        zhBrief: card.dictionaryEntry?.zhBrief ?? "",
                                        mode: .highlighted,
                                        font: s.font(13.5),
                                        highlightFont: s.font(13.5, weight: .semibold),
                                        baseColor: palette.inkMuted,
                                        palette: palette
                                    )
                                )
                                .fixedSize(horizontal: false, vertical: true)
                                .glossaTextSelection()
                            }
                        }
                    }
                }
                .padding(.top, s.pt(4))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Back-of-Card Word-Root Breakdown & Mastered Anchors (#140)

    // @elyx .scratch/phase6-2-root-library-quiz/root-quiz-complete-flow.elyx#quizCardBackCollected
    private func quizBackRootBreakdownBlock(
        breakdown: WordRootBreakdown,
        masteredAnchors: [SavedRootCognateItem]
    ) -> some View {
        VStack(alignment: .leading, spacing: s.pt(8)) {
            WrappingFlowLayout(horizontalSpacing: s.pt(6), verticalSpacing: s.pt(5)) {
                Text("字根拆解")
                    .font(s.font(12, weight: .bold))
                    .foregroundStyle(palette.rootInk)

                if breakdown.isFreeRoot {
                    Text("本身即字根 · \(breakdown.primaryAllomorphSurfaceForm) \(breakdown.primaryRoot.coreMeaningZh)")
                        .font(s.font(12, weight: .semibold))
                        .foregroundStyle(palette.rootInk)
                        .padding(.horizontal, s.pt(8))
                        .padding(.vertical, s.pt(2))
                        .background(palette.rootBg, in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                                .stroke(palette.rootBorder, lineWidth: 1)
                        )
                        .glossaTextSelection(hitSlop: EdgeInsets(top: 3, leading: 5, bottom: 3, trailing: 5))
                } else {
                    ForEach(Array(breakdown.segments.enumerated()), id: \.offset) { idx, seg in
                        if idx > 0 {
                            Text("+")
                                .font(s.font(12))
                                .foregroundStyle(palette.inkMuted)
                        }
                        let isRoot = (seg.kind == .root)
                        Text("\(seg.surface) \(seg.meaningZh)")
                            .font(s.font(12, weight: isRoot ? .bold : .regular))
                            .foregroundStyle(isRoot ? palette.rootInk : palette.affixInk)
                            .padding(.horizontal, s.pt(7))
                            .padding(.vertical, s.pt(2))
                            .background(
                                isRoot ? palette.rootBg : palette.affixBg,
                                in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                                    .stroke(isRoot ? palette.rootBorder : palette.affixBorder, lineWidth: 1)
                            )
                            .glossaTextSelection(hitSlop: EdgeInsets(top: 3, leading: 5, bottom: 3, trailing: 5))
                    }
                }

                if !breakdown.bridgeZh.isEmpty {
                    Text(breakdown.bridgeZh)
                        .font(s.font(12))
                        .foregroundStyle(palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .glossaTextSelection()
                }
            }

            if !masteredAnchors.isEmpty {
                WrappingFlowLayout(horizontalSpacing: s.pt(6), verticalSpacing: s.pt(5)) {
                    Text("已掌握的同字根錨點：")
                        .font(s.font(12, weight: .semibold))
                        .foregroundStyle(palette.hlMasteredInk)
                        .padding(.vertical, s.pt(2))

                    ForEach(masteredAnchors) { anchor in
                        HStack(spacing: s.pt(5)) {
                            Circle()
                                .fill(palette.hlMasteredDot)
                                .frame(width: s.pt(6), height: s.pt(6))
                            Text(anchor.zhBrief.isEmpty ? anchor.displayForm : "\(anchor.displayForm)（\(anchor.zhBrief)）")
                                .font(s.font(12, weight: .medium))
                                .foregroundStyle(palette.inkPrimary)
                                .lineLimit(1)
                                .glossaTextSelection(hitSlop: EdgeInsets(top: 3, leading: 5, bottom: 3, trailing: 5))
                        }
                        .padding(.horizontal, s.pt(8))
                        .padding(.vertical, s.pt(3))
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                .stroke(palette.borderHairline, lineWidth: 1)
                        )
                    }
                }
            }
        }
        .padding(.horizontal, s.pt(13))
        .padding(.vertical, s.pt(10))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func ratingButtonRow(for card: QuizCardItem) -> some View {
        let prevChoice = appState.isRevisingQuizCard ? appState.currentQuizCardHistory?.chosenRating : nil

        switch appState.activeFlashcardQuizMode {
        case .root(_, let surfaceForm):
            let againSub = appState.service.previewRootQuizIntervalLabel(for: card, rating: .again, now: currentNow)
            let goodSub = appState.service.previewRootQuizIntervalLabel(for: card, rating: .good, now: currentNow)

            if card.isUncollectedInRootQuiz {
                VStack(spacing: s.pt(12)) {
                    HStack(spacing: s.pt(12)) {
                        rateButton(
                            title: "不會（純練習）",
                            subtitle: againSub,
                            accentColor: palette.inkPrimary,
                            tintBackground: palette.bgSurfaceSoft,
                            isPrevChoice: prevChoice == .again
                        ) {
                            _ = appState.rateCurrentQuizCard(.again, now: currentNow)
                        }

                        rateButton(
                            title: "會（純練習）",
                            subtitle: goodSub,
                            accentColor: palette.inkPrimary,
                            tintBackground: palette.bgSurfaceSoft,
                            isPrevChoice: prevChoice == .good
                        ) {
                            _ = appState.rateCurrentQuizCard(.good, now: currentNow)
                        }
                    }

                    if appState.quizFlipped {
                        uncollectedQuickCollectBox(surfaceForm: surfaceForm)
                    }
                }
            } else {
                standardTwoKeyRatingRow(againSubtitle: againSub, goodSubtitle: goodSub, prevChoice: prevChoice)
            }

        case .tagCram:
            standardTwoKeyRatingRow(
                againSubtitle: appState.service.previewTagCramIntervalLabel(for: card, rating: .again),
                goodSubtitle: appState.service.previewTagCramIntervalLabel(for: card, rating: .good),
                prevChoice: prevChoice
            )

        case .dailyWrapup, .dailyEarlyPractice, .daily:
            if card.usesThreeKeyInitialRating {
                HStack(spacing: s.pt(10)) {
                    rateButton(
                        title: "不會",
                        subtitle: appState.service.previewExtendedIntervalLabel(for: .unknown),
                        accentColor: palette.hlUnknownInk,
                        borderColor: palette.hlUnknownDot,
                        tintBackground: palette.hlUnknownBg,
                        isPrevChoice: prevChoice == .again
                    ) {
                        _ = appState.rateCurrentExtendedQuizCard(.unknown, now: currentNow)
                    }

                    rateButton(
                        title: "不熟",
                        subtitle: appState.service.previewExtendedIntervalLabel(for: .learning),
                        accentColor: palette.hlLearningInk,
                        borderColor: palette.hlLearningDot,
                        tintBackground: palette.hlLearningBg,
                        isPrevChoice: prevChoice == .extendedLearning
                    ) {
                        _ = appState.rateCurrentExtendedQuizCard(.learning, now: currentNow)
                    }

                    rateButton(
                        title: "已掌握",
                        subtitle: appState.service.previewExtendedIntervalLabel(for: .mastered),
                        accentColor: palette.hlMasteredInk,
                        borderColor: palette.hlMasteredDot,
                        tintBackground: palette.hlMasteredBg,
                        isPrevChoice: prevChoice == .extendedMastered
                    ) {
                        _ = appState.rateCurrentExtendedQuizCard(.mastered, now: currentNow)
                    }
                }
            } else {
                let failedToday = appState.quizFailedTodayLemmas.contains(card.lemma)
                standardTwoKeyRatingRow(
                    againSubtitle: appState.service.previewQuizIntervalLabel(
                        for: card,
                        rating: .again,
                        failedToday: failedToday,
                        desiredRetention: appState.preferences.desiredRetention
                    ),
                    goodSubtitle: appState.service.previewQuizIntervalLabel(
                        for: card,
                        rating: .good,
                        failedToday: failedToday,
                        desiredRetention: appState.preferences.desiredRetention
                    ),
                    prevChoice: prevChoice
                )
            }
        }
    }

    private func standardTwoKeyRatingRow(
        againSubtitle: String,
        goodSubtitle: String,
        prevChoice: QuizRating?
    ) -> some View {
        HStack(spacing: s.pt(12)) {
            rateButton(
                title: "不會",
                subtitle: againSubtitle,
                accentColor: palette.hlUnknownInk,
                borderColor: palette.hlUnknownDot,
                tintBackground: palette.hlUnknownBg,
                isPrevChoice: prevChoice == .again
            ) {
                _ = appState.rateCurrentQuizCard(.again, now: currentNow)
            }

            rateButton(
                title: "會",
                subtitle: goodSubtitle,
                accentColor: palette.hlMasteredInk,
                borderColor: palette.hlMasteredDot,
                tintBackground: palette.hlMasteredBg,
                isPrevChoice: prevChoice == .good
            ) {
                _ = appState.rateCurrentQuizCard(.good, now: currentNow)
            }
        }
    }

    private func rateButton(
        title: String,
        subtitle: String,
        accentColor: Color,
        borderColor: Color? = nil,
        tintBackground: Color,
        isPrevChoice: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let strokeBase = borderColor ?? accentColor
        return Button(action: action) {
            VStack(spacing: s.pt(4)) {
                Text(title)
                    .font(s.font(15.5, weight: .semibold))
                    .foregroundStyle(accentColor)
                Text(subtitle)
                    .font(s.font(12))
                    .foregroundStyle(palette.inkMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, s.pt(8))
            .padding(.vertical, s.pt(12))
            .background(tintBackground.opacity(isPrevChoice ? 0.85 : 0.62), in: RoundedRectangle(cornerRadius: s.pt(11), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
                    .stroke(isPrevChoice ? strokeBase : strokeBase.opacity(0.35), lineWidth: isPrevChoice ? s.pt(2) : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    // MARK: - Uncollected 3-Level Quick Collect & Exit Confirm Modal (#139)

    // @elyx .scratch/phase6-2-root-library-quiz/root-quiz-complete-flow.elyx#quizCardBackUncollected
    private func uncollectedQuickCollectBox(surfaceForm: String) -> some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            Text("或順手加入單字庫並直接定級（點選即完成本題，首次出處記為「詞素庫 · \(surfaceForm)」）")
                .font(s.font(12, weight: .medium))
                .foregroundStyle(palette.rootInk)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: s.pt(10)) {
                rateButton(
                    title: "+ 不會",
                    subtitle: "本輪重考 · 明天到期",
                    accentColor: palette.hlUnknownInk,
                    borderColor: palette.hlUnknownDot,
                    tintBackground: palette.hlUnknownBg
                ) {
                    _ = appState.collectAndRateUncollectedRootQuizCard(.unknown, now: currentNow)
                }

                rateButton(
                    title: "+ 不熟",
                    subtitle: "1~3 天後到期",
                    accentColor: palette.hlLearningInk,
                    borderColor: palette.hlLearningDot,
                    tintBackground: palette.hlLearningBg
                ) {
                    _ = appState.collectAndRateUncollectedRootQuizCard(.learning, now: currentNow)
                }

                rateButton(
                    title: "+ 已掌握",
                    subtitle: "30 天後到期",
                    accentColor: palette.hlMasteredInk,
                    borderColor: palette.hlMasteredDot,
                    tintBackground: palette.hlMasteredBg
                ) {
                    _ = appState.collectAndRateUncollectedRootQuizCard(.mastered, now: currentNow)
                }
            }
        }
        .padding(s.pt(14))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.rootBg.opacity(0.45), in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                .stroke(palette.rootBorder, lineWidth: 1)
        )
    }

    // @elyx .scratch/phase6-2-root-library-quiz/root-quiz-complete-flow.elyx#quizExitConfirm
    private var quizExitConfirmModalOverlay: some View {
        let answered = appState.activeQuizOverallAnsweredCount
        let total = appState.activeQuizOverallTotalCount
        let remaining = appState.activeQuizRemainingCount
        let (expiresAt, isMidnightGrace) = QuizSessionExpiryPolicy.computeExpiry(exitedAt: currentNow)
        let nowClock = QuizSessionExpiryPolicy.formatClockHHmm(currentNow)
        let expiryClock = QuizSessionExpiryPolicy.formatClockHHmm(expiresAt)

        let titlePrefix: String = switch appState.activeFlashcardQuizMode {
        case .root: "字根測驗"
        case .tagCram(let tagName): "標籤刷題 #\(tagName) "
        case .dailyWrapup: "錯題收尾"
        case .dailyEarlyPractice: "提前複習"
        case .daily: "每日字卡測驗"
        }
        let titleText = "\(titlePrefix)尚未完成（已完成 \(answered) / \(total) 題）"

        let bodyText: String = switch appState.activeFlashcardQuizMode {
        case .tagCram:
            "確定要暫時離開嗎？已作答的 \(answered) 題會立刻寫入紀錄（主動單字同步進 FSRS），剩餘 \(remaining) 題將保留讓你稍後繼續刷題。"
        case .root, .dailyWrapup, .dailyEarlyPractice, .daily:
            "確定要暫時離開嗎？已作答的 \(answered) 題會立刻寫入 FSRS 排程，剩餘 \(remaining) 題將保留讓你稍後繼續作答。"
        }

        let modalCard = VStack(alignment: .leading, spacing: s.pt(16)) {
            Text(titleText)
                .font(s.font(17, weight: .bold))
                .foregroundStyle(palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Text(bodyText)
                .font(s.font(14))
                .foregroundStyle(palette.inkSecondary)
                .lineSpacing(s.pt(4))
                .fixedSize(horizontal: false, vertical: true)

            if isMidnightGrace {
                VStack(alignment: .leading, spacing: s.pt(5)) {
                    Text("跨午夜進度保護已啟用（目前 \(nowClock)）")
                        .font(s.font(13.5, weight: .bold))
                        .foregroundStyle(palette.hlLearningInk)

                    Text("因距離今日結束不足 1 小時，本次未完成進度已自動延長保留至 \(expiryClock)，不會在午夜立刻失效。")
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(s.pt(12))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.hlLearningBg.opacity(0.45), in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                        .stroke(palette.hlLearningDot.opacity(0.6), lineWidth: 1)
                )
            }

            HStack(spacing: s.pt(10)) {
                Spacer()

                QuizHomeSecondaryButton(title: "暫時退出並保留進度", palette: palette) {
                    _ = appState.confirmExitActiveQuizAndSaveProgress(now: currentNow)
                }

                QuizHomePrimaryButton(title: "繼續作答", palette: palette) {
                    appState.cancelExitActiveQuiz()
                }
            }
            .padding(.top, s.pt(4))
        }
        .padding(s.pt(26))
        .frame(maxWidth: s.pt(500), alignment: .leading)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(16), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(16), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.2), radius: s.pt(24), x: 0, y: s.pt(8))

        return ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture {
                    appState.cancelExitActiveQuiz()
                }

            ViewThatFits(in: .vertical) {
                modalCard
                ScrollView {
                    modalCard
                }
            }
            .padding(s.pt(24))
        }
    }

    // MARK: - Checkpoint & Done Stages (#37)

    private func quizCheckpointStage(availableSize: CGSize) -> some View {
        let isCompactWidth = availableSize.width < s.pt(700)
        let isCompactHeight = availableSize.height < s.pt(560)
        let outerVPad = isCompactHeight ? s.pt(16) : s.pt(32)
        let cardMinHeight = isCompactHeight
            ? min(s.pt(380), max(s.pt(260), availableSize.height - outerVPad * 2 - s.pt(80)))
            : s.pt(380)

        let nextPlan = appState.previewNextQuizRoundPlan()
        let freshCount = nextPlan.freshDueLemmas.count
        let carryCount = nextPlan.carryOverLemmas.count
        let totalWrongAccum = appState.quizAccumulatedWrongLemmas.count

        return VStack(spacing: s.pt(14)) {
            HStack(spacing: s.pt(10)) {
                SidebarToggleButton(appState: appState)

                Button {
                    appState.returnToQuizHome()
                } label: {
                    HStack(spacing: s.pt(5)) {
                        Image(systemName: "chevron.left")
                            .font(s.icon(12, weight: .semibold))
                        Text("返回測驗首頁")
                            .font(s.font(13.5, weight: .medium))
                    }
                    .foregroundStyle(palette.inkSecondary)
                }
                .buttonStyle(.plain)

                Spacer()

                Text("已完成第 \(appState.quizRoundNumber) 輪 · 本次累計 \(appState.quizTotalReviewed) 題")
                    .font(s.font(13.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
            }

            VStack(spacing: s.pt(18)) {
                Text("恭喜，完成 \(appState.quizRoundAnswered) 題了！\n還有力氣繼續嗎？")
                    .font(s.customFont("Georgia", size: 28).weight(.semibold))
                    .foregroundStyle(palette.inkPrimary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(s.pt(4))

                HStack(spacing: s.pt(20)) {
                    HStack(spacing: s.pt(6)) {
                        Circle().fill(palette.hlUnknownDot).frame(width: s.pt(8), height: s.pt(8))
                        Text("不會 \(appState.quizRoundAgainCount)")
                    }
                    HStack(spacing: s.pt(6)) {
                        Circle().fill(palette.hlMasteredDot).frame(width: s.pt(8), height: s.pt(8))
                        Text("會 \(appState.quizRoundGoodCount)")
                    }
                }
                .font(s.font(14.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(palette.inkSecondary)
                .padding(.horizontal, s.pt(18))
                .padding(.vertical, s.pt(11))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))

                Text(
                    nextPlan.totalCount > 0
                        ? "繼續下一輪會抽取下 \(freshCount) 個新到期單字\(carryCount > 0 ? "，並穿插 \(carryCount) 個上一輪「不會」的單字" : "")。"
                        : "目前已經沒有更多新到期單字可以續輪。"
                )
                .font(s.font(14))
                .foregroundStyle(palette.inkSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: s.pt(420))
                .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: s.pt(10)) {
                    if nextPlan.totalCount > 0 {
                        Button {
                            appState.continueNextQuizRound()
                        } label: {
                            Text("繼續下一輪（\(nextPlan.totalCount) 題）")
                                .font(s.font(15, weight: .semibold))
                                .foregroundStyle(palette.accentInk)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, s.pt(12))
                                .padding(.vertical, s.pt(12))
                                .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        appState.stopAndWrapupQuiz()
                    } label: {
                        Text(
                            totalWrongAccum > 0
                                ? "先到這邊，進入錯題收尾（重考 \(totalWrongAccum) 個不會單字）"
                                : "先到這邊，結束今天測驗"
                        )
                        .font(s.font(14.5, weight: .medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(palette.inkPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, s.pt(12))
                        .padding(.vertical, s.pt(11))
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: s.pt(360))
                .padding(.top, s.pt(4))
            }
            .padding(.horizontal, isCompactWidth ? s.pt(24) : s.pt(40))
            .padding(.vertical, isCompactHeight ? s.pt(28) : s.pt(44))
            .frame(maxWidth: .infinity, minHeight: cardMinHeight)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(18), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(18), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .shadow(color: palette.cardShadow, radius: s.pt(18), x: 0, y: s.pt(8))
        }
        .frame(maxWidth: s.pt(680))
    }

    private func quizDoneStage(availableSize: CGSize) -> some View {
        let isCompactWidth = availableSize.width < s.pt(700)
        let isCompactHeight = availableSize.height < s.pt(560)
        let outerVPad = isCompactHeight ? s.pt(16) : s.pt(32)
        let cardMinHeight = isCompactHeight
            ? min(s.pt(360), max(s.pt(240), availableSize.height - outerVPad * 2 - s.pt(40)))
            : s.pt(360)

        let hasMoreDue = appState.quizHomeSummary.nextRoundCount > 0
        let canReturnToRoot = appState.isRootQuizMode && appState.hasRootLibraryReturnEntry

        let (doneTitle, doneSubtitle, restartTitle): (String, String, String) = switch appState.activeFlashcardQuizMode {
        case .root(_, let rootSurface):
            (
                "\(rootSurface) 字根測驗完成！",
                "本次字根測驗共完成 \(appState.quizTotalReviewed) 次作答，已收錄詞條的排程已同步寫入 FSRS。",
                "再次測驗 \(rootSurface)"
            )
        case .tagCram(let tag):
            (
                "#\(tag) 刷題完成！",
                "本次標籤刷題共完成 \(appState.quizTotalReviewed) 次作答，所有答錯題目也已於本輪重考過關。",
                "再次測驗"
            )
        case .dailyWrapup, .dailyEarlyPractice, .daily:
            (
                "今天辛苦了！",
                "本次共完成 \(appState.quizTotalReviewed) 次複習（共 \(appState.quizRoundNumber) 輪），所有待鞏固的錯題也已收尾完成。",
                hasMoreDue ? "再次測驗（開新一輪）" : "再次測驗（提前複習）"
            )
        }

        return VStack(spacing: s.pt(14)) {
            HStack {
                SidebarToggleButton(appState: appState)
                Spacer()
            }

            VStack(spacing: s.pt(18)) {
                Text(doneTitle)
                    .font(s.customFont("Georgia", size: 30).weight(.semibold))
                    .foregroundStyle(palette.inkPrimary)
                    .multilineTextAlignment(.center)

                Text(doneSubtitle)
                    .font(s.font(15))
                    .foregroundStyle(palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: s.pt(440))
                    .fixedSize(horizontal: false, vertical: true)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: s.pt(10)) {
                        quizDoneActionButtons(canReturnToRoot: canReturnToRoot, restartTitle: restartTitle)
                    }
                    VStack(spacing: s.pt(10)) {
                        quizDoneActionButtons(canReturnToRoot: canReturnToRoot, restartTitle: restartTitle)
                    }
                }
                .padding(.top, s.pt(6))
            }
            .padding(.horizontal, isCompactWidth ? s.pt(24) : s.pt(40))
            .padding(.vertical, isCompactHeight ? s.pt(28) : s.pt(48))
            .frame(maxWidth: .infinity, minHeight: cardMinHeight)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(18), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(18), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .shadow(color: palette.cardShadow, radius: s.pt(18), x: 0, y: s.pt(8))
        }
        .frame(maxWidth: s.pt(680))
    }

    @ViewBuilder
    private func quizDoneActionButtons(canReturnToRoot: Bool, restartTitle: String) -> some View {
        if canReturnToRoot, let returnEntry = appState.activeCrossPageReturnEntry {
            Button {
                appState.returnToQuizHome(now: currentNow)
                _ = appState.popCrossPageReturn()
            } label: {
                Text(returnEntry.backButtonLabel)
                    .font(s.font(14.5, weight: .semibold))
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, s.pt(18))
                    .padding(.vertical, s.pt(10))
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
            }
            .buttonStyle(.plain)
            .fixedSize()
        }

        Button {
            appState.restartQuizFromDone(now: currentNow)
        } label: {
            Text(restartTitle)
                .font(s.font(14.5, weight: canReturnToRoot ? .medium : .semibold))
                .foregroundStyle(canReturnToRoot ? palette.inkPrimary : palette.accentInk)
                .padding(.horizontal, s.pt(18))
                .padding(.vertical, s.pt(10))
                .background(
                    canReturnToRoot ? palette.bgSurfaceSoft : palette.accent,
                    in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                )
                .overlay {
                    if canReturnToRoot {
                        RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                            .stroke(palette.borderStrong, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .fixedSize()

        Button {
            appState.clearCrossPageReturnStack()
            appState.returnToQuizHome(now: currentNow)
        } label: {
            Text("回到測驗首頁")
                .font(s.font(14.5, weight: .medium))
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, s.pt(16))
                .padding(.vertical, s.pt(10))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .fixedSize()

        if !canReturnToRoot {
            Button {
                appState.clearCrossPageReturnStack()
                appState.returnToQuizHome(now: currentNow)
                appState.destination = .articles
            } label: {
                Text("回到閱讀")
                    .font(s.font(14.5, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, s.pt(16))
                    .padding(.vertical, s.pt(10))
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                            .stroke(palette.borderStrong, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .fixedSize()
        }
    }

    // MARK: - Keyboard Monitor

    private func installKeyboardMonitor() {
        removeKeyboardMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard appState.destination == .quiz, !appState.isMorphemeQuizActive else { return event }
            let isEditing = isTextInputFirstResponder()
            let isExtended = !appState.isTagCramMode && (appState.currentQuizCard?.usesThreeKeyInitialRating ?? false)
            let action = QuizKeyboardRouter.route(
                keyCode: event.keyCode,
                charactersIgnoringModifiers: event.charactersIgnoringModifiers,
                modifiers: event.modifierFlags,
                stage: appState.quizStage,
                isFlipped: appState.quizFlipped,
                hasCurrentCard: appState.currentQuizCard != nil,
                isHintVisible: appState.quizShowHint,
                isExtendedCard: isExtended,
                canRewind: appState.canRewindQuizCard,
                canJumpToActive: appState.canJumpToActiveQuizCard,
                isEditingTextInput: isEditing,
                isExitModalPresented: appState.showQuizExitConfirmModal
            )

            switch action {
            case .revealAnswer:
                appState.revealQuizAnswer()
                return nil
            case .toggleHint:
                appState.toggleQuizHint()
                return nil
            case .toggleHintTranslation:
                if let req = appState.toggleQuizHintTranslation() {
                    hintTranslationRequest = req
                }
                return nil
            case .speakWord:
                if let card = appState.currentQuizCard {
                    appState.toggleSpeak(card.displayWord)
                }
                return nil
            case .goPreviousCard:
                appState.goToPreviousQuizCard()
                return nil
            case .jumpToActiveCard:
                appState.jumpToActiveQuizCard()
                return nil
            case .rateAgain:
                _ = appState.rateCurrentQuizCard(.again, now: currentNow)
                return nil
            case .rateGood:
                _ = appState.rateCurrentQuizCard(.good, now: currentNow)
                return nil
            case .rateThird:
                _ = appState.rateCurrentExtendedQuizCard(.mastered, now: currentNow)
                return nil
            case .requestExit:
                appState.requestExitActiveQuiz(now: currentNow)
                return nil
            case .dismissExitModal:
                appState.cancelExitActiveQuiz()
                return nil
            case .swallowWhileModalOpen:
                return nil
            case .passthrough:
                return event
            }
        }
    }

    private func removeKeyboardMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}

// MARK: - Quiz Home Reusable Controls (#54, Phase 7-5 Item 9 Option A)

// @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item09DisabledOptionA
struct QuizHomePrimaryButton: View {
    let title: String
    var isDisabled: Bool = false
    let palette: ThemePalette
    let action: () -> Void

    @Environment(\.interfaceScale) private var uiScale
    @State private var isHovered: Bool = false

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        let button = Button(action: action) {
            Text(title)
                .font(s.font(14, weight: .semibold))
                .foregroundStyle(isDisabled ? palette.inkMuted.opacity(0.65) : palette.accentInk)
                .lineLimit(1)
                .padding(.horizontal, s.pt(18))
                .padding(.vertical, s.pt(9))
                .background(
                    isDisabled
                        ? palette.bgSurfaceSoft
                        : (isHovered ? palette.accentHover : palette.accent),
                    in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                )
                .overlay {
                    if isDisabled {
                        RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)

        if isDisabled {
            button
        } else {
            button.pointingHandHover { isHovered = $0 }
        }
    }
}

private struct QuizHomeSecondaryButton: View {
    let title: String
    var isDisabled: Bool = false
    let palette: ThemePalette
    let action: () -> Void

    @Environment(\.interfaceScale) private var uiScale
    @State private var isHovered: Bool = false

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(s.font(13, weight: .semibold))
                .foregroundStyle(isHovered && !isDisabled ? palette.inkPrimary : palette.inkSecondary)
                .lineLimit(1)
                .padding(.horizontal, s.pt(14))
                .padding(.vertical, s.pt(8))
                .background(
                    (isHovered && !isDisabled ? palette.bgHover : palette.bgSurfaceSoft),
                    in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.42 : 1.0)
        .onHover { isHovered = $0 }
    }
}

private struct QuizHomeScopeToggle: View {
    let title: String
    let count: Int
    let dotColor: Color
    let isChecked: Bool
    let palette: ThemePalette
    let action: () -> Void

    @Environment(\.interfaceScale) private var uiScale
    @State private var isHovered: Bool = false

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: s.pt(7)) {
                ZStack {
                    RoundedRectangle(cornerRadius: s.pt(4), style: .continuous)
                        .fill(isChecked ? palette.accent : palette.bgSurface)
                        .frame(width: s.pt(15), height: s.pt(15))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(4), style: .continuous)
                                .stroke(isChecked ? palette.accent : palette.borderStrong, lineWidth: s.pt(1.5))
                        )

                    if isChecked {
                        Image(systemName: "checkmark")
                            .font(s.icon(9.5, weight: .bold))
                            .foregroundStyle(palette.accentInk)
                    }
                }

                Circle()
                    .fill(dotColor)
                    .frame(width: s.pt(7), height: s.pt(7))

                Text(title)
                    .font(s.font(13, weight: isChecked ? .medium : .regular))
                    .foregroundStyle(isChecked || isHovered ? palette.inkPrimary : palette.inkSecondary)

                Text("\(count)")
                    .font(s.font(12.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
