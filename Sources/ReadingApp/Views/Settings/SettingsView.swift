import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ReadingCore

struct SettingsView: View {
    let appState: AppState

    @State private var pendingImportURL: URL? = nil
    @State private var showImportConfirmation: Bool = false
    @Environment(\.interfaceScale) private var uiScale

    init(appState: AppState) {
        self.appState = appState
    }

    private var palette: ThemePalette {
        appState.palette
    }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private static let themeOrder: [AppTheme] = [.light, .paper, .dark]
    static let speechPreviewSentence = "Deep reading rewards patience, one clear sentence at a time."

    struct SettingsShortcutItem: Equatable, Sendable {
        let label: String
        let keys: [String]
    }

    struct SettingsShortcutGroup: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let items: [SettingsShortcutItem]
    }

    // @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item04Shortcuts
    static let shortcutGroups: [SettingsShortcutGroup] = [
        SettingsShortcutGroup(
            id: "reading",
            title: "閱讀與導覽",
            items: [
                SettingsShortcutItem(label: "上一句聚焦句", keys: ["↑", "←"]),
                SettingsShortcutItem(label: "下一句聚焦句", keys: ["↓", "→"]),
                SettingsShortcutItem(label: "選字時向左／右多包一字", keys: ["←", "→"]),
                SettingsShortcutItem(label: "展開／收合聚焦句整句翻譯", keys: ["T"]),
                SettingsShortcutItem(label: "朗讀／停止聚焦句（或標題）", keys: ["R"])
            ]
        ),
        SettingsShortcutGroup(
            id: "lookup",
            title: "查詞與單字操作",
            items: [
                SettingsShortcutItem(label: "開關句下查詞區", keys: ["Space"]),
                SettingsShortcutItem(label: "展開／收合例句中文翻譯", keys: ["⌘ + T"]),
                SettingsShortcutItem(label: "朗讀所選單字或片語", keys: ["⌘ + R"]),
                SettingsShortcutItem(label: "設定不會／不熟／已掌握", keys: ["1", "2", "3"]),
                SettingsShortcutItem(label: "從單字庫移除目前詞條", keys: ["0"])
            ]
        ),
        SettingsShortcutGroup(
            id: "quiz",
            title: "字卡測驗",
            items: [
                SettingsShortcutItem(label: "翻面顯示答案", keys: ["Space"]),
                SettingsShortcutItem(label: "顯示／隱藏語境例句", keys: ["E"]),
                SettingsShortcutItem(label: "顯示／隱藏例句翻譯", keys: ["T"]),
                SettingsShortcutItem(label: "回溯檢視上一題", keys: ["←"]),
                SettingsShortcutItem(label: "評分：不會 ／ 會", keys: ["1", "2"])
            ]
        ),
        SettingsShortcutGroup(
            id: "window",
            title: "視窗與全域",
            items: [
                SettingsShortcutItem(label: "關閉查詞區、翻譯、朗讀與彈窗", keys: ["Esc"]),
                SettingsShortcutItem(label: "開啟設定 ／ 匯入文章", keys: ["⌘,", "⌘N"]),
                SettingsShortcutItem(label: "收合／展開側邊欄", keys: ["⌘\\"]),
                SettingsShortcutItem(label: "前往文章庫／單字庫／詞素庫／測驗", keys: ["⌘1", "⌘2", "⌘3", "⌘4"]),
                SettingsShortcutItem(label: "放大介面／縮小介面／實際大小", keys: ["⌘+", "⌘-", "⌘0"])
            ]
        )
    ]

    static var shortcuts: [(description: String, keys: [String])] {
        shortcutGroups.flatMap { group -> [(description: String, keys: [String])] in
            if group.id == "quiz" {
                return [(
                    description: "\(group.title)：\(group.items.map(\.label).joined(separator: "／"))",
                    keys: group.items.flatMap(\.keys)
                )]
            }
            return group.items.map { ($0.label, $0.keys) }
        }
    }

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

    /// 本機離線 TTS 朗讀所引入之開源套件、模型與資源授權鳴謝（#125 / ADR-0009，與「關於」分頁清冊共用）。
    static var localTTSSpeechLicenses: [LicenseAttribution] {
        AboutLicenseCatalog.localTTSLicenses.map(\.asLicenseAttribution)
    }

    static func combinedLicenses(dictionaryLicenses: [LicenseAttribution]) -> [LicenseAttribution] {
        AboutLicenseCatalog.allAttributions(dictionaryLicenses: dictionaryLicenses)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: s.pt(22)) {
                HStack(alignment: .center, spacing: s.pt(10)) {
                    SidebarToggleButton(appState: appState)

                    Text("設定")
                        .font(s.font(24, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                }

                topTabsBar

                tabContent
            }
            .frame(maxWidth: s.pt(820), alignment: .leading)
            .padding(.horizontal, s.pt(36))
            .padding(.top, s.pt(32))
            .padding(.bottom, s.pt(96))
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.automatic)
        .background(palette.bgCanvas)
        .onDisappear {
            if appState.isSpeaking && appState.speakingText == Self.speechPreviewSentence {
                appState.stopSpeaking()
            }
        }
        .glossaConfirmModal(
            isPresented: showImportConfirmation,
            spec: GlossaConfirmModalSpec(
                title: "確定要匯入並覆蓋目前資料？",
                message: "匯入備份檔「\(pendingImportURL?.lastPathComponent ?? "")」將會取代本機現有的所有文章、翻譯快取、單字庫與偏好設定。建議先匯出目前資料作為備份。",
                confirmTitle: "確認還原",
                role: .destructive
            ),
            palette: palette,
            onCancel: {
                showImportConfirmation = false
                pendingImportURL = nil
            },
            onConfirm: {
                let urlToImport = pendingImportURL
                showImportConfirmation = false
                pendingImportURL = nil
                if let url = urlToImport {
                    performImportBackup(from: url)
                }
            }
        )
    }

    // MARK: - Top Pill Tabs (#108, #181)

    private var topTabsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            SlidingSegmentedControl(
                items: SettingsTab.allCases,
                selection: appState.selectedSettingsTab,
                palette: palette,
                equalWidth: false,
                trackCornerRadius: 10,
                thumbCornerRadius: 7,
                itemSpacing: 4,
                trackPadding: 4,
                tone: { _ in .neutralPrimary },
                onSelect: { tab in
                    appState.selectedSettingsTab = tab
                }
            ) { tab, isSelected, ink in
                Text(tab.displayTitle)
                    .font(s.font(13.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, s.pt(14))
                    .padding(.vertical, s.pt(7))
            }
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch appState.selectedSettingsTab {
        case .appearance:
            appearanceTabView
        case .speechAndQuiz:
            VStack(alignment: .leading, spacing: s.pt(22)) {
                SpeechSettingsSectionView(appState: appState, palette: palette)
                fsrsQuizSection
            }
        case .ai:
            AISettingsSectionView(appState: appState, palette: palette)
        case .dataBackup:
            VStack(alignment: .leading, spacing: s.pt(22)) {
                APIKeyStorageSettingsSectionView(appState: appState, palette: palette)
                backupSection
            }
        case .helpAndGuide:
            VStack(alignment: .leading, spacing: s.pt(22)) {
                onboardingReplaySection
                shortcutsSection
            }
        case .about:
            AboutSettingsSectionView(appState: appState, palette: palette)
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

                // 2. Overall interface zoom selector (#170 / ADR-0016)
                settingsAdaptiveRow(
                    title: "介面縮放",
                    subtitle: "等比例縮放整體介面（80%–130%），與閱讀文字大小各自獨立；亦可按 ⌘+／⌘-／⌘0 調整"
                ) {
                    interfaceZoomSelector
                }

                rowDivider

                // 3. Font size selector + In-Article live adjustment button (#110)
                settingsAdaptiveRow(
                    title: "閱讀文字大小",
                    subtitle: fontSubtitle
                ) {
                    HStack(spacing: s.pt(10)) {
                        fontSizeSelector

                        // @elyx .scratch/components/shared-controls.elyx#primaryButton
                        Button {
                            _ = appState.openInArticleFontSizeAdjustment()
                        } label: {
                            HStack(spacing: s.pt(6)) {
                                Image(systemName: "book")
                                    .font(s.icon(12, weight: .bold))
                                Text("在文章中調整")
                                    .font(s.font(13, weight: .bold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .foregroundStyle(canAdjustInArticle ? palette.accentInk : palette.inkMuted)
                            .padding(.horizontal, s.pt(16))
                            .padding(.vertical, s.pt(8))
                            .background(
                                canAdjustInArticle ? palette.accent : palette.bgSurfaceSoft,
                                in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                            )
                            .overlay {
                                if !canAdjustInArticle {
                                    RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                                        .stroke(palette.borderHairline, lineWidth: 1)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .pointingHandHover()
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

    // @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item01ThemeOptionA
    private func themeSwatchFill(for theme: AppTheme, preview: ThemePalette) -> Color {
        switch theme {
        case .light: return preview.bgCanvas
        case .paper: return preview.bgSidebar
        case .dark: return preview.bgSurfaceSoft
        }
    }

    private var themeSegmentedControl: some View {
        SlidingSegmentedControl(
            items: Self.themeOrder,
            selection: appState.preferences.theme,
            palette: palette,
            equalWidth: false,
            trackCornerRadius: 9,
            thumbCornerRadius: 6,
            itemSpacing: 3,
            tone: { _ in .neutralPrimary },
            onSelect: { theme in
                appState.updatePreferences { $0.theme = theme }
            }
        ) { theme, isSelected, ink in
            let preview = ThemePalette.forTheme(theme)
            HStack(spacing: s.pt(6)) {
                Circle()
                    .fill(themeSwatchFill(for: theme, preview: preview))
                    .frame(width: s.pt(12), height: s.pt(12))
                    .overlay(
                        Circle()
                            .stroke(preview.borderStrong, lineWidth: 1)
                    )

                Text(theme.labelZh)
                    .font(s.font(13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, s.pt(11))
            .padding(.vertical, s.pt(5))
        }
    }

    // MARK: - Tab 2: 朗讀與測驗（FSRS 區段，朗讀引擎與聲線抽屜已獨立至 SpeechSettingsSectionView）

    private var fsrsQuizSection: some View {
        settingsGroup(title: "字卡測驗（FSRS 間隔重複）") {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: s.pt(3)) {
                    Text("FSRS 測驗目標保留率")
                        .font(s.font(14.5, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                    Text("設定下次測驗見到字卡時，你希望自己還記得的比例；數值越高越不容易忘，但每日待複習題數會明顯增加。")
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, s.pt(18))
                .padding(.top, s.pt(14))
                .padding(.bottom, s.pt(12))

                HStack(alignment: .top, spacing: s.pt(10)) {
                    ForEach(Self.retentionOptions) { option in
                        let isSelected = abs(appState.preferences.desiredRetention - option.value) < 0.005
                        Button {
                            appState.updatePreferences { $0.desiredRetention = option.value }
                        } label: {
                            VStack(alignment: .leading, spacing: s.pt(6)) {
                                HStack(alignment: .center, spacing: s.pt(6)) {
                                    Text(option.title)
                                        .font(s.font(13.5, weight: .semibold))
                                        .foregroundStyle(isSelected ? palette.accent : palette.inkPrimary)
                                        .lineLimit(1)

                                    Spacer(minLength: s.pt(4))

                                    ZStack {
                                        Circle()
                                            .stroke(isSelected ? palette.accent : palette.borderStrong, lineWidth: 1.5)
                                            .frame(width: s.pt(14), height: s.pt(14))
                                        if isSelected {
                                            Circle()
                                                .fill(palette.accent)
                                                .frame(width: s.pt(7), height: s.pt(7))
                                        }
                                    }
                                }

                                Text(option.description)
                                    .font(s.font(12))
                                    .foregroundStyle(palette.inkMuted)
                                    .lineSpacing(s.pt(2))
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)

                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, s.pt(14))
                            .padding(.vertical, s.pt(13))
                            .frame(maxWidth: .infinity, minHeight: s.pt(104), alignment: .topLeading)
                            .background(
                                isSelected ? palette.accentSoft : palette.bgSurfaceSoft,
                                in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: 1.5)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .pointingHandHover()
                    }
                }
                .padding(.horizontal, s.pt(18))
                .padding(.bottom, s.pt(18))
            }
        }
    }

    // MARK: - Segmented Controls & Speech Preview

    private func settingsSegmentedControl<Item: Hashable>(
        items: [Item],
        selection: Item,
        spacing: CGFloat = 2,
        fontSize: CGFloat = 13,
        horizontalPadding: CGFloat = 11,
        label: @escaping (Item) -> String,
        onSelect: @escaping (Item) -> Void
    ) -> some View {
        SlidingSegmentedControl(
            items: items,
            selection: selection,
            palette: palette,
            equalWidth: false,
            trackCornerRadius: 8,
            thumbCornerRadius: 6,
            itemSpacing: spacing,
            trackPadding: 3,
            tone: { _ in .neutralPrimary },
            onSelect: onSelect
        ) { item, selected, ink in
            Text(label(item))
                .font(s.font(fontSize, weight: selected ? .semibold : .medium))
                .foregroundStyle(ink)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, s.pt(horizontalPadding))
                .padding(.vertical, s.pt(5))
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var interfaceZoomSelector: some View {
        settingsSegmentedControl(
            items: InterfaceZoom.allCases,
            selection: appState.preferences.interfaceZoom,
            spacing: 2,
            fontSize: 12.5,
            horizontalPadding: 9,
            label: \.label,
            onSelect: { zoom in appState.setInterfaceZoom(zoom) }
        )
        .monospacedDigit()
    }

    private var fontSizeSelector: some View {
        settingsSegmentedControl(
            items: ReaderFontSize.allCases,
            selection: appState.preferences.fontSize,
            label: \.labelZh,
            onSelect: { size in appState.updatePreferences { $0.fontSize = size } }
        )
    }

    // MARK: - Tab 4: 資料與備份 (#108)

    private var backupSection: some View {
        settingsGroup(title: "個人資料庫備份") {
            settingsRow(
                title: "本機 SQLite 資料庫",
                subtitle: "所有文章、整句翻譯快取、單字庫、專有名詞筆記、詞條標籤與偏好設定皆完整存於本機（不含 API Key）"
            ) {
                HStack(spacing: s.pt(8)) {
                    Button {
                        exportBackupPanel()
                    } label: {
                        Label("匯出備份", systemImage: "square.and.arrow.up")
                            .font(s.font(13, weight: .medium))
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, s.pt(12))
                            .padding(.vertical, s.pt(6))
                            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                                    .stroke(palette.borderStrong, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        importBackupPanel()
                    } label: {
                        Label("匯入還原", systemImage: "square.and.arrow.down")
                            .font(s.font(13, weight: .medium))
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, s.pt(12))
                            .padding(.vertical, s.pt(6))
                            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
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
                        .font(s.font(13, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, s.pt(12))
                        .padding(.vertical, s.pt(6))
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }
        }
    }

    // @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item04Shortcuts
    private var shortcutsSection: some View {
        let columns = [
            GridItem(.flexible(), spacing: s.pt(14), alignment: .top),
            GridItem(.flexible(), spacing: s.pt(14), alignment: .top)
        ]

        return VStack(alignment: .leading, spacing: s.pt(10)) {
            Text("鍵盤快捷鍵參考")
                .font(s.font(13.5, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            LazyVGrid(columns: columns, spacing: s.pt(14)) {
                ForEach(Self.shortcutGroups) { group in
                    shortcutGroupCard(group)
                }
            }
        }
    }

    private func shortcutGroupCard(_ group: SettingsShortcutGroup) -> some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            Text(group.title)
                .font(s.font(12.5, weight: .bold))
                .foregroundStyle(palette.accent)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)

            VStack(alignment: .leading, spacing: s.pt(9)) {
                ForEach(Array(group.items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .center, spacing: s.pt(10)) {
                        Text(item.label)
                            .font(s.font(12.5))
                            .foregroundStyle(palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: s.pt(6))

                        HStack(spacing: s.pt(4)) {
                            ForEach(Array(item.keys.enumerated()), id: \.offset) { _, key in
                                keycap(key)
                            }
                        }
                        .fixedSize(horizontal: true, vertical: true)
                        .layoutPriority(1)
                    }
                }
            }
        }
        .padding(.horizontal, s.pt(16))
        .padding(.vertical, s.pt(14))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(11), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private func keycap(_ label: String) -> some View {
        Text(label)
            .font(s.font(11.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(palette.inkPrimary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: true)
            .padding(.horizontal, s.pt(7))
            .padding(.vertical, s.pt(2.5))
            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                    .stroke(palette.borderStrong, lineWidth: 1)
            )
            .fixedSize(horizontal: true, vertical: true)
    }

    // MARK: - Reusable Layout Chrome

    private func settingsGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            Text(title)
                .font(s.font(13.5, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(11), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
        }
    }

    private func settingsAdaptiveRow<Control: View>(
        title: String,
        subtitle: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: s.pt(18)) {
                VStack(alignment: .leading, spacing: s.pt(2)) {
                    Text(title)
                        .font(s.font(14.5, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                    Text(subtitle)
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(minWidth: s.pt(220), idealWidth: s.pt(240), maxWidth: .infinity, alignment: .leading)

                control()
                    .fixedSize(horizontal: true, vertical: false)
            }

            VStack(alignment: .leading, spacing: s.pt(10)) {
                VStack(alignment: .leading, spacing: s.pt(2)) {
                    Text(title)
                        .font(s.font(14.5, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                    Text(subtitle)
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                control()
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, s.pt(18))
        .padding(.vertical, s.pt(14))
    }

    private func settingsRow<Control: View>(
        title: String,
        subtitle: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(alignment: .center, spacing: s.pt(18)) {
            VStack(alignment: .leading, spacing: s.pt(2)) {
                Text(title)
                    .font(s.font(14.5, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)
                Text(subtitle)
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: s.pt(12))

            control()
        }
        .padding(.horizontal, s.pt(18))
        .padding(.vertical, s.pt(14))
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
            appState.showSidebarToast(
                badge: .success,
                title: "資料備份完成",
                description: "已匯出備份檔 \(destinationURL.lastPathComponent)。",
                duration: .long
            )
        } catch {
            appState.showSidebarToast(
                badge: .error,
                title: "匯出備份失敗",
                description: error.localizedDescription,
                duration: .long
            )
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
            appState.showSidebarToast(
                badge: .success,
                title: "資料還原完成",
                description: "已成功還原資料庫備份。",
                duration: .long
            )
        } catch {
            appState.showSidebarToast(
                badge: .error,
                title: "匯入還原失敗",
                description: error.localizedDescription,
                duration: .long
            )
        }
    }
}
