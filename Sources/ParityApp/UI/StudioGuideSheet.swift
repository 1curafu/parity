import AppKit
import ParityCore
import SwiftUI

/// Interactive in-app Parity Playbook:
/// 1. Interactive Tour — 4 hands-on mini studio stages (draggable Split curtain, Heatmap/Auto-Scan toggle,
///    8× Pixel Loupe + Caliper, live 120Hz Spring Lag simulator) with 1-click "Try in Studio →" triggers.
/// 2. ΔE Optical Lab — live CIE76 Lab drift simulator backed by real ColorMath.deltaE, visual token/shift diagrams,
///    and copyable CLI presets.
/// 3. Command Deck — searchable, filterable keyboard shortcuts & trackpad gesture reference.
struct StudioGuideSheet: View {
    @Bindable var viewModel: ParityViewModel
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var guideTabNS

    @State private var selectedTab: GuideTab
    @State private var searchQuery: String = ""
    @State private var selectedCategory: ShortcutCategory = .all
    @State private var cliPreset: CLIPreset = .ciGate
    @State private var copiedCLI = false

    enum GuideTab: String, CaseIterable, Identifiable {
        case tour = "Interactive Tour"
        case opticalLab = "ΔE Optical Lab"
        case commandDeck = "Command Deck"
        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .tour: "sparkles.rectangle.stack"
            case .opticalLab: "eyedropper.halffull"
            case .commandDeck: "command"
            }
        }
    }

    enum ShortcutCategory: String, CaseIterable, Identifiable {
        case all = "All"
        case compare = "Compare"
        case inspect = "Inspect"
        case motion = "Motion"
        case files = "Files & Export"
        var id: String { rawValue }
    }

    enum CLIPreset: String, CaseIterable, Identifiable {
        case ciGate = "CI Gate"
        case batch = "Batch"
        case json = "JSON"
        case demo = "Demo"
        var id: String { rawValue }

        var command: String {
            switch self {
            case .ciGate:
                return "parity diff reference.png build.png --auto-align --auto-detect --tokens tailwind --fail-under 98.5 --out ./qa-report"
            case .batch:
                return "parity batch ./baselines ./current --auto-align --tokens tailwind --fail-under 99 --format junit --out ./qa-batch"
            case .json:
                return "parity diff reference.png build.png --auto-detect --threshold 2.5 --json"
            case .demo:
                return "parity demo --tokens tailwind --out ./parity-demo-report"
            }
        }
    }

    init(viewModel: ParityViewModel, initialTab: GuideTab = .tour) {
        self.viewModel = viewModel
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Rectangle().fill(ParityTheme.hairline).frame(height: 0.5)

            ScrollView {
                Group {
                    switch selectedTab {
                    case .tour:
                        interactiveTourContent
                    case .opticalLab:
                        opticalLabContent
                    case .commandDeck:
                        commandDeckContent
                    }
                }
                .padding(18)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ParityTheme.panelBG)

            Rectangle().fill(ParityTheme.hairline).frame(height: 0.5)

            footerBar
        }
        .frame(width: 760, height: 600)
    }

    // MARK: - Header & Footer

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 9) {
                ParityBrandMark(size: 26, aligned: true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Parity Playbook")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(ParityTheme.textPrimary)
                    Text("Interactive Studio Guide")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(ParityTheme.textSecondary)
                }
            }

            Spacer()

            HStack(spacing: 2) {
                ForEach(GuideTab.allCases) { tab in
                    let active = selectedTab == tab
                    Button {
                        withAnimation(ParityMotion.tab) {
                            selectedTab = tab
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: tab.symbol)
                                .font(.system(size: 10, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                            Text(tab.rawValue)
                                .font(.system(size: 11.5, weight: active ? .medium : .regular))
                                .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background {
                            if active {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(ParityTheme.activePillBG)
                                    .shadow(color: colorScheme == .light ? .black.opacity(0.08) : .clear, radius: 1.5, y: 1)
                                    .matchedGeometryEffect(id: "guideTabPill", in: guideTabNS)
                            }
                        }
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 6, active: active))
                }
            }
            .padding(2)
            .background(ParityTheme.subtleFill)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
            .animation(ParityMotion.tab, value: selectedTab)

            Spacer()

            Button {
                viewModel.showGuide = false
            } label: {
                Text("Done")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ParityTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
            }
            .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 6, scaleAmount: 0.95))
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(ParityTheme.chromeBG)
    }

    private var footerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(ParityTheme.refAccent)
                    .frame(width: 5.5, height: 5.5)
                Text("Drop PNG, HTML, or MP4 onto left (A) or right (B) half · Press ⌘/ anytime")
                    .font(.system(size: 11))
                    .foregroundStyle(ParityTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                viewModel.installCLI()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "terminal")
                        .font(.system(size: 10.5))
                    Text("Install CLI")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(ParityTheme.textPrimary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(ParityTheme.hoverBG)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
            }
            .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 6))
            .help("Symlink bundled 'parity' CLI + MCP server onto your PATH")

            Button {
                viewModel.showGuide = false
                viewModel.loadDemoPair()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 8.5, weight: .bold))
                    Text(viewModel.hasAnySource ? "Reload Demo" : "Launch 120Hz Demo")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(ParityTheme.primaryActionInk)
                .padding(.horizontal, 13)
                .padding(.vertical, 6)
                .background(ParityTheme.primaryActionFill)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(ParityTactileButtonStyle(kind: .primary, cornerRadius: 6))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(ParityTheme.chromeBG)
    }

    // MARK: - Tab 1: Interactive Tour (4 Live Hands-On Mini Stages)

    private var interactiveTourContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("Try each interactive preview directly inside the cards below — or click Launch to jump straight into that tool in the studio.")
                    .font(.system(size: 12))
                    .foregroundStyle(ParityTheme.textSecondary)
                Spacer()
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 12),
                    GridItem(.flexible(), spacing: 12)
                ],
                spacing: 12
            ) {
                tourCard(
                    step: "01",
                    title: "Split Curtain & Auto-Align",
                    subtitle: "Drag the A ↔ B curtain above to expose a +6, +4px button shift and color drift.",
                    accent: ParityTheme.refAccent,
                    actionTitle: "Try Split",
                    shortcut: "1"
                ) {
                    viewModel.launchGuidedFeature(.splitCurtain)
                } preview: {
                    MiniSplitCurtainDemo()
                }

                tourCard(
                    step: "02",
                    title: "CIE Lab Heatmap & Auto-Scan",
                    subtitle: "Switch layers above to see how Auto-Scan isolates clusters and extracts exact tokens.",
                    accent: ParityTheme.statusBad,
                    actionTitle: "Run Auto-Scan",
                    shortcut: "⇧⌘A"
                ) {
                    viewModel.launchGuidedFeature(.autoScan)
                } preview: {
                    MiniHeatmapAutoScanDemo()
                }

                tourCard(
                    step: "03",
                    title: "8× Pixel Loupe & Caliper",
                    subtitle: "Tap pixels above to inspect exact sRGB #HEX, ΔE, and axis-locked spacing calipers.",
                    accent: ParityTheme.statusGood,
                    actionTitle: "Enable Loupe",
                    shortcut: "Z"
                ) {
                    viewModel.launchGuidedFeature(.pixelLoupe)
                } preview: {
                    MiniLoupeCaliperDemo()
                }

                tourCard(
                    step: "04",
                    title: "120Hz Spring & Peak Sync",
                    subtitle: "Toggle Sync above to lock a 3-frame delayed spring and watch divergence drop.",
                    accent: ParityTheme.buildAccent,
                    actionTitle: "Jump to Peak",
                    shortcut: "Space"
                ) {
                    viewModel.launchGuidedFeature(.motionPeak)
                } preview: {
                    MiniSpringMotionDemo()
                }
            }
        }
    }

    private func tourCard<Preview: View>(
        step: String,
        title: String,
        subtitle: String,
        accent: Color,
        actionTitle: String,
        shortcut: String,
        action: @escaping () -> Void,
        @ViewBuilder preview: () -> Preview
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Text(step)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 2)
                    .background(accent.opacity(colorScheme == .light ? 0.12 : 0.16))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(ParityTheme.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 4)
            }

            preview()
                .frame(height: 98)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(ParityTheme.hairline, lineWidth: 0.6)
                )

            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(ParityTheme.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                KeyCapBadge(label: shortcut)
                Spacer()
                Button(action: action) {
                    HStack(spacing: 4) {
                        Text(actionTitle)
                            .font(.system(size: 11, weight: .medium))
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(ParityTheme.textPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(ParityTheme.hoverBG)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(ParityTheme.hairline, lineWidth: 0.5)
                    )
                }
                .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 5, accent: accent, scaleAmount: 0.95))
            }
        }
        .padding(11)
        .background(ParityTheme.elevatedBG)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(ParityTheme.hairline, lineWidth: 0.6)
        )
    }

    // MARK: - Tab 2: ΔE Optical Lab (Live CIE Lab Simulator + Visual Proofs + CLI)

    private var opticalLabContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            DeltaEOpticalLabCard(viewModel: viewModel)

            HStack(spacing: 12) {
                visualProofCard(
                    title: "Foreground Token Extraction",
                    subtitle: "Parity samples only ΔE-changed pixels — never diluting tokens with card background.",
                    accent: ParityTheme.refAccent
                ) {
                    VStack(spacing: 7) {
                        HStack(spacing: 6) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(ParityTheme.statusBad)
                            Text("Naive average")
                                .font(.system(size: 10.5))
                                .foregroundStyle(ParityTheme.textSecondary)
                            Spacer()
                            colorTokenPill(hex: "#4C647A", color: Color(red: 0.30, green: 0.39, blue: 0.48))
                        }
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(ParityTheme.statusGood)
                            Text("ΔE-gated tokens")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(ParityTheme.textPrimary)
                            Spacer()
                            colorTokenPill(hex: "#38BDF8", color: Color(red: 0.22, green: 0.74, blue: 0.97))
                            Text("→")
                                .font(.system(size: 9.5))
                                .foregroundStyle(ParityTheme.textSecondary)
                            colorTokenPill(hex: "#2563EB", color: Color(red: 0.145, green: 0.388, blue: 0.922))
                        }
                    }
                    .padding(9)
                    .background(ParityTheme.canvasBG)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                visualProofCard(
                    title: "Color-Invariant Edge Shift",
                    subtitle: "Edge-magnitude correlation recovers exact (Δx, Δy) even when a button also changes color.",
                    accent: ParityTheme.buildAccent
                ) {
                    HStack(spacing: 10) {
                        ZStack(alignment: .topLeading) {
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(ParityTheme.refAccent, style: StrokeStyle(lineWidth: 1.2, dash: [3, 2]))
                                .frame(width: 58, height: 24)
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(ParityTheme.buildAccent.opacity(0.22))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .strokeBorder(ParityTheme.buildAccent, lineWidth: 1.2)
                                )
                                .frame(width: 58, height: 24)
                                .offset(x: 8, y: 6)
                        }
                        .frame(width: 70, height: 34)

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Shift: +6, +4px")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(ParityTheme.buildAccent)
                            Text("GPU & CPU use identical D65 CIE Lab math.")
                                .font(.system(size: 10))
                                .foregroundStyle(ParityTheme.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(9)
                    .background(ParityTheme.canvasBG)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }

            // Interactive CLI Quick-Copy card
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Image(systemName: "terminal")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ParityTheme.refAccent)
                    Text("Headless CLI")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ParityTheme.textPrimary)
                        .fixedSize()

                    Spacer()

                    HStack(spacing: 2) {
                        ForEach(CLIPreset.allCases) { preset in
                            let active = cliPreset == preset
                            Button {
                                withAnimation(ParityMotion.micro) {
                                    cliPreset = preset
                                }
                            } label: {
                                Text(preset.rawValue)
                                    .font(.system(size: 10, weight: active ? .semibold : .regular))
                                    .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(active ? ParityTheme.activePillBG : Color.clear)
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                            .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 4, active: active))
                        }
                    }
                    .padding(2)
                    .background(ParityTheme.subtleFill)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    Button {
                        viewModel.installCLI()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down.to.line")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("Install CLI")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(ParityTheme.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(ParityTheme.hoverBG)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 5, accent: ParityTheme.buildAccent, scaleAmount: 0.94))

                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(cliPreset.command, forType: .string)
                        copiedCLI = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.8))
                            copiedCLI = false
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: copiedCLI ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(copiedCLI ? "Copied" : "Copy")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(copiedCLI ? ParityTheme.statusGood : ParityTheme.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(ParityTheme.hoverBG)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                    }
                    .buttonStyle(ParityTactileButtonStyle(
                        kind: .surface,
                        cornerRadius: 5,
                        accent: copiedCLI ? ParityTheme.statusGood : ParityTheme.refAccent,
                        scaleAmount: 0.94
                    ))
                }

                Text(cliPreset.command)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(ParityTheme.textPrimary)
                    .textSelection(.enabled)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ParityTheme.canvasBG)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
            }
            .padding(13)
            .background(ParityTheme.elevatedBG)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(ParityTheme.hairline, lineWidth: 0.6))
        }
    }

    private func visualProofCard<Content: View>(
        title: String,
        subtitle: String,
        accent: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(accent).frame(width: 6, height: 6)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ParityTheme.textPrimary)
            }
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(ParityTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            content()
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ParityTheme.elevatedBG)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(ParityTheme.hairline, lineWidth: 0.6))
    }

    private func colorTokenPill(hex: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .overlay(Circle().strokeBorder(ParityTheme.strongHairline, lineWidth: 0.5))
            Text(hex)
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(ParityTheme.textPrimary)
        }
        .padding(.horizontal, 5.5)
        .padding(.vertical, 2.5)
        .background(ParityTheme.elevatedBG)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    // MARK: - Tab 3: Command Deck (Searchable Shortcuts + Trackpad Gestures)

    private struct ShortcutEntry: Identifiable {
        let id = UUID()
        let keys: String
        let title: String
        let category: ShortcutCategory
    }

    private var allShortcuts: [ShortcutEntry] {
        [
            // Compare
            .init(keys: "1 / 2 / 3 / 4", title: "Split / Onion / Diff / Side-by-Side", category: .compare),
            .init(keys: "F", title: "Toggle Flicker (A ↔ B)", category: .compare),
            .init(keys: "H", title: "Vertical / Horizontal Split Curtain", category: .compare),
            .init(keys: "X", title: "Swap Reference A ↔ Build B", category: .compare),
            .init(keys: "V", title: "Show / Hide Canvas Overlays", category: .compare),
            .init(keys: "0  /  ⌘0", title: "Reset Zoom & Pan to Fit", category: .compare),
            .init(keys: "⌘=  /  ⌘-", title: "Zoom In / Zoom Out", category: .compare),
            .init(keys: "⌥⌘I", title: "Toggle Inspector Drawer", category: .compare),

            // Inspect
            .init(keys: "⇧⌘A", title: "Auto-Scan Visual Defects", category: .inspect),
            .init(keys: "⇧⌘G", title: "Spatial Auto-Align Build B", category: .inspect),
            .init(keys: "Z", title: "8× Pixel Loupe (#HEX & ΔE)", category: .inspect),
            .init(keys: "M", title: "Pixel Caliper (Shift locks axis)", category: .inspect),
            .init(keys: "A", title: "Draw Annotation Box (Esc exits)", category: .inspect),
            .init(keys: "G", title: "Draw Ignore Mask Region", category: .inspect),
            .init(keys: "⌘Z  /  ⇧⌘Z", title: "Undo / Redo Studio Edit", category: .inspect),
            .init(keys: "⌫", title: "Delete Selected Defect", category: .inspect),
            .init(keys: "← ↑ ↓ →", title: "Nudge Build B 1px (⇧ = 10px)", category: .inspect),

            // Motion
            .init(keys: "Space", title: "Play / Pause Motion Sequence", category: .motion),
            .init(keys: ",  /  .", title: "Step Previous / Next Frame", category: .motion),
            .init(keys: "I  /  O  /  L", title: "Set Loop In / Out / Clear", category: .motion),
            .init(keys: "R  /  ⇧⌘R", title: "Record Live Motion Buffer", category: .motion),
            .init(keys: "⇧⌘M", title: "Sync Start (Align Motion Onset)", category: .motion),

            // Files & Export
            .init(keys: "⌘N", title: "New Parity Studio Window", category: .files),
            .init(keys: "⌘O  /  ⇧⌘O", title: "Choose Reference A / Build B", category: .files),
            .init(keys: "⌘V  /  ⇧⌘V", title: "Paste Image or URL to A / B", category: .files),
            .init(keys: "⌘E  /  ⇧⌘E", title: "Copy AI Prompt / Export Bundle", category: .files),
            .init(keys: "⌘S  /  ⌥⌘C", title: "Save PNG / Copy Rendered View", category: .files),
            .init(keys: "⇧⌘S  /  ⌥⌘O", title: "Save / Open .parity Session", category: .files),
            .init(keys: "⌘R  /  ⇧⌘L", title: "Reload Sources / Toggle Theme", category: .files),
            .init(keys: "⌘/", title: "Open Parity Playbook", category: .files),
        ]
    }

    private var filteredShortcuts: [ShortcutEntry] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allShortcuts.filter { entry in
            let matchesCategory = (selectedCategory == .all || entry.category == selectedCategory)
            guard matchesCategory else { return false }
            if q.isEmpty { return true }
            return entry.title.lowercased().contains(q)
                || entry.keys.lowercased().contains(q)
                || entry.category.rawValue.lowercased().contains(q)
        }
    }

    private var commandDeckContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Search & Category filter bar
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(ParityTheme.textSecondary)
                    TextField("Search shortcuts (e.g. loupe, loop, zoom, export)…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(ParityTheme.textPrimary)
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(ParityTheme.textSecondary)
                        }
                        .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 4, scaleAmount: 0.90))
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(ParityTheme.elevatedBG)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ParityTheme.hairline, lineWidth: 0.6))

                HStack(spacing: 2) {
                    ForEach(ShortcutCategory.allCases) { cat in
                        let active = selectedCategory == cat
                        Button {
                            withAnimation(ParityMotion.micro) {
                                selectedCategory = cat
                            }
                        } label: {
                            Text(cat.rawValue)
                                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(active ? ParityTheme.activePillBG : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 5, active: active))
                    }
                }
                .padding(2)
                .background(ParityTheme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
            }

            if filteredShortcuts.isEmpty {
                VStack(spacing: 6) {
                    Text("No shortcuts matching \"\(searchQuery)\"")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(ParityTheme.textPrimary)
                    Text("Try searching for \"split\", \"loupe\", \"align\", \"loop\", or \"export\".")
                        .font(.system(size: 11.5))
                        .foregroundStyle(ParityTheme.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
                .background(ParityTheme.elevatedBG)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(ParityTheme.hairline, lineWidth: 0.6))
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10)
                    ],
                    spacing: 6
                ) {
                    ForEach(filteredShortcuts) { item in
                        HStack(spacing: 8) {
                            Text(item.title)
                                .font(.system(size: 11.5))
                                .foregroundStyle(ParityTheme.textPrimary)
                                .lineLimit(1)
                            Spacer(minLength: 6)
                            KeyCapBadge(label: item.keys)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(ParityTheme.elevatedBG)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                    }
                }
            }

            // Trackpad & Mouse Gestures strip
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "hand.point.up.left")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(ParityTheme.refAccent)
                    Text("Trackpad & Mouse Gestures")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(ParityTheme.textPrimary)
                }

                HStack(spacing: 8) {
                    gestureChip(gesture: "Pinch / ⌥ Scroll", desc: "Cursor Zoom")
                    gestureChip(gesture: "2× Click", desc: "Toggle 2.5×")
                    gestureChip(gesture: "⌥ + Drag", desc: "Pan in Split")
                    gestureChip(gesture: "⇧ + Drag", desc: "Axis-Lock Caliper")
                    gestureChip(gesture: "Drop L / R", desc: "Load A or B")
                }
            }
            .padding(12)
            .background(ParityTheme.elevatedBG)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(ParityTheme.hairline, lineWidth: 0.6))
        }
    }

    private func gestureChip(gesture: String, desc: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(gesture)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(ParityTheme.textPrimary)
            Text(desc)
                .font(.system(size: 10))
                .foregroundStyle(ParityTheme.textSecondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ParityTheme.canvasBG)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
    }
}

