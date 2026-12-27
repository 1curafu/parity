import AppKit
import CoreVideo
import ParityCore
import QuartzCore
import SwiftUI
import UniformTypeIdentifiers

/// Where a picture comes from.
enum SourceRequest {
    case file(URL)
    case web(String, DevicePreset)
    case figma(String, scale: Double)
    case simulator
    case window(CapturableWindowInfo)
    case picture(PixelBuffer, name: String)

    /// How to get a newer version of a source. Nil when there is nothing to ask again.
    init?(reloading source: SourceDescriptor) {
        switch source.kind {
        case .imageFile(let path), .videoFile(let path), .htmlFile(let path, _): self = .file(URL(fileURLWithPath: path))
        case .webURL(let url, let preset): self = .web(url, preset)
        case .figmaFrame(_, _, let scale, let url): self = .figma(url, scale: scale)
        case .frozenCapture(let app, _) where app == "iOS Simulator": self = .simulator
        default: return nil
        }
    }

    var progress: String {
        switch self {
        case .file(let url):
            MediaAssetLoader.supportedVideoExtensions.contains(url.pathExtension.lowercased())
                ? "Reading the frames of \(url.lastPathComponent)" : "Opening \(url.lastPathComponent)"
        case .web(let url, _): "Opening \(Self.host(url))"
        case .figma: "Getting the frame from Figma"
        case .simulator: "Taking a picture of the Simulator"
        case .window(let window): "Connecting to \(window.appName)"
        case .picture: "Opening the picture"
        }
    }

    static func address(_ raw: String) -> URL? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" "), let url = URL(string: text.contains("://") ? text : "http://\(text)"),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host != nil else { return nil }
        return url
    }

    static func host(_ raw: String) -> String {
        guard let url = address(raw), let host = url.host else { return raw }
        return url.port.map { "\(host):\($0)" } ?? host
    }
}

private struct LoadedPicture {
    var source: SourceDescriptor
    var buffer: PixelBuffer
    var frames: [CapturedFrame] = []
    var fps = 60.0
    var watched: URL?
}

private struct LoadProblem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

extension ParityViewModel {
    // MARK: Loading

    /// Loads a picture beside the current one. The current one stays until the new one is ready.
    @discardableResult
    func load(_ request: SourceRequest, into slot: SourceSlot, isReload: Bool = false) -> Task<Void, Never> {
        if case .file(let url) = request, url.pathExtension.lowercased() == "parity" {
            return Task { await openSession(from: url) }
        }
        loadTasks[slot]?.cancel()
        generation[slot, default: 0] += 1
        let ticket = generation[slot] ?? 0
        pickingSlot = nil
        withAnimation(Motion.quick) {
            loadErrors[slot] = nil
            loading[slot] = request.progress
        }
        let task = Task { [weak self] in
            guard let self else { return }
            do {
                if case .window(let window) = request {
                    try await self.connect(to: window, slot: slot, ticket: ticket)
                } else {
                    let picture = try await self.fetch(request, slot: slot, isReload: isReload)
                    guard self.generation[slot] == ticket, !Task.isCancelled else { return }
                    self.accept(picture, into: slot, isReload: isReload)
                }
                withAnimation(Motion.quick) { self.loading[slot] = nil }
            } catch {
                guard self.generation[slot] == ticket else { return }
                withAnimation(Motion.quick) {
                    self.loading[slot] = nil
                    if !(error is CancellationError) {
                        self.status = nil
                        self.loadErrors[slot] = Self.explain(error, request)
                    }
                }
            }
        }
        loadTasks[slot] = task
        return task
    }

    func cancelLoading(_ slot: SourceSlot) {
        loadTasks[slot]?.cancel()
        generation[slot, default: 0] += 1
        (slot == .reference ? webLoaderA : webLoaderB).cancel()
        withAnimation(Motion.quick) { loading[slot] = nil }
    }

