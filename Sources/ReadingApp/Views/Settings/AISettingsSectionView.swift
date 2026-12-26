import AppKit
import SwiftUI
import ReadingCore

private extension AIProviderConnectionStatus {
    func dotColor(in palette: ThemePalette) -> Color {
        switch self {
        case .connected: return palette.hlMasteredDot
        case .authInvalid: return palette.hlUnknownDot
        case .unconfigured: return palette.borderStrong
        }
    }
}

private struct ProviderTriggerBottomYKey: PreferenceKey {
    static let defaultValue: CGFloat = 148
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let candidate = nextValue()
        if candidate > 0 { value = candidate }
    }
}

/// Settings AI tab:
/// 1. API 與模型選擇 (5 providers compact status list -> click opens dedicated sheet)
/// 2. 模型優先順序 (unified card with 文字模型 & 決策模型 sublists + progressive quota drawer)
/// 3. AI 閱讀輔助功能 (5 independent switches with empty-queue auto-lock & preference preservation)
struct AISettingsSectionView: View {
    let appState: AppState
    let palette: ThemePalette

    struct ProviderSheetContext: Identifiable, Equatable {
        let provider: AIProviderKind
        let initialQueue: AIModelQueueKind
        let allowProviderSwitching: Bool
        var id: String { "\(provider.rawValue)::\(initialQueue.rawValue)::\(allowProviderSwitching)" }
    }