// MARK: - Interactive Mini Stage 1: Draggable Split Curtain

private struct MiniSplitCurtainDemo: View {
    @State private var splitFrac: CGFloat = 0.50
    @State private var aligned = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let cutX = w * splitFrac

            ZStack {
                // Dark studio stage
                Color(red: 0.06, green: 0.065, blue: 0.08)

                // Build B (full width underneath — shifted & recolored unless aligned)
                miniCardLayer(
                    buttonColor: Color(red: 0.145, green: 0.388, blue: 0.922),
                    textColor: .white,
                    buttonOffset: aligned ? .zero : CGSize(width: 6, height: 4),
                    cornerRadius: aligned ? 8 : 4
                )
                .frame(width: w, height: h)

                // Reference A (clipped strictly to left of split curtain)
                miniCardLayer(
                    buttonColor: Color(red: 0.22, green: 0.74, blue: 0.97),
                    textColor: Color(red: 0.04, green: 0.06, blue: 0.10),
                    buttonOffset: .zero,
                    cornerRadius: 8
                )
                .frame(width: w, height: h)
                .mask(
                    HStack(spacing: 0) {
                        Rectangle().frame(width: cutX)
                        Spacer(minLength: 0)
                    }
                    .frame(width: w, height: h)
                )

                // Split line & handle
                Rectangle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 1.25, height: h)
                    .position(x: cutX, y: h * 0.5)

