import AppKit
import ParityCore
import SwiftUI

/// Every window is a comparison of its own.
private struct ComparisonWindow: View {
    @State private var model = ParityViewModel()

    var body: some View {
        WorkspaceView(model: model)
            .frame(minWidth: 740, minHeight: 640)
            .preferredColorScheme(AppSettings.shared.appearance.colorScheme)
            .onAppear {
                #if DEBUG
                AppVerificationRunner.runIfRequested(model: model)
                #endif
            }
            .onOpenURL { url in
                Task {
                    if url.scheme?.lowercased() == "parity" { await model.openLink(url) } else { model.open([url]) }
                }
            }
            .onDisappear {
                FrontWindow.shared.leave(model)
                model.shutdown()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in model.rememberInRecents() }
    }
}

@main
struct ParityStudioApp: App {
    init() { Task.detached(priority: .utility) { VisionOCRDiff.warmUp() } }

    var body: some Scene {
        WindowGroup("Parity") {
            ComparisonWindow()
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        .handlesExternalEvents(matching: ["*"])
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 800)
        .commands {
            FileCommands()
            EditCommands()
            ViewCommands()
            CompareCommands()
            MotionCommands()
            HelpCommands()
        }

        Settings { SettingsView(settings: .shared).preferredColorScheme(AppSettings.shared.appearance.colorScheme) }
            .windowStyle(.hiddenTitleBar)
            .windowResizability(.contentSize)
    }
}

private struct FileCommands: Commands {
    // Each menu watches for itself. SwiftUI does not carry a change from the app down to it.
    @ObservedObject private var front = FrontWindow.shared
    private var model: ParityViewModel? { front.model }

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Open Example") { Task { await model?.startExample() } }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(model == nil)
            Button("Open\u{2026}") { model?.chooseSession() }
                .keyboardShortcut("o", modifiers: [.command, .option])
                .disabled(model == nil)
            Menu("Open Recent") {
                ForEach(model?.recents ?? []) { recent in Button(recent.title) { model?.openRecent(recent) } }
            }
            .disabled(model?.recents.isEmpty ?? true)
            Divider()
            Button("Choose Design\u{2026}") { model?.pickingSlot = .reference }.keyboardShortcut("o").disabled(model == nil)
            Button("Choose Build\u{2026}") { model?.pickingSlot = .build }.keyboardShortcut("o", modifiers: [.command, .shift]).disabled(model == nil)
            Button("Reload Build") { model?.reload(.build) }.keyboardShortcut("r").disabled(!(model?.canReload(.build) ?? false))
            Button("Reload Design") { model?.reload(.reference) }.keyboardShortcut("r", modifiers: [.command, .option]).disabled(!(model?.canReload(.reference) ?? false))
            Button("New Comparison in This Window") { model?.newComparison() }.disabled(!(model?.hasAny ?? false))
        }
        CommandGroup(replacing: .saveItem) {
            Button("Close") { NSApp.keyWindow?.performClose(nil) }.keyboardShortcut("w")
            Button("Save\u{2026}") { model?.save(asNew: false) }.keyboardShortcut("s").disabled(!(model?.hasBoth ?? false))
            Button("Save As\u{2026}") { model?.save(asNew: true) }.keyboardShortcut("s", modifiers: [.command, .shift]).disabled(!(model?.hasBoth ?? false))
            Divider()
            Button("Send a Report\u{2026}") { model?.sheet = .report }.keyboardShortcut("e", modifiers: [.command, .shift]).disabled(!canShare)
            Menu("Export") {
                Button("Picture\u{2026}") { model?.savePicture() }
                Button("Video\u{2026}") { model?.saveVideo(asGIF: false) }
                Button("GIF\u{2026}") { model?.saveVideo(asGIF: true) }
                Button("Folder with All Files\u{2026}") { model?.saveBundle() }
            }
            .disabled(!canShare)
        }
    }

    private var canShare: Bool { (model?.hasBoth ?? false) && !(model?.isExporting ?? true) }
}

private struct EditCommands: Commands {
    @ObservedObject private var front = FrontWindow.shared
    private var model: ParityViewModel? { front.model }

    /// Text being typed has its own undo.
    private func typing(_ action: String) -> Bool {
        guard let text = NSApp.keyWindow?.firstResponder as? NSTextView else { return false }
        return text.tryToPerform(Selector((action)), with: nil)
    }

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { if !typing("undo:") { model?.undo() } }.keyboardShortcut("z").disabled(model == nil)
            Button("Redo") { if !typing("redo:") { model?.redo() } }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(model == nil)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Paste as Design") { model?.paste(into: .reference) }.keyboardShortcut("v", modifiers: [.command, .option]).disabled(model == nil)
            Button("Paste as Build") { model?.paste(into: .build) }.keyboardShortcut("v", modifiers: [.command, .option, .shift]).disabled(model == nil)
            Divider()
            Button("Copy Picture") { model?.copyPicture() }.keyboardShortcut("c", modifiers: [.command, .option]).disabled(!(model?.hasBoth ?? false))
            Button("Copy Fixes for a Coding Agent") { model?.copyFixes() }.keyboardShortcut("e").disabled(!(model?.hasBoth ?? false))
        }
    }
}

private struct ViewCommands: Commands {
    @ObservedObject private var front = FrontWindow.shared
    private var model: ParityViewModel? { front.model }

