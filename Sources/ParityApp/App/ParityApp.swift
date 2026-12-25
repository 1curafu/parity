import AppKit
import ParityCore
import SwiftUI

private struct ActiveViewModelKey: FocusedValueKey {
    typealias Value = ParityViewModel
}

private extension FocusedValues {
    var parityViewModel: ParityViewModel? {
        get { self[ActiveViewModelKey.self] }
        set { self[ActiveViewModelKey.self] = newValue }
    }
}

/// Independent per-window Parity workspace so native macOS multi-window (`⌘N`) and window tabs work cleanly.
private struct ParityWindowSceneView: View {
    @State private var viewModel = ParityViewModel()

    var body: some View {
        MainWorkspaceView(viewModel: viewModel)
            .frame(minWidth: 740, minHeight: 580)
            .preferredColorScheme(viewModel.appearance.colorScheme)
            .focusedSceneValue(\.parityViewModel, viewModel)
            .onAppear {
                #if DEBUG
                AppVerificationRunner.runIfRequested(viewModel: viewModel)
                #endif
            }
            .onOpenURL { url in
                Task { @MainActor in
                    viewModel.dismissLaunchScreenImmediately()
                    if url.scheme?.lowercased() == "parity" {
                        await viewModel.handleDeepLink(url)
                    } else if url.pathExtension.lowercased() == "parity" {
                        viewModel.openSession(from: url)
                    } else {
                        await viewModel.loadFile(url: url, for: .reference)
                    }
                }
            }
            .onDisappear {
                viewModel.shutdown()
            }
    }
}

@main
struct ParityStudioApp: App {
    @FocusedValue(\.parityViewModel) private var activeVM

    private var commandsBlocked: Bool {
        guard let vm = activeVM else { return true }
        return vm.showLaunchScreen || vm.loadingActivity != nil
    }

    private var isEngineer: Bool {
        activeVM?.isEngineerMode ?? false
    }

    var body: some Scene {
        WindowGroup("Parity") {
            ParityWindowSceneView()
                .handlesExternalEvents(preferring: Set(arrayLiteral: "*"), allowing: Set(arrayLiteral: "*"))
        }
        .handlesExternalEvents(matching: Set(arrayLiteral: "*"))
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1400, height: 880)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Load Interactive Demo") {
                    activeVM?.loadDemoPair()
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(commandsBlocked)

                Divider()

                Button(isEngineer ? "Choose Reference (A)…" : "Choose Original (A)…") {
                    activeVM?.openPicker(for: .reference, tab: 2)
                }
                .keyboardShortcut("o", modifiers: [.command])
                .disabled(commandsBlocked)

                Button(isEngineer ? "Choose Build (B)…" : "Choose Updated (B)…") {
                    activeVM?.openPicker(for: .build, tab: isEngineer ? 0 : 2)
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(commandsBlocked)

                Button("Reload Sources") {
                    Task { await activeVM?.reloadAllSources() }
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))

                Divider()

                Button("Open .parity Session…") {
                    activeVM?.openSessionWithPanel()
                }
                .keyboardShortcut("o", modifiers: [.command, .option])
                .disabled(commandsBlocked)

                Menu("Open Recent Session") {
                    let recents = activeVM?.recentSessionPaths ?? []
                    if recents.isEmpty {
                        Text("No Recent Sessions")
                    } else {
                        ForEach(recents, id: \.self) { path in
                            Button(URL(fileURLWithPath: path).lastPathComponent) {
                                activeVM?.openSession(from: URL(fileURLWithPath: path))
                            }
                        }
                    }
                }

