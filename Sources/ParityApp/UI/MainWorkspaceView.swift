import AppKit
import ParityCore
import SwiftUI
import UniformTypeIdentifiers

struct MainWorkspaceView: View {
    @Bindable var viewModel: ParityViewModel
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var modePillNamespace
    @State private var isDropTargeted = false
    @State private var dragStartInspectorWidth: CGFloat? = nil
    @State private var isResizingInspector = false
    @State private var isHoveringResize = false

    private var showsMotionBar: Bool {
        viewModel.showMotionBar || viewModel.isRecordingLive
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                topHeaderBar

                Rectangle()
                    .fill(ParityTheme.hairline)
                    .frame(height: 0.5)

                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        viewportStage

                        if showsMotionBar {
                            MotionScrubberBar(viewModel: viewModel)
                                .padding(.horizontal, 14)
                                .padding(.bottom, 12)
                                .padding(.top, 2)
                                .zIndex(10)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .animation(ParityMotion.panel, value: showsMotionBar)

                    if viewModel.showInspector {
                        HStack(spacing: 0) {
                            inspectorResizeDivider
                            InspectorDrawerView(viewModel: viewModel)
                                .frame(width: viewModel.inspectorWidth)
                        }
                        .clipped()
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(ParityMotion.panel, value: viewModel.showInspector)
            }
            .background(ParityTheme.canvasBG)

            if viewModel.showLaunchScreen {
                StudioLaunchCurtainView(
                    aligned: viewModel.launchBarsAligned,
                    progress: viewModel.launchProgress,
                    onDismiss: { viewModel.dismissLaunchScreenImmediately() }
                )
                .transition(.opacity.combined(with: .scale(scale: 1.015)))
                .zIndex(50)
            }
        }
        .animation(ParityMotion.panel, value: viewModel.showLaunchScreen)
        .sheet(item: $viewModel.pickingSlot) { slot in
            SourcePickerSheet(viewModel: viewModel, slot: slot)
                .preferredColorScheme(viewModel.appearance.colorScheme)
        }
        .sheet(isPresented: $viewModel.showGuide) {
            StudioGuideSheet(viewModel: viewModel)
                .preferredColorScheme(viewModel.appearance.colorScheme)
        }
        .onAppear {
            viewModel.resolvedIsLightMode = (colorScheme == .light)
            viewModel.runLaunchRevealIfNeeded()
        }
        .onChange(of: colorScheme) { _, newValue in
            viewModel.resolvedIsLightMode = (newValue == .light)
        }
    }

    private var inspectorResizeDivider: some View {
        ZStack {
            Rectangle()
                .fill(isResizingInspector ? ParityTheme.refAccent.opacity(0.6) : ParityTheme.hairline)
                .frame(width: isResizingInspector ? 1.5 : 0.5)
        }
        .frame(width: 5)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering && !isHoveringResize {
                isHoveringResize = true
                NSCursor.resizeLeftRight.push()
            } else if !hovering && isHoveringResize {
                isHoveringResize = false
                NSCursor.pop()
            }
        }
        .onDisappear {
            if isHoveringResize {
                isHoveringResize = false
                NSCursor.pop()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { value in
                    if dragStartInspectorWidth == nil {
                        dragStartInspectorWidth = viewModel.inspectorWidth
                        isResizingInspector = true
                    }
                    let base = dragStartInspectorWidth ?? viewModel.inspectorWidth
                    let proposed = base - value.translation.width
                    viewModel.inspectorWidth = min(max(proposed, 280), 440)
                }
                .onEnded { _ in
                    dragStartInspectorWidth = nil
                    isResizingInspector = false
                }
        )
    }

    // MARK: - Native 48pt Unified macOS Toolbar (Strictly 3 Calm Zones)

    private var topHeaderBar: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 920
            let showModeLabel = geo.size.width >= 1060

