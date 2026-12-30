import SwiftUI
import ReadingCore

// @elyx .scratch/phase7-5.5-api-key-storage/phase7-5.5-api-key-storage.elyx#settingsDataAndSecurity

/// Settings Tab 4（「資料與安全」）dual-card API key storage mode picker placed above
/// the existing「個人資料庫備份」section (Delta-only per AGENTS.md & ADR-0020).
struct APIKeyStorageSettingsSectionView: View {
    let appState: AppState
    let palette: ThemePalette

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var currentMode: APIKeyStorageMode {
        appState.apiKeyStorageMode
    }

    var body: some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            Text("API 金鑰儲存方式")
                .font(s.font(13.5, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: s.pt(12)) {
                    storageCard(
                        mode: .keychain,
                        systemImage: "laptopcomputer",
                        title: "macOS 鑰匙圈",
                        badgeText: currentMode == .keychain ? "使用中" : "系統權限",
                        subtitle: "交由系統權限把關，防護層級最高；每次更新 App 後需重新點一次「永遠允許」。",
                        isSelected: currentMode == .keychain
                    )

                    storageCard(
                        mode: .localEncryptedFile,
                        systemImage: "doc.text",
                        title: "本機加密檔",
                        badgeText: currentMode == .localEncryptedFile ? "使用中" : "更新免彈窗",
                        subtitle: "獨立加密存放於本機且排除系統備份，更新零彈窗；換機需重填，防護力弱於鑰匙圈。",
                        isSelected: currentMode == .localEncryptedFile
                    )
                }
                .padding(.horizontal, s.pt(18))
                .padding(.vertical, s.pt(16))

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)

                HStack(alignment: .center, spacing: s.pt(16)) {
                    VStack(alignment: .leading, spacing: s.pt(2)) {
                        Text("擇一儲存與自動搬移")
                            .font(s.font(13.5, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)

                        Text("切換儲存方式時會自動搬移既有金鑰並清除舊位置，絕不殘留雙份、也不會寫入 SQLite 資料庫備份。")
                            .font(s.font(12))
                            .foregroundStyle(palette.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: s.pt(12))

                    Text("預設：鑰匙圈")
                        .font(s.font(11.5, weight: .medium))
                        .foregroundStyle(palette.inkSecondary)
                        .padding(.horizontal, s.pt(10))
                        .padding(.vertical, s.pt(5))
                        .background(
                            palette.bgSurfaceSoft,
                            in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                                .stroke(palette.borderHairline, lineWidth: 1)
                        )
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.horizontal, s.pt(18))
                .padding(.vertical, s.pt(13))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                palette.bgSurface,
                in: RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(11), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
        }
    }

    private func storageCard(
        mode: APIKeyStorageMode,
        systemImage: String,
        title: String,
        badgeText: String,
        subtitle: String,
        isSelected: Bool
    ) -> some View {
        Button {
            Task {
                await appState.switchAPIKeyStorageMode(to: mode)
            }
        } label: {
            VStack(alignment: .leading, spacing: s.pt(8)) {
                HStack(alignment: .center, spacing: s.pt(8)) {
                    Image(systemName: systemImage)
                        .font(s.icon(13.5, weight: .semibold))
                        .foregroundStyle(isSelected ? palette.accent : palette.inkSecondary)
                        .frame(width: s.pt(16), height: s.pt(16))

                    Text(title)
                        .font(s.font(14, weight: .semibold))
                        .foregroundStyle(isSelected ? palette.accent : palette.inkPrimary)

                    Spacer(minLength: s.pt(4))

                    Text(badgeText)
                        .font(s.font(11, weight: .semibold))
                        .foregroundStyle(isSelected ? palette.accent : palette.inkMuted)
                        .padding(.horizontal, s.pt(8))
                        .padding(.vertical, s.pt(3))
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
            .frame(maxWidth: .infinity, minHeight: s.pt(90), alignment: .topLeading)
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
        .disabled(appState.isSwitchingAPIKeyStorageMode)
        .pointingHandHover()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("apiKeyStorageCard_\(mode.rawValue)")
    }
}
