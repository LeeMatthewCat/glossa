import ReadingCore
import SwiftUI

/// Phase 4-2 第 4 句 AI 語境升級與四條安心保障詢問彈窗（#100）：
/// 預設選中 Google AI Studio（附免費額度推薦標籤），支援切換全部 5 種供應商與自訂端點網址，並完整呈現 4 條隱私與限流承諾。
public struct OnboardingAIPitchSheetView: View {
    @Environment(\.interfaceScale) private var uiScale

    public let selectedProvider: AIProviderKind
    @Binding public var apiKeyDraft: String
    @Binding public var customBaseURLDraft: String
    public let isVerifying: Bool
    public let errorMessage: String?
    public let clauses: [OnboardingAIReassuranceClause]
    public let palette: ThemePalette
    public let availableSize: CGSize?
    public let onSelectProvider: (AIProviderKind) -> Void
    public let onVerifyAndConnect: () -> Void
    public let onDeclineOffline: () -> Void

    @State private var isKeyRevealed: Bool = false
    @State private var middleContentHeight: CGFloat? = nil

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    public init(
        selectedProvider: AIProviderKind,
        apiKeyDraft: Binding<String>,
        customBaseURLDraft: Binding<String>,
        isVerifying: Bool,
        errorMessage: String?,
        clauses: [OnboardingAIReassuranceClause],
        palette: ThemePalette,
        availableSize: CGSize? = nil,
        onSelectProvider: @escaping (AIProviderKind) -> Void,
        onVerifyAndConnect: @escaping () -> Void,
        onDeclineOffline: @escaping () -> Void
    ) {
        self.selectedProvider = selectedProvider
        self._apiKeyDraft = apiKeyDraft
        self._customBaseURLDraft = customBaseURLDraft
        self.isVerifying = isVerifying
        self.errorMessage = errorMessage
        self.clauses = clauses
        self.palette = palette
        self.availableSize = availableSize
        self.onSelectProvider = onSelectProvider
        self.onVerifyAndConnect = onVerifyAndConnect
        self.onDeclineOffline = onDeclineOffline
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
                .padding(.horizontal, s.pt(26))
                .padding(.top, s.pt(24))
                .padding(.bottom, s.pt(14))
                .fixedSize(horizontal: false, vertical: true)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: s.pt(18)) {
                    providerSelectorSection

                    credentialsInputSection

                    if let errorMessage, !errorMessage.isEmpty {
                        errorBanner(errorMessage)
                    }

                    reassuranceClausesSection
                }
                .padding(.horizontal, s.pt(26))
                .padding(.top, s.pt(4))
                .padding(.bottom, s.pt(18))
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
                .padding(.horizontal, s.pt(26))

