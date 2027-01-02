import ReadingCore
import SwiftUI

/// Stage 3 步驟 ③／④ 專用純記憶體詞素庫導覽資料（零 SQLite 讀取、嚴格統一「詞素庫」用語）。
enum OnboardingMorphemeFixture {
    struct CommonWordItem: Identifiable, Equatable {
        let rank: Int
        let lemma: String
        let formula: String
        let zhBrief: String
        let isInVocab: Bool
        var id: Int { rank }
    }

    static let commonWordsPreview: [CommonWordItem] = [
        CommonWordItem(rank: 1, lemma: "critical", formula: "crit + ical", zhBrief: "關鍵的；批判性的", isInVocab: true),
        CommonWordItem(rank: 2, lemma: "crisis", formula: "cris + is", zhBrief: "危機；決定性轉折", isInVocab: false),
        CommonWordItem(rank: 3, lemma: "critic", formula: "crit + ic", zhBrief: "批評家；評論家", isInVocab: false),
        CommonWordItem(rank: 4, lemma: "criterion", formula: "crit + erion", zhBrief: "標準；準則", isInVocab: false),
        CommonWordItem(rank: 5, lemma: "criticism", formula: "crit + ic + ism", zhBrief: "批評；評論", isInVocab: false),
        CommonWordItem(rank: 6, lemma: "hypocrite", formula: "hypo + crit + e", zhBrief: "偽君子；虛偽者", isInVocab: false)
    ]

    static let rootHighFreqWords: [(word: String, zh: String)] = [
        ("crisis", "危機"),
        ("critic", "批評家"),
        ("criterion", "準則")
    ]

    static let rootCognateVariants: [String] = [
        "cern · concern / discern ↗",
        "cert · certain / certify ↗"
    ]

    static let affixHighFreqWords: [(word: String, zh: String)] = [
        ("logical", "邏輯的"),
        ("practical", "實用的"),
        ("musical", "音樂的")
    ]
}

/// 階段三共用暖底就地脈絡聚焦小卡（緊貼目標區塊正下方，無指標箭頭）。
struct OnboardingInlineSpotlightCalloutCard: View {
    @Environment(\.interfaceScale) private var uiScale

    let bodyText: String
    let ctaTitle: String
    let palette: ThemePalette
    let onAction: () -> Void

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        VStack(alignment: .leading, spacing: s.pt(9)) {
            HStack(alignment: .top, spacing: s.pt(8)) {
                Image(systemName: "sparkles")
                    .font(s.icon(12.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .padding(.top, s.pt(2))

                Text(bodyText)
                    .font(s.font(12))
                    .foregroundStyle(palette.inkPrimary)
                    .lineSpacing(s.pt(3))
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }

            HStack {
                Spacer(minLength: 0)
                Button(action: onAction) {
                    Text(ctaTitle)
                        .font(s.font(11.5, weight: .bold))
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, s.pt(12))
                        .frame(height: s.pt(28))
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }
        }
        .padding(.horizontal, s.pt(13))
        .padding(.vertical, s.pt(11))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                .stroke(palette.rootBorder, lineWidth: 1)
        )
    }
}

// @elyx .scratch/phase7-6-onboarding-redesign/phase7-6-onboarding-flow.elyx#s10MorphemeLibrary
/// 階段三步驟 ③：詞素庫 `crit` 主頁導覽（1:1 對齊 `RootHomeOverviewView`，不進入測驗）。
struct OnboardingMorphemeLibraryHomeView: View {
    @Environment(\.interfaceScale) private var uiScale