    private static func explain(_ error: Error, _ request: SourceRequest) -> String {
        if let problem = error as? LoadProblem { return problem.localizedDescription }
        if case .web(let raw, _) = request {
            let host = SourceRequest.host(raw)
            switch (error as NSError).code {
            case NSURLErrorCannotConnectToHost: return "\(host) does not answer. Is its server running?"
            case NSURLErrorCannotFindHost: return "\(host) could not be found. Check the address."
            case NSURLErrorNotConnectedToInternet: return "This Mac is not connected to the internet."
            case NSURLErrorTimedOut: return "\(host) took too long to answer."
            default: return "\(host) could not be opened. \(error.localizedDescription)"
            }
        }
        if case .simulator = request { return "No running Simulator was found. Start one in Xcode, then try again." }
        return error.localizedDescription
    }

    private func fetch(_ request: SourceRequest, slot: SourceSlot, isReload: Bool) async throws -> LoadedPicture {
        switch request {
        case .file(let url): return try await fetchFile(url, slot: slot, isReload: isReload)
        case .web(let raw, let preset):
            guard let url = SourceRequest.address(raw) else { throw LoadProblem("\u{201C}\(raw)\u{201D} is not a web address.") }
            let buffer = try await snapshot(url, isLocalFile: false, preset: preset, slot: slot)
            return LoadedPicture(
                source: SourceDescriptor(slot: slot, kind: .webURL(url: url.absoluteString, preset: preset),
                                         displayName: SourceRequest.host(raw), subtitle: preset.title, pixelSize: buffer.size),
                buffer: buffer
            )
        case .figma(let raw, let scale):
            let link = try FigmaClient.parseURL(raw)
            guard !settings.figmaToken.isEmpty else { throw LoadProblem("Figma needs a read-only token once. Add it in Settings, under Web and Figma.") }
            let frame = try await FigmaClient.fetchFrame(fileKey: link.fileKey, nodeId: link.nodeId, scale: scale, token: settings.figmaToken)
            return LoadedPicture(
                source: SourceDescriptor(slot: slot, kind: .figmaFrame(fileKey: link.fileKey, nodeId: link.nodeId, scale: scale, url: link.canonicalURL),
                                         displayName: frame.label, subtitle: "Figma, frame \(link.nodeId)", pixelSize: frame.buffer.size),
                buffer: frame.buffer
            )
        case .simulator:
            let buffer = try await ScreenCaptureManager.captureBootedSimulator()
            return LoadedPicture(
                source: SourceDescriptor(slot: slot, kind: .frozenCapture(appName: "iOS Simulator", title: "Booted"),
                                         displayName: "iPhone Simulator", subtitle: buffer.size.formatted, pixelSize: buffer.size),
                buffer: buffer
            )
        case .picture(let buffer, let name):
            return LoadedPicture(
                source: SourceDescriptor(slot: slot, kind: .clipboard(label: name), displayName: name, subtitle: buffer.size.formatted, pixelSize: buffer.size),
                buffer: buffer
            )
        case .window: throw CancellationError()
        }
    }