            HStack(spacing: compact ? 4 : 6) {
                Spacer().frame(width: 68)

                // Zone 1: Single unified frosted A ⇄ B Source Pill
                unifiedSourcePill(compact: compact)

                Spacer(minLength: 4)

                // Zone 2: Native macOS Segmented Mode Switcher (pure SF Pro, zero icon clutter)
                modeSegmentedControl(compact: compact)
                    .fixedSize()

                Spacer(minLength: 4)

                // Zone 3: Calm right cluster (Match Pill · Export · </> Mode · Guide/Theme · Inspector)
                HStack(spacing: compact ? 3 : 4) {
                    if viewModel.hasBothSources {
                        matchIndicator
                    }

                    exportSplitPill

                    workspaceModeToggleButton(showLabel: showModeLabel)

                    toolbarIcon(
                        "questionmark.circle",
                        active: viewModel.showGuide,
                        accessibility: "Open Parity Guide",
                        help: "Parity Guide & Shortcuts (⌘/)"
                    ) {
                        viewModel.showGuide.toggle()
                    }

                    toolbarIcon(
                        colorScheme == .light ? "sun.max" : "moon",
                        active: false,
                        accessibility: "Toggle Light or Dark Mode",
                        help: "Toggle Light / Dark Mode (⇧⌘L)"
                    ) {
                        viewModel.toggleLightDarkMode()
                    }

                    toolbarIcon(
                        "sidebar.right",
                        active: viewModel.showInspector,
                        badgeCount: viewModel.annotations.count,
                        accessibility: "Toggle Inspector Sidebar",
                        help: "Toggle Inspector (⌥⌘I)"
                    ) {
                        viewModel.showInspector.toggle()
                    }
                }
                .fixedSize()
            }
            .padding(.horizontal, 10)
            .frame(width: geo.size.width, height: 48)
        }
        .frame(height: 48)
        .background {
            ZStack {
                ParityMaterialBackdrop(material: .headerView, blendingMode: .withinWindow)
                ParityTheme.chromeBG
            }
        }
    }

    private func workspaceModeToggleButton(showLabel: Bool) -> some View {
        let active = viewModel.isEngineerMode
        return Button {
            viewModel.toggleWorkspaceMode()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 11, weight: .medium))
                if showLabel {
                    Text("Engineer")
                        .font(.system(size: 11, weight: active ? .semibold : .medium))
                }
            }
            .foregroundStyle(active ? ParityTheme.refAccentText : ParityTheme.textSecondary)
            .padding(.horizontal, showLabel ? 7.5 : 0)
            .frame(minWidth: 26, minHeight: 26)
            .background(active ? ParityTheme.activePillBG : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        active ? ParityTheme.refAccentText.opacity(0.32) : Color.clear,
                        lineWidth: 0.6
                    )
            )
            .shadow(color: active && colorScheme == .light ? .black.opacity(0.08) : .clear, radius: 2, y: 1)
            .animation(ParityMotion.micro, value: active)
        }
        .buttonStyle(ParityTactileButtonStyle(
            kind: .ghost,
            cornerRadius: 6,
            accent: ParityTheme.refAccentText,
            scaleAmount: 0.92,
            active: active
        ))
        .accessibilityLabel(active ? "Switch to Visual Mode" : "Switch to Engineer Mode")
        .help(active
            ? "Engineer Mode active · Click or press ⌥⌘E for Visual Mode"
            : "Visual Mode active · Click or press ⌥⌘E for Engineer Mode (ΔE, Tokens, AI Prompts)")
    }

    private func unifiedSourcePill(compact: Bool) -> some View {
        HStack(spacing: compact ? 1 : 2) {
            sourceSegment(viewModel.sourceA, dot: ParityTheme.refAccent, compact: compact)

            Button {
                viewModel.swapSources()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(ParityTheme.textTertiary)
                    .frame(width: compact ? 19 : 22, height: 22)
                    .contentShape(Circle())
            }
            .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 11, scaleAmount: 0.90, isCapsule: true, allowOuterRecoil: false))
            .disabled(!viewModel.hasAnySource)
            .opacity(viewModel.hasAnySource ? 1 : 0.35)
            .accessibilityLabel(viewModel.isEngineerMode ? "Swap Reference A and Build B" : "Swap Original A and Updated B")
            .help("Swap A ↔ B (X)")

            sourceSegment(viewModel.sourceB, dot: ParityTheme.buildAccent, compact: compact)
        }
        .padding(.horizontal, compact ? 3 : 4)
        .padding(.vertical, 3)
        .background(ParityTheme.subtleFill)
        .clipShape(Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(ParityTheme.hairline, lineWidth: 0.6)
        )
    }

    private func sourceSegment(_ desc: SourceDescriptor, dot: Color, compact: Bool) -> some View {
        let isLoaded = desc.kind != .empty
        let isEng = viewModel.isEngineerMode
        let defaultTab = isEng ? (desc.slot == .reference ? 2 : 0) : 2
        let slotDisplayLabel = isEng ? desc.slot.label : (desc.slot == .reference ? "Original (A)" : "Updated (B)")
        let labelText: String = {
            if isLoaded || isEng { return desc.displayName }
            return desc.slot == .reference ? "Original (A)…" : "Updated (B)…"
        }()

        return Button {
            viewModel.openPicker(for: desc.slot, tab: defaultTab)
        } label: {
            HStack(spacing: compact ? 4.5 : 5.5) {
                Circle()
                    .fill(isLoaded ? dot : dot.opacity(0.45))
                    .frame(width: 6.5, height: 6.5)

                Text(labelText)
                    .font(.system(size: 11.5, weight: isLoaded ? .medium : .regular))
                    .foregroundStyle(isLoaded ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(minWidth: compact ? 42 : 28, maxWidth: compact ? 92 : 148, alignment: .leading)

                if desc.kind.isLiveStream {
                    Circle()
                        .fill(ParityTheme.statusGood)
                        .frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, compact ? 5 : 6.5)
            .padding(.vertical, 4)
            .contentShape(Capsule())
        }
        .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 12, accent: dot, scaleAmount: 0.97, isCapsule: true, allowOuterRecoil: false))
        .contextMenu {
            Button("Choose \(slotDisplayLabel)…") {
                viewModel.openPicker(for: desc.slot, tab: defaultTab)
            }
            Button("Paste Clipboard to \(desc.slot.badge)") {
                viewModel.pasteFromClipboard(to: desc.slot)
            }
            if isLoaded {
                Divider()
                Button("Reload Sources") {
                    Task { await viewModel.reloadAllSources() }
                }
                Button("Clear \(slotDisplayLabel)") {
                    viewModel.clearSlot(desc.slot)
                }
            }
        }
        .help(desc.pixelSize.isEmpty ? "Select \(slotDisplayLabel) · Right-click for options" : "\(desc.displayName) · \(desc.pixelSize.formatted) · Right-click for options")
    }

    private func modeSegmentedControl(compact: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(ComparisonMode.allCases) { mode in
                let selected = viewModel.mode == mode && !viewModel.flickerEnabled
                let fullTitle: String = (mode == .onionSkin && !viewModel.isEngineerMode) ? "Overlay" : mode.title
                let displayTitle: String = (compact && mode == .sideBySide) ? "SBS" : fullTitle
                Button {
                    withAnimation(ParityMotion.tab) {
                        viewModel.flickerEnabled = false
                        viewModel.mode = mode
                    }
                } label: {
                    Text(displayTitle)
                        .font(.system(size: 12, weight: selected ? .medium : .regular))
                        .foregroundStyle(selected ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                        .padding(.horizontal, compact ? 6.5 : 8)
                        .padding(.vertical, 5)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(ParityTheme.activePillBG)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(ParityTheme.hairline, lineWidth: 0.5)
                                    )
                                    .shadow(color: colorScheme == .light ? .black.opacity(0.09) : .black.opacity(0.32), radius: 2.5, y: 1)
                                    .matchedGeometryEffect(id: "activeModePill", in: modePillNamespace)
                            }
                        }
                }
                .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 6, active: selected))
                .help("\(fullTitle) (\(mode.shortcutDigit))")
            }
        }
        .padding(2.5)
        .background(ParityTheme.subtleFill)
        .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .strokeBorder(ParityTheme.hairline, lineWidth: 0.5)
        )
        .animation(ParityMotion.tab, value: viewModel.mode)
        .animation(ParityMotion.tab, value: viewModel.flickerEnabled)
    }

    private var matchIndicator: some View {
        let pct = viewModel.globalSummary.matchPercentage
        let tint = ParityTheme.matchColor(pct)
        let visualLabel = HumanTelemetryFormatter.formattedVisualMatchPercentage(pct)
        let label = viewModel.isEngineerMode
            ? String(format: "%.1f%%", pct)
            : visualLabel
        let helpText = viewModel.isEngineerMode
            ? String(format: "CIE Lab match · SSIM %.3f · mean ΔE %.2f · max ΔE %.1f", viewModel.globalSummary.ssim, viewModel.globalSummary.meanDeltaE, viewModel.globalSummary.maxDeltaE)
            : "\(visualLabel) visual match · \(HumanTelemetryFormatter.matchStatusLine(matchPercentage: pct, defectCount: viewModel.annotations.count))"
        return HStack(spacing: 5) {
            Circle()
                .fill(tint)
                .frame(width: 5.5, height: 5.5)
                .animation(ParityMotion.micro, value: tint)
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(ParityTheme.textPrimary)
        }
        .padding(.horizontal, 7.5)
        .padding(.vertical, 4)
        .background(tint.opacity(colorScheme == .light ? 0.10 : 0.13))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(colorScheme == .light ? 0.25 : 0.28), lineWidth: 0.5))
        .fixedSize()
        .help(helpText)
    }

    private var exportSplitPill: some View {
        ExportSplitPill(viewModel: viewModel, isPrimary: viewModel.hasAnySource && !viewModel.showInspector)
            .fixedSize()
            .disabled(!viewModel.hasAnySource)
            .opacity(viewModel.hasAnySource ? 1 : 0.42)
            .help(viewModel.isEngineerMode
                ? "Copy AI Diff Prompt (⌘E) · Dropdown for Bundle, report.html, GIF/MP4 & Session"
                : "Share Interactive Report (⇧⌘E) · Dropdown for PNG, GIF/MP4 & Session")
    }

    private func toolbarIcon(
        _ symbol: String,
        active: Bool,
        activeTint: Color = ParityTheme.textPrimary,
        badgeCount: Int = 0,
        accessibility: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        let semanticAccent: Color? = (activeTint == ParityTheme.textPrimary) ? nil : activeTint
        return Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(active ? activeTint : ParityTheme.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(active ? ParityTheme.activePillBG : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(
                                active ? (semanticAccent?.opacity(0.32) ?? ParityTheme.strongHairline) : Color.clear,
                                lineWidth: 0.6
                            )
                    )
                    .shadow(color: active && colorScheme == .light ? .black.opacity(0.08) : .clear, radius: 2, y: 1)
                    .animation(ParityMotion.micro, value: active)

                if badgeCount > 0 && !active {
                    Text("\(badgeCount)")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(ParityTheme.primaryActionInk)
                        .padding(.horizontal, 3.5)
                        .padding(.vertical, 1)
                        .background(ParityTheme.primaryActionFill)
                        .clipShape(Capsule())
                        .offset(x: 1, y: 0)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .animation(ParityMotion.micro, value: badgeCount > 0 && !active)
        }
        .buttonStyle(ParityTactileButtonStyle(
            kind: .ghost,
            cornerRadius: 6,
            accent: semanticAccent,
            scaleAmount: 0.91,
            active: active
        ))
        .accessibilityLabel(accessibility)
        .help(help)
    }

    // MARK: - Unobstructed GPU Viewport Stage

    private var viewportStage: some View {
        let showSplitHandle = viewModel.hasAnySource && viewModel.mode == .split && !viewModel.flickerEnabled
        let showSideLabels = viewModel.hasAnySource && viewModel.mode == .sideBySide

        return GeometryReader { geo in
            ZStack {
                ComparisonCanvasView(viewModel: viewModel)
                    .transaction { $0.animation = nil }

                if viewModel.hasAnySource {
                    splitHandleOverlay(in: geo.size)
                        .opacity(showSplitHandle ? 1 : 0)
                        .animation(ParityMotion.overlay, value: showSplitHandle)

                    sideBySideLabelsOverlay(in: geo.size)
                        .opacity(showSideLabels ? 1 : 0)
                        .animation(ParityMotion.overlay, value: showSideLabels)

                    // Canvas-anchored overlays track Metal geometry with zero elastic lag; only V-toggle fades.
                    ZStack {
                        ignoreRegionsOverlay(in: geo.size)
                        annotationsOverlay(in: geo.size)
                        measurementsOverlay(in: geo.size)
                    }
                    .transaction { $0.animation = nil }
                    .opacity(viewModel.showOverlays ? 1 : 0)
                    .allowsHitTesting(viewModel.showOverlays)
                    .animation(ParityMotion.overlay, value: viewModel.showOverlays)

                    viewportBottomHUD

                    if viewModel.loupeEnabled,
                       let sample = viewModel.loupeSample,
                       let cursor = viewModel.hoverViewportPoint {
                        PixelLoupeHUD(
                            sample: sample,
                            cursorPoint: cursor,
                            viewportSize: geo.size,
                            thresholdDeltaE: viewModel.diffThreshold,
                            isEngineerMode: viewModel.isEngineerMode
                        )
                        .transaction { $0.animation = nil }
                    }
                } else if viewModel.loadingActivity == nil {
                    WelcomeOverlayView(viewModel: viewModel)
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                }

                // Unified top banner stack (error, single-source notice, active tool hint) — never collides.
                topViewportBannerStack

                // Toast pill (animated bottom capsule)
                VStack {
                    Spacer()
                    if let toast = viewModel.toastMessage {
                        Text(toast)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(ParityTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(ParityTheme.elevatedBG)
                                    .shadow(color: .black.opacity(colorScheme == .light ? 0.12 : 0.4), radius: 10, y: 4)
                            )
                            .overlay(Capsule().strokeBorder(ParityTheme.strongHairline, lineWidth: 0.5))
                            .padding(.bottom, 62)
                            .transition(.opacity.combined(with: .offset(y: 8)))
                    }
                }
                .animation(ParityMotion.toast, value: viewModel.toastMessage)
                .allowsHitTesting(false)

                // Drag & drop target halo
                ZStack {
                    if isDropTargeted {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(ParityTheme.textPrimary.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(ParityTheme.subtleFill)
                            )
                            .padding(10)
                            .transition(.opacity)
                    }
                }
                .animation(ParityMotion.overlay, value: isDropTargeted)
                .allowsHitTesting(false)

                // Non-blocking studio loading HUD (Demo, HTML/URL, MP4, Session)
                ZStack {
                    if let activity = viewModel.loadingActivity {
                        StudioLoadingOverlay(
                            activity: activity,
                            onCancel: { viewModel.cancelActiveLoads() }
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.975)))
                    }
                }
                .animation(ParityMotion.toast, value: viewModel.loadingActivity)
            }
            .animation(ParityMotion.overlay, value: viewModel.hasAnySource)
            .animation(ParityMotion.overlay, value: viewModel.loadingActivity == nil)
            .onDrop(of: [.fileURL, .url, .image], isTargeted: $isDropTargeted) { providers, location in
                let slot: SourceSlot = location.x < geo.size.width * 0.5 ? .reference : .build
                loadDroppedProviders(providers, slot: slot)
                return true
            }
        }
        .clipped()
    }

    /// Signature Magnetic Optical Vernier Split Curtain:
    /// Pairs a crisp A ↔ B glass pill handle with a live calibrated readout riding the top of the divider.
    private func splitHandleOverlay(in size: CGSize) -> some View {
        let isHorizontal = viewModel.transform.splitOrientation == .horizontal
        let pct = Int((viewModel.transform.splitPosition * 100).rounded())
        let rawX = isHorizontal ? size.width * 0.5 : size.width * viewModel.transform.splitPosition
        let rawY = isHorizontal ? size.height * viewModel.transform.splitPosition : size.height * 0.5
        let x = min(max(rawX, 34), max(34, size.width - 34))
        var handleY = min(max(rawY, 18), max(18, size.height - 18))
        if viewModel.showOverlays && !isHorizontal {
            if let overlapping = viewModel.measurements.first(where: { m in
                let p1 = viewModel.imageUVToViewportPoint(m.startUV, in: size, sideBySideHalf: nil)
                let p2 = viewModel.imageUVToViewportPoint(m.endUV, in: size, sideBySideHalf: nil)
                let midX = (p1.x + p2.x) * 0.5
                let midY = (p1.y + p2.y) * 0.5
                let badgeY = midY < 24 ? midY + 14 : midY - 12
                return abs(midX - x) < 62 && (abs(midY - handleY) < 24 || abs(badgeY - handleY) < 28)
            }) {
                let p1 = viewModel.imageUVToViewportPoint(overlapping.startUV, in: size, sideBySideHalf: nil)
                let p2 = viewModel.imageUVToViewportPoint(overlapping.endUV, in: size, sideBySideHalf: nil)
                let midY = (p1.y + p2.y) * 0.5
                handleY = min(max(18, size.height - 64), midY + 26)
            }
        }
        let y = handleY
        let vernierX = min(max(rawX, 92), max(92, size.width - 92))
        let topBannerVisible = viewModel.errorMessage != nil
            || viewModel.isAnnotating
            || viewModel.isMeasuring
            || viewModel.isMasking
            || !viewModel.hasBothSources
        let showVernier = viewModel.hasBothSources && !isHorizontal && size.height > 260 && !topBannerVisible

        return ZStack {
            if showVernier {
                let offset = viewModel.transform.buildOffsetPixels
                let offsetPart: String = (offset != .zero)
                    ? String(format: " · %+.0f,%+.0fpx", offset.x, offset.y)
                    : ""
                let vernierText: String = viewModel.isEngineerMode
                    ? String(format: "%d%%%@ · ΔE %.1f", pct, offsetPart, viewModel.globalSummary.meanDeltaE)
                    : String(format: "%d%%%@", pct, offsetPart)
                Text(vernierText)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(ParityTheme.textPrimary)
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 3.5)
                    .background {
                        ZStack {
                            ParityMaterialBackdrop(material: .hudWindow, blendingMode: .withinWindow)
                            ParityTheme.hudGlassBG
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .shadow(color: .black.opacity(colorScheme == .light ? 0.10 : 0.48), radius: colorScheme == .light ? 5 : 10, y: colorScheme == .light ? 1.5 : 3)
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(ParityTheme.strongHairline, lineWidth: 0.6)
                    )
                    .position(x: vernierX, y: 24)
            }

            HStack(spacing: 5) {
                Text("A")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(ParityTheme.refAccent)
                Image(systemName: isHorizontal ? "chevron.up.chevron.down" : "chevron.left.chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(ParityTheme.textSecondary)
                Text("B")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(ParityTheme.buildAccent)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background {
                ZStack {
                    ParityMaterialBackdrop(material: .hudWindow, blendingMode: .withinWindow)
                    ParityTheme.hudGlassBG
                }
                .clipShape(Capsule())
                .shadow(color: .black.opacity(colorScheme == .light ? 0.11 : 0.50), radius: colorScheme == .light ? 5 : 10, y: colorScheme == .light ? 1.5 : 3)
            }
            .overlay(Capsule().strokeBorder(ParityTheme.strongHairline, lineWidth: 0.6))
            .position(x: x, y: y)
        }
        .transaction { $0.animation = nil }
        .allowsHitTesting(false)
    }

    private func sideBySideLabelsOverlay(in size: CGSize) -> some View {
        HStack {
            Text(viewModel.isEngineerMode ? "A · Ref" : "A · Original")
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(ParityTheme.refAccent)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(ParityTheme.elevatedBG.opacity(0.92))
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
            Spacer()
            Text(viewModel.isEngineerMode ? "B · Build" : "B · Updated")
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(ParityTheme.buildAccent)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(ParityTheme.elevatedBG.opacity(0.92))
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .frame(maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }

    private var topViewportBannerStack: some View {
        let toolHintActive = viewModel.hasAnySource && (viewModel.isAnnotating || viewModel.isMeasuring || viewModel.isMasking)
        let missingSecondSource = viewModel.hasAnySource && !viewModel.hasBothSources && viewModel.loadingActivity == nil

        return VStack(spacing: 6) {
            if let err = viewModel.errorMessage {
                HStack(spacing: 8) {
                    Circle().fill(ParityTheme.statusBad).frame(width: 6, height: 6)
                    Text(err)
                        .font(.system(size: 11.5))
                        .foregroundStyle(ParityTheme.textPrimary)
                        .lineLimit(2)
                    Button {
                        viewModel.errorMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(ParityTheme.textSecondary)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 5, scaleAmount: 0.88))
                    .accessibilityLabel("Dismiss Error")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(ParityTheme.elevatedBG)
                        .shadow(color: .black.opacity(colorScheme == .light ? 0.12 : 0.4), radius: 8, y: 3)
                )
                .overlay(Capsule().strokeBorder(ParityTheme.strongHairline, lineWidth: 0.5))
                .transition(.opacity.combined(with: .offset(y: -8)))
            }

            if toolHintActive {
                let hintDot: Color = viewModel.isAnnotating
                    ? ParityTheme.statusBad
                    : (viewModel.isMasking ? ParityTheme.textSecondary : ParityTheme.refAccent)
                let hintText: String = viewModel.isAnnotating
                    ? (viewModel.isEngineerMode ? "Drag to annotate defect · Esc to exit" : "Drag to highlight a difference · Esc to exit")
                    : (viewModel.isMasking
                        ? "Drag to mask dynamic area (clock, ad, cursor) from diff · Esc to exit"
                        : (viewModel.isEngineerMode ? "Drag caliper to measure px · Shift locks axis · Esc to exit" : "Drag to measure distance in px · Shift locks axis · Esc to exit"))

                HStack(spacing: 6) {
                    Circle()
                        .fill(hintDot)
                        .frame(width: 5.5, height: 5.5)
                    Text(hintText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ParityTheme.textPrimary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(ParityTheme.elevatedBG.opacity(0.95)))
                .overlay(Capsule().strokeBorder(ParityTheme.strongHairline, lineWidth: 0.5))
                .transition(.opacity.combined(with: .offset(y: -6)))
                .allowsHitTesting(false)
            } else if missingSecondSource {
                let missingSlot: SourceSlot = (viewModel.sourceA.kind == .empty) ? .reference : .build
                let missingLabel = viewModel.isEngineerMode
                    ? missingSlot.label
                    : (missingSlot == .reference ? "Original (A)" : "Updated (B)")
                let missingTab = viewModel.isEngineerMode ? (missingSlot == .reference ? 2 : 0) : 2
                Button {
                    viewModel.openPicker(for: missingSlot, tab: missingTab)
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(missingSlot == .reference ? ParityTheme.refAccent : ParityTheme.buildAccent)
                            .frame(width: 5.5, height: 5.5)
                        Text("Add \(missingLabel) (\(missingSlot == .reference ? "⌘O" : "⇧⌘O")) or drop onto canvas to compare")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(ParityTheme.textPrimary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(ParityTheme.elevatedBG.opacity(0.95)))
                    .overlay(Capsule().strokeBorder(ParityTheme.strongHairline, lineWidth: 0.5))
                }
                .buttonStyle(ParityTactileButtonStyle(
                    kind: .surface,
                    cornerRadius: 14,
                    accent: missingSlot == .reference ? ParityTheme.refAccent : ParityTheme.buildAccent,
                    scaleAmount: 0.975,
                    isCapsule: true
                ))
                .transition(.opacity.combined(with: .offset(y: -6)))
            }

            Spacer()
        }
        .padding(.top, 12)
        .animation(ParityMotion.toast, value: viewModel.errorMessage)
        .animation(ParityMotion.toast, value: toolHintActive)
        .animation(ParityMotion.toast, value: missingSecondSource)
    }

    private var viewportBottomHUD: some View {
        VStack(spacing: 8) {
            Spacer()

            HStack(alignment: .bottom, spacing: 10) {
                contextualModeHUD
                Spacer(minLength: 8)
                if !viewModel.showOverlays || viewModel.transform.buildOffsetPixels != .zero {
                    HStack(spacing: 8) {
                        if !viewModel.showOverlays {
                            Text("Overlays hidden (V)")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(ParityTheme.textTertiary)
                        }
                        if viewModel.transform.buildOffsetPixels != .zero {
                            Text(String(format: "offset %+.0f, %+.0fpx", viewModel.transform.buildOffsetPixels.x, viewModel.transform.buildOffsetPixels.y))
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(ParityTheme.buildAccent)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background {
                        ZStack {
                            ParityMaterialBackdrop(material: .hudWindow, blendingMode: .withinWindow)
                            ParityTheme.hudGlassBG
                        }
                        .clipShape(Capsule())
                    }
                    .overlay(Capsule().strokeBorder(ParityTheme.hairline, lineWidth: 0.6))
                }
            }
            .padding(.horizontal, 14)

            // Centered Floating Translucent Apple Tool HUD (Preview / Freeform / Pro Apps pattern)
            floatingCanvasToolHUD
                .padding(.bottom, 12)
        }
    }

    private var floatingCanvasToolHUD: some View {
        HStack(spacing: 2) {
            hudToolButton(
                "magnifyingglass",
                label: "Loupe",
                active: viewModel.loupeEnabled,
                accent: ParityTheme.refAccent,
                textAccent: ParityTheme.refAccentText,
                help: viewModel.isEngineerMode ? "8× Pixel Loupe (Z)" : "Zoom Loupe (Z)"
            ) {
                viewModel.loupeEnabled.toggle()
            }

            hudToolButton(
                "ruler",
                label: viewModel.isEngineerMode ? "Caliper" : "Measure",
                active: viewModel.isMeasuring,
                accent: ParityTheme.refAccent,
                textAccent: ParityTheme.refAccentText,
                help: viewModel.isEngineerMode ? "Pixel Caliper (M · Shift locks axis)" : "Measure Distance (M · Shift locks axis)"
            ) {
                viewModel.isMeasuring.toggle()
            }

            hudToolButton(
                "viewfinder",
                label: viewModel.isEngineerMode ? "Annotate" : "Comment",
                active: viewModel.isAnnotating,
                accent: ParityTheme.statusBad,
                help: viewModel.isEngineerMode ? "Annotate Defect Box (A)" : "Highlight & Comment (A)"
            ) {
                viewModel.isAnnotating.toggle()
            }

            if viewModel.isEngineerMode {
                hudToolButton(
                    "rectangle.dashed",
                    label: viewModel.ignoreRegions.isEmpty ? "Mask" : "Mask (\(viewModel.ignoreRegions.count))",
                    active: viewModel.isMasking,
                    accent: ParityTheme.refAccent,
                    textAccent: ParityTheme.refAccentText,
                    help: "Draw Ignore Mask Region (G)"
                ) {
                    viewModel.isMasking.toggle()
                }
            }

            Rectangle()
                .fill(ParityTheme.hairline)
                .frame(width: 0.5, height: 14)
                .padding(.horizontal, 3)

            if viewModel.isEngineerMode {
                hudToolButton(
                    "bolt.horizontal",
                    label: "Flicker",
                    active: viewModel.flickerEnabled,
                    accent: ParityTheme.buildAccent,
                    help: "Flicker A ↔ B (F)"
                ) {
                    viewModel.flickerEnabled.toggle()
                }
                .disabled(!viewModel.hasBothSources)
                .opacity(viewModel.hasBothSources ? 1 : 0.38)
            }

            hudToolButton(
                viewModel.isRecordingLive ? "record.circle.fill" : "film",
                label: viewModel.isRecordingLive ? "Rec" : "Motion",
                active: viewModel.showMotionBar || viewModel.isRecordingLive,
                accent: viewModel.isRecordingLive ? ParityTheme.statusBad : ParityTheme.refAccent,
                textAccent: viewModel.isRecordingLive ? ParityTheme.statusBad : ParityTheme.refAccentText,
                help: viewModel.isEngineerMode ? "Show / Hide 120Hz Motion Timeline" : "Show / Hide Motion Timeline"
            ) {
                viewModel.showMotionBar.toggle()
            }

            Rectangle()
                .fill(ParityTheme.hairline)
                .frame(width: 0.5, height: 14)
                .padding(.horizontal, 3)

            HStack(spacing: 4) {
                Text(String(format: "%.0f%%", viewModel.transform.zoom * 100))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(ParityTheme.textSecondary)
                if viewModel.transform.zoom > 1.02 || viewModel.transform.pan != .zero {
                    Button {
                        viewModel.resetView()
                    } label: {
                        Text("Fit")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(ParityTheme.refAccentText)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 5, accent: ParityTheme.refAccent, scaleAmount: 0.92, allowOuterRecoil: false))
                }
            }
            .padding(.horizontal, 6)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4.5)
        .background {
            ZStack {
                ParityMaterialBackdrop(material: .hudWindow, blendingMode: .withinWindow)
                ParityTheme.hudGlassBG
            }
            .clipShape(Capsule(style: .continuous))
            .shadow(color: .black.opacity(colorScheme == .light ? 0.10 : 0.50), radius: colorScheme == .light ? 6 : 16, y: colorScheme == .light ? 2 : 5)
        }
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(ParityTheme.strongHairline, lineWidth: 0.65)
        )
    }

    private func hudToolButton(
        _ symbol: String,
        label: String,
        active: Bool,
        accent: Color,
        textAccent: Color? = nil,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        let fg = textAccent ?? accent
        return Button(action: action) {
            HStack(spacing: 4.5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                Text(label)
                    .font(.system(size: 11, weight: active ? .semibold : .medium))
            }
            .foregroundStyle(active ? fg : ParityTheme.textSecondary)
            .padding(.horizontal, 8.5)
            .padding(.vertical, 5)
            .background(active ? accent.opacity(colorScheme == .light ? 0.13 : 0.18) : Color.clear)
            .clipShape(Capsule(style: .continuous))
            .animation(ParityMotion.micro, value: active)
        }
        .buttonStyle(ParityTactileButtonStyle(
            kind: .ghost,
            cornerRadius: 12,
            accent: accent,
            scaleAmount: 0.94,
            active: active,
            isCapsule: true,
            allowOuterRecoil: false
        ))
        .help(help)
    }

    /// Contextual on-canvas quick control strip: only surfaces the exact live parameter for Onion, Heatmap, Flicker, or CVD mode.
    @ViewBuilder
    private var contextualModeHUD: some View {
        let hasModeControl = viewModel.hasBothSources && (
            viewModel.flickerEnabled
            || viewModel.mode == .onionSkin
            || viewModel.mode == .diffHeatmap
            || viewModel.colorBlindnessMode != .none
        )

        if hasModeControl {
            HStack(spacing: 8) {
                if viewModel.flickerEnabled {
                    Text("Flicker")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ParityTheme.buildAccent)
                    Slider(value: $viewModel.flickerHz, in: 1.0...10.0)
                        .controlSize(.mini)
                        .tint(ParityTheme.textPrimary)
                        .frame(width: 72)
                    Text(String(format: "%.1f Hz", viewModel.flickerHz))
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(ParityTheme.textPrimary)
                } else if viewModel.mode == .onionSkin {
                    Text("Opacity")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(ParityTheme.textSecondary)
                    Slider(value: $viewModel.onionOpacity, in: 0...1)
                        .controlSize(.mini)
                        .tint(ParityTheme.textPrimary)
                        .frame(width: 74)
                    Text("\(Int(viewModel.onionOpacity * 100))%")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(ParityTheme.textPrimary)
                        .frame(width: 30, alignment: .trailing)

                    if viewModel.isEngineerMode {
                        Rectangle()
                            .fill(ParityTheme.hairline)
                            .frame(width: 0.5, height: 12)

                        Button {
                            viewModel.onionStyle = (viewModel.onionStyle == .normal) ? .difference : .normal
                        } label: {
                            Text(viewModel.onionStyle == .normal ? "Alpha" : "Diff")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(ParityTheme.textPrimary)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 2)
                                .background(ParityTheme.subtleFill)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                        .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 4, scaleAmount: 0.94, allowOuterRecoil: false))
                    }
                } else if viewModel.mode == .diffHeatmap {
                    if viewModel.isEngineerMode {
                        Text("ΔE")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(ParityTheme.textSecondary)
                        Slider(value: $viewModel.diffThreshold, in: 0.0...20.0)
                            .controlSize(.mini)
                            .tint(ParityTheme.textPrimary)
                            .frame(width: 68)
                        Text(String(format: "%.1f", viewModel.diffThreshold))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(ParityTheme.textPrimary)
                            .frame(width: 24, alignment: .trailing)

                        Rectangle()
                            .fill(ParityTheme.hairline)
                            .frame(width: 0.5, height: 12)

                        // Perceptual heatmap ΔE scale bar matching ParityShaders.msl heatmapRamp 1:1 (0 → 60)
                        HStack(spacing: 4) {
                            Text("0")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(ParityTheme.textTertiary)
                            LinearGradient(
                                stops: [
                                    .init(color: Color(red: 0.10, green: 0.65, blue: 0.95), location: 0.00),
                                    .init(color: Color(red: 0.22, green: 0.90, blue: 0.75), location: 0.35),
                                    .init(color: Color(red: 0.98, green: 0.75, blue: 0.10), location: 0.70),
                                    .init(color: Color(red: 1.00, green: 0.15, blue: 0.22), location: 1.00)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: 52, height: 5)
                            .clipShape(Capsule())
                            Text("60")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(ParityTheme.textTertiary)
                        }
                    } else {
                        Text("Sensitivity")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(ParityTheme.textSecondary)
                        HStack(spacing: 2) {
                            ForEach(SensitivityPreset.allCases) { preset in
                                let active = SensitivityPreset.nearest(for: viewModel.diffThreshold) == preset
                                Button {
                                    viewModel.diffThreshold = preset.thresholdDeltaE
                                } label: {
                                    Text(preset.title)
                                        .font(.system(size: 9.5, weight: active ? .semibold : .regular))
                                        .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(active ? ParityTheme.activePillBG : Color.clear)
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                }
                                .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 4, active: active))
                            }
                        }
                        .padding(1.5)
                        .background(ParityTheme.subtleFill)
                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))

                        Rectangle()
                            .fill(ParityTheme.hairline)
                            .frame(width: 0.5, height: 12)

                        HStack(spacing: 4) {
                            Text("Subtle")
                                .font(.system(size: 9))
                                .foregroundStyle(ParityTheme.textTertiary)
                            LinearGradient(
                                stops: [
                                    .init(color: Color(red: 0.10, green: 0.65, blue: 0.95), location: 0.00),
                                    .init(color: Color(red: 0.22, green: 0.90, blue: 0.75), location: 0.35),
                                    .init(color: Color(red: 0.98, green: 0.75, blue: 0.10), location: 0.70),
                                    .init(color: Color(red: 1.00, green: 0.15, blue: 0.22), location: 1.00)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: 44, height: 5)
                            .clipShape(Capsule())
                            Text("Major")
                                .font(.system(size: 9))
                                .foregroundStyle(ParityTheme.textTertiary)
                        }
                    }
                }

                if viewModel.colorBlindnessMode != .none {
                    if viewModel.flickerEnabled || viewModel.mode == .onionSkin || viewModel.mode == .diffHeatmap {
                        Rectangle()
                            .fill(ParityTheme.hairline)
                            .frame(width: 0.5, height: 12)
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "eye")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(ParityTheme.buildAccent)
                        Text(viewModel.colorBlindnessMode.shortTitle)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(ParityTheme.textPrimary)
                        Button {
                            viewModel.colorBlindnessMode = .none
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(ParityTheme.textSecondary)
                                .frame(width: 14, height: 14)
                        }
                        .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 4, scaleAmount: 0.88, allowOuterRecoil: false))
                        .accessibilityLabel("Disable Color Vision Simulation")
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .background {
                ZStack {
                    ParityMaterialBackdrop(material: .hudWindow, blendingMode: .withinWindow)
                    ParityTheme.hudGlassBG
                }
                .clipShape(Capsule())
                .shadow(color: .black.opacity(colorScheme == .light ? 0.12 : 0.42), radius: 12, y: 4)
            }
            .overlay(Capsule().strokeBorder(ParityTheme.strongHairline, lineWidth: 0.6))
            .transition(.opacity.combined(with: .offset(y: 4)))
        }
    }

    private func ignoreRegionsOverlay(in size: CGSize) -> some View {
        let halves: [Int?] = (viewModel.mode == .sideBySide) ? [0, 1] : [nil]
        let contentSize = viewModel.transform.contentPixelSize(referenceSize: viewModel.activeReferencePixelSize)
        let allowTap = !viewModel.isAnnotating && !viewModel.isMeasuring && !viewModel.isMasking

        return ZStack {
            if !viewModel.ignoreRegions.isEmpty || viewModel.draftIgnoreRect != nil {
                ForEach(Array(halves.enumerated()), id: \.offset) { _, half in
                    ZStack {
                        ForEach(viewModel.ignoreRegions) { region in
                            let rect = viewModel.imageRectToViewportRect(region.rect, in: size, sideBySideHalf: half)
                            let badgeInside = rect.minY < 24

                            ZStack(alignment: .topLeading) {
                                // Subtle diagonal hatched exclusion zone
                                Canvas { ctx, sz in
                                    var path = Path()
                                    let step: CGFloat = 8
                                    var x: CGFloat = -sz.height
                                    while x < sz.width + sz.height {
                                        path.move(to: CGPoint(x: x, y: sz.height))
                                        path.addLine(to: CGPoint(x: x + sz.height, y: 0))
                                        x += step
                                    }
                                    ctx.stroke(path, with: .color(ParityTheme.textSecondary.opacity(0.28)), lineWidth: 0.8)
                                }
                                .background(ParityTheme.canvasBG.opacity(0.22))
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .strokeBorder(ParityTheme.textSecondary.opacity(0.75), style: StrokeStyle(lineWidth: 1.0, dash: [4, 3]))
                                )
                                .allowsHitTesting(false)

                                HStack(spacing: 3) {
                                    Image(systemName: "eye.slash")
                                        .font(.system(size: 8, weight: .semibold))
                                    Text(region.label)
                                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                    if allowTap {
                                        Button {
                                            viewModel.deleteIgnoreRegion(region.id)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 7.5, weight: .bold))
                                                .frame(width: 12, height: 12)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .foregroundStyle(ParityTheme.textPrimary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(ParityTheme.elevatedBG.opacity(0.95))
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(ParityTheme.strongHairline, lineWidth: 0.5))
                                .offset(x: badgeInside ? 4 : -1, y: badgeInside ? 4 : -19)
                            }
                            .frame(width: max(6, rect.width), height: max(6, rect.height))
                            .position(x: rect.midX, y: rect.midY)
                        }

                        if let draft = viewModel.draftIgnoreRect, !draft.isEmpty {
                            let rect = viewModel.imageRectToViewportRect(draft, in: size, sideBySideHalf: half)
                            let pixelRect = draft.pixelRect(in: contentSize)

                            ZStack(alignment: .bottomTrailing) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(ParityTheme.textSecondary.opacity(0.12))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .strokeBorder(ParityTheme.textPrimary.opacity(0.85), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                                    )

                                Text("Mask \(pixelRect.width)×\(pixelRect.height)")
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(ParityTheme.textPrimary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(ParityTheme.elevatedBG)
                                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(ParityTheme.strongHairline, lineWidth: 0.5))
                                    .offset(y: rect.maxY + 22 > size.height ? -4 : 18)
                            }
                            .frame(width: max(2, rect.width), height: max(2, rect.height))
                            .position(x: rect.midX, y: rect.midY)
                            .allowsHitTesting(false)
                        }
                    }
                    .mask(halfClipMask(half: half, in: size))
                }
            }
        }
    }

    private func annotationsOverlay(in size: CGSize) -> some View {
        let halves: [Int?] = (viewModel.mode == .sideBySide) ? [0, 1] : [nil]
        let contentSize = viewModel.transform.contentPixelSize(referenceSize: viewModel.activeReferencePixelSize)
        let allowBadgeTap = !viewModel.isAnnotating && !viewModel.isMeasuring && !viewModel.isMasking

        return ZStack {
            ForEach(Array(halves.enumerated()), id: \.offset) { _, half in
                ZStack {
                    ForEach(viewModel.annotations) { item in
                        let rect = viewModel.imageRectToViewportRect(item.rect, in: size, sideBySideHalf: half)
                        let isSelected = viewModel.selectedAnnotationID == item.id
                        let strokeTint = ParityTheme.color(for: item.severity)
                        let badgeFill = ParityTheme.badgeFill(for: item.severity)
                        let badgeInside = rect.minY < 24

                        ZStack(alignment: .topLeading) {
                            // Strictly hollow non-blocking stroke so canvas drags (Split, Caliper, Pan) work seamlessly inside boxes.
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(strokeTint.opacity(isSelected ? 1.0 : 0.78), lineWidth: isSelected ? 2.0 : 1.25)
                                .allowsHitTesting(false)

                            Text("\(item.index)")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(Color.white)
                                .frame(minWidth: 16, minHeight: 16)
                                .background(badgeFill)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .offset(x: badgeInside ? 4 : -1, y: badgeInside ? 4 : -19)
                                .contentShape(Rectangle())
                                .allowsHitTesting(allowBadgeTap)
                                .onTapGesture {
                                    viewModel.focusAnnotation(item)
                                }
                        }
                        .frame(width: max(4, rect.width), height: max(4, rect.height))
                        .position(x: rect.midX, y: rect.midY)
                    }

                    if let draft = viewModel.draftAnnotationRect, !draft.isEmpty {
                        let rect = viewModel.imageRectToViewportRect(draft, in: size, sideBySideHalf: half)
                        let pixelRect = draft.pixelRect(in: contentSize)

                        ZStack(alignment: .bottomTrailing) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(ParityTheme.textPrimary, style: StrokeStyle(lineWidth: 1.25, dash: [4, 4]))

                            Text("\(pixelRect.width)×\(pixelRect.height)")
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(ParityTheme.primaryActionInk)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(ParityTheme.primaryActionFill)
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                .offset(y: rect.maxY + 22 > size.height ? -4 : 18)
                        }
                        .frame(width: max(2, rect.width), height: max(2, rect.height))
                        .position(x: rect.midX, y: rect.midY)
                        .allowsHitTesting(false)
                    }
                }
                .mask(halfClipMask(half: half, in: size))
            }
        }
    }

    /// Precision architectural caliper lines with perpendicular end-ticks and pixel badge.
    private func measurementsOverlay(in size: CGSize) -> some View {
        let allItems = viewModel.measurements + (viewModel.draftMeasurement.map { [$0] } ?? [])
        let contentSize = viewModel.transform.contentPixelSize(referenceSize: viewModel.activeReferencePixelSize)
        let halves: [Int?] = (viewModel.mode == .sideBySide) ? [0, 1] : [nil]

        return ZStack {
            if !allItems.isEmpty {
                ForEach(Array(halves.enumerated()), id: \.offset) { _, half in
                    ZStack {
                        Canvas { ctx, _ in
                            for m in allItems {
                                let p1 = viewModel.imageUVToViewportPoint(m.startUV, in: size, sideBySideHalf: half)
                                let p2 = viewModel.imageUVToViewportPoint(m.endUV, in: size, sideBySideHalf: half)

                                var path = Path()
                                path.move(to: p1)
                                path.addLine(to: p2)

                                let dx = p2.x - p1.x
                                let dy = p2.y - p1.y
                                let len = max(1, hypot(dx, dy))
                                let nx = -dy / len * 5.0
                                let ny = dx / len * 5.0

                                path.move(to: CGPoint(x: p1.x - nx, y: p1.y - ny))
                                path.addLine(to: CGPoint(x: p1.x + nx, y: p1.y + ny))
                                path.move(to: CGPoint(x: p2.x - nx, y: p2.y - ny))
                                path.addLine(to: CGPoint(x: p2.x + nx, y: p2.y + ny))

                                ctx.stroke(path, with: .color(ParityTheme.refAccent), lineWidth: 1.5)
                            }
                        }
                        .allowsHitTesting(false)

                        ForEach(allItems) { m in
                            let p1 = viewModel.imageUVToViewportPoint(m.startUV, in: size, sideBySideHalf: half)
                            let p2 = viewModel.imageUVToViewportPoint(m.endUV, in: size, sideBySideHalf: half)
                            let pm = m.pixelMetrics(in: contentSize)
                            let halfMinX: CGFloat = (half == 1) ? size.width * 0.5 + 36 : 36
                            let halfMaxX: CGFloat = (half == 0) ? size.width * 0.5 - 36 : size.width - 36
                            let clampedX = min(max((p1.x + p2.x) * 0.5, halfMinX), max(halfMinX, halfMaxX))
                            let rawMidY = (p1.y + p2.y) * 0.5
                            let rawBadgeY = rawMidY < 24 ? rawMidY + 14 : rawMidY - 12
                            let clampedY = min(max(rawBadgeY, 18), max(18, size.height - 18))

                            Text(pm.compactBadge)
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(ParityTheme.badgeFill(for: .spacing))
                                .clipShape(Capsule())
                                .position(x: clampedX, y: clampedY)
                                .allowsHitTesting(false)
                        }
                    }
                    .mask(halfClipMask(half: half, in: size))
                }
            }
        }
    }

    @ViewBuilder
    private func halfClipMask(half: Int?, in size: CGSize) -> some View {
        if let half {
            Rectangle()
                .frame(width: size.width * 0.5, height: size.height)
                .position(
                    x: half == 0 ? size.width * 0.25 : size.width * 0.75,
                    y: size.height * 0.5
                )
        } else {
            Rectangle()
        }
    }

    private func loadDroppedProviders(_ providers: [NSItemProvider], slot: SourceSlot) {
        Task { @MainActor in
            var fileURLs: [URL] = []
            var webURLs: [URL] = []

            for provider in providers {
                if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
                   let url = await Self.extractURL(from: provider, typeID: UTType.fileURL.identifier) {
                    fileURLs.append(url)
                } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                          let url = await Self.extractURL(from: provider, typeID: UTType.url.identifier) {
                    if url.isFileURL {
                        fileURLs.append(url)
                    } else if url.scheme == "http" || url.scheme == "https" {
                        webURLs.append(url)
                    }
                }
            }

            if !fileURLs.isEmpty {
                viewModel.handleDroppedURLs(fileURLs, preferredSlot: slot)
                return
            }

            if let firstWeb = webURLs.first {
                await viewModel.loadWebURL(firstWeb.absoluteString, for: slot, preset: viewModel.devicePreset)
                return
            }

            // Fallback: direct image drop (e.g. dragged image from Safari / Figma / Preview)
            for provider in providers where provider.canLoadObject(ofClass: NSImage.self) {
                if let tiffData = await Self.extractImageData(from: provider),
                   let image = NSImage(data: tiffData) {
                    viewModel.handleDroppedImage(image, preferredSlot: slot)
                    return
                }
            }
        }
    }

    private static func extractURL(from provider: NSItemProvider, typeID: String) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: typeID, options: nil) { item, _ in
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    continuation.resume(returning: url)
                } else if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let str = item as? String, let url = URL(string: str) {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func extractImageData(from provider: NSItemProvider) async -> Data? {
        await withCheckedContinuation { continuation in
            provider.loadObject(ofClass: NSImage.self) { obj, _ in
                let data = (obj as? NSImage)?.tiffRepresentation
                continuation.resume(returning: data)
            }
        }
    }
}

