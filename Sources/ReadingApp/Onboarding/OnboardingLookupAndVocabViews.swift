import ReadingCore
import SwiftUI

// MARK: - Mechanical Keycap Badge

/// 導覽快捷鍵機械鍵帽標籤（支援 `T`、`R`、`↓`、`1`、`2`、`3`、`←`、`→` 與選填說明文字）。
public struct OnboardingKeycapBadge: View {
    public let label: String
    public var caption: String?
    public var isHighlighted: Bool
    public let palette: ThemePalette

    public init(
        label: String,
        caption: String? = nil,
        isHighlighted: Bool = false,
        palette: ThemePalette
    ) {
        self.label = label
        self.caption = caption
        self.isHighlighted = isHighlighted
        self.palette = palette
    }

    public var body: some View {
        if let caption, !caption.isEmpty {
            HStack(spacing: 6) {
                keycapPill
                Text(caption)
                    .font(.system(size: 12, weight: isHighlighted ? .semibold : .medium))
                    .foregroundStyle(isHighlighted ? palette.accent : palette.inkSecondary)
                    .lineLimit(1)
            }
        } else {
            keycapPill
        }
    }

    private var keycapPill: some View {
        Text(label)
            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
            .foregroundStyle(isHighlighted ? palette.accent : palette.inkPrimary)
            .padding(.horizontal, label.count > 1 ? 6.5 : 6)
            .frame(minWidth: 22, minHeight: 21)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(palette.bgSurface)
                    if isHighlighted {
                        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                            .fill(palette.accentSoft.opacity(0.62))
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .stroke(
                        isHighlighted ? palette.accent.opacity(0.78) : palette.borderStrong,
                        lineWidth: 1
                    )
            )
            .background(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(isHighlighted ? palette.accent.opacity(0.38) : palette.borderStrong)
                    .offset(y: 1.8)
            )
            .shadow(
                color: isHighlighted ? palette.accent.opacity(0.16) : palette.cardShadow,
                radius: isHighlighted ? 4 : 1.5,
                x: 0,
                y: 1
            )
    }
}

// MARK: - Inline Lookup Tray (Matches Real LookupTrayView)

/// 導覽句下查詞區元件：忠實對齊主程式 `LookupTrayView` 的雙欄細線分割、熟悉度三段滑動控制、多包一字列與當句語境卡片。
public struct OnboardingInlineLookupTrayView<ExpandOverlay: View>: View {
    public let spec: OnboardingLookupCardSpec
    public var familiarity: Familiarity?
    public var showFamiliarityControl: Bool
    public var activeFamiliarityKeycap: Int?
    public var showArrowKeycapsHint: Bool
    public var isExpandRightHighlighted: Bool
    public let palette: ThemePalette
    private let expandRightOverlay: () -> ExpandOverlay

    public init(
        spec: OnboardingLookupCardSpec,
        familiarity: Familiarity? = nil,
        showFamiliarityControl: Bool = false,
        activeFamiliarityKeycap: Int? = nil,
        showArrowKeycapsHint: Bool = false,
        isExpandRightHighlighted: Bool = false,
        palette: ThemePalette,
        @ViewBuilder expandRightOverlay: @escaping () -> ExpandOverlay
    ) {
        self.spec = spec
        self.familiarity = familiarity
        self.showFamiliarityControl = showFamiliarityControl
        self.activeFamiliarityKeycap = activeFamiliarityKeycap
        self.showArrowKeycapsHint = showArrowKeycapsHint
        self.isExpandRightHighlighted = isExpandRightHighlighted
        self.palette = palette
        self.expandRightOverlay = expandRightOverlay
    }