    private func fetchFile(_ url: URL, slot: SourceSlot, isReload: Bool) async throws -> LoadedPicture {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw LoadProblem("\(url.lastPathComponent) is not there any more. It may have been moved or deleted.")
        }
        let ext = url.pathExtension.lowercased(), name = url.lastPathComponent
        if MediaAssetLoader.supportedHTMLExtensions.contains(ext) {
            var preset = settings.webPreset
            if isReload, case .htmlFile(_, let stored) = source(slot).kind { preset = stored }
            let buffer = try await snapshot(url, isLocalFile: true, preset: preset, slot: slot)
            return LoadedPicture(
                source: SourceDescriptor(slot: slot, kind: .htmlFile(path: url.path, preset: preset), displayName: name, subtitle: preset.title, pixelSize: buffer.size),
                buffer: buffer, watched: url
            )
        }
        if MediaAssetLoader.supportedVideoExtensions.contains(ext) {
            let (frames, fps) = try await Task.detached(priority: .userInitiated) { try await MediaAssetLoader.loadVideoFrames(from: url) }.value
            guard let last = frames.last else { throw LoadProblem("\(name) has no frames that can be read.") }
            return LoadedPicture(
                source: SourceDescriptor(slot: slot, kind: .videoFile(path: url.path), displayName: name, subtitle: "Video, \(frames.count) frames", pixelSize: last.buffer.size),
                buffer: last.buffer, frames: frames, fps: fps
            )
        }
        let animated = await Task.detached(priority: .userInitiated) { MediaAssetLoader.loadAnimatedImageFramesIfMultiFrame(from: url) }.value
        if let animated, let last = animated.frames.last {
            return LoadedPicture(
                source: SourceDescriptor(slot: slot, kind: .imageFile(path: url.path), displayName: name, subtitle: "Animation, \(animated.frames.count) frames", pixelSize: last.buffer.size),
                buffer: last.buffer, frames: animated.frames, fps: animated.fps, watched: url
            )
        }
        do {
            let buffer = try await Task.detached(priority: .userInitiated) { try MediaAssetLoader.loadImage(from: url) }.value
            return LoadedPicture(
                source: SourceDescriptor(slot: slot, kind: .imageFile(path: url.path), displayName: name, subtitle: buffer.size.formatted, pixelSize: buffer.size),
                buffer: buffer, watched: url
            )
        } catch {
            throw LoadProblem("\(name) is not a picture, video or web page Parity can open.")
        }
    }

    private func snapshot(_ url: URL, isLocalFile: Bool, preset: DevicePreset, slot: SourceSlot) async throws -> PixelBuffer {
        let custom = linkWebSize ?? (settings.webOwnWidth, settings.webOwnHeight, 2)
        return try await (slot == .reference ? webLoaderA : webLoaderB).snapshot(
            url: url, isLocalFile: isLocalFile, preset: preset,
            customLogicalWidth: custom.width, customLogicalHeight: custom.height, customScale: custom.scale,
            emulateReducedMotion: settings.webReducesMotion,
            darkModeAppearance: settings.webColorScheme == .system ? nil : settings.webColorScheme == .dark,
            fullPage: settings.webFullPage
        )
    }

    // MARK: Taking a picture in

    private func accept(_ picture: LoadedPicture, into slot: SourceSlot, isReload: Bool) {
        // First, so that no view ever sees the new picture and "Opening" together.
        loading[slot] = nil
        stopPlaying()
        captureManager.stopCapture(slot: slot)
        // A person's picture never makes sense beside the example.
        if sourceA.kind.isDemo { leaveExample(keeping: slot) }

        let hadBoth = hasBoth
        let sizeChanged = source(slot).pixelSize != picture.source.pixelSize
        if hadBoth, isReload, slot == .build, !isUnrelated { reportBeforeReload = report }
        reloadOutcome = nil

        setSource(picture.source, buffer: picture.buffer, slot: slot)
        if slot == .reference { timeline.framesA = picture.frames } else { timeline.framesB = picture.frames }
        if picture.frames.count > 1 {
            timeline.fps = picture.fps
            timeline.frameOffsetB = 0
            timeline.loopStart = nil
            timeline.loopEnd = nil
        }
        watchedDates[slot] = picture.watched.flatMap(Self.modificationDate)
        pictureChanged(isReload: isReload && hadBoth, resetsAlignment: !isReload || sizeChanged, slot: slot)
    }

    func setSource(_ source: SourceDescriptor, buffer: PixelBuffer?, slot: SourceSlot) {
        var source = source
        source.slot = slot
        if slot == .reference {
            sourceA = source
            bufferA = buffer
            shownA = nil
        } else {
            sourceB = source
            bufferB = buffer
            shownB = nil
        }
        readingAttempts = 0
        if let buffer { renderer.upload(pixelBuffer: buffer, to: slot) } else { renderer.clear(slot: slot) }
        pictureRevision += 1
        previews = [:]
        wordsAreStale = true
        undoManager.removeAllActions()
        updateUndoState()
    }

    private func pictureChanged(isReload: Bool, resetsAlignment: Bool, slot: SourceSlot) {
        if !isReload {
            // Another picture is another comparison. Saving it must not replace the file of the last one.
            titleOverride = nil
            sessionURL = nil
            recentID = nil
        }
        // Undo belongs to the previous picture.
        withAnimation(Motion.quick) { status = nil }
        if resetsAlignment {
            if slot == .reference { trimPresetA = .none } else { trimPresetB = .none }
            transform.resetAlignment()
            transform.trimA = trimPresetA.insets
            transform.trimB = trimPresetB.insets
            alignmentNote = nil
            hasCheckedAlignment = false
            if settings.linesUpPictures { fitToWidth() }
        }
        if !isReload {
            // Leave time for the two sheets to come together before anything fades.
            if hasBoth { fadeHoldUntil = CACurrentMediaTime() + (Motion.isReduced ? 0.2 : 1.2) }
            resetView()
            hasScanned = false
            comparesAnyway = false
            selectedID = nil
            isDesignPinned = false
        }
        if !timeline.hasFrames || timeline.frameCount < 2 {
            timeline = MotionTimeline()
            if stage == .motion { stage = .differences }
        }
        timeline.seek(to: timeline.maxFrameIndex)
        if stage == .motion { seek(to: timeline.maxFrameIndex) } else { showRestingPictures() }
        updateRenderingCadence()
        measureMotion()
        scan()
    }

    private func leaveExample(keeping slot: SourceSlot) {
        clearFindings()
        guideStep = nil
        timeline = MotionTimeline()
        let other: SourceSlot = slot == .reference ? .build : .reference
        setSource(.empty(slot: other), buffer: nil, slot: other)
        titleOverride = nil
    }

    func clearFindings() {
        scanTask?.cancel()
        motionTask?.cancel()
        cancelEditing()
        noteDraft = ""
        pendingNoteRect = nil
        waiting = []
        items = []
        skippedAreas = []
        measurements = []
        motion = nil
        isMotionIgnored = false
        motionNote = ""
        isMotionImportant = false
        previews = [:]
        hoveredID = nil
        tab = .differences
        topic = nil
        showsOnlyImportant = false
        showsHeatMap = false
        divergence = []
        movingA = []
        movingB = []
        summary = .empty
        relation = .comparable
        comparesAnyway = false
        hasScanned = false
        isScanning = false
        reportBeforeReload = nil
        reloadOutcome = nil
        alignmentNote = nil
        selectedID = nil
        checklist = ComponentCheckItem.defaultChecklist
        sessionNotes = ""
        undoManager.removeAllActions()
        updateUndoState()
    }

    // MARK: The title menu

    func canReload(_ slot: SourceSlot) -> Bool { SourceRequest(reloading: source(slot)) != nil && loading[slot] == nil }

    func reload(_ slot: SourceSlot) {
        guard let request = SourceRequest(reloading: source(slot)) else { return }
        load(request, into: slot, isReload: true)
    }

    func swapSides() {
        guard hasAny else { return }
        stopPlaying()
        undoManager.removeAllActions()
        updateUndoState()
        reloadOutcome = nil
        reportBeforeReload = nil
        alignmentNote = nil
        for slot in [SourceSlot.reference, .build] { cancelLoading(slot) }

        captureManager.swapSlots()
        (sourceA, sourceB) = (sourceB, sourceA)
        sourceA.slot = .reference
        sourceB.slot = .build
        (bufferA, bufferB) = (bufferB, bufferA)
        (trimPresetA, trimPresetB) = (trimPresetB, trimPresetA)
        var flipped = timeline
        (flipped.framesA, flipped.framesB) = (timeline.framesB, timeline.framesA)
        flipped.frameOffsetB = -timeline.frameOffsetB
        timeline = flipped
        let dates = (watchedDates[.reference], watchedDates[.build])
        watchedDates[.reference] = dates.1
        watchedDates[.build] = dates.0

        var next = transform
        (next.trimA, next.trimB) = (next.trimB, next.trimA)
        next.buildOffsetPixels = -next.buildOffsetPixels
        next.buildScale = min(max(1 / max(next.buildScale, 0.01), 0.25), 4)
        transform = next
        if let bufferA { renderer.upload(pixelBuffer: bufferA, to: .reference) } else { renderer.clear(slot: .reference) }
        if let bufferB { renderer.upload(pixelBuffer: bufferB, to: .build) } else { renderer.clear(slot: .build) }

        pictureRevision += 1
        previews = [:]
        wordsAreStale = false
        waiting = waiting.map { $0.swapped() }
        items = items.map { $0.swapped() }
        (movingA, movingB) = (movingB, movingA)
        motion = motion?.swapped()
        scan()
        updateStacking()
        say("Swapped. Everything reads the other way.")
    }

    func newComparison() {
        rememberInRecents()
        sessionTicket += 1
        stopPlaying()
        for slot in [SourceSlot.reference, .build] { cancelLoading(slot) }
        captureManager.stopAll()
        withAnimation(Motion.sheets) {
            clearFindings()
            timeline = MotionTimeline()
            for slot in [SourceSlot.reference, .build] { setSource(.empty(slot: slot), buffer: nil, slot: slot) }
            trimPresetA = .none
            trimPresetB = .none
            transform.resetView()
            transform.resetAlignment()
            stage = .differences
            tool = nil
            loadErrors = [:]
            guideStep = nil
            sessionURL = nil
            recentID = nil
            titleOverride = nil
            resetLook()
        }
        watchedDates = [:]
        updateRenderingCadence()
    }

    /// Every comparison begins the way Settings say, not the way the last one ended.
    private func resetLook() {
        sensitivity = settings.startingSensitivity
        visionSimulation = .none
        blendStyle = .normal
        mix = 0.5
    }

    /// Takes one picture away. The other one stays and waits for a new partner.
    func remove(_ slot: SourceSlot) {
        rememberInRecents()
        sessionTicket += 1
        cancelLoading(slot)
        captureManager.stopCapture(slot: slot)
        stopPlaying()
        stage = .differences
        tool = nil
        withAnimation(Motion.sheets) {
            clearFindings()
            if slot == .reference { timeline.framesA = [] } else { timeline.framesB = [] }
            setSource(.empty(slot: slot), buffer: nil, slot: slot)
            sessionURL = nil
            recentID = nil
            titleOverride = nil
        }
        watchedDates[slot] = nil
        updateRenderingCadence()
    }

    // MARK: Example

    private static let drawingExample = "Drawing the example"

    func openExample() async {
        rememberInRecents()
        sessionTicket += 1
        for slot in [SourceSlot.reference, .build] {
            cancelLoading(slot)
            loading[slot] = Self.drawingExample
        }
        captureManager.stopAll()
        let tickets = generation
        let pair = await Task.detached(priority: .userInitiated) { ExamplePair.make() }.value
        guard tickets == generation, let a = pair.design.last, let b = pair.build.last else {
            for (slot, text) in loading where text == Self.drawingExample { loading[slot] = nil }
            return
        }
        stopPlaying()
        clearFindings()
        resetLook()
        trimPresetA = .none
        trimPresetB = .none
        transform.resetAlignment()
        sessionURL = nil
        setSource(SourceDescriptor(slot: .reference, kind: .demo(name: ExamplePair.name), displayName: "Example", subtitle: "Example design", pixelSize: a.buffer.size), buffer: a.buffer, slot: .reference)
        setSource(SourceDescriptor(slot: .build, kind: .demo(name: ExamplePair.name), displayName: "Example", subtitle: "Example build", pixelSize: b.buffer.size), buffer: b.buffer, slot: .build)
        timeline = MotionTimeline(framesA: pair.design, framesB: pair.build, fps: ExamplePair.fps, frameOffsetB: 0, currentFrame: pair.design.count - 1)
        watchedDates = [:]
        loading = [:]
        loadErrors = [:]
        pictureChanged(isReload: false, resetsAlignment: true, slot: .build)
    }

    // MARK: Paste and drop

    func paste(into preferred: SourceSlot? = nil) {
        let slot = preferred ?? firstFreeSlot
        let board = NSPasteboard.general
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty {
            open(files, preferred: slot)
            return
        }
        // Raw data first: it keeps every pixel of a Retina screenshot.
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = board.data(forType: type), let picture = Self.picture(from: data) {
                load(.picture(picture, name: "Pasted picture"), into: slot)
                return
            }
        }
        if let image = NSImage(pasteboard: board), let picture = Self.picture(from: image) {
            load(.picture(picture, name: "Pasted picture"), into: slot)
            return
        }
        if let text = board.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           text.hasPrefix("http") || text.hasPrefix("localhost") || text.hasPrefix("127.0.0.1"), SourceRequest.address(text) != nil {
            load(Self.linkRequest(text, preset: settings.webPreset), into: slot)
            return
        }
        say("There is no picture, file or link on the clipboard")
    }

    /// Files and links dropped on the window. Two at once are the design and the build.
    func open(_ urls: [URL], preferred: SourceSlot? = nil) {
        guard let first = urls.first else { return }
        func request(_ url: URL) -> SourceRequest { url.isFileURL ? .file(url) : Self.linkRequest(url.absoluteString, preset: settings.webPreset) }
        if urls.count >= 2 {
            // Two new pictures are a new comparison. Notes and skipped areas belong to the old one.
            if hasAny { newComparison() }
            load(request(first), into: .reference)
            load(request(urls[1]), into: .build)
        } else {
            load(request(first), into: preferred ?? firstFreeSlot)
        }
    }

    func drop(_ image: NSImage, into slot: SourceSlot) {
        guard let picture = Self.picture(from: image) else { return }
        load(.picture(picture, name: "Dropped picture"), into: slot)
    }

    static func linkRequest(_ text: String, preset: DevicePreset) -> SourceRequest {
        FigmaClient.isFigmaFrameURL(text) ? .figma(text, scale: 2) : .web(text, preset)
    }

    private var firstFreeSlot: SourceSlot { sourceA.kind == .empty && loading[.reference] == nil ? .reference : .build }

    private static func picture(from data: Data) -> PixelBuffer? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return PixelBuffer.from(cgImage: image)
    }

    private static func picture(from image: NSImage) -> PixelBuffer? {
        image.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap { PixelBuffer.from(cgImage: $0) }
    }

    func chooseFile(for slot: SourceSlot) {
        let panel = NSOpenPanel()
        panel.message = slot == .reference ? "Choose the design" : "Choose the build"
        panel.allowedContentTypes = [.image, .movie, .html] + (UTType(filenameExtension: "parity").map { [$0] } ?? [])
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { open(panel.urls, preferred: slot) }
    }

    // MARK: Windows

    func refreshWindows() async {
        isRefreshingWindows = true
        defer { isRefreshingWindows = false }
        do {
            windows = try await captureManager.refreshWindows()
            pickerError = nil
            windowThumbnails = await captureManager.captureThumbnails(for: windows)
        } catch {
            windows = []
            pickerError = "macOS asks for your permission before Parity can see other windows."
        }
    }

    private func connect(to window: CapturableWindowInfo, slot: SourceSlot, ticket: Int) async throws {
        let info = try await captureManager.startCapture(
            windowID: window.id, slot: slot,
            onFrame: { [weak self] slot, frame in self?.receive(frame, slot: slot) },
            onStopped: { [weak self] slot in self?.windowClosed(slot) }
        )
        guard generation[slot] == ticket, !Task.isCancelled else {
            captureManager.stopCapture(slot: slot)
            return
        }
        stopPlaying()
        if sourceA.kind.isDemo { leaveExample(keeping: slot) }
        reloadOutcome = nil
        setSource(SourceDescriptor(slot: slot, kind: .liveWindow(windowID: info.id, appName: info.appName, title: info.title),
                                   displayName: info.appName, subtitle: info.title, pixelSize: info.size), buffer: nil, slot: slot)
        if slot == .reference { timeline.framesA = [] } else { timeline.framesB = [] }
        watchedDates[slot] = nil
        pictureChanged(isReload: false, resetsAlignment: true, slot: slot)
        if slot == .reference {
            trimPresetA = window.suggestedTrim
            transform.trimA = window.suggestedTrim.insets
        } else {
            trimPresetB = window.suggestedTrim
            transform.trimB = window.suggestedTrim.insets
        }
    }

    private func windowClosed(_ slot: SourceSlot) {
        guard case .liveWindow(_, let app, let title) = source(slot).kind else { return }
        freeze(slot, app: app, title: title)
        say("\(app) was closed. Its last picture stays")
    }

    private func freeze(_ slot: SourceSlot, app: String, title: String) {
        if slot == .reference { sourceA.kind = .frozenCapture(appName: app, title: title) } else { sourceB.kind = .frozenCapture(appName: app, title: title) }
        updateRenderingCadence()
    }

    private func receive(_ frame: CVPixelBuffer, slot: SourceSlot) {
        guard source(slot).kind.isLiveStream else { return }
        renderer.upload(cvPixelBuffer: frame, to: slot)
        let size = PixelSize(width: CVPixelBufferGetWidth(frame), height: CVPixelBufferGetHeight(frame))
        if source(slot).pixelSize != size {
            if slot == .reference { sourceA.pixelSize = size } else { sourceB.pixelSize = size }
        }

        let now = CFAbsoluteTimeGetCurrent()
        let recording = isRecording
        guard !extracting.contains(slot), now - (lastExtraction[slot] ?? 0) >= (recording ? 1.0 / 120 : 0.28) else { return }
        lastExtraction[slot] = now
        extracting.insert(slot)
        let box = SendablePixelBufferBox(pixelBuffer: frame), elapsed = now - recordingStart
        Task.detached(priority: recording ? .userInitiated : .utility) { [weak self] in
            let full = ScreenCaptureManager.convertToPixelBuffer(box.pixelBuffer)
            // Recording keeps many frames, so they are stored smaller.
            let buffer = recording ? full?.downscaled(maxDimension: 1280) : full
            await self?.keep(buffer, slot: slot, elapsed: elapsed, recording: recording)
        }
    }

    private func keep(_ buffer: PixelBuffer?, slot: SourceSlot, elapsed: Double, recording: Bool) {
        extracting.remove(slot)
        guard source(slot).kind.isLiveStream, let buffer else { return }
        if slot == .reference { bufferA = buffer } else {
            bufferB = buffer
            renderer.measureGround(of: buffer)
        }
        guard recording, isRecording else {
            // A scan that has started is allowed to finish, or a moving window would never get an answer.
            if !isScanning { scan() }
            refreshLoupe()
            return
        }
        var frames = recorded[slot] ?? []
        frames.append(CapturedFrame(id: frames.count, timestampSeconds: elapsed, buffer: buffer))
        recorded[slot] = frames
        if frames.count >= 240 { toggleRecording() }
    }

    func toggleRecording() {
        guard isRecording else {
            guard isLive else {
                say("Connect a window first, then record it")
                return
            }
            stopPlaying()
            recorded = [:]
            recordingStart = CFAbsoluteTimeGetCurrent()
            isRecording = true
            updateRenderingCadence()
            return
        }
        isRecording = false
        for slot in [SourceSlot.reference, .build] {
            if case .liveWindow(_, let app, let title) = source(slot).kind {
                captureManager.stopCapture(slot: slot)
                freeze(slot, app: app, title: title)
            }
        }
        func frames(_ slot: SourceSlot, _ still: PixelBuffer?) -> [CapturedFrame] {
            if let recorded = recorded[slot], !recorded.isEmpty { return recorded }
            return still.map { [CapturedFrame(id: 0, timestampSeconds: 0, buffer: $0)] } ?? []
        }
        let a = frames(.reference, bufferA), b = frames(.build, bufferB)
        recorded = [:]
        let count = max(a.count, b.count)
        guard count > 1 else {
            say("Nothing moved while recording")
            updateRenderingCadence()
            return
        }
        func span(_ frames: [CapturedFrame]) -> Double { (frames.last?.timestampSeconds ?? 0) - (frames.first?.timestampSeconds ?? 0) }
        let length = max(span(a), span(b))
        // The last frames are what the movement comes to rest on.
        if let last = a.last { bufferA = last.buffer }
        if let last = b.last { bufferB = last.buffer }
        timeline = MotionTimeline(framesA: a, framesB: b, fps: length > 0.05 ? min(120, max(5, Double(count - 1) / length)) : 60)
        measureMotion()
        stage = .motion
        updateRenderingCadence()
    }

    // MARK: Files that change

    func startWatchingFiles() {
        watcherTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(900))
                guard let self else { return }
                if self.settings.reloadsChangedFiles, !self.watchedDates.isEmpty { self.checkFiles() }
            }
        }
    }

    private func checkFiles() {
        for (slot, known) in watchedDates where loading[slot] == nil {
            guard case .file(let url)? = SourceRequest(reloading: source(slot)),
                  let date = Self.modificationDate(of: url), date > known else { continue }
            watchedDates[slot] = date
            Task { [weak self] in
                // Give the other app a moment to finish writing.
                try? await Task.sleep(for: .milliseconds(200))
                self?.load(.file(url), into: slot, isReload: true)
            }
        }
    }

    /// For a web page, the newest of the page and the styles and scripts beside it.
    static func modificationDate(of url: URL) -> Date? {
        func date(_ url: URL) -> Date? {
            (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        }
        var dates = [date(url)]
        if MediaAssetLoader.supportedHTMLExtensions.contains(url.pathExtension.lowercased()),
           let siblings = try? FileManager.default.contentsOfDirectory(at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
            dates += siblings.filter { ["css", "js", "svg", "html"].contains($0.pathExtension.lowercased()) }.prefix(48).map(date)
        }
        return dates.compactMap { $0 }.max()
    }

    // MARK: Links from the command line

    /// `parity://demo` and `parity://compare?a=…&b=…&mode=split|onion|diff|sbs&autoAlign=1&autoScan=1&tokens=tailwind`
    func openLink(_ url: URL) async {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let query = Dictionary(items.compactMap { item in item.value.flatMap { $0.isEmpty ? nil : (item.name.lowercased(), $0) } }, uniquingKeysWith: { $1 })
        func isOn(_ key: String) -> Bool { ["1", "true"].contains(query[key]?.lowercased() ?? "") }

        setMode(query["view"]?.lowercased() == "visual" ? .visual : .engineer, remember: false)
        if let tokens = query["tokens"] {
            if tokens.lowercased() == "tailwind" { settings.useBuiltInTokens() } else { settings.loadTokens(from: URL(fileURLWithPath: tokens)) }
        }
        if url.host?.lowercased() == "demo" { return await openExample() }

        if query["fullpage"] != nil { settings.webFullPage = isOn("fullpage") }
        let scale = query["scale"].flatMap(Double.init).map { min(max($0, 1), 3) } ?? 2
        var preset = settings.webPreset
        if let size = query["viewport"]?.lowercased().split(separator: "x").compactMap({ Int($0) }), size.count == 2 {
            linkWebSize = (min(max(size[0], 200), 4096), min(max(size[1], 200), 4096), scale)
            preset = .custom
        } else { linkWebSize = nil }
        if query["a"] != nil, query["b"] != nil, hasAny { newComparison() }
        var tasks: [Task<Void, Never>] = []
        for (key, slot) in [("a", SourceSlot.reference), ("b", .build)] {
            guard let raw = query[key] else { continue }
            let lower = raw.lowercased()
            let request: SourceRequest = if lower == "simulator" || lower.hasPrefix("simulator://") { .simulator }
                else if FigmaClient.isFigmaFrameURL(raw) { .figma(raw, scale: scale) }
                else if lower.hasPrefix("http://") || lower.hasPrefix("https://") { .web(raw, preset) }
                else { .file(raw.hasPrefix("file://") ? URL(string: raw) ?? URL(fileURLWithPath: raw) : URL(fileURLWithPath: raw)) }
            tasks.append(load(request, into: slot))
        }
        for task in tasks { await task.value }
        switch query["mode"]?.lowercased() {
        case "split": stage = .split
        case "onion", "overlay": stage = .overlay
        case "diff", "heatmap", "differences": stage = .differences
        case "sbs", "sidebyside", "side-by-side": stage = .sideBySide
        default: break
        }
        if isOn("autoalign") { lineUp() }
    }

    /// Lines the pictures up on request, whatever the size of the shift.
    func lineUp() {
        guard let a = bufferA, let b = bufferB else { return }
        let transform = transform, revision = pictureRevision
        Task { [weak self] in
            let offset = await Task.detached(priority: .userInitiated) {
                SpatialAligner.estimateOffset(reference: a, build: b, transform: transform, maxSearchPixels: 48).offsetPixels
            }.value
            guard let self, revision == self.pictureRevision else { return }
            guard offset != transform.buildOffsetPixels else { return self.say("The pictures are lined up already") }
            self.rememberForUndo("Line Up")
            self.transform.buildOffsetPixels = offset
            self.scan()
            self.say("Lined up", action: "Undo") { [weak self] in self?.undo() }
        }
    }
}
