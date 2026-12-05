import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ReadingCore

struct SettingsView: View {
    let appState: AppState

    @State private var showLicenses: Bool = false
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
        ("展開／收合目前聚焦句（或標題）的整句中文翻譯", ["T"]),
        ("展開／收合查詞區與單字庫例句的中文翻譯", ["⌘ + T"]),
        ("朗讀／停止目前聚焦句（或標題）", ["R"]),
        ("朗讀／停止目前查詞區所選單字或片語", ["⌘ + R"]),
        ("開關目前聚焦句的句下查詞區", ["Space"]),
        ("查詞區設定不會／不熟／已掌握（未收錄將直接收錄）", ["1", "2", "3"]),
        ("查詞區將目前詞條從單字庫移除", ["0"]),
        ("測驗字卡：顯示答案／開關例句與挖空翻譯／回溯改答／評分", ["Space", "E", "T", "←", "→", "1", "2", "3"]),
        ("一次關閉查詞區、收合翻譯、停止朗讀與關閉彈窗", ["Esc"])
    ]

    static let retentionOptions: [(value: Double, title: String)] = [
        (0.80, "80% 輕鬆"),
        (0.85, "85% 標準"),
        (0.90, "90% 嚴格")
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
            VStack(alignment: .leading, spacing: 26) {
                Text("設定")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.leading, appState.sidebarCollapsed ? 24 : 0)

                appearanceAndReadingSection
                shortcutsSection
                backupSection
                licensesSection
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(.horizontal, 36)
            .padding(.top, 34)
            .padding(.bottom, 84)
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
            Text("匯入備份檔「\(pendingImportURL?.lastPathComponent ?? "")」將會取代本機現有的所有文章、翻譯快取、單字庫與設定。建議先匯出目前資料作為備份。")
        }
    }

    // MARK: - Appearance & Reading Section

    private var appearanceAndReadingSection: some View {
        settingsGroup(title: "外觀與閱讀") {
            VStack(spacing: 0) {
                // 1. Theme selector
                settingsRow(
                    title: "外觀主題",
                    subtitle: "切換淺色、暖紙與深色底色，自動適配五種螢光筆對比效果"
                ) {
                    HStack(spacing: 6) {
                        ForEach(Self.themeOrder, id: \.self) { theme in
                            themeOptionButton(theme)
                        }
                    }
                }

                rowDivider

                // 2. Font size selector + live English preview
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 16) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("閱讀文字大小")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(palette.inkPrimary)
                            Text("目前為「\(appState.preferences.fontSize.labelZh)」（\(Int(appState.preferences.fontSize.bodyFontSize)) pt）")
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.inkMuted)
                        }

                        Spacer(minLength: 12)

                        fontSizeSelector
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("即時字級預覽")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.inkMuted)
                        Text("Deep reading rewards patience: every clear sentence becomes a quiet anchor for lasting vocabulary.")
                            .font(.custom("Georgia", size: appState.preferences.fontSize.bodyFontSize))
                            .foregroundStyle(palette.inkPrimary)
                            .lineSpacing(6)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 15)

                rowDivider

                // 3. Speech rate selector + live preview (#21)
                settingsRow(
                    title: "朗讀速度",
                    subtitle: "套用於文章整句、查詞單字與單字庫例句朗讀（目前為「\(appState.preferences.speechRate.displayTitle)」）"
                ) {
                    HStack(spacing: 8) {
                        speechRateSelector
                        speechPreviewButton
                    }
                }

                rowDivider

                // 4. Extended highlights toggle
                settingsRow(
                    title: "文章中顯示其他詞性與關聯字標記",
                    subtitle: "以柔和淡紫虛線底線標示其他詞性、以淡粉虛線底線標示關聯字"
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

                // 5. English definitions toggle (#28)
                settingsRow(
                    title: "顯示單字英文釋義",
                    subtitle: "在查詞區與單字庫的中文釋義下方顯示英文釋義；若該詞性無中文仍會自動保留英文"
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

                rowDivider

                // 6. FSRS target retention selector (#32)
                settingsRow(
                    title: "FSRS 測驗目標保留率",
                    subtitle: "控制字卡測驗的複習間隔：保留率越低題量越輕鬆，越高則複習更嚴格（預設 85% 標準）"
                ) {
                    retentionSelector
                }
            }
        }
    }

    private func themeOptionButton(_ theme: AppTheme) -> some View {
        let isSelected = appState.preferences.theme == theme
        let preview = ThemePalette.forTheme(theme)

        return Button {
            appState.updatePreferences { $0.theme = theme }
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(preview.bgCanvas)
                        .frame(width: 14, height: 14)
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
                    .foregroundStyle(isSelected ? palette.accent : palette.inkSecondary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? palette.bgActive : palette.bgSurfaceSoft)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var retentionSelector: some View {
        HStack(spacing: 3) {
            ForEach(Self.retentionOptions, id: \.value) { option in
                let isSelected = abs(appState.preferences.desiredRetention - option.value) < 0.005
                Button {
                    appState.updatePreferences { $0.desiredRetention = option.value }
                } label: {
                    Text(option.title)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? palette.bgSurface : Color.clear)
                                .shadow(color: isSelected ? Color.black.opacity(0.06) : .clear, radius: 2, y: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private var fontSizeSelector: some View {
        HStack(spacing: 3) {
            ForEach(ReaderFontSize.allCases, id: \.self) { size in
                let isSelected = appState.preferences.fontSize == size
                Button {
                    appState.updatePreferences { $0.fontSize = size }
                } label: {
                    Text(size.labelZh)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? palette.bgSurface : Color.clear)
                                .shadow(color: isSelected ? Color.black.opacity(0.06) : .clear, radius: 2, y: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private var speechRateSelector: some View {
        HStack(spacing: 2) {
            ForEach(SpeechRate.allCases, id: \.self) { rate in
                let isSelected = appState.preferences.speechRate == rate
                Button {
                    appState.updatePreferences { $0.speechRate = rate }
                    appState.speak(Self.speechPreviewSentence)
                } label: {
                    Text(rate.displayTitle)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? palette.bgSurface : Color.clear)
                                .shadow(color: isSelected ? Color.black.opacity(0.06) : .clear, radius: 2, y: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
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

    // MARK: - Keyboard Shortcuts Section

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
                            ForEach(Array(item.keys.enumerated()), id: \.offset) { idx, key in
                                if idx > 0 {
                                    Text("/")
                                        .font(.system(size: 12))
                                        .foregroundStyle(palette.inkMuted)
                                }
                                keycap(key)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 15)
        }
    }

    private func keycap(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 12, weight: .semibold, design: .monospaced))
            .foregroundStyle(palette.inkPrimary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(palette.borderStrong, lineWidth: 1)
            )
    }

    // MARK: - Personal Database Backup Section

    private var backupSection: some View {
        settingsGroup(title: "個人資料庫備份") {
            settingsRow(
                title: "本機 SQLite 資料庫",
                subtitle: "文章、整句翻譯快取、單字庫、專有名詞筆記與偏好設定皆完整存於本機"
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

    // MARK: - Open-Source Dictionary Licenses Section

    private var licensesSection: some View {
        let dbLicenses = appState.service.dictionaryLicenses()
        let licenses = dbLicenses.isEmpty ? Self.fallbackLicenses : dbLicenses

        return settingsGroup(title: "開源詞典資料與授權鳴謝") {
            DisclosureGroup(isExpanded: $showLicenses) {
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(licenses) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(item.name)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(palette.inkPrimary)

                                Text(item.license)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(palette.accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 4, style: .continuous))

                                Spacer(minLength: 4)

                                if let urlStr = item.url, let url = URL(string: urlStr) {
                                    Link("來源", destination: url)
                                        .font(.system(size: 12))
                                        .foregroundStyle(palette.accent)
                                }
                            }

                            if let note = item.note, !note.isEmpty {
                                Text(note)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.inkMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(.top, 10)
            } label: {
                Text("開源詞典資料與授權鳴謝")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)
            }
            .tint(palette.inkSecondary)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
    }

    // MARK: - Reusable Layout Chrome

    private func settingsGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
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
                    .font(.system(size: 15, weight: .medium))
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
        panel.nameFieldStringValue = "english-reading-backup-\(dateStamp).sqlite"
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
