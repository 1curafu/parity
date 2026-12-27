import Foundation

/// Room kept free around the fitted picture, as a part of the viewport on each side.
public struct ViewportMargins: Equatable, Sendable {
    public var left: Double
    public var top: Double
    public var right: Double
    public var bottom: Double

    public static let zero = ViewportMargins(left: 0, top: 0, right: 0, bottom: 0)

    public init(left: Double, top: Double, right: Double, bottom: Double) {
        self.left = finiteClamp(left, 0, 0.6)
        self.top = finiteClamp(top, 0, 0.6)
        self.right = finiteClamp(right, 0, 0.6)
        self.bottom = finiteClamp(bottom, 0, 0.6)
    }
}

/// Pure geometric transform between viewport space and normalized image space.
/// Keeps Metal rendering, mouse hit-testing, 8x pixel loupe sampling, diff metrics,
/// and annotation boxes mathematically identical at every zoom level.
public struct ViewportTransform: Equatable, Codable, Sendable {
    /// Zoom factor where 1.0 fits the reference inside the viewport.
    public var zoom: Double
    /// Pan offset in normalized viewport units.
    public var pan: SIMD2<Double>
    /// Manual alignment shift applied to Build B in trimmed Reference A content pixels.
    public var buildOffsetPixels: SIMD2<Double>
    /// Manual scale multiplier applied to Build B (1.0 = exact match).
    public var buildScale: Double
    /// Edge trim applied to Reference A.
    public var trimA: TrimInsets
    /// Edge trim applied to Build B.
    public var trimB: TrimInsets
    /// Split curtain position in [0, 1] viewport UV.
    public var splitPosition: Double
    public var splitOrientation: SplitOrientation
    /// Set by the window it is shown in. Not part of a saved comparison.
    public var margins: ViewportMargins = .zero
    /// Side by Side puts wide pictures above each other: the design in the upper half of the view.
    /// Set by the window as well.
    public var isStacked = false
    /// Room between two pictures that lie above each other, as a part of the height of the view.
    public var stackGap = 0.0

    private enum CodingKeys: String, CodingKey {
        case zoom, pan, buildOffsetPixels, buildScale, trimA, trimB, splitPosition, splitOrientation
    }

    public static let identity = ViewportTransform()

    public init(
        zoom: Double = 1.0,
        pan: SIMD2<Double> = .zero,
        buildOffsetPixels: SIMD2<Double> = .zero,
        buildScale: Double = 1.0,
        trimA: TrimInsets = .zero,
        trimB: TrimInsets = .zero,
        splitPosition: Double = 0.5,
        splitOrientation: SplitOrientation = .vertical
    ) {
        self.zoom = finiteClamp(zoom, 0.25, 16.0)
        self.pan = SIMD2<Double>(pan.x.isFinite ? pan.x : 0, pan.y.isFinite ? pan.y : 0)
        self.buildOffsetPixels = SIMD2<Double>(
            buildOffsetPixels.x.isFinite ? buildOffsetPixels.x : 0,
            buildOffsetPixels.y.isFinite ? buildOffsetPixels.y : 0
        )
        self.buildScale = finiteClamp(buildScale, 0.25, 4.0)
        self.trimA = trimA
        self.trimB = trimB
        self.splitPosition = finiteClamp(splitPosition, 0.0, 1.0)
        self.splitOrientation = splitOrientation
    }

    public mutating func resetView() {
        zoom = 1.0
        pan = .zero
    }

    /// Resets only Build B spatial offset and scale while preserving Window Trim presets.
    public mutating func resetSpatialAlignment() {
        buildOffsetPixels = .zero
        buildScale = 1.0
    }

    /// Full reset of both spatial alignment and window trims.
    public mutating func resetAlignment() {
        buildOffsetPixels = .zero
        buildScale = 1.0
        trimA = .zero
        trimB = .zero
    }

