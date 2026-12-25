import AppKit
import ParityCore
import SwiftUI

struct SourcePickerSheet: View {
    @Bindable var viewModel: ParityViewModel
    let slot: SourceSlot
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var pickerTabNS
    @Namespace private var schemeNS

    @State private var selectedTab: PickerTab
    @State private var urlInput: String
    @State private var figmaURLInput: String = ""
    @State private var figmaScale: Double = 2.0
    @State private var selectedPreset: DevicePreset = .iphonePro
    @State private var autoTrimWindow: Bool = true
    @State private var searchQuery: String = ""

    init(viewModel: ParityViewModel, slot: SourceSlot) {
        self.viewModel = viewModel
        self.slot = slot
        let initialTab: PickerTab = {
            if let preferred = viewModel.preferredPickerTab {
                switch preferred {
                case 0: return .liveWindow
                case 1: return .webURL
                case 2: return .file
                case 3: return .figma
                default: break
                }
            }
            return viewModel.isEngineerMode ? .liveWindow : .file
        }()
        _selectedTab = State(initialValue: initialTab)
        _urlInput = State(initialValue: viewModel.isEngineerMode ? "http://localhost:3000" : "")
    }

    private let quickLocalURLs = [
        "http://localhost:3000",
        "http://localhost:5173",
        "http://localhost:8080",
        "http://localhost:4321"
    ]

    enum PickerTab: String, CaseIterable, Identifiable {
        case liveWindow = "Window"
        case webURL = "URL"
        case figma = "Figma"
        case file = "File"
        var id: String { rawValue }
    }

    private var orderedTabs: [PickerTab] {
        viewModel.isEngineerMode
            ? [.liveWindow, .webURL, .figma, .file]
            : [.file, .webURL, .liveWindow, .figma]
    }

    private func tabTitle(_ tab: PickerTab) -> String {
        if !viewModel.isEngineerMode && tab == .webURL {
            return "Webpage"
        }
        return tab.rawValue
    }

