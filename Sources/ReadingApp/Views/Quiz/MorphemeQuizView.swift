import AppKit
import SwiftUI
import ReadingCore

// MARK: - Testable Keyboard Router for Morpheme Quiz (Phase 6-3.5, #148)

public enum MorphemeQuizKeyAction: Equatable, Sendable {
    case selectOption(Int)
    case nextQuestion
    case requestExit
    case passthrough
}

public enum MorphemeQuizKeyboardRouter {
    public static func route(
        keyCode: UInt16,
        charactersIgnoringModifiers: String?,
        modifiers: NSEvent.ModifierFlags,
        stage: MorphemeQuizStage,
        isTextInputFocused: Bool
    ) -> MorphemeQuizKeyAction {
        guard !isTextInputFocused else {
            return .passthrough
        }

        let relevantModifiers = modifiers.intersection([.command, .option, .control, .shift])
        guard relevantModifiers.isEmpty else {
            return .passthrough
        }

        let lower = charactersIgnoringModifiers?.lowercased() ?? ""

        switch stage {
        case .question:
            if keyCode == 53 {
                return .requestExit
            }
            if keyCode == 18 || keyCode == 83 || lower == "1" {
                return .selectOption(0)
            }
            if keyCode == 19 || keyCode == 84 || lower == "2" {
                return .selectOption(1)
            }
            if keyCode == 20 || keyCode == 85 || lower == "3" {
                return .selectOption(2)
            }
            if keyCode == 21 || keyCode == 86 || lower == "4" {
                return .selectOption(3)
            }
            return .passthrough

        case .feedback:
            if keyCode == 53 {
                return .requestExit
            }
            if keyCode == 36 || keyCode == 76 || lower == "\r" || lower == "\n" {
                return .nextQuestion
            }
            return .passthrough

        case .summary, .inactive:
            return .passthrough
        }
    }
}

// MARK: - Distraction-Free 680px Morpheme Quiz View (Phase 6-3.5, ADR-0013, #148)

public struct MorphemeQuizView: View {
    @Bindable var appState: AppState
    private let fixedReferenceDate: Date?
    @State private var keyMonitor: Any? = nil
    @Environment(\.interfaceScale) private var uiScale

    public init(appState: AppState, referenceDate: Date? = nil) {
        self.appState = appState
        self.fixedReferenceDate = referenceDate
    }

