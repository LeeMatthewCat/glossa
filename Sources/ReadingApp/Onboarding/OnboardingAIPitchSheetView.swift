import ReadingCore
import SwiftUI

// @elyx .scratch/phase7-6-onboarding-redesign/phase7-6-onboarding-flow.elyx#s14Unit10AIPitch

/// Unit 10 精簡版 520px macOS AI 語境翻譯接入表單（Phase 7-6 #213）：
/// - 單一 Pop-Up 下拉式供應商選單（移除「推薦・免費額度」與「取得免費 Key ›」）
/// - 乾淨的 API Key 輸入欄（移除下方冗長說明字）與切換顯示／隱藏按鈕
/// - 直接嵌入 Phase 7-5.5 雙金鑰儲存模式選擇卡片（預設 macOS 鑰匙圈／可切換本機加密檔）
public struct OnboardingAIPitchSheetView: View {
    @Environment(\.interfaceScale) private var uiScale

    public let selectedProvider: AIProviderKind
    @Binding public var apiKeyDraft: String
    @Binding public var customBaseURLDraft: String
    public let selectedStorageMode: APIKeyStorageMode
    public let isVerifying: Bool
    public let errorMessage: String?
    public let clauses: [OnboardingAIReassuranceClause]
    public let palette: ThemePalette
    public let availableSize: CGSize?
    public let onSelectProvider: (AIProviderKind) -> Void
    public let onSelectStorageMode: (APIKeyStorageMode) -> Void
    public let onVerifyAndConnect: () -> Void
    public let onDeclineOffline: () -> Void