    /// Clamps pan offset so the image cannot be dragged completely off-screen.
    public mutating func clampPan() {
        let maxPan = max(0.35, zoom * 0.65)
        pan.x = finiteClamp(pan.x, -maxPan, maxPan)
        pan.y = finiteClamp(pan.y, -maxPan, maxPan)
    }

    /// Trimmed content pixel dimensions of Reference A.
    public func contentPixelSize(referenceSize: PixelSize) -> PixelSize {
        guard !referenceSize.isEmpty else { return .zero }
        return PixelSize(
            width: max(1, Int((Double(referenceSize.width) * trimA.activeWidth).rounded())),
            height: max(1, Int((Double(referenceSize.height) * trimA.activeHeight).rounded()))
        )
    }

    /// Zooms smoothly while keeping the image point under `anchorViewportUV` stationary.
    public mutating func zoomAround(
        newZoom rawZoom: Double,
        anchorViewportUV: SIMD2<Double>,
        viewportSize: SIMD2<Double>,
        imageAspect: Double,
        sideBySide: Bool = false
    ) {
        let clampedZoom = finiteClamp(rawZoom, 0.25, 16.0)
        let imageUVBefore = viewportToImageUV(
            viewportUV: anchorViewportUV,
            viewportSize: viewportSize,
            imageAspect: imageAspect,
            sideBySide: sideBySide
        )

        self.zoom = clampedZoom
        let localAnchor = sideBySide ? inHalf(anchorViewportUV) : anchorViewportUV

        var zeroPan = ViewportTransform(zoom: clampedZoom, pan: .zero)
        zeroPan.margins = margins
        zeroPan.isStacked = isStacked
        zeroPan.stackGap = stackGap
        let rectZeroPan = zeroPan.fittedImageRect(
            viewportSize: viewportSize,
            imageAspect: imageAspect,
            sideBySide: sideBySide,
            half: sideBySide ? half(at: anchorViewportUV) : nil
        )
        let targetOriginX = localAnchor.x - imageUVBefore.x * rectZeroPan.width
        let targetOriginY = localAnchor.y - imageUVBefore.y * rectZeroPan.height
        self.pan = SIMD2<Double>(targetOriginX - rectZeroPan.x, targetOriginY - rectZeroPan.y)

        if abs(clampedZoom - 1.0) <= 0.005 {
            self.pan = .zero
        } else {
            clampPan()
        }
    }

