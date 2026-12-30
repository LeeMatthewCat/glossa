import SwiftUI
import ReadingCore

// @elyx .scratch/phase7-5.5-api-key-storage/phase7-5.5-api-key-storage.elyx#keychainGuideLight
// @elyx .scratch/phase7-5.5-api-key-storage/phase7-5.5-api-key-storage.elyx#keychainGuideDark

struct KeychainSyncGuideContentFramePreferenceKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

/// Custom SwiftUI vector illustration faithfully reproducing `.scratch/assets/macos-keychain-padlock.svg`
/// (anodized silver shackle + smooth satin warm-gold body with no ribs or keyhole) plus the Glossa badge.
struct MacOSKeychainPadlockGraphic: View {
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, size in
                let scaleX = size.width / 64.0
                let scaleY = size.height / 64.0
                context.scaleBy(x: scaleX, y: scaleY)

                // Shackle outer arch filled path matching macos-keychain-padlock.svg
                var shackle = Path()
                shackle.move(to: CGPoint(x: 18, y: 30))
                shackle.addLine(to: CGPoint(x: 18, y: 19.5))
                shackle.addCurve(
                    to: CGPoint(x: 32, y: 5),
                    control1: CGPoint(x: 18, y: 11.5),
                    control2: CGPoint(x: 24.3, y: 5)
                )
                shackle.addCurve(
                    to: CGPoint(x: 46, y: 19.5),
                    control1: CGPoint(x: 39.7, y: 5),
                    control2: CGPoint(x: 46, y: 11.5)
                )
                shackle.addLine(to: CGPoint(x: 46, y: 30))
                shackle.addLine(to: CGPoint(x: 40, y: 30))
                shackle.addLine(to: CGPoint(x: 40, y: 19.5))
                shackle.addCurve(
                    to: CGPoint(x: 32, y: 11),
                    control1: CGPoint(x: 40, y: 14.8),
                    control2: CGPoint(x: 36.4, y: 11)
                )
                shackle.addCurve(
                    to: CGPoint(x: 24, y: 19.5),
                    control1: CGPoint(x: 27.6, y: 11),
                    control2: CGPoint(x: 24, y: 14.8)
                )
                shackle.addLine(to: CGPoint(x: 24, y: 30))
                shackle.closeSubpath()