                Button("Save .parity Session…") {
                    activeVM?.saveSessionWithPanel()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))

                Divider()

                Menu("Design Tokens") {
                    Button("Load tokens.json / globals.css…") {
                        activeVM?.loadTokenMapWithPanel()
                    }
                    Button("Use Built-In Tailwind Preset (244 colors)") {
                        activeVM?.enableTailwindTokenPreset()
                    }
                    if activeVM?.tokenMap != nil {
                        Divider()
                        Button("Clear Token Map") {
                            activeVM?.clearTokenMap()
                        }
                    }
                }

                Button("Install 'parity' Command Line Tool…") {
                    activeVM?.installCLI()
                }

                Divider()

                Button("Clear Reference (A)") {
                    activeVM?.clearSlot(.reference)
                }
                .disabled(activeVM?.sourceA.kind == .empty || commandsBlocked)

                Button("Clear Build (B)") {
                    activeVM?.clearSlot(.build)
                }
                .disabled(activeVM?.sourceB.kind == .empty || commandsBlocked)

                Button("Close Session") {
                    activeVM?.closeSession()
                }
                .disabled(!(activeVM?.hasAnySource ?? false) || commandsBlocked)
            }

            CommandGroup(replacing: .undoRedo) {
                Button("Undo") {
                    activeVM?.performUndo()
                }
                .keyboardShortcut("z", modifiers: [.command])
                .disabled(!(activeVM?.canUndoAction ?? false))

                Button("Redo") {
                    activeVM?.performRedo()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!(activeVM?.canRedoAction ?? false))
            }

            CommandGroup(after: .pasteboard) {
                Divider()

                Button("Paste Image to Reference (A)") {
                    activeVM?.pasteFromClipboard(to: .reference)
                }
                .keyboardShortcut("v", modifiers: [.command, .option])
                .disabled(commandsBlocked)

                Button("Paste Image to Build (B)") {
                    activeVM?.pasteFromClipboard(to: .build)
                }
                .keyboardShortcut("v", modifiers: [.command, .option, .shift])
                .disabled(commandsBlocked)

                Button("Copy Rendered View PNG") {
                    activeVM?.copyRenderedViewToClipboard()
                }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))
            }

            CommandMenu("Compare") {
                ForEach(ComparisonMode.allCases) { mode in
                    Button(mode.title) {
                        activeVM?.flickerEnabled = false
                        activeVM?.mode = mode
                    }
                    .keyboardShortcut(KeyEquivalent(Character(mode.shortcutDigit)), modifiers: [.command])
                    .disabled(commandsBlocked)
                }

                Divider()

                Button(isEngineer ? "Swap Reference A ↔ Build B" : "Swap Original A ↔ Updated B") {
                    activeVM?.swapSources()
                }
                .keyboardShortcut("x", modifiers: [.command, .shift])
                .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))

                Button(isEngineer ? "Auto-Scan Visual Defects" : "Find Visual Differences") {
                    activeVM?.autoDetectDefects()
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(commandsBlocked || !(activeVM?.hasBothSources ?? false))

                Button(isEngineer ? "Auto-Align Spatial Offset" : "Align Layers") {
                    activeVM?.autoAlignSpatialOffset()
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(commandsBlocked || !(activeVM?.hasBothSources ?? false))

                Divider()

                Button("Toggle Flicker (A ↔ B)") {
                    activeVM?.flickerEnabled.toggle()
                }
                .disabled(commandsBlocked || !isEngineer || !(activeVM?.hasBothSources ?? false))

                Button("Toggle Split Orientation") {
                    activeVM?.toggleSplitOrientation()
                }
                .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))

                Button(isEngineer ? "Toggle 8× Pixel Loupe" : "Toggle Zoom Loupe") {
                    activeVM?.loupeEnabled.toggle()
                }
                .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))

                Button(isEngineer ? "Annotate Defect Box" : "Highlight Difference") {
                    activeVM?.isAnnotating.toggle()
                }
                .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))

                Button("Draw Ignore Mask (G)") {
                    activeVM?.isMasking.toggle()
                }
                .disabled(commandsBlocked || !isEngineer || !(activeVM?.hasAnySource ?? false))

                Button(isEngineer ? "Pixel Caliper Tool" : "Measure Distance") {
                    activeVM?.isMeasuring.toggle()
                }
                .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))

                Button("Toggle Overlays Visibility") {
                    activeVM?.showOverlays.toggle()
                }
                .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))

                Button("Toggle Inspector") {
                    activeVM?.showInspector.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])

                Divider()

                Menu("Color Vision Simulation") {
                    ForEach(ColorBlindnessMode.allCases) { cb in
                        Button(cb.title) {
                            activeVM?.colorBlindnessMode = cb
                        }
                    }
                }
                .disabled(!isEngineer)

                Divider()

                Button("Reset Zoom & Pan") {
                    activeVM?.resetView()
                }
                .keyboardShortcut("0", modifiers: [.command])
                .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))

                Button("Zoom In") {
                    if let vm = activeVM { vm.setZoom(vm.transform.zoom * 1.25) }
                }
                .keyboardShortcut("=", modifiers: [.command])
                .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))

                Button("Zoom Out") {
                    if let vm = activeVM { vm.setZoom(vm.transform.zoom / 1.25) }
                }
                .keyboardShortcut("-", modifiers: [.command])
                .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))
            }

            CommandMenu("Motion") {
                Button((activeVM?.isPlayingTimeline ?? false) ? "Pause" : "Play") {
                    activeVM?.togglePlayback()
                }
                .disabled(commandsBlocked || (activeVM?.timeline.frameCount ?? 0) <= 1)

                Button("Previous Frame") { activeVM?.stepFrame(by: -1) }
                    .keyboardShortcut("[", modifiers: [.command])
                    .disabled(commandsBlocked || (activeVM?.timeline.frameCount ?? 0) <= 1)

                Button("Next Frame") { activeVM?.stepFrame(by: 1) }
                    .keyboardShortcut("]", modifiers: [.command])
                    .disabled(commandsBlocked || (activeVM?.timeline.frameCount ?? 0) <= 1)

                Button("Jump to Peak Divergence Frame") { activeVM?.jumpToPeakDivergenceFrame() }
                    .disabled(commandsBlocked || (activeVM?.timeline.frameCount ?? 0) <= 1)

                Divider()

                Button("Set Loop In (I)") { activeVM?.setLoopIn() }
                    .disabled(commandsBlocked || !isEngineer || (activeVM?.timeline.frameCount ?? 0) <= 1)
                Button("Set Loop Out (O)") { activeVM?.setLoopOut() }
                    .disabled(commandsBlocked || !isEngineer || (activeVM?.timeline.frameCount ?? 0) <= 1)
                Button("Clear Loop Range (L)") { activeVM?.clearLoopRange() }
                    .disabled(commandsBlocked || !isEngineer || (activeVM?.timeline.frameCount ?? 0) <= 1)

                Divider()

                Button((activeVM?.isRecordingLive ?? false) ? "Stop Recording Buffer" : "Record Live Motion Buffer") {
                    activeVM?.toggleLiveRecording()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(commandsBlocked)

                Button("Auto-Align Motion Start") {
                    activeVM?.autoAlignMotionStart()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(commandsBlocked || !isEngineer || (activeVM?.timeline.framesA.count ?? 0) < 2)
            }

            CommandMenu("Export") {
                if isEngineer {
                    Button("Copy AI Visual Diff Prompt") {
                        activeVM?.copyAIPromptToClipboard()
                    }
                    .keyboardShortcut("e", modifiers: [.command])
                    .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))

                    Button("Export Bundle + Interactive report.html…") {
                        activeVM?.exportBundleWithSavePanel()
                    }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))
                } else {
                    Button("Export Visual Comparison Report…") {
                        activeVM?.exportVisualReportWithSavePanel()
                    }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))
                }

                Divider()

                Button("Save Rendered View PNG…") {
                    activeVM?.saveRenderedViewPNG()
                }
                .keyboardShortcut("s", modifiers: [.command])
                .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))

                Button("Export Animated Diff GIF…") {
                    activeVM?.exportAnimatedComparison(asGIF: true)
                }
                .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))

                Button("Export Animated Diff MP4…") {
                    activeVM?.exportAnimatedComparison(asGIF: false)
                }
                .disabled(commandsBlocked || !(activeVM?.hasAnySource ?? false))
            }

            CommandMenu("Appearance") {
                Button(isEngineer ? "Switch to Visual Mode" : "Switch to Engineer Mode") {
                    activeVM?.toggleWorkspaceMode()
                }
                .keyboardShortcut("e", modifiers: [.command, .option])

                ForEach(WorkspaceMode.allCases) { mode in
                    let selected = activeVM?.workspaceMode == mode
                    Button("\(selected ? "✓ " : "")Workspace: \(mode.title)") {
                        activeVM?.setWorkspaceMode(mode, persist: true)
                    }
                }

                Divider()

                Button("Toggle Light / Dark Mode") {
                    activeVM?.toggleLightDarkMode()
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Divider()

                ForEach(AppearanceMode.allCases) { mode in
                    let selected = activeVM?.appearance == mode
                    Button("\(selected ? "✓ " : "")\(mode.title)") {
                        activeVM?.appearance = mode
                    }
                }
            }

            CommandGroup(replacing: .help) {
                Button("Parity Guide & Shortcuts") {
                    activeVM?.showGuide = true
                }
                .keyboardShortcut("/", modifiers: [.command])
            }
        }
    }
}
