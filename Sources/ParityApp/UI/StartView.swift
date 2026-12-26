import AppKit
import ParityCore
import SwiftUI
import UniformTypeIdentifiers

/// Two sheets of paper: the design on the left, the build on the right. They come out of one stack at
/// launch, and slide onto each other when both pictures are there.
struct StartSheets: View {
    @Bindable var model: ParityViewModel
    let plan: WindowPlan
    /// The sheets lie on top of each other, where the comparison will be.
    let isJoined: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            sheet(.reference)
            sheet(.build)
        }
        .frame(width: plan.size.width, height: plan.size.height, alignment: .topLeading)
    }

    private func sheet(_ slot: SourceSlot) -> some View {
        let place = frame(slot), isStack = isJoined && !model.hasBoth && !Motion.isReduced
        return SheetView(model: model, slot: slot, isJoined: isJoined)
            .frame(width: place.width, height: place.height)
            .rotationEffect(.degrees(isStack ? (slot == .reference ? -2 : 1.5) : 0))
            .position(x: place.midX, y: place.midY)
    }

    private func frame(_ slot: SourceSlot) -> CGRect {
        if isJoined, model.hasBoth { return model.pictureRect.offsetBy(dx: plan.paper.minX, dy: plan.paper.minY) }
        let room = plan.sheets, gap: CGFloat = 44
        let box = CGSize(width: (room.width - gap) / 2, height: room.height)
        // An empty sheet takes the shape of the picture beside it.
        let own = slot == .reference ? model.bufferA : model.bufferB
        let aspect = min(max((own ?? model.bufferA ?? model.bufferB)?.size.aspectRatio ?? 0.63, 0.3), 3)
        let width = min(box.width, box.height * aspect, 420), size = CGSize(width: width, height: width / aspect)
        let shift = isJoined ? 0 : (box.width + gap) / 2
        // Tall sheets hang from one line, wide ones lie in the middle.
        let top = plan.isNarrow ? room.midY - size.height / 2 : room.minY + max(0, (min(room.height, 560) - size.height) * 0.42)
        return CGRect(x: room.midX + (slot == .reference ? -shift : shift) - size.width / 2, y: top, width: size.width, height: size.height)
    }
}

private struct SheetView: View {
    @Bindable var model: ParityViewModel
    let slot: SourceSlot
    let isJoined: Bool
    @State private var isHovering = false
    @State private var isTargeted = false

    private var name: String { slot == .reference ? "Design" : "Build" }
    private var buffer: PixelBuffer? { slot == .reference ? model.bufferA : model.bufferB }
    private var isAwake: Bool { (isHovering || isTargeted) && !isJoined }

    var body: some View {
        Button { model.pickingSlot = slot } label: {
            ZStack {
                RoundedRectangle(cornerRadius: buffer == nil ? 4 : 0).fill(Palette.paper)
                if let image = buffer?.makeCGImage() { Image(decorative: image, scale: 1).resizable().transition(.opacity) }
                content.opacity(isJoined ? 0 : 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay { CropMarks(color: isTargeted ? Palette.accent : isAwake ? Palette.ink : Palette.soft).padding(isAwake && !Motion.isReduced ? -13 : -9).opacity(isJoined && !model.hasBoth ? 0 : 1) }
        .animation(Motion.quick, value: isAwake)
        .onHover { isHovering = $0 }
        .disabled(isJoined)
        .overlay(alignment: .topLeading) {
            if buffer != nil, !isJoined {
                (Text(name).fontWeight(.semibold).foregroundStyle(Palette.ink) + Text(", \(model.source(slot).displayName)").foregroundStyle(Palette.soft))
                    .font(.system(size: 14)).lineLimit(1).truncationMode(.middle).offset(x: -9, y: -36)
            }
        }
        .overlay { status.opacity(isJoined ? 0 : 1) }
        .overlay {
            // The card opens under the words in the middle of the sheet.
            Color.clear.frame(width: 1, height: 60)
                .popup("pick-\(slot.rawValue)", isPresented: Binding { model.pickingSlot == slot && !model.hasBoth } set: { if !$0, model.pickingSlot == slot { model.pickingSlot = nil } }) {
                    SourcePicker(model: model, slot: slot)
                }
                .allowsHitTesting(false)
        }
        .onDrop(of: DropReader.types, isTargeted: $isTargeted) { providers in
            DropReader.read(providers, model: model, slot: slot)
            return true
        }
        .accessibilityLabel(buffer == nil ? "\(name). Empty. Press to choose a picture." : "\(name), \(model.source(slot).displayName). Press to replace.")
    }

    @ViewBuilder private var content: some View {
        if buffer == nil, model.loading[slot] == nil, model.loadErrors[slot] == nil {
            words(name, slot == .reference ? "Drop a picture, a video\nor a link, or click" : "Drop the finished screen,\nor click")
        }
    }

    private func words(_ title: String, _ text: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 20, weight: .semibold)).tracking(-0.2)
            Text(text).font(.system(size: 14)).foregroundStyle(Palette.soft).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
    }

    /// Lies over the sheet, so that its own buttons work.
    @ViewBuilder private var status: some View {
        if let progress = model.loading[slot] {
            VStack(spacing: 8) {
                TickProgress().padding(.bottom, 6)
                Text(progress).foregroundStyle(Palette.soft).multilineTextAlignment(.center)
                Button("Cancel") { model.cancelLoading(slot) }
            }
            .modifier(OnPaper(isNeeded: buffer != nil))
        } else if let problem = model.loadErrors[slot] {
            VStack(spacing: 8) {
                words("That did not work.", problem)
                Button("Choose again") { model.pickingSlot = slot }
            }
            .modifier(OnPaper(isNeeded: buffer != nil))
        }
    }

    private struct OnPaper: ViewModifier {
        let isNeeded: Bool

        func body(content: Content) -> some View {
            content.font(.system(size: 14)).padding(16).background { if isNeeded { RoundedRectangle(cornerRadius: 10).fill(Palette.paper) } }.padding(8).transition(.opacity)
        }
    }
}

/// Files, links and pictures from other apps.
enum DropReader {
    static let types: [UTType] = [.fileURL, .url, .image]