private struct ExportSplitPill: View {
    @Bindable var viewModel: ParityViewModel
    let isPrimary: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    @State private var hoverMenu = false
    @State private var isMainPressed = false
    @State private var recoilActive = false
    @State private var recoilToken: Int = 0

    private var effectiveHover: Bool { isEnabled && isHovered }
    private var effectivePressed: Bool { isEnabled && isMainPressed }
    private var effectiveRecoil: Bool { isEnabled && (isMainPressed || recoilActive) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        let outerShape = RoundedRectangle(cornerRadius: 8.25, style: .continuous)
        let fg: Color = isPrimary ? ParityTheme.primaryActionInk : ParityTheme.textPrimary
        let bg: Color = isPrimary ? ParityTheme.primaryActionFill : ParityTheme.elevatedBG
        let ringOpacity: Double = effectiveRecoil
            ? (colorScheme == .light ? 0.45 : 0.65)
            : (effectiveHover ? (colorScheme == .light ? 0.24 : 0.34) : 0.0)
        let ringPad: CGFloat = (recoilActive && !effectivePressed) ? -3.0 : -2.25

        HStack(spacing: 0) {
            Button {
                if viewModel.isEngineerMode {
                    viewModel.copyAIPromptToClipboard()
                } else {
                    viewModel.exportVisualReportWithSavePanel()
                }
            } label: {
                HStack(spacing: 4.5) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(viewModel.isEngineerMode ? "Export" : "Share")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(fg)
                .padding(.leading, 9)
                .padding(.trailing, 6)
                .frame(height: 25)
                .background(
                    effectivePressed
                        ? (isPrimary
                            ? (colorScheme == .dark ? Color.black.opacity(0.11) : Color.white.opacity(0.14))
                            : ParityTheme.pressBG)
                        : Color.clear
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(PressTrackingButtonStyle(isPressed: $isMainPressed))

            Rectangle()
                .fill(isPrimary ? ParityTheme.primaryActionInk.opacity(0.22) : ParityTheme.hairline)
                .frame(width: 0.5, height: 13)

            ZStack {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(fg)
                    .allowsHitTesting(false)

                Menu {
                    if viewModel.isEngineerMode {
                        Button("Copy AI Diff Prompt (⌘E)") {
                            viewModel.copyAIPromptToClipboard()
                        }
                        Button("Export Bundle + report.html (⇧⌘E)…") {
                            viewModel.exportBundleWithSavePanel()
                        }
                    } else {
                        Button("Export Visual Report (⇧⌘E)…") {
                            viewModel.exportVisualReportWithSavePanel()
                        }
                        Button("Save Comparison PNG (⌘S)…") {
                            viewModel.saveRenderedViewPNG()
                        }
                    }
                    Divider()
                    Button("Copy Comparison Image (⌥⌘C)") {
                        viewModel.copyRenderedViewToClipboard()
                    }
                    if viewModel.isEngineerMode {
                        Button("Save Rendered View PNG (⌘S)…") {
                            viewModel.saveRenderedViewPNG()
                        }
                    }
                    Button("Export Animated GIF…") {
                        viewModel.exportAnimatedComparison(asGIF: true)
                    }
                    .disabled(!viewModel.hasBothSources || viewModel.isExportingMedia)
                    Button("Export Animated MP4…") {
                        viewModel.exportAnimatedComparison(asGIF: false)
                    }
                    .disabled(!viewModel.hasBothSources || viewModel.isExportingMedia)
                    Divider()
                    Button(viewModel.isEngineerMode ? "Save .parity Session (⇧⌘S)…" : "Save Comparison (⇧⌘S)…") {
                        viewModel.saveSessionWithPanel()
                    }
                    Button(viewModel.isEngineerMode ? "Open .parity Session (⌥⌘O)…" : "Open Saved Comparison (⌥⌘O)…") {
                        viewModel.openSessionWithPanel()
                    }
                    Divider()
                    Button("Close Session") {
                        viewModel.closeSession()
                    }
                } label: {
                    Color.clear.frame(width: 22, height: 25)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .opacity(0.02)
            }
            .frame(width: 22, height: 25)
            .background(
                hoverMenu && isEnabled
                    ? (isPrimary
                        ? (colorScheme == .dark ? Color.black.opacity(0.10) : Color.white.opacity(0.14))
                        : ParityTheme.hoverBG)
                    : Color.clear
            )
            .onHover { hoverMenu = $0 }
        }
        .background(bg)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                isPrimary
                    ? (colorScheme == .dark
                        ? Color.black.opacity(effectiveHover ? 0.16 : 0)
                        : Color.white.opacity(effectiveHover ? 0.24 : 0))
                    : (effectiveHover ? ParityTheme.strongHairline : ParityTheme.hairline),
                lineWidth: isPrimary ? 0.75 : 0.65
            )
            .allowsHitTesting(false)
        )
        .overlay(
            outerShape
                .strokeBorder(
                    ParityTheme.primaryActionFill.opacity(ringOpacity),
                    lineWidth: effectiveRecoil ? 1.25 : 1.0
                )
                .padding(ringPad)
                .allowsHitTesting(false)
        )
        .scaleEffect(effectivePressed && !ParityMotion.reduceMotion ? 0.968 : 1.0)
        .offset(y: effectivePressed && !ParityMotion.reduceMotion ? 0.75 : 0)
        .animation(ParityMotion.press, value: effectivePressed)
        .animation(ParityMotion.hover, value: effectiveHover)
        .animation(ParityMotion.hover, value: recoilActive)
        .animation(ParityMotion.hover, value: hoverMenu)
        .animation(ParityMotion.micro, value: isPrimary)
        .onHover { isHovered = $0 }
        .onChange(of: isMainPressed) { wasPressed, nowPressed in
            guard isEnabled else { return }
            if nowPressed && !wasPressed {
                recoilToken += 1
                recoilActive = true
                ParityHaptics.tap()
            } else if !nowPressed && wasPressed {
                let token = recoilToken
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(130))
                    if recoilToken == token {
                        withAnimation(ParityMotion.hover) {
                            recoilActive = false
                        }
                    }
                }
            }
        }
    }
}

private struct PressTrackingButtonStyle: ButtonStyle {
    @Binding var isPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, newValue in
                isPressed = newValue
            }
    }
}