    public init(
        spec: OnboardingLookupCardSpec,
        familiarity: Familiarity? = nil,
        showFamiliarityControl: Bool = false,
        activeFamiliarityKeycap: Int? = nil,
        showArrowKeycapsHint: Bool = false,
        isExpandRightHighlighted: Bool = false,
        palette: ThemePalette
    ) where ExpandOverlay == EmptyView {
        self.init(
            spec: spec,
            familiarity: familiarity,
            showFamiliarityControl: showFamiliarityControl,
            activeFamiliarityKeycap: activeFamiliarityKeycap,
            showArrowKeycapsHint: showArrowKeycapsHint,
            isExpandRightHighlighted: isExpandRightHighlighted,
            palette: palette,
            expandRightOverlay: { EmptyView() }
        )
    }

    private var hasTopPhraseBar: Bool {
        spec.showExpandButtons || spec.isPhrase || showArrowKeycapsHint
    }

    private var hasRightColumnContent: Bool {
        !spec.inflections.isEmpty || !spec.posFamily.isEmpty || !spec.synonyms.isEmpty
    }

    private var shouldShowFamiliaritySegment: Bool {
        familiarity != nil || showFamiliarityControl
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let banner = spec.topHintBanner, !banner.isEmpty {
                topHintBannerStrip(banner)
                    .padding(.bottom, 12)
            }

            if hasTopPhraseBar {
                phraseSelectionBar
                    .padding(.bottom, 12)
                Divider()
                    .overlay(palette.borderHairline)
                    .padding(.bottom, 12)
            }

            headerBar

            Divider()
                .overlay(palette.borderHairline)
                .padding(.vertical, 14)

            if hasRightColumnContent {
                HStack(alignment: .top, spacing: 22) {
                    leftColumn
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(width: 1)

                    rightColumn
                        .frame(width: 274, alignment: .leading)
                }
            } else {
                leftColumn
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24), value: spec.headword)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.22), value: familiarity)
        .animation(.easeOut(duration: 0.18), value: activeFamiliarityKeycap)
        .animation(.easeOut(duration: 0.20), value: showArrowKeycapsHint)
    }

    // MARK: - Top Hint Banner & Phrase Bar

    private func topHintBannerStrip(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(palette.accent)
            Text(text)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7.5)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.accent.opacity(0.22), lineWidth: 1)
        )
    }

    private var phraseSelectionBar: some View {
        HStack(spacing: 8) {
            if spec.isPhrase {
                Text("片語：\(spec.headword)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.phraseInk)
                    .lineLimit(1)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 4)
                    .background(palette.phraseBg, in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(palette.phraseBorder.opacity(0.55), lineWidth: 1)
                    )
            }

            Spacer(minLength: 8)

            if showArrowKeycapsHint {
                HStack(spacing: 5) {
                    OnboardingKeycapBadge(label: "←", isHighlighted: false, palette: palette)
                    OnboardingKeycapBadge(label: "→", isHighlighted: true, palette: palette)
                    Text("按 ← / → 可多包一字")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(palette.accentSoft.opacity(0.75), in: Capsule())
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if spec.showExpandButtons {
                HStack(spacing: 6) {
                    Text("← 多包一字")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.inkSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                    Text("多包一字 →")
                        .font(.system(size: 12, weight: isExpandRightHighlighted ? .semibold : .medium))
                        .foregroundStyle(isExpandRightHighlighted ? palette.accent : palette.inkSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            isExpandRightHighlighted ? palette.accentSoft : palette.bgHover,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(
                                    isExpandRightHighlighted ? palette.accent.opacity(0.45) : Color.clear,
                                    lineWidth: 1
                                )
                        )
                        .overlay {
                            expandRightOverlay()
                        }
                }
            }
        }
    }

    // MARK: - Header Row

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 14) {
            HStack(alignment: .center, spacing: 8) {
                Text(spec.headword)
                    .font(.system(size: 22, weight: .bold, design: .serif))
                    .foregroundStyle(palette.inkPrimary)

                if !spec.ipa.isEmpty {
                    Text(spec.ipa)
                        .font(.system(size: 13.5, design: .monospaced))
                        .foregroundStyle(palette.inkMuted)
                }

                Image(systemName: "speaker.wave.2")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(palette.inkMuted)
                    .frame(width: 28, height: 28)
                    .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }

            Spacer(minLength: 8)

            HStack(alignment: .bottom, spacing: 8) {
                if shouldShowFamiliaritySegment {
                    VStack(alignment: .center, spacing: 5) {
                        if let activeKey = activeFamiliarityKeycap {
                            HStack(spacing: 0) {
                                ForEach(1...3, id: \.self) { number in
                                    OnboardingKeycapBadge(
                                        label: "\(number)",
                                        isHighlighted: activeKey == number,
                                        palette: palette
                                    )
                                    .frame(maxWidth: .infinity)
                                }
                            }
                            .frame(width: 196)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        FamiliaritySegmentedControl(
                            current: familiarity,
                            palette: palette,
                            compact: true
                        ) { _ in }
                        .frame(width: 196)
                    }
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                        Text("加入單字庫")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 28, height: 28)
                    .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.inkMuted)
                    .frame(width: 28, height: 28)
                    .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
        }
    }

    // MARK: - Left Column (Contextual Sense, Definitions & Example)

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let senseZh = spec.contextualSenseZh, !senseZh.isEmpty {
                contextualSenseCard(senseZh: senseZh)
            }

            if !spec.definitions.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(spec.definitions.enumerated()), id: \.offset) { _, def in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            if !def.pos.isEmpty {
                                Text(def.pos)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(spec.isPhrase ? palette.phraseInk : palette.accent)
                                    .frame(minWidth: 24, alignment: .leading)
                            }
                            Text(def.zh.isEmpty ? def.en : def.zh)
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(palette.inkPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            if !spec.exampleEn.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text(
                        onboardingHighlightedExample(
                            spec.exampleEn,
                            headword: spec.headword,
                            inflections: spec.inflections.map(\.form),
                            isPhrase: spec.isPhrase,
                            fontSize: 14,
                            isSerif: false,
                            palette: palette
                        )
                    )
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)

                    if !spec.exampleZh.isEmpty {
                        Text(spec.exampleZh)
                            .font(.system(size: 13))
                            .foregroundStyle(palette.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.leading, 11)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(palette.borderStrong)
                        .frame(width: 2)
                }
                .padding(.top, 2)
            }
        }
    }

    private func contextualSenseCard(senseZh: String) -> some View {
        let modelTitle: String = {
            if let model = spec.contextualSenseModel, !model.isEmpty {
                return "當句語境 · \(model)"
            }
            return "當句語境"
        }()

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
                Text(modelTitle)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.inkMuted)
                Spacer(minLength: 0)
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let pos = spec.contextualSensePos, !pos.isEmpty {
                    Text(pos)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(spec.isPhrase ? palette.phraseInk : palette.accent)
                        .frame(minWidth: 24, alignment: .leading)
                }
                Text(senseZh)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.accent.opacity(0.32), lineWidth: 1)
        )
    }

    // MARK: - Right Column (Inflections & Related Words)

    private var rightColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !spec.inflections.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    sectionHeader(title: "詞形變化", count: spec.inflections.count)

                    WrappingFlowLayout(horizontalSpacing: 8, verticalSpacing: 6) {
                        ForEach(Array(spec.inflections.enumerated()), id: \.offset) { _, infl in
                            HStack(spacing: 4) {
                                Text(infl.label)
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.inkMuted)
                                Text(infl.form)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.inkPrimary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(palette.borderHairline, lineWidth: 1)
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            let relatedCount = spec.posFamily.count + spec.synonyms.count
            if relatedCount > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    sectionHeader(title: "關聯字", count: relatedCount)

                    if !spec.posFamily.isEmpty {
                        relatedGroupBlock(title: "其他詞性", items: spec.posFamily)
                    }
                    if !spec.synonyms.isEmpty {
                        relatedGroupBlock(title: "語意相近", items: spec.synonyms)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sectionHeader(title: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(palette.inkMuted)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)
            Text("(\(count))")
                .font(.system(size: 12))
                .foregroundStyle(palette.inkMuted)
                .monospacedDigit()
            Spacer(minLength: 0)
        }
    }

    private func relatedGroupBlock(title: String, items: [OnboardingLexiconRelatedWord]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.inkMuted)

            WrappingFlowLayout(horizontalSpacing: 7, verticalSpacing: 7) {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(item.english)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)
                        if !item.zhBrief.isEmpty {
                            Text(item.zhBrief)
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.inkSecondary)
                        }
                        if !item.pos.isEmpty {
                            Text(item.pos)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(palette.accent)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Main Navigation Sidebar (Matches RootShellView)

/// 導覽主選單側邊欄：1:1 對齊 `RootShellView` 左側 216pt 導覽列，支援在「單字庫」與「文章庫」列掛載模擬鼠標圖層。
public struct OnboardingMainNavSidebarView<VocabNavOverlay: View, ArticlesNavOverlay: View>: View {
    public var isVocabActive: Bool
    public var vocabCount: Int
    public var articlesCount: Int
    public var isVocabHighlighted: Bool
    public var isArticlesHighlighted: Bool
    public let palette: ThemePalette
    private let vocabNavOverlay: () -> VocabNavOverlay
    private let articlesNavOverlay: () -> ArticlesNavOverlay

    public init(
        isVocabActive: Bool,
        vocabCount: Int = 1,
        articlesCount: Int = 1,
        isVocabHighlighted: Bool = false,
        isArticlesHighlighted: Bool = false,
        palette: ThemePalette,
        @ViewBuilder vocabNavOverlay: @escaping () -> VocabNavOverlay,
        @ViewBuilder articlesNavOverlay: @escaping () -> ArticlesNavOverlay
    ) {
        self.isVocabActive = isVocabActive
        self.vocabCount = vocabCount
        self.articlesCount = articlesCount
        self.isVocabHighlighted = isVocabHighlighted
        self.isArticlesHighlighted = isArticlesHighlighted
        self.palette = palette
        self.vocabNavOverlay = vocabNavOverlay
        self.articlesNavOverlay = articlesNavOverlay
    }

    public init(
        isVocabActive: Bool,
        vocabCount: Int = 1,
        articlesCount: Int = 1,
        isVocabHighlighted: Bool = false,
        isArticlesHighlighted: Bool = false,
        palette: ThemePalette
    ) where VocabNavOverlay == EmptyView, ArticlesNavOverlay == EmptyView {
        self.init(
            isVocabActive: isVocabActive,
            vocabCount: vocabCount,
            articlesCount: articlesCount,
            isVocabHighlighted: isVocabHighlighted,
            isArticlesHighlighted: isArticlesHighlighted,
            palette: palette,
            vocabNavOverlay: { EmptyView() },
            articlesNavOverlay: { EmptyView() }
        )
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Text("G")
                    .font(.system(size: 14, weight: .bold, design: .serif))
                    .foregroundStyle(palette.accentInk)
                    .frame(width: 24, height: 24)
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                Text("Glossa")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)

                Spacer()

                Image(systemName: "sidebar.left")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.inkMuted)
                    .frame(width: 26, height: 26)
            }
            .padding(.horizontal, 10)
            .padding(.top, 14)
            .padding(.bottom, 18)

            VStack(spacing: 3) {
                navRow(
                    title: "文章庫",
                    systemImage: "doc.text",
                    count: articlesCount,
                    isActive: !isVocabActive,
                    isHoveredHighlight: isArticlesHighlighted
                )
                .overlay {
                    articlesNavOverlay()
                }

                navRow(
                    title: "單字庫",
                    systemImage: "book.closed",
                    count: vocabCount,
                    isActive: isVocabActive,
                    isHoveredHighlight: isVocabHighlighted
                )
                .overlay {
                    vocabNavOverlay()
                }

                navRow(
                    title: "測驗",
                    systemImage: "rectangle.on.rectangle.angled",
                    count: nil,
                    isActive: false,
                    isHoveredHighlight: false
                )
            }

            Spacer()

            Divider()
                .overlay(palette.borderHairline)
                .padding(.bottom, 10)

            navRow(
                title: "設定",
                systemImage: "gearshape",
                count: nil,
                isActive: false,
                isHoveredHighlight: false
            )
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 14)
        .frame(width: 216)
        .frame(maxHeight: .infinity)
        .background(palette.bgSidebar)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: 1)
        }
    }

    private func navRow(
        title: String,
        systemImage: String,
        count: Int?,
        isActive: Bool,
        isHoveredHighlight: Bool
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: isActive ? .semibold : .medium))
                .frame(width: 18)
            Text(title)
                .font(.system(size: 14, weight: isActive ? .semibold : .medium))
            Spacer()
            if let count {
                Text("\(count)")
                    .font(.system(size: 12.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(isActive ? palette.accent : palette.inkMuted)
            }
        }
        .foregroundStyle(isActive ? palette.accent : palette.inkSecondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            isActive
                ? palette.bgActive
                : (isHoveredHighlight ? palette.bgHover : Color.clear),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }
}

