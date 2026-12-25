import AppKit
import MetalKit
import ParityCore
import SwiftUI

/// Interactive 120Hz Metal canvas handling split-curtain dragging, cursor-anchored zoom,
/// bounded panning, 8x pixel loupe sampling, annotation boxes, ignore masks, caliper measurements,
/// right-click pixel inspector context menu, and single-key studio shortcuts.
struct ComparisonCanvasView: NSViewRepresentable {
    @Bindable var viewModel: ParityViewModel

    func makeNSView(context: Context) -> InteractiveParityMTKView {
        let mtkView = InteractiveParityMTKView(frame: .zero, device: viewModel.renderer.device)
        mtkView.delegate = viewModel.renderer
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        mtkView.clearColor = Self.clearColor(isLightMode: viewModel.resolvedIsLightMode)
        mtkView.preferredFramesPerSecond = 120
        mtkView.enableSetNeedsDisplay = true
        mtkView.isPaused = true
        mtkView.autoResizeDrawable = true
        mtkView.framebufferOnly = true
        mtkView.coordinator = context.coordinator
        mtkView.syncProMotionDisplayCadence()

        viewModel.renderer.attachedView = mtkView
        viewModel.updateRenderingCadence()
        context.coordinator.installKeyMonitor(for: mtkView)
        return mtkView
    }

    func updateNSView(_ nsView: InteractiveParityMTKView, context: Context) {
        context.coordinator.viewModel = viewModel
        nsView.coordinator = context.coordinator
        viewModel.renderer.attachedView = nsView
        nsView.syncProMotionDisplayCadence()
        nsView.clearColor = Self.clearColor(isLightMode: viewModel.resolvedIsLightMode)
        viewModel.syncRendererUniforms()
    }

    private static func clearColor(isLightMode: Bool) -> MTLClearColor {
        isLightMode
            ? MTLClearColor(red: 0.910, green: 0.922, blue: 0.941, alpha: 1.0)
            : MTLClearColor(red: 0.067, green: 0.071, blue: 0.078, alpha: 1.0)
    }

    static func dismantleNSView(_ nsView: InteractiveParityMTKView, coordinator: Coordinator) {
        coordinator.removeKeyMonitor()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(viewModel: viewModel)
    }

    @MainActor
    final class Coordinator: NSObject {
        var viewModel: ParityViewModel
        private weak var attachedView: NSView?
        nonisolated(unsafe) private var keyMonitor: Any?

        private var isDraggingSplit = false
        private var isPanning = false
        private var lastPanLocation: CGPoint = .zero
        private var dragStartImageUV: SIMD2<Double>?
        private var dragHalf: Int? = nil
        private var didSnapSplitCenter = false

        init(viewModel: ParityViewModel) {
            self.viewModel = viewModel
        }

        deinit {
            if let keyMonitor {
                NSEvent.removeMonitor(keyMonitor)
            }
        }

        func installKeyMonitor(for view: NSView) {
            attachedView = view
            guard keyMonitor == nil else { return }
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.handleKeyDown(event) ? nil : event
            }
        }

        func removeKeyMonitor() {
            if let keyMonitor {
                NSEvent.removeMonitor(keyMonitor)
                self.keyMonitor = nil
            }
        }

