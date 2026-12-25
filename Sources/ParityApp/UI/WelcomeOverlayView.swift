import ParityCore
import SwiftUI

/// Cupertino Pro-Video Darkroom welcome stage — calm calibrated neutral surface,
/// unified optical split-drop bay (Reference A | Build B), single Apple Blue primary CTA,
/// and zero AI-slop dot grids, marketing pills, or boxed bento cards.
struct WelcomeOverlayView: View {
    @Bindable var viewModel: ParityViewModel
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var modeSwitchNS
    @State private var hoverA = false
    @State private var hoverB = false

    var body: some View {
        let isEng = viewModel.isEngineerMode
        ZStack {
            ParityTheme.canvasBG

            VStack(spacing: 24) {
                VStack(spacing: 14) {
                    ParityBrandMark(size: 56, aligned: true, showReticle: false)

                    VStack(spacing: 6) {
                        Text(isEng ? "Compare Reference to Build" : "Compare Two Designs or Images")
                            .font(.system(size: 23, weight: .semibold))
                            .tracking(-0.45)
                            .foregroundStyle(ParityTheme.textPrimary)

                        Text(isEng
                             ? "Drop a Figma link, screenshot, HTML file, or iOS Simulator window onto either side."
                             : "Drop screenshots, photos, videos, or web pages onto either side to spot every difference.")
                            .font(.system(size: 13))
                            .foregroundStyle(ParityTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 440)
                    }
                }

                // Unified Optical Split-Drop Stage (one architectural surface divided by a single 0.5pt hairline)
                HStack(spacing: 0) {
                    splitDropHalf(
                        slot: .reference,
                        defaultTab: 2,
                        label: isEng ? "Reference A" : "Original A",
                        title: isEng ? "Choose Design…" : "Choose Original…",
                        subtitle: isEng ? "Figma frame, PNG, HTML, or MP4" : "Image, photo, screenshot, webpage, or video",
                        shortcut: "⌘O",
                        pasteShortcut: "⌘V",
                        accent: ParityTheme.refAccent,
                        isHovered: $hoverA
                    )

                    Rectangle()
                        .fill(ParityTheme.hairline)
                        .frame(width: 0.5)

                    splitDropHalf(
                        slot: .build,
                        defaultTab: isEng ? 0 : 2,
                        label: isEng ? "Build B" : "Updated B",
                        title: isEng ? "Connect Build…" : "Choose Updated…",
                        subtitle: isEng ? "Live window, iOS Simulator, or URL" : "Image, photo, screenshot, webpage, or video",
                        shortcut: "⇧⌘O",
                        pasteShortcut: "⇧⌘V",
                        accent: ParityTheme.buildAccent,
                        isHovered: $hoverB
                    )
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 580)
                .background {
                    ZStack {
                        ParityMaterialBackdrop(material: .sidebar, blendingMode: .withinWindow)
                        ParityTheme.panelBG
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(ParityTheme.strongHairline, lineWidth: 0.6)
                )
                .shadow(
                    color: .black.opacity(colorScheme == .light ? 0.08 : 0.36),
                    radius: 18,
                    y: 6
                )

                // Single unmistakable Apple Blue primary CTA + quiet secondary document button
                HStack(spacing: 10) {
                    Button {
                        viewModel.loadDemoPair()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 9.5, weight: .bold))
                            Text("Open Interactive Demo")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(ParityTheme.primaryActionInk)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 9.5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(ParityTheme.primaryActionFill)
                                .shadow(color: .black.opacity(colorScheme == .light ? 0.14 : 0.36), radius: 4, y: 1.5)
                        )
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .primary, cornerRadius: 8))

                    Button {
                        viewModel.openSessionWithPanel()
                    } label: {
                        Text(isEng ? "Open Session…" : "Open Saved…")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ParityTheme.textPrimary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9.5)
                            .background(ParityTheme.subtleFill)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(ParityTheme.hairline, lineWidth: 0.6)
                            )
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 8))
                }

                // Calm Workspace Experience Switcher (Visual vs Engineer · ⌥⌘E)
                HStack(spacing: 10) {
                    HStack(spacing: 2) {
                        ForEach(WorkspaceMode.allCases) { wm in
                            let active = viewModel.workspaceMode == wm
                            Button {
                                withAnimation(ParityMotion.tab) {
                                    viewModel.setWorkspaceMode(wm, persist: true)
                                }
                            } label: {
                                HStack(spacing: 4.5) {
                                    Image(systemName: wm == .visual ? "eye" : "chevron.left.forwardslash.chevron.right")
                                        .font(.system(size: 9.5, weight: active ? .semibold : .regular))
                                    Text(wm.title)
                                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                                }
                                .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4.5)
                                .background {
                                    if active {
                                        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                            .fill(ParityTheme.activePillBG)
                                            .shadow(color: colorScheme == .light ? .black.opacity(0.08) : .clear, radius: 1.5, y: 1)
                                            .matchedGeometryEffect(id: "welcomeWorkspaceMode", in: modeSwitchNS)
                                    }
                                }
                            }
                            .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 5.5, active: active))
                        }
                    }
                    .padding(2)
                    .background(ParityTheme.subtleFill)
                    .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7.5).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))

                    Text(viewModel.workspaceMode.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(ParityTheme.textTertiary)
                }
                .animation(ParityMotion.tab, value: viewModel.workspaceMode)

                // Recent .parity sessions strip (only when present)
                if !viewModel.recentSessionPaths.isEmpty {
                    HStack(spacing: 8) {
                        Text("Recent:")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(ParityTheme.textTertiary)
                        ForEach(viewModel.recentSessionPaths.prefix(3), id: \.self) { path in
                            let url = URL(fileURLWithPath: path)
                            Button {
                                viewModel.openSession(from: url)
                            } label: {
                                Text(url.lastPathComponent)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(ParityTheme.textSecondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                            }
                            .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 5, scaleAmount: 0.96, allowOuterRecoil: false))
                        }
                    }
                }
            }
            .padding(32)
        }
        .contentShape(Rectangle())
    }

    private func splitDropHalf(
        slot: SourceSlot,
        defaultTab: Int,
        label: String,
        title: String,
        subtitle: String,
        shortcut: String,
        pasteShortcut: String,
        accent: Color,
        isHovered: Binding<Bool>
    ) -> some View {
        let hovered = isHovered.wrappedValue
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(accent)
                    .frame(width: 7, height: 7)
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(slot == .reference ? ParityTheme.refAccentText : accent)
                Spacer()
                Text(shortcut)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(ParityTheme.textTertiary)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(ParityTheme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ParityTheme.textSecondary)
                    .lineLimit(1)
            }

            HStack(spacing: 8) {
                Button {
                    viewModel.pasteFromClipboard(to: slot)
                } label: {
                    Text("Paste \(pasteShortcut)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(ParityTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(ParityTheme.subtleFill)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 5, accent: accent, scaleAmount: 0.95, allowOuterRecoil: false))
                Spacer()
            }
            .padding(.top, 2)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hovered ? accent.opacity(colorScheme == .light ? 0.06 : 0.09) : Color.clear)
        .contentShape(Rectangle())
        .animation(ParityMotion.hover, value: hovered)
        .onHover { isHovered.wrappedValue = $0 }
        .onTapGesture {
            ParityHaptics.tap()
            viewModel.openPicker(for: slot, tab: defaultTab)
        }
    }
}