                HStack(spacing: 3) {
                    Text("A").foregroundStyle(Color(red: 0.38, green: 0.65, blue: 0.98))
                    Text("⇄").foregroundStyle(Color.white.opacity(0.65))
                    Text("B").foregroundStyle(Color(red: 0.96, green: 0.62, blue: 0.04))
                }
                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(Color(red: 0.12, green: 0.13, blue: 0.15))
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.6))
                .position(x: min(max(cutX, 26), w - 26), y: h * 0.5)

                // Top-right alignment toggle pill
                VStack {
                    HStack {
                        Text("Drag curtain")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.55))
                        Spacer()
                        Button {
                            withAnimation(ParityMotion.tab) {
                                aligned.toggle()
                            }
                        } label: {
                            Text(aligned ? "Aligned ✓" : "Offset +6,+4")
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .foregroundStyle(aligned ? Color(red: 0.20, green: 0.83, blue: 0.60) : Color(red: 0.96, green: 0.62, blue: 0.04))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(Color.black.opacity(0.55))
                                .clipShape(Capsule())
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
                        }
                        .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 10, scaleAmount: 0.94, isCapsule: true, allowOuterRecoil: false))
                    }
                    Spacer()
                }
                .padding(7)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let next = min(max(value.location.x / w, 0.12), 0.88)
                        splitFrac = abs(next - 0.5) < 0.025 ? 0.5 : next
                    }
            )
        }
    }

    private func miniCardLayer(buttonColor: Color, textColor: Color, buttonOffset: CGSize, cornerRadius: CGFloat) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.22)).frame(width: 44, height: 5)
                Spacer()
                Capsule().fill(Color.white.opacity(0.14)).frame(width: 24, height: 6)
            }
            .frame(width: 164)

            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(buttonColor)
                .frame(width: 164, height: 28)
                .overlay(
                    Text("Ship Release to Production")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(textColor)
                )
                .offset(buttonOffset)
        }
        .padding(.top, 12)
    }
}