        private func handleKeyDown(_ event: NSEvent) -> Bool {
            if viewModel.showLaunchScreen {
                viewModel.dismissLaunchScreenImmediately()
                return false
            }
            guard viewModel.loadingActivity == nil else {
                if event.keyCode == 53 { // Escape cancels active slow load
                    viewModel.cancelActiveLoads()
                    return true
                }
                return false
            }
            guard let window = attachedView?.window, window.isKeyWindow, window.sheets.isEmpty else {
                return false
            }
            if window.firstResponder is NSTextView || window.firstResponder is NSTextField || window.firstResponder is NSSearchField {
                return false
            }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

            // Allow ⌘V / ⇧⌘V image/file/URL paste on canvas/welcome while preserving native ⌘V in TextFields.
            if flags.contains(.command), !flags.contains(.control), !flags.contains(.option),
               event.charactersIgnoringModifiers?.lowercased() == "v" {
                viewModel.pasteFromClipboard(to: flags.contains(.shift) ? .build : .reference)
                return true
            }

            guard !flags.contains(.command), !flags.contains(.control), !flags.contains(.option) else {
                return false
            }

            guard viewModel.hasAnySource else {
                return false
            }

            let step: Double = flags.contains(.shift) ? 10.0 : 1.0
            switch event.keyCode {
            case 53: // Escape
                if viewModel.isAnnotating || viewModel.isMeasuring || viewModel.isMasking || viewModel.loupeEnabled
                    || viewModel.draftAnnotationRect != nil || viewModel.draftMeasurement != nil || viewModel.draftIgnoreRect != nil {
                    viewModel.isAnnotating = false
                    viewModel.isMeasuring = false
                    viewModel.isMasking = false
                    viewModel.loupeEnabled = false
                    viewModel.draftAnnotationRect = nil
                    viewModel.draftMeasurement = nil
                    viewModel.draftIgnoreRect = nil
                    dragStartImageUV = nil
                    dragHalf = nil
                    return true
                }
                return false
            case 51, 117: // Backspace / Forward Delete -> remove selected defect (only when visible)
                if viewModel.showOverlays, let selectedID = viewModel.selectedAnnotationID {
                    viewModel.deleteAnnotation(selectedID)
                    NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                    return true
                }
                return false
            case 123: viewModel.nudgeBuildOffset(dx: -step, dy: 0); return true
            case 124: viewModel.nudgeBuildOffset(dx: step, dy: 0); return true
            case 125: viewModel.nudgeBuildOffset(dx: 0, dy: step); return true
            case 126: viewModel.nudgeBuildOffset(dx: 0, dy: -step); return true
            case 49: // Space
                if viewModel.timeline.frameCount > 1 {
                    viewModel.togglePlayback()
                    return true
                }
                return false
            default:
                break
            }

            guard let chars = event.charactersIgnoringModifiers?.lowercased(), !chars.isEmpty else {
                return false
            }
            switch chars {
            case "1": viewModel.flickerEnabled = false; viewModel.mode = .split; return true
            case "2": viewModel.flickerEnabled = false; viewModel.mode = .onionSkin; return true
            case "3": viewModel.flickerEnabled = false; viewModel.mode = .diffHeatmap; return true
            case "4": viewModel.flickerEnabled = false; viewModel.mode = .sideBySide; return true
            case "f":
                guard viewModel.isEngineerMode else { return false }
                viewModel.flickerEnabled.toggle(); return true
            case "h": viewModel.toggleSplitOrientation(); return true
            case "z": viewModel.loupeEnabled.toggle(); return true
            case "a": viewModel.isAnnotating.toggle(); return true
            case "m": viewModel.isMeasuring.toggle(); return true
            case "g":
                guard viewModel.isEngineerMode else { return false }
                viewModel.isMasking.toggle(); return true
            case "x": viewModel.swapSources(); return true
            case "v":
                viewModel.showOverlays.toggle()
                viewModel.showToast(viewModel.showOverlays ? "Overlays shown" : "Overlays hidden")
                return true
            case "0": viewModel.resetView(); return true
            case ",": viewModel.stepFrame(by: -1); return true
            case ".": viewModel.stepFrame(by: 1); return true
            case "i":
                guard viewModel.isEngineerMode else { return false }
                viewModel.setLoopIn(); return true
            case "o":
                guard viewModel.isEngineerMode else { return false }
                viewModel.setLoopOut(); return true
            case "l":
                guard viewModel.isEngineerMode else { return false }
                viewModel.clearLoopRange(); return true
            case "r": viewModel.toggleLiveRecording(); return true
            default: return false
            }
        }

        func handleViewportResize(_ size: CGSize) {
            guard size.width > 0, size.height > 0, size != viewModel.viewportSize else { return }
            DispatchQueue.main.async { [weak self] in
                self?.viewModel.viewportSize = size
            }
        }

        func handleMouseMoved(at point: CGPoint, in bounds: CGRect) {
            guard bounds.width > 0, bounds.height > 0 else { return }
            let vpUV = pointToTopLeftUV(point, in: bounds)
            viewModel.updateHover(
                viewportPoint: CGPoint(x: point.x, y: bounds.height - point.y),
                viewportUV: vpUV,
                viewportSize: bounds.size
            )
            updateCursor(at: vpUV, in: bounds, dragging: false)
        }

