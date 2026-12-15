import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ReadingCore

struct SettingsView: View {
    let appState: AppState

    @State private var showLicenses: Bool = false
    @State private var loadedLicenses: [LicenseAttribution] = []
    @State private var pendingImportURL: URL? = nil
    @State private var showImportConfirmation: Bool = false

    init(appState: AppState) {
        self.appState = appState
    }

    private var palette: ThemePalette {
        appState.palette
    }

    private static let themeOrder: [AppTheme] = [.light, .paper, .dark]
    static let speechPreviewSentence = "Deep reading rewards patience, one clear sentence at a time."

    static let shortcuts: [(description: String, keys: [String])] = [
        ("上一句聚焦句（未選字時亦可用 ←）", ["↑", "←"]),
        ("下一句聚焦句（未選字時亦可用 →）", ["↓", "→"]),
        ("選字查詞時，向左／向右多包一字", ["←", "→"]),
        ("展開／收合目前聚焦句的整句中文翻譯", ["T"]),
        ("展開／收合查詞區與單字庫例句的中文翻譯", ["⌘ + T"]),
        ("朗讀／停止目前聚焦句（或標題）", ["R"]),
        ("朗讀／停止目前查詞區所選單字或片語", ["⌘ + R"]),
        ("開關目前聚焦句的句下查詞區", ["Space"]),
        ("查詞區設定不會／不熟／已掌握", ["1", "2", "3"]),
        ("查詞區將目前詞條從單字庫移除", ["0"]),
        ("字卡測驗：翻面／例句／翻譯／回溯／不會・會", ["Space", "E", "T", "←", "1", "2"]),
        ("一次關閉查詞區、收合翻譯、停止朗讀與彈窗", ["Esc"])
    ]

    struct RetentionTierOption: Identifiable, Hashable {
        let value: Double
        let title: String
        let description: String
        var id: Double { value }
    }

    static let retentionOptions: [RetentionTierOption] = [
        RetentionTierOption(
            value: 0.80,
            title: "80% 輕鬆",
            description: "複習間隔拉很長、每天題量最少，適合輕鬆維持印象，但偶爾會忘記。"
        ),
        RetentionTierOption(
            value: 0.85,
            title: "85% 標準（推薦）",
            description: "記憶率與每日題量最平衡，適合多數人長期累積單字。"
        ),
        RetentionTierOption(
            value: 0.90,
            title: "90% 嚴格",
            description: "複習間隔明顯縮短、題量比 85% 多出許多，適合考前衝刺或要求極低遺忘率。"
        )
    ]

    private static let fallbackLicenses: [LicenseAttribution] = [
        LicenseAttribution(
            name: "Kaikki.org (English Wiktionary)",
            license: "CC BY-SA 4.0",
            url: "https://kaikki.org/dictionary/English/",
            note: "核心英文詞條、IPA 音標、英文／繁體中文釋義、例句與片語。"
        ),
        LicenseAttribution(
            name: "Kaikki.org (Chinese Wiktionary / 中文維基詞典)",
            license: "CC BY-SA 4.0",
            url: "https://kaikki.org/dictionary/rawdata.html",
            note: "英文詞條之台灣繁體中文釋義補齊來源。"
        ),
        LicenseAttribution(
            name: "Open English Wordnet (OEWN)",
            license: "CC BY 4.0",
            url: "https://en-word.net/",
            note: "衍生詞性詞族與精選同義字關聯。"
        ),
        LicenseAttribution(
            name: "Chinese Open Wordnet (Open Multilingual Wordnet / omw-cmn)",
            license: "Princeton WordNet License",
            url: "https://bond-lab.github.io/cow/",
            note: "開源中文詞網（透過 OEWN 跨語言同義詞集補齊台灣繁體中文釋義）。"
        ),
        LicenseAttribution(
            name: "lemminflect",
            license: "MIT",
            url: "https://github.com/bjascob/lemminflect",
            note: "英文詞形變化表與原型反查索引。"
        ),
        LicenseAttribution(
            name: "wordfreq",
            license: "Apache-2.0 / CC BY-SA 4.0",
            url: "https://github.com/rspeer/wordfreq",
            note: "英文詞頻分級與核心常用詞篩選。"
        ),
        LicenseAttribution(
            name: "OpenCC",
            license: "Apache-2.0",
            url: "https://github.com/BYVoid/OpenCC",
            note: "繁體中文與台灣常用詞彙轉換。"
        )
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("設定")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.leading, appState.sidebarCollapsed ? 28 : 0)

