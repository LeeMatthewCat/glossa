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

    var body: some View {
        let _ = appState.aiRuntimeRevision
        VStack(alignment: .leading, spacing: 22) {
            providersSection
            unifiedPriorityQueuesSection
            aiFeaturesSection
        }
        .sheet(item: $activeProviderSheet) { context in
            AIProviderConfigSheet(
                appState: appState,
                palette: palette,
                provider: context.provider,
                initialTargetQueue: context.initialQueue,
                allowProviderSwitching: context.allowProviderSwitching,
                onDismiss: { activeProviderSheet = nil }
            )
        }
    }

    // MARK: - Block 1: API 與模型選擇 (#109)

    private var providersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("API 與模型選擇")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)

                Spacer(minLength: 8)

                Text("金鑰僅存於 macOS Keychain，不隨備份匯出")
                    .font(.system(size: 12))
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
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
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

        return HStack(alignment: .center, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)

                VStack(alignment: .leading, spacing: 1) {
                    Text(provider.displayName)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)

                    Text(status.displayLabel)
                        .font(.system(size: 12, weight: status == .authInvalid ? .medium : .regular))
                        .foregroundStyle(statusColor)
                }
            }

            Spacer(minLength: 8)

            Button {
                activeProviderSheet = ProviderSheetContext(
                    provider: provider,
                    initialQueue: .text,
                    allowProviderSwitching: false
                )
            } label: {
                Text(isConfigured ? "管理金鑰與模型" : "設定")
                    .font(.system(size: 12, weight: isConfigured ? .medium : .semibold))
                    .foregroundStyle(isConfigured ? palette.inkPrimary : palette.accentInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        isConfigured ? palette.bgSurfaceSoft : palette.accent,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(isConfigured ? palette.borderStrong : Color.clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandHover()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    // MARK: - Block 2: 統一「模型優先順序」雙清單區塊 (#109)

    private var unifiedPriorityQueuesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("模型優先順序")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            VStack(spacing: 0) {
                queueSubsection(for: .text)

                Rectangle()
                    .fill(palette.borderStrong)
                    .frame(height: 1)

                queueSubsection(for: .decision)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
    }

    private func queueSubsection(for queueKind: AIModelQueueKind) -> some View {
        let models = appState.aiSettings.models(for: queueKind)
        let now = appState.currentAIDate

        return VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(queueKind.displayTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                    Text(queueKind.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Button {
                    let defaultProvider = preferredProviderForQueue()
                    activeProviderSheet = ProviderSheetContext(
                        provider: defaultProvider,
                        initialQueue: queueKind,
                        allowProviderSwitching: true
                    )
                } label: {
                    Text("+ 加入模型")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(palette.bgSurfaceSoft)
            .overlay(alignment: .bottom) {
                rowDivider
            }

            if models.isEmpty {
                HStack(spacing: 12) {
                    Text("尚未加入任何\(queueKind.displayTitle)")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkMuted)

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 15)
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
        VStack(alignment: .leading, spacing: 10) {
            // 依 #112 驗收條件：標題旁不顯示多餘的鎖定總說明文字
            Text("AI 閱讀輔助功能")
                .font(.system(size: 13.5, weight: .semibold))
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
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
        }
    }

    private func aiFeatureRow(_ feature: AIFeatureKind) -> some View {
        let isLocked = appState.aiSettings.isFeatureLocked(feature)
        let isEffectiveOn = appState.aiSettings.isFeatureEffectiveEnabled(feature)

        return HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.displayTitle)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)

                Text(feature.descriptionText)
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)

                if isLocked {
                    Text(feature.emptyQueueLockHint)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.hlLearningInk)
                        .padding(.top, 2)
                }
            }

            Spacer(minLength: 12)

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
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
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
            HStack(alignment: .center, spacing: 10) {
                Text("\(rank)")
                    .font(.system(size: 12, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 22, height: 22)
                    .background(palette.bgSurfaceSoft, in: Circle())
                    .overlay(Circle().stroke(palette.borderHairline, lineWidth: 1))

                VStack(alignment: .leading, spacing: 1) {
                    Text(model.modelId)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                    subtitleView
                }

                Spacer(minLength: 8)

                if status.isProviderAuthInvalid {
                    Text("金鑰無效")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.hlUnknownInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(palette.hlUnknownBg, in: Capsule())
                } else if isCooldown {
                    Text("429 冷卻中")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.hlLearningInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(palette.hlLearningBg, in: Capsule())
                }

                HStack(spacing: 5) {
                    Button(action: onToggleQuota) {
                        Text("額度")
                            .font(.system(size: 12, weight: isQuotaExpanded ? .semibold : .medium))
                            .foregroundStyle(isQuotaExpanded ? palette.accent : palette.inkPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                isQuotaExpanded ? palette.accentSoft : palette.bgSurfaceSoft,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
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
                VStack(alignment: .leading, spacing: 10) {
                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(height: 1)
                        .padding(.top, 10)

                    HStack(spacing: 10) {
                        quotaField(label: "RPM（每分鐘次數）", text: $rpmText)
                        quotaField(label: "TPM（每分鐘 Token）", text: $tpmText)
                        quotaField(label: "RPD（每日上限，PT 重置）", text: $rpdText)
                    }

                    Text("今日已用 \(status.usedToday) / \(model.rpdLimit.map(String.init) ?? "不限")（每日 PT 00:00 重置）")
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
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
            HStack(spacing: 4) {
                Text("\(model.provider.displayName) · \(model.formattedContextWindow) ·")
                    .foregroundStyle(palette.inkMuted)
                Text(model.decisionExecutionModeLabel)
                    .fontWeight(model.isGoogleNativeDecisionModel ? .medium : .regular)
                    .foregroundStyle(model.isGoogleNativeDecisionModel ? palette.accent : palette.inkMuted)
                Text("· \(quotaSummary)")
                    .foregroundStyle(palette.inkMuted)
            }
            .font(.system(size: 12))
            .monospacedDigit()
            .lineLimit(1)
        } else {
            Text("\(model.provider.displayName) · \(model.formattedContextWindow) · \(quotaSummary)")
                .font(.system(size: 12))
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
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(palette.inkMuted)
                .lineLimit(1)

            TextField("不限", text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .monospacedDigit()
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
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
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(disabled ? palette.inkMuted.opacity(0.4) : palette.inkPrimary)
            .padding(.horizontal, 8.5)
            .padding(.vertical, 4)
            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(palette.borderStrong, lineWidth: 1)
            )
            .disabled(disabled)
    }
}

// MARK: - Provider Config Sheet with Auto-Fetch & Vocab-Filter-Style Custom Provider Popover (#109, #116)

struct AIProviderConfigSheet: View {
    let palette: ThemePalette
    let onDismiss: () -> Void

    @State private var model: AIProviderConfigSheetModel
    @State private var hoveredProviderOption: AIProviderKind? = nil
    @State private var triggerBottomY: CGFloat = 148
    @State private var escapeMonitor: Any? = nil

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

    private var activeProvider: AIProviderKind { model.selectedProvider }

    var body: some View {
        let _ = model.appState.aiRuntimeRevision
        let existingQueue = model.appState.aiSettings.models(for: model.targetQueue)
        let searchResult = model.searchResult

        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                // Header
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.allowProviderSwitching ? "加入模型至優先順序" : activeProvider.displayName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)
                        Text("金鑰儲存於 macOS Keychain，不會寫入資料庫備份")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.inkMuted)
                    }

                    Spacer()

                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.inkMuted)
                            .frame(width: 26, height: 26)
                            .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("關閉")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(palette.borderHairline).frame(height: 1)
                }

                // Body
                VStack(alignment: .leading, spacing: 0) {
                    if model.allowProviderSwitching {
                        providerSwitcherHeader
                            .padding(.horizontal, 20)
                            .padding(.top, 16)
                            .padding(.bottom, 12)
                    }

                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            // API Key + Verify & Fetch
                            VStack(alignment: .leading, spacing: 6) {
                                Text("API Key")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(palette.inkPrimary)

                                HStack(spacing: 8) {
                                    sheetTextFieldChrome(hasError: model.fetchErrorMessage != nil) {
                                        SecureField("貼上 \(activeProvider.displayName) API Key", text: $model.apiKeyDraft)
                                            .onSubmit {
                                                Task { await model.fetchModels(isAuto: false) }
                                            }
                                    }

                                    Button {
                                        Task { await model.fetchModels(isAuto: false) }
                                    } label: {
                                        HStack(spacing: 5) {
                                            if model.isFetchingModels {
                                                ProgressView()
                                                    .controlSize(.mini)
                                            }
                                            Text(model.isFetchingModels ? "讀取中…" : "驗證並讀取模型")
                                                .font(.system(size: 12.5, weight: .semibold))
                                        }
                                        .foregroundStyle(palette.accentInk)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6.5)
                                        .background(palette.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(model.isFetchingModels)
                                }
                            }

                            // Custom Base URL (OpenAI-compatible only)
                            if activeProvider.supportsCustomBaseURL {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("自訂端點網址")
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundStyle(palette.inkPrimary)

                                    sheetTextFieldChrome {
                                        TextField(activeProvider.defaultBaseURL, text: $model.customBaseURLDraft)
                                    }
                                }
                            }

                            if let errorMsg = model.fetchErrorMessage, !errorMsg.isEmpty {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(palette.hlUnknownDot)
                                    Text(errorMsg)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(palette.hlUnknownInk)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }

                            // Target queue selector + Unified "搜尋模型" input
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .center, spacing: 8) {
                                    Text("加入至清單")
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundStyle(palette.inkPrimary)

                                    Spacer()

                                    HStack(spacing: 2) {
                                        ForEach(AIModelQueueKind.allCases) { kind in
                                            let selected = model.targetQueue == kind
                                            Button {
                                                model.targetQueue = kind
                                            } label: {
                                                Text(kind.displayTitle)
                                                    .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                                                    .foregroundStyle(selected ? palette.inkPrimary : palette.inkSecondary)
                                                    .padding(.horizontal, 11)
                                                    .padding(.vertical, 5)
                                                    .background(
                                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                            .fill(selected ? palette.bgSurface : Color.clear)
                                                            .shadow(color: selected ? Color.black.opacity(0.08) : .clear, radius: 2, y: 1)
                                                    )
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

                                // Single merged search + manual add field (strict placeholder: 搜尋模型)
                                sheetTextFieldChrome {
                                    TextField("搜尋模型", text: $model.searchQuery)
                                }

                                if model.hasFetchedOnce && !model.isFetchingModels {
                                    HStack(spacing: 8) {
                                        HStack(spacing: 4) {
                                            Text("已連線")
                                                .fontWeight(.semibold)
                                                .foregroundStyle(palette.hlMasteredInk)
                                            Text("· 已載入 \(searchResult.eligibleModelCount) 個可用模型")
                                                .foregroundStyle(palette.inkMuted)
                                        }

                                        Spacer(minLength: 6)

                                        if searchResult.hiddenDecisionOnlyCount > 0 {
                                            Text("已隱藏 \(searchResult.hiddenDecisionOnlyCount) 個專用決策模型")
                                                .foregroundStyle(palette.inkMuted)
                                        }
                                    }
                                    .font(.system(size: 12))
                                    .monospacedDigit()
                                }

                                // Pick list
                                VStack(spacing: 0) {
                                    if model.isFetchingModels {
                                        HStack(spacing: 9) {
                                            ProgressView()
                                                .controlSize(.small)
                                            Text("正在自動驗證並讀取 \(activeProvider.displayName) 可用模型…")
                                                .font(.system(size: 13))
                                                .foregroundStyle(palette.inkSecondary)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 20)
                                    } else {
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

                                        if searchResult.filteredModels.isEmpty && searchResult.directAddModelId == nil {
                                            Text(model.hasFetchedOnce
                                                 ? "未找到符合條件的模型，可直接輸入完整 Model ID 一鍵加入。"
                                                 : "輸入 API Key 後點擊「驗證並讀取模型」載入清單，或直接輸入 Model ID 加入。")
                                                .font(.system(size: 12.5))
                                                .foregroundStyle(palette.inkMuted)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 12)
                                        } else {
                                            ScrollView {
                                                VStack(spacing: 0) {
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
                                            .frame(maxHeight: 220)
                                        }
                                    }
                                }
                                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(palette.borderHairline, lineWidth: 1)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, model.allowProviderSwitching ? 4 : 18)
                        .padding(.bottom, 20)
                    }
                }

                // Footer
                HStack(spacing: 8) {
                    Spacer()

                    Button("關閉", action: onDismiss)
                        .buttonStyle(.plain)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )

                    Button("儲存金鑰") {
                        model.saveProviderConfiguration()
                        onDismiss()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 13)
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
                    .padding(.horizontal, 20)
                    .padding(.top, triggerBottomY + 6)
                    .transition(.opacity.combined(with: .offset(y: -6)))
                    .zIndex(30)
            }
        }
        .coordinateSpace(name: sheetCoordinateSpace)
        .onPreferenceChange(ProviderTriggerBottomYKey.self) { newBottomY in
            if newBottomY > 0 {
                triggerBottomY = newBottomY
            }
        }
        .frame(width: 550)
        .frame(minHeight: 450, maxHeight: 650)
        .background(palette.bgSurface)
        .interfaceZoomedSheet(model.appState.preferences.interfaceZoom)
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
        if let monitor = escapeMonitor {
            NSEvent.removeMonitor(monitor)
            escapeMonitor = nil
        }
    }

    private var providerSwitcherHeader: some View {
        let status = model.appState.providerConnectionStatus(for: activeProvider)
        let isOpen = model.isProviderMenuOpen

        return VStack(alignment: .leading, spacing: 6) {
            Text("AI 供應商")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(palette.inkPrimary)

            Button {
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.18)) {
                    model.isProviderMenuOpen.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(status.dotColor(in: palette))
                            .frame(width: 7, height: 7)
                        Text(activeProvider.displayName)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(isOpen ? palette.accent : palette.inkPrimary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 8) {
                        Text(status.shortLabel)
                            .font(.system(size: 12))
                            .foregroundStyle(isOpen ? palette.accent : palette.inkMuted)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isOpen ? palette.accent : palette.inkMuted)
                            .rotationEffect(.degrees(isOpen ? 180 : 0))
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(
                    isOpen ? palette.accentSoft : palette.bgSurfaceSoft,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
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
        VStack(spacing: 2) {
            ForEach(AIProviderKind.allCases) { option in
                let isSelected = option == activeProvider
                let isHovered = hoveredProviderOption == option
                let status = model.appState.providerConnectionStatus(for: option)

                Button {
                    Task { await model.selectProvider(option) }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(width: 13)
                            .opacity(isSelected ? 1 : 0)

                        Circle()
                            .fill(status.dotColor(in: palette))
                            .frame(width: 7, height: 7)

                        Text(option.displayName)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                            .lineLimit(1)

                        Spacer(minLength: 8)

                        Text(status.shortLabel)
                            .font(.system(size: 11.5))
                            .foregroundStyle(isSelected ? palette.accent : palette.inkMuted)
                    }
                    .foregroundStyle(
                        isSelected
                            ? palette.accent
                            : (isHovered ? palette.inkPrimary : palette.inkSecondary)
                    )
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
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
        .padding(5)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.borderStrong, lineWidth: 1)
        )
        .shadow(
            color: Color.black.opacity(palette.colorScheme == .dark ? 0.50 : 0.16),
            radius: 18,
            x: 0,
            y: 8
        )
    }

    private func sheetTextFieldChrome<Field: View>(
        hasError: Bool = false,
        @ViewBuilder field: () -> Field
    ) -> some View {
        field()
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(palette.inkPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(hasError ? palette.hlUnknownDot : palette.borderHairline, lineWidth: 1)
            )
    }

    private func modelPickRow(
        title: String,
        subtitle: String,
        alreadyInQueue: Bool,
        onAdd: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button(action: onAdd) {
                Text(alreadyInQueue ? "已加入" : "加入")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(alreadyInQueue ? palette.inkMuted : palette.accentInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        alreadyInQueue ? palette.bgSurface : palette.accent,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(alreadyInQueue ? palette.borderHairline : Color.clear, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .disabled(alreadyInQueue)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}
