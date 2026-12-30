import SwiftUI
import ReadingCore

// @elyx .scratch/phase7-5.5-api-key-storage/phase7-5.5-api-key-storage.elyx#deniedFallbackModal

/// Unified fallback modal shared by both post-update Keychain authorization failure/denial
/// and Settings「macOS 鑰匙圈 → 本機加密檔」denied authorization (ADR-0020).
/// Dismissing via backdrop click or `Esc` is handled by `glossaBackdropModal` and behaves
/// identically to clicking「先略過，離線閱讀」.
struct KeychainDeniedFallbackModalView: View {
    let appState: AppState
    let palette: ThemePalette

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        VStack(alignment: .leading, spacing: s.pt(14)) {
            // 1. Header
            HStack(alignment: .center, spacing: s.pt(10)) {
                ZStack {
                    Circle()
                        .fill(palette.hlLearningBg)
                    Text("!")
                        .font(s.font(11.5, weight: .bold))
                        .foregroundStyle(palette.hlLearningDot)
                }
                .frame(width: s.pt(24), height: s.pt(24))

                Text("尚未取得鑰匙圈永久授權")
                    .font(s.font(15.5, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
            }

            // 2. Lead description
            Text("系統未收到「永遠允許」授權，請點選下方任一方式繼續：")
                .font(s.font(12.5))
                .foregroundStyle(palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)

            // 3. Equal-width dual action cards
            HStack(alignment: .top, spacing: s.pt(10)) {
                actionCard(
                    systemImage: "laptopcomputer",
                    title: "再試一次授權",
                    description: "重開系統密碼框，輸入密碼並點「永遠允許」即可繼續使用。",
                    isPrimary: true
                ) {
                    Task {
                        await appState.retryKeychainAuthorizationFromFallbackModal()
                    }
                }

                actionCard(
                    systemImage: "doc.text",
                    title: "改用本機加密檔",
                    description: "直接免密碼切換，稍後再到「AI 模型」重貼金鑰即可。",
                    isPrimary: false
                ) {
                    appState.switchToLocalEncryptedFileSkippingMigrationFromFallbackModal()
                }
            }

            // 4. Bottom full-width secondary dismiss button
            Button {
                appState.dismissKeychainDeniedFallbackModal()
            } label: {
                Text("先略過，離線閱讀")
                    .font(s.font(13, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, s.pt(8))
                    .padding(.horizontal, s.pt(14))
                    .background(
                        palette.bgSurface,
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
            .padding(.top, s.pt(2))
            .accessibilityIdentifier("keychainFallbackSkipOfflineButton")
        }
        .padding(.vertical, s.pt(22))
        .padding(.horizontal, s.pt(24))
        .frame(width: s.pt(492), alignment: .leading)
        .background(
            palette.bgSurface,
            in: RoundedRectangle(cornerRadius: s.pt(16), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(16), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(
            color: Color.black.opacity(palette.colorScheme == .dark ? 0.48 : 0.18),
            radius: s.pt(24),
            y: s.pt(10)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("keychainDeniedFallbackModal")
    }

    private func actionCard(
        systemImage: String,
        title: String,
        description: String,
        isPrimary: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: s.pt(6)) {
                HStack(alignment: .center, spacing: s.pt(7)) {
                    Image(systemName: systemImage)
                        .font(s.icon(13.5, weight: .semibold))
                        .foregroundStyle(isPrimary ? palette.accent : palette.inkSecondary)
                        .frame(width: s.pt(16), height: s.pt(16))

                    Text(title)
                        .font(s.font(13.5, weight: .semibold))
                        .foregroundStyle(isPrimary ? palette.accent : palette.inkPrimary)
                        .lineLimit(1)
                }

                Text(description)
                    .font(s.font(11.5))
                    .foregroundStyle(isPrimary ? palette.inkSecondary : palette.inkMuted)
                    .lineSpacing(s.pt(2))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, s.pt(13))
            .padding(.horizontal, s.pt(14))
            .frame(maxWidth: .infinity, minHeight: s.pt(86), alignment: .topLeading)
            .background(
                isPrimary ? palette.accentSoft : palette.bgSurfaceSoft,
                in: RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
                    .stroke(
                        isPrimary ? palette.accent : palette.borderHairline,
                        lineWidth: isPrimary ? 1.5 : 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }
}
