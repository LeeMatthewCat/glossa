import AppKit
import SwiftUI
import ReadingCore

// MARK: - Testable Keyboard Router for Flashcard Quiz (#36, #39, #41)

public enum QuizKeyboardAction: Equatable {
    case revealAnswer
    case toggleHint
    case toggleHintTranslation
    case goPreviousCard
    case jumpToActiveCard
    case rateAgain
    case rateGood
    case rateThird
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
        isEditingTextInput: Bool = false
    ) -> QuizKeyboardAction {
        guard (stage == .card || stage == .wrapup), hasCurrentCard, !isEditingTextInput else {
            return .passthrough
        }

        let relevantModifiers = modifiers.intersection([.command, .option, .control, .shift])
        guard relevantModifiers.isEmpty else {
            return .passthrough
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

    public static func isTextInputResponder(_ responder: NSResponder?) -> Bool {
        guard let responder else { return false }
        return responder is NSTextView || responder is NSTextField
    }
}

// MARK: - Flashcard Quiz View (#36)

public struct QuizView: View {
    @Bindable var appState: AppState
    @State private var keyMonitor: Any? = nil
    @State private var hintTranslationRequest: OfflineBatchTranslationRequest? = nil

    public init(appState: AppState) {
        self.appState = appState
    }

    private var palette: ThemePalette { appState.palette }

    public var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack {
                    switch appState.quizStage {
                    case .home:
                        quizHomeStage
                    case .card, .wrapup:
                        if let card = appState.currentQuizCard {
                            quizCardStage(card: card)
                        } else {
                            quizHomeStage
                        }
                    case .checkpoint:
                        quizCheckpointStage
                    case .done:
                        quizDoneStage
                    }
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 32)
                .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .center)
            }
        }
        .background(palette.bgCanvas)
        .onAppear {
            appState.refreshQuizSummary()
            installKeyboardMonitor()
            if let pendingTag = appState.pendingStartTagCramName {
                appState.pendingStartTagCramName = nil
                appState.startTagCramQuiz(tagName: pendingTag)
            }
        }
        .onChange(of: appState.pendingStartTagCramName) { _, pendingTag in
            guard let pendingTag else { return }
            appState.pendingStartTagCramName = nil
            appState.startTagCramQuiz(tagName: pendingTag)
        }
        .onDisappear {
            removeKeyboardMonitor()
            appState.stopSpeaking()
        }
        .offlineBatchTranslationTask(request: $hintTranslationRequest) { req, result in
            appState.applyQuizHintTranslationCompletion(request: req, result: result)
        }
    }

    // MARK: - Home Screen ("每日複習" + "標籤刷題")

    private var quizHomeStage: some View {
        VStack(spacing: 22) {
            quizHomeCard

            if !appState.vocabTags.isEmpty {
                tagCramDeckSection
            }
        }
        .frame(maxWidth: 460)
    }

    private var tagCramDeckSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("標籤刷題")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                Text("考前高頻抽考該標籤的全部詞條；考前暫存不寫入 FSRS，既有主動單字每日至多升級一次。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                ForEach(appState.vocabTags) { tag in
                    tagCramRow(tag)
                }
            }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 22)
        .frame(maxWidth: 460, alignment: .leading)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(color: palette.cardShadow, radius: 14, x: 0, y: 6)
    }

    private func tagCramRow(_ tag: VocabTagSummary) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("#\(tag.name)")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    Text("共 \(tag.entryCount) 詞")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkSecondary)

                    if tag.cramCount > 0 {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(palette.hlCramDot)
                                .frame(width: 6.5, height: 6.5)
                            Text("考前暫存 \(tag.cramCount) 詞")
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(palette.inkMuted)
                        }

                        if tag.isHandedOff() {
                            Text("· 已交棒長期複習")
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.inkMuted)
                        }
                    }
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 7) {
                if tag.cramCount > 0 && !tag.isHandedOff() {
                    Button {
                        appState.handOffTagToLongTermReview(tagName: tag.name)
                    } label: {
                        Text("轉入長期複習")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(palette.borderStrong, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("立即將此標籤的考前暫存詞條交棒至每日複習池（每次至多帶入 2 題）")
                }

                Button {
                    appState.startTagCramQuiz(tagName: tag.name)
                } label: {
                    Text("開始刷題")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(palette.accent.opacity(0.28), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private var quizHomeCard: some View {
        let summary = appState.quizHomeSummary
        return VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                Text("開始測驗吧！")
                    .font(.custom("Georgia", size: 30).weight(.semibold))
                    .foregroundStyle(palette.inkPrimary)

                Text("包含以下非主動加入的嗎？")
                    .font(.system(size: 15))
                    .foregroundStyle(palette.inkSecondary)
            }

            VStack(spacing: 11) {
                scopeOptionRow(
                    title: "包含其他詞性",
                    count: summary.posFamilyAvailableCount,
                    dotColor: palette.hlPosFamilyDot,
                    isChecked: appState.quizScope.includePosFamily
                ) {
                    appState.setQuizIncludePosFamily(!appState.quizScope.includePosFamily)
                }

                scopeOptionRow(
                    title: "關聯字",
                    count: summary.relatedAvailableCount,
                    dotColor: palette.hlRelatedDot,
                    isChecked: appState.quizScope.includeRelated
                ) {
                    appState.setQuizIncludeRelated(!appState.quizScope.includeRelated)
                }
            }

            VStack(spacing: 14) {
                Divider()
                    .overlay(palette.borderHairline)

                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(
                        summary.nextRoundCount > 0
                            ? "到期主動單字 \(summary.dueActiveCount) 題\(summary.handedOffCramCount > 0 ? "＋交棒暫存 \(summary.handedOffCramCount) 題" : "")（其他詞性與關聯字每輪最多混入 5 題）"
                            : "今日待複習已完成"
                    )
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 8)

                    Text(summary.nextRoundCount > 0 ? "本輪 \(summary.nextRoundCount) 題" : "0 題到期")
                        .font(.system(size: 13.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkPrimary)
                }

                if summary.nextRoundCount > 0 {
                    Button {
                        appState.startQuiz()
                    } label: {
                        Text("開始測驗")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.accentInk)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else {
                    VStack(spacing: 8) {
                        Button {
                            appState.startEarlyPracticeQuiz()
                        } label: {
                            Text("提前複習（從最近快到期的單字抽 20 題）")
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(summary.earlyPracticeAvailableCount > 0 ? palette.inkPrimary : palette.inkMuted)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(palette.borderStrong, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(summary.earlyPracticeAvailableCount == 0)

                        if summary.earlyPracticeAvailableCount == 0 {
                            Text("先在閱讀文章中點字加入單字庫，即可開始字卡測驗。")
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.inkMuted)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 36)
        .frame(maxWidth: 460)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(color: palette.cardShadow, radius: 18, x: 0, y: 8)
    }

    private func scopeOptionRow(
        title: String,
        count: Int,
        dotColor: Color,
        isChecked: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isChecked ? palette.accent : palette.inkMuted)

                Circle()
                    .fill(dotColor)
                    .frame(width: 8, height: 8)

                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)

                Spacer()

                Text("\(count) 詞待學")
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isChecked ? palette.accentSoft : palette.bgSurfaceSoft)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isChecked ? palette.accent : palette.borderHairline, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Flashcard Stage (Layout B: side arrows + revision banner, no keycaps)

    private func quizCardStage(card: QuizCardItem) -> some View {
        let progressText: String = {
            if let tagName = appState.quizActiveTagName {
                let currentNum = min(appState.quizViewIndex + 1, max(1, appState.quizRoundTotal))
                return "標籤刷題 #\(tagName) · \(currentNum) / \(appState.quizRoundTotal)"
            }
            if appState.quizStage == .wrapup {
                if appState.isRevisingQuizCard {
                    return "錯題收尾 · 檢視第 \(appState.quizViewIndex + 1) 題"
                }
                return "錯題收尾 · 剩餘 \(appState.quizQueue.count) 題"
            }
            let currentNum = min(appState.quizViewIndex + 1, max(1, appState.quizRoundTotal))
            return "第 \(appState.quizRoundNumber) 輪 · \(currentNum) / \(appState.quizRoundTotal)"
        }()

        return VStack(spacing: 14) {
            // Top bar
            HStack {
                Button {
                    appState.returnToQuizHome()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                        Text("返回測驗首頁")
                            .font(.system(size: 13.5, weight: .medium))
                    }
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                Text(progressText)
                    .font(.system(size: 13.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
            }
            .padding(.horizontal, 62)

            // Layout B: Left arrow + (Revision Banner + Centered Flashcard) + Right arrow
            HStack(alignment: .center, spacing: 18) {
                sideArrowButton(
                    symbol: "arrow.left",
                    enabled: appState.canRewindQuizCard,
                    highlighted: false,
                    helpText: "上一題（←）"
                ) {
                    appState.goToPreviousQuizCard()
                }

                VStack(spacing: 10) {
                    if appState.isRevisingQuizCard, let hist = appState.currentQuizCardHistory {
                        revisionBanner(record: hist)
                    }

                    // Centered flashcard surface
                    VStack(spacing: 0) {
                        // Micro-badge + monochrome system speaker button
                        HStack(spacing: 10) {
                            sourceBadge(for: card)
                            Spacer()
                            Button {
                                appState.toggleSpeak(card.displayWord)
                            } label: {
                                Image(systemName: appState.isSpeaking && appState.speakingText == card.displayWord ? "speaker.wave.3.fill" : "speaker.wave.2")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(palette.inkSecondary)
                                    .frame(width: 34, height: 34)
                                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("朗讀單字發音")
                        }

                        // Centered English headword + IPA
                        VStack(spacing: 8) {
                            Text(card.displayWord)
                                .font(.custom("Georgia", size: 42).weight(.semibold))
                                .foregroundStyle(palette.inkPrimary)
                                .multilineTextAlignment(.center)
                                .textSelection(.enabled)

                            if !card.ipa.isEmpty {
                                Text(card.ipa)
                                    .font(.system(size: 15))
                                    .foregroundStyle(palette.inkMuted)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 22)

                        // Hint actions & cloze/revealed example box (persists across Space reveal)
                        hintSection(card: card)

                        if appState.quizFlipped {
                            backAnswerSection(card: card)
                        }

                        Spacer(minLength: 24)

                        // Bottom action area: optional reveal + 2-key or 3-key rating row (no keycaps)
                        VStack(spacing: 10) {
                            if !appState.quizFlipped {
                                Button {
                                    appState.revealQuizAnswer()
                                } label: {
                                    Text("顯示答案")
                                        .font(.system(size: 14.5, weight: .medium))
                                        .foregroundStyle(palette.inkPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .stroke(palette.borderStrong, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                            }

                            ratingButtonRow(for: card)
                        }
                    }
                    .padding(.horizontal, 40)
                    .padding(.vertical, 34)
                    .frame(maxWidth: .infinity, minHeight: 400, alignment: .top)
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
                    .shadow(color: palette.cardShadow, radius: 18, x: 0, y: 8)
                }
                .frame(maxWidth: 680)

                sideArrowButton(
                    symbol: "arrow.right",
                    enabled: appState.canJumpToActiveQuizCard,
                    highlighted: appState.isRevisingQuizCard,
                    helpText: "回到第 \(appState.quizActiveIndex + 1) 題（→）"
                ) {
                    appState.jumpToActiveQuizCard()
                }
            }
        }
        .frame(maxWidth: 800)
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
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(highlighted ? palette.accent : (enabled ? palette.inkPrimary : palette.inkMuted.opacity(0.45)))
                .frame(width: 42, height: 42)
                .background(
                    Circle()
                        .fill(highlighted ? palette.accentSoft : palette.bgSurface)
                )
                .overlay(
                    Circle()
                        .stroke(highlighted ? palette.accent : palette.borderHairline, lineWidth: highlighted ? 1.4 : 1)
                )
                .shadow(color: enabled ? palette.cardShadow : .clear, radius: 8, x: 0, y: 3)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1.0 : 0.45)
        .help(helpText)
    }

    private func revisionBanner(record: QuizAnswerRecord) -> some View {
        HStack(spacing: 12) {
            Text("正在檢視／修正第 \(appState.quizViewIndex + 1) 題（原評為「\(record.chosenRating.displayTitle)」）")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.inkPrimary)

            Spacer(minLength: 8)

            Button {
                appState.jumpToActiveQuizCard()
            } label: {
                Text("回到第 \(appState.quizActiveIndex + 1) 題")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(palette.accent.opacity(0.45), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .background(palette.hlLearningBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.hlLearningDot.opacity(0.45), lineWidth: 1)
        )
    }

    private func sourceBadge(for card: QuizCardItem) -> some View {
        let (dotColor, label): (Color, String) = {
            if card.isAnchor {
                return (palette.hlMasteredDot, "錯題收尾 · 熟詞穿插緩衝")
            }
            if appState.quizStage == .wrapup {
                return (palette.hlUnknownDot, "錯題收尾 · 重考前面答不會的單字")
            }
            switch card.entry.entryKind {
            case .posFamily:
                let src = card.entry.extendedSourceLemma.map { " · 來自 \($0)" } ?? ""
                return (palette.hlPosFamilyDot, "其他詞性\(src)（評分後轉主動）")
            case .related:
                let src = card.entry.extendedSourceLemma.map { " · 來自 \($0)" } ?? ""
                return (palette.hlRelatedDot, "關聯字\(src)（評分後轉主動）")
            case .active:
                let fam = card.entry.familiarity ?? .unknown
                let color: Color = {
                    switch fam {
                    case .unknown: return palette.hlUnknownDot
                    case .learning: return palette.hlLearningDot
                    case .mastered: return palette.hlMasteredDot
                    }
                }()
                let earlyTag = appState.quizIsEarlyPractice ? " · 提前複習" : ""
                return (color, "主動單字 · \(fam.displayTitle)\(earlyTag)")
            case .cramStaged:
                return (
                    palette.hlCramDot,
                    appState.isTagCramMode
                        ? "考前暫存 · 標籤刷題（不寫入 FSRS）"
                        : "考前暫存（評分後轉主動）"
                )
            case .properNoun:
                return (palette.hlProperDot, "專有名詞")
            case .ignored:
                return (palette.inkMuted, "已忽略")
            }
        }()

        return HStack(spacing: 6) {
            Circle()
                .fill(dotColor)
                .frame(width: 7.5, height: 7.5)
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(palette.inkMuted)
        }
    }

    private func hintSection(card: QuizCardItem) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    appState.toggleQuizHint()
                } label: {
                    Text(appState.quizShowHint ? "隱藏例句" : "顯示例句")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.inkSecondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(palette.borderHairline, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)

                if appState.quizShowHint, let hint = card.hintSentence {
                    Button {
                        if let req = appState.toggleQuizHintTranslation() {
                            hintTranslationRequest = req
                        }
                    } label: {
                        Text(appState.quizShowHintTranslation ? "隱藏翻譯" : "翻譯例句")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(appState.quizShowHintTranslation ? palette.accent : palette.inkSecondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                appState.quizShowHintTranslation ? palette.accentSoft : palette.bgSurfaceSoft,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(appState.quizShowHintTranslation ? palette.accent.opacity(0.45) : palette.borderHairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        appState.toggleSpeak(hint.sentence)
                    } label: {
                        Text("朗讀例句")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(palette.borderHairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 22)

            if appState.quizShowHint {
                if let hint = card.hintSentence {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(
                            ExampleHighlightRenderer.englishAttributedString(
                                hint.sentence,
                                lemma: card.lemma,
                                surfaceForms: hint.matchedSurfaceForms + [card.displayWord],
                                inflections: card.dictionaryEntry?.inflections.map(\.form) ?? [],
                                resolveLemma: { appState.service.resolveLemma(for: $0).lemma },
                                font: .custom("Georgia", size: 17),
                                highlightFont: .custom("Georgia", size: 17).weight(.semibold),
                                baseColor: palette.inkPrimary,
                                palette: palette
                            )
                        )
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)

                        if appState.quizShowHintTranslation {
                            hintTranslationContent(card: card)
                        }

                        Text(hint.sourceLabel)
                            .font(.system(size: 12))
                            .foregroundStyle(palette.inkMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
                } else {
                    Text("此詞目前尚無出處文章原句或詞典例句。")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkMuted)
                        .padding(.top, 4)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func hintTranslationContent(card: QuizCardItem) -> some View {
        if appState.quizHintTranslationLoading {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                Text("正在翻譯例句…")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkMuted)
            }
        } else if let error = appState.quizHintTranslationError, !error.isEmpty {
            Text(error)
                .font(.system(size: 12.5))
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
                        font: .system(size: 14.5),
                        highlightFont: .system(size: 14.5, weight: .semibold),
                        baseColor: palette.inkSecondary,
                        palette: palette
                    )
                )
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func backAnswerSection(card: QuizCardItem) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider()
                .overlay(palette.borderHairline)
                .padding(.top, 20)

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
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let pos = card.dictionaryEntry?.primaryPos, !pos.isEmpty {
                        Text(pos)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 4))
                    }
                    Text(brief)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                }
            } else {
                Text("離線詞典尚無此詞釋義。")
                    .font(.system(size: 14))
                    .foregroundStyle(palette.inkMuted)
            }

            if !appState.quizShowHint, let hint = card.hintSentence, hint.isFromArticle {
                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        ExampleHighlightRenderer.englishAttributedString(
                            hint.sentence,
                            lemma: card.lemma,
                            surfaceForms: hint.matchedSurfaceForms + [card.displayWord],
                            inflections: card.dictionaryEntry?.inflections.map(\.form) ?? [],
                            resolveLemma: { appState.service.resolveLemma(for: $0).lemma },
                            font: .custom("Georgia", size: 15.5),
                            highlightFont: .custom("Georgia", size: 15.5).weight(.semibold),
                            baseColor: palette.inkPrimary,
                            palette: palette
                        )
                    )
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    Text(hint.sourceLabel)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.inkMuted)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            if !card.examples.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(card.examples.prefix(2).enumerated()), id: \.offset) { _, example in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(
                                ExampleHighlightRenderer.englishAttributedString(
                                    example.en,
                                    lemma: card.lemma,
                                    surfaceForms: [card.displayWord],
                                    inflections: card.dictionaryEntry?.inflections.map(\.form) ?? [],
                                    resolveLemma: { appState.service.resolveLemma(for: $0).lemma },
                                    font: .custom("Georgia", size: 15),
                                    highlightFont: .custom("Georgia", size: 15).weight(.semibold),
                                    baseColor: palette.inkSecondary,
                                    palette: palette
                                )
                            )
                            .fixedSize(horizontal: false, vertical: true)
                            if !example.zh.isEmpty {
                                Text(
                                    ExampleHighlightRenderer.chineseAttributedString(
                                        example.zh,
                                        definitions: card.definitions,
                                        zhBrief: card.dictionaryEntry?.zhBrief ?? "",
                                        mode: .highlighted,
                                        font: .system(size: 13.5),
                                        highlightFont: .system(size: 13.5, weight: .semibold),
                                        baseColor: palette.inkMuted,
                                        palette: palette
                                    )
                                )
                                .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func ratingButtonRow(for card: QuizCardItem) -> some View {
        let prevChoice = appState.isRevisingQuizCard ? appState.currentQuizCardHistory?.chosenRating : nil

        if !appState.isTagCramMode && card.usesThreeKeyInitialRating {
            HStack(spacing: 10) {
                rateButton(
                    title: "不會",
                    subtitle: appState.service.previewExtendedIntervalLabel(for: .unknown),
                    accentColor: palette.hlUnknownDot,
                    tintBackground: palette.hlUnknownBg,
                    isPrevChoice: prevChoice == .again
                ) {
                    _ = appState.rateCurrentExtendedQuizCard(.unknown)
                }

                rateButton(
                    title: "不熟",
                    subtitle: appState.service.previewExtendedIntervalLabel(for: .learning),
                    accentColor: palette.hlLearningDot,
                    tintBackground: palette.hlLearningBg,
                    isPrevChoice: prevChoice == .extendedLearning
                ) {
                    _ = appState.rateCurrentExtendedQuizCard(.learning)
                }

                rateButton(
                    title: "已掌握",
                    subtitle: appState.service.previewExtendedIntervalLabel(for: .mastered),
                    accentColor: palette.hlMasteredDot,
                    tintBackground: palette.hlMasteredDot.opacity(0.12),
                    isPrevChoice: prevChoice == .extendedMastered
                ) {
                    _ = appState.rateCurrentExtendedQuizCard(.mastered)
                }
            }
        } else if appState.isTagCramMode {
            let againSub = appState.service.previewTagCramIntervalLabel(for: card, rating: .again)
            let goodSub = appState.service.previewTagCramIntervalLabel(for: card, rating: .good)

            HStack(spacing: 12) {
                rateButton(
                    title: "不會",
                    subtitle: againSub,
                    accentColor: palette.hlUnknownDot,
                    tintBackground: palette.hlUnknownBg,
                    isPrevChoice: prevChoice == .again
                ) {
                    _ = appState.rateCurrentQuizCard(.again)
                }

                rateButton(
                    title: "會",
                    subtitle: goodSub,
                    accentColor: palette.hlMasteredDot,
                    tintBackground: palette.hlMasteredDot.opacity(0.12),
                    isPrevChoice: prevChoice == .good
                ) {
                    _ = appState.rateCurrentQuizCard(.good)
                }
            }
        } else {
            let failedToday = appState.quizFailedTodayLemmas.contains(card.lemma)
            let againSub = appState.service.previewQuizIntervalLabel(
                for: card,
                rating: .again,
                failedToday: failedToday,
                desiredRetention: appState.preferences.desiredRetention
            )
            let goodSub = appState.service.previewQuizIntervalLabel(
                for: card,
                rating: .good,
                failedToday: failedToday,
                desiredRetention: appState.preferences.desiredRetention
            )

            HStack(spacing: 12) {
                rateButton(
                    title: "不會",
                    subtitle: againSub,
                    accentColor: palette.hlUnknownDot,
                    tintBackground: palette.hlUnknownBg,
                    isPrevChoice: prevChoice == .again
                ) {
                    _ = appState.rateCurrentQuizCard(.again)
                }

                rateButton(
                    title: "會",
                    subtitle: goodSub,
                    accentColor: palette.hlMasteredDot,
                    tintBackground: palette.hlMasteredDot.opacity(0.12),
                    isPrevChoice: prevChoice == .good
                ) {
                    _ = appState.rateCurrentQuizCard(.good)
                }
            }
        }
    }

    private func rateButton(
        title: String,
        subtitle: String,
        accentColor: Color,
        tintBackground: Color,
        isPrevChoice: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(accentColor)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.inkMuted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(tintBackground.opacity(isPrevChoice ? 0.72 : 0.45), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(isPrevChoice ? accentColor : accentColor.opacity(0.35), lineWidth: isPrevChoice ? 2 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Checkpoint & Done Stages (#37)

    private var quizCheckpointStage: some View {
        let nextPlan = appState.previewNextQuizRoundPlan()
        let freshCount = nextPlan.freshDueLemmas.count
        let carryCount = nextPlan.carryOverLemmas.count
        let totalWrongAccum = appState.quizAccumulatedWrongLemmas.count

        return VStack(spacing: 14) {
            HStack {
                Button {
                    appState.returnToQuizHome()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                        Text("返回測驗首頁")
                            .font(.system(size: 13.5, weight: .medium))
                    }
                    .foregroundStyle(palette.inkSecondary)
                }
                .buttonStyle(.plain)

                Spacer()

                Text("已完成第 \(appState.quizRoundNumber) 輪 · 本次累計 \(appState.quizTotalReviewed) 題")
                    .font(.system(size: 13.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
            }

            VStack(spacing: 18) {
                Text("恭喜，完成 \(appState.quizRoundAnswered) 題了！\n還有力氣繼續嗎？")
                    .font(.custom("Georgia", size: 28).weight(.semibold))
                    .foregroundStyle(palette.inkPrimary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)

                HStack(spacing: 20) {
                    HStack(spacing: 6) {
                        Circle().fill(palette.hlUnknownDot).frame(width: 8, height: 8)
                        Text("不會 \(appState.quizRoundAgainCount)")
                    }
                    HStack(spacing: 6) {
                        Circle().fill(palette.hlMasteredDot).frame(width: 8, height: 8)
                        Text("會 \(appState.quizRoundGoodCount)")
                    }
                }
                .font(.system(size: 14.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(palette.inkSecondary)
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                Text(
                    nextPlan.totalCount > 0
                        ? "繼續下一輪會抽取下 \(freshCount) 個新到期單字\(carryCount > 0 ? "，並穿插 \(carryCount) 個上一輪「不會」的單字" : "")。"
                        : "目前已經沒有更多新到期單字可以續輪。"
                )
                .font(.system(size: 14))
                .foregroundStyle(palette.inkSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

                VStack(spacing: 10) {
                    if nextPlan.totalCount > 0 {
                        Button {
                            appState.continueNextQuizRound()
                        } label: {
                            Text("繼續下一輪（\(nextPlan.totalCount) 題）")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(palette.accentInk)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(palette.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: 360)
                .padding(.top, 4)
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 44)
            .frame(maxWidth: .infinity, minHeight: 380)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .shadow(color: palette.cardShadow, radius: 18, x: 0, y: 8)
        }
        .frame(maxWidth: 680)
    }

    private var quizDoneStage: some View {
        let hasMoreDue = appState.quizHomeSummary.nextRoundCount > 0
        let activeTag = appState.quizActiveTagName

        return VStack(spacing: 18) {
            Text(activeTag.map { "#\($0) 刷題完成！" } ?? "今天辛苦了！")
                .font(.custom("Georgia", size: 30).weight(.semibold))
                .foregroundStyle(palette.inkPrimary)

            Text(
                activeTag != nil
                    ? "本次標籤刷題共完成 \(appState.quizTotalReviewed) 次作答，所有答錯題目也已於本輪重考過關。"
                    : "本次共完成 \(appState.quizTotalReviewed) 次複習（共 \(appState.quizRoundNumber) 輪），所有待鞏固的錯題也已收尾完成。"
            )
                .font(.system(size: 15))
                .foregroundStyle(palette.inkSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)

            HStack(spacing: 10) {
                Button {
                    appState.restartQuizFromDone()
                } label: {
                    Text(
                        activeTag != nil
                            ? "再次測驗"
                            : (hasMoreDue ? "再次測驗（開新一輪）" : "再次測驗（提前複習）")
                    )
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    appState.returnToQuizHome()
                } label: {
                    Text("回到測驗首頁")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    appState.returnToQuizHome()
                    appState.destination = .articles
                } label: {
                    Text("回到閱讀")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 48)
        .frame(maxWidth: 680, minHeight: 360)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(color: palette.cardShadow, radius: 18, x: 0, y: 8)
    }

    // MARK: - Keyboard Monitor

    private func installKeyboardMonitor() {
        removeKeyboardMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard appState.destination == .quiz else { return event }
            let isEditing = QuizKeyboardRouter.isTextInputResponder(NSApp.keyWindow?.firstResponder)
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
                isEditingTextInput: isEditing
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
            case .goPreviousCard:
                appState.goToPreviousQuizCard()
                return nil
            case .jumpToActiveCard:
                appState.jumpToActiveQuizCard()
                return nil
            case .rateAgain:
                _ = appState.rateCurrentQuizCard(.again)
                return nil
            case .rateGood:
                _ = appState.rateCurrentQuizCard(.good)
                return nil
            case .rateThird:
                _ = appState.rateCurrentExtendedQuizCard(.mastered)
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
