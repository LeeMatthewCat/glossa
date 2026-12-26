import SwiftUI

// @elyx .scratch/phase7-1-about-and-update/about-and-update-complete-flow.elyx#phase71UpdatePromoCard

/// Phase 7-1 專屬「發現新版本」平面書本橫幅插畫（124×86），自通用 Notices 元件庫抽離至 Updates 模組。
struct UpdateFlatBookBannerGraphic: View {
    static let promoVisualId = "glossa.app.update.book"

    let palette: ThemePalette
    @Environment(\.interfaceScale) private var uiScale

    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                .fill(palette.accent)
                .frame(width: s.pt(124), height: s.pt(86))

            // Left Page (55×74 at x:6, y:6)
            ZStack(alignment: .topLeading) {
                UnevenRoundedRectangle(
                    topLeadingRadius: s.pt(5),
                    bottomLeadingRadius: s.pt(5),
                    bottomTrailingRadius: s.pt(2),
                    topTrailingRadius: s.pt(2)
                )
                .fill(palette.bgCanvas)
                .frame(width: s.pt(55), height: s.pt(74))

                Text("Aa")
                    .font(s.font(24, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .offset(x: s.pt(10), y: s.pt(11))

                Capsule()
                    .fill(palette.borderStrong)
                    .frame(width: s.pt(32), height: s.pt(3))
                    .offset(x: s.pt(11), y: s.pt(45))

                Capsule()
                    .fill(palette.borderStrong)
                    .frame(width: s.pt(22), height: s.pt(3))
                    .offset(x: s.pt(11), y: s.pt(53))
            }
            .offset(x: s.pt(6), y: s.pt(6))

            // Spine (2×74 at x:61, y:6)
            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: s.pt(2), height: s.pt(74))
                .offset(x: s.pt(61), y: s.pt(6))

            // Right Page (55×74 at x:63, y:6)
            ZStack(alignment: .topLeading) {
                UnevenRoundedRectangle(
                    topLeadingRadius: s.pt(2),
                    bottomLeadingRadius: s.pt(2),
                    bottomTrailingRadius: s.pt(5),
                    topTrailingRadius: s.pt(5)
                )
                .fill(palette.bgCanvas)
                .frame(width: s.pt(55), height: s.pt(74))

                Capsule()
                    .fill(palette.hlUnknownDot)
                    .frame(width: s.pt(28), height: s.pt(7))
                    .offset(x: s.pt(16), y: s.pt(13))

                Capsule()
                    .fill(palette.borderStrong)
                    .frame(width: s.pt(35), height: s.pt(3))
                    .offset(x: s.pt(10), y: s.pt(25))

                Capsule()
                    .fill(palette.hlLearningDot)
                    .frame(width: s.pt(28), height: s.pt(7))
                    .offset(x: s.pt(12), y: s.pt(33))

                Capsule()
                    .fill(palette.borderStrong)
                    .frame(width: s.pt(35), height: s.pt(3))
                    .offset(x: s.pt(10), y: s.pt(45))

                Capsule()
                    .fill(palette.hlMasteredDot)
                    .frame(width: s.pt(26), height: s.pt(7))
                    .offset(x: s.pt(10), y: s.pt(53))
            }
            .offset(x: s.pt(63), y: s.pt(6))
        }
        .frame(width: s.pt(124), height: s.pt(86))
        .accessibilityHidden(true)
    }
}
