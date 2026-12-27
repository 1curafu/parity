import AppKit
import ParityCore
import QuartzCore
import SwiftUI

/// Movement of the interface. Springs without overshoot, short enough not to be waited for.
@MainActor
enum Motion {
    static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Small changes of state: hover, a label, a button.
    static var quick: Animation { .easeOut(duration: 0.16) }
    /// A panel that comes from its own edge.
    static var panel: Animation { isReduced ? .easeOut(duration: 0.18) : .smooth(duration: 0.34) }
    /// Something that travels from one place to another, such as the card between differences.
    static var glide: Animation { isReduced ? .easeOut(duration: 0.18) : .smooth(duration: 0.38) }
    /// The two sheets at launch and when a pair is complete.
    static var sheets: Animation { isReduced ? .easeOut(duration: 0.2) : .spring(duration: 0.62, bounce: 0.12) }
}

/// Drawing, zoom and the loupe.
extension ParityViewModel {
    // MARK: Renderer

    func syncRenderer() {
        renderer.mode = stage.renderMode
        renderer.transform = transform
        renderer.onionOpacity = mix
        renderer.onionStyle = blendStyle
        renderer.showsHeatMap = showsHeatMap && stage == .differences
        // In Motion the moving part is the subject. Single pixels that differ would only look like dirt.
        renderer.diffThreshold = stage == .motion ? 1000 : max(sensitivity, DifferenceScanner.noiseFloor)
        renderer.diffAmplification = 3
        renderer.flickerEnabled = isBlinking && stage == .overlay
        renderer.flickerHz = 1.6
        renderer.isLightMode = isLightMode
        renderer.backdropMode = settings.backdrop
        renderer.colorBlindMode = visionSimulation
        renderer.ignoreRegions = stage == .motion ? [] : skippedAreas
        renderer.areas = stage == .motion ? [movingRect(.build)].compactMap { $0.map { FadeArea(rect: $0, weight: 1) } } : fadeAreas()
        renderer.requestRedraw()
    }

    private func fadeAreas() -> [FadeArea] {
        report.all.compactMap { difference in
            guard let rect = difference.rect else { return nil }
            // Not only color can be far apart. Something moved or changed is as strong as it gets.
            let distance = difference.isColorOnly ? difference.colorStrength ?? 0 : 30
            let weight = showsHeatMap && difference.state == .shown ? 1 : areaWeights[difference.id] ?? weight(of: difference)
            return FadeArea(rect: rect, weight: weight, surroundings: surroundings[difference.id], heat: min(1, 0.35 + 0.65 * distance / 30))
        }
    }

    func updateRenderingCadence() {
        renderer.setContinuousRendering(glide != nil || isEasing || isPlaying || isRecording || isLive || (isBlinking && stage == .overlay))
    }

    /// Matching areas fade only when there is something to leave in color.
    var wantsFade: Bool {
        guard hasBoth, hasScanned, !isUnrelated else { return false }
        if stage == .motion { return movingB.contains { $0 != nil } }
        return stage == .differences && report.all.contains { $0.state == .shown && $0.rect != nil }
    }

    /// How much of its color an area keeps. Others step back while one is being asked about.
    private func weight(of difference: Difference) -> Double {
        guard difference.state == .shown else { return 0 }
        guard let selected = report[id: selectedID], selected.rect != nil, selected.state == .shown else { return 1 }
        return selected.id == difference.id ? 1 : isLightMode ? 0.5 : 0.75
    }

    /// Room around the picture in points. Jumps while the window is being resized, glides otherwise.
    func setMargins(_ insets: NSEdgeInsets, animated: Bool) {
        let w = Double(max(1, viewportSize.width)), h = Double(max(1, viewportSize.height))
        let margins = ViewportMargins(left: insets.left / w, top: insets.top / h, right: insets.right / w, bottom: insets.bottom / h)
        if transform.stackGap != 50 / h { transform.stackGap = 50 / h }
        targetMargins = margins
        if animated { startEasing() } else if transform.margins != margins { transform.margins = margins }
    }

    func startEasing() {
        lastEaseTime = CACurrentMediaTime()
        isEasing = true
        renderer.requestRedraw()
    }