// MARK: - Interactive Mini Stage 2: CIE Lab Heatmap & Auto-Scan

private struct MiniHeatmapAutoScanDemo: View {
    @State private var layerMode: Int = 2 // 0 = Raw, 1 = Heatmap, 2 = Auto-Scan

    var body: some View {
        ZStack {
            Color(red: 0.06, green: 0.065, blue: 0.08)

            VStack(spacing: 7) {
                // Mode switch strip
                HStack(spacing: 3) {
                    layerChip("Raw", index: 0)
                    layerChip("Heatmap", index: 1)
                    layerChip("Auto-Scan", index: 2)
                    Spacer()
                    Text(layerMode == 0 ? "95.1%" : "ΔE 47.4")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(layerMode == 0 ? Color.white.opacity(0.7) : Color(red: 0.97, green: 0.44, blue: 0.44))
                }

                Spacer(minLength: 0)

                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            layerMode == 0
                                ? AnyShapeStyle(Color(red: 0.145, green: 0.388, blue: 0.922))
                                : AnyShapeStyle(LinearGradient(
                                    colors: [
                                        Color(red: 0.98, green: 0.24, blue: 0.28),
                                        Color(red: 0.98, green: 0.45, blue: 0.16)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ))
                        )
                        .frame(width: 176, height: 30)
                        .overlay {
                            if layerMode == 0 {
                                Text("Ship Release to Production")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                        }

                    if layerMode == 2 {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color(red: 0.97, green: 0.44, blue: 0.44), lineWidth: 1.5)
                            .frame(width: 186, height: 38)
                            .offset(x: -5, y: -4)

                        HStack(spacing: 4) {
                            Text("1")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1.5)
                                .background(Color(red: 0.86, green: 0.15, blue: 0.15))
                                .clipShape(RoundedRectangle(cornerRadius: 3))

                            Text("+6, +4px · #38BDF8 → #2563EB")
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Color.black.opacity(0.75))
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                        }
                        .offset(x: -5, y: -19)
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    }
                }
                .animation(ParityMotion.micro, value: layerMode)