                context.fill(
                    shackle,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: Color(red: 0xEE / 255.0, green: 0xF0 / 255.0, blue: 0xF4 / 255.0), location: 0.0),
                            .init(color: Color(red: 0xC8 / 255.0, green: 0xCD / 255.0, blue: 0xD6 / 255.0), location: 0.48),
                            .init(color: Color(red: 0x9B / 255.0, green: 0xA2 / 255.0, blue: 0xAF / 255.0), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: 32, y: 5),
                        endPoint: CGPoint(x: 32, y: 30)
                    )
                )

                // Top specular arc on shackle
                var specular = Path()
                specular.move(to: CGPoint(x: 21, y: 19.5))
                specular.addCurve(
                    to: CGPoint(x: 32, y: 8),
                    control1: CGPoint(x: 21, y: 13.1),
                    control2: CGPoint(x: 25.9, y: 8)
                )
                specular.addCurve(
                    to: CGPoint(x: 43, y: 19.5),
                    control1: CGPoint(x: 38.1, y: 8),
                    control2: CGPoint(x: 43, y: 13.1)
                )
                context.stroke(
                    specular,
                    with: .color(Color.white.opacity(0.55)),
                    style: StrokeStyle(lineWidth: 1.4, lineCap: .round)
                )

                // Contact shadows where shackle enters padlock body
                let contactColor = Color(red: 0x7D / 255.0, green: 0x84 / 255.0, blue: 0x92 / 255.0).opacity(0.55)
                context.fill(Path(CGRect(x: 18, y: 25.5, width: 6, height: 2)), with: .color(contactColor))
                context.fill(Path(CGRect(x: 40, y: 25.5, width: 6, height: 2)), with: .color(contactColor))

                // Main satin warm-gold padlock body (no ribs, no keyhole)
                let bodyPath = Path(roundedRect: CGRect(x: 11, y: 26, width: 42, height: 32), cornerRadius: 8)
                context.fill(
                    bodyPath,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: Color(red: 0xFA / 255.0, green: 0xD8 / 255.0, blue: 0x78 / 255.0), location: 0.0),
                            .init(color: Color(red: 0xEC / 255.0, green: 0xB4 / 255.0, blue: 0x3C / 255.0), location: 0.52),
                            .init(color: Color(red: 0xD4 / 255.0, green: 0x95 / 255.0, blue: 0x1E / 255.0), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: 32, y: 26),
                        endPoint: CGPoint(x: 32, y: 58)
                    )
                )

                // Soft top inner rim highlight
                let rimPath = Path(roundedRect: CGRect(x: 12.5, y: 27.2, width: 39, height: 4.5), cornerRadius: 3.5)
                context.fill(
                    rimPath,
                    with: .color(Color(red: 0xFF / 255.0, green: 0xF3 / 255.0, blue: 0xC7 / 255.0).opacity(0.5))
                )

                // Subtle outer edge stroke for crisp contrast in Light & Dark
                let strokePath = Path(roundedRect: CGRect(x: 11.5, y: 26.5, width: 41, height: 31), cornerRadius: 7.5)
                context.stroke(
                    strokePath,
                    with: .color(Color(red: 0xB6 / 255.0, green: 0x7B / 255.0, blue: 0x13 / 255.0).opacity(0.55)),
                    lineWidth: 1.0
                )
            }
            .frame(width: s.pt(56), height: s.pt(56))

            // Glossa app badge overlapping bottom-right corner (keeps warm cream tile crisp on both Light & Dark)
            OnboardingFlatIconView(
                theme: .paper,
                size: s.pt(24),
                showSquircleTile: true
            )
            .shadow(color: Color.black.opacity(0.18), radius: s.pt(3), y: s.pt(1.5))
            .offset(x: s.pt(34), y: s.pt(34))
        }
        .frame(width: s.pt(60), height: s.pt(60), alignment: .topLeading)
    }
}

/// Full-window synchronized Keychain authorization guide overlay (ADR-0020).
/// - Clicking the dark scrim MUST NOT dismiss the guide so interacting with the OS dialog never closes it.
/// - Anchors near the bottom edge, horizontally centered across the entire Glossa window regardless of sidebar state.
/// - Adapts between Light (`#keychainGuideLight` for Paper/Light themes) and Dark (`#keychainGuideDark`).
struct KeychainSyncGuideOverlayView: View {
    let theme: AppTheme
    let palette: ThemePalette

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var style: KeychainSyncGuideStyle {
        KeychainSyncGuideStyle.resolve(for: theme)
    }

    private var isDarkStyle: Bool {
        style == .dark
    }

    // Note: `#keychainGuideDark` intentionally uses warm amber (`#D98C5F`) for the replica dialog
    // highlight ring to contrast against the dark macOS Keychain sheet chrome, while the bottom tip
    // card follows Glossa's semantic `palette` tokens across all three reading themes.
    private var accentColor: Color {
        isDarkStyle
            ? Color(red: 217 / 255.0, green: 140 / 255.0, blue: 95 / 255.0)
            : palette.accent
    }

    private var dialogBackground: Color {
        isDarkStyle
            ? Color(red: 36 / 255.0, green: 36 / 255.0, blue: 38 / 255.0)
            : Color(red: 243 / 255.0, green: 243 / 255.0, blue: 245 / 255.0)
    }

    private var titleTextColor: Color {
        isDarkStyle
            ? Color(red: 245 / 255.0, green: 245 / 255.0, blue: 247 / 255.0)
            : Color(red: 29 / 255.0, green: 29 / 255.0, blue: 31 / 255.0)
    }

    private var subtitleTextColor: Color {
        isDarkStyle
            ? Color(red: 209 / 255.0, green: 209 / 255.0, blue: 214 / 255.0)
            : Color(red: 58 / 255.0, green: 58 / 255.0, blue: 60 / 255.0)
    }

