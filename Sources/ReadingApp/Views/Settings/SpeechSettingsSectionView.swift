import Foundation
import ReadingCore
import SwiftUI

/// 純函式呈現與篩選助手，讓設定頁方案 B 的狀態顯示、Intel 隱藏分流與 28 組／系統聲線篩選搜尋皆可離線單元測試。
public enum SpeechSettingsPresentationHelper {
    public static func shouldShowDualEngineCards(supportsLocalNeuralTTS: Bool) -> Bool {
        supportsLocalNeuralTTS
    }

    public static func formatByteCount(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 MB" }
        let mb = Double(bytes) / (1024.0 * 1024.0)
        if mb >= 1024 {
            return String(format: "%.2f GB", mb / 1024.0)
        }
        return String(format: "%.0f MB", max(1, mb.rounded()))
    }

    public static func filterNeuralVoices(
        group: NeuralVoiceGroup?,
        query: String
    ) -> [NeuralVoiceDescriptor] {
        let base = NeuralVoiceCatalog.voices(in: group)
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter { voice in
            voice.displayName.lowercased().contains(q)
                || voice.id.lowercased().contains(q)
                || voice.styleNote.lowercased().contains(q)
                || voice.group.displayTitle.lowercased().contains(q)
                || voice.group.shortAccentLabel.lowercased().contains(q)
        }
    }

    public static func filterSystemVoices(
        _ voices: [SystemVoiceDescriptor],
        group: SystemVoiceAccentGroup?,
        query: String
    ) -> [SystemVoiceDescriptor] {
        let byGroup = group.map { target in voices.filter { $0.accentGroup == target } } ?? voices
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return byGroup }
        return byGroup.filter { voice in
            voice.name.lowercased().contains(q)
                || voice.id.lowercased().contains(q)
                || voice.language.lowercased().contains(q)
                || voice.localeBadge.lowercased().contains(q)
                || voice.accentGroup.displayTitle.lowercased().contains(q)
                || voice.qualityLabel.lowercased().contains(q)
        }
    }
}

/// 設定頁「朗讀與測驗」的方案 B 雙引擎卡片、模型兩階段管理與內嵌雙欄聲線抽屜（#123、#124）。
struct SpeechSettingsSectionView: View {
    let appState: AppState
    let palette: ThemePalette

    @State private var isVoiceDrawerExpanded: Bool
    @State private var selectedNeuralGroup: NeuralVoiceGroup? = nil
    @State private var selectedSystemGroup: SystemVoiceAccentGroup? = nil
    @State private var voiceSearchQuery: String = ""
    @State private var showDeleteModelConfirmation: Bool = false
    @Environment(\.interfaceScale) private var uiScale

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    init(appState: AppState, palette: ThemePalette, initiallyExpanded: Bool = false) {
        self.appState = appState
        self.palette = palette
        self._isVoiceDrawerExpanded = State(initialValue: initiallyExpanded)
    }

    private var composite: CompositeSpeechService? {
        appState.compositeSpeechService
    }

    private var supportsNeural: Bool {
        SpeechSettingsPresentationHelper.shouldShowDualEngineCards(
            supportsLocalNeuralTTS: appState.supportsLocalNeuralTTS
        )
    }

    private var modelState: NeuralTTSModelState {
        appState.neuralTTSModelState
    }

    private var activeEngine: SpeechEngineKind {
        appState.effectiveSpeechEngine
    }