    private var palette: ThemePalette { appState.palette }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }
    private var currentNow: Date { fixedReferenceDate ?? Date() }

    public var body: some View {
        GeometryReader { geo in
            let isCompactHeight = geo.size.height < s.pt(580)
            let isCompactWidth = geo.size.width < s.pt(680)
            let outerHPad = isCompactWidth ? s.pt(20) : s.pt(36)
            let outerVPad = isCompactHeight ? s.pt(16) : s.pt(32)

            ScrollView {
                VStack(spacing: s.pt(isCompactHeight ? 12 : 16)) {
                    topHeader

                    switch appState.morphemeQuizStage {
                    case .question:
                        if let question = appState.currentMorphemeQuizQuestion {
                            questionStageContent(question: question, availableSize: geo.size)
                        }
                    case .feedback:
                        if let question = appState.currentMorphemeQuizQuestion,
                           let result = appState.morphemeQuizLastAnswerResult {
                            feedbackStageContent(question: question, result: result, availableSize: geo.size)
                        }
                    case .summary:
                        summaryStageContent(availableSize: geo.size)
                    case .inactive:
                        EmptyView()
                    }
                }
                .frame(maxWidth: s.pt(680))
                .padding(.horizontal, outerHPad)
                .padding(.vertical, outerVPad)
                .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .center)
            }
        }
        .background(palette.bgCanvas)
        .overlay {
            if appState.showMorphemeQuizExitConfirmModal {
                exitConfirmModalOverlay
            }
        }
        .onAppear {
            installKeyboardMonitor()
        }
        .onDisappear {
            removeKeyboardMonitor()
        }
    }

    // MARK: - Top Header (680pt, No Progress Bar)

    private var topHeader: some View {
        let progressText: String = {
            if appState.morphemeQuizStage == .summary {
                let total = appState.morphemeQuizOverallTotalCount
                return "詞素測驗 · \(total) / \(total)"
            }
            return "詞素測驗 · \(appState.morphemeQuizDisplayQuestionNumber) / \(appState.morphemeQuizOverallTotalCount)"
        }()

        return HStack(alignment: .center, spacing: s.pt(12)) {
            Button {
                if appState.morphemeQuizStage == .summary {
                    appState.finishMorphemeQuizAndReturn(now: currentNow)
                } else {
                    appState.requestExitMorphemeQuiz()
                }
            } label: {
                Text(appState.morphemeQuizBackButtonLabel)
                    .font(s.font(13.5, weight: .bold))
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.horizontal, s.pt(4))
                    .padding(.vertical, s.pt(5))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandHover()

            Spacer(minLength: s.pt(12))

            HStack(spacing: s.pt(12)) {
                Text(appState.morphemeQuizModePillText)
                    .font(s.font(11.5))
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.horizontal, s.pt(10))
                    .padding(.vertical, s.pt(4))
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )

                Text(progressText)
                    .font(s.font(13))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
            }
        }
        .frame(maxWidth: s.pt(680))
    }

    // MARK: - Question Stage (#morphemeQuizQuestion)

    // @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#morphemeQuizQuestion
    private func questionStageContent(question: MorphemeQuizQuestion, availableSize: CGSize) -> some View {
        let isCompactHeight = availableSize.height < s.pt(580)
        let outerVPad = isCompactHeight ? s.pt(16) : s.pt(32)
        let stemMinHeight = isCompactHeight
            ? min(s.pt(270), max(s.pt(160), availableSize.height - outerVPad * 2 - s.pt(270)))
            : s.pt(270)
        let optionBaseMinHeight: CGFloat = isCompactHeight ? 60 : 82

        return VStack(spacing: s.pt(isCompactHeight ? 12 : 16)) {
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: s.pt(12)) {
                    HStack(spacing: s.pt(6)) {
                        Circle()
                            .fill(kindDotColor(for: question.kind))
                            .frame(width: s.pt(8), height: s.pt(8))
                        Text("\(question.kind.labelZh) · 獨立詞素 FSRS")
                            .font(s.font(13))
                            .foregroundStyle(palette.inkMuted)
                    }

                    Spacer(minLength: s.pt(12))

                    Text("鍵盤 1–4 作答")
                        .font(s.font(12))
                        .foregroundStyle(palette.inkMuted)
                }

                Spacer(minLength: s.pt(isCompactHeight ? 10 : 16))

                Text(question.stem)
                    .font(s.customFont("Georgia", size: 42).weight(.bold))
                    .foregroundStyle(palette.inkPrimary)
                    .multilineTextAlignment(.center)
                    .glossaTextSelection(hitSlop: EdgeInsets(top: 8, leading: 12, bottom: 6, trailing: 12))

                Spacer(minLength: s.pt(isCompactHeight ? 10 : 16))

                Text(question.promptLineZh)
                    .font(s.font(13.5))
                    .foregroundStyle(palette.inkMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .glossaTextSelection()
            }
            .padding(.horizontal, s.pt(38))
            .padding(.vertical, s.pt(isCompactHeight ? 20 : 28))
            .frame(maxWidth: .infinity, minHeight: stemMinHeight)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(18), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(18), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .shadow(
                color: palette.cardShadow,
                radius: s.pt(palette.colorScheme == .dark ? 8 : 4),
                x: 0,
                y: s.pt(2)
            )

            VStack(spacing: s.pt(isCompactHeight ? 10 : 12)) {
                optionRow(question: question, indices: [0, 1], baseMinHeight: optionBaseMinHeight)
                optionRow(question: question, indices: [2, 3], baseMinHeight: optionBaseMinHeight)
            }
            .frame(maxWidth: s.pt(680))
        }
    }

    private func optionRow(
        question: MorphemeQuizQuestion,
        indices: [Int],
        baseMinHeight: CGFloat
    ) -> some View {
        HStack(spacing: s.pt(12)) {
            ForEach(indices, id: \.self) { index in
                if question.options.indices.contains(index) {
                    MorphemeQuizQuestionOptionButton(
                        number: index + 1,
                        text: question.options[index].text,
                        palette: palette,
                        baseMinHeight: baseMinHeight
                    ) {
                        _ = appState.answerCurrentMorphemeQuizQuestion(optionIndex: index, now: currentNow)
                    }
                }
            }
        }
    }

    // MARK: - Feedback Stage (#morphemeQuizFeedback)

    // @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#morphemeQuizFeedback
    private func feedbackStageContent(
        question: MorphemeQuizQuestion,
        result: MorphemeQuizAnswerResult,
        availableSize: CGSize
    ) -> some View {
        let isCompactHeight = availableSize.height < s.pt(580)
        let originSuffix = question.originDisplayZh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? ""
            : " · \(question.originDisplayZh)"

        return VStack(spacing: s.pt(isCompactHeight ? 12 : 16)) {
            // Collapsed question stem card (minHeight 164, no promptLine)
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: s.pt(12)) {
                    HStack(spacing: s.pt(6)) {
                        Circle()
                            .fill(result.isCorrect ? palette.hlMasteredDot : palette.hlUnknownDot)
                            .frame(width: s.pt(8), height: s.pt(8))
                        Text("\(question.kind.labelZh)\(originSuffix)")
                            .font(s.font(13))
                            .foregroundStyle(palette.inkMuted)
                            .glossaTextSelection()
                    }

                    Spacer(minLength: s.pt(12))

                    Text(result.isCorrect ? "答對" : "答錯")
                        .font(s.font(12.5, weight: .bold))
                        .foregroundStyle(result.isCorrect ? palette.hlMasteredInk : palette.hlUnknownInk)
                }

                Spacer(minLength: s.pt(isCompactHeight ? 8 : 12))

                Text(question.stem)
                    .font(s.customFont("Georgia", size: 38).weight(.bold))
                    .foregroundStyle(palette.inkPrimary)
                    .multilineTextAlignment(.center)
                    .glossaTextSelection(hitSlop: EdgeInsets(top: 8, leading: 12, bottom: 6, trailing: 12))

                Spacer(minLength: s.pt(isCompactHeight ? 8 : 12))
            }
            .padding(.horizontal, s.pt(34))
            .padding(.vertical, s.pt(isCompactHeight ? 16 : 22))
            .frame(maxWidth: .infinity, minHeight: s.pt(isCompactHeight ? 130 : 164))
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(18), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(18), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .shadow(
                color: palette.cardShadow,
                radius: s.pt(palette.colorScheme == .dark ? 8 : 4),
                x: 0,
                y: s.pt(2)
            )

            // Collapsed 2x2 options grid (gap 10, minHeight 68)
            VStack(spacing: s.pt(10)) {
                feedbackOptionRow(question: question, result: result, indices: [0, 1], isCompactHeight: isCompactHeight)
                feedbackOptionRow(question: question, result: result, indices: [2, 3], isCompactHeight: isCompactHeight)
            }
            .frame(maxWidth: s.pt(680))

            // Explanation feedback panel (inline · separated, no chips)
            feedbackExplanationPanel(question: question)

            // Bottom action row
            HStack(alignment: .center, spacing: s.pt(12)) {
                Text(result.fsrsSummaryZh)
                    .font(s.font(13))
                    .foregroundStyle(result.isCorrect ? palette.hlMasteredInk : palette.hlUnknownInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .glossaTextSelection(hitSlop: EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 4))

                Spacer(minLength: s.pt(12))

                Button {
                    appState.advanceMorphemeQuizQuestion()
                } label: {
                    Text(appState.isLastMorphemeQuizQuestion ? "查看結果（Enter） →" : "下一題（Enter） →")
                        .font(s.font(13.5, weight: .bold))
                        .lineLimit(1)
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, s.pt(22))
                        .padding(.vertical, s.pt(10))
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }
            .frame(maxWidth: s.pt(680))
        }
    }

    private func feedbackOptionRow(
        question: MorphemeQuizQuestion,
        result: MorphemeQuizAnswerResult,
        indices: [Int],
        isCompactHeight: Bool
    ) -> some View {
        HStack(spacing: s.pt(10)) {
            ForEach(indices, id: \.self) { index in
                if question.options.indices.contains(index) {
                    feedbackOptionCell(
                        number: index + 1,
                        text: question.options[index].text,
                        isCorrectOption: index == question.correctIndex,
                        isWrongSelection: !result.isCorrect && index == result.selectedIndex,
                        answeredCorrectly: result.isCorrect,
                        isCompactHeight: isCompactHeight
                    )
                }
            }
        }
    }

    private func feedbackOptionCell(
        number: Int,
        text: String,
        isCorrectOption: Bool,
        isWrongSelection: Bool,
        answeredCorrectly: Bool,
        isCompactHeight: Bool
    ) -> some View {
        let backgroundColor: Color = {
            if isCorrectOption { return palette.hlMasteredBg }
            if isWrongSelection { return palette.hlUnknownBg }
            return palette.bgSurfaceSoft
        }()
        let borderColor: Color = {
            if isCorrectOption { return palette.hlMasteredDot }
            if isWrongSelection { return palette.hlUnknownDot }
            return palette.borderHairline
        }()
        let textColor: Color = {
            if isCorrectOption { return palette.hlMasteredInk }
            if isWrongSelection { return palette.hlUnknownInk }
            return palette.inkMuted
        }()
        let isHighlighted = isCorrectOption || isWrongSelection
        let trailingMark: String? = {
            if isCorrectOption { return answeredCorrectly ? "答對" : "正解" }
            if isWrongSelection { return "誤選" }
            return nil
        }()

        return HStack(alignment: .center, spacing: s.pt(12)) {
            HStack(alignment: .center, spacing: s.pt(12)) {
                Text("\(number)")
                    .font(s.font(13, weight: isHighlighted ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(textColor)

                Text(text)
                    .font(s.font(14, weight: isHighlighted ? .bold : .regular))
                    .foregroundStyle(textColor)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .glossaTextSelection()
            }

            Spacer(minLength: s.pt(8))

            if let trailingMark {
                Text(trailingMark)
                    .font(s.font(12.5, weight: .bold))
                    .foregroundStyle(textColor)
                    .fixedSize()
            }
        }
        .padding(.horizontal, s.pt(18))
        .padding(.vertical, s.pt(isCompactHeight ? 10 : 12))
        .frame(maxWidth: .infinity, minHeight: s.pt(isCompactHeight ? 54 : 68), alignment: .leading)
        .background(backgroundColor, in: RoundedRectangle(cornerRadius: s.pt(11), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
                .stroke(borderColor, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func feedbackExplanationPanel(question: MorphemeQuizQuestion) -> some View {
        let fullMeanings = question.fullMeaningsLineZh
        let hasFullMeanings = !fullMeanings.isEmpty
        let hasVariant = !question.variantLineZh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasExample = !question.exampleSummaryZh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        if hasFullMeanings || hasVariant || hasExample {
            VStack(alignment: .leading, spacing: s.pt(10)) {
                if hasFullMeanings {
                    Text(fullMeanings)
                        .font(s.font(13.5, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .glossaTextSelection()
                }

                if hasVariant {
                    Text(question.variantLineZh)
                        .font(s.font(13.5, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .glossaTextSelection()
                }

                if hasExample {
                    Text(question.exampleSummaryZh)
                        .font(s.font(13))
                        .foregroundStyle(palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .glossaTextSelection()
                }
            }
            .padding(.horizontal, s.pt(20))
            .padding(.vertical, s.pt(16))
            .frame(maxWidth: s.pt(680), alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
        }
    }

    // MARK: - Summary Stage

    private func summaryStageContent(availableSize: CGSize) -> some View {
        let isCompactHeight = availableSize.height < s.pt(580)
        let isCompactWidth = availableSize.width < s.pt(680)
        let outerVPad = isCompactHeight ? s.pt(16) : s.pt(32)
        let cardMinHeight = isCompactHeight
            ? min(s.pt(340), max(s.pt(240), availableSize.height - outerVPad * 2 - s.pt(90)))
            : s.pt(340)

        let answered = appState.morphemeQuizOverallAnsweredCount
        let correct = appState.morphemeQuizOverallCorrectCount
        let wrong = max(0, answered - correct)
        let accuracy = appState.morphemeQuizAccuracyPercent
        let returnTitle = appState.morphemeQuizLaunchedFromLibrary ? "返回詞素庫" : "返回測驗首頁"

        return VStack(spacing: s.pt(20)) {
            Text("詞素測驗完成！")
                .font(s.customFont("Georgia", size: 30).weight(.bold))
                .foregroundStyle(palette.inkPrimary)

            HStack(spacing: s.pt(20)) {
                Text("答對率 \(accuracy)%")
                    .font(s.font(15, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkPrimary)

                HStack(spacing: s.pt(6)) {
                    Circle().fill(palette.hlMasteredDot).frame(width: s.pt(8), height: s.pt(8))
                    Text("答對 \(correct)")
                }

                HStack(spacing: s.pt(6)) {
                    Circle().fill(palette.hlUnknownDot).frame(width: s.pt(8), height: s.pt(8))
                    Text("答錯 \(wrong)")
                }

                Text("共 \(answered) 題")
            }
            .font(s.font(14, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(palette.inkSecondary)
            .padding(.horizontal, s.pt(20))
            .padding(.vertical, s.pt(12))
            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))

            Text("本輪作答已即時更新獨立詞素 FSRS 排程，與單字庫及左側測驗紅點完全隔離。")
                .font(s.font(14))
                .foregroundStyle(palette.inkSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: s.pt(460))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: s.pt(12)) {
                Button {
                    _ = appState.startMorphemeQuiz(
                        mode: .highFreqNew,
                        scope: appState.morphemeQuizScope,
                        launchedFromMorphemeLibrary: appState.morphemeQuizLaunchedFromLibrary,
                        now: currentNow
                    )
                } label: {
                    Text("再抽考 10 題")
                        .font(s.font(13.5, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, s.pt(18))
                        .padding(.vertical, s.pt(10))
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .pointingHandHover()

                Button {
                    appState.finishMorphemeQuizAndReturn(now: currentNow)
                } label: {
                    Text(returnTitle)
                        .font(s.font(13.5, weight: .bold))
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, s.pt(22))
                        .padding(.vertical, s.pt(10))
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }
            .padding(.top, s.pt(4))
        }
        .padding(.horizontal, isCompactWidth ? s.pt(24) : s.pt(40))
        .padding(.vertical, isCompactHeight ? s.pt(28) : s.pt(48))
        .frame(maxWidth: s.pt(680), minHeight: cardMinHeight)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(18), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(18), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(
            color: palette.cardShadow,
            radius: s.pt(palette.colorScheme == .dark ? 12 : 8),
            x: 0,
            y: s.pt(4)
        )
    }

    // MARK: - Unfinished Exit Confirmation Modal (#morphemeQuizExitConfirm)

    // @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#morphemeQuizExitConfirm
    private var exitConfirmModalOverlay: some View {
        let answered = appState.morphemeQuizOverallAnsweredCount
        let total = appState.morphemeQuizOverallTotalCount
        let remaining = appState.morphemeQuizRemainingCount

        let modalCard = VStack(alignment: .leading, spacing: s.pt(16)) {
            Text("詞素測驗尚未完成（已完成 \(answered) / \(total) 題）")
                .font(s.font(18, weight: .bold))
                .foregroundStyle(palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Text("確定要暫時離開嗎？已作答的 \(answered) 題會立即寫入獨立詞素 FSRS 排程，剩餘 \(remaining) 題將保留於今日進度中供稍後接續。")
                .font(s.font(13.5))
                .foregroundStyle(palette.inkSecondary)
                .lineSpacing(s.pt(4))
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: s.pt(4)) {
                Text("跨午夜 +1 小時保護規則")
                    .font(s.font(13, weight: .bold))
                    .foregroundStyle(palette.hlLearningInk)

                Text("若退出時距今日結束不足 1 小時，未完成進度自動延長保留 1 小時，不會在午夜清空。")
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, s.pt(14))
            .padding(.vertical, s.pt(12))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.hlLearningBg, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                    .stroke(palette.hlLearningDot, lineWidth: 1)
            )

            HStack(spacing: s.pt(12)) {
                Spacer()

                Button {
                    _ = appState.confirmExitMorphemeQuiz(now: currentNow)
                } label: {
                    Text("暫時退出並保留進度")
                        .font(s.font(13))
                        .foregroundStyle(palette.inkSecondary)
                        .padding(.horizontal, s.pt(16))
                        .padding(.vertical, s.pt(9))
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                                .stroke(palette.borderHairline, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .pointingHandHover()

                Button {
                    appState.cancelExitMorphemeQuiz()
                } label: {
                    Text("繼續作答")
                        .font(s.font(13.5, weight: .bold))
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, s.pt(20))
                        .padding(.vertical, s.pt(9))
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }
        }
        .padding(.horizontal, s.pt(32))
        .padding(.vertical, s.pt(28))
        .frame(maxWidth: s.pt(520), alignment: .leading)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(16), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(16), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.22), radius: s.pt(24), x: 0, y: s.pt(8))

        return ZStack {
            Color.black.opacity(0.38)
                .ignoresSafeArea()
                .onTapGesture {
                    appState.cancelExitMorphemeQuiz()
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

    // MARK: - Helpers & Keyboard Monitor

    private func kindDotColor(for kind: MorphemeKind) -> Color {
        switch kind {
        case .root: return palette.rootInk
        case .prefix: return palette.affixInk
        case .suffix: return palette.variantInk
        }
    }

    private func installKeyboardMonitor() {
        removeKeyboardMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard appState.destination == .quiz, appState.isMorphemeQuizActive else {
                return event
            }

            if appState.showMorphemeQuizExitConfirmModal {
                if event.keyCode == 53 {
                    appState.cancelExitMorphemeQuiz()
                    return nil
                }
                return event
            }

            let action = MorphemeQuizKeyboardRouter.route(
                keyCode: event.keyCode,
                charactersIgnoringModifiers: event.charactersIgnoringModifiers,
                modifiers: event.modifierFlags,
                stage: appState.morphemeQuizStage,
                isTextInputFocused: isTextInputFirstResponder()
            )

            switch action {
            case .selectOption(let idx):
                _ = appState.answerCurrentMorphemeQuizQuestion(optionIndex: idx, now: currentNow)
                return nil
            case .nextQuestion:
                appState.advanceMorphemeQuizQuestion()
                return nil
            case .requestExit:
                appState.requestExitMorphemeQuiz()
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

// MARK: - Interactive Question Option Button

private struct MorphemeQuizQuestionOptionButton: View {
    let number: Int
    let text: String
    let palette: ThemePalette
    var baseMinHeight: CGFloat = 82
    let action: () -> Void

    @Environment(\.interfaceScale) private var uiScale
    @State private var isHovered: Bool = false

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: s.pt(14)) {
                Text("\(number)")
                    .font(s.font(13, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(isHovered ? palette.accent : palette.inkMuted)

                Text(text)
                    .font(s.font(14.5))
                    .foregroundStyle(palette.inkPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, s.pt(20))
            .padding(.vertical, s.pt(baseMinHeight < 70 ? 12 : 16))
            .frame(maxWidth: .infinity, minHeight: s.pt(baseMinHeight), alignment: .leading)
            .background(
                isHovered ? palette.bgSurfaceSoft : palette.bgSurface,
                in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                    .stroke(isHovered ? palette.borderStrong : palette.borderHairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandHover { isHovered = $0 }
    }
}
