import AppKit
import MetalKit
import ParityCore
import SwiftUI

/// The Metal picture with everything the mouse and single keys do to it.
struct ComparisonCanvasView: NSViewRepresentable {
    let model: ParityViewModel

    func makeNSView(context: Context) -> CanvasView {
        let view = CanvasView(frame: .zero, device: model.renderer.device)
        view.delegate = model.renderer
        view.colorPixelFormat = .bgra8Unorm
        view.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.enableSetNeedsDisplay = true
        view.isPaused = true
        view.autoResizeDrawable = true
        view.framebufferOnly = true
        view.coordinator = context.coordinator
        view.matchDisplayRate()
        model.renderer.attachedView = view
        model.updateRenderingCadence()
        context.coordinator.install(for: view)
        return view
    }

    func updateNSView(_ view: CanvasView, context: Context) {
        let level = model.isLightMode ? 1 : 0.1333
        view.clearColor = MTLClearColor(red: level, green: level, blue: level, alpha: 1)
        model.renderer.attachedView = view
        model.syncRenderer()
    }

    static func dismantleNSView(_ view: CanvasView, coordinator: Coordinator) { coordinator.uninstall() }

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    @MainActor
    final class Coordinator: NSObject {
        private enum Drag {
            case split
            case pan(last: CGPoint)
            case box(start: SIMD2<Double>, half: Int?)
            case press(start: CGPoint)
        }

        private let model: ParityViewModel
        private weak var view: NSView?
        private var monitor: Any?
        private var drag: Drag?
        private var holdTask: Task<Void, Never>?
        private var isSnapped = false

        init(model: ParityViewModel) { self.model = model }