            bottomActionBar
                .padding(.horizontal, s.pt(26))
                .padding(.top, s.pt(16))
                .padding(.bottom, s.pt(22))
                .fixedSize(horizontal: false, vertical: true)
        }
        .interfaceScaledSheet(
            baseWidth: 640,
            baseMaxHeight: 680,
            availableSize: availableSize,
            alignment: .leading
        )
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(18), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(18), style: .continuous)
                .stroke(palette.borderStrong, lineWidth: 1)
        )
        .shadow(
            color: Color.black.opacity(palette.colorScheme == .dark ? 0.42 : 0.16),
            radius: s.pt(28),
            x: 0,
            y: s.pt(12)
        )
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: s.pt(8)) {
            HStack(spacing: s.pt(6)) {
                Image(systemName: "sparkles")
                    .font(s.icon(11, weight: .semibold))
                Text("語境翻譯升級")
                    .font(s.font(11.5, weight: .semibold))
            }
            .foregroundStyle(palette.accent)
            .padding(.horizontal, s.pt(10))
            .padding(.vertical, s.pt(4))
            .background(palette.accentSoft, in: Capsule())

            Text("接入 AI 模型，升級當句語境翻譯")
                .font(s.font(21, weight: .bold))
                .foregroundStyle(palette.inkPrimary)

            Text("離線翻譯沒有前後文時，偶爾會把 between the lines 這類片語照字面直譯。接入自己的 AI 金鑰後，系統會結合文章標題與前後句語境，翻出自然道地的中文。")
                .font(s.font(13.5))
                .foregroundStyle(palette.inkSecondary)
                .lineSpacing(s.pt(3))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 5-Provider Selector Tabs

    private var providerSelectorSection: some View {
        VStack(alignment: .leading, spacing: s.pt(8)) {
            Text("選擇模型供應商")
                .font(s.font(12.5, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            WrappingFlowLayout(horizontalSpacing: s.pt(7), verticalSpacing: s.pt(7)) {
                ForEach(AIProviderKind.allCases) { provider in
                    providerTabPill(for: provider)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func providerTabPill(for provider: AIProviderKind) -> some View {
        let isSelected = selectedProvider == provider
        return Button {
            onSelectProvider(provider)
        } label: {
            HStack(spacing: s.pt(6)) {
                Text(onboardingLabel(for: provider))
                    .font(s.font(12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? palette.accent : palette.inkPrimary)

                if provider == .google {
                    Text("推薦 · 免費額度好申請")
                        .font(s.font(10.5, weight: .semibold))
                        .foregroundStyle(isSelected ? palette.accentInk : palette.accent)
                        .padding(.horizontal, s.pt(6.5))
                        .padding(.vertical, s.pt(2))
                        .background(
                            isSelected ? palette.accent : palette.accentSoft,
                            in: Capsule()
                        )
                }
            }
            .padding(.horizontal, s.pt(11))
            .padding(.vertical, s.pt(6.5))
            .background(
                isSelected ? palette.accentSoft : palette.bgSurfaceSoft,
                in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                    .stroke(
                        isSelected ? palette.accent : palette.borderHairline,
                        lineWidth: isSelected ? 1.3 : 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
        .disabled(isVerifying)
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

    // MARK: - API Key & Custom Base URL Inputs

    private var credentialsInputSection: some View {
        VStack(alignment: .leading, spacing: s.pt(9)) {
            HStack(spacing: s.pt(8)) {
                Group {
                    if isKeyRevealed {
                        TextField(
                            selectedProvider.requiresAPIKey
                                ? "貼上 API Key（僅讀取模型清單驗證，不消耗生成額度）"
                                : "API Key（本機相容模型如 Ollama 可留空）",
                            text: $apiKeyDraft
                        )
                    } else {
                        SecureField(
                            selectedProvider.requiresAPIKey
                                ? "貼上 API Key（僅讀取模型清單驗證，不消耗生成額度）"
                                : "API Key（本機相容模型如 Ollama 可留空）",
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
                    Image(systemName: isKeyRevealed ? "eye.slash" : "eye")
                        .font(s.icon(12.5, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: s.pt(24), height: s.pt(24))
                }
                .buttonStyle(.plain)
                .help(isKeyRevealed ? "隱藏金鑰內容" : "顯示金鑰內容")
            }
            .padding(.horizontal, s.pt(11))
            .padding(.vertical, s.pt(7))
            .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                    .stroke(
                        (errorMessage?.isEmpty == false) ? palette.hlUnknownDot : palette.borderStrong,
                        lineWidth: 1
                    )
            )

            if selectedProvider.supportsCustomBaseURL {
                HStack(spacing: s.pt(8)) {
                    Text("端點網址")
                        .font(s.font(12.5, weight: .medium))
                        .foregroundStyle(palette.inkMuted)

                    TextField("例如 http://localhost:11434/v1", text: $customBaseURLDraft)
                        .textFieldStyle(.plain)
                        .font(s.font(13))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, s.pt(10))
                        .padding(.vertical, s.pt(6.5))
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                                .stroke(palette.borderHairline, lineWidth: 1)
                        )
                }
            }
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: s.pt(7)) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(s.icon(12, weight: .regular))
                .foregroundStyle(palette.hlUnknownDot)
            Text(message)
                .font(s.font(12.5, weight: .medium))
                .foregroundStyle(palette.hlUnknownInk)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, s.pt(12))
        .padding(.vertical, s.pt(8.5))
        .background(palette.hlUnknownBg, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
    }

    // MARK: - 4 Reassurance Clauses Grid

    private var reassuranceClausesSection: some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            HStack(spacing: s.pt(6)) {
                Image(systemName: "checkmark.shield.fill")
                    .font(s.icon(12.5, weight: .semibold))
                    .foregroundStyle(palette.hlMasteredDot)
                Text("隱私與額度安心保障")
                    .font(s.font(12.5, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
            }

            VStack(spacing: s.pt(10)) {
                ForEach(0..<((clauses.count + 1) / 2), id: \.self) { row in
                    HStack(alignment: .top, spacing: s.pt(10)) {
                        reassuranceClauseCard(clauses[row * 2])
                        if row * 2 + 1 < clauses.count {
                            reassuranceClauseCard(clauses[row * 2 + 1])
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func reassuranceClauseCard(_ clause: OnboardingAIReassuranceClause) -> some View {
        VStack(alignment: .leading, spacing: s.pt(6)) {
            HStack(spacing: s.pt(7)) {
                Image(systemName: symbolName(forClauseId: clause.id))
                    .font(s.icon(12, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .frame(width: s.pt(24), height: s.pt(24))
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))

                Text(clause.title)
                    .font(s.font(13, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }

            Text(clause.detail)
                .font(s.font(12))
                .foregroundStyle(palette.inkSecondary)
                .lineSpacing(s.pt(2.5))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(s.pt(11))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private func symbolName(forClauseId id: Int) -> String {
        switch id {
        case 1: return "lock.fill"
        case 2: return "shield.lefthalf.filled"
        case 3: return "speedometer"
        case 4: return "sparkles"
        default: return "checkmark.shield"
        }
    }

    // MARK: - Bottom Action Bar

    private var bottomActionBar: some View {
        HStack(spacing: s.pt(10)) {
            Button(action: onDeclineOffline) {
                Text("先不用，維持離線翻譯")
                    .font(s.font(13.5, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.horizontal, s.pt(14))
                    .padding(.vertical, s.pt(9))
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                            .stroke(palette.borderStrong, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandHover()
            .disabled(isVerifying)

            Spacer(minLength: s.pt(8))

            Button(action: onVerifyAndConnect) {
                HStack(spacing: s.pt(7)) {
                    if isVerifying {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .font(s.icon(13.5, weight: .semibold))
                    }
                    Text("驗證並接入")
                        .font(s.font(13.5, weight: .semibold))
                }
                .foregroundStyle(palette.accentInk)
                .padding(.horizontal, s.pt(18))
                .padding(.vertical, s.pt(9))
                .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandHover()
            .disabled(isVerifying)
        }
    }
}