    let palette: ThemePalette
    let onBackToVocab: () -> Void
    let onOpenCardBrowse: () -> Void

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        VStack(spacing: 0) {
            // 44pt 頂部脈絡返回列
            HStack {
                Button(action: onBackToVocab) {
                    Text("← 返回單字庫：critical")
                        .font(s.font(13, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()

                Spacer()

                Text("詞素 FSRS：尚未標記")
                    .font(s.font(12))
                    .foregroundStyle(palette.inkMuted)
            }
            .padding(.horizontal, s.pt(32))
            .frame(height: s.pt(44))
            .background(palette.bgSurfaceSoft)
            .overlay(alignment: .bottom) {
                Rectangle().fill(palette.borderHairline).frame(height: 1)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: s.pt(14)) {
                    heroHeader
                    statCardsRow
                    cognateVariantStrip
                    progressActionCard
                    spotlightCommonWordsSection
                }
                .frame(maxWidth: s.pt(920), alignment: .leading)
                .padding(.horizontal, s.pt(40))
                .padding(.vertical, s.pt(20))
                .frame(maxWidth: .infinity)
            }
            .background(palette.bgCanvas)
        }
    }

    private var heroHeader: some View {
        HStack(alignment: .top, spacing: s.pt(16)) {
            VStack(alignment: .leading, spacing: s.pt(5)) {
                HStack(alignment: .center, spacing: s.pt(10)) {
                    Text("crit")
                        .font(s.customFont("Georgia-Bold", size: 32))
                        .foregroundStyle(palette.inkPrimary)

                    Text("判斷、區分")
                        .font(s.font(18, weight: .bold))
                        .foregroundStyle(palette.accent)

                    Text("希臘語")
                        .font(s.font(11.5, weight: .semibold))
                        .foregroundStyle(palette.rootInk)
                        .padding(.horizontal, s.pt(10))
                        .padding(.vertical, s.pt(3.5))
                        .background(palette.rootBg, in: Capsule())
                        .overlay(Capsule().stroke(palette.rootBorder, lineWidth: 1))
                }

                Text("源自希臘語 krinein（區分、判斷），衍生出「篩選、評斷、關鍵轉折」等核心詞族，串聯 critical、crisis、criterion。")
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkSecondary)
                    .lineSpacing(s.pt(3))
            }

            Spacer(minLength: s.pt(8))

            VStack(alignment: .trailing, spacing: s.pt(5)) {
                Text("詞素熟悉度")
                    .font(s.font(11))
                    .foregroundStyle(palette.inkMuted)

                HStack(spacing: s.pt(2)) {
                    ForEach(["不會", "不熟", "已掌握"], id: \.self) { label in
                        Text(label)
                            .font(s.font(11, weight: .medium))
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.horizontal, s.pt(10))
                            .frame(height: s.pt(24))
                    }
                }
                .padding(s.pt(2))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }
        }
    }

    private var statCardsRow: some View {
        HStack(spacing: s.pt(12)) {
            statCard(title: "收錄詞彙", value: "24 字", valueColor: palette.inkPrimary, sub: "常用字 15（上限 25）· 較不常用 9")
            statCard(title: "已在單字庫", value: "1 字", valueColor: palette.accent, sub: "不會 1 · 不熟 0 · 已掌握 0")
            statCard(title: "閱讀進度", value: "尚未開始", valueColor: palette.inkMuted, sub: "瀏覽字卡逐步建立同源詞族印象")
        }
    }

    private func statCard(title: String, value: String, valueColor: Color, sub: String) -> some View {
        VStack(alignment: .leading, spacing: s.pt(4)) {
            Text(title)
                .font(s.font(11.5, weight: .medium))
                .foregroundStyle(palette.inkMuted)
            Text(value)
                .font(s.font(20, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(valueColor)
            Text(sub)
                .font(s.font(11))
                .foregroundStyle(palette.inkMuted)
                .lineLimit(1)
        }
        .padding(.horizontal, s.pt(15))
        .padding(.vertical, s.pt(11))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private var cognateVariantStrip: some View {
        HStack(spacing: s.pt(8)) {
            Text("同源變體：")
                .font(s.font(12, weight: .medium))
                .foregroundStyle(palette.inkMuted)

            Text("crit (24)")
                .font(s.font(11.5, weight: .bold))
                .foregroundStyle(palette.rootActiveInk)
                .padding(.horizontal, s.pt(11))
                .padding(.vertical, s.pt(4.5))
                .background(palette.rootActiveBg, in: Capsule())

            ForEach(["cern · concern (18) ↗", "cert · certain (14) ↗"], id: \.self) { label in
                Text(label)
                    .font(s.font(11.5, weight: .medium))
                    .foregroundStyle(palette.variantInk)
                    .padding(.horizontal, s.pt(11))
                    .padding(.vertical, s.pt(4.5))
                    .background(palette.variantBg, in: Capsule())
                    .overlay(Capsule().stroke(palette.variantBorder, lineWidth: 1))
            }
            Spacer(minLength: 0)
        }
    }

    private var progressActionCard: some View {
        HStack(spacing: s.pt(16)) {
            VStack(alignment: .leading, spacing: s.pt(7)) {
                Text("常用字進度：已完成 0 / 15（0%）")
                    .font(s.font(13, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)

                Capsule()
                    .fill(palette.bgSurfaceSoft)
                    .frame(height: s.pt(6))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onOpenCardBrowse) {
                Text("開始字卡瀏覽 →")
                    .font(s.font(12.5, weight: .bold))
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, s.pt(14))
                    .frame(height: s.pt(32))
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandHover()
        }
        .padding(.horizontal, s.pt(16))
        .padding(.vertical, s.pt(12))
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private var spotlightCommonWordsSection: some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            VStack(alignment: .leading, spacing: s.pt(11)) {
                HStack(spacing: s.pt(7)) {
                    Text("常用字總覽預覽（15 字 · 依詞頻排序）")
                        .font(s.font(13.5, weight: .bold))
                        .foregroundStyle(palette.accent)

                    HStack(spacing: s.pt(3.5)) {
                        Image(systemName: "sparkles")
                            .font(s.icon(9.5, weight: .bold))
                        Text("詞族學習地圖")
                            .font(s.font(10.5, weight: .bold))
                    }
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, s.pt(8))
                    .padding(.vertical, s.pt(3))
                    .background(palette.accentSoft, in: Capsule())

                    Spacer(minLength: 0)

                    Text("點任一單字進入字卡拆解")
                        .font(s.font(11.5))
                        .foregroundStyle(palette.inkMuted)
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: s.pt(10)), count: 3), spacing: s.pt(10)) {
                    ForEach(OnboardingMorphemeFixture.commonWordsPreview) { item in
                        commonWordMiniCard(item)
                    }
                }
            }
            .padding(.horizontal, s.pt(17))
            .padding(.vertical, s.pt(14))
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                    .stroke(palette.accent, lineWidth: 1.4)
            )

            OnboardingInlineSpotlightCalloutCard(
                bodyText: "詞素庫把 2,995 個字根與詞綴整理成詞族地圖：同源變體（crit / cern / cert）一次串聯，並依詞頻排出最值得先學的常用字。點上方「#1 critical」或「開始字卡瀏覽 →」，看看點進去後的互動字卡拆解。",
                ctaTitle: "點進 #1 critical 字卡詳情 →",
                palette: palette,
                onAction: onOpenCardBrowse
            )
        }
    }

    private func commonWordMiniCard(_ item: OnboardingMorphemeFixture.CommonWordItem) -> some View {
        let isHighlighted = item.rank == 1
        return Button {
            onOpenCardBrowse()
        } label: {
            VStack(alignment: .leading, spacing: s.pt(4)) {
                HStack(spacing: s.pt(5)) {
                    Circle()
                        .fill(item.isInVocab ? palette.hlUnknownDot : palette.borderStrong)
                        .frame(width: s.pt(6), height: s.pt(6))
                    Text("#\(item.rank)")
                        .font(s.font(11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                    Text(item.lemma)
                        .font(s.font(13, weight: .bold))
                        .foregroundStyle(isHighlighted ? palette.accent : palette.inkPrimary)
                        .lineLimit(1)
                    Spacer(minLength: s.pt(2))
                    if isHighlighted {
                        Text("展開字卡 →")
                            .font(s.font(10, weight: .bold))
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, s.pt(7))
                            .padding(.vertical, s.pt(2.5))
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous))
                    } else {
                        Text("→")
                            .font(s.font(11))
                            .foregroundStyle(palette.inkMuted)
                    }
                }
                Text("\(item.formula)  ·  \(item.zhBrief)")
                    .font(s.font(11))
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, s.pt(12))
            .padding(.vertical, s.pt(10))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isHighlighted ? palette.accentSoft : palette.bgSurfaceSoft,
                in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                    .stroke(isHighlighted ? palette.accent : palette.borderHairline, lineWidth: isHighlighted ? 1.2 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }
}

