import AppKit
import ParityCore
import SwiftUI
import UniformTypeIdentifiers

/// A comparison that can be opened again, shown on the start screen.
struct RecentComparison: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var detail: String
    var date: Date

    static var folder: URL {
        // The self-check has a place of its own and never sees what a person has compared.
        AppSettings.isVerificationRun
            ? FileManager.default.temporaryDirectory.appending(path: "ParityCheck-\(ProcessInfo.processInfo.processIdentifier)", directoryHint: .isDirectory)
            : URL.applicationSupportDirectory.appending(path: "Parity/Recent", directoryHint: .isDirectory)
    }

    /// Where both pictures came from. The same pair again takes the place of its old entry.
    var origin: String?

    var file: URL { Self.folder.appending(path: "\(id.uuidString).parity") }
    var thumbnail: URL { Self.folder.appending(path: "\(id.uuidString).png") }
    private static var index: URL { folder.appending(path: "index.json") }

    static func load() -> [RecentComparison] {
        guard let data = try? Data(contentsOf: index),
              let list = try? JSONDecoder().decode([RecentComparison].self, from: data) else { return [] }
        return list.filter { FileManager.default.fileExists(atPath: $0.file.path) }
    }

    static func save(_ list: [RecentComparison]) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(list).write(to: index, options: .atomic)
    }

    func delete() {
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: thumbnail)
    }
}

/// Notes, reports, copied text, pictures and saved comparisons.
extension ParityViewModel {
    // MARK: Notes and areas

    func finishNoteBox(_ rect: NormalizedRect) {
        draftNoteRect = nil
        guard rect.width >= 0.01, rect.height >= 0.006 else { return }
        guard tool != .skip else { return skip(rect) }
        withAnimation(Motion.panel) {
            pendingNoteRect = rect
            tab = .notes
        }
    }

    func addNote(_ text: String) {
        guard let rect = pendingNoteRect, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        keepNote(text, at: rect)
        withAnimation(Motion.quick) { tool = nil }
    }

    func keepNote(_ text: String, at rect: NormalizedRect) {
        rememberForUndo("Add Note")
        withAnimation(Motion.quick) {
            items.append(AnnotationItem(index: items.count + 1, title: "Note", note: text.trimmingCharacters(in: .whitespacesAndNewlines), severity: .visual, rect: rect, isNote: true))
            pendingNoteRect = nil
            noteDraft = ""
        }
    }

    func skip(_ rect: NormalizedRect) {
        rememberForUndo("Skip Area")
        withAnimation(Motion.quick) {
            skippedAreas.append(IgnoreRegion(rect: rect, label: "Not checked"))
            tool = nil
        }
        scan()
        say("This area is no longer checked.", action: "Undo") { [weak self] in self?.undo() }
    }

    func editNote(_ id: UUID, text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let index = items.firstIndex(where: { $0.id == id }), items[index].note != text else { return }
        rememberForUndo("Edit Note")
        items[index].note = text
    }

    func deleteNote(_ id: UUID) {
        rememberForUndo("Delete Note")
        withAnimation(Motion.quick) {
            if editingNoteID == id { cancelEditing() }
            items.removeAll { $0.id == id }
        }
        say("Note deleted.", action: "Undo") { [weak self] in self?.undo() }
    }

    func checkAreaAgain(_ id: UUID) {
        rememberForUndo("Check Area Again")
        withAnimation(Motion.quick) { skippedAreas.removeAll { $0.id == id } }
        scan()
    }

    func finishMeasurement() {
        defer { draftMeasurement = nil }
        guard let m = draftMeasurement, hypot(m.endUV.x - m.startUV.x, m.endUV.y - m.startUV.y) >= 0.004 else { return }
        rememberForUndo("Measure")
        measurements.append(m)
    }

    func clearMeasurements() {
        guard !measurements.isEmpty else { return }
        rememberForUndo("Clear Measurements")
        measurements = []
    }

    // MARK: Text

    var fixContext: FixInstructions.Context {
        func describe(_ source: SourceDescriptor) -> String {
            source.kind.isDemo ? source.subtitle : [source.displayName, source.subtitle].filter { !$0.isEmpty }.joined(separator: ", ")
        }
        return FixInstructions.Context(designName: describe(sourceA), buildName: describe(sourceB))
    }

    var fixText: String { FixInstructions.render(report, context: fixContext) }