    /// Computes the aspect-fit rectangle in normalized viewport space [0, 1] x [0, 1]
    /// (origin at top-left, matching screen/Metal texture coordinates).
    public func fittedImageRect(
        viewportSize: SIMD2<Double>,
        imageAspect: Double,
        sideBySide: Bool = false,
        half: Int? = nil
    ) -> NormalizedRect {
        guard viewportSize.x > 0, viewportSize.y > 0, imageAspect > 0, imageAspect.isFinite else {
            return NormalizedRect(x: 0, y: 0, width: 1, height: 1)
        }

        // Side by side shows the same rectangle in both halves, so both keep the larger margin.
        let isBeside = sideBySide && !isStacked, isAbove = sideBySide && isStacked
        let side = Swift.max(margins.left, margins.right)
        let left = isBeside ? side : margins.left
        let right = isBeside ? side : margins.right
        // Above each other, both share the height that margins and the gap leave. All of it is counted in
        // halves of the view, so parts of the whole height take twice as much.
        let top = margins.top * (isAbove ? 2 : 1), bottom = margins.bottom * (isAbove ? 2 : 1)
        let freeW = Swift.max(0.15, 1.0 - left - right)
        let freeH = Swift.max(0.1, isAbove ? (2.0 - top - bottom - stackGap * 2) / 2 : 1.0 - top - bottom)
        let effectiveViewportWidth = (isBeside ? (viewportSize.x * 0.5) : viewportSize.x) * freeW
        let viewportAspect = effectiveViewportWidth / ((isAbove ? viewportSize.y * 0.5 : viewportSize.y) * freeH)

        let baseW: Double
        let baseH: Double
        if imageAspect > viewportAspect {
            baseW = freeW
            baseH = freeH * viewportAspect / imageAspect
        } else {
            baseH = freeH
            baseW = freeW * imageAspect / viewportAspect
        }

        let safeZoom = finiteClamp(zoom, 0.25, 16.0)
        let scaledW = baseW * safeZoom
        let scaledH = baseH * safeZoom
        // Two pictures begin at one height, and narrow ones lean towards the middle, or the eye has far to
        // go. The more they are zoomed the less, so that both show the same place.
        let rest = finiteClamp(2 - safeZoom, 0, 1)
        var middleX = left + freeW * 0.5, middleY = top + freeH * 0.5
        if isBeside {
            middleX += (half.map { $0 == 0 ? 1.0 : -1.0 } ?? 0) * rest * (freeW - baseW) * 0.5
            middleY += rest * (baseH - freeH) * 0.5
        } else if isAbove {
            let start = half == 1 ? top + freeH + stackGap * 2 - 1 : top
            middleY = 0.5 + (start + baseH * 0.5 - 0.5) * rest
        }
        let x = middleX - scaledW * 0.5 + (pan.x.isFinite ? pan.x : 0)
        let y = middleY - scaledH * 0.5 + (pan.y.isFinite ? pan.y : 0)

        return NormalizedRect(x: x, y: y, width: scaledW, height: scaledH)
    }

    /// Which picture of Side by Side a place in the view belongs to: 0 for the design, 1 for the build.
    public func half(at viewportUV: SIMD2<Double>) -> Int { (isStacked ? viewportUV.y : viewportUV.x) < 0.5 ? 0 : 1 }

    /// A place in the view as a place in its own half.
    private func inHalf(_ uv: SIMD2<Double>) -> SIMD2<Double> {
        let start = half(at: uv) == 0 ? 0.0 : 0.5
        return isStacked ? SIMD2(uv.x, (uv.y - start) * 2) : SIMD2((uv.x - start) * 2, uv.y)
    }

    /// Maps a viewport normalized point (top-left origin, [0, 1]) to content image UV [0, 1].
    public func viewportToImageUV(
        viewportUV: SIMD2<Double>,
        viewportSize: SIMD2<Double>,
        imageAspect: Double,
        sideBySide: Bool = false
    ) -> SIMD2<Double> {
        let localUV = sideBySide ? inHalf(viewportUV) : viewportUV

        let rect = fittedImageRect(
            viewportSize: viewportSize,
            imageAspect: imageAspect,
            sideBySide: sideBySide,
            half: sideBySide ? half(at: viewportUV) : nil
        )
        let u = (localUV.x - rect.x) / max(rect.width, 1e-6)
        let v = (localUV.y - rect.y) / max(rect.height, 1e-6)
        return SIMD2<Double>(u, v)
    }

    /// Maps content image UV [0, 1] back to viewport normalized point (top-left origin, [0, 1]).
    public func imageUVToViewport(
        imageUV: SIMD2<Double>,
        viewportSize: SIMD2<Double>,
        imageAspect: Double,
        sideBySideHalf: Int? = nil
    ) -> SIMD2<Double> {
        let isSideBySide = sideBySideHalf != nil
        let rect = fittedImageRect(
            viewportSize: viewportSize,
            imageAspect: imageAspect,
            sideBySide: isSideBySide,
            half: sideBySideHalf
        )
        let localX = rect.x + imageUV.x * rect.width
        let localY = rect.y + imageUV.y * rect.height

        if let half = sideBySideHalf {
            let start = half == 0 ? 0.0 : 0.5
            return isStacked ? SIMD2<Double>(localX, start + localY * 0.5) : SIMD2<Double>(start + localX * 0.5, localY)
        }
        return SIMD2<Double>(localX, localY)
    }