// MARK: - Vocab Library Word-Family Showcase (Matches Real VocabLibraryView)

/// 導覽單字庫詞族展示頁：對齊 `VocabLibraryView` 左側清單＋右側詞條詳情，並在聚焦時點亮「其他詞性與關聯字」卡片與說明提示。
public struct OnboardingVocabLibraryShowcaseView: View {
    public let spec: OnboardingLookupCardSpec
    public let highlightWordFamily: Bool
    public let calloutText: String
    public let palette: ThemePalette

    public init(
        spec: OnboardingLookupCardSpec,
        highlightWordFamily: Bool,
        calloutText: String,
        palette: ThemePalette
    ) {
        self.spec = spec
        self.highlightWordFamily = highlightWordFamily
        self.calloutText = calloutText
        self.palette = palette
    }

    private var primaryPos: String {
        spec.definitions.first?.pos ?? ""
    }

    private var briefGloss: String {
        spec.definitions.first?.zh ?? ""
    }

    public var body: some View {
        HStack(spacing: 0) {
            masterListPane
                .frame(width: 256)
                .background(palette.bgCanvas)
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(width: 1)
                }

            detailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.bgCanvas)
        }
    }

    // MARK: - Left Master List (256pt)

    private var masterListPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 8) {
                    Text("單字庫")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)

                    Spacer(minLength: 4)

                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 10.5, weight: .bold))
                        Text("批次加入")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                    Text("搜尋單字庫或查新單字／片語…")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )

                VStack(spacing: 5) {
                    HStack(spacing: 2) {
                        filterPill(title: "全部", count: 1, isSelected: true)
                        filterPill(title: "不會", count: 1, isSelected: false)
                        filterPill(title: "不熟", count: 0, isSelected: false)
                        filterPill(title: "已掌握", count: 0, isSelected: false)
                    }
                    .padding(3)
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )

                    HStack(spacing: 4) {
                        secondaryFilterLabel(title: "其他詞性", count: spec.posFamily.count)
                        secondaryFilterLabel(title: "關聯字", count: spec.synonyms.count)
                        secondaryFilterLabel(title: "專有名詞", count: 0)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 18)
            .padding(.bottom, 12)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Circle()
                        .fill(palette.hlUnknownDot)
                        .frame(width: 8, height: 8)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(spec.headword)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(palette.inkPrimary)
                                .lineLimit(1)

                            if !primaryPos.isEmpty {
                                Text(primaryPos)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(palette.accent)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }

                            Text("不會")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(palette.hlUnknownInk)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(palette.hlUnknownBg, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }

                        if !briefGloss.isEmpty {
                            Text(briefGloss)
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.inkMuted)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .background(palette.bgActive, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)

            Spacer()
        }
    }

    private func filterPill(title: String, count: Int, isSelected: Bool) -> some View {
        HStack(spacing: 2.5) {
            Text(title)
                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
            Text("\(count)")
                .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isSelected ? palette.inkPrimary.opacity(0.85) : palette.inkMuted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4.5)
        .background(
            isSelected ? palette.bgSurface : Color.clear,
            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
        )
    }

    private func secondaryFilterLabel(title: String, count: Int) -> some View {
        HStack(spacing: 3) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
            Text("\(count)")
                .font(.system(size: 10.5))
                .monospacedDigit()
                .opacity(0.75)
        }
        .foregroundStyle(palette.inkSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }

    // MARK: - Right Detail Pane

    private var detailPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                detailHeader

                HStack(alignment: .top, spacing: 28) {
                    leftDetailColumn
                        .frame(maxWidth: .infinity, alignment: .leading)

                    rightWordFamilyColumn
                        .frame(width: 296, alignment: .leading)
                }
                .padding(.top, 22)
            }
            .frame(maxWidth: 1040, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 26)
            .padding(.bottom, 56)
        }
    }

    private var detailHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Text(spec.headword)
                    .font(.system(size: 30, weight: .bold, design: .serif))
                    .foregroundStyle(palette.inkPrimary)

                Image(systemName: "speaker.wave.2")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 30, height: 30)
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )

                Spacer(minLength: 8)

                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 30, height: 30)
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
            }

            if !spec.ipa.isEmpty {
                Text(spec.ipa)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundStyle(palette.inkMuted)
            }

            HStack(spacing: 12) {
                FamiliaritySegmentedControl(
                    current: .unknown,
                    palette: palette
                ) { _ in }
                .frame(width: 216)

                HStack(spacing: 6) {
                    Text("出處")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                    Text("Welcome to Glossa")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.inkSecondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(palette.bgSurfaceSoft, in: Capsule())
                .overlay(Capsule().stroke(palette.borderHairline, lineWidth: 1))
            }
            .padding(.top, 2)
        }
        .padding(.bottom, 18)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)
        }
    }

    private var leftDetailColumn: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text("釋義與詞形變化")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(spec.definitions.enumerated()), id: \.offset) { _, def in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            if !def.pos.isEmpty {
                                Text(def.pos)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .frame(minWidth: 24, alignment: .leading)
                            }
                            Text(def.zh.isEmpty ? def.en : def.zh)
                                .font(.system(size: 15, weight: .regular))
                                .foregroundStyle(palette.inkPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if !spec.inflections.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("詞形變化")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.inkMuted)
                            .padding(.top, 4)

                        WrappingFlowLayout(horizontalSpacing: 7, verticalSpacing: 7) {
                            ForEach(Array(spec.inflections.enumerated()), id: \.offset) { _, infl in
                                HStack(spacing: 5) {
                                    if !infl.label.isEmpty {
                                        Text(infl.label)
                                            .font(.system(size: 12))
                                            .foregroundStyle(palette.inkMuted)
                                    }
                                    Text(infl.form)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(palette.inkPrimary)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(palette.borderHairline, lineWidth: 1)
                                )
                            }
                        }
                    }
                }
            }

            if !spec.exampleEn.isEmpty {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)

                VStack(alignment: .leading, spacing: 10) {
                    Text("例句")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.inkSecondary)

                    HStack(alignment: .top, spacing: 10) {
                        Rectangle()
                            .fill(palette.borderStrong)
                            .frame(width: 2)
                            .padding(.vertical, 2)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(
                                onboardingHighlightedExample(
                                    spec.exampleEn,
                                    headword: spec.headword,
                                    inflections: spec.inflections.map(\.form),
                                    isPhrase: spec.isPhrase,
                                    fontSize: 15,
                                    isSerif: true,
                                    palette: palette
                                )
                            )
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)

                            if !spec.exampleZh.isEmpty {
                                Text(spec.exampleZh)
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(palette.inkMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    private var rightWordFamilyColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    Text("其他詞性與關聯字")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(highlightWordFamily ? palette.accent : palette.inkSecondary)

                    if highlightWordFamily {
                        HStack(spacing: 3) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10, weight: .bold))
                            Text("自動整理")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(palette.accentSoft, in: Capsule())
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    }

                    Spacer(minLength: 0)
                }

                VStack(alignment: .leading, spacing: 16) {
                    if !spec.posFamily.isEmpty {
                        detailRelatedGroupSection(
                            title: "其他詞性",
                            dotColor: palette.hlPosFamilyDot,
                            items: spec.posFamily
                        )
                    }
                    if !spec.synonyms.isEmpty {
                        detailRelatedGroupSection(
                            title: "關聯字 · 語意相近",
                            dotColor: palette.hlRelatedDot,
                            items: spec.synonyms
                        )
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(
                        highlightWordFamily ? palette.accent : palette.borderHairline,
                        lineWidth: highlightWordFamily ? 1.8 : 1
                    )
            )
            .shadow(
                color: highlightWordFamily ? palette.accent.opacity(0.20) : Color.clear,
                radius: highlightWordFamily ? 16 : 0,
                x: 0,
                y: highlightWordFamily ? 6 : 0
            )
            .scaleEffect(highlightWordFamily ? 1.015 : 1.0)

            if highlightWordFamily && !calloutText.isEmpty {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .padding(.top, 2)

                    Text(calloutText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(palette.accent.opacity(0.35), lineWidth: 1)
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36), value: highlightWordFamily)
    }

    private func detailRelatedGroupSection(
        title: String,
        dotColor: Color,
        items: [OnboardingLexiconRelatedWord]
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .stroke(dotColor, style: StrokeStyle(lineWidth: 1.5, dash: [2.4, 1.8]))
                    .frame(width: 7, height: 7)
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(palette.inkMuted)
            }

            WrappingFlowLayout(horizontalSpacing: 7, verticalSpacing: 7) {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Circle()
                            .stroke(dotColor, style: StrokeStyle(lineWidth: 1.5, dash: [2.4, 1.8]))
                            .frame(width: 7, height: 7)
                            .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + 1 }

                        Text(item.english)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)

                        if !item.zhBrief.isEmpty {
                            Text(item.zhBrief)
                                .font(.system(size: 13))
                                .foregroundStyle(palette.inkSecondary)
                        }

                        if !item.pos.isEmpty {
                            Text(item.pos)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.accent)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
                }
            }
        }
    }
}

// MARK: - Shared Example Sentence Highlighter

private func onboardingHighlightedExample(
    _ english: String,
    headword: String,
    inflections: [String],
    isPhrase: Bool,
    fontSize: CGFloat,
    isSerif: Bool,
    palette: ThemePalette
) -> AttributedString {
    let baseFont: Font = isSerif
        ? .system(size: fontSize, design: .serif)
        : .system(size: fontSize)
    let boldFont: Font = isSerif
        ? .system(size: fontSize, weight: .semibold, design: .serif)
        : .system(size: fontSize, weight: .semibold)

    var attributed = AttributedString(english)
    attributed.font = baseFont
    attributed.foregroundColor = palette.inkPrimary

    let candidates = ([headword] + inflections)
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .sorted { $0.count > $1.count }

    for candidate in candidates {
        if let range = attributed.range(of: candidate, options: [.caseInsensitive]) {
            attributed[range].font = boldFont
            attributed[range].foregroundColor = isPhrase ? palette.phraseInk : palette.accent
            return attributed
        }
    }
    return attributed
}