// @elyx .scratch/phase7-6-onboarding-redesign/phase7-6-onboarding-flow.elyx#s10bMorphemeCardBrowse
/// 階段三步驟 ④：`#1 critical` 互動詞素字卡拆解瀏覽頁（1:1 對齊 `RootWordCardBrowseView`，導覽不進測驗）。
struct OnboardingMorphemeCardBrowseView: View {
    @Environment(\.interfaceScale) private var uiScale

    let selectedTile: OnboardingMorphemeBrowseTile
    let palette: ThemePalette
    let onSelectTile: (OnboardingMorphemeBrowseTile) -> Void
    let onBackToMorphemeHome: () -> Void
    let onReturnToReaderUnit9: () -> Void

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        VStack(spacing: 0) {
            // 44pt 頂部返回與進度列
            HStack {
                Button(action: onBackToMorphemeHome) {
                    Text("← 返回字根主頁：crit")
                        .font(s.font(12, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, s.pt(11))
                        .frame(height: s.pt(28))
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()

                Spacer()

                HStack(spacing: s.pt(10)) {
                    Text("第 1 / 15 個常用字")
                        .font(s.font(12, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkSecondary)

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.bgSurfaceSoft)
                            .frame(width: s.pt(90), height: s.pt(6))
                        Capsule()
                            .fill(palette.accent)
                            .frame(width: s.pt(10), height: s.pt(6))
                    }

                    Text("crit · 判斷、區分")
                        .font(s.font(12))
                        .foregroundStyle(palette.inkMuted)
                }
            }
            .padding(.horizontal, s.pt(24))
            .frame(height: s.pt(44))
            .background(palette.bgCanvas)
            .overlay(alignment: .bottom) {
                Rectangle().fill(palette.borderHairline).frame(height: 1)
            }

            // 中央卡片舞台
            HStack(spacing: s.pt(18)) {
                arrowCircle(symbol: "arrow.left", disabled: true)

                ScrollView {
                    VStack(spacing: 0) {
                        wordCardBody
                    }
                    .frame(maxWidth: s.pt(920))
                    .frame(maxWidth: .infinity)
                }

                arrowCircle(symbol: "arrow.right", disabled: false)
            }
            .padding(.horizontal, s.pt(28))
            .padding(.vertical, s.pt(14))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.bgCanvas)

            // 36pt 底部說明列（明確聲明導覽不進測驗）
            HStack {
                Spacer()
                Text("常用字進度 1 / 15（正式使用看完 15 字後可自由選擇字根測驗，導覽階段不進入測驗）")
                    .font(s.font(11.5))
                    .foregroundStyle(palette.inkMuted)
                Spacer()
            }
            .frame(height: s.pt(36))
            .background(palette.bgCanvas)
            .overlay(alignment: .top) {
                Rectangle().fill(palette.borderHairline).frame(height: 1)
            }
        }
    }

    private func arrowCircle(symbol: String, disabled: Bool) -> some View {
        Image(systemName: symbol)
            .font(s.icon(13, weight: .bold))
            .foregroundStyle(disabled ? palette.inkSecondary : palette.inkPrimary)
            .frame(width: s.pt(36), height: s.pt(36))
            .background(palette.bgSurface, in: Circle())
            .overlay(Circle().stroke(disabled ? palette.borderHairline : palette.borderStrong, lineWidth: 1))
            .opacity(disabled ? 0.35 : 1.0)
    }

    private var wordCardBody: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: s.pt(14)) {
                // Card meta row
                HStack {
                    Text("常用字 #1 / 15")
                        .font(s.font(11, weight: .bold))
                        .foregroundStyle(palette.rootInk)
                        .padding(.horizontal, s.pt(10))
                        .padding(.vertical, s.pt(4))
                        .background(palette.rootBg, in: Capsule())

                    Spacer()

                    HStack(spacing: s.pt(RootWordCardBrowseView.topActionStackSpacing)) {
                        Image(systemName: "speaker.wave.2")
                            .font(s.icon(13, weight: .medium))
                            .foregroundStyle(palette.inkSecondary)
                            .frame(width: s.pt(28), height: s.pt(28))
                            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                                    .stroke(palette.borderHairline, lineWidth: 1)
                            )
                            .fixedSize()
                            .background(
                                GeometryReader { geo in
                                    Color.clear.preference(
                                        key: RootCardTopActionFramesPreferenceKey.self,
                                        value: RootCardTopActionFrames(speakerFrame: geo.frame(in: .global))
                                    )
                                }
                            )

                        Text("單字庫詳情 ↗")
                            .font(s.font(12, weight: .bold))
                            .foregroundStyle(palette.accent)
                            .lineLimit(1)
                            .background(
                                GeometryReader { geo in
                                    Color.clear.preference(
                                        key: RootCardTopActionFramesPreferenceKey.self,
                                        value: RootCardTopActionFrames(detailLinkTextFrame: geo.frame(in: .global))
                                    )
                                }
                            )
                            .padding(.vertical, s.pt(RootWordCardBrowseView.topActionDetailLinkVerticalPadding))
                            .padding(.horizontal, s.pt(RootWordCardBrowseView.topActionDetailLinkHorizontalPadding))
                            .fixedSize()
                    }
                    .fixedSize()
                }

                // Spotlighted interactive morpheme box
                VStack(spacing: s.pt(10)) {
                    VStack(spacing: s.pt(11)) {
                        HStack {
                            HStack(spacing: s.pt(3.5)) {
                                Image(systemName: "sparkles")
                                    .font(s.icon(9.5, weight: .bold))
                                Text("互動詞素拆解")
                                    .font(s.font(10.5, weight: .bold))
                            }
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, s.pt(8))
                            .padding(.vertical, s.pt(3))
                            .background(palette.accentSoft, in: Capsule())

                            Spacer()

                            Text(
                                selectedTile == .rootCrit
                                    ? "已選取字根：crit（點擊任一方塊切換）"
                                    : "已選取詞綴：-ical（點擊任一方塊切換）"
                            )
                            .font(s.font(11))
                            .foregroundStyle(palette.inkMuted)
                        }

                        // Tiles row
                        HStack(spacing: s.pt(10)) {
                            morphemeTile(
                                text: "crit",
                                gloss: "判斷、區分",
                                isRoot: true,
                                isSelected: selectedTile == .rootCrit
                            ) {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    onSelectTile(.rootCrit)
                                }
                            }

                            Text("+")
                                .font(s.font(20, weight: .bold))
                                .foregroundStyle(palette.inkMuted)

                            morphemeTile(
                                text: "ical",
                                gloss: "形容詞字尾",
                                isRoot: false,
                                isSelected: selectedTile == .affixIcal
                            ) {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    onSelectTile(.affixIcal)
                                }
                            }
                        }

                        Text("/ˈkrɪt.ɪ.kəl/")
                            .font(s.font(13))
                            .foregroundStyle(palette.inkMuted)

                        // Breakdown strip
                        HStack {
                            Text("語意拆解翻譯：crit-（判斷、區分）＋ -ical（形容詞）→ 做出判斷的、關鍵的")
                                .font(s.font(12, weight: .bold))
                                .foregroundStyle(palette.inkPrimary)
                                .lineLimit(1)
                            Spacer()
                            Text(selectedTile == .rootCrit ? "已展開 crit 詳情" : "已展開 -ical 詳情")
                                .font(s.font(11, weight: .bold))
                                .foregroundStyle(palette.accent)
                        }
                        .padding(.horizontal, s.pt(13))
                        .padding(.vertical, s.pt(8))
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                                .stroke(palette.borderHairline, lineWidth: 1)
                        )

                        // Inline expanded morpheme drawer
                        inlineMorphemeDrawer
                    }
                    .padding(.horizontal, s.pt(18))
                    .padding(.vertical, s.pt(14))
                    .background(palette.bgCanvas, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                            .stroke(palette.accent, lineWidth: 1.4)
                    )

                    OnboardingInlineSpotlightCalloutCard(
                        bodyText: "點擊上方任一字根或詞綴方塊，就能就地展開詞源與同族詞，不必跳離字卡；搭配左右箭頭把整個詞族一次讀懂。準備好後即可返回閱讀區繼續導覽！",
                        ctaTitle: "返回閱讀區繼續體驗 ›",
                        palette: palette,
                        onAction: onReturnToReaderUnit9
                    )
                }

                // Definitions & example row
                HStack(alignment: .top, spacing: s.pt(24)) {
                    VStack(alignment: .leading, spacing: s.pt(5)) {
                        Text("釋義與詞形變化")
                            .font(s.font(12.5, weight: .bold))
                            .foregroundStyle(palette.inkSecondary)
                        Text("adj.   關鍵的；決定性的")
                            .font(s.font(13.5, weight: .bold))
                            .foregroundStyle(palette.inkPrimary)
                        Text("adj.   批判性的；批評的")
                            .font(s.font(13.5))
                            .foregroundStyle(palette.inkPrimary)
                    }
                    .frame(width: s.pt(360), alignment: .leading)

                    VStack(alignment: .leading, spacing: s.pt(5)) {
                        Text("例句")
                            .font(s.font(12.5, weight: .bold))
                            .foregroundStyle(palette.inkSecondary)
                        VStack(alignment: .leading, spacing: s.pt(2)) {
                            Text("Timing is critical when making a major decision.")
                                .font(s.customFont("Georgia", size: 13))
                                .foregroundStyle(palette.inkPrimary)
                            Text("在做重大決定時，時機至關重要。")
                                .font(s.font(11.5))
                                .foregroundStyle(palette.inkMuted)
                        }
                        .padding(.leading, s.pt(10))
                        .overlay(alignment: .leading) {
                            Rectangle().fill(palette.borderStrong).frame(width: 1.5)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, s.pt(4))
            }
            .padding(.horizontal, s.pt(26))
            .padding(.vertical, s.pt(18))

            // Footer familiarity segmented preview
            HStack {
                Spacer()
                FamiliaritySegmentedControl(current: .unknown, palette: palette) { _ in }
                    .frame(width: s.pt(286))
                Spacer()
            }
            .padding(.vertical, s.pt(12))
            .overlay(alignment: .top) {
                Rectangle().fill(palette.borderHairline).frame(height: 1)
            }
        }
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(15), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(15), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private func morphemeTile(
        text: String,
        gloss: String,
        isRoot: Bool,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let bg: Color = isRoot
            ? (isSelected ? palette.rootActiveBg : palette.rootBg)
            : (isSelected ? palette.affixActiveBg : palette.affixBg)
        let fg: Color = isRoot
            ? (isSelected ? palette.rootActiveInk : palette.rootInk)
            : (isSelected ? palette.affixActiveInk : palette.affixInk)
        let border: Color = isRoot
            ? (isSelected ? .clear : palette.rootBorder)
            : (isSelected ? .clear : palette.affixBorder)

        return Button(action: action) {
            VStack(spacing: s.pt(3)) {
                Text(text)
                    .font(s.customFont("Georgia-Bold", size: 30))
                    .foregroundStyle(fg)
                Text(gloss)
                    .font(s.font(11, weight: .medium))
                    .foregroundStyle(fg.opacity(0.9))
            }
            .padding(.horizontal, s.pt(18))
            .padding(.vertical, s.pt(8))
            .background(bg, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                    .stroke(border, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    private var inlineMorphemeDrawer: some View {
        VStack(alignment: .leading, spacing: s.pt(6)) {
            if selectedTile == .rootCrit {
                HStack {
                    Text("字根詳情 · crit（希臘語 krinein：區分、篩選、判斷）")
                        .font(s.font(11.5, weight: .bold))
                        .foregroundStyle(palette.accent)
                    Spacer()
                    Text("收合 ×")
                        .font(s.font(10.5))
                        .foregroundStyle(palette.inkMuted)
                }

                HStack(spacing: s.pt(7)) {
                    Text("同字根詞：")
                        .font(s.font(11))
                        .foregroundStyle(palette.inkMuted)
                    ForEach(OnboardingMorphemeFixture.rootHighFreqWords, id: \.word) { item in
                        Text("\(item.word) \(item.zh)")
                            .font(s.font(11))
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, s.pt(8))
                            .padding(.vertical, s.pt(3))
                            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                    .stroke(palette.borderHairline, lineWidth: 1)
                            )
                    }
                    Spacer()
                }

                HStack(spacing: s.pt(7)) {
                    Text("同源變體：")
                        .font(s.font(11))
                        .foregroundStyle(palette.inkMuted)
                    ForEach(OnboardingMorphemeFixture.rootCognateVariants, id: \.self) { label in
                        Text(label)
                            .font(s.font(11))
                            .foregroundStyle(palette.variantInk)
                            .padding(.horizontal, s.pt(8))
                            .padding(.vertical, s.pt(3))
                            .background(palette.variantBg, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                    .stroke(palette.variantBorder, lineWidth: 1)
                            )
                    }
                    Spacer()
                }
            } else {
                HStack {
                    Text("詞綴詳情 · -ical（形容詞字尾：屬於……的、具有……性質的）")
                        .font(s.font(11.5, weight: .bold))
                        .foregroundStyle(palette.affixInk)
                    Spacer()
                    Text("詞綴")
                        .font(s.font(10.5))
                        .foregroundStyle(palette.inkMuted)
                }

                HStack(spacing: s.pt(7)) {
                    Text("高頻同詞綴詞：")
                        .font(s.font(11))
                        .foregroundStyle(palette.inkMuted)
                    ForEach(OnboardingMorphemeFixture.affixHighFreqWords, id: \.word) { item in
                        Text("\(item.word) \(item.zh)")
                            .font(s.font(11))
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, s.pt(8))
                            .padding(.vertical, s.pt(3))
                            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                    .stroke(palette.borderHairline, lineWidth: 1)
                            )
                    }
                    Spacer()
                }
            }
        }
        .padding(.horizontal, s.pt(13))
        .padding(.vertical, s.pt(10))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                .stroke(selectedTile == .rootCrit ? palette.rootBorder : palette.affixBorder, lineWidth: 1)
        )
    }
}
