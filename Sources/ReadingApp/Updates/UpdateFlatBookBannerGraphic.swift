import SwiftUI

// @elyx .scratch/phase7-1-about-and-update/about-and-update-complete-flow.elyx#phase71UpdatePromoCard

/// Phase 7-1 專屬「發現新版本」平面書本橫幅插畫（124×86），自通用 Notices 元件庫抽離至 Updates 模組。
struct UpdateFlatBookBannerGraphic: View {
    static let promoVisualId = "glossa.app.update.book"

    let palette: ThemePalette

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(palette.accent)
                .frame(width: 124, height: 86)

            // Left Page (55×74 at x:6, y:6)
            ZStack(alignment: .topLeading) {
                UnevenRoundedRectangle(
                    topLeadingRadius: 5,
                    bottomLeadingRadius: 5,
                    bottomTrailingRadius: 2,
                    topTrailingRadius: 2
                )
                .fill(palette.bgCanvas)
                .frame(width: 55, height: 74)

                Text("Aa")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .offset(x: 10, y: 11)

                Capsule()
                    .fill(palette.borderStrong)
                    .frame(width: 32, height: 3)
                    .offset(x: 11, y: 45)

                Capsule()
                    .fill(palette.borderStrong)
                    .frame(width: 22, height: 3)
                    .offset(x: 11, y: 53)
            }
            .offset(x: 6, y: 6)

            // Spine (2×74 at x:61, y:6)
            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: 2, height: 74)
                .offset(x: 61, y: 6)

            // Right Page (55×74 at x:63, y:6)
            ZStack(alignment: .topLeading) {
                UnevenRoundedRectangle(
                    topLeadingRadius: 2,
                    bottomLeadingRadius: 2,
                    bottomTrailingRadius: 5,
                    topTrailingRadius: 5
                )
                .fill(palette.bgCanvas)
                .frame(width: 55, height: 74)

                Capsule()
                    .fill(palette.hlUnknownDot)
                    .frame(width: 28, height: 7)
                    .offset(x: 16, y: 13)

                Capsule()
                    .fill(palette.borderStrong)
                    .frame(width: 35, height: 3)
                    .offset(x: 10, y: 25)

                Capsule()
                    .fill(palette.hlLearningDot)
                    .frame(width: 28, height: 7)
                    .offset(x: 12, y: 33)

                Capsule()
                    .fill(palette.borderStrong)
                    .frame(width: 35, height: 3)
                    .offset(x: 10, y: 45)

                Capsule()
                    .fill(palette.hlMasteredDot)
                    .frame(width: 26, height: 7)
                    .offset(x: 10, y: 53)
            }
            .offset(x: 63, y: 6)
        }
        .frame(width: 124, height: 86)
        .accessibilityHidden(true)
    }
}