                Spacer(minLength: 0)
            }
            .padding(8)
        }
    }

    private func layerChip(_ label: String, index: Int) -> some View {
        let active = layerMode == index
        return Button {
            withAnimation(ParityMotion.micro) {
                layerMode = index
            }
        } label: {
            Text(label)
                .font(.system(size: 9, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? Color.white : Color.white.opacity(0.6))
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(active ? Color.white.opacity(0.16) : Color.white.opacity(0.05))
                .clipShape(Capsule())
        }
        .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 10, scaleAmount: 0.93, isCapsule: true, allowOuterRecoil: false))
    }
}

// MARK: - Interactive Mini Stage 3: 8× Pixel Loupe & Caliper

private struct MiniLoupeCaliperDemo: View {
    @State private var presetIndex: Int = 0

    private let presets: [(label: String, a: RGBAColor, b: RGBAColor)] = [
        ("CTA Fill", RGBAColor(r: 56, g: 189, b: 248), RGBAColor(r: 37, g: 99, b: 235)),
        ("Badge Dot", RGBAColor(r: 52, g: 211, b: 153), RGBAColor(r: 245, g: 158, b: 11)),
        ("Text", RGBAColor(r: 141, g: 151, b: 171), RGBAColor(r: 82, g: 88, b: 102)),
    ]