    /// - Parameter isQuiet: the button says it by itself.
    func copyFixes(isQuiet: Bool = false) {
        guard hasBoth, !isUnrelated else { return }
        commitTexts()
        Self.copy(fixText)
        if !isQuiet { say(report.shown.count == 1 ? "Copied 1 fix." : "Copied \(report.shown.count) fixes.") }
    }

    /// Both sides of one difference next to each other.
    func copyPicture(of difference: Difference) {
        guard let pair = previews[difference.id] else { return }
        let height = CGFloat(max(pair.design.height, pair.build.height)), gap = CGFloat(16)
        let image = NSImage(size: NSSize(width: CGFloat(pair.design.width + pair.build.width) + gap, height: height), flipped: false) { _ in
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: CGFloat(pair.design.width + pair.build.width) + gap, height: height).fill()
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.draw(pair.design, in: CGRect(x: 0, y: 0, width: pair.design.width, height: pair.design.height))
            context.draw(pair.build, in: CGRect(x: CGFloat(pair.design.width) + gap, y: 0, width: CGFloat(pair.build.width), height: CGFloat(pair.build.height)))
            return true
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
        say("Copied the picture of both sides.")
    }

    func copyFix(_ difference: Difference) {
        commitTexts()
        let difference = report[id: difference.id] ?? difference
        Self.copy(isEngineer ? FixInstructions.render(single: difference, in: report, context: fixContext) : difference.sentence)
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Report

    func makeReport() async -> String {
        commitTexts()
        let a = bufferA, b = bufferB, transform = transform, report = report, comment = sessionNotes
        let title = title, design = sourceA.kind.isDemo ? "example" : sourceA.displayName, build = sourceB.kind.isDemo ? "example" : sourceB.displayName
        let date = Date.now.formatted(date: .long, time: .omitted)
        return await Task.detached(priority: .userInitiated) {
            let whole = NormalizedRect(x: 0, y: 0, width: 1, height: 1), size = a?.size ?? .zero
            func png(_ buffer: PixelBuffer?, _ slot: SourceSlot) -> Data? {
                buffer?.extractAlignedRegion(rect: whole, slot: slot, referenceSize: size, transform: transform)?.downscaled(maxDimension: 1800).encodePNG()
            }
            return ComparisonReport.html(.init(
                title: title, designName: design, buildName: build, date: date, report: report,
                designPNG: png(a, .reference), buildPNG: png(b, .build), aspectRatio: transform.contentPixelSize(referenceSize: size).aspectRatio,
                comment: comment.trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }.value
    }

    func reportFile() async throws -> URL {
        let name = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        // A folder of its own, or a second window with the same title would replace the file before it is sent.
        let folder = FileManager.default.temporaryDirectory.appending(path: "ParityReports/\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "\(name).html")
        try await makeReport().write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func saveReport() {
        guard let url = askWhereToSave(name: "\(title).html", type: .html) else { return }
        Task {
            do {
                try await makeReport().write(to: url, atomically: true, encoding: .utf8)
                saved(url)
            } catch { say("The report could not be saved. \(error.localizedDescription)") }
        }
    }

    private func askWhereToSave(name: String, type: UTType?) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name.replacingOccurrences(of: "/", with: "-")
        if let type { panel.allowedContentTypes = [type] }
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func saved(_ url: URL) {
        say("Saved \(url.lastPathComponent)", action: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    func exportContext() -> DiffExportContext {
        let shown = Set(report.shown.map(\.id) + report.notes.map(\.id))
        let ignored = report.ignored.compactMap(\.rect).map { IgnoreRegion(rect: $0, label: "Ignored on purpose") }
        return DiffExportContext(
            sourceA: sourceA, sourceB: sourceB, devicePreset: exportPreset, globalSummary: summary,
            annotations: items.filter { shown.contains($0.id) }, measurements: measurements, ignoreRegions: skippedAreas + ignored,
            checklist: checklist, transform: transform,
            timeline: timeline.hasFrames ? TimelineExportInfo(
                frameCountA: timeline.framesA.count, frameCountB: timeline.framesB.count, currentFrame: timeline.currentFrame,
                fps: timeline.fps, frameOffsetB: timeline.frameOffsetB
            ) : nil,
            thresholdDeltaE: sensitivity, diffAmplification: 3, useCIEDE2000: settings.colorFormula == .e2000,
            ignoreAntialiasing: settings.ignoresAntialiasing, notes: sessionNotes
        )
    }

    private var exportPreset: DevicePreset {
        for kind in [sourceB.kind, sourceA.kind] {
            switch kind {
            case .webURL(_, let preset), .htmlFile(_, let preset): return preset
            default: continue
            }
        }
        return settings.webPreset
    }

    func saveBundle() {
        guard let url = askWhereToSave(name: "\(title) differences", type: nil) else { return }
        let context = exportContext(), a = bufferA, b = bufferB
        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                _ = try await Task.detached(priority: .userInitiated) {
                    try AIPromptExporter.writeBundle(to: url, context: context, reference: a, build: b, includeInteractiveHTML: true)
                }.value
                saved(url)
            } catch { say("The folder could not be saved. \(error.localizedDescription)") }
        }
    }

    // MARK: Pictures and video

    /// The current view without the space around it.
    func renderView(maxSide: Int = 4096) -> CGImage? {
        let size = contentSize
        guard !size.isEmpty else { return nil }
        let isWide = stage == .sideBySide
        let scale = min(1, Double(maxSide) / Double(max(size.width * (isWide ? 2 : 1), size.height)))
        var tight = transform
        tight.margins = .zero
        tight.isStacked = false
        renderer.transform = tight
        defer { syncRenderer() }
        return renderer.renderOffscreenCGImage(
            pixelWidth: Int(Double(size.width * (isWide ? 2 : 1)) * scale), pixelHeight: Int(Double(size.height) * scale), backingScale: 1
        )
    }

    func copyPicture() {
        guard let png = renderView().flatMap({ PixelBuffer.from(cgImage: $0) })?.encodePNG() else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(png, forType: .png)
        say("Copied the picture")
    }

    func savePicture() {
        guard let png = renderView().flatMap({ PixelBuffer.from(cgImage: $0) })?.encodePNG(),
              let url = askWhereToSave(name: "\(title).png", type: .png) else { return }
        do {
            try png.write(to: url, options: .atomic)
            saved(url)
        } catch { say("The picture could not be saved. \(error.localizedDescription)") }
    }

    /// Movement side by side, or a still pair with the divider sweeping across.
    func saveVideo(asGIF: Bool) {
        guard hasBoth, !isExporting, let url = askWhereToSave(name: "\(title).\(asGIF ? "gif" : "mp4")", type: asGIF ? .gif : .mpeg4Movie) else { return }
        isExporting = true
        stopPlaying()
        Task {
            defer { isExporting = false }
            do {
                try await writeVideo(to: url, asGIF: asGIF)
                saved(url)
            } catch { say("The video could not be saved. \(error.localizedDescription)") }
        }
    }

    func writeVideo(to url: URL, asGIF: Bool) async throws {
        let before = (stage, transform, timeline.currentFrame)
        let size = contentSize
        var frames: [CGImage] = []
        let fps: Double
        let limit = asGIF ? 900 : 1600
        if hasMotion {
            stage = .sideBySide
            transform.resetView()
            let step = max(1, (timeline.frameCount + (asGIF ? 47 : 239)) / (asGIF ? 48 : 240))
            fps = min(asGIF ? 24 : 120, max(6, timeline.fps / Double(step)))
            for frame in stride(from: 0, to: timeline.frameCount, by: step) {
                seek(to: frame)
                if let image = renderEven(size, wide: true, limit: limit) { frames.append(image) }
                await Task.yield()
            }
        } else {
            stage = .split
            transform.resetView()
            fps = asGIF ? 18 : 60
            let count = asGIF ? 36 : 120
            for index in 0..<count {
                transform.splitPosition = 0.04 + 0.92 * (0.5 - 0.5 * cos(Double(index) / Double(count) * .pi * 2))
                if let image = renderEven(size, wide: false, limit: limit) { frames.append(image) }
                await Task.yield()
            }
        }
        stage = before.0
        transform = before.1
        if stage == .motion { seek(to: before.2) } else { showRestingPictures() }
        let result = frames
        if asGIF {
            try await Task.detached(priority: .userInitiated) { try MediaAssetLoader.exportAnimatedGIF(frames: result, fps: fps, to: url) }.value
        } else {
            try await MediaAssetLoader.exportMP4(frames: result, fps: fps, to: url)
        }
    }

    /// Video needs even side lengths.
    private func renderEven(_ size: PixelSize, wide: Bool, limit: Int) -> CGImage? {
        let width = Double(size.width * (wide ? 2 : 1)), height = Double(size.height)
        let scale = min(1, Double(limit) / max(width, height))
        var tight = transform
        tight.margins = .zero
        tight.isStacked = false
        renderer.transform = tight
        defer { syncRenderer() }
        return renderer.renderOffscreenCGImage(pixelWidth: max(2, Int(width * scale) / 2 * 2), pixelHeight: max(2, Int(height * scale) / 2 * 2), backingScale: 1)
    }

    // MARK: Saved comparisons

    func document() -> ParitySessionDocument {
        commitTexts()
        func embedded(_ source: SourceDescriptor, _ buffer: PixelBuffer?) -> Data? {
            switch source.kind {
            case .clipboard, .frozenCapture, .liveWindow: buffer?.encodePNG()
            default: nil
            }
        }
        return ParitySessionDocument(
            sourceA: sourceA, sourceB: sourceB, mode: stage.renderMode, transform: transform, devicePreset: exportPreset,
            trimPresetA: trimPresetA, trimPresetB: trimPresetB, onionOpacity: mix, onionStyle: blendStyle,
            diffThreshold: sensitivity, diffAmplification: 3, flickerHz: 1.6, emulateReducedMotion: settings.webReducesMotion,
            ignoreAntialiasing: settings.ignoresAntialiasing, canvasBackdrop: settings.backdrop, colorBlindnessMode: visionSimulation,
            annotations: items + waiting, measurements: measurements, ignoreRegions: skippedAreas, checklist: checklist, notes: sessionNotes,
            timelineCurrentFrame: timeline.hasFrames ? timeline.currentFrame : nil,
            timelineFrameOffsetB: timeline.hasFrames ? timeline.frameOffsetB : nil,
            timelineLoopStart: timeline.loopStart, timelineLoopEnd: timeline.loopEnd,
            embeddedPNGDataA: embedded(sourceA, bufferA), embeddedPNGDataB: embedded(sourceB, bufferB), isMotionIgnored: isMotionIgnored,
            motionNote: motionNote, isMotionImportant: isMotionImportant
        )
    }

    func save(asNew: Bool) {
        guard hasAny, let url = asNew ? askWhereToSave(name: "\(title).parity", type: UTType(filenameExtension: "parity"))
            : sessionURL ?? askWhereToSave(name: "\(title).parity", type: UTType(filenameExtension: "parity")) else { return }
        do {
            try document().encodeJSON().write(to: url, options: .atomic)
            sessionURL = url
            titleOverride = url.deletingPathExtension().lastPathComponent
            saved(url)
        } catch { say("The comparison could not be saved. \(error.localizedDescription)") }
    }

    func chooseSession() {
        let panel = NSOpenPanel()
        panel.message = "Open a saved comparison"
        panel.allowedContentTypes = [UTType(filenameExtension: "parity"), .json].compactMap { $0 }
        if panel.runModal() == .OK, let url = panel.url { Task { await openSession(from: url) } }
    }

    func openSession(from url: URL, recent: RecentComparison? = nil) async {
        let document: ParitySessionDocument
        do {
            document = try ParitySessionDocument.decodeJSON(Data(contentsOf: url))
        } catch {
            say("\(recent?.title ?? url.lastPathComponent) could not be opened")
            return
        }
        newComparison()
        var ticket = sessionTicket
        if document.sourceA.kind.isDemo {
            // The example counts as something new as well.
            ticket += 1
            await openExample()
        } else {
            let a = restore(document.sourceA, png: document.embeddedPNGDataA, slot: .reference)
            let b = restore(document.sourceB, png: document.embeddedPNGDataB, slot: .build)
            await a?.value
            await b?.value
        }
        // Something else was opened here while the pictures were loading.
        guard ticket == sessionTicket else { return }
        if recent == nil {
            sessionURL = url
            titleOverride = url.deletingPathExtension().lastPathComponent
        } else {
            titleOverride = recent?.title
            recentID = recent?.id
        }

        sensitivity = document.diffThreshold
        var next = document.transform
        next.margins = transform.margins
        next.isStacked = transform.isStacked
        transform = next
        trimPresetA = document.trimPresetA
        trimPresetB = document.trimPresetB
        alignmentNote = nil
        hasCheckedAlignment = true
        mix = document.onionOpacity
        blendStyle = document.onionStyle
        visionSimulation = document.colorBlindnessMode
        measurements = document.measurements
        checklist = document.checklist
        sessionNotes = document.notes
        isMotionIgnored = document.isMotionIgnored
        motionNote = document.motionNote
        isMotionImportant = document.isMotionImportant
        items = document.annotations.map { $0.migrated() }
        skippedAreas = document.ignoreRegions
        if timeline.hasFrames {
            timeline.frameOffsetB = document.timelineFrameOffsetB ?? 0
            timeline.loopStart = document.timelineLoopStart
            timeline.loopEnd = document.timelineLoopEnd
            if timeline.frameOffsetB != 0 { remeasureCurve() }
        }
        stage = StageView(document.mode)
        wordsAreStale = true
        scan()
    }

    private func restore(_ source: SourceDescriptor, png: Data?, slot: SourceSlot) -> Task<Void, Never>? {
        if let png, let image = CGImageSourceCreateWithData(png as CFData, nil).flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }),
           let buffer = PixelBuffer.from(cgImage: image) {
            var source = source
            if case .liveWindow(_, let app, let title) = source.kind { source.kind = .frozenCapture(appName: app, title: title) }
            setSource(source, buffer: buffer, slot: slot)
            return nil
        }
        guard let request = SourceRequest(reloading: source) else { return nil }
        return load(request, into: slot)
    }

    // MARK: Recent comparisons

    /// Keeps what is open, with its notes and ignored items, so that starting over loses nothing.
    func rememberInRecents() {
        guard settings.keepsRecent, hasBoth, !sourceA.kind.isDemo,
              let data = try? document().encodeJSON() else { return }
        let title = title
        var list = RecentComparison.load()
        // Only pictures that can be found again say where they are from. Two pasted ones are never the same.
        let origin = SourceRequest(reloading: sourceA) != nil && SourceRequest(reloading: sourceB) != nil ? "\(sourceA.kind) \(sourceB.kind)" : nil
        let known = recentID ?? list.first { origin != nil && $0.origin == origin }?.id
        let entry = RecentComparison(id: known ?? UUID(), title: title, detail: report.headline, date: .now, origin: origin)
        recentID = entry.id
        list.removeAll { $0.id == entry.id }
        list.insert(entry, at: 0)
        for old in list.dropFirst(6) { old.delete() }
        list = Array(list.prefix(6))
        RecentComparison.save(list)
        try? data.write(to: entry.file, options: .atomic)
        try? bufferB?.downscaled(maxDimension: 320).encodePNG()?.write(to: entry.thumbnail, options: .atomic)
        recents = list
    }

    func openRecent(_ recent: RecentComparison) { Task { await openSession(from: recent.file, recent: recent) } }

    static func clearRecents() {
        RecentComparison.load().forEach { $0.delete() }
        RecentComparison.save([])
    }
}

/// Puts a link to the bundled `parity` tool on the search path of Terminal.
@Observable
@MainActor
final class ToolInstaller {
    static let shared = ToolInstaller()
    private(set) var message: String?

    static func install() { shared.message = run() }

    private static func run() -> String {
        let files = FileManager.default
        guard let tool = Bundle.main.url(forResource: "parity", withExtension: nil), files.isExecutableFile(atPath: tool.path) else {
            return "This copy of Parity has no command line tool inside."
        }
        let home = files.homeDirectoryForCurrentUser.appending(path: ".local/bin", directoryHint: .isDirectory)
        for folder in [URL(filePath: "/opt/homebrew/bin"), URL(filePath: "/usr/local/bin"), home] {
            if folder == home { try? files.createDirectory(at: folder, withIntermediateDirectories: true) }
            guard files.isWritableFile(atPath: folder.path) else { continue }
            let link = folder.appending(path: "parity")
            // Only a link made earlier is replaced, never somebody's own file.
            if (try? files.destinationOfSymbolicLink(atPath: link.path)) != nil { try? files.removeItem(at: link) }
            guard (try? files.createSymbolicLink(at: link, withDestinationURL: tool)) != nil else { continue }
            return "Installed in \(folder.path). Type \u{201C}parity\u{201D} in Terminal."
        }
        return "No folder on the search path can be written to."
    }
}