        func handleMouseExited() {
            viewModel.clearHover()
            NSCursor.arrow.set()
        }

        private func updateCursor(at vpUV: SIMD2<Double>, in bounds: CGRect, dragging: Bool) {
            guard viewModel.hasAnySource else {
                NSCursor.arrow.set()
                return
            }
            if viewModel.isAnnotating || viewModel.isMeasuring || viewModel.isMasking {
                NSCursor.crosshair.set()
                return
            }
            if isDraggingSplit {
                (viewModel.transform.splitOrientation == .horizontal ? NSCursor.resizeUpDown : NSCursor.resizeLeftRight).set()
                return
            }
            if isPanning {
                NSCursor.closedHand.set()
                return
            }
            if viewModel.mode == .split && !viewModel.flickerEnabled {
                let axis = viewModel.transform.splitOrientation == .horizontal ? vpUV.y : vpUV.x
                let axisLen = viewModel.transform.splitOrientation == .horizontal ? bounds.height : bounds.width
                let distPx = abs(axis - viewModel.transform.splitPosition) * Double(axisLen)
                if distPx < 16 {
                    (viewModel.transform.splitOrientation == .horizontal ? NSCursor.resizeUpDown : NSCursor.resizeLeftRight).set()
                    return
                }
            }
            if viewModel.transform.zoom > 1.02 && !dragging {
                NSCursor.openHand.set()
                return
            }
            NSCursor.arrow.set()
        }

        func handleMouseDown(at point: CGPoint, in bounds: CGRect, clickCount: Int, modifiers: NSEvent.ModifierFlags) {
            attachedView?.window?.makeFirstResponder(attachedView)
            guard viewModel.hasAnySource, bounds.width > 0, bounds.height > 0 else { return }
            let vpUV = pointToTopLeftUV(point, in: bounds)

            if clickCount == 2 && !viewModel.isAnnotating && !viewModel.isMeasuring && !viewModel.isMasking {
                viewModel.toggleDoubleClickZoom(at: vpUV, viewportSize: bounds.size)
                return
            }

            if viewModel.isAnnotating {
                dragHalf = (viewModel.mode == .sideBySide) ? (vpUV.x < 0.5 ? 0 : 1) : nil
                let imageUV = viewModel.viewportToImageUV(clampedSideBySideUV(vpUV), viewportSize: bounds.size)
                let clamped = SIMD2<Double>(min(max(imageUV.x, 0), 1), min(max(imageUV.y, 0), 1))
                dragStartImageUV = clamped
                viewModel.draftAnnotationRect = NormalizedRect(x: clamped.x, y: clamped.y, width: 0, height: 0)
                return
            }

            if viewModel.isMasking {
                dragHalf = (viewModel.mode == .sideBySide) ? (vpUV.x < 0.5 ? 0 : 1) : nil
                let imageUV = viewModel.viewportToImageUV(clampedSideBySideUV(vpUV), viewportSize: bounds.size)
                let clamped = SIMD2<Double>(min(max(imageUV.x, 0), 1), min(max(imageUV.y, 0), 1))
                dragStartImageUV = clamped
                viewModel.draftIgnoreRect = NormalizedRect(x: clamped.x, y: clamped.y, width: 0, height: 0)
                return
            }

            if viewModel.isMeasuring {
                dragHalf = (viewModel.mode == .sideBySide) ? (vpUV.x < 0.5 ? 0 : 1) : nil
                let imageUV = viewModel.viewportToImageUV(clampedSideBySideUV(vpUV), viewportSize: bounds.size)
                let clamped = SIMD2<Double>(min(max(imageUV.x, 0), 1), min(max(imageUV.y, 0), 1))
                dragStartImageUV = clamped
                viewModel.draftMeasurement = MeasurementItem(startUV: clamped, endUV: clamped)
                return
            }

            if viewModel.mode == .split && !viewModel.flickerEnabled && !modifiers.contains(.option) && !modifiers.contains(.command) {
                let axis = viewModel.transform.splitOrientation == .horizontal ? vpUV.y : vpUV.x
                let axisLen = viewModel.transform.splitOrientation == .horizontal ? bounds.height : bounds.width
                let distPx = abs(axis - viewModel.transform.splitPosition) * Double(axisLen)
                if distPx < 24 || viewModel.transform.zoom <= 1.01 {
                    isDraggingSplit = true
                    updateSplit(vpUV: vpUV)
                    return
                }
            }

            if viewModel.transform.zoom > 1.005 || modifiers.contains(.option) || modifiers.contains(.command) {
                isPanning = true
                lastPanLocation = point
            }
        }

