import ParityCore
import SwiftUI

/// Precision optical studio landing stage — restrained calibration micro-grid,
/// interactive Reference A ⇄ Build B drop bays with matching picker tabs, and zero AI-slop clutter.
struct WelcomeOverlayView: View {
    @Bindable var viewModel: ParityViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var hoverBayA = false
    @State private var hoverBayB = false
    @State private var tappedBay: SourceSlot? = nil

    var body: some View {
        ZStack {
            studioOpticalBackdrop

            VStack(spacing: 24) {
                VStack(spacing: 13) {
                    ParityBrandMark(size: 54, aligned: true, showReticle: true)

                    VStack(spacing: 6) {
                        HStack(spacing: 8) {
                            Text("Parity")
                                .font(.system(size: 27, weight: .semibold))
                                .tracking(-0.5)
                                .foregroundStyle(ParityTheme.textPrimary)

                            Text("120Hz · CIE Lab")
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(ParityTheme.textSecondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(ParityTheme.elevatedBG)
                                .clipShape(Capsule())
                                .overlay(Capsule().strokeBorder(ParityTheme.strongHairline, lineWidth: 0.5))
                        }

                        Text("Spot 1px visual drift & spring lag. Export AI-ready fixes.")
                            .font(.system(size: 13))
                            .foregroundStyle(ParityTheme.textSecondary)
                    }
                }

                // Equal-height interactive Reference A ⇄ Build B Drop Bays
                HStack(spacing: 12) {
                    dropBayCard(
                        slot: .reference,
                        defaultTab: 2, // Opens straight to File tab!
                        badge: "A",
                        title: "Reference Design",
                        subtitle: "Figma URL, PNG, HTML, or MP4/GIF",
                        symbol: "photo.on.rectangle.angled",
                        accent: ParityTheme.refAccent,
                        primaryLabel: "Choose File (⌘O)",
                        pasteShortcut: "⌘V",
                        isHovered: $hoverBayA
                    )

                    ZStack {
                        Circle()
                            .fill(ParityTheme.elevatedBG)
                            .frame(width: 28, height: 28)
                            .overlay(Circle().strokeBorder(ParityTheme.strongHairline, lineWidth: 0.6))
                        Text("VS")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(ParityTheme.textSecondary)
                    }

                    dropBayCard(
                        slot: .build,
                        defaultTab: 0, // Opens straight to Live Window tab!
                        badge: "B",
                        title: "Live Build",
                        subtitle: "Simulator, localhost, or app window",
                        symbol: "macwindow.badge.plus",
                        accent: ParityTheme.buildAccent,
                        primaryLabel: "Connect Window (⇧⌘O)",
                        pasteShortcut: "⇧⌘V",
                        isHovered: $hoverBayB
                    )
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 604)

                // Primary hero actions
                HStack(spacing: 10) {
                    Button {
                        viewModel.loadDemoPair()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 9.5, weight: .bold))
                            Text("Launch Interactive Demo")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .foregroundStyle(ParityTheme.primaryActionInk)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(ParityTheme.primaryActionFill)
                                .shadow(color: .black.opacity(colorScheme == .light ? 0.12 : 0.32), radius: 8, y: 2)
                        )
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .primary, cornerRadius: 8))

                    Button {
                        viewModel.showGuide = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "book.pages")
                                .font(.system(size: 11))
                            Text("Playbook")
                                .font(.system(size: 12, weight: .medium))
                            Text("⌘/")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(ParityTheme.textSecondary)
                        }
                        .foregroundStyle(ParityTheme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(ParityTheme.elevatedBG)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(ParityTheme.strongHairline, lineWidth: 0.6)
                        )
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 8))

                    Button {
                        viewModel.openSessionWithPanel()
                    } label: {
                        Text("Open Session…")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ParityTheme.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 8, scaleAmount: 0.968))
                }

                Text("Drag & drop PNG, HTML, URL, or MP4 onto left (A) or right (B) half anytime")
                    .font(.system(size: 11))
                    .foregroundStyle(ParityTheme.textTertiary)

                // Recent .parity sessions quick strip (shown only when user has saved sessions)
                if !viewModel.recentSessionPaths.isEmpty {
                    HStack(spacing: 6) {
                        Text("Recent:")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(ParityTheme.textTertiary)
                        ForEach(viewModel.recentSessionPaths.prefix(3), id: \.self) { path in
                            let url = URL(fileURLWithPath: path)
                            Button {
                                viewModel.openSession(from: url)
                            } label: {
                                Text(url.lastPathComponent)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(ParityTheme.textSecondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(ParityTheme.subtleFill)
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }
                            .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 5, scaleAmount: 0.95))
                        }
                    }
                }
            }
            .padding(32)
        }
        .contentShape(Rectangle())
    }

    private var studioOpticalBackdrop: some View {
        // Pure precision architectural calibration micro-dot matrix (zero fuzzy radial AI blobs)
        Canvas { ctx, size in
            let step: CGFloat = 28
            let dotColor = colorScheme == .light
                ? Color.black.opacity(0.055)
                : Color.white.opacity(0.05)
            let cx = size.width * 0.5
            let cy = size.height * 0.5
            let maxR = hypot(cx, cy)

            var y: CGFloat = step * 0.5
            while y < size.height {
                var x: CGFloat = step * 0.5
                while x < size.width {
                    let dist = hypot(x - cx, y - cy) / max(1, maxR)
                    let fade = max(0, 1.0 - dist * 1.15)
                    if fade > 0.05 {
                        let rect = CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5)
                        ctx.fill(Path(ellipseIn: rect), with: .color(dotColor.opacity(fade)))
                    }
                    x += step
                }
                y += step
            }
        }
        .allowsHitTesting(false)
    }

    private func dropBayCard(
        slot: SourceSlot,
        defaultTab: Int,
        badge: String,
        title: String,
        subtitle: String,
        symbol: String,
        accent: Color,
        primaryLabel: String,
        pasteShortcut: String,
        isHovered: Binding<Bool>
    ) -> some View {
        let hovered = isHovered.wrappedValue
        let isTapped = tappedBay == slot
        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Text(badge)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(accent)
                    .frame(width: 20, height: 20)
                    .background(accent.opacity(colorScheme == .light ? 0.12 : 0.16))
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ParityTheme.textPrimary)

                Spacer()

                Image(systemName: symbol)
                    .font(.system(size: 12.5))
                    .foregroundStyle(hovered ? accent : ParityTheme.textTertiary)
            }

            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(ParityTheme.textSecondary)
                .lineLimit(1)

            HStack(spacing: 6) {
                Button {
                    viewModel.openPicker(for: slot, tab: defaultTab)
                } label: {
                    Text(primaryLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ParityTheme.textPrimary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(ParityTheme.hoverBG)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                }
                .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 6, accent: accent, scaleAmount: 0.955))

                Button {
                    viewModel.pasteFromClipboard(to: slot)
                } label: {
                    Text("Paste \(pasteShortcut)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(ParityTheme.textSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                }
                .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 6, accent: accent, scaleAmount: 0.955))
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(ParityTheme.elevatedBG)
                .shadow(
                    color: .black.opacity(colorScheme == .light ? (hovered ? 0.10 : 0.05) : (hovered ? 0.42 : 0.26)),
                    radius: hovered ? 14 : 8,
                    y: hovered ? 5 : 2
                )
        )
        .overlay(alignment: .top) {
            Capsule()
                .fill(accent.opacity(isTapped ? 1.0 : (hovered ? 0.85 : 0.42)))
                .frame(width: hovered ? 68 : 48, height: 2)
                .padding(.top, 1)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    isTapped ? accent.opacity(0.85) : (hovered ? accent.opacity(0.50) : ParityTheme.strongHairline),
                    lineWidth: isTapped ? 1.25 : (hovered ? 1.0 : 0.6)
                )
        )
        .scaleEffect(isTapped && !ParityMotion.reduceMotion ? 0.986 : 1.0)
        .offset(y: isTapped && !ParityMotion.reduceMotion ? 1.0 : (hovered && !ParityMotion.reduceMotion ? -1.5 : 0))
        .animation(ParityMotion.press, value: isTapped)
        .animation(ParityMotion.hover, value: hovered)
        .onHover { isHovered.wrappedValue = $0 }
        .onTapGesture {
            ParityHaptics.tap()
            tappedBay = slot
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(120))
                if tappedBay == slot { tappedBay = nil }
            }
            viewModel.openPicker(for: slot, tab: defaultTab)
        }
    }
}
