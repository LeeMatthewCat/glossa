import SwiftUI
import ReadingCore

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
        var id: String { "\(provider.rawValue)::\(initialQueue.rawValue)" }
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
        let dotColor: Color = switch status {
        case .connected: palette.hlMasteredDot
        case .authInvalid: palette.hlUnknownDot
        case .unconfigured: palette.borderStrong
        }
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
                activeProviderSheet = ProviderSheetContext(provider: provider, initialQueue: .text)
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
            HStack(alignment: .firstTextBaseline, spacing: 10) {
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

                Text("\(models.count) 個模型")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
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

                    Button {
                        let defaultProvider = preferredProviderForEmptyQueue()
                        activeProviderSheet = ProviderSheetContext(
                            provider: defaultProvider,
                            initialQueue: queueKind
                        )
                    } label: {
                        Text("加入模型")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(palette.borderStrong, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .pointingHandHover()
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

    private func preferredProviderForEmptyQueue() -> AIProviderKind {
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
                    Text("\(model.provider.displayName) · \(model.formattedContextWindow) · \(quotaSummary)")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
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

// MARK: - Provider Config Sheet with Unified "搜尋模型" Input (#109)

struct AIProviderConfigSheet: View {
    let appState: AppState
    let palette: ThemePalette
    let provider: AIProviderKind
    let initialTargetQueue: AIModelQueueKind
    let onDismiss: () -> Void

    @State private var apiKeyDraft: String = ""
    @State private var customBaseURLDraft: String = ""
    @State private var targetQueue: AIModelQueueKind = .text
    @State private var searchQuery: String = ""
    @State private var isFetchingModels: Bool = false
    @State private var fetchErrorMessage: String? = nil
    @State private var discoveredModels: [AIDiscoveredModel] = []
    @State private var hasFetchedOnce: Bool = false

    var body: some View {
        let existingQueue = appState.aiSettings.models(for: targetQueue)
        let searchResult = AIProviderModelPickerHelper.evaluate(
            query: searchQuery,
            discoveredModels: discoveredModels,
            existingModels: existingQueue,
            provider: provider
        )

        VStack(spacing: 0) {
            // Header
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(provider.displayName)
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
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // API Key + Verify & Fetch
                    VStack(alignment: .leading, spacing: 6) {
                        Text("API Key")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(palette.inkPrimary)

                        HStack(spacing: 8) {
                            sheetTextFieldChrome(hasError: fetchErrorMessage != nil) {
                                SecureField("貼上 \(provider.displayName) API Key", text: $apiKeyDraft)
                                    .onSubmit {
                                        triggerFetchModels()
                                    }
                            }

                            Button {
                                triggerFetchModels()
                            } label: {
                                HStack(spacing: 5) {
                                    if isFetchingModels {
                                        ProgressView()
                                            .controlSize(.mini)
                                    }
                                    Text("驗證並讀取模型")
                                        .font(.system(size: 12.5, weight: .semibold))
                                }
                                .foregroundStyle(palette.accentInk)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6.5)
                                .background(palette.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(isFetchingModels)
                        }
                    }

                    // Custom Base URL (OpenAI-compatible only)
                    if provider.supportsCustomBaseURL {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("自訂端點網址")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(palette.inkPrimary)

                            sheetTextFieldChrome {
                                TextField(provider.defaultBaseURL, text: $customBaseURLDraft)
                            }
                        }
                    }

                    if let errorMsg = fetchErrorMessage, !errorMsg.isEmpty {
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
                                    let selected = targetQueue == kind
                                    Button {
                                        targetQueue = kind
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
                            TextField("搜尋模型", text: $searchQuery)
                        }

                        // Pick list
                        VStack(spacing: 0) {
                            if let directId = searchResult.directAddModelId {
                                modelPickRow(
                                    title: directId,
                                    subtitle: "直接以輸入的名稱加入\(targetQueue.displayTitle)清單",
                                    alreadyInQueue: searchResult.directAddAlreadyInQueue,
                                    onAdd: {
                                        addModel(modelId: directId, inputTokenLimit: nil)
                                    }
                                )
                            }

                            if searchResult.filteredModels.isEmpty && searchResult.directAddModelId == nil {
                                Text(hasFetchedOnce
                                     ? "未找到符合條件的模型，可直接輸入完整 Model ID 一鍵加入。"
                                     : "點擊「驗證並讀取模型」載入可用清單，或直接輸入 Model ID 加入。")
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
                                                $0.provider == provider && $0.modelId.lowercased() == item.id.lowercased()
                                            }
                                            modelPickRow(
                                                title: item.id,
                                                subtitle: "Context \(item.formattedContextWindow)",
                                                alreadyInQueue: exists,
                                                onAdd: {
                                                    addModel(modelId: item.id, inputTokenLimit: item.inputTokenLimit)
                                                }
                                            )
                                        }
                                    }
                                }
                                .frame(maxHeight: 220)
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
                .padding(20)
            }

            // Footer
            HStack(spacing: 8) {
                Spacer()

                Button("取消", action: onDismiss)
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
                    appState.saveProviderConfiguration(
                        provider: provider,
                        apiKey: apiKeyDraft,
                        customBaseURL: provider.supportsCustomBaseURL ? customBaseURLDraft : nil
                    )
                    appState.showToast("已更新 \(provider.displayName) 設定")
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
        .frame(width: 550)
        .frame(minHeight: 420, maxHeight: 620)
        .background(palette.bgSurface)
        .preferredColorScheme(palette.colorScheme)
        .onAppear {
            targetQueue = initialTargetQueue
            apiKeyDraft = appState.apiKey(for: provider)
            customBaseURLDraft = appState.aiSettings.customOpenAIBaseURL
        }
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

    private func triggerFetchModels() {
        fetchErrorMessage = nil
        isFetchingModels = true
        let draft = apiKeyDraft
        let customURL = customBaseURLDraft

        Task { @MainActor in
            defer { isFetchingModels = false }
            do {
                let models = try await appState.discoverAIModels(
                    provider: provider,
                    apiKeyDraft: draft,
                    customBaseURL: provider.supportsCustomBaseURL ? customURL : nil
                )
                discoveredModels = models
                hasFetchedOnce = true
                fetchErrorMessage = nil
                appState.showToast("已連線並讀取 \(provider.displayName) 可用模型（\(models.count) 個）")
            } catch {
                fetchErrorMessage = error.localizedDescription
            }
        }
    }

    private func addModel(modelId: String, inputTokenLimit: Int?) {
        let cleaned = modelId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        if !apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || provider.supportsCustomBaseURL {
            appState.saveProviderConfiguration(
                provider: provider,
                apiKey: apiKeyDraft,
                customBaseURL: provider.supportsCustomBaseURL ? customBaseURLDraft : nil
            )
        }
        appState.addModelToAIQueue(
            AIModelConfig(
                provider: provider,
                modelId: cleaned,
                inputTokenLimit: inputTokenLimit
            ),
            queue: targetQueue
        )
        searchQuery = ""
        appState.showToast("已加入「\(targetQueue.displayTitle)」：\(cleaned)")
    }
}