    @MainActor static func read(_ providers: [NSItemProvider], model: ParityViewModel, slot: SourceSlot) {
        Task { @MainActor in
            var urls: [URL] = []
            for provider in providers.prefix(2) where provider.canLoadObject(ofClass: NSURL.self) {
                if let url = await url(from: provider) { urls.append(url) }
            }
            if !urls.isEmpty { return model.open(urls, preferred: slot) }
            guard let provider = providers.first(where: { $0.canLoadObject(ofClass: NSImage.self) }), let data = await imageData(from: provider),
                  let image = NSImage(data: data) else { return model.say("That could not be opened as a picture") }
            model.drop(image, into: slot)
        }
    }

    @MainActor private static func url(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { done in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in done.resume(returning: url) }
        }
    }

    @MainActor private static func imageData(from provider: NSItemProvider) async -> Data? {
        await withCheckedContinuation { done in
            _ = provider.loadDataRepresentation(for: .image) { data, _ in done.resume(returning: data) }
        }
    }
}

// MARK: - Choosing a picture

struct SourcePicker: View {
    @Bindable var model: ParityViewModel
    let slot: SourceSlot
    @State private var link = ""
    @State private var token = ""
    @State private var showsWindows = false

    private var isFigma: Bool { FigmaClient.isFigmaFrameURL(link) }
    private var isLink: Bool { SourceRequest.address(link) != nil && (link.contains(".") || link.contains("localhost") || link.contains("://")) }
    private var needsToken: Bool { isFigma && model.settings.figmaToken.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsWindows { windowList } else { choices }
        }
        .padding(6)
        .frame(width: showsWindows ? 320 : 264)
        .font(.system(size: 14))
        .animation(Motion.panel, value: showsWindows)
    }

    // MARK: First page

    @ViewBuilder private var choices: some View {
        row("File\u{2026}", .picture) {
            model.pickingSlot = nil
            model.chooseFile(for: slot)
        }
        row("Clipboard", .clipboard) {
            model.pickingSlot = nil
            model.paste(into: slot)
        }
        row("iPhone Simulator", .phone) { model.load(.simulator, into: slot) }
        row("Window on this Mac", .window) {
            showsWindows = true
            Task { await model.refreshWindows() }
        }
        VStack(alignment: .leading, spacing: 10) {
            Field(prompt: "Web or Figma link", text: $link, size: 14, onSubmit: openLink)
            if needsToken {
                Text("Figma asks for a read-only token once. It stays in the Keychain on this Mac.").foregroundStyle(Palette.soft).fixedSize(horizontal: false, vertical: true)
                Field(prompt: "Figma token", text: $token, isSecret: true, size: 14, onSubmit: openLink)
                Button("How to get a token") { NSWorkspace.shared.open(AppLinks.figmaToken) }.buttonStyle(.quietWord)
            } else if isLink, !isFigma {
                WebOptions(settings: model.settings)
            }
            if isLink || isFigma {
                Button("Open", action: openLink).buttonStyle(.pill).disabled(needsToken && token.isEmpty).padding(.top, 2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 2)
        .padding(.bottom, 10)
    }

    private func row(_ title: String, _ glyph: Glyph, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Icon(glyph).foregroundStyle(Palette.soft)
                Text(title)
            }
            .frame(maxWidth: .infinity, minHeight: 33, alignment: .leading)
            .padding(.horizontal, 10)
        }
        .buttonStyle(HoverRowStyle())
    }

    private func openLink() {
        guard isLink || isFigma else { return }
        if needsToken {
            guard !token.isEmpty else { return }
            model.settings.figmaToken = token
        }
        model.linkWebSize = nil
        model.load(ParityViewModel.linkRequest(link, preset: model.settings.webPreset), into: slot)
    }

    // MARK: Windows

    @ViewBuilder private var windowList: some View {
        HStack(spacing: 4) {
            IconButton(glyph: .left, name: "Back", size: 28) { showsWindows = false }
            Text("Window on this Mac").fontWeight(.semibold)
            Spacer()
            if model.isRefreshingWindows { TickProgress(count: 6, spacing: 4).padding(.trailing, 8) } else {
                IconButton(glyph: .reload, name: "Look again", size: 28) { Task { await model.refreshWindows() } }
            }
        }
        .frame(height: 34)
        if let problem = model.pickerError {
            VStack(alignment: .leading, spacing: 10) {
                Text(problem).fixedSize(horizontal: false, vertical: true)
                Text("Turn on Parity under Screen Recording, then open Parity again. Pictures never leave this Mac.").foregroundStyle(Palette.soft).fixedSize(horizontal: false, vertical: true)
                Button("Open System Settings") {
                    ScreenCaptureManager.requestScreenRecordingPermission()
                    ScreenCaptureManager.openScreenRecordingSettings()
                }
            }
            .padding(10)
        } else if model.windows.isEmpty, !model.isRefreshingWindows {
            Text("No other window is open.").foregroundStyle(Palette.soft).padding(10)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(model.windows) { window in
                        Button { model.load(.window(window), into: slot) } label: {
                            HStack(spacing: 12) {
                                Group {
                                    if let image = model.windowThumbnails[window.id] {
                                        Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
                                    } else { Palette.fill }
                                }
                                .frame(width: 60, height: 42)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(window.appName)
                                    if !window.title.isEmpty { Text(window.title).font(.system(size: 13)).foregroundStyle(Palette.soft) }
                                }
                                .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                        }
                        .buttonStyle(HoverRowStyle())
                    }
                }
            }
            .frame(height: 300)
        }
    }
}

