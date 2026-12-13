import SwiftUI
import ReadingCore

/// Settings card for multi-provider AI Keychain keys, dynamic model discovery,
/// priority queue ordering, RPM/TPM/RPD limits, and Gemini Decision 1 proper-noun detection (#60, #63).
struct AISettingsSectionView: View {
    let appState: AppState
    let palette: ThemePalette

    @State private var selectedProvider: AIProviderKind = .google
    @State private var apiKeyDraft: String = ""
    @State private var customBaseURLDraft: String = ""
    @State private var manualModelIdDraft: String = ""
    @State private var isFetchingModels: Bool = false
    @State private var fetchErrorMessage: String? = nil
    @State private var discoveredModels: [AIDiscoveredModel] = []
    @State private var showDiscoveredDrawer: Bool = false
    @State private var keySavedFeedback: Bool = false

    var body: some View {
        let _ = appState.aiRuntimeRevision
        VStack(alignment: .leading, spacing: 10) {
            Text("AI 模型")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            VStack(spacing: 0) {
                providerAndKeyBlock
                rowDivider
                priorityQueueBlock
                rowDivider
                properNounDetectionRow
                rowDivider
                phraseDetectionRow
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
        }
        .onAppear {
            if let configuredProvider = appState.aiSettings.queue.first?.provider {
                selectedProvider = configuredProvider
            }
            syncProviderDrafts()
        }
        .onChange(of: selectedProvider) { _, _ in
            syncProviderDrafts()
            fetchErrorMessage = nil
            discoveredModels = []
            showDiscoveredDrawer = false
            keySavedFeedback = false
        }
    }

    // MARK: - Block 1: Provider & API Key

    private var providerAndKeyBlock: some View {
        let isInvalid = appState.service.isProviderAuthInvalid(selectedProvider)

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("供應商與 API Key")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)

                    Text("Keychain")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(palette.bgSurfaceSoft, in: Capsule())
                        .overlay(Capsule().stroke(palette.borderHairline, lineWidth: 1))

                    if isInvalid {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(palette.hlUnknownDot)
                                .frame(width: 6, height: 6)
                            Text("金鑰無效（已暫停呼叫）")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(palette.hlUnknownInk)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(palette.hlUnknownBg, in: Capsule())
                    }

                    if keySavedFeedback {
                        Text("已更新金鑰")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.hlMasteredInk)
                    }
                }

                Text("金鑰僅存於 macOS Keychain，不會隨備份檔匯出")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkMuted)
            }

            HStack(spacing: 8) {
                Picker("供應商", selection: $selectedProvider) {
                    ForEach(AIProviderKind.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                .labelsHidden()
                .frame(width: 178)

                SecureField("貼上 API Key", text: $apiKeyDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6.5)
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(fetchErrorMessage != nil ? palette.hlUnknownDot : palette.borderHairline, lineWidth: 1)
                    )
                    .onSubmit {
                        saveCurrentAPIKey()
                    }

                Button("儲存") {
                    saveCurrentAPIKey()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )

                Button {
                    triggerFetchModels()
                } label: {
                    HStack(spacing: 5) {
                        if isFetchingModels {
                            ProgressView()
                                .controlSize(.mini)
                        }
                        Text("讀取可用模型")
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

            if selectedProvider.supportsCustomBaseURL {
                HStack(spacing: 8) {
                    Text("端點網址")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                    TextField("例如 http://localhost:11434/v1", text: $customBaseURLDraft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(palette.borderHairline, lineWidth: 1)
                        )
                        .onChange(of: customBaseURLDraft) { _, newVal in
                            var updated = appState.aiSettings
                            updated.customOpenAIBaseURL = newVal.trimmingCharacters(in: .whitespacesAndNewlines)
                            appState.saveAISettings(updated)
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

            if showDiscoveredDrawer {
                VStack(alignment: .leading, spacing: 6) {
                    if discoveredModels.isEmpty {
                        Text("此供應商未回傳可用文字模型，您仍可在下方手動輸入 Model ID。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.inkMuted)
                    } else {
                        ScrollView {
                            VStack(spacing: 6) {
                                ForEach(discoveredModels) { model in
                                    let alreadyInQueue = appState.aiSettings.queue.contains {
                                        $0.provider == model.provider && $0.modelId == model.id
                                    }
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(model.id)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(palette.inkPrimary)
                                            Text(model.formattedContextWindow)
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(palette.inkMuted)
                                        }
                                        Spacer()
                                        Button {
                                            appState.addModelToAIQueue(
                                                AIModelConfig(
                                                    provider: model.provider,
                                                    modelId: model.id,
                                                    inputTokenLimit: model.inputTokenLimit
                                                )
                                            )
                                        } label: {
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
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .stroke(palette.borderHairline, lineWidth: 1)
                                    )
                                }
                            }
                        }
                        .frame(maxHeight: 200)
                    }
                }
                .padding(10)
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }

            HStack(spacing: 8) {
                TextField("手動輸入 Model ID（例如 gemma-4-31b-it）", text: $manualModelIdDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
                    .onSubmit {
                        addManualModel()
                    }

                Button("加入") {
                    addManualModel()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
    }

    // MARK: - Block 2: Priority Queue & Quotas

    private var priorityQueueBlock: some View {
        let queue = appState.aiSettings.queue
        let now = appState.currentAIDate

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("優先順序與額度上限")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)
                Text("限流時自動切換至下一順位；RPM / TPM / RPD 留空代表不限（RPD 每日 PT 00:00 重置）")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkMuted)
            }

            if queue.isEmpty {
                Text("尚未加入任何 AI 模型，閱讀、查詞與翻譯將維持完全離線模式。")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkMuted)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(queue.enumerated()), id: \.element.id) { index, model in
                        let status = appState.service.aiModelRuntimeStatus(for: model)
                        AIQueueRowView(
                            rank: index + 1,
                            model: model,
                            status: status,
                            now: now,
                            canMoveUp: index > 0,
                            canMoveDown: index < queue.count - 1,
                            palette: palette,
                            onMoveUp: { appState.moveAIModel(from: index, by: -1) },
                            onMoveDown: { appState.moveAIModel(from: index, by: 1) },
                            onRemove: { appState.removeAIModel(at: index) },
                            onUpdateLimits: { rpm, tpm, rpd in
                                appState.updateAIModelLimits(
                                    modelConfigId: model.id,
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
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
    }

    // MARK: - Block 3: Proper Noun Detection Model

    private var properNounDetectionRow: some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text("專有名詞偵測模型")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)
                Text("開啟文章時批次偵測領域專有名詞，讀到該句時自動收錄")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkMuted)
            }

            Spacer(minLength: 12)

            Picker(
                "專有名詞偵測模型",
                selection: Binding(
                    get: { appState.aiSettings.properNounDetectionMode },
                    set: { appState.setProperNounDetectionMode($0) }
                )
            ) {
                ForEach(ProperNounDetectionMode.allCases, id: \.self) { mode in
                    Text(mode.displayTitle).tag(mode)
                }
            }
            .labelsHidden()
            .frame(width: 170)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    // MARK: - Block 4: Phrase Detection Toggle (#66)

    private var phraseDetectionRow: some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text("片語偵測")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)
                Text("沿用優先順序中的文字模型依閱讀進度分段掃描；點擊片語內任一字時展開整組釋義")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkMuted)
            }

            Spacer(minLength: 12)

            Toggle(
                "片語偵測",
                isOn: Binding(
                    get: { appState.aiSettings.phraseDetectionEnabled },
                    set: { appState.setPhraseDetectionEnabled($0) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(palette.borderHairline)
            .frame(height: 1)
    }

    // MARK: - Actions

    private func syncProviderDrafts() {
        apiKeyDraft = appState.apiKey(for: selectedProvider)
        customBaseURLDraft = appState.aiSettings.customOpenAIBaseURL
    }

    private func saveCurrentAPIKey() {
        appState.saveAPIKey(apiKeyDraft, for: selectedProvider)
        fetchErrorMessage = nil
        keySavedFeedback = true
    }

    private func triggerFetchModels() {
        fetchErrorMessage = nil
        keySavedFeedback = false
        isFetchingModels = true
        let provider = selectedProvider
        let draft = apiKeyDraft
        let customBase = customBaseURLDraft

        Task { @MainActor in
            defer { isFetchingModels = false }
            do {
                let models = try await appState.discoverAIModels(
                    provider: provider,
                    apiKeyDraft: draft,
                    customBaseURL: provider.supportsCustomBaseURL ? customBase : nil
                )
                discoveredModels = models
                showDiscoveredDrawer = true
                fetchErrorMessage = nil
            } catch {
                // Keep apiKeyDraft intact so user can fix it right away.
                fetchErrorMessage = error.localizedDescription
            }
        }
    }

    private func addManualModel() {
        let cleaned = manualModelIdDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        if !apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            appState.saveAPIKey(apiKeyDraft, for: selectedProvider)
        }
        appState.addModelToAIQueue(
            AIModelConfig(
                provider: selectedProvider,
                modelId: cleaned,
                inputTokenLimit: nil
            )
        )
        manualModelIdDraft = ""
    }
}

private struct AIQueueRowView: View {
    let rank: Int
    let model: AIModelConfig
    let status: AIModelRuntimeStatus
    let now: Date
    let canMoveUp: Bool
    let canMoveDown: Bool
    let palette: ThemePalette
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onRemove: () -> Void
    let onUpdateLimits: (Int?, Int?, Int?) -> Void

    @State private var rpmText: String = ""
    @State private var tpmText: String = ""
    @State private var rpdText: String = ""

    var body: some View {
        let isCooldown = status.isInCooldown(at: now)

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                Text("\(rank)")
                    .font(.system(size: 12, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 22, height: 22)
                    .background(palette.bgSurface, in: Circle())
                    .overlay(Circle().stroke(palette.borderHairline, lineWidth: 1))

                VStack(alignment: .leading, spacing: 1) {
                    Text(model.modelId)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                    Text("\(model.provider.displayName) · \(model.formattedContextWindow)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.inkMuted)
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

                HStack(spacing: 4) {
                    smallButton("↑", disabled: !canMoveUp, action: onMoveUp)
                    smallButton("↓", disabled: !canMoveDown, action: onMoveDown)
                    smallButton("移除", disabled: false, action: onRemove)
                }
            }

            HStack(spacing: 10) {
                quotaField(label: "RPM", text: $rpmText)
                quotaField(label: "TPM", text: $tpmText)
                quotaField(label: "RPD", text: $rpdText)
            }

            Text("今日已用 \(status.usedToday) / \(model.rpdLimit.map(String.init) ?? "不限")")
                .font(.system(size: 11.5))
                .monospacedDigit()
                .foregroundStyle(palette.inkMuted)
        }
        .padding(12)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(
                    status.isProviderAuthInvalid
                        ? palette.hlUnknownDot.opacity(0.45)
                        : (isCooldown ? palette.hlLearningDot.opacity(0.55) : palette.borderHairline),
                    lineWidth: 1
                )
        )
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
        onUpdateLimits(Int(rpmText.trimmingCharacters(in: .whitespaces)),
                       Int(tpmText.trimmingCharacters(in: .whitespaces)),
                       Int(rpdText.trimmingCharacters(in: .whitespaces)))
    }

    private func quotaField(label: String, text: Binding<String>) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(palette.inkMuted)
                .frame(width: 30, alignment: .leading)
            TextField("不限", text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .monospacedDigit()
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
                .onChange(of: text.wrappedValue) { _, _ in
                    commitLimits()
                }
        }
    }

    private func smallButton(_ title: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(disabled ? palette.inkMuted.opacity(0.4) : palette.inkPrimary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .disabled(disabled)
    }
}