    private var sheetSlotTitle: String {
        if viewModel.isEngineerMode {
            return "Choose \(slot.label)"
        }
        return slot == .reference ? "Choose Original (A)" : "Choose Updated (B)"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 7) {
                    Circle()
                        .fill(slot == .reference ? ParityTheme.refAccent : ParityTheme.buildAccent)
                        .frame(width: 7, height: 7)
                    Text(sheetSlotTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(ParityTheme.textPrimary)
                }

                Spacer()

                HStack(spacing: 2) {
                    ForEach(orderedTabs) { tab in
                        let active = selectedTab == tab
                        Button {
                            withAnimation(ParityMotion.tab) {
                                selectedTab = tab
                                viewModel.pickerErrorMessage = nil
                            }
                        } label: {
                            Text(tabTitle(tab))
                                .font(.system(size: 11.5, weight: active ? .medium : .regular))
                                .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 4.5)
                                .background {
                                    if active {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(ParityTheme.activePillBG)
                                            .shadow(color: colorScheme == .light ? .black.opacity(0.08) : .clear, radius: 1.5, y: 1)
                                            .matchedGeometryEffect(id: "pickerTabPill", in: pickerTabNS)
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
                    viewModel.pickerErrorMessage = nil
                    viewModel.pickingSlot = nil
                } label: {
                    Text("Cancel")
                        .font(.system(size: 12))
                        .foregroundStyle(ParityTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
                .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 6, scaleAmount: 0.95))
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background {
                ZStack {
                    ParityMaterialBackdrop(material: .headerView, blendingMode: .withinWindow)
                    ParityTheme.chromeBG
                }
            }

            Rectangle().fill(ParityTheme.hairline).frame(height: 0.5)

            if let err = viewModel.pickerErrorMessage {
                HStack(spacing: 8) {
                    Circle().fill(ParityTheme.statusBad).frame(width: 6, height: 6)
                    Text(err)
                        .font(.system(size: 11))
                        .foregroundStyle(ParityTheme.textPrimary)
                        .lineLimit(2)
                    Spacer()
                    Button {
                        viewModel.pickerErrorMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(ParityTheme.textSecondary)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 4, scaleAmount: 0.88))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(ParityTheme.statusBad.opacity(colorScheme == .light ? 0.08 : 0.14))

                Rectangle().fill(ParityTheme.hairline).frame(height: 0.5)
            }

            Group {
                switch selectedTab {
                case .liveWindow:
                    liveWindowTab
                case .webURL:
                    webURLTab
                case .figma:
                    figmaTab
                case .file:
                    localFileTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ParityTheme.panelBG)
        }
        .background(ParityTheme.canvasBG)
        .frame(width: 580, height: 500)
        .onAppear {
            viewModel.pickerErrorMessage = nil
            viewModel.preferredPickerTab = nil
        }
        .onChange(of: selectedTab) { _, tab in
            if tab == .liveWindow && viewModel.availableWindows.isEmpty {
                Task { await viewModel.refreshWindows() }
            }
        }
        .task {
            selectedPreset = viewModel.devicePreset
            if viewModel.isEngineerMode || selectedTab == .liveWindow {
                await viewModel.refreshWindows()
            }
        }
    }

    private var liveWindowTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(ParityTheme.textTertiary)
                    TextField(
                        viewModel.isEngineerMode ? "Filter Simulator, Browser, Xcode, Figma…" : "Search open apps & windows…",
                        text: $searchQuery
                    )
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(ParityTheme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(ParityTheme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                Toggle(viewModel.isEngineerMode ? "Auto-Trim" : "Crop window border", isOn: $autoTrimWindow)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ParityTheme.textSecondary)
                    .toggleStyle(.checkbox)

                if viewModel.isEngineerMode {
                    Button {
                        Task { await viewModel.captureBootedSimulator(for: slot) }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "iphone")
                                .font(.system(size: 10.5))
                            Text("Sim Screen")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(ParityTheme.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(ParityTheme.hoverBG)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 6, accent: ParityTheme.refAccent, scaleAmount: 0.94))
                    .help("Capture clean, bezel-free screenshot from the booted iOS Simulator (xcrun simctl)")
                }

                Button {
                    Task { await viewModel.refreshWindows() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                        .foregroundStyle(ParityTheme.textSecondary)
                        .frame(width: 26, height: 26)
                        .background(ParityTheme.hoverBG)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 6, scaleAmount: 0.91))
                .accessibilityLabel("Refresh Window List")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Rectangle().fill(ParityTheme.hairline).frame(height: 0.5)

            if viewModel.isRefreshingWindows {
                Spacer()
                VStack(spacing: 10) {
                    ParityDualBarLoader(barWidth: 5, barHeight: 16, spacing: 4, amplitude: 3)
                    Text("Scanning open windows…")
                        .font(.system(size: 11.5))
                        .foregroundStyle(ParityTheme.textSecondary)
                }
                Spacer()
            } else if filteredWindows.isEmpty {
                Spacer()
                if !viewModel.availableWindows.isEmpty && !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    VStack(spacing: 8) {
                        Text("No windows matching \"\(searchQuery)\"")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ParityTheme.textPrimary)
                        Button {
                            searchQuery = ""
                        } label: {
                            Text("Clear Search")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(ParityTheme.textPrimary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5.5)
                                .background(ParityTheme.hoverBG)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                        }
                        .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 6))
                    }
                } else {
                    VStack(spacing: 10) {
                        Text("Screen Recording permission required")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ParityTheme.textPrimary)
                        Text("Grant Parity access in System Settings → Privacy & Security → Screen & System Audio Recording, then refresh.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(ParityTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 370)

                        HStack(spacing: 8) {
                            Button {
                                ScreenCaptureManager.openScreenRecordingSettings()
                            } label: {
                                Text("Open System Settings")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(ParityTheme.primaryActionInk)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(ParityTheme.primaryActionFill)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(ParityTactileButtonStyle(kind: .primary, cornerRadius: 6))

                            Button {
                                Task { await viewModel.refreshWindows() }
                            } label: {
                                Text("Refresh")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(ParityTheme.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(ParityTheme.hoverBG)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                            }
                            .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 6))
                        }
                        .padding(.top, 2)
                    }
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filteredWindows) { window in
                            Button {
                                Task {
                                    await viewModel.selectLiveWindow(window, for: slot, autoTrim: autoTrimWindow)
                                }
                            } label: {
                                HStack(spacing: 11) {
                                    windowPreviewThumb(for: window)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 5) {
                                            windowAppIcon(for: window)
                                            Text(window.appName)
                                                .font(.system(size: 12, weight: .medium))
                                                .foregroundStyle(ParityTheme.textPrimary)
                                        }
                                        if !window.title.isEmpty {
                                            Text(window.title)
                                                .font(.system(size: 11))
                                                .foregroundStyle(ParityTheme.textSecondary)
                                                .lineLimit(1)
                                        }
                                    }

                                    Spacer()

                                    Text(window.size.formatted)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(ParityTheme.textTertiary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(ParityTactileButtonStyle(
                                kind: .listRow,
                                cornerRadius: 0,
                                accent: slot == .reference ? ParityTheme.refAccent : ParityTheme.buildAccent
                            ))

                            Rectangle().fill(ParityTheme.hairline).frame(height: 0.5).padding(.leading, 84)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func windowPreviewThumb(for window: CapturableWindowInfo) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(ParityTheme.canvasBG)
            if let cg = viewModel.windowThumbnails[window.id] {
                Image(decorative: cg, scale: 2.0)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 58, height: 36)
            } else {
                windowAppIcon(for: window)
            }
        }
        .frame(width: 58, height: 36)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(ParityTheme.hairline, lineWidth: 0.6)
        )
    }

    @ViewBuilder
    private func windowAppIcon(for window: CapturableWindowInfo) -> some View {
        if let appIcon = NSRunningApplication(processIdentifier: window.processID)?.icon {
            Image(nsImage: appIcon)
                .resizable()
                .interpolation(.high)
                .frame(width: 15, height: 15)
        } else {
            Image(systemName: iconForWindow(window))
                .font(.system(size: 11))
                .foregroundStyle(window.isDeveloperPriority ? ParityTheme.textPrimary : ParityTheme.textTertiary)
                .frame(width: 15, height: 15)
        }
    }

    private var filteredWindows: [CapturableWindowInfo] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return viewModel.availableWindows }
        return viewModel.availableWindows.filter {
            $0.appName.lowercased().contains(q) || $0.title.lowercased().contains(q)
        }
    }

    private func iconForWindow(_ w: CapturableWindowInfo) -> String {
        let b = w.bundleIdentifier.lowercased()
        let a = w.appName.lowercased()
        if b.contains("iphonesimulator") || a == "simulator" { return "iphone" }
        if a.contains("emulator") || a.contains("qemu") { return "smartphone" }
        if b.contains("safari") || b.contains("chrome") || b.contains("arc") { return "globe" }
        if a.contains("blender") { return "cube.transparent" }
        return "macwindow"
    }

    private func submitWebCapture() {
        Task {
            await viewModel.loadWebURL(
                urlInput,
                for: slot,
                preset: selectedPreset,
                fullPage: viewModel.webFullPage,
                darkMode: viewModel.webDarkMode
            )
        }
    }

    private var webURLTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(viewModel.isEngineerMode ? "URL" : "Webpage Address")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ParityTheme.textSecondary)
                TextField(viewModel.isEngineerMode ? "http://localhost:3000" : "https://example.com", text: $urlInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, design: .monospaced))
                    .padding(9)
                    .background(ParityTheme.subtleFill)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                    .onSubmit {
                        submitWebCapture()
                    }

                if viewModel.isEngineerMode {
                    HStack(spacing: 5) {
                        ForEach(quickLocalURLs, id: \.self) { quick in
                            let label = quick.replacingOccurrences(of: "http://", with: "")
                            Button {
                                urlInput = quick
                            } label: {
                                Text(label)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(urlInput == quick ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(urlInput == quick ? ParityTheme.activePillBG : ParityTheme.subtleFill)
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                            }
                            .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 5, scaleAmount: 0.96))
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Viewport")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ParityTheme.textSecondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(DevicePreset.allCases) { preset in
                        let active = selectedPreset == preset
                        let badgeText = (preset == .custom)
                            ? "\(viewModel.customViewportWidth)×\(viewModel.customViewportHeight) @\(Int(viewModel.customViewportScale))x"
                            : preset.summary
                        Button {
                            selectedPreset = preset
                        } label: {
                            HStack {
                                Text(preset.title)
                                    .font(.system(size: 11.5, weight: active ? .medium : .regular))
                                    .foregroundStyle(ParityTheme.textPrimary)
                                Spacer()
                                Text(badgeText)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(ParityTheme.textTertiary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7.5)
                            .background(active ? ParityTheme.activePillBG : ParityTheme.subtleFill)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(active ? ParityTheme.strongHairline : ParityTheme.hairline, lineWidth: 0.5)
                            )
                            .animation(ParityMotion.micro, value: active)
                        }
                        .buttonStyle(ParityTactileButtonStyle(
                            kind: .surface,
                            cornerRadius: 7,
                            accent: slot == .reference ? ParityTheme.refAccent : ParityTheme.buildAccent,
                            scaleAmount: 0.975
                        ))
                    }
                }

                if selectedPreset == .custom {
                    HStack(spacing: 8) {
                        HStack(spacing: 4) {
                            Text("W")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(ParityTheme.textTertiary)
                            TextField("1280", value: $viewModel.customViewportWidth, format: .number)
                                .textFieldStyle(.plain)
                                .font(.system(size: 11.5, design: .monospaced))
                                .frame(width: 58)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(ParityTheme.subtleFill)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                        Text("×")
                            .font(.system(size: 11))
                            .foregroundStyle(ParityTheme.textTertiary)

                        HStack(spacing: 4) {
                            Text("H")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(ParityTheme.textTertiary)
                            TextField("800", value: $viewModel.customViewportHeight, format: .number)
                                .textFieldStyle(.plain)
                                .font(.system(size: 11.5, design: .monospaced))
                                .frame(width: 58)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(ParityTheme.subtleFill)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                        Spacer()

                        HStack(spacing: 2) {
                            ForEach([1.0, 2.0, 3.0], id: \.self) { sc in
                                let active = abs(viewModel.customViewportScale - sc) < 0.1
                                Button {
                                    viewModel.customViewportScale = sc
                                } label: {
                                    Text("@\(Int(sc))x")
                                        .font(.system(size: 10, weight: active ? .semibold : .regular, design: .monospaced))
                                        .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 4)
                                        .background(active ? ParityTheme.activePillBG : Color.clear)
                                        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(2)
                        .background(ParityTheme.subtleFill)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .padding(.top, 2)
                }
            }

            HStack(spacing: 14) {
                Toggle("Full-page scroll", isOn: $viewModel.webFullPage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ParityTheme.textSecondary)
                    .toggleStyle(.checkbox)

                if viewModel.isEngineerMode {
                    Toggle("Reduced motion", isOn: $viewModel.emulateReducedMotion)
                        .font(.system(size: 11.5))
                        .foregroundStyle(ParityTheme.textSecondary)
                        .toggleStyle(.checkbox)
                }

                Spacer()

                HStack(spacing: 2) {
                    schemeButton(label: "Auto", value: nil)
                    schemeButton(label: "Light", value: false)
                    schemeButton(label: "Dark", value: true)
                }
                .padding(2)
                .background(ParityTheme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
            }

            Spacer()

            Button {
                submitWebCapture()
            } label: {
                Text("Capture Webpage")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(ParityTheme.primaryActionInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(ParityTheme.primaryActionFill)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(ParityTactileButtonStyle(kind: .primary, cornerRadius: 7))
        }
        .padding(18)
    }

    private func schemeButton(label: String, value: Bool?) -> some View {
        let active = viewModel.webDarkMode == value
        return Button {
            withAnimation(ParityMotion.tab) {
                viewModel.webDarkMode = value
            }
        } label: {
            Text(label)
                .font(.system(size: 10, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background {
                    if active {
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .fill(ParityTheme.activePillBG)
                            .shadow(color: colorScheme == .light ? .black.opacity(0.08) : .clear, radius: 1, y: 0.5)
                            .matchedGeometryEffect(id: "webSchemePill", in: schemeNS)
                    }
                }
        }
        .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 4.5, active: active))
    }

    private var figmaTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Figma Frame URL")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ParityTheme.textSecondary)
                TextField("https://www.figma.com/design/<fileKey>/...?node-id=12-34", text: $figmaURLInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .padding(9)
                    .background(ParityTheme.subtleFill)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                    .onSubmit {
                        Task { await viewModel.loadFigmaFrame(urlString: figmaURLInput, scale: figmaScale, for: slot) }
                    }
                Text("In Figma: right-click any frame → Copy link to selection. Press ⌘R anytime to re-fetch after edits.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(ParityTheme.textTertiary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Personal Access Token (stored locally on this Mac)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ParityTheme.textSecondary)
                SecureField("figd_...", text: $viewModel.figmaAccessToken)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .padding(9)
                    .background(ParityTheme.subtleFill)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
            }

            HStack {
                Text("Render Scale")
                    .font(.system(size: 11.5))
                    .foregroundStyle(ParityTheme.textSecondary)
                Spacer()
                HStack(spacing: 2) {
                    ForEach([1.0, 2.0, 3.0], id: \.self) { sc in
                        let active = abs(figmaScale - sc) < 0.1
                        Button {
                            figmaScale = sc
                        } label: {
                            Text("@\(Int(sc))x PNG")
                                .font(.system(size: 10.5, weight: active ? .semibold : .regular, design: .monospaced))
                                .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4.5)
                                .background(active ? ParityTheme.activePillBG : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(ParityTheme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
            }

            Spacer()

            Button {
                Task { await viewModel.loadFigmaFrame(urlString: figmaURLInput, scale: figmaScale, for: slot) }
            } label: {
                Text("Import Figma Frame")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(ParityTheme.primaryActionInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(ParityTheme.primaryActionFill)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(ParityTactileButtonStyle(kind: .primary, cornerRadius: 7))
        }
        .padding(18)
    }

    private var localFileTab: some View {
        VStack(spacing: 14) {
            Spacer()
            Text(viewModel.isEngineerMode
                 ? "Image, HTML prototype, animated GIF, or MP4/MOV video"
                 : "Image, photo, screenshot, webpage file, GIF, or video")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(ParityTheme.textPrimary)
            Text(viewModel.isEngineerMode
                 ? "Drag & drop files, browser URLs, or images directly onto the left (A) or right (B) half of the canvas anytime."
                 : "Drag & drop files or images directly onto the left (Original) or right (Updated) side of the window anytime.")
                .font(.system(size: 11.5))
                .foregroundStyle(ParityTheme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)

            HStack(spacing: 8) {
                Button {
                    viewModel.pickingSlot = nil
                    viewModel.presentFilePanel(for: slot)
                } label: {
                    Text("Choose File…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ParityTheme.primaryActionInk)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(ParityTheme.primaryActionFill)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(ParityTactileButtonStyle(kind: .primary, cornerRadius: 7))

                Button {
                    viewModel.pasteFromClipboard(to: slot)
                } label: {
                    Text("Paste Clipboard (\(slot == .reference ? "⌘V" : "⇧⌘V"))")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ParityTheme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(ParityTheme.hoverBG)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                }
                .buttonStyle(ParityTactileButtonStyle(
                    kind: .surface,
                    cornerRadius: 7,
                    accent: slot == .reference ? ParityTheme.refAccent : ParityTheme.buildAccent
                ))

                Button {
                    viewModel.pickingSlot = nil
                    viewModel.loadDemoPair()
                } label: {
                    Text("Try Demo")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ParityTheme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(ParityTheme.subtleFill)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 7))
            }
            Spacer()
        }
        .padding(20)
    }
}