    private var inputFillColor: Color {
        isDarkStyle
            ? Color(red: 58 / 255.0, green: 58 / 255.0, blue: 60 / 255.0)
            : .white
    }

    private var inputBorderColor: Color {
        isDarkStyle
            ? Color(red: 84 / 255.0, green: 84 / 255.0, blue: 88 / 255.0)
            : Color(red: 199 / 255.0, green: 199 / 255.0, blue: 204 / 255.0)
    }

    private var inputPlaceholderColor: Color {
        isDarkStyle
            ? Color(red: 152 / 255.0, green: 152 / 255.0, blue: 157 / 255.0)
            : Color(red: 142 / 255.0, green: 142 / 255.0, blue: 147 / 255.0)
    }

    private var alwaysRingFillColor: Color {
        isDarkStyle
            ? Color(red: 59 / 255.0, green: 41 / 255.0, blue: 30 / 255.0)
            : palette.accentSoft
    }

    private var tipBackgroundColor: Color {
        palette.bgSurfaceSoft
    }

    private var tipBorderColor: Color {
        palette.borderStrong
    }

    private var tipTextColor: Color {
        palette.inkPrimary
    }

    var body: some View {
        ZStack {
            // Non-dismissible full-window dark scrim using Glossa theme token
            palette.modalBackdropOverlay
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .accessibilityIdentifier("keychainSyncGuideScrim")

            VStack(spacing: s.pt(10)) {
                replicaDialogCard
                bottomTipCard
            }
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: KeychainSyncGuideContentFramePreferenceKey.self,
                        value: proxy.frame(in: .global)
                    )
                }
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("keychainSyncGuideContent")
            .padding(.bottom, s.pt(32))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("keychainSyncGuideOverlay")
    }

    private var replicaDialogCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: s.pt(16)) {
                MacOSKeychainPadlockGraphic()

                VStack(alignment: .leading, spacing: s.pt(7)) {
                    Text("Glossa 想要使用儲存在您鑰匙圈中的機密資訊「API Key」。")
                        .font(s.font(13, weight: .semibold))
                        .foregroundStyle(titleTextColor)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("若要允許此動作，請輸入「登入」鑰匙圈密碼。")
                        .font(s.font(11.5))
                        .foregroundStyle(subtitleTextColor)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: s.pt(8)) {
                        Text("密碼：")
                            .font(s.font(12))
                            .foregroundStyle(titleTextColor)

                        HStack(spacing: 0) {
                            Text("輸入你的 Mac 電腦登入密碼")
                                .font(s.font(11))
                                .foregroundStyle(inputPlaceholderColor)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, s.pt(8))
                        .frame(width: s.pt(296), height: s.pt(24), alignment: .leading)
                        .background(
                            inputFillColor,
                            in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                                .stroke(inputBorderColor, lineWidth: 1)
                        )
                    }
                    .padding(.top, s.pt(4))
                }
            }
            .padding(.bottom, s.pt(16))

            HStack(alignment: .center) {
                HStack(spacing: s.pt(28)) {
                    // Circular help button
                    Text("?")
                        .font(s.font(11.5, weight: .medium))
                        .foregroundStyle(
                            isDarkStyle
                                ? Color(red: 229 / 255.0, green: 229 / 255.0, blue: 234 / 255.0)
                                : subtitleTextColor
                        )
                        .frame(width: s.pt(22), height: s.pt(22))
                        .background(
                            isDarkStyle
                                ? Color(red: 72 / 255.0, green: 72 / 255.0, blue: 74 / 255.0)
                                : .white,
                            in: Circle()
                        )
                        .overlay {
                            if !isDarkStyle {
                                Circle().stroke(inputBorderColor, lineWidth: 1)
                            }
                        }

                    // Highlighted "永遠允許" button with onboarding-style accent ring
                    Text("永遠允許")
                        .font(s.font(12, weight: .semibold))
                        .foregroundStyle(
                            isDarkStyle ? .white : titleTextColor
                        )
                        .padding(.horizontal, s.pt(14))
                        .frame(height: s.pt(24))
                        .background(
                            isDarkStyle
                                ? Color(red: 92 / 255.0, green: 92 / 255.0, blue: 96 / 255.0)
                                : .white,
                            in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                        )
                        .overlay {
                            if !isDarkStyle {
                                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                    .stroke(inputBorderColor, lineWidth: 1)
                            }
                        }
                        .padding(s.pt(3))
                        .background(
                            alwaysRingFillColor,
                            in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                                .stroke(accentColor, lineWidth: 2)
                        )
                }

                Spacer(minLength: s.pt(16))

                // Intentionally subdued "拒絕" and "允許" buttons (keep focus locked on "永遠允許")
                HStack(spacing: s.pt(8)) {
                    Text("拒絕")
                        .font(s.font(12, weight: .medium))
                        .foregroundStyle(
                            isDarkStyle
                                ? Color(red: 235 / 255.0, green: 235 / 255.0, blue: 245 / 255.0)
                                : titleTextColor
                        )
                        .padding(.horizontal, s.pt(14))
                        .frame(height: s.pt(24))
                        .background(
                            isDarkStyle
                                ? Color(red: 84 / 255.0, green: 84 / 255.0, blue: 88 / 255.0)
                                : .white,
                            in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                        )
                        .overlay {
                            if !isDarkStyle {
                                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                                    .stroke(inputBorderColor, lineWidth: 1)
                            }
                        }
                        .opacity(0.52)

                    Text("允許")
                        .font(s.font(12, weight: .medium))
                        .foregroundStyle(
                            isDarkStyle
                                ? Color(red: 235 / 255.0, green: 235 / 255.0, blue: 245 / 255.0)
                                : .white
                        )
                        .padding(.horizontal, s.pt(14))
                        .frame(height: s.pt(24))
                        .background(
                            isDarkStyle
                                ? Color(red: 84 / 255.0, green: 84 / 255.0, blue: 88 / 255.0)
                                : Color(red: 0, green: 122 / 255.0, blue: 1.0),
                            in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                        )
                        .opacity(0.52)
                }
            }
        }
        .padding(.top, s.pt(18))
        .padding(.horizontal, s.pt(20))
        .padding(.bottom, s.pt(16))
        .frame(width: s.pt(486), alignment: .leading)
        .background(
            dialogBackground,
            in: RoundedRectangle(cornerRadius: s.pt(14), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(14), style: .continuous)
                .stroke(accentColor, lineWidth: 2)
        )
        .shadow(
            color: accentColor.opacity(isDarkStyle ? 0.34 : 0.28),
            radius: s.pt(16),
            y: s.pt(4)
        )
        .shadow(
            color: Color.black.opacity(isDarkStyle ? 0.45 : 0.20),
            radius: s.pt(24),
            y: s.pt(10)
        )
    }

    private var bottomTipCard: some View {
        HStack(alignment: .top, spacing: s.pt(10)) {
            Image(systemName: "sparkles")
                .font(s.icon(13.5, weight: .semibold))
                .foregroundStyle(accentColor)
                .frame(width: s.pt(15), height: s.pt(15))
                .padding(.top, s.pt(2))

            Text("請在系統彈窗輸入你的 Mac 電腦登入密碼，並點最左邊亮起的「永遠允許」；完成授權後此提示會自動消失。")
                .font(s.font(12.5))
                .foregroundStyle(tipTextColor)
                .lineSpacing(s.pt(2.5))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, s.pt(12))
        .padding(.horizontal, s.pt(15))
        .frame(width: s.pt(486), alignment: .leading)
        .background(
            tipBackgroundColor,
            in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                .stroke(tipBorderColor, lineWidth: 1)
        )
        .shadow(
            color: Color.black.opacity(isDarkStyle ? 0.32 : 0.14),
            radius: s.pt(14),
            y: s.pt(6)
        )
    }
}