                topTabsBar

                tabContent
            }
            .frame(maxWidth: 820, alignment: .leading)
            .padding(.horizontal, 36)
            .padding(.top, 32)
            .padding(.bottom, 96)
            .frame(maxWidth: .infinity)
        }
        .background(palette.bgCanvas)
        .onDisappear {
            if appState.isSpeaking && appState.speakingText == Self.speechPreviewSentence {
                appState.stopSpeaking()
            }
        }
        .alert("確定要匯入並覆蓋目前資料？", isPresented: $showImportConfirmation) {
            Button("取消", role: .cancel) {
                pendingImportURL = nil
            }
            Button("確認還原", role: .destructive) {
                if let url = pendingImportURL {
                    performImportBackup(from: url)
                }
                pendingImportURL = nil
            }
        } message: {
            Text("匯入備份檔「\(pendingImportURL?.lastPathComponent ?? "")」將會取代本機現有的所有文章、翻譯快取、單字庫與偏好設定。建議先匯出目前資料作為備份。")
        }
    }

    // MARK: - Top 5 Pill Tabs (#108)

    private var topTabsBar: some View {
        HStack(spacing: 4) {
            ForEach(SettingsTab.allCases) { tab in
                let isSelected = appState.selectedSettingsTab == tab
                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        appState.selectedSettingsTab = tab
                    }
                } label: {
                    Text(tab.displayTitle)
                        .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? palette.bgSurface : Color.clear)
                                .shadow(color: isSelected ? Color.black.opacity(0.08) : .clear, radius: 3, y: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }
        }
        .padding(4)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var tabContent: some View {
        switch appState.selectedSettingsTab {
        case .appearance:
            appearanceTabView
        case .speechAndQuiz:
            VStack(alignment: .leading, spacing: 22) {
                speechSection
                fsrsQuizSection
            }
        case .ai:
            AISettingsSectionView(appState: appState, palette: palette)
        case .dataBackup:
            backupSection
        case .helpAndGuide:
            VStack(alignment: .leading, spacing: 22) {
                onboardingReplaySection
                shortcutsSection
                licensesSection
            }
        }
    }

    // MARK: - Tab 1: 外觀與閱讀 (#108, #110)

    private var appearanceTabView: some View {
        let currentFont = appState.preferences.fontSize
        let canAdjustInArticle = appState.canAdjustFontSizeInArticle
        let fontSubtitle = canAdjustInArticle
            ? "目前為「\(currentFont.labelZh)」（\(Int(currentFont.bodyFontSize)) pt）；可跳轉至真實文章中邊看邊調"
            : "目前為「\(currentFont.labelZh)」（\(Int(currentFont.bodyFontSize)) pt）；請先匯入至少一篇文章才能在文章中即時調整"

        return settingsGroup(title: "外觀與閱讀選項") {
            VStack(spacing: 0) {
                // 1. Theme selector
                settingsRow(
                    title: "外觀主題",
                    subtitle: "切換淺色、暖紙與深色底色，自動適配螢光筆對比"
                ) {
                    themeSegmentedControl
                }

                rowDivider

                // 2. Font size selector + In-Article live adjustment button (#110)
                settingsRow(
                    title: "閱讀文字大小",
                    subtitle: fontSubtitle
                ) {
                    HStack(spacing: 10) {
                        fontSizeSelector

                        Button {
                            _ = appState.openInArticleFontSizeAdjustment()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "book")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("在文章中調整")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(canAdjustInArticle ? palette.accent : palette.inkMuted)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                canAdjustInArticle ? palette.accentSoft : palette.bgSurfaceSoft,
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(canAdjustInArticle ? palette.accent : palette.borderHairline, lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canAdjustInArticle)
                        .opacity(canAdjustInArticle ? 1.0 : 0.45)
                        .help(canAdjustInArticle ? "跳轉至目前閱讀中（或上次閱讀）的文章即時預覽字級" : "文章庫尚未匯入文章，匯入後即可在文章中即時調整字級")
                    }
                }

                rowDivider

                // 3. Extended highlights toggle
                settingsRow(
                    title: "文章中顯示其他詞性與關聯字標記",
                    subtitle: "以淡紫虛線標示其他詞性、以淡粉虛線標示關聯字"
                ) {
                    Toggle(
                        "文章中顯示其他詞性與關聯字標記",
                        isOn: Binding(
                            get: { appState.preferences.showExtendedHighlights },
                            set: { newValue in
                                appState.updatePreferences { $0.showExtendedHighlights = newValue }
                            }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(palette.accent)
                }

                rowDivider

                // 4. English definitions toggle
                settingsRow(
                    title: "顯示單字英文釋義",
                    subtitle: "在查詞區與單字庫的中文釋義下方顯示英文釋義"
                ) {
                    Toggle(
                        "顯示單字英文釋義",
                        isOn: Binding(
                            get: { appState.preferences.showEnglishDefinitions },
                            set: { newValue in
                                appState.updatePreferences { $0.showEnglishDefinitions = newValue }
                            }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(palette.accent)
                }
            }
        }
    }

    private var themeSegmentedControl: some View {
        HStack(spacing: 2) {
            ForEach(Self.themeOrder, id: \.self) { theme in
                let isSelected = appState.preferences.theme == theme
                let preview = ThemePalette.forTheme(theme)

                Button {
                    appState.updatePreferences { $0.theme = theme }
                } label: {
                    HStack(spacing: 6) {
                        ZStack {
                            Circle()
                                .fill(preview.bgCanvas)
                                .frame(width: 13, height: 13)
                            Circle()
                                .fill(preview.accent)
                                .frame(width: 5, height: 5)
                        }
                        .overlay(
                            Circle()
                                .stroke(preview.borderStrong, lineWidth: 1)
                        )

                        Text(theme.labelZh)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? palette.bgSurface : Color.clear)
                            .shadow(color: isSelected ? Color.black.opacity(0.08) : .clear, radius: 2, y: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .themedSurface(fill: palette.bgSurfaceSoft, border: palette.borderHairline, cornerRadius: 8)
    }

    // MARK: - Tab 2: 朗讀與測驗 (#111)

    private var speechSection: some View {
        settingsGroup(title: "朗讀設定") {
            VStack(spacing: 0) {
                settingsRow(
                    title: "朗讀速度",
                    subtitle: "套用於整句、查詞與例句朗讀（目前為「\(appState.preferences.speechRate.displayTitle)」）"
                ) {
                    HStack(spacing: 10) {
                        speechRateSelector
                        speechPreviewButton
                    }
                }

                rowDivider

                settingsRow(
                    title: "查詞時自動發音",
                    subtitle: "在閱讀區點擊單字展開句下查詞區時，自動朗讀該單字"
                ) {
                    Toggle(
                        "查詞時自動發音",
                        isOn: Binding(
                            get: { appState.preferences.autoSpeakOnLookup },
                            set: { newValue in
                                appState.updatePreferences { $0.autoSpeakOnLookup = newValue }
                            }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(palette.accent)
                }

                rowDivider

                settingsRow(
                    title: "測驗時自動朗讀單字",
                    subtitle: "字卡測驗出題時自動朗讀英文詞條，強化聽讀連結"
                ) {
                    Toggle(
                        "測驗時自動朗讀單字",
                        isOn: Binding(
                            get: { appState.preferences.autoSpeakOnQuiz },
                            set: { newValue in
                                appState.updatePreferences { $0.autoSpeakOnQuiz = newValue }
                            }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(palette.accent)
                }
            }
        }
    }

    private var fsrsQuizSection: some View {
        settingsGroup(title: "字卡測驗（FSRS 間隔重複）") {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("FSRS 測驗目標保留率")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                    Text("設定下次測驗見到字卡時，你希望自己還記得的比例；數值越高越不容易忘，但每日待複習題數會明顯增加。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 12)

                HStack(alignment: .top, spacing: 10) {
                    ForEach(Self.retentionOptions) { option in
                        let isSelected = abs(appState.preferences.desiredRetention - option.value) < 0.005
                        Button {
                            appState.updatePreferences { $0.desiredRetention = option.value }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .center, spacing: 6) {
                                    Text(option.title)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(isSelected ? palette.accent : palette.inkPrimary)
                                        .lineLimit(1)

                                    Spacer(minLength: 4)

                                    ZStack {
                                        Circle()
                                            .stroke(isSelected ? palette.accent : palette.borderStrong, lineWidth: 1.5)
                                            .frame(width: 14, height: 14)
                                        if isSelected {
                                            Circle()
                                                .fill(palette.accent)
                                                .frame(width: 7, height: 7)
                                        }
                                    }
                                }

                                Text(option.description)
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.inkMuted)
                                    .lineSpacing(2)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)

                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
                            .background(
                                isSelected ? palette.accentSoft : palette.bgSurfaceSoft,
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: 1.5)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .pointingHandHover()
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
        }
    }

    // MARK: - Segmented Controls & Speech Preview

    private func settingsSegmentedControl<Item: Hashable>(
        items: [Item],
        spacing: CGFloat = 2,
        fontSize: CGFloat = 13,
        horizontalPadding: CGFloat = 11,
        label: @escaping (Item) -> String,
        isSelected: @escaping (Item) -> Bool,
        onSelect: @escaping (Item) -> Void
    ) -> some View {
        HStack(spacing: spacing) {
            ForEach(items, id: \.self) { item in
                let selected = isSelected(item)
                Button { onSelect(item) } label: {
                    Text(label(item))
                        .font(.system(size: fontSize, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? palette.inkPrimary : palette.inkSecondary)
                        .padding(.horizontal, horizontalPadding)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(selected ? palette.bgSurface : Color.clear)
                                .shadow(color: selected ? Color.black.opacity(0.08) : .clear, radius: 2, y: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .themedSurface(fill: palette.bgSurfaceSoft, border: palette.borderHairline, cornerRadius: 8)
    }

    private var fontSizeSelector: some View {
        settingsSegmentedControl(
            items: ReaderFontSize.allCases,
            label: \.labelZh,
            isSelected: { appState.preferences.fontSize == $0 },
            onSelect: { size in appState.updatePreferences { $0.fontSize = size } }
        )
    }

    private var speechRateSelector: some View {
        settingsSegmentedControl(
            items: SpeechRate.allCases,
            spacing: 2,
            fontSize: 12.5,
            horizontalPadding: 9,
            label: \.displayTitle,
            isSelected: { appState.preferences.speechRate == $0 },
            onSelect: { rate in
                appState.updatePreferences { $0.speechRate = rate }
                appState.speak(Self.speechPreviewSentence)
            }
        )
    }

    private var speechPreviewButton: some View {
        let isPreviewing = appState.isSpeaking && appState.speakingText == Self.speechPreviewSentence
        return Button {
            appState.toggleSpeak(Self.speechPreviewSentence)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isPreviewing ? "stop.fill" : "speaker.wave.2")
                    .font(.system(size: 11.5, weight: .semibold))
                Text(isPreviewing ? "停止" : "試聽")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .foregroundStyle(isPreviewing ? palette.accent : palette.inkPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                isPreviewing ? palette.accentSoft : palette.bgSurfaceSoft,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(isPreviewing ? palette.accent : palette.borderStrong, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help(isPreviewing ? "停止試聽" : "以目前語速試聽英文例句")
    }

    // MARK: - Tab 4: 資料與備份 (#108)

    private var backupSection: some View {
        settingsGroup(title: "個人資料庫備份") {
            settingsRow(
                title: "本機 SQLite 資料庫",
                subtitle: "所有文章、整句翻譯快取、單字庫、專有名詞筆記、詞條標籤與偏好設定皆完整存於本機（不含 API Key）"
            ) {
                HStack(spacing: 8) {
                    Button {
                        exportBackupPanel()
                    } label: {
                        Label("匯出備份", systemImage: "square.and.arrow.up")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(palette.borderStrong, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        importBackupPanel()
                    } label: {
                        Label("匯入還原", systemImage: "square.and.arrow.down")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(palette.borderStrong, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Tab 5: 說明與教學 (#108)

    private var onboardingReplaySection: some View {
        settingsGroup(title: "互動導覽") {
            settingsRow(
                title: "重新觀看導覽",
                subtitle: "重播外觀主題、閱讀字級、朗讀語速與 AI 閱讀輔助的互動式介紹"
            ) {
                Button {
                    appState.triggerReplayOnboarding()
                } label: {
                    Label("重播導覽", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }
        }
    }

    private var shortcutsSection: some View {
        settingsGroup(title: "鍵盤快捷鍵參考") {
            let columns = [
                GridItem(.flexible(), spacing: 24, alignment: .leading),
                GridItem(.flexible(), spacing: 24, alignment: .leading)
            ]

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(Array(Self.shortcuts.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .center, spacing: 10) {
                        Text(item.description)
                            .font(.system(size: 13))
                            .foregroundStyle(palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 8)

                        HStack(spacing: 4) {
                            ForEach(Array(item.keys.enumerated()), id: \.offset) { _, key in
                                keycap(key)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
        }
    }

    private func keycap(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(palette.inkPrimary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(palette.borderStrong, lineWidth: 1)
            )
    }

    private var licensesSection: some View {
        let licenses = loadedLicenses.isEmpty ? Self.fallbackLicenses : loadedLicenses

        return settingsGroup(title: "開源詞典資料與授權鳴謝") {
            VStack(spacing: 0) {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        showLicenses.toggle()
                    }
                } label: {
                    HStack(alignment: .center, spacing: 18) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("查看詞典資料來源與授權條款（\(licenses.count) 項）")
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(palette.inkPrimary)
                            Text("Glossa 離線詞典完全採用開源語料與授權資料建置")
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.inkMuted)
                        }

                        Spacer(minLength: 12)

                        Text(showLicenses ? "收合" : "展開")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.accent)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()

                if showLicenses {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(licenses) { item in
                            VStack(alignment: .leading, spacing: 3) {
                                Rectangle()
                                    .fill(palette.borderHairline)
                                    .frame(height: 1)
                                    .padding(.bottom, 8)

                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(item.name)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(palette.inkPrimary)

                                    Spacer(minLength: 4)

                                    Text(item.license)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(palette.accent)

                                    if let urlStr = item.url, let url = URL(string: urlStr) {
                                        Link("來源", destination: url)
                                            .font(.system(size: 12))
                                            .foregroundStyle(palette.inkMuted)
                                    }
                                }

                                if let note = item.note, !note.isEmpty {
                                    Text(note)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(palette.inkMuted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                }
            }
            .onAppear {
                if loadedLicenses.isEmpty {
                    loadedLicenses = appState.service.dictionaryLicenses()
                }
            }
        }
    }

    // MARK: - Reusable Layout Chrome

    private func settingsGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
        }
    }

    private func settingsRow<Control: View>(
        title: String,
        subtitle: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            control()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(palette.borderHairline)
            .frame(height: 1)
    }

    // MARK: - Backup Panels

    private func exportBackupPanel() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        let dateStamp = formatter.string(from: Date())

        let panel = NSSavePanel()
        panel.title = "匯出個人資料庫備份"
        panel.message = "選擇儲存位置以匯出完整 SQLite 資料庫備份。"
        panel.nameFieldStringValue = "glossa-backup-\(dateStamp).sqlite"
        panel.canCreateDirectories = true
        if let sqliteType = UTType(filenameExtension: "sqlite") {
            panel.allowedContentTypes = [sqliteType]
        }

        guard panel.runModal() == .OK, let destinationURL = panel.url else { return }

        do {
            try appState.service.exportBackup(to: destinationURL)
            appState.showToast("已匯出資料庫備份：\(destinationURL.lastPathComponent)")
        } catch {
            appState.showToast("匯出備份失敗：\(error.localizedDescription)")
        }
    }

    private func importBackupPanel() {
        let panel = NSOpenPanel()
        panel.title = "匯入還原個人資料庫"
        panel.message = "請選擇先前匯出的 .sqlite 或 .db 備份檔案。"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        let types = ["sqlite", "db"].compactMap { UTType(filenameExtension: $0) }
        panel.allowedContentTypes = types.isEmpty ? [.data] : types

        guard panel.runModal() == .OK, let selectedURL = panel.url else { return }
        pendingImportURL = selectedURL
        showImportConfirmation = true
    }

    private func performImportBackup(from url: URL) {
        do {
            try appState.service.importBackup(from: url)
            appState.reloadAll()
            appState.showToast("已成功還原資料庫備份")
        } catch {
            appState.showToast("匯入還原失敗：\(error.localizedDescription)")
        }
    }
}