    var body: some View {
        let item = presets[presetIndex]
        let dE = ColorMath.deltaE(item.a, item.b)

        ZStack {
            Color(red: 0.06, green: 0.065, blue: 0.08)

            VStack(spacing: 7) {
                HStack(spacing: 4) {
                    ForEach(Array(presets.enumerated()), id: \.offset) { idx, p in
                        let active = idx == presetIndex
                        Button {
                            withAnimation(ParityMotion.micro) { presetIndex = idx }
                        } label: {
                            Text(p.label)
                                .font(.system(size: 9, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? .white : .white.opacity(0.6))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(active ? Color.white.opacity(0.16) : Color.white.opacity(0.05))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 10, scaleAmount: 0.93, isCapsule: true, allowOuterRecoil: false))
                    }
                    Spacer()
                    Text(String(format: "ΔE %.1f", dE))
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(red: 0.97, green: 0.44, blue: 0.44))
                }

                HStack(spacing: 12) {
                    // Paired 5x5 pixel loupe patches
                    HStack(spacing: 6) {
                        loupeSwatch(tag: "A", rgba: item.a, accent: Color(red: 0.38, green: 0.65, blue: 0.98))
                        loupeSwatch(tag: "B", rgba: item.b, accent: Color(red: 0.96, green: 0.62, blue: 0.04))
                    }

                    // Mini caliper measurement preview
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 0) {
                            Rectangle().fill(Color(red: 0.38, green: 0.65, blue: 0.98)).frame(width: 1.5, height: 10)
                            Rectangle().fill(Color(red: 0.38, green: 0.65, blue: 0.98)).frame(maxWidth: .infinity, maxHeight: 1.5)
                            Text("461px W")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Color(red: 0.145, green: 0.388, blue: 0.922))
                                .clipShape(Capsule())
                            Rectangle().fill(Color(red: 0.38, green: 0.65, blue: 0.98)).frame(maxWidth: .infinity, maxHeight: 1.5)
                            Rectangle().fill(Color(red: 0.38, green: 0.65, blue: 0.98)).frame(width: 1.5, height: 10)
                        }

                        Text("\(item.a.hexString) → \(item.b.hexString)")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.82))
                    }
                }
            }
            .padding(8)
        }
    }

    private func loupeSwatch(tag: String, rgba: RGBAColor, accent: Color) -> some View {
        ZStack {
            ParityTheme.color(for: rgba)
            // 5x5 crisp grid + center reticle
            Canvas { ctx, size in
                let step = size.width / 5.0
                for i in 1..<5 {
                    let pos = CGFloat(i) * step
                    var v = Path()
                    v.move(to: CGPoint(x: pos, y: 0))
                    v.addLine(to: CGPoint(x: pos, y: size.height))
                    ctx.stroke(v, with: .color(.black.opacity(0.18)), lineWidth: 0.5)

                    var h = Path()
                    h.move(to: CGPoint(x: 0, y: pos))
                    h.addLine(to: CGPoint(x: size.width, y: pos))
                    ctx.stroke(h, with: .color(.black.opacity(0.18)), lineWidth: 0.5)
                }
                let cRect = CGRect(x: step * 2, y: step * 2, width: step, height: step)
                ctx.stroke(Path(cRect), with: .color(.white), lineWidth: 1.2)
            }
            VStack {
                HStack {
                    Text(tag)
                        .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 0.5)
                        .background(Color.black.opacity(0.72))
                        .clipShape(RoundedRectangle(cornerRadius: 2.5))
                    Spacer()
                }
                Spacer()
            }
            .padding(2.5)
        }
        .frame(width: 50, height: 50)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6))
    }
}

// MARK: - Interactive Mini Stage 4: Live 120Hz Spring Lag & Peak Sync