        func install(for view: NSView) {
            self.view = view
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) == true } ? nil : event
            }
        }

        func uninstall() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            holdTask?.cancel()
        }

        // MARK: Keys

        private func handle(_ event: NSEvent) -> Bool {
            guard let window = view?.window, window.isKeyWindow || AppSettings.isVerificationRun, window.sheets.isEmpty else { return false }
            if event.type == .keyUp {
                guard event.keyCode == 49, model.isHoldingDesign else { return false }
                model.isHoldingDesign = false
                return true
            }
            // A menu, a card or a sheet over the picture has the keyboard for itself.
            if PopupState.windows.contains(window.windowNumber) { return false }
            if model.sheet != nil {
                guard event.keyCode == 53 else { return false }
                model.sheet = nil
                return true
            }
            if isTyping(in: window) { return false }
            let responder = window.firstResponder
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
            if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "v" {
                model.paste()
                return true
            }
            if (123...126).contains(event.keyCode), flags.contains(.option), flags.subtracting([.option, .shift]).isEmpty, model.hasBoth {
                nudge(event.keyCode, step: flags.contains(.shift) ? 10 : 1)
                return true
            }
            guard flags.isEmpty || flags == .shift else { return false }
            // A focused control keeps its own Space and arrow keys.
            let isOnPicture = responder === view || responder === window || responder == nil
            switch event.keyCode {
            case 53: return escape()
            case 49:
                guard model.hasBoth, isOnPicture else { return false }
                if !event.isARepeat { model.isHoldingDesign = true }
                return true
            case 123...126:
                guard model.hasBoth, isOnPicture else { return false }
                return arrow(event.keyCode, step: flags == .shift ? 10 : 1)
            default: break
            }
            guard let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
            if key == "?" || key == "/" && flags == .shift {
                model.sheet = .help
                return true
            }
            guard model.hasBoth, !event.isARepeat, flags.isEmpty else { return false }
            return letter(key)
        }

        /// A field that was taken away can still hold the keyboard. Its keys belong to the picture again.
        private func isTyping(in window: NSWindow) -> Bool {
            guard let text = window.firstResponder as? NSText else { return window.firstResponder is NSTextField }
            guard text.isFieldEditor else { return true }
            if let owner = (text as? NSTextView)?.delegate as? NSView, owner.window === window, !owner.isHiddenOrHasHiddenAncestor { return true }
            window.makeFirstResponder(view)
            return false
        }

        private func nudge(_ code: UInt16, step: Double) {
            model.nudgeBuild(dx: code == 123 ? -step : code == 124 ? step : 0, dy: code == 126 ? -step : code == 125 ? step : 0)
        }

        private func escape() -> Bool {
            if model.guideStep != nil { withAnimation(Motion.panel) { model.guideStep = nil } }
            else if model.pendingNoteRect != nil {
                model.noteDraft = ""
                model.pendingNoteRect = nil
            }
            else if model.tool != nil { model.tool = nil }
            else if model.transform.zoom > 1.01 { model.resetView() }
            else if model.isDesignPinned { model.isDesignPinned = false }
            else if model.selectedID != nil { model.select(nil) }
            else if let slot = model.loading.keys.first { model.cancelLoading(slot) }
            else { return false }
            return true
        }

        private func arrow(_ code: UInt16, step: Double) -> Bool {
            switch code {
            case 125: model.step(1)
            case 126: model.step(-1)
            case 123 where model.stage == .motion: model.stepFrame(-Int(step))
            case 124 where model.stage == .motion: model.stepFrame(Int(step))
            default: return false
            }
            return true
        }

        private func letter(_ key: String) -> Bool {
            switch key {
            case "1": model.stage = .differences
            case "2": model.stage = .split
            case "3": model.stage = .overlay
            case "4": model.stage = .sideBySide
            case "5":
                guard model.hasMotion else { return false }
                model.stage = .motion
            case "i": model.ignoreSelected(movesOn: true)
            case "z": model.tool = model.tool == .loupe ? nil : .loupe
            case "m": model.tool = model.tool == .measure ? nil : .measure
            case "n": model.tool = model.tool == .note ? nil : .note
            case "g": model.tool = model.tool == .skip ? nil : .skip
            case "x": model.swapSides()
            case "h" where model.stage == .split: model.transform.splitOrientation.toggle()
            case "0": model.resetView()
            case "p" where model.hasMotion: model.togglePlaying()
            case "r" where model.isLive: model.toggleRecording()
            default: return false
            }
            return true
        }

        // MARK: Mouse

        private func uv(_ point: CGPoint, _ bounds: CGRect) -> SIMD2<Double> {
            SIMD2(Double(point.x / max(bounds.width, 1)), Double(1 - point.y / max(bounds.height, 1)))
        }

        /// A place in the picture, kept inside it and inside the half the drag began in.
        private func place(_ at: SIMD2<Double>, half: Int?) -> SIMD2<Double> {
            var at = at
            if let half {
                let kept = half == 0 ? 0.0...0.4999 : 0.5001...1
                if model.transform.isStacked { at.y = min(max(at.y, kept.lowerBound), kept.upperBound) } else { at.x = min(max(at.x, kept.lowerBound), kept.upperBound) }
            }
            let uv = model.imageUV(at: at)
            return SIMD2(min(max(uv.x, 0), 1), min(max(uv.y, 0), 1))
        }

        private func distanceToSplit(_ at: SIMD2<Double>, _ bounds: CGRect) -> Double {
            let isFlat = model.transform.splitOrientation == .horizontal
            return abs((isFlat ? at.y : at.x) - model.transform.splitPosition) * Double(isFlat ? bounds.height : bounds.width)
        }

        func moved(to point: CGPoint, _ bounds: CGRect) {
            guard model.hasBoth else { return NSCursor.arrow.set() }
            let at = uv(point, bounds)
            model.hover(point: CGPoint(x: point.x, y: bounds.height - point.y), uv: at)
            let under = model.tool == nil && model.stage == .differences ? model.difference(at: model.imageUV(at: at))?.id : nil
            if model.hoveredID != under { model.hoveredID = under }
            setCursor(at, bounds)
        }

        func exited() {
            model.endHover()
            model.hoveredID = nil
            NSCursor.arrow.set()
        }

        private func setCursor(_ at: SIMD2<Double>, _ bounds: CGRect) {
            if model.tool == .note || model.tool == .skip || model.tool == .measure { return NSCursor.crosshair.set() }
            if model.stage == .split, model.tool == nil, distanceToSplit(at, bounds) < 14 {
                return (model.transform.splitOrientation == .horizontal ? NSCursor.resizeUpDown : NSCursor.resizeLeftRight).set()
            }
            if case .pan? = drag { return NSCursor.closedHand.set() }
            if model.tool == nil, model.stage == .differences, model.difference(at: model.imageUV(at: at)) != nil { return NSCursor.pointingHand.set() }
            (model.transform.zoom > 1.02 ? NSCursor.openHand : NSCursor.arrow).set()
        }

        func down(at point: CGPoint, _ bounds: CGRect, event: NSEvent) {
            if event.modifierFlags.contains(.control) { return openMenu(at: point, bounds) }
            view?.window?.makeFirstResponder(view)
            guard model.hasBoth else { return }
            let at = uv(point, bounds)
            if event.clickCount == 2, model.tool == nil {
                holdTask?.cancel()
                drag = nil
                model.toggleZoom(at: at)
                return
            }
            let half = model.stage == .sideBySide ? model.transform.half(at: at) : nil
            switch model.tool {
            case .note?, .skip?:
                let start = place(at, half: half)
                model.pendingNoteRect = nil
                model.draftNoteRect = NormalizedRect(x: start.x, y: start.y, width: 0, height: 0)
                drag = .box(start: start, half: half)
            case .measure?:
                let start = place(at, half: half)
                model.draftMeasurement = MeasurementItem(startUV: start, endUV: start)
                drag = .box(start: start, half: half)
            default:
                if model.stage == .split, distanceToSplit(at, bounds) < 20 || model.transform.zoom <= 1.01 {
                    drag = .split
                    moveSplit(at)
                    return
                }
                drag = .press(start: point)
                guard model.tool == nil, model.stage == .differences || model.stage == .motion else { return }
                // Pressing and holding still is the same as holding Space.
                holdTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(220))
                    guard !Task.isCancelled, let self, case .press? = self.drag else { return }
                    self.model.isHoldingDesign = true
                }
            }
        }

        func dragged(to point: CGPoint, _ bounds: CGRect, event: NSEvent) {
            let at = uv(point, bounds)
            model.hover(point: CGPoint(x: point.x, y: bounds.height - point.y), uv: at)
            switch drag {
            case .split?: moveSplit(at)
            case .box(let start, let half)?:
                var end = place(at, half: half)
                if model.tool == .measure {
                    if event.modifierFlags.contains(.shift) {
                        let size = model.contentSize
                        if abs(end.x - start.x) * Double(size.width) >= abs(end.y - start.y) * Double(size.height) { end.y = start.y } else { end.x = start.x }
                    }
                    model.draftMeasurement = MeasurementItem(startUV: start, endUV: end)
                } else {
                    model.draftNoteRect = NormalizedRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
                }
            case .press(let start)?:
                guard hypot(point.x - start.x, point.y - start.y) > 4, !model.isHoldingDesign, model.transform.zoom > 1.005 else { return }
                holdTask?.cancel()
                drag = .pan(last: point)
            case .pan(let last)?:
                pan(dx: point.x - last.x, dy: last.y - point.y, bounds)
                drag = .pan(last: point)
                NSCursor.closedHand.set()
            case nil: break
            }
        }

        func up(at point: CGPoint, _ bounds: CGRect) {
            holdTask?.cancel()
            let at = uv(point, bounds)
            switch drag {
            case .box?:
                if model.tool == .measure { model.finishMeasurement() } else if let rect = model.draftNoteRect { model.finishNoteBox(rect) }
            case .press(let start)? where hypot(point.x - start.x, point.y - start.y) <= 4 && !model.isHoldingDesign && model.tool == nil:
                let hit = model.stage == .motion ? nil : model.difference(at: model.imageUV(at: at))
                model.select(hit?.id == model.selectedID ? nil : hit?.id)
            default: break
            }
            model.isHoldingDesign = false
            isSnapped = false
            drag = nil
            setCursor(at, bounds)
        }

        private func moveSplit(_ at: SIMD2<Double>) {
            var value = min(max(model.transform.splitOrientation == .horizontal ? at.y : at.x, 0), 1)
            if abs(value - 0.5) < 0.008 {
                value = 0.5
                if !isSnapped { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                isSnapped = true
            } else {
                isSnapped = false
            }
            model.transform.splitPosition = value
        }

        private func pan(dx: CGFloat, dy: CGFloat, _ bounds: CGRect) {
            model.glide = nil
            var next = model.transform
            next.pan.x += Double(dx / max(bounds.width, 1)) * (model.stage == .sideBySide && !next.isStacked ? 2 : 1)
            next.pan.y += Double(dy / max(bounds.height, 1)) * (model.stage == .sideBySide && next.isStacked ? 2 : 1)
            next.clampPan()
            model.transform = next
        }

        func magnified(by amount: CGFloat, at point: CGPoint, _ bounds: CGRect) {
            guard model.hasBoth else { return }
            model.setZoom(model.transform.zoom * exp(Double(amount)), around: uv(point, bounds))
        }

        func scrolled(_ event: NSEvent, at point: CGPoint, _ bounds: CGRect) {
            guard model.hasBoth else { return }
            let scale = event.hasPreciseScrollingDeltas ? 1.0 : 10.0
            let dx = event.scrollingDeltaX * scale, dy = event.scrollingDeltaY * scale
            if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.option) {
                model.setZoom(model.transform.zoom * exp(min(max(dy, -45), 45) * 0.008), around: uv(point, bounds))
            } else if model.transform.zoom > 1.001 {
                pan(dx: dx, dy: dy, bounds)
            }
        }

        // MARK: Context menu

        func openMenu(at point: CGPoint, _ bounds: CGRect) {
            guard model.hasBoth else { return }
            let place = model.imageUV(at: uv(point, bounds))
            var entries: [MenuEntry] = []
            func add(_ title: String, _ run: @escaping @MainActor () -> Void) { entries.append(MenuEntry(title: title, action: run)) }
            let model = model
            if let difference = model.difference(at: place) {
                add("Ignore \(difference.title)") { model.ignore(difference, movesOn: false) }
                add(model.isEngineer ? "Copy Fix" : "Copy Description") {
                    model.copyFix(difference)
                    model.say("Copied.")
                }
                entries.append(.line)
            }
            if model.isEngineer, (0...1).contains(place.x), (0...1).contains(place.y), let a = model.shownA ?? model.bufferA, let b = model.shownB ?? model.bufferB {
                let rawA = model.transform.rawUVForA(contentUV: place), rawB = model.transform.rawUVForB(contentUV: place, referenceSize: a.size)
                for (side, color) in [("Design", a.sampleNormalized(u: rawA.x, v: rawA.y)), ("Build", b.sampleNormalized(u: rawB.x, v: rawB.y))] {
                    add("Copy \(side) Color \(color.displayHex)") {
                        ParityViewModel.copy(color.displayHex)
                        model.say("Copied \(color.displayHex)")
                    }
                }
                entries.append(.line)
            }
            add("Add Note") { model.tool = .note }
            add("Skip an Area") { model.tool = .skip }
            add("Copy Picture") { model.copyPicture() }
            if model.transform.zoom > 1.01 { add("Show Whole Picture") { model.resetView() } }
            withAnimation(Motion.quick) { model.canvasMenu = CanvasMenu(point: CGPoint(x: point.x, y: bounds.height - point.y), entries: entries) }
        }
    }
}