    private var systemVoices: [SystemVoiceDescriptor] {
        composite?.availableSystemVoices() ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: s.pt(22)) {
            engineAndVoiceGroup
            rateAndAutoSpeakGroup
        }
        .onChange(of: isVoiceDrawerExpanded) { oldValue, newValue in
            if oldValue && !newValue {
                appState.cleanupTemporaryNeuralVoices(stopActivePreview: true)
            }
        }
        .onDisappear {
            if isVoiceDrawerExpanded {
                isVoiceDrawerExpanded = false
            }
            appState.cleanupTemporaryNeuralVoices(stopActivePreview: true)
        }
        .alert("確定要刪除本機 TTS 朗讀模型？", isPresented: $showDeleteModelConfirmation) {
            Button("取消", role: .cancel) {}
            Button("刪除並釋放空間", role: .destructive) {
                isVoiceDrawerExpanded = false
                appState.deleteNeuralTTSModel()
            }
        } message: {
            Text("這將移除本機儲存的 TTS 朗讀神經模型與已下載聲線檔案，並自動切回系統朗讀。日後隨時可重新下載。")
        }
    }

    // MARK: - Block 1: 引擎雙卡 ＋ 模型兩階段管理 ＋ 內嵌雙欄聲線抽屜

    private var engineAndVoiceGroup: some View {
        settingsGroup(title: supportsNeural ? "朗讀引擎與聲線" : "系統朗讀與聲線") {
            VStack(spacing: 0) {
                if supportsNeural {
                    dualEngineCardsSection
                        .padding(.horizontal, s.pt(18))
                        .padding(.top, s.pt(16))
                        .padding(.bottom, s.pt(14))

                    modelLifecycleBanner
                        .padding(.horizontal, s.pt(18))
                        .padding(.bottom, s.pt(16))

                    rowDivider
                }

                voiceSummaryRow

                if isVoiceDrawerExpanded {
                    rowDivider
                    inlineVoiceDrawer
                }
            }
        }
    }

    private var dualEngineCardsSection: some View {
        HStack(alignment: .top, spacing: s.pt(12)) {
            engineCard(
                kind: .system,
                icon: "waveform",
                title: "系統朗讀",
                subtitle: "macOS 內建英文聲線，免下載即時啟用",
                badgeText: activeEngine == .system ? "使用中" : "隨時可用",
                badgeIsAccent: activeEngine == .system,
                isSelected: activeEngine == .system,
                isInteractive: true
            ) {
                if isVoiceDrawerExpanded && activeEngine == .localNeural {
                    appState.cleanupTemporaryNeuralVoices(stopActivePreview: true)
                }
                voiceSearchQuery = ""
                appState.selectSpeechEngine(.system)
            }

            engineCard(
                kind: .localNeural,
                icon: "sparkles",
                title: "TTS 朗讀",
                subtitle: "本機離線神經語音（Kokoro-82M），自然抑揚頓挫",
                badgeText: neuralCardBadgeText,
                badgeIsAccent: activeEngine == .localNeural || modelState.isBusy,
                isSelected: activeEngine == .localNeural,
                isInteractive: modelState.isReady || modelState == .notDownloaded || isFailedState
            ) {
                switch modelState {
                case .ready:
                    voiceSearchQuery = ""
                    appState.selectSpeechEngine(.localNeural)
                case .notDownloaded, .failed:
                    appState.startNeuralTTSModelDownload()
                case .downloading, .compiling:
                    break
                }
            }
        }
    }

    private var isFailedState: Bool {
        if case .failed = modelState { return true }
        return false
    }

    private var neuralCardBadgeText: String {
        switch modelState {
        case .notDownloaded:
            return "尚未下載"
        case .downloading(let progress, _, _):
            return "下載中 \(Int((progress * 100).rounded()))%"
        case .compiling:
            return "最佳化中"
        case .ready(let bytes):
            let size = SpeechSettingsPresentationHelper.formatByteCount(bytes)
            return activeEngine == .localNeural ? "使用中 · \(size)" : "已就緒 · \(size)"
        case .failed:
            return "下載失敗"
        }
    }

    private func engineCard(
        kind: SpeechEngineKind,
        icon: String,
        title: String,
        subtitle: String,
        badgeText: String,
        badgeIsAccent: Bool,
        isSelected: Bool,
        isInteractive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: s.pt(8)) {
                HStack(alignment: .center, spacing: s.pt(8)) {
                    Image(systemName: icon)
                        .font(s.icon(13.5, weight: .semibold))
                        .foregroundStyle(isSelected ? palette.accent : palette.inkSecondary)

                    Text(title)
                        .font(s.font(14, weight: .semibold))
                        .foregroundStyle(isSelected ? palette.accent : palette.inkPrimary)

                    Spacer(minLength: s.pt(4))

                    Text(badgeText)
                        .font(s.font(11, weight: .semibold))
                        .foregroundStyle(badgeIsAccent ? palette.accent : palette.inkMuted)
                        .padding(.horizontal, s.pt(7))
                        .padding(.vertical, s.pt(2.5))
                        .background(
                            (badgeIsAccent ? palette.accentSoft : palette.bgSurface),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(
                                badgeIsAccent ? palette.accent.opacity(0.35) : palette.borderHairline,
                                lineWidth: 1
                            )
                        )
                }

                Text(subtitle)
                    .font(s.font(12))
                    .foregroundStyle(palette.inkMuted)
                    .lineSpacing(s.pt(2))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, s.pt(14))
            .padding(.vertical, s.pt(13))
            .frame(maxWidth: .infinity, minHeight: s.pt(84), alignment: .topLeading)
            .background(
                isSelected ? palette.accentSoft : palette.bgSurfaceSoft,
                in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: isSelected ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isInteractive)
        .pointingHandHover()
    }

    @ViewBuilder
    private var modelLifecycleBanner: some View {
        switch modelState {
        case .notDownloaded:
            HStack(alignment: .center, spacing: s.pt(14)) {
                VStack(alignment: .leading, spacing: s.pt(2)) {
                    Text("按需下載本機神經語音模型（約 425 MB）")
                        .font(s.font(13, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                    Text("不打包進安裝檔；首次一次性編譯完成後會自動清理原始檔並減半硬碟空間。")
                        .font(s.font(12))
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: s.pt(8))

                Button {
                    appState.startNeuralTTSModelDownload()
                } label: {
                    Label("下載 TTS 朗讀模型", systemImage: "arrow.down.circle")
                        .font(s.font(12.5, weight: .semibold))
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, s.pt(12))
                        .padding(.vertical, s.pt(7))
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }
            .padding(.horizontal, s.pt(14))
            .padding(.vertical, s.pt(11))
            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )

        case .downloading(let progress, let received, let total):
            VStack(alignment: .leading, spacing: s.pt(8)) {
                HStack(alignment: .center, spacing: s.pt(10)) {
                    VStack(alignment: .leading, spacing: s.pt(2)) {
                        Text("步驟 1 / 2：下載 TTS 朗讀模型（\(Int((progress * 100).rounded()))%）")
                            .font(s.font(13, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)
                        Text("已下載 \(SpeechSettingsPresentationHelper.formatByteCount(received)) / \(SpeechSettingsPresentationHelper.formatByteCount(total))，期間閱讀區仍可正常使用系統朗讀")
                            .font(s.font(12))
                            .foregroundStyle(palette.inkMuted)
                    }

                    Spacer(minLength: s.pt(8))

                    Button {
                        appState.cancelNeuralTTSModelDownload()
                    } label: {
                        Text("取消")
                            .font(s.font(12.5, weight: .medium))
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, s.pt(11))
                            .padding(.vertical, s.pt(5))
                            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                    .stroke(palette.borderStrong, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .pointingHandHover()
                }

                ProgressView(value: min(1.0, max(0.0, progress)))
                    .progressViewStyle(.linear)
                    .tint(palette.accent)
            }
            .padding(.horizontal, s.pt(14))
            .padding(.vertical, s.pt(12))
            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                    .stroke(palette.accent.opacity(0.35), lineWidth: 1)
            )

        case .compiling(let progress):
            VStack(alignment: .leading, spacing: s.pt(8)) {
                HStack(alignment: .center, spacing: s.pt(10)) {
                    ProgressView()
                        .controlSize(.small)
                    VStack(alignment: .leading, spacing: s.pt(2)) {
                        Text("步驟 2 / 2：首次神經引擎最佳化編譯（約 10–30 秒）")
                            .font(s.font(13, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)
                        Text("僅第一次需要；完成後將自動清理可刪原始模型包並切換啟用 TTS 朗讀。")
                            .font(s.font(12))
                            .foregroundStyle(palette.inkMuted)
                    }
                    Spacer(minLength: 0)
                }

                ProgressView(value: min(1.0, max(0.05, progress)))
                    .progressViewStyle(.linear)
                    .tint(palette.accent)
            }
            .padding(.horizontal, s.pt(14))
            .padding(.vertical, s.pt(12))
            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                    .stroke(palette.accent.opacity(0.35), lineWidth: 1)
            )

        case .failed(let message):
            HStack(alignment: .center, spacing: s.pt(12)) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(s.icon(14, weight: .regular))
                    .foregroundStyle(palette.hlUnknownDot)

                VStack(alignment: .leading, spacing: s.pt(2)) {
                    Text("模型準備未完成")
                        .font(s.font(13, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                    Text(message)
                        .font(s.font(12))
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: s.pt(8))

                Button {
                    appState.startNeuralTTSModelDownload()
                } label: {
                    Text("重試")
                        .font(s.font(12.5, weight: .semibold))
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, s.pt(12))
                        .padding(.vertical, s.pt(6))
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }
            .padding(.horizontal, s.pt(14))
            .padding(.vertical, s.pt(11))
            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                    .stroke(palette.hlUnknownDot.opacity(0.45), lineWidth: 1)
            )

        case .ready(let diskBytes):
            HStack(alignment: .center, spacing: s.pt(12)) {
                Image(systemName: "checkmark.circle.fill")
                    .font(s.icon(13.5, weight: .regular))
                    .foregroundStyle(palette.hlMasteredDot)

                Text("本機模型已就緒（佔用 \(SpeechSettingsPresentationHelper.formatByteCount(diskBytes)) · 閒置 3 分鐘自動釋放記憶體）")
                    .font(s.font(12))
                    .foregroundStyle(palette.inkMuted)

                Spacer(minLength: s.pt(8))

                Button {
                    showDeleteModelConfirmation = true
                } label: {
                    Text("刪除模型")
                        .font(s.font(12, weight: .medium))
                        .foregroundStyle(palette.hlUnknownInk)
                        .padding(.horizontal, s.pt(10))
                        .padding(.vertical, s.pt(4.5))
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }
            .padding(.horizontal, s.pt(14))
            .padding(.vertical, s.pt(9))
            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
        }
    }

    // MARK: - Voice Summary Row & Inline 2-Column Drawer (#124)

    private var activeVoiceSummaryTitle: String {
        if activeEngine == .localNeural {
            let voice = NeuralVoiceCatalog.descriptor(for: appState.preferences.neuralSpeechVoiceId)
                ?? NeuralVoiceCatalog.allVoices[0]
            let defaultMark = voice.isDefault ? " · 預設" : ""
            return "\(voice.displayName)（\(voice.group.displayTitle)\(defaultMark)）"
        } else {
            if let resolved = composite?.resolvedSystemVoiceDescriptor() {
                return "\(resolved.name)（\(resolved.accentGroup.displayTitle) · \(resolved.localeBadge)）"
            }
            return "系統預設英文聲線"
        }
    }

    private var voiceSummaryRow: some View {
        HStack(alignment: .center, spacing: s.pt(14)) {
            VStack(alignment: .leading, spacing: s.pt(2)) {
                Text("目前\(activeEngine.displayTitle)聲線")
                    .font(s.font(14.5, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)
                Text(activeVoiceSummaryTitle)
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkMuted)
            }

            Spacer(minLength: s.pt(12))

            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    isVoiceDrawerExpanded.toggle()
                }
            } label: {
                HStack(spacing: s.pt(5)) {
                    Text(isVoiceDrawerExpanded ? "收合清單" : "展開挑選")
                        .font(s.font(12.5, weight: .semibold))
                    Image(systemName: isVoiceDrawerExpanded ? "chevron.up" : "chevron.down")
                        .font(s.icon(10.5, weight: .semibold))
                }
                .foregroundStyle(palette.accent)
                .padding(.horizontal, s.pt(11))
                .padding(.vertical, s.pt(6))
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                        .stroke(palette.accent.opacity(0.35), lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandHover()
        }
        .padding(.horizontal, s.pt(18))
        .padding(.vertical, s.pt(14))
    }

    private var inlineVoiceDrawer: some View {
        VStack(alignment: .leading, spacing: s.pt(12)) {
            // Filter pills + search field
            VStack(alignment: .leading, spacing: s.pt(10)) {
                if activeEngine == .localNeural {
                    neuralGroupFilterPills
                } else {
                    systemGroupFilterPills
                }

                voiceSearchField
            }

            if let voiceErr = composite?.voiceDownloadError {
                HStack(spacing: s.pt(6)) {
                    Image(systemName: "exclamationmark.circle")
                        .font(s.icon(12, weight: .regular))
                        .foregroundStyle(palette.hlUnknownDot)
                    Text(voiceErr)
                        .font(s.font(12))
                        .foregroundStyle(palette.hlUnknownInk)
                }
            }

            if activeEngine == .localNeural {
                neuralVoiceGrid
                Text("點擊任一聲線即會立即試聽並套用；未選用的試聽暫存聲線會在收合清單或離開設定頁時自動清理（保留目前聲線與預設 af_heart）。")
                    .font(s.font(11.5))
                    .foregroundStyle(palette.inkMuted)
            } else {
                systemVoiceGrid
            }
        }
        .padding(.horizontal, s.pt(18))
        .padding(.vertical, s.pt(14))
        .background(palette.bgCanvas.opacity(0.45))
    }

    private var neuralGroupFilterPills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: s.pt(6)) {
                filterPill(
                    title: "全部（\(NeuralVoiceCatalog.allVoices.count)）",
                    isSelected: selectedNeuralGroup == nil
                ) {
                    selectedNeuralGroup = nil
                }

                ForEach(NeuralVoiceGroup.allCases) { group in
                    let count = NeuralVoiceCatalog.voices(in: group).count
                    filterPill(
                        title: "\(group.displayTitle)（\(count)）",
                        isSelected: selectedNeuralGroup == group
                    ) {
                        selectedNeuralGroup = group
                    }
                }
            }
        }
    }

    private var systemGroupFilterPills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: s.pt(6)) {
                filterPill(
                    title: "全部（\(systemVoices.count)）",
                    isSelected: selectedSystemGroup == nil
                ) {
                    selectedSystemGroup = nil
                }

                ForEach(SystemVoiceAccentGroup.allCases) { group in
                    let count = systemVoices.filter { $0.accentGroup == group }.count
                    filterPill(
                        title: "\(group.displayTitle)（\(count)）",
                        isSelected: selectedSystemGroup == group
                    ) {
                        selectedSystemGroup = group
                    }
                }
            }
        }
    }

    private func filterPill(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(s.font(12, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? palette.accent : palette.inkSecondary)
                .padding(.horizontal, s.pt(10))
                .padding(.vertical, s.pt(5))
                .background(
                    isSelected ? palette.accentSoft : palette.bgSurface,
                    in: Capsule()
                )
                .overlay(
                    Capsule().stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    private var voiceSearchField: some View {
        HStack(spacing: s.pt(8)) {
            Image(systemName: "magnifyingglass")
                .font(s.icon(12.5, weight: .regular))
                .foregroundStyle(palette.inkMuted)
            TextField("搜尋聲線名稱、口音或風格…", text: $voiceSearchQuery)
                .textFieldStyle(.plain)
                .font(s.font(13))
                .foregroundStyle(palette.inkPrimary)
            if !voiceSearchQuery.isEmpty {
                Button {
                    voiceSearchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(s.icon(12, weight: .regular))
                        .foregroundStyle(palette.inkMuted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, s.pt(10))
        .padding(.vertical, s.pt(7))
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private var neuralVoiceGrid: some View {
        let filtered = SpeechSettingsPresentationHelper.filterNeuralVoices(
            group: selectedNeuralGroup,
            query: voiceSearchQuery
        )
        let columns = [
            GridItem(.flexible(), spacing: s.pt(10), alignment: .top),
            GridItem(.flexible(), spacing: s.pt(10), alignment: .top)
        ]

        return Group {
            if filtered.isEmpty {
                Text("找不到符合「\(voiceSearchQuery)」的 TTS 朗讀聲線")
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkMuted)
                    .padding(.vertical, s.pt(12))
            } else {
                LazyVGrid(columns: columns, spacing: s.pt(10)) {
                    ForEach(filtered) { voice in
                        neuralVoiceCard(voice)
                    }
                }
            }
        }
    }

    private func neuralVoiceCard(_ voice: NeuralVoiceDescriptor) -> some View {
        let isSelected = appState.preferences.neuralSpeechVoiceId == voice.id
        let isDownloaded = voice.isDefault || (composite?.downloadedNeuralVoices.contains(voice.id) ?? false)
        let isDownloading = composite?.downloadingVoiceId == voice.id
        let isPreviewing = appState.isSpeaking && composite?.previewingVoiceId == voice.id && !isDownloading

        return Button {
            appState.selectNeuralSpeechVoice(voice.id, previewText: SettingsView.speechPreviewSentence)
        } label: {
            VStack(alignment: .leading, spacing: s.pt(6)) {
                HStack(alignment: .center, spacing: s.pt(6)) {
                    Text(voice.displayName)
                        .font(s.font(13.5, weight: .semibold))
                        .foregroundStyle(isSelected ? palette.accent : palette.inkPrimary)
                        .lineLimit(1)

                    Text(voice.group.shortAccentLabel)
                        .font(s.font(10.5, weight: .medium))
                        .foregroundStyle(palette.inkSecondary)
                        .padding(.horizontal, s.pt(5.5))
                        .padding(.vertical, s.pt(1.5))
                        .background(palette.bgSurfaceSoft, in: Capsule())

                    if voice.isDefault {
                        Text("預設")
                            .font(s.font(10.5, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, s.pt(5.5))
                            .padding(.vertical, s.pt(1.5))
                            .background(palette.accentSoft, in: Capsule())
                    }

                    Spacer(minLength: s.pt(4))

                    if isPreviewing {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(s.icon(11.5, weight: .regular))
                            .foregroundStyle(palette.accent)
                    } else if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(s.icon(12.5, weight: .regular))
                            .foregroundStyle(palette.accent)
                    } else if isDownloaded {
                        Text("已就緒")
                            .font(s.font(10.5))
                            .foregroundStyle(palette.inkMuted)
                    } else {
                        HStack(spacing: s.pt(3)) {
                            Image(systemName: "arrow.down.circle")
                                .font(s.icon(10.5, weight: .regular))
                            Text("0.5 MB")
                                .font(s.font(10.5))
                        }
                        .foregroundStyle(palette.inkMuted)
                    }
                }

                Text("\(voice.styleNote) · \(voice.id)")
                    .font(s.font(11.5))
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(1)

                if isDownloading {
                    ProgressView(value: min(1.0, max(0.05, composite?.voiceDownloadProgress ?? 0.1)))
                        .progressViewStyle(.linear)
                        .tint(palette.accent)
                }
            }
            .padding(.horizontal, s.pt(12))
            .padding(.vertical, s.pt(10))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? palette.accentSoft : palette.bgSurface,
                in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: isSelected ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    private var systemVoiceGrid: some View {
        let filtered = SpeechSettingsPresentationHelper.filterSystemVoices(
            systemVoices,
            group: selectedSystemGroup,
            query: voiceSearchQuery
        )
        let activeId = composite?.resolvedSystemVoiceDescriptor()?.id
        let columns = [
            GridItem(.flexible(), spacing: s.pt(10), alignment: .top),
            GridItem(.flexible(), spacing: s.pt(10), alignment: .top)
        ]

        return Group {
            if filtered.isEmpty {
                Text("找不到符合條件的系統英文聲線")
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkMuted)
                    .padding(.vertical, s.pt(12))
            } else {
                LazyVGrid(columns: columns, spacing: s.pt(10)) {
                    ForEach(filtered) { voice in
                        let isSelected = activeId == voice.id
                        let isPreviewing = appState.isSpeaking && composite?.previewingVoiceId == voice.id
                        Button {
                            appState.selectSystemSpeechVoice(voice.id, previewText: SettingsView.speechPreviewSentence)
                        } label: {
                            HStack(alignment: .center, spacing: s.pt(8)) {
                                VStack(alignment: .leading, spacing: s.pt(3)) {
                                    HStack(spacing: s.pt(6)) {
                                        Text(voice.name)
                                            .font(s.font(13.5, weight: .semibold))
                                            .foregroundStyle(isSelected ? palette.accent : palette.inkPrimary)
                                            .lineLimit(1)
                                        Text(voice.localeBadge)
                                            .font(s.font(10.5, weight: .medium, design: .monospaced))
                                            .foregroundStyle(palette.inkSecondary)
                                            .padding(.horizontal, s.pt(5))
                                            .padding(.vertical, s.pt(1))
                                            .background(palette.bgSurfaceSoft, in: Capsule())
                                    }
                                    Text("\(voice.accentGroup.displayTitle) · \(voice.qualityLabel)")
                                        .font(s.font(11.5))
                                        .foregroundStyle(palette.inkMuted)
                                }

                                Spacer(minLength: s.pt(4))

                                if isPreviewing {
                                    Image(systemName: "speaker.wave.2.fill")
                                        .font(s.icon(11.5, weight: .regular))
                                        .foregroundStyle(palette.accent)
                                } else if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(s.icon(12.5, weight: .regular))
                                        .foregroundStyle(palette.accent)
                                }
                            }
                            .padding(.horizontal, s.pt(12))
                            .padding(.vertical, s.pt(10))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                isSelected ? palette.accentSoft : palette.bgSurface,
                                in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                                    .stroke(isSelected ? palette.accent : palette.borderHairline, lineWidth: isSelected ? 1.5 : 1)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .pointingHandHover()
                    }
                }
            }
        }
    }

    // MARK: - Block 2: 朗讀速度與自動發音

    private var rateAndAutoSpeakGroup: some View {
        settingsGroup(title: "朗讀速度與自動發音") {
            VStack(spacing: 0) {
                settingsRow(
                    title: "朗讀速度",
                    subtitle: "套用於整句、查詞與例句朗讀（目前為「\(appState.preferences.speechRate.displayTitle)」）"
                ) {
                    HStack(spacing: s.pt(10)) {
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

    private var speechRateSelector: some View {
        HStack(spacing: s.pt(2)) {
            ForEach(SpeechRate.allCases, id: \.self) { rate in
                let selected = appState.preferences.speechRate == rate
                Button {
                    appState.updatePreferences { $0.speechRate = rate }
                    appState.speak(SettingsView.speechPreviewSentence)
                } label: {
                    Text(rate.displayTitle)
                        .font(s.font(12.5, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? palette.inkPrimary : palette.inkSecondary)
                        .padding(.horizontal, s.pt(9))
                        .padding(.vertical, s.pt(5))
                        .background(
                            RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                .fill(selected ? palette.bgSurface : Color.clear)
                                .shadow(color: selected ? Color.black.opacity(0.08) : .clear, radius: s.pt(2), y: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(s.pt(3))
        .themedSurface(fill: palette.bgSurfaceSoft, border: palette.borderHairline, cornerRadius: s.pt(8))
    }

    private var speechPreviewButton: some View {
        let isPreviewing = appState.isSpeaking && appState.speakingText == SettingsView.speechPreviewSentence
        return Button {
            appState.toggleSpeak(SettingsView.speechPreviewSentence)
        } label: {
            HStack(spacing: s.pt(4)) {
                Image(systemName: isPreviewing ? "stop.fill" : "speaker.wave.2")
                    .font(s.icon(11.5, weight: .semibold))
                Text(isPreviewing ? "停止" : "試聽")
                    .font(s.font(12.5, weight: .medium))
            }
            .foregroundStyle(isPreviewing ? palette.accent : palette.inkPrimary)
            .padding(.horizontal, s.pt(10))
            .padding(.vertical, s.pt(6))
            .background(
                isPreviewing ? palette.accentSoft : palette.bgSurfaceSoft,
                in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                    .stroke(isPreviewing ? palette.accent : palette.borderStrong, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help(isPreviewing ? "停止試聽" : "以目前引擎、聲線與語速試聽英文例句")
    }

    // MARK: - Local Chrome Helpers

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
}