private struct MiniSpringMotionDemo: View {
    @State private var synced = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion)) { timeline in
            let cycle = reduceMotion ? 0.36 : (timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4)
            let pA = dampedProgress(t: cycle)
            let pB = synced ? dampedProgress(t: cycle) : laggedOvershootProgress(t: cycle)

            ZStack {
                Color(red: 0.06, green: 0.065, blue: 0.08)

                VStack(spacing: 8) {
                    HStack {
                        Text(synced ? "0f lag · Locked" : "+3f lag · Overshoot")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(synced ? Color(red: 0.20, green: 0.83, blue: 0.60) : Color(red: 0.97, green: 0.44, blue: 0.44))
                        Spacer()
                        Button {
                            withAnimation(ParityMotion.micro) { synced.toggle() }
                        } label: {
                            Text(synced ? "Synced ✓" : "Sync Start")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(synced ? Color(red: 0.05, green: 0.58, blue: 0.41) : Color.white.opacity(0.14))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 10, scaleAmount: 0.93, isCapsule: true, allowOuterRecoil: false))
                    }

                    // Dual spring tracks
                    VStack(spacing: 6) {
                        springTrack(label: "A", progress: pA, color: Color(red: 0.38, green: 0.65, blue: 0.98))
                        springTrack(label: "B", progress: pB, color: Color(red: 0.96, green: 0.62, blue: 0.04))
                    }

                    // Mini divergence sparkline
                    Canvas { ctx, size in
                        var path = Path()
                        let samples = 40
                        var peakPt = CGPoint.zero
                        var peakVal = 0.0
                        for i in 0...samples {
                            let u = Double(i) / Double(samples)
                            let a = dampedProgress(t: u)
                            let b = synced ? a : laggedOvershootProgress(t: u)
                            let diff = min(1.0, abs(a - b) * 3.2)
                            let x = CGFloat(u) * size.width
                            let y = size.height - CGFloat(diff) * (size.height - 4) - 2
                            if diff > peakVal {
                                peakVal = diff
                                peakPt = CGPoint(x: x, y: y)
                            }
                            if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
                        }
                        ctx.stroke(path, with: .color(synced ? Color(red: 0.20, green: 0.83, blue: 0.60) : Color(red: 0.97, green: 0.44, blue: 0.44)), lineWidth: 1.4)
                        if !synced && peakVal > 0.05 {
                            let dot = CGRect(x: peakPt.x - 2.5, y: peakPt.y - 2.5, width: 5, height: 5)
                            ctx.fill(Path(ellipseIn: dot), with: .color(Color(red: 0.97, green: 0.44, blue: 0.44)))
                        }
                        // Live playhead
                        let px = CGFloat(cycle) * size.width
                        var head = Path()
                        head.move(to: CGPoint(x: px, y: 0))
                        head.addLine(to: CGPoint(x: px, y: size.height))
                        ctx.stroke(head, with: .color(.white.opacity(0.6)), lineWidth: 1)
                    }
                    .frame(height: 18)
                }
                .padding(8)
            }
        }
    }

    private func springTrack(label: String, progress: Double, color: Color) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .frame(width: 10)
            GeometryReader { geo in
                let maxX = max(1, geo.size.width - 28)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08)).frame(height: 4)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(color)
                        .frame(width: 28, height: 10)
                        .offset(x: min(max(0, CGFloat(progress) * maxX), maxX))
                }
            }
            .frame(height: 10)
        }
    }

    private func dampedProgress(t: Double) -> Double {
        let u = min(max((t - 0.08) / 0.55, 0), 1)
        if u >= 1 { return 1 }
        return 1.0 - pow(1.0 - u, 3.0)
    }

    private func laggedOvershootProgress(t: Double) -> Double {
        let u = min(max((t - 0.18) / 0.52, 0), 1)
        if u <= 0 { return 0 }
        if u >= 1 { return 1 }
        let damped = 1.0 - exp(-5.0 * u) * cos(u * .pi * 2.4)
        return min(max(damped, 0), 1.08)
    }
}

// MARK: - Interactive Tab 2 Widget: Live CIE ΔE Optical Lab

private struct DeltaEOpticalLabCard: View {
    @Bindable var viewModel: ParityViewModel
    @State private var drift: Double = 0.13 // Default around ΔE ~ 12

    private let refColor = RGBAColor(r: 56, g: 189, b: 248) // #38BDF8

    private var buildColor: RGBAColor {
        // Smooth perceptual path: #38BDF8 -> #2563EB (t=0.65) -> #9333EA (t=1.0)
        if drift <= 0.65 {
            let t = drift / 0.65
            return RGBAColor(
                r: UInt8((56.0 + (37.0 - 56.0) * t).rounded()),
                g: UInt8((189.0 + (99.0 - 189.0) * t).rounded()),
                b: UInt8((248.0 + (235.0 - 248.0) * t).rounded())
            )
        } else {
            let t = (drift - 0.65) / 0.35
            return RGBAColor(
                r: UInt8((37.0 + (147.0 - 37.0) * t).rounded()),
                g: UInt8((99.0 + (51.0 - 99.0) * t).rounded()),
                b: UInt8((235.0 + (234.0 - 235.0) * t).rounded())
            )
        }
    }

