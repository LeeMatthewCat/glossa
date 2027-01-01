import AppKit
import SwiftUI

// @elyx .scratch/phase7-6-onboarding-redesign/phase7-6-onboarding-flow.elyx#s18MainAppPersistentNotice

/// Phase 7-6 (#214): 主畫面左下角「Kokoro-82M 已就緒」小卡開啟的 312px 精簡朗讀聲線選擇浮層。
/// 互動規則：靜音選取＋右側獨立試聽喇叭鈕＋未下載聲線於該選項正下方顯示進度條與錯誤回饋。
struct KokoroVoicePickerPopoverView: View {
    @Bindable var appState: AppState
    let palette: ThemePalette

    @State private var hoveredVoiceId: String? = nil
    @State private var escapeMonitor: Any? = nil
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var visibleOptions: [KokoroQuickVoiceOption] {
        KokoroQuickVoiceOption.filtered(by: appState.kokoroVoicePickerFilter)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: s.pt(10)) {
            headerRow
            accentFilterControl
            voiceListSection
            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)
            doneButton
        }
        .padding(s.pt(14))
        .frame(width: s.pt(312))
        .background(
            palette.bgSurface,
            in: RoundedRectangle(cornerRadius: s.pt(14), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(14), style: .continuous)
                .stroke(palette.borderStrong, lineWidth: 1)
        )
        .shadow(
            color: Color.black.opacity(palette.colorScheme == .dark ? 0.36 : 0.12),
            radius: s.pt(16),
            y: s.pt(6)
        )
        .onAppear {
            escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                if event.keyCode == 53, !GlossaWindowModalPresenter.isAnyModalPresenting {
                    appState.dismissKokoroVoicePicker()
                    return nil
                }
                return event
            }
        }
        .onDisappear {
            if let escapeMonitor {
                NSEvent.removeMonitor(escapeMonitor)
                self.escapeMonitor = nil
            }
        }
    }

    private var headerRow: some View {
        HStack(alignment: .center) {
            Text("朗讀聲線")
                .font(s.font(14, weight: .bold))
                .foregroundStyle(palette.inkPrimary)
            Spacer(minLength: s.pt(8))
            SidebarNoticeCircleButton(
                symbolName: "xmark",
                symbolSize: 9.5,
                foreground: palette.inkSecondary,
                palette: palette,
                accessibilityLabel: "關閉"
            ) {
                appState.dismissKokoroVoicePicker()
            }
        }
    }

    private var accentFilterControl: some View {
        SlidingSegmentedControl(
            items: KokoroVoiceAccentFilter.allCases,
            selection: appState.kokoroVoicePickerFilter,
            palette: palette,
            trackBackground: palette.bgHover,
            equalWidth: true,
            trackCornerRadius: 8,
            thumbCornerRadius: 6,
            itemSpacing: 2,
            trackPadding: 2,
            tone: { _ in .neutralPrimary },
            onSelect: { filter in
                appState.selectKokoroVoicePickerFilter(filter)
            }
        ) { filter, isSelected, ink in
            Text(filter.title)
                .font(s.font(11.5, weight: isSelected ? .bold : .regular))
                .foregroundStyle(ink)
                .frame(height: s.pt(24))
        }
    }

    private var voiceListSection: some View {
        VStack(alignment: .leading, spacing: s.pt(2)) {
            ForEach(visibleOptions) { option in
                voiceRow(option)
            }
        }
    }

    private func voiceRow(_ option: KokoroQuickVoiceOption) -> some View {
        let isSelected = appState.kokoroVoicePickerSelectedVoiceId == option.id
        let isHovered = hoveredVoiceId == option.id
        let isDownloading = appState.kokoroVoicePickerDownloadingVoiceId == option.id
        let isPreviewingThis = appState.kokoroVoicePickerPreviewingVoiceId == option.id
        let isFailed = appState.kokoroVoicePickerFailedVoiceId == option.id

        return VStack(alignment: .leading, spacing: s.pt(4)) {
            HStack(spacing: 0) {
                Button {
                    appState.selectKokoroVoicePickerOption(option.id)
                } label: {
                    HStack(spacing: s.pt(8)) {
                        Text(option.displayName)
                            .font(s.font(13, weight: .bold))
                            .foregroundStyle(isSelected ? palette.accent : palette.inkPrimary)
                            .lineLimit(1)

                        Text(option.subtitle)
                            .font(s.font(11.5))
                            .foregroundStyle(isSelected ? palette.inkSecondary : palette.inkMuted)
                            .lineLimit(1)

                        Spacer(minLength: s.pt(6))

                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(s.icon(11.5, weight: .bold))
                                .foregroundStyle(palette.accent)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: s.pt(38), alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover { hovering in
                    hoveredVoiceId = hovering ? option.id : (hoveredVoiceId == option.id ? nil : hoveredVoiceId)
                }

                Button {
                    appState.previewKokoroVoicePickerOption(option.id)
                } label: {
                    Image(systemName: isPreviewingThis ? "speaker.wave.2.fill" : "speaker.wave.2")
                        .font(s.icon(11.5, weight: .medium))
                        .foregroundStyle((isSelected || isPreviewingThis) ? palette.accent : palette.inkSecondary)
                        .frame(width: s.pt(28), height: s.pt(24))
                        .background(
                            isSelected ? palette.bgSurface : (isPreviewingThis ? palette.accentSoft : palette.bgHover),
                            in: RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: s.pt(6), style: .continuous))
                }
                .buttonStyle(.plain)
                .pointingHandHover()
                .padding(.leading, s.pt(8))
                .accessibilityLabel("試聽 \(option.displayName)")
            }
            .padding(.leading, s.pt(10))
            .padding(.trailing, s.pt(8))
            .background(
                isSelected ? palette.accentSoft : (isHovered ? palette.bgHover.opacity(0.6) : Color.clear),
                in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
            )

            if isDownloading {
                CapsuleProgressBar(
                    fraction: max(0.05, SpeechDownloadProgressHelper.clampedFraction(appState.kokoroVoicePickerDownloadProgress)),
                    fill: palette.accent,
                    palette: palette
                )
                .padding(.horizontal, s.pt(10))
                .padding(.bottom, s.pt(4))
                .transition(.opacity)
            }

            if isFailed, let errorMessage = appState.kokoroVoicePickerErrorMessage, !errorMessage.isEmpty {
                HStack(alignment: .top, spacing: s.pt(5)) {
                    Image(systemName: "exclamationmark.circle")
                        .font(s.icon(11, weight: .medium))
                        .foregroundStyle(palette.hlUnknownDot)
                        .padding(.top, s.pt(1))
                    Text(errorMessage)
                        .font(s.font(11))
                        .foregroundStyle(palette.hlUnknownInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, s.pt(10))
                .padding(.bottom, s.pt(4))
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.16), value: isDownloading)
        .animation(.easeOut(duration: 0.16), value: isFailed)
    }

    private var doneButton: some View {
        Button {
            appState.confirmKokoroVoicePicker()
        } label: {
            Text("完成")
                .font(s.font(12.5, weight: .bold))
                .foregroundStyle(palette.accentInk)
                .frame(maxWidth: .infinity)
                .frame(height: s.pt(32))
                .background(
                    palette.accent,
                    in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                )
                .contentShape(RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }
}
