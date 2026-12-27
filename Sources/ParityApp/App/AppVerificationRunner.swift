#if DEBUG
import AppKit
import ParityCore
import SwiftUI

/// Drives the real window through everyday tasks, checks the results and takes pictures.
/// Runs only with `--qa-verify <folder>` and never touches saved settings.
@MainActor
enum AppVerificationRunner {
    private static var hasStarted = false
    private static var failures: [String] = []
    private static var folder = URL(filePath: "/tmp")
    /// Off for real keys and clicks: that run stands on its own feet and would ask to record the screen.
    private static var takesPictures = true

    static func runIfRequested(model: ParityViewModel) {
        guard AppSettings.isVerificationRun, !hasStarted else { return }
        hasStarted = true
        setvbuf(stdout, nil, _IONBF, 0)
        let arguments = CommandLine.arguments
        if let flag = arguments.firstIndex(of: "--qa-verify"), arguments.indices.contains(flag + 1) { folder = URL(filePath: arguments[flag + 1]) }
        Task {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                // The parts stand alone, so `--qa-part example`, `files` and `keeping` can run at the same time.
                // `--qa-part input` sends keys and clicks, and comes to the front for a moment, so it runs on request only.
                let part = arguments.firstIndex(of: "--qa-part").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
                NSApp.activate()
                AppSettings.shared.appearance = .light
                await pause(1.2)
                await resize(1180, 800)
                if part == nil || part == "example" { try await checkExample(model) }
                if part == nil || part == "files" { try await checkFiles(model) }
                if part == nil || part == "keeping" { try await checkKeeping(model) }
                if part == "input" {
                    takesPictures = false
                    await checkInput(model)
                }
            } catch { failures.append("Stopped: \(error)") }
            for failure in failures { print("FAILED: \(failure)") }
            print(failures.isEmpty ? "All checks passed" : "\(failures.count) checks failed")
            fflush(stdout)
            exit(failures.isEmpty ? 0 : 1)
        }
    }

    private static func check(_ condition: Bool, _ text: String) {
        print("\(condition ? "ok" : "FAILED") \(text)")
        if !condition { failures.append(text) }
    }

    private static func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    private static func wait(_ what: String, for seconds: Double = 25, until done: () -> Bool) async {
        let end = Date.now.addingTimeInterval(seconds)
        while !done(), Date.now < end { await pause(0.05) }
        if !done() { check(false, "\(what) within \(Int(seconds)) s") }
    }

    private static func settled(_ model: ParityViewModel) async {
        await wait("Scan", for: 90) {
            guard model.hasScanned, !model.isScanning, model.loading.isEmpty else { return false }
            return model.isUnrelated || !model.items.contains { $0.isNote != true && $0.textA == nil }
        }
        await pause(1.6)
    }

    // MARK: Pictures

    private static func shot(_ name: String) async {
        guard let main = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else { return check(false, "Window for \(name)") }
        await capture(main, name)
    }

    private static func capture(_ window: NSWindow, _ name: String) async {
        guard takesPictures else { return }
        let url = folder.appending(path: "\(name).png")
        try? FileManager.default.removeItem(at: url)
        let tool = Process()
        tool.executableURL = URL(filePath: "/usr/sbin/screencapture")
        tool.arguments = ["-x", "-o", "-l\(window.windowNumber)", url.path]
        try? tool.run()
        while tool.isRunning { await pause(0.02) }
        guard !FileManager.default.fileExists(atPath: url.path), let view = window.contentView,
              let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        // Without permission to record the screen only the interface can be drawn, not the Metal picture.
        view.cacheDisplay(in: view.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func resize(_ width: CGFloat, _ height: CGFloat) async {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else { return }
        let top = window.frame.maxY
        window.setFrame(NSRect(x: window.frame.minX, y: top - height, width: width, height: height), display: true)
        await pause(0.5)
    }

    private static func png(_ name: String, _ buffer: PixelBuffer) throws -> URL {
        let url = folder.appending(path: name)
        try buffer.encodePNG()?.write(to: url)
        return url
    }

    // MARK: The run

    private static func checkExample(_ model: ParityViewModel) async throws {
        let settings = AppSettings.shared
        await shot("01-start-light")
        settings.appearance = .dark
        model.recents = ["Checkout", "Profile, iPhone Simulator", "Ticket"].map {
            RecentComparison(id: UUID(), title: $0, detail: "3 differences, 1 ignored", date: .now.addingTimeInterval(-90000))
        }
        await pause(0.7)
        await shot("01-start-recents-dark")
        model.recents = []
        settings.appearance = .light
        await pause(0.4)
        model.pickingSlot = .reference
        await pause(0.6)
        await shot("02-picker-light")
        model.pickingSlot = nil

        // The example, in both modes
        await model.openExample()
        await settled(model)
        let found = model.report.shown.count
        check(found == 5, "The example has 5 differences, found \(found)")
        check(model.report.shown.contains { $0.name == "Show ticket" }, "Areas are named by their wording: \(model.report.shown.map(\.name))")
        check(model.report.shown.contains { $0.summary.contains("\u{201C}14\u{201D}") || $0.summary.contains("something else") }, "The changed seat is not called a shift")
        check(model.motion?.delayMilliseconds == 50, "The build starts 50 ms late")
        model.report.all.forEach { print("   \($0.number). \($0.sentence)") }
        await shot("03-differences-light")

        if let view = model.renderView(), let picture = PixelBuffer.from(cgImage: view) {
            let quiet = picture.sampleNormalized(u: 0.2, v: 0.075), button = picture.sampleNormalized(u: 0.2, v: 0.75)
            check(quiet.r == quiet.g && quiet.g == quiet.b, "What matches is grey: \(quiet.displayHex)")
            check(Int(button.r) - Int(button.b) > 80, "What differs keeps its color: \(button.displayHex)")
        } else { check(false, "The view can be drawn") }

        let button = model.report.shown.first { $0.name == "Show ticket" } ?? model.report.shown[2]
        model.select(button.id)
        await pause(0.8)
        await shot("04-card-visual-light")
        model.setMode(.engineer, remember: false)
        await pause(0.8)
        check(model.selectedID == button.id && model.report.shown.count == found, "Changing the mode keeps the selection and the count")
        await shot("05-engineer-light")
        settings.appearance = .dark
        await pause(0.8)
        await shot("05-engineer-dark")
        settings.appearance = .light
        await pause(0.4)
        withAnimation { model.isAdjusting = true }
        await pause(0.9)
        await shot("06-engineer-adjust-light")
        settings.appearance = .dark
        await pause(0.8)
        await shot("07-engineer-adjust-dark")
        model.isAdjusting = false
        model.showsHeatMap = true
        await pause(0.8)
        await shot("08-heat-map-dark")
        model.showsHeatMap = false
        model.setMode(.visual, remember: false)
        model.select(nil)
        await pause(0.8)
        await shot("09-differences-dark")

        // Ignore, undo, bring back
        model.ignore(button, movesOn: false)
        check(model.report.ignored.count == 1 && model.report.shown.count == found - 1, "Ignoring takes one off the count")
        await pause(0.6)
        await shot("10-ignored-dark")
        model.undo()
        check(model.report.ignored.isEmpty, "Undo brings it back")
        settings.appearance = .light

        // The ruler
        model.sensitivity = 12
        check(model.report.hidden.count == 1 && model.report.headline.contains("1 hidden"), "Hidden changes are counted: \(model.report.headline)")
        await pause(0.7)
        await shot("11-hidden-light")
        model.sensitivity = 2.5
        await settled(model)

        // Views
        for (view, name) in [(StageView.split, "12-split-light"), (.overlay, "13-overlay-light"), (.sideBySide, "14-side-by-side-light")] {
            model.stage = view
            await pause(0.6)
            await shot(name)
        }
        model.stage = .motion
        model.seek(to: 14)
        await pause(0.9)
        await shot("15-motion-light")
        model.setMode(.engineer, remember: false)
        await pause(0.8)
        await shot("16-motion-engineer-light")
        model.playbackSpeed = 1
        model.seek(to: 0)
        model.togglePlaying()
        await wait("Playing to the end", for: 6) { !model.isPlaying }
        check(model.timeline.currentFrame == model.timeline.maxFrameIndex, "Playing stops at the end")
        model.setMode(.visual, remember: false)
        model.stage = .differences

        // Notes, measuring, loupe
        model.tool = .note
        model.finishNoteBox(NormalizedRect(x: 0.1, y: 0.23, width: 0.36, height: 0.11))
        await pause(0.7)
        await shot("17-note-light")
        model.addNote("Please use the short station name here.")
        check(model.report.notes.count == 1 && model.report.shown.count == found, "A note is counted as a note")
        model.tool = .measure
        model.draftMeasurement = MeasurementItem(startUV: SIMD2(0.0615, 0.75), endUV: SIMD2(0.9385, 0.75))
        model.finishMeasurement()
        await pause(0.6)
        await shot("18-measure-and-note-light")
        model.setMode(.engineer, remember: false)
        model.tool = .loupe
        await pause(0.4)
        let place = model.viewRect(NormalizedRect(x: 0.24, y: 0.735, width: 0, height: 0)).origin
        model.hover(point: place, uv: SIMD2(place.x / model.viewportSize.width, place.y / model.viewportSize.height))
        check((model.loupeSample?.deltaE ?? 0) > 5, "The loupe sees the changed button")
        await pause(0.4)
        await shot("19-loupe-light")
        model.tool = nil

        // What a person says about a difference stays with it
        model.setNote("Use the token for this.", for: button.id)
        model.setImportant(true, for: button.id)
        model.checklist[0].verdict = .same
        model.checklist[1].verdict = .differs
        model.checklist.append(ComponentCheckItem(name: "Dark mode"))
        check(model.report[id: button.id]?.note == "Use the token for this." && model.report.notes.count == 1, "A note on a difference is not a note of its own")
        check(model.fixText.contains("Note: Use the token for this."), "The note is in the copied fixes")
        model.tab = .notes
        await pause(0.6)
        await shot("20-notes-light")
        model.tab = .checklist
        await pause(0.6)
        await shot("20-checklist-light")
        model.setMode(.visual, remember: false)
        model.select(button.id)
        await pause(0.9)
        check(model.previews[button.id] != nil, "The chosen difference shows both sides")
        await shot("20-difference-with-note-light")
        model.lookCloser(at: model.report[id: button.id]!)
        await pause(1)
        check(model.transform.zoom > 1.5, "Look closer goes closer")
        await shot("20-closer-light")
        model.resetView()
        model.skip(NormalizedRect(x: 0.1, y: 0.365, width: 0.3, height: 0.08))
        await settled(model)
        await shot("20-skipped-light")
        check(model.report.skippedAreas.count == 1 && !model.report.all.contains { $0.name == "On time" }, "A skipped area is not checked")
        model.undo()
        await settled(model)
        check(model.report.skippedAreas.isEmpty && model.report.shown.count == found, "Undo checks it again")
        model.setMode(.engineer, remember: false)

        // Sending
        check(model.fixText.contains("Position: set to 24, 436, now 30, 440"), "Fixes are written as instructions")
        try model.fixText.write(to: folder.appending(path: "fixes.txt"), atomically: true, encoding: .utf8)
        model.sheet = .fixes
        await pause(1)
        await shot("21-fixes-light")
        model.sheet = .report
        await pause(2)
        await shot("22-report-light")
        let html = await model.makeReport()
        try html.write(to: folder.appending(path: "report.html"), atomically: true, encoding: .utf8)
        check(model.report.shown.allSatisfy { html.contains("id=\"n\($0.number)\"") }, "The report has every difference")
        model.sheet = .help
        await pause(2.6)
        await shot("23-help-light")
        model.sheet = nil
        await pause(0.6)
        let bundle = folder.appending(path: "exported-bundle", directoryHint: .isDirectory)
        let result = try AIPromptExporter.writeBundle(to: bundle, context: model.exportContext(), reference: model.bufferA, build: model.bufferB, includeInteractiveHTML: true)
        check(result.exportedFiles.count >= 12, "The folder has \(result.exportedFiles.count) files")
        let video = folder.appending(path: "movement.mp4")
        try await model.writeVideo(to: video, asGIF: false)
        let frames = try await MediaAssetLoader.loadVideoFrames(from: video).frames
        check(frames.count == model.timeline.frameCount, "The video has all \(frames.count) frames")

        // Swapping reverses everything
        model.selectedID = nil
        let before = model.report.shown.first { $0.name == "Show ticket" }?.rows.first { $0.kind == .position }
        model.swapSides()
        await settled(model)
        let after = model.report.shown.first { $0.name == "Show ticket" }?.rows.first { $0.kind == .position }
        check(before != nil && before?.design == after?.build && before?.build == after?.design, "Swap reverses values: \(String(describing: after?.design)) \(String(describing: after?.build))")
        check(model.motion?.delayMilliseconds == -50, "Swap reverses the delay")

        // Guide
        model.setMode(.visual, remember: false)
        await model.startExample(withGuide: true)
        await pause(1.5)
        for step in [0, 3] {
            model.guideStep = step
            await pause(0.6)
            await shot("24-guide-\(step + 1)-light")
        }
        model.guideStep = nil

        // Narrow window
        await resize(740, 600)
        await pause(0.8)
        await wait("A narrow window opens one difference", for: 10) { model.isNarrow && model.selectedID != nil }
        check(model.isNarrow && model.selectedID != nil, "A narrow window always has one difference open")
        await shot("25-narrow-light")
        model.setMode(.engineer, remember: false)
        model.select(model.report.shown.first { $0.name == "Show ticket" }?.id)
        await pause(0.9)
        await shot("26-narrow-engineer-light")
        model.setMode(.visual, remember: false)
        model.stage = .sideBySide
        settings.appearance = .dark
        await pause(0.9)
        await shot("27-narrow-side-by-side-dark")
        model.sheet = .report
        await pause(1.2)
        await shot("27-narrow-report-dark")
        model.sheet = nil
        model.stage = .motion
        await pause(0.9)
        await shot("27-narrow-motion-dark")
        model.stage = .differences
        await resize(1000, 640)
        await pause(0.9)
        await shot("27-small-dark")
        settings.appearance = .light
        await resize(1180, 800)

        // Settings
        guard let window = await openSettings() else { return check(false, "Settings open") }
        // On a small screen macOS makes the window fit, and leaves room for a title bar although it is hidden.
        // A build machine has 684 points, less than the settings and the bar need together.
        let bar = window.frame.height - window.contentLayoutRect.height
        let room = (window.screen?.visibleFrame.height ?? .infinity) - bar
        check(abs(window.frame.height - min(SettingsView.size.height, room)) < 1, "Settings have their full height: \(window.frame.size), room for \(room), title bar \(bar)")
        for page in SettingsPage.allCases {
            SettingsPlace.shared.page = page
            await pause(0.5)
            await capture(window, "50-settings-\(page.rawValue)-light")
        }
        SettingsPlace.shared.page = .general
        settings.appearance = .dark
        await pause(0.7)
        await capture(window, "51-settings-dark")
        settings.appearance = .light
        window.close()
    }

    private static func openSettings() async -> NSWindow? {
        guard let menu = NSApp.mainMenu?.items.first?.submenu, let index = menu.items.firstIndex(where: { $0.keyEquivalent == "," }) else { return nil }
        menu.performActionForItem(at: index)
        await pause(0.9)
        return NSApp.windows.first { $0.isVisible && abs($0.frame.width - SettingsView.size.width) < 1 }
    }

    /// Own files: a finished build, a reload, a longer page, another screen, a web page.
    private static func checkFiles(_ model: ParityViewModel) async throws {
        let settings = AppSettings.shared
        let pair = ExamplePair.make()
        let design = try png("design.png", pair.design.last!.buffer), build = try png("build.png", pair.build.last!.buffer)
        model.newComparison()
        await pause(0.8)
        await model.load(.file(design), into: .reference).value
        await pause(0.6)
        await shot("28-one-side-light")
        await model.load(.file(folder.appending(path: "missing.png")), into: .build).value
        await pause(0.4)
        check(model.loadErrors[.build] != nil, "A missing file says so")
        await shot("29-error-light")
        model.loading[.build] = "Opening localhost:3000"
        model.loadErrors[.build] = nil
        await pause(0.5)
        await shot("30-loading-light")
        model.loading[.build] = nil
        await model.load(.file(build), into: .build).value
        await settled(model)
        check(model.report.shown.count == 4, "The same pictures from files: \(model.report.headline)")
        model.ignore(model.report.shown[0], movesOn: false)
        await model.load(.file(folder.appending(path: "missing.png")), into: .build).value
        check(model.hasBoth && model.report.all.count == 4, "A failed replacement keeps the old picture")
        await pause(0.4)
        await shot("31-replace-failed-light")
        model.loadErrors = [:]
        _ = try png("build.png", pair.design.last!.buffer)
        await wait("The changed file is noticed") { model.reloadOutcome != nil }
        check(model.reloadOutcome?.fixed.count == 3, "The reload says what is fixed: \(model.reloadOutcome?.sentence ?? "nothing")")
        await pause(1)
        await shot("32-match-light")

        let session = folder.appending(path: "saved.parity")
        _ = try png("build.png", pair.build.last!.buffer)
        await model.load(.file(build), into: .build).value
        await settled(model)
        model.sensitivity = 6
        model.ignore(model.report.shown[0], movesOn: false)
        let saved = model.report
        try model.document().encodeJSON().write(to: session)
        await model.openSession(from: session)
        await settled(model)
        check(model.report.headline == saved.headline, "A saved comparison opens as it was: \(model.report.headline), was \(saved.headline)")

        let long = try png("long.png", taller(pair.build.last!.buffer))
        await model.load(.file(long), into: .build).value
        await settled(model)
        check(model.alignmentNote != nil && !model.isUnrelated, "A longer build is cropped and said so")
        await shot("33-longer-light")
        let other = try png("other.png", DemoPairGenerator.generateStaticPair().referenceFrames[0].buffer)
        await model.load(.file(other), into: .build).value
        await settled(model)
        check(model.isUnrelated && model.stage == .sideBySide, "Another screen opens side by side")
        let drawn = model.viewRect(NormalizedRect(x: 0, y: 0, width: 1, height: 1), half: 1)
        check(abs(drawn.width / drawn.height - (model.bufferB?.size.aspectRatio ?? 0)) < 0.02, "Another screen keeps its own shape")
        await shot("34-other-screen-light")

        // Wide pictures with many differences
        let pages = widePages()
        model.newComparison()
        await model.load(.file(try png("wide-design.png", pages.design)), into: .reference).value
        await model.load(.file(try png("wide-build.png", pages.build)), into: .build).value
        await settled(model)
        check(model.report.all.count > 9, "A long list: \(model.report.headline)")
        model.select(model.report.shown[4].id)
        await pause(1.1)
        await shot("35-wide-light")
        model.stage = .sideBySide
        await pause(0.9)
        check(model.transform.isStacked, "Wide pictures lie above each other")
        await shot("36-wide-stacked-light")
        model.stage = .differences
        model.sheet = .report
        await pause(1.4)
        await shot("37-wide-report-light")
        model.sheet = nil

        // A web page
        let page = folder.appending(path: "page.html")
        try "<!doctype html><body style='margin:0;background:#fff'><h1 style='font:700 40px system-ui;margin:40px'>Hello</h1></body>".write(to: page, atomically: true, encoding: .utf8)
        model.newComparison()
        await model.load(.file(page), into: .reference).value
        // A page is drawn in whole points at 2x, so an odd pixel width comes out one pixel narrower.
        check(abs((model.bufferA?.width ?? 0) - Int(settings.webPreset.pixelSize.width)) <= 1, "A web page is drawn at the chosen screen size: \(model.bufferA.map { "\($0.width)" } ?? "none"), wanted \(settings.webPreset.pixelSize.width), \(model.loadErrors)")
    }

    /// Nothing a person has written, decided or saved may get lost.
    private static func checkKeeping(_ model: ParityViewModel) async throws {
        let settings = AppSettings.shared, pair = ExamplePair.make()
        let a = pair.design.last!.buffer, b = pair.build.last!.buffer
        let design = try png("keep-design.png", a), build = try png("keep-build.png", b)
        model.newComparison()
        model.open([design, build])
        await wait("Both files", for: 20) { model.hasBoth }
        await settled(model)
        guard let button = model.report.shown.first(where: { $0.name == "Show ticket" }), let other = model.report.shown.first(where: { $0.id != button.id }) else { return check(false, "The files are compared") }

        // Texts in a field that is still open
        model.select(button.id)
        model.beginEditing(button.id)
        model.editingText = "Use the token"
        check(model.document().annotations.contains { $0.note == "Use the token" }, "Saving takes along what is being written")
        model.beginEditing(button.id)
        model.editingText = "Use the token, please"
        model.select(other.id)
        check(model.report[id: button.id]?.note == "Use the token, please", "Opening another difference keeps what was written")
        model.beginEditing(button.id)
        model.editingText = "Wrong"
        model.cancelEditing()
        check(model.report[id: button.id]?.note == "Use the token, please", "Escape keeps the old text")
        model.tool = .note
        model.finishNoteBox(NormalizedRect(x: 0.1, y: 0.23, width: 0.36, height: 0.11))
        model.noteDraft = "Shorter name"
        model.tool = .loupe
        check(model.report.notes.map(\.text) == ["Shorter name"], "Another tool keeps a new note")
        model.tool = nil
        model.sessionNotes = "Looks good otherwise"
        check(await model.makeReport().contains("Looks good otherwise"), "The report has the note about the whole screen")
        model.setImportant(true, for: button.id)
        model.ignore(other, movesOn: false)

        // One scan that finds nothing
        let session = folder.appending(path: "keep.parity")
        try model.document().encodeJSON().write(to: session)
        model.sessionURL = session
        _ = try png("keep-build.png", a)
        await model.load(.file(build), into: .build, isReload: true).value
        await settled(model)
        check(model.report.all.isEmpty && model.document().annotations.contains { $0.note == "Use the token, please" }, "A place that is gone keeps its note in the file")
        check(model.sessionURL == session, "A reload stays with its file")
        _ = try png("keep-build.png", b)
        await model.load(.file(build), into: .build, isReload: true).value
        await settled(model)
        check(model.report[id: button.id]?.note == "Use the token, please" && model.report[id: button.id]?.isImportant == true, "The note is back when the place is back")
        check(model.report[id: other.id]?.state == .ignored, "What was ignored is still ignored")

        // Which file belongs to what is on screen
        let first = try await model.reportFile(), second = try await model.reportFile()
        check(first != second, "Every report has a file of its own")
        let opening = Task { await model.openSession(from: session) }
        await pause(0.02)
        model.newComparison()
        await opening.value
        check(model.sessionURL == nil, "A comparison that was opened too late does not take the window")
        await model.openSession(from: session)
        await settled(model)
        check(model.sessionURL == session && model.report[id: button.id]?.note == "Use the token, please", "The saved file has everything")
        await model.load(.file(design), into: .build).value
        check(model.sessionURL == nil, "Another picture does not overwrite the saved file")
        await settled(model)
        model.keepNote("Old", at: NormalizedRect(x: 0.1, y: 0.1, width: 0.1, height: 0.1))
        model.open([design, build])
        await wait("Two new files", for: 20) { model.hasBoth }
        await settled(model)
        check(model.report.notes.isEmpty && model.report.shown.count == 4, "Two new files are a new comparison: \(model.report.headline)")

        // Recent comparisons
        settings.keepsRecent = true
        for name in ["One", "Two"] {
            model.newComparison()
            await model.load(.picture(a, name: "Pasted picture"), into: .reference).value
            await model.load(.picture(b, name: "Pasted picture"), into: .build).value
            await settled(model)
            model.keepNote(name, at: NormalizedRect(x: 0.1, y: 0.1, width: 0.1, height: 0.1))
        }
        model.newComparison()
        let pasted = model.recents.filter { $0.origin == nil }
        check(pasted.count == 2, "Two pasted comparisons of the same name are both kept: \(pasted.count)")
        if let older = pasted.last {
            await model.openSession(from: older.file, recent: older)
            await settled(model)
            check(model.report.notes.map(\.text) == ["One"] && model.sessionURL == nil, "The older one is still the older one: \(model.report.notes.map(\.text))")
            model.newComparison()
            check(model.recents.count { $0.origin == nil } == 2, "Opening one does not double it")
        }
        settings.keepsRecent = false
        ParityViewModel.clearRecents()
        model.recents = []

        // Motion never changes what is reported
        await model.openExample()
        await settled(model)
        model.stage = .motion
        model.seek(to: 3)
        check(model.bufferB == pair.build.last?.buffer && model.shownB == pair.build[3].buffer, "Motion shows a frame, everything else stays with the last one")
        await pause(0.8)
        settings.appearance = .dark
        model.seek(to: 13)
        await pause(0.7)
        await shot("60-motion-dark")
        model.stage = .differences
        settings.appearance = .light
        model.showsHeatMap = true
        await pause(0.8)
        await shot("61-heat-map-light")
        model.showsHeatMap = false
        model.setMode(.engineer, remember: false)
        settings.appearance = .dark
        if let pill = model.report.shown.first(where: { $0.name == "Show ticket" }) { model.ignore(pill, movesOn: false) }
        await wait("The message goes", for: 9) { model.status == nil }
        await pause(0.6)
        await shot("62-ignored-button-dark")
        model.tab = .notes
        model.keepNote("Use the short name", at: NormalizedRect(x: 0.1, y: 0.23, width: 0.36, height: 0.11))
        if let note = model.report.notes.first { model.beginEditing(note.id) }
        await pause(0.7)
        await shot("63-note-open-dark")
        settings.appearance = .light
        model.tab = .differences
        model.isAdjusting = true
        model.setTrim(\.top, to: 0.08, for: .build)
        await settled(model)
        await shot("64-crop-by-hand-light")
        model.isAdjusting = false
        model.resetAlignment()
        await settled(model)
        model.say("Done")
        model.alignmentNote = nil
        model.stage = .overlay
        await pause(0.6)
        await shot("65-overlay-engineer-light")
        model.stage = .differences
        await resize(740, 600)
        model.tab = .checklist
        await pause(0.8)
        await shot("66-narrow-checklist-light")
        model.tab = .differences
        model.selectFirstIfNarrow()
        await pause(0.8)
        await shot("67-narrow-differences-light")
        await resize(1180, 800)
        model.remove(.build)
        await pause(1)
        check(model.hasAny && !model.hasBoth && model.report.all.isEmpty, "One side can be taken away")
        await shot("68-one-side-removed-light")
    }

    // MARK: Real keys and clicks

    private static var canvas: CanvasView? {
        func find(_ view: NSView) -> CanvasView? { (view as? CanvasView) ?? view.subviews.lazy.compactMap(find).first }
        return NSApp.windows.first { $0.isVisible && $0.canBecomeMain }?.contentView.flatMap(find)
    }

    private static func mouse(_ kinds: [NSEvent.EventType], at points: [CGPoint]) async {
        guard let canvas, let window = canvas.window else { return check(false, "The canvas is in the window") }
        for (kind, point) in zip(kinds, points) {
            let place = canvas.convert(CGPoint(x: point.x, y: canvas.bounds.height - point.y), to: nil)
            if let event = NSEvent.mouseEvent(
                with: kind, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: kind == .leftMouseUp ? 0 : 1
            ) { NSApp.postEvent(event, atStart: false) }
            await pause(0.05)
        }
    }

    private static func click(_ point: CGPoint) async {
        await mouse([.leftMouseDown, .leftMouseUp], at: [point, point])
        await pause(0.45)
    }

    private static func key(_ text: String, code: UInt16 = 0, flags: NSEvent.ModifierFlags = [], kinds: [NSEvent.EventType] = [.keyDown, .keyUp]) async {
        for kind in kinds {
            if let event = NSEvent.keyEvent(
                with: kind, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: canvas?.window?.windowNumber ?? 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code
            ) { NSApp.postEvent(event, atStart: false) }
            await pause(0.05)
        }
        await pause(0.15)
    }

    private static func checkInput(_ model: ParityViewModel) async {
        NSApp.activate(ignoringOtherApps: true)
        await pause(0.4)
        check(NSApp.isActive && NSApp.keyWindow != nil, "The window is in front")
        await model.openExample()
        await settled(model)
        await shot("40-active-light")
        guard let button = model.report.shown.first(where: { $0.name == "Show ticket" }), let rect = button.rect else { return check(false, "The button is found") }
        let area = model.viewRect(rect), picture = model.pictureRect, empty = CGPoint(x: picture.minX + 60, y: picture.minY + 20)

        await click(CGPoint(x: area.midX, y: area.midY))
        check(model.selectedID == button.id, "A click on the area asks about it")
        await shot("41-active-card-light")
        await click(empty)
        check(model.selectedID == nil, "A click beside it closes the card")
        await click(CGPoint(x: picture.minX - 26, y: area.midY))
        check(model.selectedID == button.id, "A click on the number asks about it")
        await key("\u{1B}", code: 53)
        check(model.selectedID == nil, "Escape closes the card")

        await mouse([.leftMouseDown], at: [empty])
        await pause(0.4)
        check(model.showsDesign, "Pressing the picture shows the design")
        await mouse([.leftMouseUp], at: [empty])
        await pause(0.2)
        check(!model.showsDesign && model.selectedID == nil, "Letting go shows the build")
        await key(" ", code: 49, kinds: [.keyDown])
        check(model.showsDesign, "Space shows the design")
        await key(" ", code: 49, kinds: [.keyUp])
        check(!model.showsDesign, "Letting go of Space shows the build")

        await key("\u{F701}", code: 125)
        check(model.selectedID == model.report.shown.first?.id, "Down Arrow starts with the first difference")
        await key("i", code: 34)
        check(model.report.ignored.count == 1 && model.selectedID != nil, "I ignores it and goes on")
        let edit = NSApp.mainMenu?.items.compactMap(\.submenu).first { $0.items.contains { $0.title.hasPrefix("Undo") } }
        let undo = edit?.items.first { $0.title.hasPrefix("Undo") }
        check(undo?.isEnabled == true, "The menu bar knows this comparison")
        print("   The menu bar works on \(FrontWindow.shared.model.map { $0 === model ? "this window" : "another window" } ?? "nothing")")
        print("   Undo in the menu is \(undo?.isEnabled == true ? "on" : "off"), the app is \(NSApp.isActive ? "in front" : "behind")")
        await key("z", code: 6, flags: .command)
        check(model.report.ignored.isEmpty, "Command-Z takes it back")
        model.select(nil)

        await key("2", code: 19)
        check(model.stage == .split, "2 opens Split")
        let middle = CGPoint(x: picture.midX, y: picture.midY)
        let from = CGPoint(x: model.viewportSize.width * model.transform.splitPosition, y: middle.y)
        await mouse([.leftMouseDown, .leftMouseDragged, .leftMouseDragged, .leftMouseUp], at: [from, middle, CGPoint(x: picture.minX + 80, y: middle.y), CGPoint(x: picture.minX + 80, y: middle.y)])
        check(abs(model.transform.splitPosition * model.viewportSize.width - (picture.minX + 80)) < 3, "The split line follows the pointer")
        await key("5", code: 23)
        check(model.stage == .motion, "5 opens Motion")
        await key("p", code: 35)
        check(model.isPlaying, "P plays")
        await key("p", code: 35)
        await key("1", code: 18)
        check(model.stage == .differences, "1 opens Differences")

        await key("z", code: 6)
        check(model.tool == .loupe, "Z takes the loupe")
        await key("n", code: 45)
        check(model.tool == .note, "N takes the note")
        await mouse([.leftMouseDown, .leftMouseDragged, .leftMouseDragged, .leftMouseUp], at: [CGPoint(x: picture.minX + 40, y: picture.minY + 130), CGPoint(x: picture.minX + 90, y: picture.minY + 160), CGPoint(x: picture.minX + 140, y: picture.minY + 190), CGPoint(x: picture.minX + 140, y: picture.minY + 190)])
        await pause(0.7)
        check(model.pendingNoteRect != nil, "Dragging a box asks for a note")
        check(model.tab == .notes, "The note is written on the left")
        await key("k", code: 40)
        await key("2", code: 19)
        check(model.stage == .differences && model.noteDraft == "k2", "What is typed goes into the note: \(model.noteDraft)")
        await shot("42-active-note-light")
        model.pendingNoteRect = nil
        model.tool = nil
        await pause(0.4)
        if let window = canvas?.window { print("   Keyboard: popups \(PopupState.windows), responder \(String(describing: window.firstResponder)), key \(window.isKeyWindow)") }
        await key("g", code: 5)
        check(model.tool == .skip, "G takes Skip area")
        await key("\u{1B}", code: 53)
        check(model.tool == nil, "Escape puts the tool away")
        await key("e", code: 14, flags: [.command, .option])
        check(model.isEngineer, "Option-Command-E changes the mode, the app is \(NSApp.isActive ? "in front" : "behind")")
        await pause(0.7)
        await shot("43-active-engineer-light")
        if let window = canvas?.window {
            check(await press("View Overlay", in: window) && model.stage == .overlay, "The bar changes the view")
            check(await press("Mode Visual", in: window) && !model.isEngineer, "The bar changes the mode")
            check(await press("View Differences", in: window) && model.stage == .differences, "The bar goes back")
            _ = await press("Share", in: window)
            check(PopupState.windows.contains(window.windowNumber), "Share opens a menu")
            await shot("44-active-menu-light")
            await key("\u{F701}", code: 125)
            await key("\r", code: 36)
            await pause(0.8)
            check(model.sheet == .report, "Arrow and Return choose from the menu")
            await key("\u{1B}", code: 53)
            await pause(0.4)
            check(model.sheet == nil, "Escape closes the report")
            _ = await press("Build menu", in: window)
            await shot("45-active-title-menu-light")
            await key("\u{1B}", code: 53)
            await pause(0.3)
            check(!PopupState.windows.contains(window.windowNumber), "Escape closes a menu")
        }
        // Everything on the left with a real mouse and keyboard
        model.setMode(.visual, remember: false)
        model.select(nil)
        await pause(0.5)
        if let window = canvas?.window {
            model.tab = .differences
            await pause(0.5)
            check(await press("Row 3", in: window) && model.selectedID == model.report.shown[2].id, "A click on a line opens it: \(model.report[id: model.selectedID]?.name ?? "nothing"), \(ControlPlaces.frames["Row 3"] ?? .zero)")
            await pause(0.4)
            guard let id = model.selectedID, let name = model.report[id: id]?.name else { return }
            check(await press("Note on \(name)", in: window) && model.editingNoteID == id, "Note opens a field")
            for letter in ["u", "s", "e", " ", "4"] { await key(letter, code: letter == " " ? 49 : 0) }
            await key("\r", code: 36)
            await pause(0.4)
            check(model.report[id: id]?.note == "use 4" && model.stage == .differences, "Return keeps the note: \(model.report[id: id]?.note ?? "")")
            await key("2", code: 19)
            check(model.stage == .split, "After writing, single keys work at once")
            await key("1", code: 18)
            await pause(0.3)
            _ = await press("Note on \(name)", in: window)
            await key("x", code: 7)
            await key("\u{1B}", code: 53)
            await pause(0.3)
            check(model.report[id: id]?.note == "use 4" && model.editingNoteID == nil, "Escape keeps the old note")
            _ = await press("Note on \(name)", in: window)
            await key("y", code: 16)
            check(await press("Row 5", in: window) && model.report[id: id]?.note != "use 4" && model.report[id: id]?.note.contains("y") == true, "A click elsewhere keeps what was written: \(model.report[id: id]?.note ?? "")")
            check(await press("List Checklist", in: window) && model.tab == .checklist, "The checklist opens")
            check(await press("List Differences", in: window) && model.tab == .differences, "A word can be pressed")
            check(await press("Loupe", in: window) && model.tool == .loupe, "The tools on the right work")
            model.tool = nil
            model.tab = .differences
            model.select(id)
            await pause(0.6)
            _ = await press("More", in: window)
            await key("\u{F701}", code: 125)
            await key("\r", code: 36)
            await pause(0.4)
            check(model.report[id: id]?.isImportant == true, "More marks it as important")
            await key("z", code: 6, flags: .command)
            check(model.report[id: id]?.isImportant == false, "Command-Z after a menu works")
            await shot("46-active-left-light")
        }
        await key("?", code: 44, flags: .shift)
        await pause(0.6)
        check(model.sheet == .help, "The question mark opens help")
        model.sheet = nil
        await pause(0.6)
        await checkSettings()
    }

    /// Clicks a control where it is drawn, with real mouse events.
    private static func press(_ name: String, in window: NSWindow) async -> Bool {
        guard let frame = ControlPlaces.frames[name], frame.width > 0 else {
            print("   \(name) is not on screen")
            return false
        }
        // SwiftUI counts from the top of the window.
        let place = NSPoint(x: frame.midX, y: window.frame.height - frame.midY)
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: kind, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: kind == .leftMouseUp ? 0 : 1) {
                NSApp.postEvent(event, atStart: false)
            }
            await pause(0.05)
        }
        await pause(0.45)
        return true
    }

    private static func checkSettings() async {
        guard let window = await openSettings() else { return check(false, "Settings open") }
        for page in SettingsPage.allCases {
            check(await press("Page \(page.title)", in: window) && SettingsPlace.shared.page == page, "Settings open the page \(page.title)")
            await pause(0.3)
        }
        SettingsPlace.shared.page = .comparison
        await pause(0.3)
        let before = AppSettings.shared.ignoresAntialiasing
        check(await press("Ignore smoothed edges", in: window) && AppSettings.shared.ignoresAntialiasing != before, "A switch in Settings switches")
        AppSettings.shared.ignoresAntialiasing = before
        SettingsPlace.shared.page = .general
        window.close()
    }

    /// A table where every row sits a little lower than it should.
    private static func widePages() -> (design: PixelBuffer, build: PixelBuffer) {
        func page(_ isBuild: Bool) -> PixelBuffer {
            let width = 1440, height = 900
            let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: width, height: height).fill()
            func text(_ string: String, _ x: CGFloat, _ top: CGFloat, _ size: CGFloat, _ weight: NSFont.Weight = .regular) {
                let words = NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: NSColor(white: 0.12, alpha: 1)])
                words.draw(at: NSPoint(x: x, y: CGFloat(height) - top - words.size().height))
            }
            text("Invoices", 280, 60, 40, .bold)
            for (index, name) in ["Alder", "Birch", "Cedar", "Dune", "Elm", "Fjord", "Grove", "Harbour", "Iris", "Juniper"].enumerated() {
                let top = 240 + CGFloat(index) * (isBuild ? 60 : 58) + (isBuild ? 4 : 0)
                text(name, 280, top, 20, .medium)
                text("28 November", 640, top, 18)
                text("\(index + 1),240.00", 1240, top, 20, .medium)
            }
            NSGraphicsContext.restoreGraphicsState()
            return PixelBuffer.from(cgImage: context.makeImage()!)!
        }
        return (page(false), page(true))
    }

    private static func taller(_ buffer: PixelBuffer) -> PixelBuffer {
        let extra = [UInt8](repeating: 0, count: buffer.width * 200 * 4).enumerated().map { $0.offset % 4 == 3 ? 255 : UInt8(240) }
        return PixelBuffer(width: buffer.width, height: buffer.height + 200, bytes: buffer.bytes + extra)
    }
}
#endif