    @State private var isKeyRevealed: Bool = false
    @State private var middleContentHeight: CGFloat? = nil

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    public init(
        selectedProvider: AIProviderKind,
        apiKeyDraft: Binding<String>,
        customBaseURLDraft: Binding<String>,
        selectedStorageMode: APIKeyStorageMode = .keychain,
        isVerifying: Bool,
        errorMessage: String?,
        clauses: [OnboardingAIReassuranceClause] = OnboardingPhase42Fixtures.aiReassuranceClauses,
        palette: ThemePalette,
        availableSize: CGSize? = nil,
        onSelectProvider: @escaping (AIProviderKind) -> Void,
        onSelectStorageMode: @escaping (APIKeyStorageMode) -> Void = { _ in },
        onVerifyAndConnect: @escaping () -> Void,
        onDeclineOffline: @escaping () -> Void
    ) {
        self.selectedProvider = selectedProvider
        self._apiKeyDraft = apiKeyDraft
        self._customBaseURLDraft = customBaseURLDraft
        self.selectedStorageMode = selectedStorageMode
        self.isVerifying = isVerifying
        self.errorMessage = errorMessage
        self.clauses = clauses
        self.palette = palette
        self.availableSize = availableSize
        self.onSelectProvider = onSelectProvider
        self.onSelectStorageMode = onSelectStorageMode
        self.onVerifyAndConnect = onVerifyAndConnect
        self.onDeclineOffline = onDeclineOffline
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
                .padding(.horizontal, s.pt(24))
                .padding(.top, s.pt(22))
                .padding(.bottom, s.pt(14))
                .fixedSize(horizontal: false, vertical: true)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: s.pt(14)) {
                    providerDropdownSection

                    credentialsInputSection

                    if let errorMessage, !errorMessage.isEmpty {
                        errorBanner(errorMessage)
                    }

                    storageModeSection
                }
                .padding(.horizontal, s.pt(24))
                .padding(.top, s.pt(2))
                .padding(.bottom, s.pt(16))
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { newHeight in
                    if newHeight > 1, abs((middleContentHeight ?? 0) - newHeight) > 0.5 {
                        middleContentHeight = newHeight
                    }
                }
            }
            .frame(maxHeight: middleContentHeight)

            Divider()
                .overlay(palette.borderHairline)
                .padding(.horizontal, s.pt(24))

            bottomActionBar
                .padding(.horizontal, s.pt(24))
                .padding(.top, s.pt(14))
                .padding(.bottom, s.pt(20))
                .fixedSize(horizontal: false, vertical: true)
        }
        .interfaceScaledSheet(
            baseWidth: 520,
            baseMaxHeight: 620,
            availableSize: availableSize,
            alignment: .leading
        )
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(16), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(16), style: .continuous)
                .stroke(palette.borderStrong, lineWidth: 1)
        )
        .shadow(
            color: Color.black.opacity(palette.colorScheme == .dark ? 0.44 : 0.18),
            radius: s.pt(26),
            x: 0,
            y: s.pt(12)
        )
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: s.pt(6)) {
            Text("接入 AI 語境翻譯")
                .font(s.font(18, weight: .bold))
                .foregroundStyle(palette.inkPrimary)

            Text("剛才的語境釋義與片語辨識皆由 AI 驅動。填入自己的 API Key，即可解鎖完整語境翻譯、專有名詞與跨句指代。")
                .font(s.font(12.5))
                .foregroundStyle(palette.inkSecondary)
                .lineSpacing(s.pt(2.5))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Single Pop-Up Provider Dropdown

    private var providerDropdownSection: some View {
        VStack(alignment: .leading, spacing: s.pt(6)) {
            Text("模型供應商")
                .font(s.font(12, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            Menu {
                ForEach(AIProviderKind.allCases) { provider in
                    Button {
                        onSelectProvider(provider)
                    } label: {
                        if provider == selectedProvider {
                            Label(onboardingLabel(for: provider), systemImage: "checkmark")
                        } else {
                            Text(onboardingLabel(for: provider))
                        }
                    }
                }
            } label: {
                HStack(spacing: s.pt(8)) {
                    Text(onboardingLabel(for: selectedProvider))
                        .font(s.font(13, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                    Spacer(minLength: s.pt(8))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(s.icon(11, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)
                }
                .padding(.horizontal, s.pt(11))
                .padding(.vertical, s.pt(7.5))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    palette.bgSurfaceSoft,
                    in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .pointingHandHover()
            .disabled(isVerifying)
            .accessibilityIdentifier("onboardingAIProviderMenu")
        }
    }

    private func onboardingLabel(for provider: AIProviderKind) -> String {
        switch provider {
        case .google: return "Google AI Studio"
        case .openai: return "OpenAI"
        case .anthropic: return "Anthropic Claude"
        case .openrouter: return "OpenRouter"
        case .openaiCompatible: return "OpenAI 相容 / 本機模型"
        }
    }

    // MARK: - API Key & Conditional Base URL Inputs

    private var credentialsInputSection: some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            if selectedProvider.supportsCustomBaseURL {
                VStack(alignment: .leading, spacing: s.pt(6)) {
                    Text("端點網址")
                        .font(s.font(12, weight: .semibold))
                        .foregroundStyle(palette.inkSecondary)

                    TextField("例如 http://localhost:11434/v1", text: $customBaseURLDraft)
                        .textFieldStyle(.plain)
                        .font(s.font(13))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, s.pt(11))
                        .padding(.vertical, s.pt(7.5))
                        .background(
                            palette.bgSurfaceSoft,
                            in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                }
            }

            VStack(alignment: .leading, spacing: s.pt(6)) {
                Text("API Key")
                    .font(s.font(12, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)

                HStack(spacing: s.pt(8)) {
                    Group {
                        if isKeyRevealed {
                            TextField(
                                selectedProvider.requiresAPIKey ? "貼上 API Key" : "可留空（本機模型）",
                                text: $apiKeyDraft
                            )
                        } else {
                            SecureField(
                                selectedProvider.requiresAPIKey ? "貼上 API Key" : "可留空（本機模型）",
                                text: $apiKeyDraft
                            )
                        }
                    }
                    .textFieldStyle(.plain)
                    .font(s.font(13))
                    .foregroundStyle(palette.inkPrimary)
                    .onSubmit {
                        if !isVerifying {
                            onVerifyAndConnect()
                        }
                    }

                    Button {
                        isKeyRevealed.toggle()
                    } label: {
                        Text(isKeyRevealed ? "隱藏" : "顯示")
                            .font(s.font(11.5, weight: .medium))
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.horizontal, s.pt(7))
                            .padding(.vertical, s.pt(3))
                            .background(
                                palette.bgHover,
                                in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .pointingHandHover()
                }
                .padding(.horizontal, s.pt(11))
                .padding(.vertical, s.pt(6))
                .background(
                    palette.bgSurfaceSoft,
                    in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        .stroke(
                            (errorMessage?.isEmpty == false) ? palette.hlUnknownDot : palette.borderStrong,
                            lineWidth: 1
                        )
                )
            }
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: s.pt(7)) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(s.icon(11.5, weight: .regular))
                .foregroundStyle(palette.hlUnknownDot)
            Text(message)
                .font(s.font(12, weight: .medium))
                .foregroundStyle(palette.hlUnknownInk)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, s.pt(11))
        .padding(.vertical, s.pt(8))
        .background(
            palette.hlUnknownBg,
            in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
        )
    }

    // MARK: - Dual API Key Storage Mode Cards (Phase 7-5.5)

    private var storageModeSection: some View {
        VStack(alignment: .leading, spacing: s.pt(8)) {
            HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                Text("金鑰儲存方式")
                    .font(s.font(12, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)

                Spacer(minLength: s.pt(6))

                Text("隨時可於設定切換")
                    .font(s.font(11))
                    .foregroundStyle(palette.inkMuted)
            }

            HStack(alignment: .top, spacing: s.pt(10)) {
                storageModeCard(
                    mode: .keychain,
                    systemImage: "laptopcomputer",
                    title: "macOS 鑰匙圈",
                    badgeText: "預設",
                    subtitle: "系統權限把關，防護力最高；每次更新 App 後需再點一次「永遠允許」。"
                )

                storageModeCard(
                    mode: .localEncryptedFile,
                    systemImage: "doc.text",
                    title: "本機加密檔",
                    badgeText: "更新免彈窗",
                    subtitle: "獨立加密存於本機並排除備份，更新零彈窗；換機需重填，防護弱於鑰匙圈。"
                )
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func storageModeCard(
        mode: APIKeyStorageMode,
        systemImage: String,
        title: String,
        badgeText: String,
        subtitle: String
    ) -> some View {
        let isSelected = selectedStorageMode == mode
        return Button {
            onSelectStorageMode(mode)
        } label: {
            VStack(alignment: .leading, spacing: s.pt(6)) {
                HStack(alignment: .center, spacing: s.pt(6)) {
                    Image(systemName: systemImage)
                        .font(s.icon(12, weight: .semibold))
                        .foregroundStyle(isSelected ? palette.accent : palette.inkSecondary)
                        .frame(width: s.pt(14), height: s.pt(14))

                    Text(title)
                        .font(s.font(12.5, weight: .semibold))
                        .foregroundStyle(isSelected ? palette.accent : palette.inkPrimary)
                        .lineLimit(1)

                    Spacer(minLength: s.pt(2))

                    Text(badgeText)
                        .font(s.font(10, weight: .semibold))
                        .foregroundStyle(isSelected ? palette.accent : palette.inkMuted)
                        .padding(.horizontal, s.pt(6))
                        .padding(.vertical, s.pt(2))
                        .background(
                            isSelected ? palette.accentSoft : palette.bgSurface,
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .stroke(
                                    isSelected ? palette.rootBorder : palette.borderHairline,
                                    lineWidth: 1
                                )
                        )
                        .fixedSize(horizontal: true, vertical: false)
                }

                Text(subtitle)
                    .font(s.font(11))
                    .foregroundStyle(palette.inkMuted)
                    .lineSpacing(s.pt(2))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, s.pt(11))
            .padding(.vertical, s.pt(10))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                isSelected ? palette.accentSoft : palette.bgSurfaceSoft,
                in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                    .stroke(
                        isSelected ? palette.accent : palette.borderHairline,
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
        .disabled(isVerifying)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("onboardingAPIKeyStorageCard_\(mode.rawValue)")
    }

    // MARK: - Bottom Action Bar

    private var bottomActionBar: some View {
        HStack(spacing: s.pt(10)) {
            Button(action: onDeclineOffline) {
                Text("先略過，維持離線")
                    .font(s.font(13, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.horizontal, s.pt(14))
                    .padding(.vertical, s.pt(8))
                    .background(
                        palette.bgSurfaceSoft,
                        in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                            .stroke(palette.borderStrong, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandHover()
            .disabled(isVerifying)

            Spacer(minLength: s.pt(8))

            Button(action: onVerifyAndConnect) {
                HStack(spacing: s.pt(6)) {
                    if isVerifying {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .font(s.icon(12.5, weight: .semibold))
                    }
                    Text("驗證並接入")
                        .font(s.font(13, weight: .semibold))
                }
                .foregroundStyle(palette.accentInk)
                .padding(.horizontal, s.pt(16))
                .padding(.vertical, s.pt(8))
                .background(
                    palette.accent,
                    in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandHover()
            .disabled(isVerifying)
        }
    }
}