    /// Runs right before each frame is drawn.
    func tick(at now: CFTimeInterval) {
        if let glide {
            let t = min(1, max(0, (now - glide.start) / glide.duration))
            let eased = 1 - pow(1 - t, 4)
            var next = transform
            next.zoom = glide.fromZoom + (glide.toZoom - glide.fromZoom) * eased
            next.pan = glide.fromPan + (glide.toPan - glide.fromPan) * eased
            transform = next
            if t >= 1 { self.glide = nil }
        }
        if isEasing { ease(at: now) }
        if isPlaying { advancePlayback(at: now) }
    }

    private func ease(at now: CFTimeInterval) {
        let dt = min(0.05, max(0.001, now - lastEaseTime))
        lastEaseTime = now
        var settled = true
        func approach(_ value: Double, _ target: Double, _ speed: Double) -> Double {
            if Motion.isReduced && speed < 20 { return approachFast(value, target, dt) }
            let next = target + (value - target) * exp(-speed * dt)
            if abs(next - target) < 0.004 { return target }
            settled = false
            return next
        }
        func approachFast(_ value: Double, _ target: Double, _ dt: Double) -> Double {
            let next = target + (value - target) * exp(-24 * dt)
            if abs(next - target) < 0.004 { return target }
            settled = false
            return next
        }

        let fadeTarget = wantsFade && now >= fadeHoldUntil ? 1.0 : 0.0
        if wantsFade && now < fadeHoldUntil { settled = false }
        renderer.fadeAmount = approach(renderer.fadeAmount, fadeTarget, 5)
        renderer.showDesign = approach(renderer.showDesign, showsDesign ? 1 : 0, 30)

        // The picture moves aside for the card and back.
        if var margins = targetMargins, margins != transform.margins {
            func side(_ path: WritableKeyPath<ViewportMargins, Double>) {
                let now = transform.margins[keyPath: path], goal = margins[keyPath: path]
                let next = goal + (now - goal) * exp(-(Motion.isReduced ? 60 : 13) * dt)
                if abs(next - goal) >= 0.0004 {
                    settled = false
                    margins[keyPath: path] = next
                }
            }
            side(\.left)
            side(\.top)
            side(\.right)
            side(\.bottom)
            transform.margins = margins
        }

        var weights: [UUID: Double] = [:]
        for difference in report.all where difference.rect != nil {
            let target = weight(of: difference)
            weights[difference.id] = approach(areaWeights[difference.id] ?? target, target, 9)
        }
        areaWeights = weights
        if stage != .motion {
            renderer.areas = fadeAreas()
        }
        if settled { isEasing = false }
    }

    // MARK: Zoom

    private var viewport: SIMD2<Double> { SIMD2(Double(max(1, viewportSize.width)), Double(max(1, viewportSize.height))) }

    func setZoom(_ zoom: Double, around anchor: SIMD2<Double> = SIMD2(0.5, 0.5), animated: Bool = false) {
        var next = transform
        next.zoomAround(newZoom: min(max(zoom, 1), 16), anchorViewportUV: anchor, viewportSize: viewport,
                        imageAspect: aspect(half: transform.half(at: anchor)), sideBySide: stage == .sideBySide)
        if animated { moveCamera(zoom: next.zoom, pan: next.pan) } else {
            glide = nil
            transform = next
        }
    }

    func resetView() { moveCamera(zoom: 1, pan: .zero) }

    func toggleZoom(at anchor: SIMD2<Double>) {
        if transform.zoom > 1.1 { resetView() } else { setZoom(2.5, around: anchor, animated: true) }
    }

    func moveCamera(zoom: Double, pan: SIMD2<Double>) {
        guard !Motion.isReduced else {
            glide = nil
            transform.zoom = zoom
            transform.pan = pan
            return
        }
        glide = CameraGlide(start: CACurrentMediaTime(), duration: 0.32, fromZoom: transform.zoom, toZoom: zoom, fromPan: transform.pan, toPan: pan)
    }

    func center(on rect: NormalizedRect, zoom: Double? = nil) {
        var still = transform
        if let zoom { still.zoom = zoom }
        still.pan = .zero
        let picture = still.fittedImageRect(viewportSize: viewport, imageAspect: aspect(half: 1), sideBySide: stage == .sideBySide, half: stage == .sideBySide ? 1 : nil)
        // The middle of the place the whole picture has, not of the view: controls lie around it.
        var whole = still
        whole.zoom = 1
        let rest = whole.fittedImageRect(viewportSize: viewport, imageAspect: aspect(half: 1), sideBySide: stage == .sideBySide, half: stage == .sideBySide ? 1 : nil)
        let free = SIMD2(rest.x + rest.width / 2, rest.y + rest.height / 2)
        still.pan = SIMD2(
            free.x - (picture.x + (rect.minX + rect.width / 2) * picture.width),
            free.y - (picture.y + (rect.minY + rect.height / 2) * picture.height)
        )
        still.clampPan()
        moveCamera(zoom: still.zoom, pan: still.pan)
    }