    private var hasBoth: Bool { model?.hasBoth ?? false }

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            ForEach(StageView.allCases) { view in
                Toggle(view.title, isOn: Binding { model?.stage == view } set: { if $0 { model?.stage = view } })
                    .keyboardShortcut(KeyEquivalent(Character("\(view.rawValue + 1)")))
                    .disabled(!hasBoth || view == .motion && !(model?.hasMotion ?? false))
            }
            Divider()
            Toggle("Engineer", isOn: Binding { model?.isEngineer ?? false } set: { _ in model?.toggleMode() })
                .keyboardShortcut("e", modifiers: [.command, .option])
                .disabled(model == nil)
            Toggle("Heat Map", isOn: Binding { model?.showsHeatMap ?? false } set: { model?.showsHeatMap = $0 }).disabled(!hasBoth || model?.stage != .differences)
            Toggle("Show the Design", isOn: Binding { model?.isDesignPinned ?? false } set: { model?.isDesignPinned = $0 }).disabled(!hasBoth)
            Divider()
            Button("Whole Picture") { model?.resetView() }.keyboardShortcut("0").disabled(!hasBoth)
            Button("Zoom In") { if let model { model.setZoom(model.transform.zoom * 1.4, animated: true) } }.keyboardShortcut("=").disabled(!hasBoth)
            Button("Zoom Out") { if let model { model.setZoom(model.transform.zoom / 1.4, animated: true) } }.keyboardShortcut("-").disabled(!hasBoth)
            Divider()
            Picker("Color Vision", selection: Binding { model?.visionSimulation ?? .none } set: { model?.visionSimulation = $0 }) {
                Text("Normal").tag(ColorBlindnessMode.none)
                Text("Without Red (Protanopia)").tag(ColorBlindnessMode.protanopia)
                Text("Without Green (Deuteranopia)").tag(ColorBlindnessMode.deuteranopia)
                Text("Without Blue (Tritanopia)").tag(ColorBlindnessMode.tritanopia)
                Text("Without Color").tag(ColorBlindnessMode.achromatopsia)
            }
            .disabled(!hasBoth)
            Divider()
        }
    }
}

private struct CompareCommands: Commands {
    @ObservedObject private var front = FrontWindow.shared
    private var model: ParityViewModel? { front.model }

    private var hasBoth: Bool { model?.hasBoth ?? false }

    private func toggle(_ tool: CanvasTool) -> Binding<Bool> {
        Binding { model?.tool == tool } set: { model?.tool = $0 ? tool : nil }
    }

    var body: some Commands {
        CommandMenu("Compare") {
            Button("Next Difference") { model?.step(1) }.keyboardShortcut(.downArrow).disabled(!hasBoth)
            Button("Previous Difference") { model?.step(-1) }.keyboardShortcut(.upArrow).disabled(!hasBoth)
            Button("Ignore This One") { model?.ignoreSelected(movesOn: true) }.disabled(model?.selectedID == nil)
            Button("Bring Back Ignored") { model?.bringBackAll() }.disabled((model?.ignoredCount ?? 0) == 0)
            Divider()
            Toggle("Loupe", isOn: toggle(.loupe)).disabled(!hasBoth)
            Toggle("Measure", isOn: toggle(.measure)).disabled(!hasBoth)
            Toggle("Note", isOn: toggle(.note)).disabled(!hasBoth)
            Toggle("Skip an Area", isOn: toggle(.skip)).disabled(!hasBoth)
            Divider()
            Button("Swap Design and Build") { model?.swapSides() }.keyboardShortcut("x", modifiers: [.command, .shift]).disabled(!hasBoth)
            Button("Line Up Pictures") { model?.lineUp() }.keyboardShortcut("g", modifiers: [.command, .shift]).disabled(!hasBoth)
            Toggle("Adjust", isOn: Binding { model?.isAdjusting ?? false } set: { open in withAnimation(Motion.panel) { model?.isAdjusting = open } }).disabled(!hasBoth)
            Divider()
            Button("Turn Split Line") { model?.transform.splitOrientation.toggle() }.disabled(model?.stage != .split)
            Toggle("Show Overlay as Difference", isOn: Binding { model?.blendStyle == .difference } set: { model?.blendStyle = $0 ? .difference : .normal })
                .disabled(model?.stage != .overlay)
        }
    }
}

private struct MotionCommands: Commands {
    @ObservedObject private var front = FrontWindow.shared
    private var model: ParityViewModel? { front.model }

    private var hasMotion: Bool { model?.hasMotion ?? false }

    var body: some Commands {
        CommandMenu("Motion") {
            Button(model?.isPlaying ?? false ? "Pause" : "Play") { model?.togglePlaying() }.keyboardShortcut("p", modifiers: [.command, .option]).disabled(!hasMotion)
            Button("Next Frame") { model?.stepFrame(1) }.keyboardShortcut("]").disabled(!hasMotion)
            Button("Previous Frame") { model?.stepFrame(-1) }.keyboardShortcut("[").disabled(!hasMotion)
            Button("Go to Worst Moment") { model?.jumpToWorstFrame() }.disabled(!hasMotion)
            Divider()
            Button("Start Loop Here") { model?.setLoopStart() }.disabled(!hasMotion)
            Button("End Loop Here") { model?.setLoopEnd() }.disabled(!hasMotion)
            Button("Clear Loop") { model?.clearLoop() }.disabled(!hasMotion)
            Button(model?.timeline.frameOffsetB == 0 ? "Start Both Together" : "Use Real Timing") { model?.toggleStartsTogether() }.disabled(!hasMotion)
            Divider()
            Button(model?.isRecording ?? false ? "Stop Recording" : "Record Windows") { model?.toggleRecording() }.disabled(!(model?.isLive ?? false))
        }
    }
}

private struct HelpCommands: Commands {
    @ObservedObject private var front = FrontWindow.shared
    private var model: ParityViewModel? { front.model }

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Parity Help") { model?.sheet = .help }.keyboardShortcut("?").disabled(model == nil)
            Button("Guide on the Example") { Task { await model?.startExample(withGuide: true) } }.disabled(model == nil)
        }
    }
}