/// Screen size and page length for a web page.
private struct WebOptions: View {
    @Bindable var settings: AppSettings

    var body: some View {
        HStack {
            Text("Screen").foregroundStyle(Palette.soft)
            Spacer()
            ChoiceButton(name: "Screen", selection: $settings.webPreset, options: DevicePreset.allCases.map { ($0, "\($0.shortName), \(settings.size(of: $0))") })
        }
        if settings.webPreset == .custom { OwnScreenSize(settings: settings) }
        Toggle(isOn: $settings.webFullPage) { Text("Whole page").foregroundStyle(Palette.soft) }
    }
}

/// Two numbers for a screen that is not on the list.
struct OwnScreenSize: View {
    @Bindable var settings: AppSettings

    var body: some View {
        HStack(spacing: 6) {
            NumberStepper(name: "Width", value: number(\.webOwnWidth), step: 10).padding(.leading, -7)
            Text("\u{00D7}").foregroundStyle(Palette.soft)
            NumberStepper(name: "Height", value: number(\.webOwnHeight), step: 10).padding(.trailing, -7)
        }
    }

    private func number(_ path: ReferenceWritableKeyPath<AppSettings, Int>) -> Binding<Double> {
        Binding { Double(settings[keyPath: path]) } set: { settings[keyPath: path] = Int(min(max($0, 200), 4096).rounded()) }
    }
}

extension AppSettings {
    func size(of preset: DevicePreset) -> String {
        preset == .custom ? "\(webOwnWidth) \u{00D7} \(webOwnHeight)" : "\(preset.logicalWidth) \u{00D7} \(preset.logicalHeight)"
    }
}

extension DevicePreset {
    var shortName: String {
        switch self {
        case .iphonePro: "iPhone"
        case .iphoneCompact: "Mini"
        case .ipadPro11: "iPad"
        case .desktop1440: "Laptop"
        case .desktopQHD: "Display"
        case .custom: "Own"
        }
    }
}

enum AppLinks {
    static let figmaToken = URL(string: "https://help.figma.com/hc/en-us/articles/8085703771159-Manage-personal-access-tokens")!
}
