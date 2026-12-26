import Foundation

/// Finds where the element inside a difference area starts and ends on each side.
/// Returns nothing when the background is not even, or when the element touches the edge of the
/// area, because then its real size is unknown.
public enum ContentBoundsEstimator {
    public static func estimate(
        reference: PixelBuffer,
        build: PixelBuffer,
        rect: NormalizedRect,
        transform: ViewportTransform
    ) -> (design: PixelRect, build: PixelRect)? {
        let content = transform.contentPixelSize(referenceSize: reference.size)
        let area = rect.pixelRect(in: content)
        guard area.width >= 8, area.height >= 8 else { return nil }
        guard let design = bounds(in: reference, slot: .reference, area: area, content: content, referenceSize: reference.size, transform: transform),
              let built = bounds(in: build, slot: .build, area: area, content: content, referenceSize: reference.size, transform: transform)
        else { return nil }
        return (design, built)
    }

    private static func bounds(
        in buffer: PixelBuffer,
        slot: SourceSlot,
        area: PixelRect,
        content: PixelSize,
        referenceSize: PixelSize,
        transform: ViewportTransform
    ) -> PixelRect? {
        func color(_ x: Int, _ y: Int) -> RGBAColor {
            let uv = SIMD2<Double>(
                (Double(area.x + x) + 0.5) / Double(content.width),
                (Double(area.y + y) + 0.5) / Double(content.height)
            )
            let raw = slot == .reference
                ? transform.rawUVForA(contentUV: uv)
                : transform.rawUVForB(contentUV: uv, referenceSize: referenceSize)
            return buffer.sampleNormalized(u: raw.x, v: raw.y)
        }

        let w = area.width, h = area.height
        let background = color(0, 0)
        let isBackground: (RGBAColor) -> Bool = { ColorMath.deltaE($0, background) < 4 }

        // The whole rim has to be one even background, or the edges mean nothing.
        let rimStep = max(1, (w + h) / 160)
        for x in stride(from: 0, to: w, by: rimStep) where !isBackground(color(x, 0)) || !isBackground(color(x, h - 1)) { return nil }
        for y in stride(from: 0, to: h, by: rimStep) where !isBackground(color(0, y)) || !isBackground(color(w - 1, y)) { return nil }

        // Long areas are sampled across, but every row and column is still visited.
        let stepX = max(1, w / 240), stepY = max(1, h / 240)
        func rowHasContent(_ y: Int) -> Bool {
            stride(from: 0, to: w, by: stepX).contains { !isBackground(color($0, y)) }
        }
        func columnHasContent(_ x: Int) -> Bool {
            stride(from: 0, to: h, by: stepY).contains { !isBackground(color(x, $0)) }
        }
        guard let top = (0..<h).first(where: rowHasContent),
              let bottom = (0..<h).last(where: rowHasContent),
              let left = (0..<w).first(where: columnHasContent),
              let right = (0..<w).last(where: columnHasContent)
        else { return nil }
        return PixelRect(x: area.x + left, y: area.y + top, width: right - left + 1, height: bottom - top + 1)
    }
}

/// What lies around the element inside a difference area of the build. The canvas fades it together
/// with everything that matches, so that only the element itself keeps its color.
public struct AreaSurroundings: Equatable, Sendable {
    public var background: RGBAColor
    /// The element when it is a filled shape such as a button. Everything inside belongs to it, even
    /// wording in the color of the background.
    public var solid: NormalizedRect?
    /// The color that covers most of that shape.
    public var fill: RGBAColor?

    /// Nothing when the edge of the area has no even color, or when the area is empty in the build:
    /// then the empty place itself is what differs, and it has to stay visible.
    public static func find(build: PixelBuffer, referenceSize: PixelSize, rect: NormalizedRect, transform: ViewportTransform) -> AreaSurroundings? {
        func color(_ x: Double, _ y: Double) -> RGBAColor {
            let raw = transform.rawUVForB(contentUV: SIMD2(rect.minX + x * rect.width, rect.minY + y * rect.height), referenceSize: referenceSize)
            return raw.x < 0 ? .clear : build.sampleNormalized(u: raw.x, v: raw.y)
        }
        func isNear(_ a: RGBAColor, _ b: RGBAColor) -> Bool {
            abs(Int(a.r) - Int(b.r)) <= 6 && abs(Int(a.g) - Int(b.g)) <= 6 && abs(Int(a.b) - Int(b.b)) <= 6 && a.a > 250 && b.a > 250
        }
        let edge = (0..<24).flatMap { i -> [RGBAColor] in
            let t = (Double(i) + 0.5) / 24
            return [color(t, 0.004), color(t, 0.996), color(0.004, t), color(0.996, t)]
        }
        guard let background = edge.max(by: { a, b in edge.count { isNear($0, a) } < edge.count { isNear($0, b) } }),
              edge.count(where: { isNear($0, background) }) >= edge.count * 6 / 10 else { return nil }

        let steps = 96
        var left = steps, right = -1, top = steps, bottom = -1, filled = 0
        for y in 0..<steps {
            for x in 0..<steps where !isNear(color((Double(x) + 0.5) / Double(steps), (Double(y) + 0.5) / Double(steps)), background) {
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
                filled += 1
            }
        }
        guard filled >= steps * steps / 100 else { return nil }

        // A filled shape has an unbroken rim. Words do not.
        let x0 = Double(left) / Double(steps), x1 = Double(right + 1) / Double(steps)
        let y0 = Double(top) / Double(steps), y1 = Double(bottom + 1) / Double(steps)
        let dx = (x1 - x0) * 0.05, dy = (y1 - y0) * 0.08
        let rim = (0..<20).flatMap { i -> [RGBAColor] in
            let t = 0.2 + 0.6 * Double(i) / 19
            let x = x0 + t * (x1 - x0), y = y0 + t * (y1 - y0)
            return [color(x, y0 + dy), color(x, y1 - dy), color(x0 + dx, y), color(x1 - dx, y)]
        }
        let isSolid = rim.count { !isNear($0, background) } >= rim.count * 9 / 10
        return AreaSurroundings(background: background, solid: isSolid ? NormalizedRect(
            x: rect.minX + x0 * rect.width, y: rect.minY + y0 * rect.height, width: (x1 - x0) * rect.width, height: (y1 - y0) * rect.height
        ) : nil, fill: isSolid ? rim.max { a, b in rim.count { isNear($0, a) } < rim.count { isNear($0, b) } } : nil)
    }
}