    @State private var activeProviderSheet: ProviderSheetContext? = nil
    @State private var expandedQuotaKey: String? = nil
    @Environment(\.interfaceScale) private var uiScale

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        let _ = appState.aiRuntimeRevision
        VStack(alignment: .leading, spacing: s.pt(22)) {
            providersSection
            unifiedPriorityQueuesSection
            aiFeaturesSection
        }
        .glossaBackdropModal(
            isPresented: activeProviderSheet != nil,
            palette: palette,
            onDismiss: { activeProviderSheet = nil }
        ) {
            if let context = activeProviderSheet {
                AIProviderConfigSheet(
                    appState: appState,
                    palette: palette,
                    provider: context.provider,
                    initialTargetQueue: context.initialQueue,
                    allowProviderSwitching: context.allowProviderSwitching,
                    onDismiss: { activeProviderSheet = nil }
                )
                .id(context.id)
                .environment(\.interfaceScale, uiScale)
            }
        }
    }

    // MARK: - Block 1: API 與模型選擇 (#109)

    private var providersSection: some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                Text("API 與模型選擇")
                    .font(s.font(13.5, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)

                Spacer(minLength: s.pt(8))

                Text("金鑰僅存於 macOS Keychain，不隨備份匯出")
                    .font(s.font(12))
                    .foregroundStyle(palette.inkMuted)
            }

            VStack(spacing: 0) {
                ForEach(Array(AIProviderKind.allCases.enumerated()), id: \.element.id) { idx, provider in
                    if idx > 0 {
                        rowDivider
                    }
                    providerRow(provider)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(11), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
        }
    }

    private func providerRow(_ provider: AIProviderKind) -> some View {
        let status = appState.providerConnectionStatus(for: provider)
        let dotColor = status.dotColor(in: palette)
        let statusColor: Color = switch status {
        case .connected: palette.hlMasteredInk
        case .authInvalid: palette.hlUnknownInk
        case .unconfigured: palette.inkMuted
        }
        let isConfigured = status != .unconfigured

        return HStack(alignment: .center, spacing: s.pt(12)) {
            HStack(alignment: .center, spacing: s.pt(10)) {
                Circle()
                    .fill(dotColor)
                    .frame(width: s.pt(7), height: s.pt(7))

                VStack(alignment: .leading, spacing: s.pt(1)) {
                    Text(provider.displayName)
                        .font(s.font(14, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)

                    Text(status.displayLabel)
                        .font(s.font(12, weight: status == .authInvalid ? .medium : .regular))
                        .foregroundStyle(statusColor)
                }
            }

            Spacer(minLength: s.pt(8))

            Button {
                activeProviderSheet = ProviderSheetContext(
                    provider: provider,
                    initialQueue: .text,
                    allowProviderSwitching: false
                )
            } label: {
                Text(isConfigured ? "管理金鑰與模型" : "設定")
                    .font(s.font(12, weight: isConfigured ? .medium : .semibold))
                    .foregroundStyle(isConfigured ? palette.inkPrimary : palette.accentInk)
                    .padding(.horizontal, s.pt(10))
                    .padding(.vertical, s.pt(5))
                    .background(
                        isConfigured ? palette.bgSurfaceSoft : palette.accent,
                        in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                            .stroke(isConfigured ? palette.borderStrong : Color.clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandHover()
        }
        .padding(.horizontal, s.pt(16))
        .padding(.vertical, s.pt(11))
    }

    // MARK: - Block 2: 統一「模型優先順序」雙清單區塊 (#109)

    private var unifiedPriorityQueuesSection: some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            Text("模型優先順序")
                .font(s.font(13.5, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            VStack(spacing: 0) {
                queueSubsection(for: .text)

                Rectangle()
                    .fill(palette.borderStrong)
                    .frame(height: 1)

                queueSubsection(for: .decision)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(11), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: s.pt(11), style: .continuous))
        }
    }

    private func queueSubsection(for queueKind: AIModelQueueKind) -> some View {
        let models = appState.aiSettings.models(for: queueKind)
        let now = appState.currentAIDate

        return VStack(spacing: 0) {
            HStack(alignment: .center, spacing: s.pt(10)) {
                HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                    Text(queueKind.displayTitle)
                        .font(s.font(13, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                    Text(queueKind.subtitle)
                        .font(s.font(12))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                }

                Spacer(minLength: s.pt(8))

                Button {
                    let defaultProvider = preferredProviderForQueue()
                    activeProviderSheet = ProviderSheetContext(
                        provider: defaultProvider,
                        initialQueue: queueKind,
                        allowProviderSwitching: true
                    )
                } label: {
                    Text("+ 加入模型")
                        .font(s.font(12, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, s.pt(10))
                        .padding(.vertical, s.pt(4.5))
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }
            .padding(.horizontal, s.pt(16))
            .padding(.vertical, s.pt(10))
            .background(palette.bgSurfaceSoft)
            .overlay(alignment: .bottom) {
                rowDivider
            }

            if models.isEmpty {
                HStack(spacing: s.pt(12)) {
                    Text("尚未加入任何\(queueKind.displayTitle)")
                        .font(s.font(13))
                        .foregroundStyle(palette.inkMuted)

                    Spacer()
                }
                .padding(.horizontal, s.pt(16))
                .padding(.vertical, s.pt(15))
            } else {
                ForEach(Array(models.enumerated()), id: \.element.id) { index, model in
                    if index > 0 {
                        rowDivider
                    }
                    let quotaKey = "\(queueKind.rawValue)::\(model.id)"
                    let status = appState.service.aiModelRuntimeStatus(for: model)
                    AIQueueRowView(
                        rank: index + 1,
                        queueKind: queueKind,
                        model: model,
                        status: status,
                        now: now,
                        canMoveUp: index > 0,
                        canMoveDown: index < models.count - 1,
                        isQuotaExpanded: expandedQuotaKey == quotaKey,
                        palette: palette,
                        onToggleQuota: {
                            withAnimation(.easeOut(duration: 0.16)) {
                                expandedQuotaKey = (expandedQuotaKey == quotaKey) ? nil : quotaKey
                            }
                        },
                        onMoveUp: { appState.moveAIModel(from: index, by: -1, queue: queueKind) },
                        onMoveDown: { appState.moveAIModel(from: index, by: 1, queue: queueKind) },
                        onRemove: {
                            if expandedQuotaKey == quotaKey {
                                expandedQuotaKey = nil
                            }
                            appState.removeAIModel(at: index, queue: queueKind)
                        },
                        onUpdateLimits: { rpm, tpm, rpd in
                            appState.updateAIModelLimits(
                                modelConfigId: model.id,
                                queue: queueKind,
                                rpmLimit: rpm,
                                tpmLimit: tpm,
                                rpdLimit: rpd
                            )
                        }
                    )
                }
            }
        }
    }

    private func preferredProviderForQueue() -> AIProviderKind {
        if let connected = AIProviderKind.allCases.first(where: { appState.providerConnectionStatus(for: $0) == .connected }) {
            return connected
        }
        return .google
    }

    // MARK: - Block 3: 五大 AI 閱讀輔助功能開關 (#112)

    private var aiFeaturesSection: some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            // 依 #112 驗收條件：標題旁不顯示多餘的鎖定總說明文字
            Text("AI 閱讀輔助功能")
                .font(s.font(13.5, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            VStack(spacing: 0) {
                ForEach(Array(AIFeatureKind.allCases.enumerated()), id: \.element.id) { idx, feature in
                    if idx > 0 {
                        rowDivider
                    }
                    aiFeatureRow(feature)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(11), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
        }
    }

    private func aiFeatureRow(_ feature: AIFeatureKind) -> some View {
        let isLocked = appState.aiSettings.isFeatureLocked(feature)
        let isEffectiveOn = appState.aiSettings.isFeatureEffectiveEnabled(feature)

        return HStack(alignment: .center, spacing: s.pt(18)) {
            VStack(alignment: .leading, spacing: s.pt(2)) {
                Text(feature.displayTitle)
                    .font(s.font(14.5, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)

                Text(feature.descriptionText)
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)

                if isLocked {
                    Text(feature.emptyQueueLockHint)
                        .font(s.font(12, weight: .medium))
                        .foregroundStyle(palette.hlLearningInk)
                        .padding(.top, s.pt(2))
                }
            }

            Spacer(minLength: s.pt(12))

            Toggle(
                feature.displayTitle,
                isOn: Binding(
                    get: { isEffectiveOn },
                    set: { newValue in
                        guard !isLocked else { return }
                        appState.setAIFeatureEnabled(newValue, for: feature)
                    }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(palette.accent)
            .disabled(isLocked)
        }
        .padding(.horizontal, s.pt(18))
        .padding(.vertical, s.pt(14))
        .opacity(isLocked ? 0.62 : 1.0)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(palette.borderHairline)
            .frame(height: 1)
    }
}

// MARK: - Progressive Disclosure Queue Row

private struct AIQueueRowView: View {
    let rank: Int
    let queueKind: AIModelQueueKind
    let model: AIModelConfig
    let status: AIModelRuntimeStatus
    let now: Date
    let canMoveUp: Bool
    let canMoveDown: Bool
    let isQuotaExpanded: Bool
    let palette: ThemePalette
    let onToggleQuota: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onRemove: () -> Void
    let onUpdateLimits: (Int?, Int?, Int?) -> Void

    @State private var rpmText: String = ""
    @State private var tpmText: String = ""
    @State private var rpdText: String = ""
    @Environment(\.interfaceScale) private var uiScale

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var quotaSummary: String {
        var parts: [String] = []
        if let rpm = model.rpmLimit {
            parts.append("\(rpm) RPM")
        }
        if let rpd = model.rpdLimit {
            parts.append("今日 \(status.usedToday)/\(rpd)")
        } else {
            parts.append("今日 \(status.usedToday)")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        let isCooldown = status.isInCooldown(at: now)

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: s.pt(10)) {
                Text("\(rank)")
                    .font(s.font(12, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: s.pt(22), height: s.pt(22))
                    .background(palette.bgSurfaceSoft, in: Circle())
                    .overlay(Circle().stroke(palette.borderHairline, lineWidth: 1))

                VStack(alignment: .leading, spacing: s.pt(1)) {
                    Text(model.modelId)
                        .font(s.font(13.5, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                    subtitleView
                }

                Spacer(minLength: s.pt(8))

                if status.isProviderAuthInvalid {
                    Text("金鑰無效")
                        .font(s.font(11, weight: .semibold))
                        .foregroundStyle(palette.hlUnknownInk)
                        .padding(.horizontal, s.pt(7))
                        .padding(.vertical, s.pt(2.5))
                        .background(palette.hlUnknownBg, in: Capsule())
                } else if isCooldown {
                    Text("429 冷卻中")
                        .font(s.font(11, weight: .semibold))
                        .foregroundStyle(palette.hlLearningInk)
                        .padding(.horizontal, s.pt(7))
                        .padding(.vertical, s.pt(2.5))
                        .background(palette.hlLearningBg, in: Capsule())
                }

                HStack(spacing: s.pt(5)) {
                    Button(action: onToggleQuota) {
                        Text("額度")
                            .font(s.font(12, weight: isQuotaExpanded ? .semibold : .medium))
                            .foregroundStyle(isQuotaExpanded ? palette.accent : palette.inkPrimary)
                            .padding(.horizontal, s.pt(9))
                            .padding(.vertical, s.pt(4))
                            .background(
                                isQuotaExpanded ? palette.accentSoft : palette.bgSurfaceSoft,
                                in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                    .stroke(isQuotaExpanded ? palette.accent : palette.borderStrong, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)

                    smallButton("↑", disabled: !canMoveUp, action: onMoveUp)
                    smallButton("↓", disabled: !canMoveDown, action: onMoveDown)
                    smallButton("移除", disabled: false, action: onRemove)
                }
            }

            if isQuotaExpanded {
                VStack(alignment: .leading, spacing: s.pt(10)) {
                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(height: 1)
                        .padding(.top, s.pt(10))

                    HStack(spacing: s.pt(10)) {
                        quotaField(label: "RPM（每分鐘次數）", text: $rpmText)
                        quotaField(label: "TPM（每分鐘 Token）", text: $tpmText)
                        quotaField(label: "RPD（每日上限，PT 重置）", text: $rpdText)
                    }

                    Text("今日已用 \(status.usedToday) / \(model.rpdLimit.map(String.init) ?? "不限")（每日 PT 00:00 重置）")
                        .font(s.font(11.5))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, s.pt(16))
        .padding(.vertical, s.pt(12))
        .onAppear {
            syncFields()
        }
        .onChange(of: model) { _, _ in
            syncFields()
        }
    }

    @ViewBuilder
    private var subtitleView: some View {
        if queueKind == .decision {
            HStack(spacing: s.pt(4)) {
                Text("\(model.provider.displayName) · \(model.formattedContextWindow) ·")
                    .foregroundStyle(palette.inkMuted)
                Text(model.decisionExecutionModeLabel)
                    .fontWeight(model.isGoogleNativeDecisionModel ? .medium : .regular)
                    .foregroundStyle(model.isGoogleNativeDecisionModel ? palette.accent : palette.inkMuted)
                Text("· \(quotaSummary)")
                    .foregroundStyle(palette.inkMuted)
            }
            .font(s.font(12))
            .monospacedDigit()
            .lineLimit(1)
        } else {
            Text("\(model.provider.displayName) · \(model.formattedContextWindow) · \(quotaSummary)")
                .font(s.font(12))
                .monospacedDigit()
                .foregroundStyle(palette.inkMuted)
                .lineLimit(1)
        }
    }

    private func syncFields() {
        rpmText = model.rpmLimit.map(String.init) ?? ""
        tpmText = model.tpmLimit.map(String.init) ?? ""
        rpdText = model.rpdLimit.map(String.init) ?? ""
    }

    private func commitLimits() {
        onUpdateLimits(
            Int(rpmText.trimmingCharacters(in: .whitespaces)),
            Int(tpmText.trimmingCharacters(in: .whitespaces)),
            Int(rpdText.trimmingCharacters(in: .whitespaces))
        )
    }

    private func quotaField(label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: s.pt(4)) {
            Text(label)
                .font(s.font(11.5, weight: .semibold))
                .foregroundStyle(palette.inkMuted)
                .lineLimit(1)

            TextField("不限", text: text)
                .textFieldStyle(.plain)
                .font(s.font(12.5))
                .monospacedDigit()
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, s.pt(9))
                .padding(.vertical, s.pt(5.5))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
                .onChange(of: text.wrappedValue) { _, _ in
                    commitLimits()
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func smallButton(_ title: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(s.font(12, weight: .medium))
            .foregroundStyle(disabled ? palette.inkMuted.opacity(0.4) : palette.inkPrimary)
            .padding(.horizontal, s.pt(8.5))
            .padding(.vertical, s.pt(4))
            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                    .stroke(palette.borderStrong, lineWidth: 1)
            )
            .disabled(disabled)
    }
}

// MARK: - Provider Config Sheet with Auto-Fetch & Vocab-Filter-Style Custom Provider Popover (#109, #116)

struct AIProviderConfigSheet: View {
    let palette: ThemePalette
    let onDismiss: () -> Void

    @Environment(\.interfaceScale) private var uiScale
    @State private var model: AIProviderConfigSheetModel
    @State private var hoveredProviderOption: AIProviderKind? = nil
    @State private var triggerBottomY: CGFloat = 148
    @State private var escapeMonitor: Any? = nil

    static let modelListContainerHeight: CGFloat = 220

    private let sheetCoordinateSpace = "AIProviderConfigSheetSpace"

    init(
        appState: AppState,
        palette: ThemePalette,
        provider: AIProviderKind,
        initialTargetQueue: AIModelQueueKind,
        allowProviderSwitching: Bool = false,
        onDismiss: @escaping () -> Void
    ) {
        self.palette = palette
        self.onDismiss = onDismiss
        _model = State(initialValue: AIProviderConfigSheetModel(
            appState: appState,
            initialProvider: provider,
            initialTargetQueue: initialTargetQueue,
            allowProviderSwitching: allowProviderSwitching
        ))
    }

    init(
        model: AIProviderConfigSheetModel,
        palette: ThemePalette,
        onDismiss: @escaping () -> Void
    ) {
        self.palette = palette
        self.onDismiss = onDismiss
        _model = State(initialValue: model)
    }

    private var activeProvider: AIProviderKind { model.selectedProvider }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        let _ = model.appState.aiRuntimeRevision
        let existingQueue = model.appState.aiSettings.models(for: model.targetQueue)
        let searchResult = model.searchResult

        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                // Header
                HStack(alignment: .center, spacing: s.pt(12)) {
                    VStack(alignment: .leading, spacing: s.pt(2)) {
                        Text(model.allowProviderSwitching ? "加入模型至優先順序" : activeProvider.displayName)
                            .font(s.font(16, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)
                        Text("金鑰儲存於 macOS Keychain，不會寫入資料庫備份")
                            .font(s.font(12))
                            .foregroundStyle(palette.inkMuted)
                    }

                    Spacer()

                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(s.icon(12, weight: .semibold))
                            .foregroundStyle(palette.inkMuted)
                            .frame(width: s.pt(26), height: s.pt(26))
                            .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("關閉")
                }
                .padding(.horizontal, s.pt(20))
                .padding(.vertical, s.pt(16))
                .fixedSize(horizontal: false, vertical: true)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(palette.borderHairline).frame(height: 1)
                }

                // Body
                VStack(alignment: .leading, spacing: 0) {
                    if model.allowProviderSwitching {
                        providerSwitcherHeader
                            .padding(.horizontal, s.pt(20))
                            .padding(.top, s.pt(16))
                            .padding(.bottom, s.pt(12))
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    ScrollView {
                        VStack(alignment: .leading, spacing: s.pt(16)) {
                            // API Key + Verify & Fetch
                            VStack(alignment: .leading, spacing: s.pt(6)) {
                                Text("API Key")
                                    .font(s.font(13.5, weight: .medium))
                                    .foregroundStyle(palette.inkPrimary)

                                HStack(spacing: s.pt(8)) {
                                    sheetTextFieldChrome(hasError: model.fetchErrorMessage != nil) {
                                        SecureField("貼上 \(activeProvider.displayName) API Key", text: $model.apiKeyDraft)
                                            .onSubmit {
                                                Task { await model.fetchModels(isAuto: false) }
                                            }
                                    }

                                    Button {
                                        Task { await model.fetchModels(isAuto: false) }
                                    } label: {
                                        HStack(spacing: s.pt(5)) {
                                            if model.isFetchingModels {
                                                ProgressView()
                                                    .controlSize(.mini)
                                            }
                                            Text(model.isFetchingModels ? "讀取中…" : "驗證並讀取模型")
                                                .font(s.font(12.5, weight: .semibold))
                                        }
                                        .foregroundStyle(palette.accentInk)
                                        .padding(.horizontal, s.pt(12))
                                        .padding(.vertical, s.pt(6.5))
                                        .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(model.isFetchingModels)
                                }
                            }

                            // Custom Base URL (OpenAI-compatible only)
                            if activeProvider.supportsCustomBaseURL {
                                VStack(alignment: .leading, spacing: s.pt(6)) {
                                    Text("自訂端點網址")
                                        .font(s.font(13.5, weight: .medium))
                                        .foregroundStyle(palette.inkPrimary)

                                    sheetTextFieldChrome {
                                        TextField(activeProvider.defaultBaseURL, text: $model.customBaseURLDraft)
                                    }
                                }
                            }

                            if let errorMsg = model.fetchErrorMessage, !errorMsg.isEmpty {
                                HStack(alignment: .firstTextBaseline, spacing: s.pt(6)) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(s.icon(11.5, weight: .regular))
                                        .foregroundStyle(palette.hlUnknownDot)
                                    Text(errorMsg)
                                        .font(s.font(12.5))
                                        .foregroundStyle(palette.hlUnknownInk)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }

                            // Target queue selector + Unified "搜尋模型" input
                            VStack(alignment: .leading, spacing: s.pt(8)) {
                                HStack(alignment: .center, spacing: s.pt(8)) {
                                    Text("加入至清單")
                                        .font(s.font(13.5, weight: .medium))
                                        .foregroundStyle(palette.inkPrimary)

                                    Spacer()

                                    SlidingSegmentedControl(
                                        items: AIModelQueueKind.allCases,
                                        selection: model.targetQueue,
                                        palette: palette,
                                        equalWidth: false,
                                        trackCornerRadius: 8,
                                        thumbCornerRadius: 6,
                                        itemSpacing: 2,
                                        trackPadding: 3,
                                        tone: { _ in .neutralPrimary },
                                        onSelect: { kind in
                                            model.targetQueue = kind
                                        }
                                    ) { kind, selected, ink in
                                        Text(kind.displayTitle)
                                            .font(s.font(12.5, weight: selected ? .semibold : .medium))
                                            .foregroundStyle(ink)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                            .padding(.horizontal, s.pt(11))
                                            .padding(.vertical, s.pt(5))
                                    }
                                    .fixedSize(horizontal: true, vertical: false)
                                }

                                // Single merged search + manual add field (strict placeholder: 搜尋模型)
                                sheetTextFieldChrome {
                                    TextField("搜尋模型", text: $model.searchQuery)
                                }

                                // Fixed-height status caption row so loading -> loaded never shifts vertical layout
                                HStack(spacing: s.pt(8)) {
                                    if model.isFetchingModels {
                                        HStack(spacing: s.pt(6)) {
                                            ProgressView()
                                                .controlSize(.mini)
                                            Text("正在自動驗證並讀取 \(activeProvider.displayName) 可用模型…")
                                                .foregroundStyle(palette.inkMuted)
                                        }
                                    } else if model.hasFetchedOnce {
                                        HStack(spacing: s.pt(4)) {
                                            Text("已連線")
                                                .fontWeight(.semibold)
                                                .foregroundStyle(palette.hlMasteredInk)
                                            Text("· 已載入 \(searchResult.eligibleModelCount) 個可用模型")
                                                .foregroundStyle(palette.inkMuted)
                                        }

                                        Spacer(minLength: s.pt(6))

                                        if searchResult.hiddenDecisionOnlyCount > 0 {
                                            Text("已隱藏 \(searchResult.hiddenDecisionOnlyCount) 個專用決策模型")
                                                .foregroundStyle(palette.inkMuted)
                                        }
                                    } else {
                                        Text("輸入 API Key 後點擊「驗證並讀取模型」，或直接輸入 Model ID")
                                            .foregroundStyle(palette.inkMuted)
                                    }
                                }
                                .font(s.font(12))
                                .monospacedDigit()
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(height: s.pt(18))

                                // @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item03ModalLoading
                                // @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item03ModalLoaded
                                // Fixed 220px pick list container (zero vertical jump between skeleton & loaded states)
                                ZStack(alignment: .topLeading) {
                                    if model.isFetchingModels {
                                        AIModelListSkeletonView(palette: palette)
                                            .transition(.opacity)
                                    } else {
                                        loadedModelListContent(
                                            existingQueue: existingQueue,
                                            searchResult: searchResult
                                        )
                                        .transition(.opacity)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: s.pt(Self.modelListContainerHeight), alignment: .topLeading)
                                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                                        .stroke(palette.borderHairline, lineWidth: 1)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                                .animation(.easeOut(duration: 0.18), value: model.isFetchingModels)
                            }
                        }
                        .padding(.horizontal, s.pt(20))
                        .padding(.top, model.allowProviderSwitching ? s.pt(4) : s.pt(18))
                        .padding(.bottom, s.pt(20))
                    }
                }

                // Footer
                HStack(spacing: s.pt(8)) {
                    Spacer()

                    Button("關閉", action: onDismiss)
                        .buttonStyle(.plain)
                        .font(s.font(13, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, s.pt(12))
                        .padding(.vertical, s.pt(6))
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )

                    Button("儲存金鑰") {
                        model.saveProviderConfiguration()
                        onDismiss()
                    }
                    .buttonStyle(.plain)
                    .font(s.font(13, weight: .semibold))
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, s.pt(14))
                    .padding(.vertical, s.pt(6))
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                }
                .padding(.horizontal, s.pt(20))
                .padding(.vertical, s.pt(13))
                .fixedSize(horizontal: false, vertical: true)
                .background(palette.bgSurfaceSoft)
                .overlay(alignment: .top) {
                    Rectangle().fill(palette.borderHairline).frame(height: 1)
                }
            }

            // Full-sheet dismiss backdrop + Floating Custom Provider Popover (covers header, body, and footer)
            if model.allowProviderSwitching && model.isProviderMenuOpen {
                Color.black.opacity(0.001)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.14)) {
                            model.isProviderMenuOpen = false
                        }
                    }
                    .zIndex(20)

                providerPopoverMenu
                    .padding(.horizontal, s.pt(20))
                    .padding(.top, triggerBottomY + s.pt(6))
                    .transition(.opacity.combined(with: .offset(y: -s.pt(6))))
                    .zIndex(30)
            }
        }
        .coordinateSpace(name: sheetCoordinateSpace)
        .onPreferenceChange(ProviderTriggerBottomYKey.self) { newBottomY in
            if newBottomY > 0 {
                triggerBottomY = newBottomY
            }
        }
        .interfaceScaledSheet(
            baseWidth: 550,
            baseMinHeight: 450,
            baseMaxHeight: 650
        )
        .background(
            palette.bgSurface,
            in: RoundedRectangle(cornerRadius: s.pt(16), style: .continuous)
        )
        .clipShape(RoundedRectangle(cornerRadius: s.pt(16), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(16), style: .continuous)
                .stroke(palette.borderStrong, lineWidth: 1)
        )
        .shadow(
            color: Color.black.opacity(palette.colorScheme == .dark ? 0.48 : 0.18),
            radius: s.pt(24),
            y: s.pt(10)
        )
        .preferredColorScheme(palette.colorScheme)
        .task {
            await model.loadInitialStateAndAutoFetchIfNeeded()
        }
        .onAppear {
            installEscapeMonitorIfNeeded()
        }
        .onDisappear {
            removeEscapeMonitor()
        }
    }

    private func installEscapeMonitorIfNeeded() {
        GlossaWindowModalPresenter.escapeInterceptor = { [model] in
            guard model.isProviderMenuOpen else { return false }
            withAnimation(.easeOut(duration: 0.14)) {
                model.isProviderMenuOpen = false
            }
            return true
        }
        guard escapeMonitor == nil else { return }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [model] event in
            guard event.keyCode == 53 else { return event } // Esc
            if model.isProviderMenuOpen {
                withAnimation(.easeOut(duration: 0.14)) {
                    model.isProviderMenuOpen = false
                }
                return nil
            }
            return event
        }
    }

    private func removeEscapeMonitor() {
        GlossaWindowModalPresenter.escapeInterceptor = nil
        if let monitor = escapeMonitor {
            NSEvent.removeMonitor(monitor)
            escapeMonitor = nil
        }
    }

    private var providerSwitcherHeader: some View {
        let status = model.appState.providerConnectionStatus(for: activeProvider)
        let isOpen = model.isProviderMenuOpen

        return VStack(alignment: .leading, spacing: s.pt(6)) {
            Text("AI 供應商")
                .font(s.font(13.5, weight: .medium))
                .foregroundStyle(palette.inkPrimary)

            Button {
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.18)) {
                    model.isProviderMenuOpen.toggle()
                }
            } label: {
                HStack(spacing: s.pt(10)) {
                    HStack(spacing: s.pt(8)) {
                        Circle()
                            .fill(status.dotColor(in: palette))
                            .frame(width: s.pt(7), height: s.pt(7))
                        Text(activeProvider.displayName)
                            .font(s.font(13, weight: .medium))
                            .foregroundStyle(isOpen ? palette.accent : palette.inkPrimary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: s.pt(8))

                    HStack(spacing: s.pt(8)) {
                        Text(status.shortLabel)
                            .font(s.font(12))
                            .foregroundStyle(isOpen ? palette.accent : palette.inkMuted)
                        Image(systemName: "chevron.down")
                            .font(s.icon(11, weight: .semibold))
                            .foregroundStyle(isOpen ? palette.accent : palette.inkMuted)
                            .rotationEffect(.degrees(isOpen ? 180 : 0))
                    }
                }
                .padding(.horizontal, s.pt(11))
                .padding(.vertical, s.pt(8))
                .background(
                    isOpen ? palette.accentSoft : palette.bgSurfaceSoft,
                    in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        .stroke(isOpen ? palette.accent : palette.borderStrong, lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandHover()
            .background(
                GeometryReader { geo in
                    Color.clear.preference(
                        key: ProviderTriggerBottomYKey.self,
                        value: geo.frame(in: .named(sheetCoordinateSpace)).maxY
                    )
                }
            )
        }
    }

    private var providerPopoverMenu: some View {
        VStack(spacing: s.pt(2)) {
            ForEach(AIProviderKind.allCases) { option in
                let isSelected = option == activeProvider
                let isHovered = hoveredProviderOption == option
                let status = model.appState.providerConnectionStatus(for: option)

                Button {
                    Task { await model.selectProvider(option) }
                } label: {
                    HStack(spacing: s.pt(8)) {
                        Image(systemName: "checkmark")
                            .font(s.icon(10.5, weight: .semibold))
                            .frame(width: s.pt(13))
                            .opacity(isSelected ? 1 : 0)

                        Circle()
                            .fill(status.dotColor(in: palette))
                            .frame(width: s.pt(7), height: s.pt(7))

                        Text(option.displayName)
                            .font(s.font(12.5, weight: isSelected ? .semibold : .regular))
                            .lineLimit(1)

                        Spacer(minLength: s.pt(8))

                        Text(status.shortLabel)
                            .font(s.font(11.5))
                            .foregroundStyle(isSelected ? palette.accent : palette.inkMuted)
                    }
                    .foregroundStyle(
                        isSelected
                            ? palette.accent
                            : (isHovered ? palette.inkPrimary : palette.inkSecondary)
                    )
                    .padding(.horizontal, s.pt(9))
                    .padding(.vertical, s.pt(7))
                    .background(
                        RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                            .fill(isSelected ? palette.accentSoft : (isHovered ? palette.bgHover : Color.clear))
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredProviderOption = hovering ? option : (hoveredProviderOption == option ? nil : hoveredProviderOption)
                }
            }
        }
        .padding(s.pt(5))
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                .stroke(palette.borderStrong, lineWidth: 1)
        )
        .shadow(
            color: Color.black.opacity(palette.colorScheme == .dark ? 0.50 : 0.16),
            radius: s.pt(18),
            x: 0,
            y: s.pt(8)
        )
    }

    private func sheetTextFieldChrome<Field: View>(
        hasError: Bool = false,
        @ViewBuilder field: () -> Field
    ) -> some View {
        field()
            .textFieldStyle(.plain)
            .font(s.font(13))
            .foregroundStyle(palette.inkPrimary)
            .padding(.horizontal, s.pt(10))
            .padding(.vertical, s.pt(6.5))
            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                    .stroke(hasError ? palette.hlUnknownDot : palette.borderHairline, lineWidth: 1)
            )
    }

    @ViewBuilder
    private func loadedModelListContent(
        existingQueue: [AIModelConfig],
        searchResult: AIProviderModelSearchResult
    ) -> some View {
        if searchResult.filteredModels.isEmpty && searchResult.directAddModelId == nil {
            VStack {
                Text(model.hasFetchedOnce
                     ? "未找到符合條件的模型，可直接輸入完整 Model ID 一鍵加入。"
                     : "輸入 API Key 後點擊「驗證並讀取模型」載入清單，或直接輸入 Model ID 加入。")
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkMuted)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, s.pt(14))
                    .padding(.vertical, s.pt(14))
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    if let directId = searchResult.directAddModelId {
                        modelPickRow(
                            title: directId,
                            subtitle: "直接以輸入的名稱加入\(model.targetQueue.displayTitle)清單",
                            alreadyInQueue: searchResult.directAddAlreadyInQueue,
                            onAdd: {
                                model.addModel(modelId: directId, inputTokenLimit: nil, capability: nil)
                            }
                        )
                    }

                    ForEach(Array(searchResult.filteredModels.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 || searchResult.directAddModelId != nil {
                            Rectangle().fill(palette.borderHairline).frame(height: 1)
                        }
                        let exists = existingQueue.contains {
                            $0.provider == activeProvider && $0.modelId.lowercased() == item.id.lowercased()
                        }
                        modelPickRow(
                            title: item.id,
                            subtitle: AIProviderModelPickerHelper.modelSubtitle(
                                for: item,
                                targetQueue: model.targetQueue
                            ),
                            alreadyInQueue: exists,
                            onAdd: {
                                model.addModel(
                                    modelId: item.id,
                                    inputTokenLimit: item.inputTokenLimit,
                                    capability: item.capability
                                )
                            }
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func modelPickRow(
        title: String,
        subtitle: String,
        alreadyInQueue: Bool,
        onAdd: @escaping () -> Void
    ) -> some View {
        HStack(spacing: s.pt(10)) {
            VStack(alignment: .leading, spacing: s.pt(1.5)) {
                Text(title)
                    .font(s.font(13, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(s.font(11.5))
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(1)
            }

            Spacer(minLength: s.pt(8))

            Button(action: onAdd) {
                Text(alreadyInQueue ? "已加入" : "加入")
                    .font(s.font(12, weight: .semibold))
                    .foregroundStyle(alreadyInQueue ? palette.inkMuted : palette.accentInk)
                    .padding(.horizontal, s.pt(10))
                    .padding(.vertical, s.pt(4))
                    .background(
                        alreadyInQueue ? palette.bgSurface : palette.accent,
                        in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                            .stroke(alreadyInQueue ? palette.borderHairline : Color.clear, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .disabled(alreadyInQueue)
        }
        .padding(.horizontal, s.pt(12))
        .padding(.vertical, s.pt(9))
    }
}

private struct AIModelListSkeletonView: View {
    let palette: ThemePalette

    @State private var isPulsing: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.interfaceScale) private var uiScale

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }
    private static let rowWidths: [(primary: CGFloat, secondary: CGFloat)] = [
        (172, 124),
        (150, 108),
        (194, 136),
        (162, 114)
    ]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(Self.rowWidths.enumerated()), id: \.offset) { idx, widths in
                if idx > 0 {
                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(height: 1)
                }

                HStack(alignment: .center, spacing: s.pt(10)) {
                    VStack(alignment: .leading, spacing: s.pt(6)) {
                        RoundedRectangle(cornerRadius: s.pt(4), style: .continuous)
                            .fill(palette.borderHairline)
                            .frame(width: s.pt(widths.primary), height: s.pt(12))
                        RoundedRectangle(cornerRadius: s.pt(4), style: .continuous)
                            .fill(palette.borderHairline)
                            .frame(width: s.pt(widths.secondary), height: s.pt(9))
                    }

                    Spacer(minLength: s.pt(8))

                    RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                        .fill(palette.borderHairline)
                        .frame(width: s.pt(48), height: s.pt(24))
                }
                .padding(.horizontal, s.pt(12))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(reduceMotion ? 0.75 : (isPulsing ? 0.45 : 0.92))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
    }
}