    var body: some View {
        let currentDE = ColorMath.deltaE(refColor, buildColor)
        let threshold = viewModel.diffThreshold
        let flagged = currentDE >= threshold && currentDE > 0.001

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "LIVE CIE76 L*a*b* SIMULATOR")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(ParityTheme.refAccent)
                        .tracking(0.6)
                    Text("Drag to feel perceptual ΔE vs your studio threshold (\(String(format: "%.1f", threshold)))")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ParityTheme.textPrimary)
                }

                Spacer()

                // Live verdict badge
                HStack(spacing: 5) {
                    Circle()
                        .fill(verdictColor(dE: currentDE, threshold: threshold))
                        .frame(width: 6, height: 6)
                    Text(verdictLabel(dE: currentDE, threshold: threshold))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(verdictColor(dE: currentDE, threshold: threshold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(verdictColor(dE: currentDE, threshold: threshold).opacity(0.13))
                .clipShape(Capsule())
            }

            // Paired large color comparison chips + live ΔE readout
            HStack(spacing: 10) {
                swatchBox(title: "Reference A", rgba: refColor)
                swatchBox(title: "Simulated Build B", rgba: buildColor)

                VStack(alignment: .trailing, spacing: 3) {
                    Text(String(format: "ΔE %.1f", currentDE))
                        .font(.system(size: 22, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(flagged ? ParityTheme.statusBad : ParityTheme.statusGood)
                    Text(flagged ? "Highlighted on Heatmap" : "Ignored as clean / AA")
                        .font(.system(size: 10.5))
                        .foregroundStyle(ParityTheme.textSecondary)
                }
                .frame(width: 155, alignment: .trailing)
            }

            // Heatmap color ramp with live ΔE marker + studio gate tick
            VStack(spacing: 5) {
                GeometryReader { geo in
                    let w = max(1, geo.size.width)
                    // Unified piecewise perceptual scale: 0 -> 0%, 2.3 -> 25%, 15 -> 62%, 60+ -> 100%
                    let mapDeltaE: (Double) -> CGFloat = { d in
                        let clamped = max(0, d)
                        if clamped <= 2.3 { return CGFloat(clamped / 2.3) * 0.25 }
                        if clamped <= 15.0 { return 0.25 + CGFloat((clamped - 2.3) / 12.7) * 0.37 }
                        return min(1.0, 0.62 + CGFloat((clamped - 15.0) / 45.0) * 0.38)
                    }
                    let valFrac = mapDeltaE(currentDE)
                    let gateFrac = mapDeltaE(threshold)

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    stops: [
                                        .init(color: Color.gray.opacity(0.35), location: 0.0),
                                        .init(color: Color(red: 0.22, green: 0.56, blue: 0.98), location: 0.25),
                                        .init(color: Color(red: 0.14, green: 0.85, blue: 0.88), location: 0.44),
                                        .init(color: Color(red: 0.98, green: 0.78, blue: 0.14), location: 0.62),
                                        .init(color: Color(red: 0.98, green: 0.22, blue: 0.24), location: 1.0)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(height: 8)

                        // Studio threshold gate tick
                        Rectangle()
                            .fill(ParityTheme.textPrimary)
                            .frame(width: 1.5, height: 14)
                            .offset(x: gateFrac * w)

                        // Current ΔE marker
                        Circle()
                            .fill(Color.white)
                            .frame(width: 12, height: 12)
                            .overlay(Circle().strokeBorder(ParityTheme.textPrimary, lineWidth: 1.5))
                            .offset(x: min(max(0, valFrac * w - 6), w - 12))
                    }
                }
                .frame(height: 14)

                GeometryReader { geo in
                    let w = max(1, geo.size.width)
                    ZStack(alignment: .leading) {
                        Text("0 · Identical")
                            .position(x: 38, y: 6)
                        Text("2.3 · JND")
                            .position(x: w * 0.25, y: 6)
                        Text("15 · Drift")
                            .position(x: w * 0.62, y: 6)
                        Text("60+ · Critical")
                            .position(x: max(w - 42, w * 0.86), y: 6)
                    }
                }
                .frame(height: 12)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(ParityTheme.textSecondary)
            }

            // Slider + Quick Presets
            HStack(spacing: 10) {
                Slider(value: $drift, in: 0...1)
                    .controlSize(.small)
                    .tint(ParityTheme.refAccent)

                HStack(spacing: 4) {
                    presetPill("Exact", value: 0.0)
                    presetPill("AA ~1.5", value: 0.016)
                    presetPill("Gate ~3", value: 0.032)
                    presetPill("Subtle ~12", value: 0.13)
                    presetPill("Swap ~64", value: 0.65)
                }
            }
        }
        .padding(14)
        .background(ParityTheme.elevatedBG)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(ParityTheme.hairline, lineWidth: 0.6))
    }

    private func swatchBox(title: String, rgba: RGBAColor) -> some View {
        HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(ParityTheme.color(for: rgba))
                .frame(width: 34, height: 34)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ParityTheme.strongHairline, lineWidth: 0.6))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 10))
                    .foregroundStyle(ParityTheme.textSecondary)
                Text(rgba.hexString)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(ParityTheme.textPrimary)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ParityTheme.canvasBG)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
    }

    private func presetPill(_ title: String, value: Double) -> some View {
        let active = abs(drift - value) < 0.015
        return Button {
            withAnimation(ParityMotion.micro) { drift = value }
        } label: {
            Text(title)
                .font(.system(size: 9.5, weight: active ? .semibold : .medium, design: .monospaced))
                .foregroundStyle(active ? ParityTheme.refAccent : ParityTheme.textSecondary)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 3.5)
                .background(active ? ParityTheme.refAccent.opacity(0.14) : ParityTheme.hoverBG)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 5, accent: active ? ParityTheme.refAccent : nil, scaleAmount: 0.94))
    }

    private func verdictColor(dE: Double, threshold: Double) -> Color {
        if dE < 0.1 { return ParityTheme.statusGood }
        if dE < threshold { return ParityTheme.statusGood }
        if dE < 15.0 { return ParityTheme.buildAccent }
        return ParityTheme.statusBad
    }

    private func verdictLabel(dE: Double, threshold: Double) -> String {
        if dE < 0.1 { return "IDENTICAL" }
        if dE < threshold { return "BELOW GATE" }
        if dE < 15.0 { return "VISIBLE DRIFT" }
        return "CRITICAL DRIFT"
    }
}

// MARK: - Tactile macOS KeyCap Chip

private struct KeyCapBadge: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(ParityTheme.textPrimary)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background(ParityTheme.subtleFill)
            .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(ParityTheme.strongHairline, lineWidth: 0.6)
            )
    }
}