    /// Goes close enough to one difference to see it well.
    func lookCloser(at difference: Difference) {
        guard let rect = difference.rect else { return }
        center(on: rect, zoom: min(6, max(1.6, 0.7 / max(rect.width, 0.01))))
    }

    // MARK: Places

    /// Side by Side shows each picture in its own shape. Everywhere else the design's shape counts.
    private func aspect(half: Int?) -> Double {
        stage == .sideBySide && half == 1 ? renderer.buildAspectRatio : renderer.referenceAspectRatio
    }

    func imageUV(at viewportUV: SIMD2<Double>) -> SIMD2<Double> {
        transform.viewportToImageUV(viewportUV: viewportUV, viewportSize: viewport,
                                    imageAspect: aspect(half: transform.half(at: viewportUV)), sideBySide: stage == .sideBySide)
    }

    /// - Parameter half: 0 for the design and 1 for the build in Side by Side.
    func viewRect(_ rect: NormalizedRect, half: Int? = nil) -> CGRect {
        let half = stage == .sideBySide ? (half ?? 1) : nil
        func point(_ u: Double, _ v: Double) -> CGPoint {
            let p = transform.imageUVToViewport(imageUV: SIMD2(u, v), viewportSize: viewport, imageAspect: aspect(half: half), sideBySideHalf: half)
            return CGPoint(x: p.x * viewportSize.width, y: p.y * viewportSize.height)
        }
        let a = point(rect.minX, rect.minY), b = point(rect.maxX, rect.maxY)
        return CGRect(x: a.x, y: a.y, width: max(0, b.x - a.x), height: max(0, b.y - a.y))
    }

    var pictureRect: CGRect { viewRect(NormalizedRect(x: 0, y: 0, width: 1, height: 1)) }

    func difference(at uv: SIMD2<Double>) -> Difference? {
        report.shown.filter { $0.rect?.contains(u: uv.x, v: uv.y) == true }
            .min { ($0.rect!.width * $0.rect!.height) < ($1.rect!.width * $1.rect!.height) }
    }

    func note(at uv: SIMD2<Double>) -> DifferenceReport.Note? {
        report.notes.last { $0.rect.contains(u: uv.x, v: uv.y) }
    }

    // MARK: Loupe

    func hover(point: CGPoint, uv: SIMD2<Double>) {
        hoverPoint = point
        hoverUV = imageUV(at: uv)
        if tool == .loupe { refreshLoupe() }
    }

    func endHover() {
        hoverPoint = nil
        hoverUV = nil
        loupeSample = nil
    }

    func refreshLoupe() {
        guard tool == .loupe, let uv = hoverUV, (0...1).contains(uv.x), (0...1).contains(uv.y),
              let a = shownA ?? bufferA, let b = shownB ?? bufferB else {
            loupeSample = nil
            return
        }
        let size = contentSize
        guard !size.isEmpty else { return }
        let x = min(max(Int(uv.x * Double(size.width)), 0), size.width - 1)
        let y = min(max(Int(uv.y * Double(size.height)), 0), size.height - 1)
        func colors(_ px: Int, _ py: Int) -> (RGBAColor, RGBAColor) {
            let place = SIMD2((Double(px) + 0.5) / Double(size.width), (Double(py) + 0.5) / Double(size.height))
            let rawA = transform.rawUVForA(contentUV: place), rawB = transform.rawUVForB(contentUV: place, referenceSize: a.size)
            return (a.sampleNormalized(u: rawA.x, v: rawA.y), b.sampleNormalized(u: rawB.x, v: rawB.y))
        }
        let radius = 7
        var patchA: [RGBAColor] = [], patchB: [RGBAColor] = []
        for dy in -radius...radius {
            for dx in -radius...radius {
                let pair = colors(x + dx, y + dy)
                patchA.append(pair.0)
                patchB.append(pair.1)
            }
        }
        let center = colors(x, y)
        loupeSample = LoupeSample(pixelX: x, pixelY: y, colorA: center.0, colorB: center.1,
                                  deltaE: ColorMath.deltaE(center.0, center.1), patchSize: radius * 2 + 1, patchA: patchA, patchB: patchB)
    }
}