    /// Maps content UV [0, 1] to raw texture UV for Source A.
    /// Bounds-checks content UV BEFORE trim so trimmed window bezels can never bleed back into view.
    public func rawUVForA(contentUV: SIMD2<Double>) -> SIMD2<Double> {
        guard contentUV.x >= 0, contentUV.x <= 1, contentUV.y >= 0, contentUV.y <= 1 else {
            return SIMD2<Double>(-1, -1)
        }
        return trimA.isZero ? contentUV : trimA.mapUV(contentUV)
    }

    /// Maps content UV [0, 1] to raw texture UV for Source B, applying content-space offset BEFORE scale
    /// (so `buildOffsetPixels` is exact in Reference A content pixels at every `buildScale`),
    /// and bounds-checking content UV BEFORE `trimB` to prevent trimmed bezel bleed.
    public func rawUVForB(contentUV: SIMD2<Double>, referenceSize: PixelSize) -> SIMD2<Double> {
        var uv = contentUV
        if buildOffsetPixels.x != 0 || buildOffsetPixels.y != 0 {
            let contentSize = contentPixelSize(referenceSize: referenceSize)
            if contentSize.width > 0 { uv.x -= buildOffsetPixels.x / Double(contentSize.width) }
            if contentSize.height > 0 { uv.y -= buildOffsetPixels.y / Double(contentSize.height) }
        }
        if abs(buildScale - 1.0) > 1e-9 {
            let safeScale = max(buildScale, 1e-4)
            let centered = uv - SIMD2<Double>(0.5, 0.5)
            uv = centered / safeScale + SIMD2<Double>(0.5, 0.5)
        }
        guard uv.x >= 0, uv.x <= 1, uv.y >= 0, uv.y <= 1 else {
            return SIMD2<Double>(-1, -1)
        }
        return trimB.isZero ? uv : trimB.mapUV(uv)
    }

    /// The other way round: where an area of a whole picture lies in what is compared.
    public func contentRect(ofRaw rect: NormalizedRect, slot: SourceSlot, referenceSize: PixelSize) -> NormalizedRect {
        let trim = slot == .reference ? trimA : trimB
        var origin = SIMD2((rect.x - trim.left) / trim.activeWidth, (rect.y - trim.top) / trim.activeHeight)
        var size = SIMD2(rect.width / trim.activeWidth, rect.height / trim.activeHeight)
        if slot == .build {
            let content = contentPixelSize(referenceSize: referenceSize)
            origin = (origin - 0.5) * buildScale + 0.5
            origin += SIMD2(buildOffsetPixels.x / Double(max(1, content.width)), buildOffsetPixels.y / Double(max(1, content.height)))
            size *= buildScale
        }
        return NormalizedRect(x: origin.x, y: origin.y, width: size.x, height: size.y)
    }

    /// Fast inner-loop variant using precomputed `invContentW` / `invContentH`.
    @inline(__always)
    public func rawUVForBPrecomputed(
        contentUV: SIMD2<Double>,
        invContentW: Double,
        invContentH: Double
    ) -> SIMD2<Double> {
        var uv = contentUV
        if buildOffsetPixels.x != 0 || buildOffsetPixels.y != 0 {
            uv.x -= buildOffsetPixels.x * invContentW
            uv.y -= buildOffsetPixels.y * invContentH
        }
        if abs(buildScale - 1.0) > 1e-9 {
            let safeScale = max(buildScale, 1e-4)
            let centered = uv - SIMD2<Double>(0.5, 0.5)
            uv = centered / safeScale + SIMD2<Double>(0.5, 0.5)
        }
        guard uv.x >= 0, uv.x <= 1, uv.y >= 0, uv.y <= 1 else {
            return SIMD2<Double>(-1, -1)
        }
        return trimB.isZero ? uv : trimB.mapUV(uv)
    }
}