final class CanvasView: MTKView {
    weak var coordinator: ComparisonCanvasView.Coordinator?
    private var tracking: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }
    // The self-check clicks without taking the front from whoever works on this Mac.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { AppSettings.isVerificationRun }
    override var focusRingMaskBounds: NSRect { .zero }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    func matchDisplayRate() {
        preferredFramesPerSecond = max(120, window?.screen?.maximumFramesPerSecond ?? 120)
        (layer as? CAMetalLayer)?.displaySyncEnabled = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        matchDisplayRate()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        matchDisplayRate()
        setNeedsDisplay(bounds)
    }

    private func place(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    override func rightMouseDown(with event: NSEvent) { coordinator?.openMenu(at: place(event), bounds) }
    override func mouseMoved(with event: NSEvent) { coordinator?.moved(to: place(event), bounds) }
    override func mouseExited(with event: NSEvent) { coordinator?.exited() }
    override func mouseDown(with event: NSEvent) { coordinator?.down(at: place(event), bounds, event: event) }
    override func mouseDragged(with event: NSEvent) { coordinator?.dragged(to: place(event), bounds, event: event) }
    override func mouseUp(with event: NSEvent) { coordinator?.up(at: place(event), bounds) }
    override func magnify(with event: NSEvent) { coordinator?.magnified(by: event.magnification, at: place(event), bounds) }
    override func scrollWheel(with event: NSEvent) { coordinator?.scrolled(event, at: place(event), bounds) }
}