        func handleMouseDragged(at point: CGPoint, in bounds: CGRect, modifiers: NSEvent.ModifierFlags) {
            guard bounds.width > 0, bounds.height > 0 else { return }
            let vpUV = pointToTopLeftUV(point, in: bounds)
            viewModel.updateHover(
                viewportPoint: CGPoint(x: point.x, y: bounds.height - point.y),
                viewportUV: vpUV,
                viewportSize: bounds.size
            )

            if viewModel.isAnnotating, let start = dragStartImageUV {
                let current = viewModel.viewportToImageUV(clampedSideBySideUV(vpUV), viewportSize: bounds.size)
                let clamped = SIMD2<Double>(min(max(current.x, 0), 1), min(max(current.y, 0), 1))
                viewModel.draftAnnotationRect = NormalizedRect(
                    x: min(start.x, clamped.x),
                    y: min(start.y, clamped.y),
                    width: abs(clamped.x - start.x),
                    height: abs(clamped.y - start.y)
                )
                return
            }

            if viewModel.isMasking, let start = dragStartImageUV {
                let current = viewModel.viewportToImageUV(clampedSideBySideUV(vpUV), viewportSize: bounds.size)
                let clamped = SIMD2<Double>(min(max(current.x, 0), 1), min(max(current.y, 0), 1))
                viewModel.draftIgnoreRect = NormalizedRect(
                    x: min(start.x, clamped.x),
                    y: min(start.y, clamped.y),
                    width: abs(clamped.x - start.x),
                    height: abs(clamped.y - start.y)
                )
                return
            }

            if viewModel.isMeasuring, let start = dragStartImageUV {
                let current = viewModel.viewportToImageUV(clampedSideBySideUV(vpUV), viewportSize: bounds.size)
                var end = SIMD2<Double>(min(max(current.x, 0), 1), min(max(current.y, 0), 1))
                if modifiers.contains(.shift) {
                    if abs(end.x - start.x) >= abs(end.y - start.y) {
                        end.y = start.y
                    } else {
                        end.x = start.x
                    }
                }
                viewModel.draftMeasurement = MeasurementItem(startUV: start, endUV: end)
                return
            }

            if isDraggingSplit {
                updateSplit(vpUV: vpUV)
                return
            }

            if isPanning {
                viewModel.cancelCameraAnimation()
                let dx = Double(point.x - lastPanLocation.x) / Double(bounds.width)
                let dy = Double(-(point.y - lastPanLocation.y)) / Double(bounds.height)
                let mult = viewModel.mode == .sideBySide ? 2.0 : 1.0
                var next = viewModel.transform
                next.pan.x += dx * mult
                next.pan.y += dy
                next.clampPan()
                viewModel.transform = next
                lastPanLocation = point
                NSCursor.closedHand.set()
            }
        }

        func handleMouseUp(at point: CGPoint, in bounds: CGRect) {
            if viewModel.isAnnotating, let rect = viewModel.draftAnnotationRect {
                if rect.width >= 0.01 && rect.height >= 0.01 {
                    viewModel.commitAnnotation(rect: rect)
                    NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                }
                viewModel.draftAnnotationRect = nil
                dragStartImageUV = nil
            }
            if viewModel.isMasking, let rect = viewModel.draftIgnoreRect {
                if rect.width >= 0.01 && rect.height >= 0.01 {
                    viewModel.commitIgnoreRegion(rect: rect)
                }
                viewModel.draftIgnoreRect = nil
                dragStartImageUV = nil
            }
            if viewModel.isMeasuring, let m = viewModel.draftMeasurement {
                let dist = hypot(m.endUV.x - m.startUV.x, m.endUV.y - m.startUV.y)
                if dist >= 0.005 {
                    viewModel.commitMeasurement(m)
                }
                viewModel.draftMeasurement = nil
                dragStartImageUV = nil
            }
            isDraggingSplit = false
            isPanning = false
            didSnapSplitCenter = false
            dragHalf = nil
            if bounds.width > 0, bounds.height > 0 {
                updateCursor(at: pointToTopLeftUV(point, in: bounds), in: bounds, dragging: false)
            }
        }

