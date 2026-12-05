import AppKit
import SwiftUI
import ReadingCore

// MARK: - Testable Keyboard Router for Flashcard Quiz (#36)

public enum QuizKeyboardAction: Equatable {
    case revealAnswer
    case toggleHint
    case rateAgain
    case rateGood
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

        // `1` -> Again (works both front and back)
        if keyCode == 18 || keyCode == 83 || lower == "1" {
            return .rateAgain
        }
        // `2` -> Good (works both front and back)
        if keyCode == 19 || keyCode == 84 || lower == "2" {
            return .rateGood
        }
        // `Space` -> Flip / reveal answer
        if keyCode == 49 || lower == " " {
            return isFlipped ? .passthrough : .revealAnswer
        }
        // `E` -> Toggle contextual sentence hint on front
        if keyCode == 14 || lower == "e" {
            return isFlipped ? .passthrough : .toggleHint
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
                        quizHomeCard
                    case .card, .wrapup:
                        if let card = appState.currentQuizCard {
                            quizCardStage(card: card)
                        } else {
                            quizHomeCard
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
        }
        .onDisappear {
            removeKeyboardMonitor()
            appState.stopSpeaking()
        }
    }

    // MARK: - Home Screen ("開始測驗吧！")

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
                            ? "到期主動單字 \(summary.dueActiveCount) 題（其他詞性與關聯字每輪最多混入 5 題）"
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

    // MARK: - Flashcard Stage

    private func quizCardStage(card: QuizCardItem) -> some View {
        let progressText: String = {
            if appState.quizStage == .wrapup {
                return "錯題收尾 · 剩餘 \(appState.quizQueue.count) 題"
            }
            let currentNum = min(appState.quizRoundAnswered + 1, max(1, appState.quizRoundTotal))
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
            .padding(.horizontal, 4)

            // Centered flashcard surface
            VStack(spacing: 0) {
                // Micro-badge + Speak button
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

                if !appState.quizFlipped {
                    frontHintSection(card: card)
                } else {
                    backAnswerSection(card: card)
                }

                Spacer(minLength: 24)

                // Bottom action area: optional Space reveal + 2-key rating row
                VStack(spacing: 10) {
                    if !appState.quizFlipped {
                        Button {
                            appState.revealQuizAnswer()
                        } label: {
                            HStack(spacing: 6) {
                                Text("顯示答案")
                                    .font(.system(size: 14.5, weight: .medium))
                                keyCap("Space")
                            }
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

    private func frontHintSection(card: QuizCardItem) -> some View {
        VStack(spacing: 12) {
            Button {
                appState.toggleQuizHint()
            } label: {
                HStack(spacing: 6) {
                    Text(appState.quizShowHint ? "隱藏例句提示" : "顯示例句")
                        .font(.system(size: 13.5, weight: .medium))
                    keyCap("E")
                }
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
            .padding(.top, 22)

            if appState.quizShowHint {
                if let hint = card.hintSentence {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(highlightedHintAttributedString(hint: hint, fallbackTerm: card.displayWord))
                            .font(.custom("Georgia", size: 17))
                            .foregroundStyle(palette.inkPrimary)
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)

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

            if let hint = card.hintSentence, hint.isFromArticle {
                VStack(alignment: .leading, spacing: 4) {
                    Text(highlightedHintAttributedString(hint: hint, fallbackTerm: card.displayWord))
                        .font(.custom("Georgia", size: 15.5))
                        .foregroundStyle(palette.inkPrimary)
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
                            Text(example.en)
                                .font(.custom("Georgia", size: 15))
                                .foregroundStyle(palette.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if !example.zh.isEmpty {
                                Text(example.zh)
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(palette.inkMuted)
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

    private func ratingButtonRow(for card: QuizCardItem) -> some View {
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

        return HStack(spacing: 12) {
            rateButton(
                keyLabel: "1",
                title: "不會",
                subtitle: againSub,
                accentColor: palette.hlUnknownDot,
                tintBackground: palette.hlUnknownBg
            ) {
                _ = appState.rateCurrentQuizCard(.again)
            }

            rateButton(
                keyLabel: "2",
                title: "會",
                subtitle: goodSub,
                accentColor: palette.hlMasteredDot,
                tintBackground: palette.hlMasteredDot.opacity(0.12)
            ) {
                _ = appState.rateCurrentQuizCard(.good)
            }
        }
    }

    private func rateButton(
        keyLabel: String,
        title: String,
        subtitle: String,
        accentColor: Color,
        tintBackground: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    keyCap(keyLabel)
                    Text(title)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(accentColor)
                }
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.inkMuted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(tintBackground.opacity(0.45), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(accentColor.opacity(0.35), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func keyCap(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(palette.inkSecondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(palette.borderStrong, lineWidth: 1)
            )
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

        return VStack(spacing: 18) {
            Text("今天辛苦了！")
                .font(.custom("Georgia", size: 30).weight(.semibold))
                .foregroundStyle(palette.inkPrimary)

            Text("本次共完成 \(appState.quizTotalReviewed) 次複習（共 \(appState.quizRoundNumber) 輪），所有待鞏固的錯題也已收尾完成。")
                .font(.system(size: 15))
                .foregroundStyle(palette.inkSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)

            HStack(spacing: 10) {
                Button {
                    appState.restartQuizFromDone()
                } label: {
                    Text(hasMoreDue ? "再次測驗（開新一輪）" : "再次測驗（提前複習）")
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

    // MARK: - Helpers

    private func highlightedHintAttributedString(hint: QuizHintSentence, fallbackTerm: String) -> AttributedString {
        var attributed = AttributedString(hint.sentence)
        let terms = hint.matchedSurfaceForms.isEmpty ? [fallbackTerm] : hint.matchedSurfaceForms
        for term in terms where !term.isEmpty {
            var searchStart = hint.sentence.startIndex
            while searchStart < hint.sentence.endIndex,
                  let range = hint.sentence.range(
                      of: term,
                      options: [.caseInsensitive],
                      range: searchStart..<hint.sentence.endIndex
                  ) {
                if let attrLower = AttributedString.Index(range.lowerBound, within: attributed),
                   let attrUpper = AttributedString.Index(range.upperBound, within: attributed) {
                    attributed[attrLower..<attrUpper].backgroundColor = palette.accentSoft
                    attributed[attrLower..<attrUpper].font = .custom("Georgia", size: 17).weight(.semibold)
                }
                searchStart = range.upperBound
            }
        }
        return attributed
    }

    // MARK: - Keyboard Monitor

    private func installKeyboardMonitor() {
        removeKeyboardMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard appState.destination == .quiz else { return event }
            let isEditing = QuizKeyboardRouter.isTextInputResponder(NSApp.keyWindow?.firstResponder)
            let action = QuizKeyboardRouter.route(
                keyCode: event.keyCode,
                charactersIgnoringModifiers: event.charactersIgnoringModifiers,
                modifiers: event.modifierFlags,
                stage: appState.quizStage,
                isFlipped: appState.quizFlipped,
                hasCurrentCard: appState.currentQuizCard != nil,
                isEditingTextInput: isEditing
            )

            switch action {
            case .revealAnswer:
                appState.revealQuizAnswer()
                return nil
            case .toggleHint:
                appState.toggleQuizHint()
                return nil
            case .rateAgain:
                _ = appState.rateCurrentQuizCard(.again)
                return nil
            case .rateGood:
                _ = appState.rateCurrentQuizCard(.good)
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