        func makeContextMenu(at point: CGPoint, in bounds: CGRect) -> NSMenu? {
            guard viewModel.hasAnySource, bounds.width > 0, bounds.height > 0 else { return nil }
            let vpUV = pointToTopLeftUV(point, in: bounds)
            let imageUV = viewModel.viewportToImageUV(vpUV, viewportSize: bounds.size)
            let menu = NSMenu()

            if imageUV.x >= 0, imageUV.x <= 1, imageUV.y >= 0, imageUV.y <= 1,
               let baseBuf = viewModel.bufferA ?? viewModel.bufferB {
                let contentSize = viewModel.transform.contentPixelSize(referenceSize: baseBuf.size)
                let px = min(max(Int((imageUV.x * Double(contentSize.width)).rounded(.down)), 0), max(0, contentSize.width - 1))
                let py = min(max(Int((imageUV.y * Double(contentSize.height)).rounded(.down)), 0), max(0, contentSize.height - 1))
                let centerUV = SIMD2<Double>((Double(px) + 0.5) / Double(max(1, contentSize.width)), (Double(py) + 0.5) / Double(max(1, contentSize.height)))
                let rawA = viewModel.transform.rawUVForA(contentUV: centerUV)
                let rawB = viewModel.transform.rawUVForB(contentUV: centerUV, referenceSize: baseBuf.size)
                let colA = viewModel.bufferA?.sampleNormalized(u: rawA.x, v: rawA.y)
                let colB = viewModel.bufferB?.sampleNormalized(u: rawB.x, v: rawB.y)

                let labelA = viewModel.isEngineerMode ? "Reference A" : "Original"
                let labelB = viewModel.isEngineerMode ? "Build B" : "Updated"
                if let colA {
                    let item = NSMenuItem(title: "Copy \(labelA) Color (\(colA.displayHex))", action: #selector(copyStringMenuAction(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = colA.displayHex
                    menu.addItem(item)
                }
                if let colB {
                    let item = NSMenuItem(title: "Copy \(labelB) Color (\(colB.displayHex))", action: #selector(copyStringMenuAction(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = colB.displayHex
                    menu.addItem(item)
                }
                if viewModel.isEngineerMode {
                    let coordsStr = "\(px), \(py) px"
                    let coordItem = NSMenuItem(title: "Copy Coordinates (\(coordsStr))", action: #selector(copyStringMenuAction(_:)), keyEquivalent: "")
                    coordItem.target = self
                    coordItem.representedObject = coordsStr
                    menu.addItem(coordItem)
                }
                menu.addItem(.separator())
            }

            let annotate = NSMenuItem(
                title: viewModel.isEngineerMode ? "Annotate Defect Box (A)" : "Highlight Difference (A)",
                action: #selector(toggleAnnotateAction),
                keyEquivalent: ""
            )
            annotate.target = self
            menu.addItem(annotate)

            if viewModel.isEngineerMode {
                let mask = NSMenuItem(title: "Add Ignore Mask (G)", action: #selector(toggleMaskAction), keyEquivalent: "")
                mask.target = self
                menu.addItem(mask)
            }

            let fit = NSMenuItem(title: "Reset Zoom & Pan (0)", action: #selector(resetViewAction), keyEquivalent: "")
            fit.target = self
            menu.addItem(fit)

            return menu
        }

        @objc private func copyStringMenuAction(_ sender: NSMenuItem) {
            guard let text = sender.representedObject as? String else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            viewModel.showToast("Copied \(text)")
        }

        @objc private func toggleAnnotateAction() { viewModel.isAnnotating.toggle() }
        @objc private func toggleMaskAction() { viewModel.isMasking.toggle() }
        @objc private func resetViewAction() { viewModel.resetView() }

        private func clampedSideBySideUV(_ vpUV: SIMD2<Double>) -> SIMD2<Double> {
            guard viewModel.mode == .sideBySide, let half = dragHalf else { return vpUV }
            let clampedX = (half == 0)
                ? min(max(vpUV.x, 0.0), 0.4999)
                : min(max(vpUV.x, 0.5001), 1.0)
            return SIMD2<Double>(clampedX, vpUV.y)
        }

        func handleMagnify(delta: CGFloat, at point: CGPoint, in bounds: CGRect) {
            guard viewModel.hasAnySource, bounds.width > 0, bounds.height > 0 else { return }
            let anchorUV = pointToTopLeftUV(point, in: bounds)
            let factor = exp(Double(delta))
            viewModel.zoom(to: viewModel.transform.zoom * factor, aroundViewportUV: anchorUV, viewportSize: bounds.size)
        }

        func handleScroll(event: NSEvent, at point: CGPoint, in bounds: CGRect) {
            guard viewModel.hasAnySource, bounds.width > 0, bounds.height > 0 else { return }
            let modifiers = event.modifierFlags
            let scale: Double = event.hasPreciseScrollingDeltas ? 1.0 : 10.0
            let dx = min(max(Double(event.scrollingDeltaX) * scale, -80.0), 80.0)
            let dy = min(max(Double(event.scrollingDeltaY) * scale, -45.0), 45.0)

            if modifiers.contains(.option) || modifiers.contains(.command) {
                let anchorUV = pointToTopLeftUV(point, in: bounds)
                let factor = exp(dy * 0.008)
                viewModel.zoom(to: viewModel.transform.zoom * factor, aroundViewportUV: anchorUV, viewportSize: bounds.size)
            } else if viewModel.transform.zoom > 1.001 {
                viewModel.cancelCameraAnimation()
                let mult = viewModel.mode == .sideBySide ? 2.0 : 1.0
                var next = viewModel.transform
                next.pan.x += (dx / Double(bounds.width)) * mult
                next.pan.y += (dy / Double(bounds.height))
                next.clampPan()
                viewModel.transform = next
            }
        }

        private func updateSplit(vpUV: SIMD2<Double>) {
            var value = viewModel.transform.splitOrientation == .horizontal ? vpUV.y : vpUV.x
            value = min(max(value, 0.0), 1.0)
            if abs(value - 0.5) < 0.012 {
                value = 0.5
                if !didSnapSplitCenter {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    didSnapSplitCenter = true
                }
            } else {
                didSnapSplitCenter = false
            }
            viewModel.transform.splitPosition = value
        }

        private func pointToTopLeftUV(_ point: CGPoint, in bounds: CGRect) -> SIMD2<Double> {
            let u = Double(point.x / bounds.width)
            let v = Double(1.0 - point.y / bounds.height)
            return SIMD2<Double>(u, v)
        }
    }
}

final class InteractiveParityMTKView: MTKView {
    weak var coordinator: ComparisonCanvasView.Coordinator?
    private var trackingAreaRef: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func layout() {
        super.layout()
        coordinator?.handleViewportResize(bounds.size)
    }

    func syncProMotionDisplayCadence() {
        let displayFPS = window?.screen?.maximumFramesPerSecond ?? 120
        let targetFPS = max(120, displayFPS)
        if preferredFramesPerSecond != targetFPS {
            preferredFramesPerSecond = targetFPS
        }
        if let metalLayer = layer as? CAMetalLayer {
            metalLayer.displaySyncEnabled = true
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncProMotionDisplayCadence()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        syncProMotionDisplayCadence()
        setNeedsDisplay(bounds)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let loc = convert(event.locationInWindow, from: nil)
        return coordinator?.makeContextMenu(at: loc, in: bounds)
    }

    override func mouseMoved(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        coordinator?.handleMouseMoved(at: loc, in: bounds)
    }

    override func mouseExited(with event: NSEvent) {
        coordinator?.handleMouseExited()
    }

    override func mouseDown(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        coordinator?.handleMouseDown(at: loc, in: bounds, clickCount: event.clickCount, modifiers: event.modifierFlags)
    }

    override func mouseDragged(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        coordinator?.handleMouseDragged(at: loc, in: bounds, modifiers: event.modifierFlags)
    }

    override func mouseUp(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        coordinator?.handleMouseUp(at: loc, in: bounds)
    }

    override func magnify(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        coordinator?.handleMagnify(delta: event.magnification, at: loc, in: bounds)
    }

    override func scrollWheel(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        coordinator?.handleScroll(event: event, at: loc, in: bounds)
    }
}
